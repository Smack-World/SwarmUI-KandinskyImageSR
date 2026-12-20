using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using FreneticUtilities.FreneticExtensions;
using Newtonsoft.Json.Linq;
using SwarmUI.Builtin_ComfyUIBackend;
using SwarmUI.Core;
using SwarmUI.Text2Image;
using SwarmUI.Utils;

namespace KandinskyImageSR;

/// <summary>
/// Standalone SwarmUI extension that integrates Kandinsky ImageSR 2.0 (1-step, prompt-free x1/x2/x4 super-resolution
/// with creativity control) into SwarmUI's left sidebar and ComfyUI workflow pipeline.
/// Supports both the Native ComfyUI pack (NidAll/ComfyUI-Kandinsky-ImageSR2, with on-demand model auto-download)
/// and the Official ComfyUI pack (kandinskylab/kandinsky-image-sr).
/// </summary>
public class KandinskyImageSRExtension : Extension
{
    private const string FeatureKandinsky = "kandinsky_imagesr";
    private const string FeatureKJNodes = "kjnodes";

    private const string DefaultOfficialModel = "kandinskylab/Kandinsky-ImageSR-2.0";
    private const string FlashOfficialModel = "kandinskylab/Kandinsky-ImageSR-2.0-Flash";

    private sealed record DownloadableModel(string FileName, string Url, string Label, long ExpectedBytes);

    private static readonly DownloadableModel[] NativeDownloadableModels =
    [
        new(
            "kandinsky-imagesr-2.0-int8-convrot.safetensors",
            "https://huggingface.co/NidAll/Kandinsky-ImageSR-2.0-ComfyUI/resolve/main/kandinsky-imagesr-2.0-int8-convrot.safetensors",
            "INT8 ConvRot (~4.0 GB, Recommended, 6-12+ GB VRAM)",
            4032334688L
        ),
        new(
            "kandinsky-imagesr-2.0-w4a8.safetensors",
            "https://huggingface.co/NidAll/Kandinsky-ImageSR-2.0-ComfyUI/resolve/main/kandinsky-imagesr-2.0-w4a8.safetensors",
            "W4A8 (~2.3 GB, Low-VRAM 4-8 GB)",
            2312083112L
        ),
        new(
            "kandinsky-imagesr-2.0-bf16.safetensors",
            "https://huggingface.co/NidAll/Kandinsky-ImageSR-2.0-ComfyUI/resolve/main/kandinsky-imagesr-2.0-bf16.safetensors",
            "BF16 (~8.0 GB, Full Precision, 12-24+ GB VRAM)",
            7959813424L
        ),
    ];

    private static readonly HttpClient DownloadClient = CreateDownloadClient();
    private static readonly ConcurrentDictionary<string, object> DownloadLocks = new(StringComparer.OrdinalIgnoreCase);

    private static readonly object DataLock = new();
    private static bool HasOfficialPack = false;
    private static bool HasNativePack = false;
    private static List<string> NativeDiffusionModels = [];
    private static List<string> AllDiffusionModels = [];
    private static List<string> VaeModels = [];

    /// <summary>Left-sidebar parameter group for Kandinsky ImageSR 2.0.</summary>
    public static T2IParamGroup GroupKandinskySR;

    /// <summary>Model selector (auto-populated from ComfyUI diffusion_models, downloadable Native presets, and Official HF presets).</summary>
    public static T2IRegisteredParam<string> KandinskySRModel;

    /// <summary>Spatial upscale factor: x1 (refine), x2, or x4.</summary>
    public static T2IRegisteredParam<string> KandinskySRScale;

    /// <summary>Calibrated creativity / detail hallucination level (0 = most faithful, 4 = default, 8 = strongest).</summary>
    public static T2IRegisteredParam<int> KandinskySRCreativity;

    /// <summary>Pipeline stage controlling when Kandinsky ImageSR runs.</summary>
    public static T2IRegisteredParam<string> KandinskySRApplyStage;

    /// <summary>Explicit ComfyUI node pack override (Auto-Detect, Native NidAll, or Official kandinskylab).</summary>
    public static T2IRegisteredParam<string> KandinskySRNodePack;

    /// <summary>FLUX.1 VAE filename (ae.safetensors) used by the Native pack.</summary>
    public static T2IRegisteredParam<string> KandinskySRVae;

    /// <summary>Optional quantized transformer weights (.gguf / ConvRot .safetensors in diffusion_models) for the Official pack.</summary>
    public static T2IRegisteredParam<string> KandinskySRTransformerWeights;

    /// <summary>Optional pre-downscale factor before running Kandinsky ImageSR (1.0 = disabled).</summary>
    public static T2IRegisteredParam<double> KandinskySRPreDownscale;

    /// <summary>Tile overlap fraction (0.0 to 0.75, default 0.25) for the Native pack.</summary>
    public static T2IRegisteredParam<double> KandinskySRTileOverlap;

    /// <summary>Number of 1024px tiles processed in parallel (1 recommended on 12 GB VRAM) for the Native pack.</summary>
    public static T2IRegisteredParam<int> KandinskySRTileBatchSize;

    /// <summary>Attention backend for the Official pack (native = PyTorch SDPA).</summary>
    public static T2IRegisteredParam<string> KandinskySRAttention;

    /// <summary>Whether to unload base generation models via KJNodes VRAM_Debug before running Kandinsky.</summary>
    public static T2IRegisteredParam<bool> KandinskySRUnloadModels;

    /// <summary>Optional custom local path or Hugging Face ID override for the Official pack.</summary>
    public static T2IRegisteredParam<string> KandinskySRCustomPath;

    private static HttpClient CreateDownloadClient()
    {
        HttpClient client = new() { Timeout = TimeSpan.FromHours(2) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("SwarmUI-KandinskyImageSR/1.1.2");
        return client;
    }

    /// <inheritdoc/>
    public override void OnPreInit()
    {
        Version = "1.1.2";
        ExtensionAuthor = "Community";
        Description = "Integrates Kandinsky ImageSR 2.0 (1-step prompt-free x1/x2/x4 super-resolution with creativity control and on-demand model download) into SwarmUI.";
        License = "MIT";
        Tags = ["parameters", "nodes", "upscaling"];
        Logs.Info("KandinskyImageSR extension loading...");
    }

    /// <inheritdoc/>
    public override void OnInit()
    {
        // Map both supported ComfyUI loader nodes to a single SwarmUI feature flag so the sidebar group
        // appears automatically whenever EITHER ComfyUI pack is installed.
        ComfyUIBackendExtension.NodeToFeatureMap["LoadKandinskyImageSR"] = FeatureKandinsky;
        ComfyUIBackendExtension.NodeToFeatureMap["KandinskyImageSR2Loader"] = FeatureKandinsky;
        ComfyUIBackendExtension.NodeToFeatureMap["VRAM_Debug"] = FeatureKJNodes;

        ComfyUIBackendExtension.RawObjectInfoParsers.Add(ParseRawObjectInfo);

        GroupKandinskySR = new T2IParamGroup(
            "Kandinsky ImageSR",
            Toggles: true,
            Open: false,
            OrderPriority: -2.4,
            Description: "Kandinsky ImageSR 2.0: 1-step, prompt-free x1/x2/x4 super-resolution with calibrated creativity control (0-8).\n" +
                         "Works with either NidAll/ComfyUI-Kandinsky-ImageSR2 (Native, with auto-download) or kandinskylab/kandinsky-image-sr (Official)."
        );

        KandinskySRModel = T2IParamTypes.Register<string>(new(
            "Kandinsky SR Model",
            "Which Kandinsky ImageSR 2.0 checkpoint or preset to use.\n" +
            "Shows local checkpoints in models/diffusion_models, downloadable Native variants (downloaded automatically on first run), and Official presets.",
            "auto",
            GetValues: _ => GetModelDropdownValues(),
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            ChangeWeight: 8,
            DoNotPreview: true,
            OrderPriority: -10
        ));

        KandinskySRScale = T2IParamTypes.Register<string>(new(
            "Kandinsky SR Scale",
            "Target spatial upscale factor.\n" +
            "'1x (Refine)' enhances fine detail at the original resolution.\n" +
            "'2x' and '4x' perform 1-step generative super-resolution.",
            "x2",
            GetValues: _ => ["x1///1x (Refine)", "x2///2x", "x4///4x"],
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: -9
        ));

        KandinskySRCreativity = T2IParamTypes.Register<int>(new(
            "Kandinsky SR Creativity",
            "Calibrated detail / creativity level (0 to 8).\n" +
            "0 stays closest to the source image, 4 is the model default balance, 8 invents the most detail.",
            "4",
            Min: 0,
            Max: 8,
            Step: 1,
            ViewType: ParamViewType.SLIDER,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: -8
        ));

        KandinskySRApplyStage = T2IParamTypes.Register<string>(new(
            "Kandinsky SR Apply Stage",
            "Controls when Kandinsky ImageSR runs in the generation pipeline:\n" +
            "'After Generation & Face Refine' (default): runs after VAEDecode and Segmentation/FaceRefine, before Save.\n" +
            "'After Everything (Final Pass)': runs at the very end (even after SeedVR if both are enabled).\n" +
            "'Before Video (T2I -> I2V)': upscales the generated image before passing it to the video model.",
            "after_gen",
            GetValues: _ =>
            [
                "after_gen///After Generation & Face Refine (Default)",
                "after_all///After Everything (Final Pass)",
                "before_video///Before Video (T2I -> I2V)"
            ],
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: -7
        ));

        KandinskySRNodePack = T2IParamTypes.Register<string>(new(
            "Kandinsky SR Node Pack",
            "Which ComfyUI custom node pack to emit.\n" +
            "'Auto-Detect' picks based on the selected model or installed nodes (prefers Native if both are installed).",
            "auto",
            GetValues: _ =>
            [
                "auto///Auto-Detect",
                "native///Native (NidAll ComfyUI-Kandinsky-ImageSR2)",
                "official///Official (kandinskylab/kandinsky-image-sr)"
            ],
            IsAdvanced: true,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: 1
        ));

        KandinskySRVae = T2IParamTypes.Register<string>(new(
            "Kandinsky SR VAE",
            "Standard 16-channel FLUX.1 VAE (ae.safetensors) in models/vae/, used by the Native pack.",
            "ae.safetensors",
            GetValues: _ => GetVaeDropdownValues(),
            IsAdvanced: true,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: 2
        ));

        KandinskySRTransformerWeights = T2IParamTypes.Register<string>(new(
            "Kandinsky SR Transformer Weights",
            "Optional quantized transformer file (.gguf or INT8/W4A8 ConvRot .safetensors in models/diffusion_models) for the Official pack.\n" +
            "Leave as 'None' to use BF16 weights from the selected model.",
            "None",
            IgnoreIf: "None",
            GetValues: _ => GetTransformerWeightsDropdownValues(),
            IsAdvanced: true,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: 3
        ));

        KandinskySRPreDownscale = T2IParamTypes.Register<double>(new(
            "Kandinsky SR Pre-Downscale",
            "Optional downscale applied immediately before Kandinsky ImageSR.\n" +
            "1.0 disables pre-downscale. Example: 0.75 with x2 produces an effective 1.5x output; 0.5 with x4 produces 2x.",
            "1",
            IgnoreIf: "1",
            Min: 0.25,
            Max: 1.0,
            Step: 0.05,
            ViewType: ParamViewType.SLIDER,
            IsAdvanced: true,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            Examples: ["1", "0.75", "0.5"],
            OrderPriority: 4
        ));

        KandinskySRTileOverlap = T2IParamTypes.Register<double>(new(
            "Kandinsky SR Tile Overlap",
            "Tile overlap fraction for boundary-aware Hanning blending (Native pack). 0.25 is recommended.",
            "0.25",
            Min: 0.0,
            Max: 0.75,
            Step: 0.05,
            ViewType: ParamViewType.SLIDER,
            IsAdvanced: true,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: 5
        ));

        KandinskySRTileBatchSize = T2IParamTypes.Register<int>(new(
            "Kandinsky SR Tile Batch Size",
            "Number of 1024x1024 tiles processed in parallel (Native pack). Keep at 1 on 12 GB GPUs.",
            "1",
            Min: 1,
            Max: 8,
            Step: 1,
            ViewType: ParamViewType.SLIDER,
            IsAdvanced: true,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: 6
        ));

        KandinskySRAttention = T2IParamTypes.Register<string>(new(
            "Kandinsky SR Attention",
            "Attention backend for the Official pack. Keep 'native' for PyTorch SDPA (required for Flash 2B).",
            "native",
            GetValues: _ =>
            [
                "native///Native (PyTorch SDPA)",
                "auto///Auto",
                "flash///FlashAttention",
                "flash3///FlashAttention-3 (Hopper)"
            ],
            IsAdvanced: true,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: 7
        ));

        KandinskySRUnloadModels = T2IParamTypes.Register<bool>(new(
            "Kandinsky SR Unload Models First",
            "If enabled and ComfyUI-KJNodes is installed, unloads the base generation model from VRAM before loading Kandinsky ImageSR.",
            "true",
            IsAdvanced: true,
            FeatureFlag: FeatureKJNodes,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: 8
        ));

        KandinskySRCustomPath = T2IParamTypes.Register<string>(new(
            "Kandinsky SR Custom Model Path",
            "Optional custom path (Official pack only): either a local Diffusers bundle folder / Hugging Face repo ID for 'model', " +
            "or a direct path to a .gguf / .safetensors file for 'transformer_weights'.",
            "",
            IgnoreIf: "",
            IsAdvanced: true,
            FeatureFlag: FeatureKandinsky,
            Group: GroupKandinskySR,
            DoNotPreview: true,
            OrderPriority: 9
        ));

        // Priority 6: After VAEDecode (1) and Segmentation/FaceRefine (5), before Save Image Before Video (10).
        WorkflowGenerator.AddStep(g => RunKandinskyStep(g, isFinalPass: false), 6);

        // Priority 42: After SeedVR (40) and video steps (11-12), before Final Cleanups (50) and True Final Save (100).
        WorkflowGenerator.AddStep(g => RunKandinskyStep(g, isFinalPass: true), 42);
    }

    /// <inheritdoc/>
    public override void OnShutdown()
    {
        ComfyUIBackendExtension.RawObjectInfoParsers.Remove(ParseRawObjectInfo);
    }

    /// <summary>Set once the "no Kandinsky pack found" warning has been logged, to avoid log spam on repeated object_info polls.</summary>
    private static volatile bool MissingPackWarned = false;

    /// <summary>Parses ComfyUI's /object_info to detect installed Kandinsky packs and populate model/VAE dropdowns.</summary>
    private static void ParseRawObjectInfo(JObject rawObjectInfo)
    {
        if (rawObjectInfo is null)
        {
            return;
        }

        bool official = rawObjectInfo.ContainsKey("LoadKandinskyImageSR") && rawObjectInfo.ContainsKey("KandinskyImageSRUpscale");
        bool native = rawObjectInfo.ContainsKey("KandinskyImageSR2Loader") && rawObjectInfo.ContainsKey("KandinskyImageSR2Upscale");

        List<string> nativeModels = ExtractComboStrings(rawObjectInfo, "KandinskyImageSR2Loader", "model_name");
        List<string> allDiffModels = nativeModels.Count > 0
            ? [.. nativeModels]
            : ExtractComboStrings(rawObjectInfo, "UNETLoader", "unet_name");
        if (allDiffModels.Count == 0)
        {
            allDiffModels = ExtractComboStrings(rawObjectInfo, "DiffusionModelLoader", "model_name");
        }

        List<string> vaes = ExtractComboStrings(rawObjectInfo, "VAELoader", "vae_name");

        lock (DataLock)
        {
            HasOfficialPack = official;
            HasNativePack = native;
            NativeDiffusionModels = nativeModels;
            AllDiffusionModels = allDiffModels;
            VaeModels = vaes;
        }

        if (official || native)
        {
            Logs.Info($"KandinskyImageSR detected ComfyUI packs: Official={official}, Native={native}, DiffusionModels={allDiffModels.Count}, VAEs={vaes.Count}");
            MissingPackWarned = false;
        }
        else if (!MissingPackWarned)
        {
            MissingPackWarned = true;
            Logs.Warning("KandinskyImageSR extension is loaded, but neither 'NidAll/ComfyUI-Kandinsky-ImageSR2' nor 'kandinskylab/kandinsky-image-sr' was found in the active ComfyUI backend, so the 'Kandinsky ImageSR' sidebar group is hidden. "
                + "Fix: run 'install_comfy_node.bat' (Windows) or 'install_comfy_node.sh' (Linux/macOS) inside 'src/Extensions/KandinskyImageSR', "
                + "or manually 'git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2' into the custom_nodes folder of your ACTIVE ComfyUI backend "
                + "(standard SwarmUI: 'dlbackend/comfy/ComfyUI/custom_nodes'), then click Server -> Restart.");
        }
    }

    private static List<string> ExtractComboStrings(JObject raw, string nodeName, string inputName)
    {
        List<string> result = [];
        try
        {
            if (ComfyUIBackendExtension.TryGetRequiredInputs(raw, nodeName, inputName, out JToken token) && token is JArray arr)
            {
                foreach (JToken item in arr)
                {
                    if (item.Type == JTokenType.String)
                    {
                        string val = item.ToString();
                        if (!string.IsNullOrWhiteSpace(val))
                        {
                            result.Add(val);
                        }
                    }
                }
            }
        }
        catch (Exception ex)
        {
            Logs.Debug($"KandinskyImageSR: Could not read {nodeName}.{inputName} from object_info: {ex.Message}");
        }
        return result;
    }

    private static bool LooksLikeKandinskyFile(string filename)
    {
        string lower = filename.ToLowerInvariant();
        return lower.Contains("kandinsky") || lower.Contains("imagesr") || lower.Contains("image_sr") || lower.Contains("image-sr");
    }

    /// <summary>Resolves the user's diffusion_models directory using SwarmUI's configured ModelRoot and SDModelFolder.</summary>
    private static string ResolveDiffusionModelsDir()
    {
        List<string> roots = [.. Program.ServerSettings.Paths.ActualModelRoots];
        if (roots.Count == 0)
        {
            roots.Add(Utilities.CombinePathWithAbsolute(Environment.CurrentDirectory, "Models"));
        }

        int downloadIdx = Program.ServerSettings.Paths.DownloadToRootID;
        if (downloadIdx < 0 || downloadIdx >= roots.Count)
        {
            downloadIdx = 0;
        }

        List<string> orderedRoots = [roots[downloadIdx], .. roots.Where((_, i) => i != downloadIdx)];
        string[] sdFolders = (Program.ServerSettings.Paths.SDModelFolder ?? "")
            .Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

        // 1. Prefer an existing diffusion_models folder explicitly configured in SDModelFolder.
        foreach (string root in orderedRoots)
        {
            foreach (string sub in sdFolders)
            {
                string candidate = Utilities.CombinePathWithAbsolute(root, sub);
                string leaf = Path.GetFileName(candidate.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
                if (leaf.Equals("diffusion_models", StringComparison.OrdinalIgnoreCase) && Directory.Exists(candidate))
                {
                    return candidate;
                }
            }
        }

        // 2. Otherwise check if <ModelRoot>/diffusion_models already exists under any configured ModelRoot.
        foreach (string root in orderedRoots)
        {
            string candidate = Path.Combine(root, "diffusion_models");
            if (Directory.Exists(candidate))
            {
                return candidate;
            }
        }

        // 3. Fallback: create <DownloadToRoot>/diffusion_models.
        string fallback = Path.Combine(roots[downloadIdx], "diffusion_models");
        Directory.CreateDirectory(fallback);
        return fallback;
    }

    /// <summary>Finds Kandinsky .safetensors files already present in the resolved diffusion_models folder.</summary>
    private static List<string> ScanLocalKandinskyFilesOnDisk()
    {
        List<string> found = [];
        try
        {
            string dir = ResolveDiffusionModelsDir();
            if (!Directory.Exists(dir))
            {
                return found;
            }
            foreach (string fullPath in Directory.EnumerateFiles(dir, "*.safetensors", SearchOption.AllDirectories))
            {
                string rel = Path.GetRelativePath(dir, fullPath);
                if (LooksLikeKandinskyFile(rel))
                {
                    found.Add(rel);
                }
            }
        }
        catch (Exception ex)
        {
            Logs.Debug($"KandinskyImageSR: Disk scan of diffusion_models failed: {ex.Message}");
        }
        return found;
    }

    /// <summary>Downloads a Native Kandinsky ImageSR 2.0 checkpoint into diffusion_models atomically via a .part file.</summary>
    private static string EnsureNativeModelDownloaded(DownloadableModel model)
    {
        string targetDir = ResolveDiffusionModelsDir();
        string targetPath = Path.Combine(targetDir, model.FileName);
        string partPath = targetPath + ".part";

        object fileLock = DownloadLocks.GetOrAdd(model.FileName, _ => new object());
        lock (fileLock)
        {
            if (File.Exists(targetPath) && new FileInfo(targetPath).Length > 0)
            {
                RegisterDownloadedModel(model.FileName);
                return model.FileName;
            }

            Directory.CreateDirectory(targetDir);
            Logs.Info($"KandinskyImageSR: Downloading {model.FileName} (~{model.ExpectedBytes / 1_000_000_000.0:F2} GB) to {targetPath}...");

            try
            {
                using HttpRequestMessage request = new(HttpMethod.Get, model.Url);
                using HttpResponseMessage response = DownloadClient.Send(request, HttpCompletionOption.ResponseHeadersRead);
                if (!response.IsSuccessStatusCode)
                {
                    throw new SwarmReadableErrorException($"Failed to download {model.FileName} (HTTP {(int)response.StatusCode} {response.ReasonPhrase}). URL: {model.Url}");
                }

                long totalBytes = response.Content.Headers.ContentLength ?? model.ExpectedBytes;
                long downloadedBytes = 0;
                int nextLogPercent = 10;

                using (Stream remoteStream = response.Content.ReadAsStream())
                using (FileStream localStream = new(partPath, FileMode.Create, FileAccess.Write, FileShare.None, 1024 * 1024))
                {
                    byte[] buffer = new byte[1024 * 1024];
                    int read;
                    while ((read = remoteStream.Read(buffer, 0, buffer.Length)) > 0)
                    {
                        localStream.Write(buffer, 0, read);
                        downloadedBytes += read;
                        if (totalBytes > 0)
                        {
                            int pct = (int)((downloadedBytes * 100L) / totalBytes);
                            if (pct >= nextLogPercent)
                            {
                                Logs.Info($"KandinskyImageSR: Downloading {model.FileName}... {pct}% ({downloadedBytes / (1024 * 1024)} / {totalBytes / (1024 * 1024)} MiB)");
                                while (nextLogPercent <= pct)
                                {
                                    nextLogPercent += 10;
                                }
                            }
                        }
                    }
                    localStream.Flush();
                }

                if (downloadedBytes <= 0 || (response.Content.Headers.ContentLength.HasValue && downloadedBytes != response.Content.Headers.ContentLength.Value))
                {
                    throw new IOException($"Incomplete download for {model.FileName}: got {downloadedBytes} bytes, expected {response.Content.Headers.ContentLength?.ToString() ?? "unknown"}.");
                }

                File.Move(partPath, targetPath, overwrite: true);
                Logs.Info($"KandinskyImageSR: Finished downloading {model.FileName} ({downloadedBytes / (1024 * 1024)} MiB) to {targetPath}.");
                RegisterDownloadedModel(model.FileName);
                return model.FileName;
            }
            catch (Exception ex)
            {
                try
                {
                    if (File.Exists(partPath))
                    {
                        File.Delete(partPath);
                    }
                }
                catch
                {
                    // Ignore cleanup errors on partial file.
                }
                if (ex is SwarmReadableErrorException)
                {
                    throw;
                }
                throw new SwarmReadableErrorException($"Failed to download Kandinsky ImageSR model '{model.FileName}': {ex.Message}. You can also download it manually from {model.Url} into {targetDir}.");
            }
        }
    }

    private static void RegisterDownloadedModel(string fileName)
    {
        lock (DataLock)
        {
            if (!NativeDiffusionModels.Any(m => m.Equals(fileName, StringComparison.OrdinalIgnoreCase)))
            {
                NativeDiffusionModels.Add(fileName);
            }
            if (!AllDiffusionModels.Any(m => m.Equals(fileName, StringComparison.OrdinalIgnoreCase)))
            {
                AllDiffusionModels.Add(fileName);
            }
        }
    }

    private static List<string> GetModelDropdownValues()
    {
        List<string> values = ["auto///Auto (Recommended)"];
        List<string> diskModels = ScanLocalKandinskyFilesOnDisk();
        HashSet<string> installedBaseNames = new(StringComparer.OrdinalIgnoreCase);
        HashSet<string> seenNative = new(StringComparer.OrdinalIgnoreCase);

        lock (DataLock)
        {
            if (HasNativePack || diskModels.Count > 0)
            {
                List<string> localKandinsky = [.. NativeDiffusionModels.Where(LooksLikeKandinskyFile)];
                foreach (string diskFile in diskModels)
                {
                    if (!localKandinsky.Any(m => Path.GetFileName(m).Equals(Path.GetFileName(diskFile), StringComparison.OrdinalIgnoreCase)))
                    {
                        localKandinsky.Add(diskFile);
                    }
                }

                foreach (string file in localKandinsky)
                {
                    if (seenNative.Add(file))
                    {
                        installedBaseNames.Add(Path.GetFileName(file));
                        values.Add($"native:{file}///[Native] {file}");
                    }
                }

                // Offer managed on-demand downloads for any verified Native preset not yet on disk.
                if (HasNativePack)
                {
                    foreach (DownloadableModel preset in NativeDownloadableModels)
                    {
                        if (!installedBaseNames.Contains(preset.FileName))
                        {
                            values.Add($"native:{preset.FileName}///[Download] {preset.Label}");
                        }
                    }
                }
            }

            if (HasOfficialPack || !HasNativePack)
            {
                values.Add($"official:{DefaultOfficialModel}///[Official] Kandinsky-ImageSR-2.0 (4.5B)");
                values.Add($"official:{FlashOfficialModel}///[Official] Kandinsky-ImageSR-2.0-Flash (2B)");
            }
        }
        return values;
    }

    private static List<string> GetVaeDropdownValues()
    {
        lock (DataLock)
        {
            if (VaeModels.Count == 0)
            {
                return ["ae.safetensors"];
            }
            List<string> ordered = [.. VaeModels.OrderByDescending(v => v.EndsWith("ae.safetensors", StringComparison.OrdinalIgnoreCase)).ThenBy(v => v, StringComparer.OrdinalIgnoreCase)];
            return ordered;
        }
    }

    private static List<string> GetTransformerWeightsDropdownValues()
    {
        List<string> values = ["None///None (Default BF16)"];
        lock (DataLock)
        {
            List<string> matched = [.. AllDiffusionModels.Where(LooksLikeKandinskyFile)];
            List<string> source = matched.Count > 0 ? matched : AllDiffusionModels;
            foreach (string file in source)
            {
                values.Add(file);
            }
        }
        return values;
    }

    private static bool HasVideoModelSelected(WorkflowGenerator g)
    {
        return g.UserInput.TryGet(T2IParamTypes.VideoModel, out T2IModel vidModel) && vidModel is not null;
    }

    /// <summary>Injects Kandinsky ImageSR 2.0 nodes into the active ComfyUI workflow.</summary>
    public static void RunKandinskyStep(WorkflowGenerator g, bool isFinalPass)
    {
        // Only activate when the sidebar group toggle is enabled (KandinskySRModel is present in UserInput).
        if (!g.UserInput.TryGet(KandinskySRModel, out string rawModelChoice) || string.IsNullOrWhiteSpace(rawModelChoice))
        {
            return;
        }

        string stage = g.UserInput.Get(KandinskySRApplyStage, "after_gen").Before("///");
        bool hasVideoModel = HasVideoModelSelected(g);

        if (isFinalPass)
        {
            if (stage != "after_all")
            {
                return;
            }
        }
        else
        {
            if (stage == "after_all")
            {
                return;
            }
            if (stage == "after_gen" && hasVideoModel)
            {
                Logs.Debug("KandinskyImageSR: Skipping priority-6 pass because a Video Model is active and stage is 'after_gen' (use 'before_video' to upscale the seed image before I2V).");
                return;
            }
        }

        if (!g.Features.Contains(FeatureKandinsky))
        {
            throw new SwarmUserErrorException("Kandinsky ImageSR is enabled, but neither 'kandinskylab/kandinsky-image-sr' nor 'NidAll/ComfyUI-Kandinsky-ImageSR2' was detected in ComfyUI.");
        }

        if (g.CurrentMedia is null)
        {
            return;
        }

        if (g.CurrentMedia.DataType != WGNodeData.DT_IMAGE && g.CurrentMedia.DataType != WGNodeData.DT_LATENT_IMAGE)
        {
            Logs.Debug($"KandinskyImageSR: Skipping because CurrentMedia DataType is '{g.CurrentMedia.DataType}' (Kandinsky ImageSR 2.0 is an image upscaler).");
            return;
        }

        string modelKey = rawModelChoice.Before("///");
        string packChoice = g.UserInput.Get(KandinskySRNodePack, "auto").Before("///");
        string scaleStr = g.UserInput.Get(KandinskySRScale, "x2").Before("///");
        int scaleFactor = scaleStr switch
        {
            "x1" => 1,
            "x2" => 2,
            "x4" => 4,
            _ => 2
        };
        int creativity = Math.Clamp(g.UserInput.Get(KandinskySRCreativity, 4), 0, 8);
        double preDownscale = g.UserInput.Get(KandinskySRPreDownscale, 1.0);
        string customPath = g.UserInput.Get(KandinskySRCustomPath, "").Trim();

        bool hasOfficial;
        bool hasNative;
        string defaultNativeModel;
        lock (DataLock)
        {
            hasOfficial = HasOfficialPack;
            hasNative = HasNativePack;
            defaultNativeModel = NativeDiffusionModels.FirstOrDefault(LooksLikeKandinskyFile);
        }
        if (string.IsNullOrWhiteSpace(defaultNativeModel))
        {
            defaultNativeModel = ScanLocalKandinskyFilesOnDisk().FirstOrDefault();
        }

        bool useNative = ResolvePack(packChoice, modelKey, hasNative, hasOfficial);

        // Resolve and (if requested) download the Native checkpoint BEFORE mutating workflow nodes.
        string nativeModelFile = null;
        if (useNative)
        {
            if (modelKey.StartsWith("dl:", StringComparison.Ordinal))
            {
                string requestedFile = modelKey["dl:".Length..];
                DownloadableModel preset = NativeDownloadableModels.FirstOrDefault(m => m.FileName.Equals(requestedFile, StringComparison.OrdinalIgnoreCase));
                if (preset is null)
                {
                    throw new SwarmReadableErrorException($"Unknown Kandinsky ImageSR downloadable preset: '{requestedFile}'.");
                }
                nativeModelFile = EnsureNativeModelDownloaded(preset);
            }
            else if (modelKey.StartsWith("native:", StringComparison.Ordinal))
            {
                string requestedFile = modelKey["native:".Length..];
                bool existsInComfy;
                lock (DataLock)
                {
                    existsInComfy = NativeDiffusionModels.Any(m => m.Equals(requestedFile, StringComparison.OrdinalIgnoreCase));
                }
                string candidatePath = Path.Combine(ResolveDiffusionModelsDir(), requestedFile);
                bool existsOnDisk = File.Exists(candidatePath) && new FileInfo(candidatePath).Length > 0;
                if (!existsInComfy && !existsOnDisk)
                {
                    DownloadableModel preset = NativeDownloadableModels.FirstOrDefault(m => m.FileName.Equals(requestedFile, StringComparison.OrdinalIgnoreCase));
                    if (preset is not null)
                    {
                        nativeModelFile = EnsureNativeModelDownloaded(preset);
                    }
                    else
                    {
                        nativeModelFile = requestedFile;
                    }
                }
                else
                {
                    nativeModelFile = requestedFile;
                }
            }
            else
            {
                nativeModelFile = defaultNativeModel;
            }

            if (string.IsNullOrWhiteSpace(nativeModelFile))
            {
                throw new SwarmReadableErrorException("No Kandinsky ImageSR 2.0 checkpoint was found in diffusion_models. Please select one of the '[Download]' options in 'Kandinsky SR Model' (recommended: INT8 ConvRot ~4.0 GB) to download it automatically, or place a .safetensors checkpoint in your models/diffusion_models folder.");
            }
        }

        g.SaveOptionalIntermediate();
        WGNodeData media = g.CurrentMedia.AsRawImage(g.CurrentVae);

        // Optional pre-downscale before upscaling (allows arbitrary effective scales like 1.5x or softer input).
        if (preDownscale > 0 && preDownscale < 0.999)
        {
            string downscaleNode = g.CreateNode("ImageScaleBy", new JObject()
            {
                ["image"] = media.Path,
                ["upscale_method"] = "lanczos",
                ["scale_by"] = preDownscale
            });
            media = media.WithPath([downscaleNode, 0]);
            if (media.Width.HasValue)
            {
                media.Width = (int)Math.Round(media.Width.Value * preDownscale);
            }
            if (media.Height.HasValue)
            {
                media.Height = (int)Math.Round(media.Height.Value * preDownscale);
            }
        }

        // Optional VRAM cleanup before loading Kandinsky ImageSR (prevents OOM on 12 GB GPUs after Flux/SDXL).
        if (g.UserInput.Get(KandinskySRUnloadModels, true) && g.Features.Contains(FeatureKJNodes))
        {
            string vramNode = g.CreateNode("VRAM_Debug", new JObject()
            {
                ["empty_cache"] = true,
                ["gc_collect"] = true,
                ["unload_all_models"] = true,
                ["image_pass"] = media.Path
            });
            media = media.WithPath([vramNode, 1]); // output index 1 is image_pass
        }

        string upscaleNode;
        if (useNative)
        {
            string vaeName = g.UserInput.Get(KandinskySRVae, "ae.safetensors").Before("///");
            double overlap = Math.Clamp(g.UserInput.Get(KandinskySRTileOverlap, 0.25), 0.0, 0.75);
            int tileBatchSize = Math.Clamp(g.UserInput.Get(KandinskySRTileBatchSize, 1), 1, 8);

            string loaderNode = g.CreateNode("KandinskyImageSR2Loader", new JObject()
            {
                ["model_name"] = nativeModelFile,
                ["compute_dtype"] = "auto",
                ["fast_gelu_fusion"] = false,
                ["exact_mode"] = false
            });

            string vaeNode = g.CreateNode("VAELoader", new JObject()
            {
                ["vae_name"] = vaeName
            });

            upscaleNode = g.CreateNode("KandinskyImageSR2Upscale", new JObject()
            {
                ["model"] = new JArray() { loaderNode, 0 },
                ["vae"] = new JArray() { vaeNode, 0 },
                ["image"] = media.Path,
                ["upscale_factor"] = scaleFactor.ToString(),
                ["creativity"] = creativity,
                ["overlap"] = overlap,
                ["tile_batch_size"] = tileBatchSize,
                ["one_step_t_override"] = "auto",
                ["vae_decode_mode"] = "fast_pixel_blend"
            });
        }
        else
        {
            string officialModel = modelKey.StartsWith("official:", StringComparison.Ordinal)
                ? modelKey["official:".Length..]
                : DefaultOfficialModel;

            string transformerWeights = g.UserInput.Get(KandinskySRTransformerWeights, "None").Before("///");
            if (string.Equals(transformerWeights, "None", StringComparison.OrdinalIgnoreCase))
            {
                transformerWeights = "";
            }

            if (!string.IsNullOrEmpty(customPath))
            {
                if (customPath.EndsWith(".gguf", StringComparison.OrdinalIgnoreCase) || customPath.EndsWith(".safetensors", StringComparison.OrdinalIgnoreCase))
                {
                    transformerWeights = customPath;
                }
                else
                {
                    officialModel = customPath;
                }
            }

            string attention = g.UserInput.Get(KandinskySRAttention, "native").Before("///");
            bool isFlash = officialModel.Contains("Flash", StringComparison.OrdinalIgnoreCase);
            if (isFlash && attention != "auto" && attention != "native")
            {
                attention = "native";
            }

            string loaderNode = g.CreateNode("LoadKandinskyImageSR", new JObject()
            {
                ["model"] = officialModel,
                ["transformer_weights"] = transformerWeights,
                ["compile_vae_decoder"] = false,
                ["compile_vae_encoder"] = false,
                ["compile_dit"] = false,
                ["attention"] = attention,
                ["accelerate"] = false,
                ["taef1"] = false
            });

            upscaleNode = g.CreateNode("KandinskyImageSRUpscale", new JObject()
            {
                ["imagesr_model"] = new JArray() { loaderNode, 0 },
                ["image"] = media.Path,
                ["scale"] = $"x{scaleFactor}",
                ["creativity"] = creativity
            });
        }

        WGNodeData result = media.WithPath([upscaleNode, 0], mayHaveAlpha: false);
        if (media.Width.HasValue)
        {
            result.Width = media.Width.Value * scaleFactor;
        }
        if (media.Height.HasValue)
        {
            result.Height = media.Height.Value * scaleFactor;
        }
        g.CurrentMedia = result;
    }

    private static bool ResolvePack(string packChoice, string modelKey, bool hasNative, bool hasOfficial)
    {
        if (packChoice == "native")
        {
            if (!hasNative)
            {
                throw new SwarmUserErrorException("Kandinsky SR Node Pack is set to 'Native', but NidAll/ComfyUI-Kandinsky-ImageSR2 nodes were not found in ComfyUI.");
            }
            return true;
        }
        if (packChoice == "official")
        {
            if (!hasOfficial)
            {
                throw new SwarmUserErrorException("Kandinsky SR Node Pack is set to 'Official', but kandinskylab/kandinsky-image-sr nodes were not found in ComfyUI.");
            }
            return false;
        }

        // Auto-Detect: respect explicit model prefix first, then prefer Native if both are installed.
        if ((modelKey.StartsWith("native:", StringComparison.Ordinal) || modelKey.StartsWith("dl:", StringComparison.Ordinal)) && hasNative)
        {
            return true;
        }
        if (modelKey.StartsWith("official:", StringComparison.Ordinal) && hasOfficial)
        {
            return false;
        }
        if (hasNative)
        {
            return true;
        }
        if (hasOfficial)
        {
            return false;
        }
        throw new SwarmUserErrorException("No supported Kandinsky ImageSR 2.0 ComfyUI node pack was detected.");
    }
}
