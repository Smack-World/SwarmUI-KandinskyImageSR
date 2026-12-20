![Kandinsky ImageSR 2.0 — SwarmUI Extension](./preview.jpg)

# Kandinsky ImageSR 2.0 — SwarmUI Extension

A standalone C# extension for **SwarmUI** that integrates **Kandinsky ImageSR 2.0** (1-step, prompt-free `1x / 2x / 4x` super-resolution with calibrated Creativity `0–8`) directly into SwarmUI's left sidebar alongside SeedVR — with **zero SwarmUI core edits** and **built-in on-demand model downloading**.

[English](#features) · [Русская инструкция](#русская-инструкция)

---

## Features

- **Zero SwarmUI core edits:** Drop into `<SWARMUI_FOLDER>/src/Extensions/KandinskyImageSR/` and SwarmUI compiles it automatically on launch.
- **1-step, prompt-free super-resolution:** Supports `1x (Refine)`, `2x`, and `4x` scaling with calibrated **Creativity (`0–8`)** (`0` = most faithful, `4` = model default balance, `8` = maximum micro-detail).
- **Apply Stage control:** Choose when Kandinsky runs in your workflow:
  - `After Generation & Face Refine (Default)` — right after VAEDecode and Segmentation/FaceRefine, before Save.
  - `After Everything (Final Pass)` — at the very end of the pipeline (even after SeedVR if both are enabled).
  - `Before Video (T2I -> I2V)` — upscales the generated image before passing it into the video model.
- **Built-in on-demand model download (Native pack):** Select a verified checkpoint directly from the **Kandinsky SR Model** dropdown and SwarmUI streams it atomically (`.part` → `.safetensors`) into your configured `diffusion_models` folder before upscaling:
  - `INT8 ConvRot` (~4.0 GB) — **Recommended default** (near-lossless, fast INT8, 6–12+ GB VRAM)
  - `W4A8` (~2.3 GB) — Low-VRAM GPUs (4–8 GB VRAM)
  - `BF16` (~8.0 GB) — Full-precision reference (12–24+ GB VRAM)
  - Source repository: [NidAll/Kandinsky-ImageSR-2.0-ComfyUI](https://huggingface.co/NidAll/Kandinsky-ImageSR-2.0-ComfyUI)
- **Offline & local-first:** Any Kandinsky `.safetensors` already in your `<MODELS_FOLDER>/diffusion_models/` (including shared libraries via `extra_model_paths.yaml`) is detected automatically and prioritized over `[Download]` entries. Download URLs can also be customized cleanly in `KandinskyImageSRExtension.cs` (lines 32–52).
- **Dual ComfyUI pack support:** Auto-detects either:
  - **Native (Recommended, zero extra pip deps):** [NidAll/ComfyUI-Kandinsky-ImageSR2](https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2)
  - **Official:** [kandinskylab/kandinsky-image-sr](https://github.com/kandinskylab/kandinsky-image-sr) (`kandinsky-imagesr` on Comfy Registry)
- **VRAM-safe:** When [ComfyUI-KJNodes](https://github.com/kijai/ComfyUI-KJNodes) is installed, automatically unloads the base generation model via `VRAM_Debug` before loading Kandinsky ImageSR.

---

## Installation (English)

### 1. Install the ComfyUI Custom Node (choose ONE pack)

**Option A — Native pack (Recommended, zero extra dependencies):**
- For SwarmUI's built-in portable ComfyUI backend:
  ```bash
  git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2 "<SWARMUI_FOLDER>/dlbackend/comfy/ComfyUI/custom_nodes/ComfyUI-Kandinsky-ImageSR2"
  ```
- Or for an external ComfyUI installation:
  ```bash
  git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2 "<COMFYUI_FOLDER>/custom_nodes/ComfyUI-Kandinsky-ImageSR2"
  ```

**Option B — Official pack (`kandinskylab/kandinsky-image-sr`):**
Install **Kandinsky ImageSR 2.0** (`kandinsky-imagesr`) via ComfyUI Manager or clone into `custom_nodes/kandinsky-imagesr`.

> **Important:** Do **not** install `PedroMarinhoDev/ComfyUI-KandinskySR` alongside `kandinskylab/kandinsky-image-sr` in the same ComfyUI instance — both register `node_id="KandinskyImageSRUpscale"` with different input schemas.

### 2. Install This SwarmUI Extension

Clone directly into SwarmUI's extensions directory:
```bash
git clone https://github.com/Smack-World/SwarmUI-KandinskyImageSR.git "<SWARMUI_FOLDER>/src/Extensions/KandinskyImageSR"
```
Or download `KandinskyImageSR-SwarmUI-Extension.zip` from [Releases](https://github.com/Smack-World/SwarmUI-KandinskyImageSR/releases) and extract the `KandinskyImageSR` folder into `<SWARMUI_FOLDER>/src/Extensions/`.

### 3. Rebuild & Restart SwarmUI

If updating an existing SwarmUI installation, create an empty marker file so SwarmUI triggers a C# rebuild on startup:
```text
<SWARMUI_FOLDER>/src/bin/must_rebuild
```
Then launch SwarmUI with `launch-windows.bat` (or `./launch-linux.sh`).

### 4. Ensure FLUX.1 VAE Is Available (Native Pack)

Place the standard 16-channel FLUX.1 VAE (`ae.safetensors`) into:
```text
<MODELS_FOLDER>/vae/ae.safetensors
```

### 5. Use in SwarmUI

1. Open SwarmUI → enable the **Kandinsky ImageSR** toggle in the left sidebar.
2. In **Kandinsky SR Model**, select one of the `[Download]` presets (or pick your already-downloaded local checkpoint from `<MODELS_FOLDER>/diffusion_models/`).
3. Choose **Scale** (`1x`, `2x`, or `4x`), **Creativity** (`0–8`, default `4`), and **Apply Stage**, then click **Generate**!

---

## Parameter Reference

| Parameter | Default | Description |
|---|---|---|
| **Kandinsky SR Model** | `Auto (Recommended)` | Local checkpoints in `diffusion_models`, on-demand `[Download]` Native presets (`INT8 ConvRot`, `W4A8`, `BF16`), or Official HF presets. |
| **Kandinsky SR Scale** | `2x` | `1x (Refine)`, `2x`, or `4x` spatial super-resolution. |
| **Kandinsky SR Creativity** | `4` | Calibrated detail level (`0` = most faithful to faces/text, `4` = default balance, `8` = strongest invented micro-texture). |
| **Kandinsky SR Apply Stage** | `After Generation & Face Refine` | Controls pipeline placement: after generation/FaceRefine (priority `6`), final pass after everything including SeedVR (priority `42`), or before video in T2I → I2V. |
| **Kandinsky SR Node Pack** *(Adv)* | `Auto-Detect` | Force `Native (NidAll)` or `Official (kandinskylab)` if both packs are installed. |
| **Kandinsky SR VAE** *(Adv)* | `ae.safetensors` | Standard 16-channel FLUX.1 VAE from `models/vae/` (Native pack). |
| **Kandinsky SR Transformer Weights** *(Adv)* | `None` | Optional quantized `.gguf` / ConvRot `.safetensors` from `diffusion_models` (Official pack). |
| **Kandinsky SR Pre-Downscale** *(Adv)* | `1.0` | Optional pre-downscale (`0.25–1.0`) before upscaling (e.g. `0.75` + `2x` = `1.5x`). |
| **Kandinsky SR Tile Overlap** *(Adv)* | `0.25` | Hanning tile overlap fraction (`0.0–0.75`, Native pack). |
| **Kandinsky SR Tile Batch Size** *(Adv)* | `1` | Parallel 1024 px tiles (`1–8`; keep `1` on 12 GB GPUs, Native pack). |
| **Kandinsky SR Attention** *(Adv)* | `Native (PyTorch SDPA)` | Attention backend for Official pack (`native`, `auto`, `flash`, `flash3`). |
| **Kandinsky SR Unload Models First** *(Adv)* | `true` | Unloads base generation models via KJNodes `VRAM_Debug` before loading Kandinsky. |
| **Kandinsky SR Custom Model Path** *(Adv)* | *(empty)* | Optional custom local path or HF repo ID override (Official pack). |

---

## Русская инструкция

Отдельное C#-расширение для **SwarmUI**, добавляющее **Kandinsky ImageSR 2.0** (одношаговый апскейлер без промпта с масштабом `1x / 2x / 4x`, регулировкой креативности `0–8` и встроенной автозагрузкой моделей) прямо в левую панель генерации — рядом с SeedVR и без правок ядра SwarmUI.

### Возможности
- **Без правок ядра SwarmUI** — устанавливается в `<ПАПКА_SWARMUI>/src/Extensions/KandinskyImageSR/` и автоматически собирается при запуске SwarmUI.
- **Автозагрузка моделей по запросу** — выберите нужный вариант в списке **Kandinsky SR Model** (`INT8 ConvRot ~4.0 ГБ`, `W4A8 ~2.3 ГБ` или `BF16 ~8.0 ГБ` из [NidAll/Kandinsky-ImageSR-2.0-ComfyUI](https://huggingface.co/NidAll/Kandinsky-ImageSR-2.0-ComfyUI)), и SwarmUI сам скачает файл (атомарно через `.part`) в вашу папку `<ПАПКА_МОДЕЛЕЙ>/diffusion_models/` перед апскейлом.
- **Приоритет локальных файлов (офлайн)** — если чекпоинт уже лежит в `<ПАПКА_МОДЕЛЕЙ>/diffusion_models/` (включая общую библиотеку через `extra_model_paths.yaml`), он подхватится автоматически. При желании ссылки для скачивания легко поменять в `KandinskyImageSRExtension.cs` (строки 32–52).
- **Правило этапа применения (`Apply Stage`)** — после генерации и Face Refine (по умолчанию), в самом конце пайплайна (даже после SeedVR) или до I2V-видео.
- **Поддержка обоих ComfyUI-паков** — нативного [NidAll/ComfyUI-Kandinsky-ImageSR2](https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2) (рекомендуется, без лишних зависимостей) и официального [kandinskylab/kandinsky-image-sr](https://github.com/kandinskylab/kandinsky-image-sr).
- **Очистка VRAM** — при наличии `ComfyUI-KJNodes` выгружает основную модель генерации через `VRAM_Debug` перед запуском апскейлера.

### Пошаговая установка

1. **Установите ComfyUI-ноду (выберите ОДИН пак):**
   - **Native (рекомендуется, без лишних зависимостей)** — во встроенный портативный ComfyUI внутри SwarmUI:
     ```bash
     git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2 "<ПАПКА_SWARMUI>/dlbackend/comfy/ComfyUI/custom_nodes/ComfyUI-Kandinsky-ImageSR2"
     ```
     *(Либо в ваш внешний ComfyUI: `<ПАПКА_COMFYUI>/custom_nodes/ComfyUI-Kandinsky-ImageSR2`.)*
   - *Важно:* не ставьте одновременно `PedroMarinhoDev/ComfyUI-KandinskySR` и `kandinskylab/kandinsky-image-sr` — у них совпадает внутренний `node_id` (`KandinskyImageSRUpscale`).

2. **Установите расширение в SwarmUI:**
   ```bash
   git clone https://github.com/Smack-World/SwarmUI-KandinskyImageSR.git "<ПАПКА_SWARMUI>/src/Extensions/KandinskyImageSR"
   ```
   Либо скачайте `KandinskyImageSR-SwarmUI-Extension.zip` из раздела [Releases](https://github.com/Smack-World/SwarmUI-KandinskyImageSR/releases) и распакуйте папку `KandinskyImageSR` в `<ПАПКА_SWARMUI>/src/Extensions/`.

3. **Пересоберите и перезапустите SwarmUI:**
   Если обновляете существующую установку, создайте пустой файл-маркер:
   ```text
   <ПАПКА_SWARMUI>/src/bin/must_rebuild
   ```
   Затем запустите `launch-windows.bat` (или `./launch-linux.sh`) — SwarmUI сам пересоберёт проект.

4. **Проверьте наличие FLUX.1 VAE (для Native-пака):**
   Убедитесь, что стандартный 16-канальный FLUX.1 VAE `ae.safetensors` лежит в `<ПАПКА_МОДЕЛЕЙ>/vae/`.

5. **Запуск:**
   Включите переключатель **Kandinsky ImageSR** в левой панели SwarmUI, выберите один из `[Download]`-пресетов (или уже скачанный локальный `.safetensors` из `<ПАПКА_МОДЕЛЕЙ>/diffusion_models/`), задайте масштаб (`1x / 2x / 4x`) и креативность (`0–8`), и нажмите **Generate**!

---

## License

MIT
