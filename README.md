![Kandinsky ImageSR 2.0 — SwarmUI Extension](./preview.jpg)

# Kandinsky ImageSR 2.0 — SwarmUI Extension

A standalone C# extension for **SwarmUI** that integrates **Kandinsky ImageSR 2.0** (1-step, prompt-free `1x / 2x / 4x` super-resolution with calibrated Creativity `0–8`) directly into SwarmUI's left sidebar alongside SeedVR — with **zero SwarmUI core edits** and **built-in on-demand model downloading**.

[English](#features) · [Русская инструкция](#русская-инструкция)

---

## Features

- **Zero SwarmUI core edits:** Drop into `<SWARMUI_DIR>/src/Extensions/KandinskyImageSR/` and SwarmUI compiles it automatically on launch.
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
- **Offline & local-first:** Any Kandinsky `.safetensors` already in your `<MODELS_DIR>/diffusion_models/` (including shared libraries via `extra_model_paths.yaml`) is detected automatically and prioritized over `[Download]` entries. Download URLs can also be customized cleanly in `KandinskyImageSRExtension.cs` (lines 32–52).
- **Dual ComfyUI pack support:** Auto-detects either:
  - **Native (Recommended, zero extra pip deps):** [NidAll/ComfyUI-Kandinsky-ImageSR2](https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2)
  - **Official:** [kandinskylab/kandinsky-image-sr](https://github.com/kandinskylab/kandinsky-image-sr) (`kandinsky-imagesr` on Comfy Registry)
- **VRAM-safe:** When [ComfyUI-KJNodes](https://github.com/kijai/ComfyUI-KJNodes) is installed, automatically unloads the base generation model via `VRAM_Debug` before loading Kandinsky ImageSR.

---

## Installation (English)

> **Standard SwarmUI (built-in ComfyUI backend) — 3 steps.**

### 1. Install This SwarmUI Extension

Use the SwarmUI **Server → Extensions** tab, or clone directly:
```bash
git clone https://github.com/Smack-World/SwarmUI-KandinskyImageSR.git "<SWARMUI_DIR>/src/Extensions/KandinskyImageSR"
```
Or download `KandinskyImageSR-SwarmUI-Extension.zip` from [Releases](https://github.com/Smack-World/SwarmUI-KandinskyImageSR/releases) and extract the `KandinskyImageSR` folder into `<SWARMUI_DIR>/src/Extensions/`.

### 2. Install the ComfyUI Node

**1-click (Recommended):** inside `<SWARMUI_DIR>/src/Extensions/KandinskyImageSR` run:
- Windows: double-click `install_comfy_node.bat`
- Linux/macOS: `./install_comfy_node.sh`

The script finds your SwarmUI folder automatically, clones (or updates with `git pull`) [NidAll/ComfyUI-Kandinsky-ImageSR2](https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2) into the built-in backend's `custom_nodes`, and if `Data/Backends.fds` lists an external ComfyUI it offers to install there too. It only uses plain `git` (needs [Git](https://git-scm.com/) installed), no admin rights.

**Manual (console):**
```bash
cd "<SWARMUI_DIR>/dlbackend/comfy/ComfyUI/custom_nodes"
git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2.git
```
`NidAll/ComfyUI-Kandinsky-ImageSR2` needs **no extra `pip install`** on an up-to-date SwarmUI built-in ComfyUI (SwarmUI updates its built-in backend itself).

*Using an external ComfyUI (`<COMFYUI_DIR>`)? Install the node there as usual (ComfyUI Manager or `git clone` into `<COMFYUI_DIR>/custom_nodes`).*

*Alternative Official pack:* `kandinskylab/kandinsky-image-sr` (`kandinsky-imagesr`). **Do not** install `PedroMarinhoDev/ComfyUI-KandinskySR` alongside it — both register `node_id="KandinskyImageSRUpscale"`.

### 3. Restart SwarmUI

Click **Server → Restart**. If updating an existing install and the C# code does not rebuild, create an empty marker file `<SWARMUI_DIR>/src/bin/must_rebuild` and start SwarmUI again.

### 4. Ensure FLUX.1 VAE Is Available (Native Pack)

Place the standard 16-channel FLUX.1 VAE (`ae.safetensors`) into `<MODELS_DIR>/vae/ae.safetensors`.

### 5. Use in SwarmUI

1. Enable the **Kandinsky ImageSR** toggle in the left sidebar.
2. In **Kandinsky SR Model**, keep **Auto**, pick a `[Download]` preset, or pick your local checkpoint.
3. Choose **Scale** (`1x`, `2x`, `4x`), **Creativity** (`0–8`, default `4`) and **Apply Stage**, then click **Generate**!

> **Already have the model?** If `kandinsky*.safetensors` is already in `<MODELS_DIR>/diffusion_models/` (even in a subfolder such as `kandinsky-sr/`), **Auto** mode detects and uses it automatically — no re-download.

### If Kandinsky ImageSR does not appear in the sidebar

- The sidebar group only appears when the **active** ComfyUI backend has the node installed.
- Check **Server → Backends** to see which ComfyUI is actually enabled: built-in `<SWARMUI_DIR>/dlbackend/comfy/ComfyUI` or external `<COMFYUI_DIR>`. Install `ComfyUI-Kandinsky-ImageSR2` into **that** backend's `custom_nodes` (for external ComfyUI: ComfyUI Manager or `git clone`).
- Always click **Server → Restart** after installing the node.
- Check **Server → Logs**: `KandinskyImageSR detected ComfyUI packs` means it works; a warning `...neither 'NidAll/ComfyUI-Kandinsky-ImageSR2' nor 'kandinskylab/kandinsky-image-sr' was found...` means the node is missing in the active backend.
- *Rare fallback* (only if the built-in ComfyUI auto-update was disabled and logs mention an outdated `comfy-kitchen`, or if you chose the Official pack):
  ```bash
  "<SWARMUI_DIR>/dlbackend/comfy/python_embeded/python.exe" -m pip install -U comfy-kitchen
  # Official pack only:
  "<SWARMUI_DIR>/dlbackend/comfy/python_embeded/python.exe" -m pip install -r "<SWARMUI_DIR>/dlbackend/comfy/ComfyUI/custom_nodes/kandinsky-imagesr/requirements.txt"
  ```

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

> **Стандартный SwarmUI (встроенный ComfyUI-бэкенд) — 3 шага.**

1. **Установите расширение в SwarmUI** — через вкладку **Server → Extensions** или командой:
   ```bash
   git clone https://github.com/Smack-World/SwarmUI-KandinskyImageSR.git "<ПАПКА_SWARMUI>/src/Extensions/KandinskyImageSR"
   ```
   Либо скачайте `KandinskyImageSR-SwarmUI-Extension.zip` из [Releases](https://github.com/Smack-World/SwarmUI-KandinskyImageSR/releases) и распакуйте папку `KandinskyImageSR` в `<ПАПКА_SWARMUI>/src/Extensions/`.

2. **Установите ComfyUI-ноду:**
   - **В 1 клик (рекомендуется):** в папке `<ПАПКА_SWARMUI>/src/Extensions/KandinskyImageSR` запустите `install_comfy_node.bat` (Windows, двойной клик) или `./install_comfy_node.sh` (Linux/macOS). Скрипт сам найдёт папку SwarmUI, склонирует (или обновит через `git pull`) [NidAll/ComfyUI-Kandinsky-ImageSR2](https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2) во встроенный бэкенд, а если в `Data/Backends.fds` прописан внешний ComfyUI — предложит поставить и туда. Использует только обычный `git` (нужен установленный [Git](https://git-scm.com/)), без прав администратора.
   - **Вручную (консоль):**
     ```bash
     cd "<ПАПКА_SWARMUI>/dlbackend/comfy/ComfyUI/custom_nodes"
     git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2.git
     ```
     Для `NidAll/ComfyUI-Kandinsky-ImageSR2` **не нужен дополнительный `pip install`** — SwarmUI сам обновляет встроенный ComfyUI.
   - *Внешний ComfyUI (`<ПАПКА_COMFYUI>`)?* Ставьте ноду туда как обычно (ComfyUI Manager или `git clone` в `<ПАПКА_COMFYUI>/custom_nodes`).
   - *Важно:* не ставьте одновременно `PedroMarinhoDev/ComfyUI-KandinskySR` и официальный `kandinskylab/kandinsky-image-sr` — у них совпадает `node_id` (`KandinskyImageSRUpscale`).

3. **Перезапустите SwarmUI:** **Server → Restart**. Если при обновлении C#-код не пересобрался, создайте пустой файл `<ПАПКА_SWARMUI>/src/bin/must_rebuild` и запустите SwarmUI снова.

4. **FLUX.1 VAE (для Native-пака):** положите 16-канальный `ae.safetensors` в `<ПАПКА_МОДЕЛЕЙ>/vae/`.

5. **Запуск:** включите **Kandinsky ImageSR** в левой панели, в **Kandinsky SR Model** оставьте **Auto**, выберите `[Download]`-пресет или свой локальный файл, задайте масштаб (`1x / 2x / 4x`) и креативность (`0–8`), нажмите **Generate**!

> **Модель уже скачана?** Если `kandinsky*.safetensors` уже лежит в `<ПАПКА_МОДЕЛЕЙ>/diffusion_models/` (даже в подпапке, например `kandinsky-sr/`), режим **Auto** сам найдёт и использует его — без повторной загрузки.

### Если Kandinsky ImageSR не появился в сайдбаре

- Блок появляется только если нода стоит в **активном** ComfyUI-бэкенде.
- Откройте **Server → Backends** и посмотрите, какой ComfyUI реально включён: встроенный `<ПАПКА_SWARMUI>/dlbackend/comfy/ComfyUI` или внешний `<ПАПКА_COMFYUI>`. Ставьте `ComfyUI-Kandinsky-ImageSR2` в `custom_nodes` **именно этого** бэкенда (для внешнего — через ComfyUI Manager или `git clone`).
- После установки ноды обязательно **Server → Restart**.
- Проверьте **Server → Logs**: строка `KandinskyImageSR detected ComfyUI packs` — всё работает; предупреждение `...neither 'NidAll/ComfyUI-Kandinsky-ImageSR2' nor 'kandinskylab/kandinsky-image-sr' was found...` — ноды нет в активном бэкенде.
- *Редкий случай* (только если автообновление встроенного ComfyUI было отключено и в логах жалоба на старый `comfy-kitchen`, либо вы выбрали официальный пак):
  ```bash
  "<ПАПКА_SWARMUI>/dlbackend/comfy/python_embeded/python.exe" -m pip install -U comfy-kitchen
  # только для официального пака:
  "<ПАПКА_SWARMUI>/dlbackend/comfy/python_embeded/python.exe" -m pip install -r "<ПАПКА_SWARMUI>/dlbackend/comfy/ComfyUI/custom_nodes/kandinsky-imagesr/requirements.txt"
  ```

---

## License

MIT
