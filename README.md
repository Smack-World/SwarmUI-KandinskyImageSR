![ComfyUI Install v2](preview.jpg)

# ComfyUI_Install_v2.bat — универсальный установщик и сервисное меню для ComfyUI (Windows)

Один `.bat`-файл для чистой установки и удобного обслуживания ComfyUI на любом ПК (RTX 50xx / 40xx / 30xx, старые NVIDIA, AMD/Intel, CPU).

## Быстрый старт

1. Скачайте [`ComfyUI_Install_v2.bat`](ComfyUI_Install_v2.bat) (кнопка **Download raw file**).
2. Положите файл в пустую папку с путём на латинице (например, `<ПАПКА_COMFYUI>` вроде `D:\ComfyUI_App\`) и запустите.
3. При первой установке выберите стандартные папки внутри ComfyUI (`Enter`) или укажите общую библиотеку (`B`) — скрипт сам найдёт `models`, `input`, `output` и `workflows`. Позже пути можно менять через **пункт 23** или вручную в `ComfyUI_Folders.ini` (внутри файла есть подсказка с форматом).

## Что внутри

- **Универсальное автоопределение железа** — быстрая установка на `uv` + Python 3.12 и защита версий PyTorch (`torch-constraints.txt`).
- **Авто-защита SageAttention** — в `ComfyUI_Start.bat` добавлена проверка: если `sageattention` не установлен, флаг `--use-sage-attention` не уронит запуск.
- **Подсказки новых флагов `ComfyUI v0.49+`** — прямо в `ComfyUI_Start.cfg` (закомментированы: `--fast diffusion_graphs`, `--enable-triton-backend`, `--disable-product-tips`).
- **Пункт 26 — свой список нод (`nodes_my.txt`)**: открывается в Блокноте, можно вставлять обычные ссылки на GitHub или строки `git clone ...`.
- **Пункт 27 — безопасное обновление ядра, UI и шаблонов**: обновляет сам ComfyUI, `comfyui-frontend-package`, `comfyui-workflow-templates`, `comfyui-embedded-docs` и `comfy-kitchen` под защитой `torch-constraints.txt` — PyTorch и кастомные ноды не трогаются.
- **Пункт 28 — сбор примеров workflow из нод**: сканирует `custom_nodes` и копирует настоящие рабочие workflow-файлы в `<папка_workflows>\_Examples_Nodes\<Имя_Ноды>\` (учитывает кастомный путь из `ComfyUI_Folders.ini`, оригиналы не трогает, дубликаты пропускает).

> **Примечание по пункту 28:** если у вас установлено много кастомных нод, примеров workflow тоже может собраться очень много (сотни и даже тысячи файлов). Все они складываются отдельно в подпапку `_Examples_Nodes` по именам нод, поэтому ваши личные схемы не перемешаются, а саму папку при желании легко почистить целиком.
