# KandinskyImageSR — Расширение для SwarmUI

Отдельное C#-расширение для **SwarmUI**, добавляющее **Kandinsky ImageSR 2.0** (одношаговый апскейлер без промпта с масштабом `1x / 2x / 4x` и уровнем креативности `0–8`) прямо в левую панель генерации — рядом с SeedVR и без каких-либо правок ядра SwarmUI.

> **English summary:** Standalone SwarmUI C# extension that adds Kandinsky ImageSR 2.0 (1-step, prompt-free x1/x2/x4 super-resolution with creativity 0–8) to SwarmUI's left sidebar alongside SeedVR, with zero core edits. Auto-detects either `NidAll/ComfyUI-Kandinsky-ImageSR2` (Native) or `kandinskylab/kandinsky-image-sr` (Official) via ComfyUI's `/object_info`.

---

## Возможности

- **Работает без правок ядра SwarmUI** — кладётся в `<ПАПКА_SWARMUI>\src\Extensions\KandinskyImageSR\` и автоматически компилируется при запуске SwarmUI.
- **Автоопределение ComfyUI-нод** — секция **Kandinsky ImageSR** в левой панели появляется сама, если в ComfyUI установлен один из поддерживаемых паков:
  1. **Native (рекомендуется для локальной библиотеки):** [NidAll/ComfyUI-Kandinsky-ImageSR2](https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2) — один `.safetensors` в `models/diffusion_models/` + стандартный FLUX VAE (`ae.safetensors`) в `models/vae/`, без зависимости от `diffusers`.
  2. **Official:** [kandinskylab/kandinsky-image-sr](https://github.com/kandinskylab/kandinsky-image-sr) (пакет `kandinsky-imagesr` в ComfyUI Manager) — поддерживает BF16, Flash 2B, GGUF Q8_0 и INT8/W4A8 ConvRot.
- **Никаких лишних папок под модели** — список моделей подтягивается динамически из ComfyUI (`models/diffusion_models` и `models/vae`), поэтому автоматически работает общая библиотека через `extra_model_paths.yaml` (`<ПАПКА_МОДЕЛЕЙ>`).
- **Гибкое правило применения (`Apply Stage`):**
  - `After Generation & Face Refine (Default)` — сразу после генерации и рефайнера/сегментации лиц.
  - `After Everything (Final Pass)` — в самом конце пайплайна (даже после SeedVR, если включены оба).
  - `Before Video (T2I -> I2V)` — апскейл базового кадра до передачи в видео-модель.
- **Бережное отношение к VRAM** — при наличии `ComfyUI-KJNodes` автоматически выгружает основную модель генерации через `VRAM_Debug` перед запуском Kandinsky (актуально для карт на 12–16 ГБ VRAM).

---

## Установка

### Шаг 1. Установите ComfyUI-ноду (выберите ОДИН вариант)

**Вариант A — Native (рекомендуется, без Diffusers):**
```bash
cd <ПАПКА_COMFYUI>/custom_nodes
git clone https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2.git
```
Положите веса:
- Чекпоинт Kandinsky ImageSR 2.0 (`.safetensors`, например INT8 ConvRot или BF16) → `<ПАПКА_МОДЕЛЕЙ>/diffusion_models/` (или `<ПАПКА_COMFYUI>/models/diffusion_models/`).
- Стандартный FLUX.1 VAE (`ae.safetensors`) → `<ПАПКА_МОДЕЛЕЙ>/vae/` (или `<ПАПКА_COMFYUI>/models/vae/`).

**Вариант B — Official (kandinskylab):**
Установите **Kandinsky ImageSR 2.0** (`kandinsky-imagesr`) через ComfyUI Manager или вручную:
```bash
cd <ПАПКА_COMFYUI>/custom_nodes
git clone https://github.com/kandinskylab/kandinsky-image-sr.git kandinsky-imagesr
```
При использовании квантованных весов (GGUF / INT8 / W4A8 ConvRot) положите их в `<ПАПКА_МОДЕЛЕЙ>/diffusion_models/` и выберите в параметре **Kandinsky SR Transformer Weights** (или укажите путь в **Kandinsky SR Custom Model Path**).

> **Важно:** не ставьте одновременно `kandinskylab/kandinsky-image-sr` и `PedroMarinhoDev/ComfyUI-KandinskySR` в один ComfyUI — у них совпадает внутренний `node_id` (`KandinskyImageSRUpscale`).

### Шаг 2. Установите расширение в SwarmUI

1. Распакуйте папку `KandinskyImageSR` из архива в:
   ```
   <ПАПКА_SWARMUI>/src/Extensions/KandinskyImageSR/
   ```
   Внутри должен лежать файл `KandinskyImageSRExtension.cs`.
2. Перезапустите SwarmUI через `launch-windows.bat` (или `./launch-linux.sh`) — SwarmUI сам пересоберёт проект с новым расширением.
3. Перейдите в левую панель генерации → включите переключатель **Kandinsky ImageSR**.

---

## Параметры в левой панели

| Параметр | Описание |
|---|---|
| **Kandinsky SR Model** | Выбор модели (подтягивается из ComfyUI `diffusion_models` + официальные пресеты). |
| **Kandinsky SR Scale** | `1x (Refine)`, `2x` или `4x`. |
| **Kandinsky SR Creativity** | Уровень креативности от `0` (максимально близко к оригиналу) до `8` (максимум новых деталей); `4` — баланс по умолчанию. |
| **Kandinsky SR Apply Stage** | Этап применения: после генерации и Face Refine, в самом конце пайплайна, или до I2V. |
| **Advanced** | Выбор пака (`Auto / Native / Official`), VAE (`ae.safetensors`), квантованные веса (`Transformer Weights`), `Pre-Downscale` (например `0.75` + `x2` = итоговые `1.5x`), `Tile Overlap`, `Tile Batch Size` (ставьте `1` на 12 ГБ VRAM), `Attention`, автовыгрузка моделей (`KJNodes`) и кастомный путь. |
