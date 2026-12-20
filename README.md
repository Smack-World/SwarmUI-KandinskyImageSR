# KandinskyImageSR — расширение Kandinsky ImageSR 2.0 для SwarmUI

Отдельное C#-расширение для [SwarmUI](https://github.com/mcmonkeyprojects/SwarmUI) (без правок ядра), которое добавляет апскейлер **Kandinsky ImageSR 2.0** прямо в левую панель интерфейса — по аналогии с SeedVR.

> Статус: **тестовая сборка v0.1.0** (проверена статически по актуальным исходникам SwarmUI).

---

## Возможности

- **Группа `Kandinsky ImageSR` в левой панели:** выбор модели, масштаб (`1x`, `2x`, `4x`), креативность (`0–8`, по умолчанию `4`), этап применения (`After Generation & Face Refine`, `After Everything` или `Before Video`).
- **Автоопределение двух паков нод ComfyUI:**
  - Нативный **[NidAll/ComfyUI-Kandinsky-ImageSR2](https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2)** *(рекомендуется — без лишних Python-зависимостей)*
  - Официальный **[kandinskylab/kandinsky-image-sr](https://github.com/kandinskylab/kandinsky-image-sr)** *(поддерживает HF Hub, Flash 2B, GGUF и ConvRot)*
- **Без лишних папок:** список моделей и VAE подтягивается автоматически из стандартных папок ComfyUI (`models/diffusion_models/` и `models/vae/`, включая общие папки из `extra_model_paths.yaml` и SwarmUI `Models/`).
- **Расширенные настройки:** `Node Pack` (`auto / native / official`), `VAE`, `Transformer Weights`, `Pre-Downscale` (`0.25–1.0`), `Tile Overlap`, `Tile Batch Size` (по умолчанию `1` для карт 12 ГБ), авто-выгрузка основной модели перед апскейлом (`VRAM_Debug` при наличии `kjnodes`) и `Custom Model Path`.

---

## Пошаговая установка

Везде ниже `<ПАПКА_SWARMUI>` — любая папка, куда у вас установлен SwarmUI (на любом диске и с любым именем).

### Шаг 1. Установите ОДИН из паков нод Kandinsky в ComfyUI

> **Важно:** не ставьте одновременно официальный `kandinskylab/kandinsky-image-sr` и `PedroMarinhoDev/ComfyUI-KandinskySR` — у них совпадает имя ноды `KandinskyImageSRUpscale`.

#### Вариант A — встроенный (портативный) ComfyUI внутри SwarmUI (Windows, по умолчанию)

Встроенный ComfyUI в SwarmUI на Windows всегда лежит по стандартной структуре внутри `<ПАПКА_SWARMUI>`:
- папка нод: `<ПАПКА_SWARMUI>\dlbackend\comfy\ComfyUI\custom_nodes`
- встроенный Python: `<ПАПКА_SWARMUI>\dlbackend\comfy\python_embeded\python.exe`

Откройте командную строку (`cmd` или PowerShell) в папке `<ПАПКА_SWARMUI>\dlbackend\comfy\ComfyUI\custom_nodes` и выполните один из двух вариантов:

1. **Нативный пак `NidAll/ComfyUI-Kandinsky-ImageSR2` (рекомендуется — дополнительных библиотек не требует, `dependencies = []`):**
   ```bat
   git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2.git
   ```
   *(Если `git` не установлен — скачайте ZIP-архив репозитория с GitHub и распакуйте его в `custom_nodes\ComfyUI-Kandinsky-ImageSR2`.)*

2. **ИЛИ официальный пак `kandinskylab/kandinsky-image-sr` (требует установки зависимостей через встроенный Python):**
   ```bat
   git clone https://github.com/kandinskylab/kandinsky-image-sr.git
   cd kandinsky-image-sr
   ..\..\..\python_embeded\python.exe -m pip install -r requirements.txt
   ```
   *(Относительный путь `..\..\..\python_embeded\python.exe` ведёт из `custom_nodes\kandinsky-image-sr` прямо к встроенному Python независимо от того, где лежит SwarmUI. Пак требует `diffusers >= 0.41.0` и `transformers >= 5.20` — при несовместимости с другими нодами лучше выбрать нативный пак выше.)*

#### Вариант B — встроенный ComfyUI внутри SwarmUI (Linux)

```bash
cd "<ПАПКА_SWARMUI>/dlbackend/ComfyUI/custom_nodes"
# Нативный пак (без доп. зависимостей):
git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2.git

# ИЛИ официальный пак:
# git clone https://github.com/kandinskylab/kandinsky-image-sr.git
# cd kandinsky-image-sr && ../../venv/bin/python -m pip install -r requirements.txt
```

#### Вариант C — внешний ComfyUI (если SwarmUI подключён к вашему отдельному ComfyUI)

1. Перейдите в `<ПАПКА_COMFYUI>\custom_nodes` и клонируйте `NidAll/ComfyUI-Kandinsky-ImageSR2` (или добавьте ссылку в `nodes_my.txt`, если используете `ComfyUI_Install_v2.bat`).
2. Если выбрали официальный `kandinskylab/kandinsky-image-sr`, установите зависимости в окружение вашего внешнего ComfyUI:
   ```bat
   cd kandinsky-image-sr
   ..\..\.venv\Scripts\python.exe -m pip install -r requirements.txt
   ```

---

### Шаг 2. Положите модели в стандартные папки (новых папок создавать не нужно)

- **Веса Kandinsky ImageSR 2.0** (`.safetensors` или квантованные INT8/W4A8/GGUF с [kandinskylab/Kandinsky-ImageSR-2.0](https://huggingface.co/kandinskylab/Kandinsky-ImageSR-2.0)) — положите в вашу стандартную папку `diffusion_models`:
  - либо в `<ПАПКА_SWARMUI>\Models\diffusion_models\` (SwarmUI сам передаёт её в ComfyUI),
  - либо в `<ПАПКА_МОДЕЛЕЙ>\diffusion_models\` (если используется общая библиотека / `extra_model_paths.yaml`).
- **Для нативного пака `NidAll`** также нужен стандартный FLUX VAE (`ae.safetensors`) в вашей папке `vae` (`<ПАПКА_SWARMUI>\Models\VAE\` или `<ПАПКА_МОДЕЛЕЙ>\vae\`).

---

### Шаг 3. Установите расширение `KandinskyImageSR` в SwarmUI

1. Скачайте `KandinskyImageSR-SwarmUI-Extension.zip` из раздела **Releases** и распакуйте в `<ПАПКА_SWARMUI>\src\Extensions\`, чтобы получилась структура:
   ```text
   <ПАПКА_SWARMUI>\src\Extensions\KandinskyImageSR\KandinskyImageSRExtension.cs
   ```
   Либо клонируйте этот репозиторий прямо в папку расширений:
   ```bat
   cd "<ПАПКА_SWARMUI>\src\Extensions"
   git clone https://github.com/Smack-World/SwarmUI-KandinskyImageSR.git KandinskyImageSR
   ```
2. Перезапустите SwarmUI через `launch-windows.bat` (или `./launch-linux.sh`) — SwarmUI автоматически скомпилирует расширение при запуске.
3. После запуска в левой панели появится группа **Kandinsky ImageSR** (если ComfyUI успешно загрузил ноды из Шага 1).

---

## English Summary

Standalone SwarmUI C# extension integrating **Kandinsky ImageSR 2.0** into SwarmUI's left sidebar (similar to SeedVR), auto-detecting both `NidAll/ComfyUI-Kandinsky-ImageSR2` (zero extra pip deps) and official `kandinskylab/kandinsky-image-sr`, with live model discovery from ComfyUI's standard `diffusion_models` / `vae` folders.

1. Install one ComfyUI node pack into `<SWARMUI_DIR>/dlbackend/comfy/ComfyUI/custom_nodes` (Windows portable) or your external ComfyUI's `custom_nodes`.
2. Place Kandinsky ImageSR 2.0 weights in `diffusion_models` (and FLUX `ae.safetensors` in `vae` for the NidAll native pack).
3. Clone or extract this extension into `<SWARMUI_DIR>/src/Extensions/KandinskyImageSR/` and restart SwarmUI.
