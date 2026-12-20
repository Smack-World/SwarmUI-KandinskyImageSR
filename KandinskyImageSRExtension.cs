using System;
using System.Collections.Generic;
using System.Linq;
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
/// Supports both the Official ComfyUI pack (kandinskylab/kandinsky-image-sr) and the Native ComfyUI pack
/// (NidAll/ComfyUI-Kandinsky-ImageSR2) with automatic node detection and dynamic model discovery via ComfyUI's /object_info.
/// </summary>
public class KandinskyImageSRExtension : Extension
{
    private const string FeatureKandinsky = "kandinsky_imagesr";
    private const string FeatureKJNodes = "kjnodes";

    private const string DefaultOfficialModel = "kandinskylab/Kandinsky-ImageSR-2.0";
    private const string FlashOfficialModel = "kandinskylab/Kandinsky-ImageSR-2.0-Flash";

    private static readonly object DataLock = new();
    private static bool HasOfficialPack = false;
    private static bool HasNativePack = false;
    private static List<string> NativeDiffusionModels = [];
    private static List<string> AllDiffusionModels = [];
    private static List<string> VaeModels = [];

    /// <summary>Left-sidebar parameter group for Kandinsky ImageSR 2.0.</summary>
    public static T2IParamGroup GroupKandinskySR;

    /// <summary>Model selector (auto-populated from ComfyUI diffusion_models and Official Hugging Face presets).</summary>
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

    /// <inheritdoc/>
    public override void OnPreInit()
    {
        Version = "1.0.0";
        ExtensionAuthor = "Community";
        Description = "Integrates Kandinsky ImageSR 2.0 (1-step prompt-free x1/x2/x4 super-resolution with creativity control) into SwarmUI's sidebar and generation pipeline.";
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
                         "Works with either NidAll/ComfyUI-Kandinsky-ImageSR2 (Native) or kandinskylab/kandinsky-image-sr (Official)."
        );

        KandinskySRModel = T2IParamTypes.Register<string>(new(
            "Kandinsky SR Model",
            "Which Kandinsky ImageSR 2.0 checkpoint or preset to use.\n" +
            "Auto-populated from ComfyUI's models/diffusion_models (including extra_model_paths.yaml) and Official presets.",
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

    private static List<string> GetModelDropdownValues()
    {
        List<string> values = ["auto///Auto (Recommended)"];
        lock (DataLock)
        {
            if (HasNativePack)
            {
                List<string> matched = [.. NativeDiffusionModels.Where(LooksLikeKandinskyFile)];
                List<string> source = matched.Count > 0 ? matched : NativeDiffusionModels;
                foreach (string file in source)
                {
                    values.Add($"native:{file}///[Native] {file}");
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
                // Avoid running image-only upscaler mid-pipeline if user didn't explicitly pick before_video.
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
            defaultNativeModel = NativeDiffusionModels.FirstOrDefault(LooksLikeKandinskyFile)
                                 ?? NativeDiffusionModels.FirstOrDefault();
        }

        bool useNative = ResolvePack(packChoice, modelKey, hasNative, hasOfficial);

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
            string nativeModelFile = modelKey.StartsWith("native:", StringComparison.Ordinal)
                ? modelKey["native:".Length..]
                : defaultNativeModel;

            if (string.IsNullOrWhiteSpace(nativeModelFile))
            {
                throw new SwarmUserErrorException("Kandinsky ImageSR (Native) requires a Kandinsky-ImageSR-2.0 .safetensors checkpoint in ComfyUI/models/diffusion_models/.");
            }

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
        if (modelKey.StartsWith("native:", StringComparison.Ordinal) && hasNative)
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
