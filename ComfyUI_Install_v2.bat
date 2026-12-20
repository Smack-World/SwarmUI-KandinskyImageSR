@echo off
for /f "tokens=2 delims=:." %%a in ('chcp') do set "ORIG_CP=%%a"
if defined ORIG_CP set "ORIG_CP=%ORIG_CP: =%"
chcp 65001 >nul
:: ВНИМАНИЕ: этот файл в кодировке UTF-8 (без BOM). Строкой выше консоль переключается
:: на UTF-8 (chcp 65001), поэтому русский текст виден без кракозябров на любой Windows 10/11.
:: НЕ пересохраняйте файл в ANSI / Windows-1251. В Блокноте: Сохранить как - Кодировка: UTF-8.
setlocal enabledelayedexpansion
set /a TOTAL_STEPS=16
cd /d "%~dp0"
title ComfyUI Installer

:: ====================================================================
::  Установщик ComfyUI v2 для Windows (на базе uv)
::
::  ЗАПУСК
::    ComfyUI_Install_v2.bat              интерактивное меню
::    ComfyUI_Install_v2.bat /auto        АВТОМАТИЧЕСКАЯ полная установка (без вопросов)
::    ComfyUI_Install_v2.bat /reinstall   ПЕРЕУСТАНОВКА существующей установки (папку не создаёт)
::    ComfyUI_Install_v2.bat /auto /reinstall   автоматическая переустановка
::
::  КЛЮЧИ
::    /auto        автоматически: рекомендуемые варианты, без вопросов
::    /reinstall   пересобрать код + .venv + ноды + зависимости, models/input/output/user сохраняются
::    /nostart     не запускать ComfyUI в конце
::    /nofx        без цветов и заставки (то же: set NO_COLOR=1)
::    /name:XYZ    установка в НОВУЮ подпапку XYZ, XYZ_1, XYZ_2 ... ^(max+1^)
::                 без ключа: спросит имя, пустой ответ = установка прямо здесь
::    /here        установка в папку этого .bat ^(по умолчанию в /auto^)
::    /lock        после установки записать nodes.lock ^(ПАПКА|URL|коммит^)
::    /locked      ставить ноды точно по коммитам из nodes.lock ^(автоматически, если файл есть^)
::    /latest      игнорировать nodes.lock, брать последние версии нод
::
::  Положите файл в ПУСТУЮ папку (или рядом с существующей установкой) и запустите.
::  Права администратора он запросит сам.
::
::  ПЕРЕМЕННЫЕ ОКРУЖЕНИЯ ^(задаются до запуска и всегда имеют приоритет^):
::    COMFY_DIR_NAME=NAME      то же, что /name:NAME
::    COMFY_GPU_GEN=blackwell^|ada^|hopper^|ampere^|turing^|pascal^|intel_arc^|cpu   задать профиль железа
::    COMFY_TORCH_CU=cu132^|cu134^|cu130^|cu128^|cu126^|cpu^|xpu^|nightly   задать сборку PyTorch
::    COMFY_TORCH_VERSION=2.14.1   задать версию torch ^(torchvision/torchaudio без фиксации^)
::    COMFY_TORCH_INDEX=URL    свой индекс PyTorch
::    COMFY_EXTRA_ARGS=...     доп. флаги ComfyUI ^(попадут в ComfyUI_Start.cfg^)
::    COMFY_MODELS_DIR=PATH    общая папка моделей -> extra_model_paths.yaml
::    COMFYUI_CHANNEL=master^|stable   канал ComfyUI в git
::    INSTALL_LEGACY=1         также поставить realesrgan/gfpgan ^(2022^)
::    INSTALL_BUILDTOOLS=1     также поставить MSVC Build Tools
::    INSTALLPY_TIMEOUT=600    секунд на install.py одной ноды
::    RECONCILE_PKGS=pkg1 pkg2 ...   общие пакеты, обновляемые в конце шага 12
::                          (только уже установленные в venv; torch остаётся зафиксирован)
:: ====================================================================

:: ====================================================================
::  ЧТО НОВОГО В ЭТОЙ ВЕРСИИ
::   - профиль железа: класс GPU / VRAM / драйвер -> РЕКОМЕНДУЕМАЯ сборка torch, Sage, Triton
::     и флаги запуска; всегда можно выбрать другое ^(только предупреждения, без запретов^)
::   - предпроверка ^(диск, длинные пути, путь, интернет^), проверка git-зеркал, install.py каждой ноды
::   - nodes.lock ^(точные коммиты нод^), yaml общей папки моделей, install_report.txt
::   - необязательная нумерованная папка установки, локальный FFmpeg (shared), цвета и прогресс-бары
::   - все временные файлы лежат в %TEMP%\comfy_inst_NNNN и удаляются при любом выходе
::   - GIT_LFS_SKIP_SMUDGE, замена git-transformers для отдельных нод, финальный RECONCILE общих пакетов
:: ====================================================================

set "ORIG_ARGS=%*"
set "AUTO=0"
set "NOSTART=0"
set "START_MODE="
set "NOFX=0"
set "LOCK_FLAG=0"
set "LOCKED_FLAG=0"
set "LATEST_FLAG=0"
set "NAME_GIVEN=0"
set "BASE_DIR=%~dp0"
set "SELF_BAT=%~f0"
set "ROOT_SET=0"

:parse_args
if "%~1"=="" goto :args_done
set "ARGX=%~1"
if /i "!ARGX:~0,6!"=="/name:" set "COMFY_DIR_NAME=!ARGX:~6!"
if /i "!ARGX:~0,7!"=="--name=" set "COMFY_DIR_NAME=!ARGX:~7!"
if /i "%~1"=="/nofx" set "NOFX=1"
if /i "%~1"=="--nofx" set "NOFX=1"
if /i "%~1"=="/lock" set "LOCK_FLAG=1"
if /i "%~1"=="/locked" set "LOCKED_FLAG=1"
if /i "%~1"=="/latest" set "LATEST_FLAG=1"
if /i "%~1"=="/auto" set "AUTO=1"
if /i "%~1"=="--auto" set "AUTO=1"
if /i "%~1"=="/reinstall" set "START_MODE=reinstall"
if /i "%~1"=="--reinstall" set "START_MODE=reinstall"
if /i "%~1"=="/nostart" set "NOSTART=1"
if /i "%~1"=="--nostart" set "NOSTART=1"
shift
goto :parse_args

:args_done
if "%AUTO%"=="1" if not defined START_MODE set "START_MODE=full"
if defined COMFY_DIR_NAME set "NAME_GIVEN=1"
if defined NO_COLOR set "NOFX=1"

:: =======================================
:: ОКНО КОНСОЛИ: крупный шрифт Consolas 20px, 120x40, буфер 9000 строк.
:: Настройки хранятся в HKCU\Console\ComfyUI Installer и применяются conhost
:: к новому окну, открытому командой: start "ComfyUI Installer" ...
:: Общие настройки HKCU\Console и ключ %SystemRoot%_System32_cmd.exe не трогаем.
:: =======================================
call :console_setup

:: =======================================
:: ПРОВЕРКА ПРАВ АДМИНИСТРАТОРА (автоповышение)
:: =======================================
net session >nul 2>&1
if errorlevel 1 goto :need_admin
goto :admin_ok

:need_admin
cls
echo.
echo  ##############################################################
echo  #  Нужны права администратора.                               #
echo  #  Появится запрос Windows UAC - нажмите Да.                #
echo  ##############################################################
echo.
if exist "%TEMP%\comfy_inst_env.cmd" del /q "%TEMP%\comfy_inst_env.cmd" >nul 2>&1
for %%P in (COMFY INSTALL RECONCILE) do for /f "delims=" %%e in ('set %%P 2^>nul') do >> "%TEMP%\comfy_inst_env.cmd" echo set "%%e"
if defined ORIG_ARGS goto :elevate_with_args
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -WorkingDirectory '%~dp0' -Verb RunAs"
goto :elevate_done
:elevate_with_args
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -ArgumentList '%ORIG_ARGS%' -WorkingDirectory '%~dp0' -Verb RunAs"
:elevate_done
if errorlevel 1 (
    if exist "%TEMP%\comfy_inst_env.cmd" del /q "%TEMP%\comfy_inst_env.cmd" >nul 2>&1
    echo !C_R![ERROR]!C_Z! Не удалось запросить повышение прав.
    echo         Щёлкните правой кнопкой по этому .bat и выберите Запуск от имени администратора.
    pause
)
if defined ORIG_CP chcp %ORIG_CP% >nul 2>&1
exit /b 1

:admin_ok
if exist "%TEMP%\comfy_inst_env.cmd" (
    call "%TEMP%\comfy_inst_env.cmd"
    del /q "%TEMP%\comfy_inst_env.cmd" >nul 2>&1
)
:: --- Крупный шрифт: внешний экземпляр от админа один раз переоткрывает себя в новом окне
:: --- с начальным заголовком "ComfyUI Installer" (через временный .cmd в %TEMP%, без PowerShell).
:: --- COMFY_CONSOLE_OK=1 передаётся через окружение, поэтому повторов нет. Дочерний экземпляр не трогаем.
if defined COMFY_INSTALL_CHILD goto :console_relaunch_done
if defined COMFY_CONSOLE_OK goto :console_relaunch_done
call :console_relaunch
if "!CONSOLE_RELAUNCHED!"=="1" goto :console_relaunch_exit
:console_relaunch_done
:: --- Страховка: внешний экземпляр запускает установщик в дочернем cmd и проверяет флаг штатного завершения.
:: --- Если дочерний процесс оборвался (ошибка разбора .bat и т.п.), окно НЕ закроется молча.
if defined COMFY_INSTALL_CHILD goto :admin_child
set "COMFY_INSTALL_CHILD=1"
set "COMFY_DONE_FLAG=%TEMP%\comfy_inst_done_%RANDOM%%RANDOM%.flag"
if exist "%COMFY_DONE_FLAG%" del /q "%COMFY_DONE_FLAG%" >nul 2>&1
cmd /d /c ""%~f0" %ORIG_ARGS%"
set "WRAP_RC=!errorlevel!"
if exist "%COMFY_DONE_FLAG%" goto :wrap_normal_exit
echo.
echo ==============================================================
echo  [ОШИБКА] Установщик оборвался и не дошёл до штатного завершения.
echo  Обычно это ошибка разбора команды в .bat, либо окно закрыли.
echo  Последние шаги записаны в файл:
echo    %BASE_DIR%logs\install_trace.log
echo  ^(если выбирали подпапку - в папке logs внутри неё^)
echo  Пришлите этот файл и всё содержимое папки logs.
echo ==============================================================
if exist "%BASE_DIR%logs\install_trace.log" powershell -NoProfile -Command "$f=Join-Path $env:BASE_DIR 'logs\install_trace.log'; Get-Content -LiteralPath $f -Encoding UTF8 -Tail 8"
echo.
pause
if defined ORIG_CP chcp %ORIG_CP% >nul 2>&1
exit /b 1
:wrap_normal_exit
del /q "%COMFY_DONE_FLAG%" >nul 2>&1
if defined ORIG_CP chcp %ORIG_CP% >nul 2>&1
exit /b !WRAP_RC!
:console_relaunch_exit
if defined ORIG_CP chcp %ORIG_CP% >nul 2>&1
exit /b 0

:admin_child
if defined COMFY_DIR_NAME set "NAME_GIVEN=1"
set "TMPD=%TEMP%\comfy_inst_%RANDOM%%RANDOM%"
mkdir "%TMPD%" >nul 2>&1
:: удалить остатки прошлых прерванных запусков
powershell -NoProfile -Command "Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter comfy_inst_* | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue" >nul 2>&1
call :fx_init
call :fx_intro

:: =======================================
:: ГЛОБАЛЬНЫЕ НАСТРОЙКИ  (версии меняются здесь)
:: =======================================
call :set_root "%BASE_DIR%"
call :trace "START installer ROOT=%ROOT% args=%ORIG_ARGS%"
set "PYTHON_VERSION=3.12"
set "COMFYUI_REPO=https://github.com/Comfy-Org/ComfyUI.git"
set "MANAGER_REPO=https://github.com/Comfy-Org/ComfyUI-Manager.git"
if not defined COMFYUI_CHANNEL set "COMFYUI_CHANNEL=master"
set "GPU_DONE=0"
set "REINSTALL=0"
set "FFMPEG_UPDATE=0"

:: ПРОВЕРЕНО 2026-12-06 (PyPI / download.pytorch.org / GitHub releases):
::   torch 2.15.0 + torchvision 0.29.2 + torchaudio 2.11.1 на cu132 / cu134 (Windows, cp312)
::   torch 2.14.1 + torchvision 0.29.1 на cu130 / cu126
::   triton-windows 3.9.x для torch 2.15 (Triton 3.N = torch 2.N+6), ComfyUI 0.47.x
:: Последние проверенные связки (см. changelog). Колёсам CUDA 13.2 нужен драйвер 580+
:: (595+ для всех функций 13.2), запасной CUDA 12.6 - для старых драйверов/GPU.
set "TORCH_MAIN=2.15.0"
set "TV_MAIN=0.29.2"
set "TORCH_OLD=2.14.1"
set "TV_OLD=0.29.1"
set "TORCH_V128=2.11.0"
set "TV_V128=0.26.0"
set "MIRROR_STATUS=в этом запуске не проверялось"
set "PF_DISK=не проверялось"
set "PF_LP=не проверялось"
set "PF_PATH=не проверялось"
set "PF_NET=не проверялось"
set "LOCK_MODE=0"
set "LAUNCH_EXTRA="
if not defined INSTALLPY_TIMEOUT set "INSTALLPY_TIMEOUT=600"
if not defined RECONCILE_PKGS set "RECONCILE_PKGS=numpy opencv-python opencv-contrib-python opencv-python-headless httpx httpcore h11 anyio certifi idna transformers huggingface-hub huggingface_hub safetensors accelerate diffusers pillow protobuf tokenizers regex packaging filelock fsspec requests tqdm pyyaml typing-extensions typing_extensions"

:: Дополнительные зафиксированные пакеты
set "PYANNOTE_SPEC=pyannote.audio==4.2.0"
set "OPENCV_CAP=1"
set "OPENCV_SPEC=opencv-contrib-python<5"

:: Колёса SageAttention
set "SAGE2_URL=https://github.com/woct0rdho/SageAttention/releases/download/v2.2.0-windows.post6/sageattention-2.2.0+cu130torch2.10.0andhigher.post6-cp310-abi3-win_amd64.whl"
set "SAGE_FORK_BASE=https://github.com/mengqin/SageAttention/releases/download/20261130"

:: =======================================
:: НАСТРОЙКИ UV / GIT
:: =======================================
set UV_LINK_MODE=copy
set UV_SYSTEM_CERTS=true
set UV_SKIP_WHEEL_FILENAME_CHECK=1
set UV_HTTP_TIMEOUT=300
set UV_PYTHON_PREFERENCE=only-managed
set GIT_TERMINAL_PROMPT=0
set GIT_LFS_SKIP_SMUDGE=1
set LC_ALL=C
set PYTHONUTF8=1
echo [SYSTEM] uv настроен: link-mode=copy, только управляемый Python, ограничения для torch
echo.

if /i "%START_MODE%"=="reinstall" goto :reinstall
if /i "%START_MODE%"=="full" goto :full_install

:start_menu
cd /d "%ROOT%"
cls
echo ============================================
echo    C O M F Y U I  -  I N S T A L L E R  v2
echo ============================================
echo        [UV - PYTHON 3.12 - PYTORCH 2.15]
echo ============================================
echo.
echo [MENU] ВЫБЕРИТЕ ПУНКТ УСТАНОВКИ:
echo.
echo 1.  ПОЛНАЯ УСТАНОВКА [профиль железа + рекомендуемые варианты]
echo     [Нажмите 1 или Enter]
echo     На шаге нод выбор: встроенный список / файл nodes*.txt / чистая установка
echo     ^(только ComfyUI + ComfyUI-Manager, без нод^)
echo 2.  ПРЕДПРОВЕРКА + ПРОФИЛЬ ЖЕЛЕЗА [диск, длинные пути, интернет, GPU]
echo 3.  ПРОВЕРКА / УСТАНОВКА VISUAL C++ RUNTIME
echo 4.  УСТАНОВКА UV
echo 5.  УСТАНОВКА GIT [+ проверка git-зеркал]
echo 6.  КЛОНИРОВАНИЕ COMFYUI + MANAGER + FFMPEG
echo 7.  ВИРТУАЛЬНОЕ ОКРУЖЕНИЕ И PYTORCH [рекомендуемый или свой выбор]
echo     [Варианты: 1-полная установка, 2-восстановить Torch, 3-пропустить]
echo 8.  ДОПОЛНИТЕЛЬНЫЕ МОДУЛИ
echo 9.  УСТАНОВКА SAGEATTENTION [рекомендуемый или свой выбор]
echo 10. УСТАНОВКА TRITON [рекомендуемый или свой выбор]
echo 11. УСТАНОВКА И ОБНОВЛЕНИЕ НОД [по nodes.lock, если он есть]
echo 12. ЗАВИСИМОСТИ НОД [requirements.txt + install.py + reconcile]
echo 13. КОНФИГИ [config.ini Manager + yaml моделей + TAESD]
echo 14. [*] ОЧИСТКА СИСТЕМЫ [*]
echo 15. ОБНОВИТЬ ЗАПУСК [ComfyUI_Start.bat, TAESD, preview Manager]
echo 16. ОТЧЁТ + АВТОЗАПУСК
echo 17. ПЕРЕУСТАНОВКА COMFYUI [models, input, output, user сохраняются]
echo 18. ВЫХОД
echo --- сервис ---
echo 19. ЗАПИСАТЬ NODES.LOCK [nodes.lock = папка^|url^|коммит]
echo 20. ОБЩАЯ ПАПКА МОДЕЛЕЙ [extra_model_paths.yaml]
echo 21. ПРОВЕРКА GIT-ЗЕРКАЛ
echo 22. ОТЧЁТ ОБ УСТАНОВКЕ
echo 23. ПАПКИ: МОДЕЛИ, INPUT, OUTPUT, WORKFLOWS [выбор в окне Windows]
echo 24. СОХРАНИТЬ СПИСОК МОИХ НОД ^(скан custom_nodes^) -^> nodes_list.txt
echo 25. УСТАНОВИТЬ НОДЫ ИЗ СПИСКА [файл nodes*.txt / встроенный / чистая установка]
echo 26. ДОБАВИТЬ СВОИ НОДЫ ПО ССЫЛКАМ [открыть nodes_my.txt в Блокноте]
echo 27. БЕЗОПАСНОЕ ОБНОВЛЕНИЕ ЯДРА, UI И ШАБЛОНОВ COMFYUI [без нод и PyTorch]
echo 28. СОБРАТЬ ПРИМЕРЫ WORKFLOW ИЗ НОД [в workflows\_Examples_Nodes]
echo.
echo [*] ВНИМАНИЕ: пункт 14 чистит кэш UV - переустановка потом будет дольше.
echo     Ключи: /auto /reinstall /nostart /nofx /name:XYZ /lock /locked /latest
echo     Пункт 1 спросит имя папки ^(пусто = установка прямо здесь^).
echo.
set "CHOICE="
set /p CHOICE="ВВЕДИТЕ НОМЕР ПУНКТА (1 или Enter - полная установка): "

if "%CHOICE%"=="" set CHOICE=1
if "%CHOICE%"=="0" goto :quit0
if "%CHOICE%"=="1" goto :full_install_ask
if "%CHOICE%"=="19" goto :tool_lock
if "%CHOICE%"=="20" goto :tool_models
if "%CHOICE%"=="21" goto :tool_mirror
if "%CHOICE%"=="22" goto :tool_report
if "%CHOICE%"=="23" goto :tool_folders
if "%CHOICE%"=="24" goto :tool_scan_nodes
if "%CHOICE%"=="25" (
    call :select_root_existing
    goto :step_nodes
)
if "%CHOICE%"=="26" goto :tool_my_nodes
if "%CHOICE%"=="27" goto :tool_update_core
if "%CHOICE%"=="28" goto :tool_collect_workflows
:: отдельные пункты 6-16 работают с существующей установкой: сначала выбираем папку
if %CHOICE% geq 6 if %CHOICE% leq 16 call :select_root_existing
if "%CHOICE%"=="2" goto :step_cuda
if "%CHOICE%"=="3" goto :step_vc
if "%CHOICE%"=="4" goto :step_uv
if "%CHOICE%"=="5" goto :step_git
if "%CHOICE%"=="6" goto :step_comfyui
if "%CHOICE%"=="7" goto :step_venv
if "%CHOICE%"=="8" goto :step_modules
if "%CHOICE%"=="9" goto :step_sage
if "%CHOICE%"=="10" goto :step_triton
if "%CHOICE%"=="11" goto :step_nodes
if "%CHOICE%"=="12" goto :step_deps
if "%CHOICE%"=="13" goto :step_manager
if "%CHOICE%"=="14" goto :step_cleanup
if "%CHOICE%"=="15" goto :step_launcher
if "%CHOICE%"=="16" goto :step_autostart
if "%CHOICE%"=="17" goto :reinstall
if "%CHOICE%"=="18" goto :quit0

echo !C_R![ERROR]!C_Z! Неверный выбор. Попробуйте ещё раз.
timeout /t 2 >nul
goto :start_menu

:: =======================================
:: ПОЛНАЯ УСТАНОВКА
:: =======================================
:full_install_ask
:: имя папки спрашивается ДО выбора авторежима (авторежим вопросы пропускает)
call :select_root_new
call :folders_ask
echo.
echo Автоматический режим ставит всё с рекомендуемыми настройками и без вопросов.
choice /c YN /M "АВТОМАТИЧЕСКИ [Y] ИЛИ СПРАШИВАТЬ НА КАЖДОМ ШАГЕ [N]?"
if errorlevel 2 goto :full_install
set "AUTO=1"

:full_install
set "CHOICE=1"
set /a STEP=0
call :select_root_new
cd /d "%ROOT%"

:: =======================================
:: 2. ОПРЕДЕЛЕНИЕ GPU NVIDIA / ПРОВЕРКА CUDA
:: =======================================
:step_cuda
call :step_header 2 "ПРЕДПРОВЕРКА И ПРОФИЛЬ ЖЕЛЕЗА"
call :ask_yn "ЗАПУСТИТЬ ПРЕДПРОВЕРКУ И ОПРЕДЕЛЕНИЕ ЖЕЛЕЗА? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] определение GPU пропущено
    goto :skip_cuda_check
)

call :preflight
set "GPU_DONE=0"
call :detect_gpu
call :print_gpu_profile

:: Ручная замена по желанию (только интерактивно; профиль лишь РЕКОМЕНДУЕТ)
if "%AUTO%"=="1" goto :cuda_nvcc
if defined COMFY_GPU_GEN goto :cuda_nvcc
echo.
set "PA="
set /p PA="ПРИНЯТЬ ЭТОТ ПРОФИЛЬ? [Enter = принять, M = выбрать класс железа вручную]: "
if /i "!PA!"=="M" call :manual_gpu_profile
if /i "!PA!"=="M" call :print_gpu_profile

:cuda_nvcc
:: CUDA Toolkit НЕ нужен: колёса PyTorch содержат CUDA runtime, а
:: triton-windows несёт свой компилятор. Здесь проверка только для информации.
where nvcc >nul 2>&1
if errorlevel 1 (
    echo [INFO] CUDA Toolkit не установлен - это нормально, он не нужен.
) else (
    for /f "tokens=*" %%i in ('nvcc --version 2^>nul ^| findstr /C:"release"') do echo [INFO] найден CUDA Toolkit: %%i
)

:skip_cuda_check
cd /d "%ROOT%"
if "%CHOICE%"=="2" goto :menu_return_choice

:: =======================================
:: 3. VISUAL C++ RUNTIME (и необязательные Build Tools)
:: =======================================
:step_vc
call :step_header 3 "ПРОВЕРКА VISUAL C++ RUNTIME"
call :ask_yn "ПРОВЕРИТЬ И УСТАНОВИТЬ VISUAL C++? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] проверка Visual C++ пропущена
    goto :skip_vc_install
)

set "VC_OK=0"
reg query "HKLM\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64" /v Installed 2>nul | findstr /C:"0x1" >nul
if not errorlevel 1 set "VC_OK=1"

if "%VC_OK%"=="1" (
    echo !C_G![OK]!C_Z! Microsoft Visual C++ 2015-2022 x64 runtime установлен
) else (
    echo [INSTALL] Visual C++ 2015-2022 x64 runtime не найден - устанавливаю...
    call :have_winget
    if not errorlevel 1 winget install --id Microsoft.VCRedist.2015+.x64 -e --silent --accept-source-agreements --accept-package-agreements
    reg query "HKLM\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64" /v Installed 2>nul | findstr /C:"0x1" >nul
    if errorlevel 1 (
        echo [DOWNLOAD] winget недоступен или не сработал - беру официальный установщик Microsoft
        powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing 'https://aka.ms/vs/17/release/vc_redist.x64.exe' -OutFile '%TMPD%\vc_redist.x64.exe'"
        if exist "%TMPD%\vc_redist.x64.exe" start /wait "" "%TMPD%\vc_redist.x64.exe" /install /quiet /norestart
        del /q "%TMPD%\vc_redist.x64.exe" >nul 2>&1
    )
    reg query "HKLM\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64" /v Installed 2>nul | findstr /C:"0x1" >nul
    if errorlevel 1 (
        echo !C_Y![WARN]!C_Z! Не удалось подтвердить Visual C++ runtime. Если PyTorch не загрузится, поставьте вручную:
        echo        https://aka.ms/vs/17/release/vc_redist.x64.exe
    ) else (
        echo !C_G![OK]!C_Z! Visual C++ runtime установлен
    )
)

:: MSVC Build Tools: необязательно, только для нод, которые компилируют код из исходников.
:: Определяются через vswhere (cl.exe нет в PATH вне Developer Prompt).
:: Без winget официальный загрузчик Microsoft скачивается напрямую.
set "WANT_BT=0"
set "BT_OK=0"
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
call :bt_detect
if "%BT_OK%"=="1" goto :vc_bt_found
if "%INSTALL_BUILDTOOLS%"=="1" set "WANT_BT=1"
if "%AUTO%"=="1" goto :vc_bt_decided
echo.
echo [INFO] MSVC Build Tools не найдены. Они НЕОБЯЗАТЕЛЬНЫ ^(около 3-6 ГБ, 10-30 мин^).
echo        ComfyUI и большинство нод работают без них. Лишь немногие ноды компилируют код
echo        из исходников и требуют компилятор C++. Пропуск НЕ ломает установку.
echo        Установить вручную позже: https://visualstudio.microsoft.com/visual-cpp-build-tools/
echo        ^(или Visual Studio Community^) - отметьте нагрузку "Desktop development with C++" ^(Разработка классических приложений на C++^).
choice /c NY /M "УСТАНОВИТЬ MSVC BUILD TOOLS СЕЙЧАС? (N - пропустить, рекомендуется / Y - да)"
if not errorlevel 2 goto :vc_bt_decided
set "WANT_BT=1"
:vc_bt_decided
if not "%WANT_BT%"=="1" goto :vc_bt_skip
echo [INSTALL] MSVC Build Tools ^(нагрузка: Desktop development with C++^) - это может занять 10-30 минут...
call :have_winget
if errorlevel 1 goto :vc_bt_direct
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-source-agreements --accept-package-agreements --override "--quiet --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
call :bt_detect
if "%BT_OK%"=="1" goto :vc_bt_check
:vc_bt_direct
echo [DOWNLOAD] Использую официальный установщик Build Tools от Microsoft ^(winget не нужен^)
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing 'https://aka.ms/vs/17/release/vs_BuildTools.exe' -OutFile '%TMPD%\vs_BuildTools.exe'"
if exist "%TMPD%\vs_BuildTools.exe" start /wait "" "%TMPD%\vs_BuildTools.exe" --quiet --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended
del /q "%TMPD%\vs_BuildTools.exe" >nul 2>&1
call :bt_detect
:vc_bt_check
if "%BT_OK%"=="1" goto :vc_bt_found
echo !C_Y![WARN]!C_Z! MSVC Build Tools не подтверждены - установка продолжается без них.
echo        Поставьте вручную, если какая-то нода попросит компилятор C++:
echo        https://visualstudio.microsoft.com/visual-cpp-build-tools/  -  "Desktop development with C++"
goto :vc_bt_done
:vc_bt_found
echo !C_G![OK]!C_Z! MSVC Build Tools ^(компилятор C++^) найдены
goto :vc_bt_done
:vc_bt_skip
echo [SKIP] MSVC Build Tools не установлены - это необязательно, установка продолжается
:vc_bt_done

:skip_vc_install
cd /d "%ROOT%"
if "%CHOICE%"=="3" goto :menu_return_choice

:: =======================================
:: 4. УСТАНОВКА UV
:: =======================================
:step_uv
call :step_header 4 "УСТАНОВКА И ОБНОВЛЕНИЕ UV"
call :ask_yn "УСТАНОВИТЬ/ОБНОВИТЬ UV? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] установка UV пропущена
    goto :skip_uv_install
)

call :refresh_uv_path
uv --version >nul 2>&1
if errorlevel 1 (
    echo [INSTALL] Скачиваю и устанавливаю uv с astral.sh...
    powershell -NoProfile -ExecutionPolicy Bypass -c "irm https://astral.sh/uv/install.ps1 | iex" >nul 2>&1
    call :refresh_uv_path
    uv --version >nul 2>&1
    if errorlevel 1 (
        echo !C_Y![WARN]!C_Z! Официальный установщик не сработал, пробую winget...
        call :have_winget
        if not errorlevel 1 winget install --id astral-sh.uv -e --silent --accept-source-agreements --accept-package-agreements
        call :refresh_uv_path
    )
) else (
    echo [SYSTEM] Обновляю uv ^(uv self update^)...
    uv self update >nul 2>&1
)

uv --version >nul 2>&1
if errorlevel 1 (
    call :die "Не удалось установить uv"
    goto :abort
)
for /f "tokens=*" %%i in ('uv --version') do set UV_VERSION=%%i
echo !C_G![OK]!C_Z! uv готов - !UV_VERSION!

:skip_uv_install
cd /d "%ROOT%"
if "%CHOICE%"=="4" goto :menu_return_choice

:: =======================================
:: 5. УСТАНОВКА GIT
:: =======================================
:step_git
call :step_header 5 "ПРОВЕРКА GIT И GIT-ЗЕРКАЛ"
call :ask_yn "ПРОВЕРИТЬ И УСТАНОВИТЬ GIT? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] проверка Git пропущена
    goto :skip_git_install
)

call :refresh_git_path
git --version >nul 2>&1
if errorlevel 1 (
    echo [INSTALL] Git не найден, устанавливаю...
    call :have_winget
    if not errorlevel 1 winget install --id Git.Git -e --silent --accept-source-agreements --accept-package-agreements
    call :refresh_git_path
    git --version >nul 2>&1
    if errorlevel 1 (
        echo [DOWNLOAD] winget недоступен или не сработал - скачиваю последний Git for Windows с GitHub
        powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $u=$null; try { $p=Invoke-WebRequest -UseBasicParsing 'https://github.com/git-for-windows/git/releases/latest' -Headers @{'User-Agent'='comfy-installer'}; if($p.BaseResponse.ResponseUri){$f=$p.BaseResponse.ResponseUri.AbsoluteUri}else{$f=$p.BaseResponse.RequestMessage.RequestUri.AbsoluteUri}; $t=$f.Split('/')[-1]; $h=(Invoke-WebRequest -UseBasicParsing ('https://github.com/git-for-windows/git/releases/expanded_assets/'+$t) -Headers @{'User-Agent'='comfy-installer'}).Content; $m=[regex]::Match($h,'href=.(/git-for-windows/git/releases/download/[^\x22\x27]*Git-[0-9.]*-64-bit\.exe)'); if($m.Success){$u='https://github.com'+$m.Groups[1].Value} } catch {}; if(-not $u){throw 'Git installer URL not found'}; Invoke-WebRequest -UseBasicParsing $u -OutFile '%TMPD%\git-installer.exe'"
        if exist "%TMPD%\git-installer.exe" (
            start /wait "" "%TMPD%\git-installer.exe" /VERYSILENT /NORESTART /SP-
            del /q "%TMPD%\git-installer.exe" >nul 2>&1
        )
        call :refresh_git_path
    )
)

git --version >nul 2>&1
if errorlevel 1 (
    call :die "Git установился некорректно. Поставьте его с https://git-scm.com/download/win"
    goto :abort
)
for /f "tokens=*" %%i in ('git --version') do set GIT_VERSION=%%i
echo !C_G![OK]!C_Z! Git готов - !GIT_VERSION!
git config --global core.longpaths true >nul 2>&1
call :ensure_git_lfs_skip
call :git_mirror_check

:skip_git_install
cd /d "%ROOT%"
if "%CHOICE%"=="5" goto :menu_return_choice

:: =======================================
:: 6. КЛОНИРОВАНИЕ COMFYUI + MANAGER + FFMPEG
:: =======================================
:step_comfyui
call :step_header 6 "КЛОНИРОВАНИЕ ИЛИ ОБНОВЛЕНИЕ COMFYUI, MANAGER И FFMPEG"
call :ask_yn "КЛОНИРОВАТЬ/ОБНОВИТЬ COMFYUI, MANAGER И FFMPEG? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] клонирование и установка ffmpeg пропущены
    goto :skip_comfyui_install
)

call :refresh_git_path
git --version >nul 2>&1
if errorlevel 1 (
    call :die "Git не установлен - сначала выполните пункт 5"
    goto :abort
)

cd /d "%ROOT%"
if not exist "ComfyUI\main.py" (
    echo [SYSTEM] Клонирую репозиторий ComfyUI...
    git clone "%COMFYUI_REPO%" ComfyUI
    if errorlevel 1 (
        echo !C_R![ERROR]!C_Z! Клонирование не удалось, ещё одна попытка...
        git clone "%COMFYUI_REPO%" ComfyUI
        if errorlevel 1 (
            call :die "Не удалось клонировать репозиторий ComfyUI"
            goto :abort
        )
    )
    echo !C_G![OK]!C_Z! Репозиторий ComfyUI склонирован
    cd /d "%ROOT%ComfyUI"
    call :comfy_sync
    cd /d "%ROOT%"
) else (
    echo [SYSTEM] ComfyUI найден, синхронизирую код...
    cd /d "%ROOT%ComfyUI"
    call :comfy_sync
    cd /d "%ROOT%"
)

echo.
echo [SYSTEM] Проверяю ComfyUI-Manager...
if not exist "ComfyUI\custom_nodes" mkdir "ComfyUI\custom_nodes" >nul 2>&1
if not exist "ComfyUI\custom_nodes\ComfyUI-Manager\.git" (
    if exist "ComfyUI\custom_nodes\ComfyUI-Manager" (
        echo [INFO] ComfyUI-Manager есть, но без git - оставляю как есть
    ) else (
        echo [INSTALL] Клонирую ComfyUI-Manager...
        git clone "%MANAGER_REPO%" "ComfyUI\custom_nodes\ComfyUI-Manager" >nul 2>&1
        if errorlevel 1 (
            echo !C_R![ERROR]!C_Z! Не удалось клонировать ComfyUI-Manager
        ) else (
            echo !C_G![OK]!C_Z! ComfyUI-Manager установлен
        )
    )
) else (
    echo [SYSTEM] ComfyUI-Manager найден, обновляю...
    git -C "ComfyUI\custom_nodes\ComfyUI-Manager" pull --ff-only >nul 2>&1
    if errorlevel 1 (
        echo !C_Y![WARN]!C_Z! Обновление ComfyUI-Manager не удалось - продолжаю
    ) else (
        echo !C_G![OK]!C_Z! ComfyUI-Manager актуален
    )
)

echo.
echo [SYSTEM] Проверяю FFmpeg...
call :ensure_ffmpeg

:skip_comfyui_install
cd /d "%ROOT%"
if "%CHOICE%"=="6" goto :menu_return_choice

:: =======================================
:: 7. ВИРТУАЛЬНОЕ ОКРУЖЕНИЕ И PYTORCH
:: =======================================
:step_venv
call :step_header 7 "ВИРТУАЛЬНОЕ ОКРУЖЕНИЕ И PYTORCH"
call :detect_gpu
call :print_gpu_profile

if "%AUTO%"=="1" goto :venv_auto_pick
echo ================================================
echo   1. Полная установка ^(новое окружение + PyTorch + зависимости ComfyUI^)
echo   2. Только восстановить PyTorch ^(окружение остаётся, torch перезакрепляется^)
echo   3. Пропустить этот шаг
echo ================================================
echo.
choice /c 123 /M "ВЫБЕРИТЕ ДЕЙСТВИЕ (1,2,3): "
if errorlevel 3 goto :venv_skip
if errorlevel 2 goto :restore_torch_only
goto :full_venv_install

:venv_auto_pick
:: Автоматически: новое окружение, если его нет (или при переустановке), иначе оставить и перезакрепить torch.
if "%REINSTALL%"=="1" goto :full_venv_install
if not exist "%VENV_PY%" goto :full_venv_install
echo [AUTO] Найдено существующее окружение - оставляю его и перезакрепляю PyTorch
goto :restore_torch_only

:venv_skip
echo [SKIP] установка окружения и PyTorch пропущена
goto :skip_venv_install

:full_venv_install
cd /d "%ROOT%"
uv --version >nul 2>&1
if errorlevel 1 (
    call :die "uv не найден - сначала выполните пункт 4"
    goto :abort
)
if not exist "ComfyUI\requirements.txt" (
    call :die "ComfyUI ещё не склонирован - сначала выполните пункт 6"
    goto :abort
)
set "UV_PYTHON="
set "UV_CONSTRAINT="
set "VENV_ACTIVE=0"
echo [SYSTEM] Устанавливаю управляемый Python %PYTHON_VERSION% через uv...
uv python install %PYTHON_VERSION%
if errorlevel 1 (
    call :die "uv python install завершился с ошибкой"
    goto :abort
)
echo [SYSTEM] Создаю виртуальное окружение ^(uv venv --clear^) с Python %PYTHON_VERSION%...
uv venv "%VENV_DIR%" --python %PYTHON_VERSION% --seed --clear
if errorlevel 1 (
    call :die "uv venv не сработал - ComfyUI ещё запущен? Закройте его и повторите"
    goto :abort
)
echo !C_G![OK]!C_Z! Виртуальное окружение создано

:restore_torch_only
cd /d "%ROOT%"
call :use_venv
if errorlevel 1 (
    call :die "Виртуальное окружение не найдено - выберите полную установку"
    goto :abort
)
:: torch ставится БЕЗ старого файла ограничений
set "UV_CONSTRAINT="
if exist "%CONSTRAINTS%" del /q "%CONSTRAINTS%" >nul 2>&1
call :torch_choose

:: ============================================
:: PyTorch (uv --torch-backend сам выбирает нужный индекс)
:: ============================================
echo.
echo [SYSTEM] Устанавливаю PyTorch !TORCH_DESC! для !GPU_GEN! ^(uv pip install^)...
uv pip install --reinstall-package torch --reinstall-package torchvision --reinstall-package torchaudio !TORCH_PKGS! !TORCH_ARGS!
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Установка PyTorch не удалась
    call :die "Установка PyTorch не удалась - проверьте интернет и повторите пункт 7"
    goto :abort
)
echo !C_G![OK]!C_Z! PyTorch установлен
call :write_constraints

:: ============================================
:: mslk (нативные ядра для xformers/PyTorch на CUDA 13)
:: ============================================
echo [SYSTEM] Устанавливаю mslk из индекса PyTorch %TORCH_CU%...
uv pip install -U mslk --index-url https://download.pytorch.org/whl/%TORCH_CU%
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! mslk недоступен для %TORCH_CU% - attention работает через SDPA, это нормально
) else (
    echo !C_G![OK]!C_Z! mslk установлен
)

echo [SYSTEM] Устанавливаю зависимости ComfyUI...
uv pip install -r "ComfyUI\requirements.txt"
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Установка зависимостей ComfyUI не удалась
) else (
    echo !C_G![OK]!C_Z! Зависимости ComfyUI установлены
)

if exist "ComfyUI\manager_requirements.txt" (
    echo [SYSTEM] Устанавливаю pip-версию ComfyUI-Manager...
    uv pip install -r "ComfyUI\manager_requirements.txt"
    if errorlevel 1 (
        echo !C_Y![WARN]!C_Z! Установка зависимостей Manager не удалась
    ) else (
        echo !C_G![OK]!C_Z! Manager установлен
    )
)
call :verify_torch

:skip_venv_install
cd /d "%ROOT%"
if "%CHOICE%"=="7" goto :menu_return_choice

:: =======================================
:: 8. ДОПОЛНИТЕЛЬНЫЕ МОДУЛИ
:: =======================================
:step_modules
call :step_header 8 "ДОПОЛНИТЕЛЬНЫЕ МОДУЛИ"
call :ask_yn "УСТАНОВИТЬ ДОПОЛНИТЕЛЬНЫЕ МОДУЛИ? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] установка доп. модулей пропущена
    goto :skip_modules_install
)

call :detect_gpu
call :use_venv
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Виртуальное окружение не найдено - сначала выполните пункт 7
    goto :skip_modules_install
)
call :ensure_constraints
if "%TORCH_CU%"=="" set "TORCH_CU=cu132"

echo [SYSTEM] Устанавливаю доп. библиотеки ^(torch защищён файлом %CONSTRAINTS%^)...
echo.

echo [PACK 1/7] opencv-contrib, transformers, omegaconf, onnx, onnxruntime-gpu
uv pip install "%OPENCV_SPEC%" transformers omegaconf onnx onnxruntime-gpu
if errorlevel 1 (echo !C_Y![WARN]!C_Z! PACK 1/7 - с ошибками) else (echo !C_G![OK]!C_Z! PACK 1/7 установлен)
echo.

echo [PACK 2/7] segment-anything, transparent-background, controlnet-aux
uv pip install segment-anything transparent-background controlnet-aux
if errorlevel 1 (echo !C_Y![WARN]!C_Z! PACK 2/7 - с ошибками) else (echo !C_G![OK]!C_Z! PACK 2/7 установлен)
echo.

echo [PACK 3/7] ultralytics, mediapipe, insightface
uv pip install ultralytics mediapipe insightface
if errorlevel 1 (echo !C_Y![WARN]!C_Z! PACK 3/7 - с ошибками) else (echo !C_G![OK]!C_Z! PACK 3/7 установлен)
echo.

echo [PACK 4/7] safetensors, accelerate, huggingface_hub, hf_xet, pillow-heif, pyyaml, requests
uv pip install safetensors accelerate huggingface_hub hf_xet pillow-heif pyyaml requests
if errorlevel 1 (echo !C_Y![WARN]!C_Z! PACK 4/7 - с ошибками) else (echo !C_G![OK]!C_Z! PACK 4/7 установлен)
echo.

echo [PACK 5/7] nvidia-vfx, torchlanc, imageio-ffmpeg, nvidia-ml-py
uv pip install nvidia-vfx torchlanc imageio-ffmpeg nvidia-ml-py
if errorlevel 1 (echo !C_Y![WARN]!C_Z! PACK 5/7 - с ошибками) else (echo !C_G![OK]!C_Z! PACK 5/7 установлен)
echo.

echo [PACK 6/7] gguf, piexif, blend_modes
uv pip install gguf piexif blend_modes
if errorlevel 1 (echo !C_Y![WARN]!C_Z! PACK 6/7 - с ошибками) else (echo !C_G![OK]!C_Z! PACK 6/7 установлен)
echo.

echo [PACK 7/7] pyannote.audio, audiotsm, soundfile, GigaAM, вспомогательные библиотеки
uv pip install "%PYANNOTE_SPEC%" audiotsm soundfile einops lightning-utilities pytorch-lightning torchmetrics hydra-core sentencepiece
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! PACK 7/7 базовые пакеты - с ошибками
) else (
    uv pip install --no-deps git+https://github.com/salute-developers/GigaAM.git
    if errorlevel 1 (echo !C_Y![WARN]!C_Z! GigaAM не установился) else (echo !C_G![OK]!C_Z! PACK 7/7 установлен)
)
echo.

:: Устаревший пакет: пакеты 2022 года, собирают basicsr из исходников и часто ломаются с новым torchvision.
set "WANT_LEGACY=0"
if "%INSTALL_LEGACY%"=="1" set "WANT_LEGACY=1"
if "%AUTO%"=="1" goto :legacy_decided
echo [LEGACY] realesrgan + gfpgan не поддерживаются с 2022 года и часто не работают с современным PyTorch.
choice /c NY /M "УСТАНОВИТЬ УСТАРЕВШИЙ ПАКЕТ? (N - нет, рекомендуется / Y - да)"
if not errorlevel 2 goto :legacy_decided
set "WANT_LEGACY=1"
:legacy_decided
if "%WANT_LEGACY%"=="1" (
    echo [PACK LEGACY] realesrgan, gfpgan
    uv pip install realesrgan gfpgan
    if errorlevel 1 (echo !C_Y![WARN]!C_Z! LEGACY-пакет не установился - ноды, которым он нужен, работать не будут) else (echo !C_G![OK]!C_Z! LEGACY-пакет установлен)
)

call :fix_onnxruntime
echo !C_G![OK]!C_Z! Доп. модули установлены

:skip_modules_install
cd /d "%ROOT%"
if "%CHOICE%"=="8" goto :menu_return_choice

:: =======================================
:: 9. УСТАНОВКА SAGEATTENTION
:: =======================================
:step_sage
call :step_header 9 "УСТАНОВКА SAGEATTENTION"
call :detect_gpu
call :use_venv
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Виртуальное окружение не найдено - сначала выполните пункт 7
    goto :skip_sage_install
)
call :detect_torch
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! PyTorch не установлен в окружении - сначала выполните пункт 7
    goto :skip_sage_install
)
call :sage_rec
echo [INFO] Установлен torch: !TORCH_INSTALLED!   Класс GPU: %GPU_GEN%   Рекомендуется: %SAGE_MODE%

echo !T_CU! | findstr /B /C:"cu13" >nul
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! колёса SageAttention здесь собраны под CUDA 13 ^(а torch - !T_CU!^)
    if "%AUTO%"=="1" (
        echo [SKIP] Автоматический режим пропускает SageAttention для этой сборки torch
        goto :skip_sage_install
    )
)

if "%AUTO%"=="1" goto :sage_auto
call :sage_prompt
goto :sage_do

:sage_auto
set "SAGE_PICK="
if /i "%SAGE_MODE%"=="2+3" set "SAGE_PICK=4"
if /i "%SAGE_MODE%"=="2" set "SAGE_PICK=2"
if /i "%SAGE_MODE%"=="none" set "SAGE_PICK=5"
if not defined SAGE_PICK set "SAGE_PICK=2"

:sage_do
set "SAGE_TAG=!T_CU!torch!T_MAJ!!T_MIN!!T_PAT!"
if "!SAGE_PICK!"=="5" (
    echo [SKIP] установка SageAttention пропущена
    goto :skip_sage_install
)
if "!SAGE_PICK!"=="2" call :install_sage2
if "!SAGE_PICK!"=="3" call :install_sage2_fork
if "!SAGE_PICK!"=="1" call :install_sage3
if "!SAGE_PICK!"=="4" (
    call :install_sage2
    call :install_sage3
)

:skip_sage_install
cd /d "%ROOT%"
if "%CHOICE%"=="9" goto :menu_return_choice

:: =======================================
:: 10. УСТАНОВКА TRITON
:: =======================================
:step_triton
call :step_header 10 "УСТАНОВКА TRITON"
call :detect_gpu
call :use_venv
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Виртуальное окружение не найдено - сначала выполните пункт 7
    goto :skip_triton_install
)
call :detect_torch
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! PyTorch не установлен в окружении - сначала выполните пункт 7
    goto :skip_triton_install
)

:: PyTorch 2.N требует Triton 3.(N-6): 2.13-3.7, 2.14-3.8, 2.15-3.9
set /a TRI_MIN=T_MIN-6
set /a TRI_CAP=TRI_MIN+1
set "TRITON_SPEC=triton-windows<3.!TRI_CAP!"
echo [INFO] torch !TORCH_INSTALLED! требует Triton 3.!TRI_MIN!  -  класс GPU: %GPU_GEN%  -  рекомендуется: %TRITON_MODE%

set "TRI_PICK=1"
if "%AUTO%"=="1" goto :triton_auto
echo   1. Установить !TRITON_SPEC! ^(подходит к вашему torch^)
echo   2. Установить triton-windows^<3.3 ^(единственная ветка с поддержкой RTX 20xx/GTX 16xx - может не подойти к torch^)
echo   3. Пропустить
call :triton_prompt
goto :triton_do

:triton_auto
if /i "%TRITON_MODE%"=="none" set "TRI_PICK=3"
if /i "%TRITON_MODE%"=="legacy" set "TRI_PICK=3"

:triton_do
if "!TRI_PICK!"=="3" (
    echo [SKIP] установка Triton пропущена
    goto :skip_triton_install
)
uv pip uninstall triton triton-windows >nul 2>&1
if "!TRI_PICK!"=="1" uv pip install --upgrade "!TRITON_SPEC!"
if "!TRI_PICK!"=="2" uv pip install --upgrade "triton-windows<3.3"
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! Triton не установлен - продолжаю без него
) else (
    echo !C_G![OK]!C_Z! Triton установлен
)

:skip_triton_install
cd /d "%ROOT%"
if "%CHOICE%"=="10" goto :menu_return_choice

:: =======================================
:: 11. УСТАНОВКА И ОБНОВЛЕНИЕ НОД
:: =======================================
:step_nodes
call :step_header 11 "УСТАНОВКА И ОБНОВЛЕНИЕ НОД"
call :ensure_git_lfs_skip
call :ask_yn "УСТАНОВИТЬ И ОБНОВИТЬ НОДЫ? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] установка нод пропущена
    goto :skip_node_update
)

cd /d "%ROOT%"
call :refresh_git_path

if not exist "ComfyUI" (
    echo !C_R![ERROR]!C_Z! ComfyUI не найден. Сначала выполните пункт 6.
    goto :skip_node_update
)

if not exist "ComfyUI\custom_nodes" mkdir "ComfyUI\custom_nodes" >nul 2>&1

:: Режим переустановки: локальные правки каждой git-ноды сохраняются как patch, затем файлы сбрасываются.
if not "%REINSTALL%"=="1" goto :nodes_prepass_done
if not exist "%BACKUP_DIR%\node_patches" mkdir "%BACKUP_DIR%\node_patches" >nul 2>&1
for /d %%d in ("%ROOT%ComfyUI\custom_nodes\*") do (
    if exist "%%d\.git" (
        git -C "%%d" diff --quiet >nul 2>&1
        if errorlevel 1 (
            echo [BACKUP] Локальные изменения в %%~nxd сохранены как patch
            git -C "%%d" diff > "%BACKUP_DIR%\node_patches\%%~nxd.patch" 2>nul
            git -C "%%d" reset --hard >nul 2>&1
        )
    )
)
:nodes_prepass_done

echo [SYSTEM] Начинаю установку/обновление нод...

:: Список нод: "ПАПКА|URL_РЕПО" (ПАПКА = имя папки в custom_nodes)
:: Самописные ноды без публичного репозитория в список не входят (ComfyUI-MiniMax-H3-ModelSheet)
set /a INSTALLED=0
set /a UPDATED=0
set /a FAILED=0
set /a SKIPPED=0
set /a NOGIT=0

cd /d "%ROOT%ComfyUI\custom_nodes"

call :lock_detect
if "%LOCK_MODE%"=="1" (
    call :nodes_from_lock
    goto :nodes_lock_done
)
call :ensure_logdir
set "CLONELOG=%LOGDIR%\node_clone_failed.txt"
if exist "%CLONELOG%" del /q "%CLONELOG%" >nul 2>&1
set /a NODE_I=0
set /a NODES_TOTAL=211

set "NODE_SRC=builtin"
call :node_source_choose
if /i "!NODE_SRC!"=="clean" goto :nodes_clean
if /i "!NODE_SRC!"=="file" goto :nodes_builtin_done
for %%e in (
    "aetherscale|https://github.com/vizart-vj/ComfyUI-AetherScale.git"
    "ausboss-nodes|https://github.com/ausboss/ComfyUI-AusBoss.git"
    "basic_data_handling|https://github.com/StableLlama/ComfyUI-basic_data_handling.git"
    "bfsnodes|https://github.com/alisson-anjos/ComfyUI-BFSNodes.git"
    "cg-image-filter|https://github.com/chrisgoringe/cg-image-filter.git"
    "civitai-updater|https://github.com/gregory-richard/comfyui-civitai-updater.git"
    "comfy-gimm-vfi|https://github.com/Mattabyte/ComfyUI-GIMM-VFI.git"
    "comfy-image-saver|https://github.com/giriss/comfy-image-saver.git"
    "ComfyLiterals|https://github.com/M1kep/ComfyLiterals.git"
    "ComfyMath|https://github.com/evanspearman/ComfyMath.git"
    "comfyui-admotiondirector|https://github.com/kijai/ComfyUI-ADMotionDirector.git"
    "comfyui-advanced-controlnet|https://github.com/Kosinkadink/ComfyUI-Advanced-ControlNet.git"
    "comfyui-AGSoft|https://github.com/Art-xmaster/comfyui-AGSoft.git"
    "comfyui-all-on-one-image-generation-node|https://github.com/helto4real/comfyui-all-on-one-image-generation-node.git"
    "Comfyui-Anima-Regional-Conditioning|https://github.com/Sen-sou/Comfyui-Anima-Regional-Conditioning.git"
    "ComfyUI-AutoCropFaces|https://github.com/liusida/ComfyUI-AutoCropFaces.git"
    "ComfyUI-BETA-Helpernodes|https://github.com/Burgstall-labs/ComfyUI-BETA-Helpernodes.git"
    "ComfyUI-bleh|https://github.com/blepping/ComfyUI-bleh.git"
    "ComfyUI-ByAE-IdeogramTools|https://github.com/by-ae/ComfyUI-ByAE-IdeogramTools.git"
    "ComfyUI-CameraPack|https://github.com/PozzettiAndrea/ComfyUI-CameraPack.git"
    "comfyui-ccsr|https://github.com/kijai/ComfyUI-CCSR.git"
    "ComfyUI-Chibi-Nodes|https://github.com/chibiace/ComfyUI-Chibi-Nodes.git"
    "ComfyUI-Conditioning-Rebalance|https://github.com/nova452/Rebalance-Pack.git"
    "ComfyUI-Contextual-SAM2|https://github.com/MicheleGuidi/ComfyUI-Contextual-SAM2.git"
    "ComfyUI-Crystools|https://github.com/crystian/ComfyUI-Crystools.git"
    "comfyui-custom-scripts|https://github.com/pythongosssss/ComfyUI-Custom-Scripts.git"
    "ComfyUI-DaSiWa-Nodes|https://github.com/darksidewalker/ComfyUI-DaSiWa-Nodes.git"
    "comfyui-depthanythingv2|https://github.com/kijai/ComfyUI-DepthAnythingV2.git"
    "ComfyUI-DepthAnythingV3|https://github.com/PozzettiAndrea/ComfyUI-DepthAnythingV3.git"
    "comfyui-detail-daemon|https://github.com/Jonseed/ComfyUI-Detail-Daemon.git"
    "ComfyUI-DistorchMemoryManager|https://github.com/ussoewwin/ComfyUI-DistorchMemoryManager.git"
    "ComfyUI-DLSS5-Enhancer|https://github.com/Blueforcer/ComfyUI-DLSS5-Enhancer.git"
    "comfyui-dynamicrafterwrapper|https://github.com/kijai/ComfyUI-DynamiCrafterWrapper.git"
    "ComfyUI-DyPE|https://github.com/wildminder/ComfyUI-DyPE.git"
    "comfyui-easy-sam3|https://github.com/yolain/ComfyUI-Easy-Sam3.git"
    "ComfyUI-Easy-Use|https://github.com/yolain/ComfyUI-Easy-Use.git"
    "comfyui-fantastic-loras|https://github.com/Adudeguyman/comfyui_fantastic-loras.git"
    "comfyui-fl-yue2|https://github.com/filliptm/ComfyUI-FL-YuE2.git"
    "ComfyUI-FlashVSR-Plus-Tiled|https://github.com/hdmotionpersonal/ComfyUI-FlashVSR-Plus-Tiled.git"
    "comfyui-florence2|https://github.com/kijai/ComfyUI-Florence2.git"
    "ComfyUI-FluxTrainer|https://github.com/kijai/ComfyUI-FluxTrainer.git"
    "ComfyUI-Frame-Interpolation|https://github.com/Fannovel16/ComfyUI-Frame-Interpolation.git"
    "ComfyUI-GeometryPack|https://github.com/PozzettiAndrea/ComfyUI-GeometryPack.git"
    "ComfyUI-GGUF|https://github.com/city96/ComfyUI-GGUF.git"
    "comfyui-gigaam|https://github.com/orex2121/ComfyUI-GigaAM.git"
    "comfyui-googletrans|https://github.com/sweetndata/ComfyUI-googletrans.git"
    "comfyui-h3-audiorefine|https://github.com/Adudeguyman/ComfyUI-H3-AudioRefine.git"
    "comfyui-h3-facerefine|https://github.com/Carasibana/ComfyUI-H3-FaceRefine.git"
    "comfyui-h3-funcontrol|https://github.com/wyzborrero/ComfyUI-H3-FunControl.git"
    "ComfyUI-H3-LongForge-NodePack|https://github.com/AIBOB1199/ComfyUI-H3-LongForge-NodePack.git"
    "ComfyUI-H3-Motion-Context-MultiRef|https://github.com/seitanism/ComfyUI-H3-Motion-Context-MultiRef.git"
    "ComfyUI-H3-PowerLoraStack|https://github.com/cicalooo/ComfyUI-H3-PowerLoraStack.git"
    "comfyui-h3-project-suite|https://github.com/Adudeguyman/ComfyUI-H3-Project-Suite.git"
    "comfyui-hicache|https://github.com/Archerkattri/ComfyUI-HiCache.git"
    "comfyui-hunyuan3dwrapper|https://github.com/kijai/ComfyUI-Hunyuan3DWrapper.git"
    "ComfyUI-HunyuanVideo-Foley|https://github.com/railep/ComfyUI-HunyuanVideo-Foley.git"
    "ComfyUI-HunyuanVideoWrapper|https://github.com/kijai/ComfyUI-HunyuanVideoWrapper.git"
    "comfyui-hyperflow-h3|https://github.com/Adudeguyman/ComfyUI-HyperFlow-H3.git"
    "comfyui-identity-forge|https://github.com/EnragedAntelope/comfyui-identity-forge.git"
    "comfyui-if_videoprompts|https://github.com/if-ai/ComfyUI-IF_VideoPrompts.git"
    "comfyui-image-saver|https://github.com/alexopus/ComfyUI-Image-Saver.git"
    "comfyui-impact-pack|https://github.com/ltdrdata/ComfyUI-Impact-Pack.git"
    "comfyui-impact-subpack|https://github.com/ltdrdata/ComfyUI-Impact-Subpack.git"
    "comfyui-inpaint-cropandstitch|https://github.com/lquesada/ComfyUI-Inpaint-CropAndStitch.git"
    "comfyui-inpaint-nodes|https://github.com/Acly/comfyui-inpaint-nodes.git"
    "comfyui-inpaintcanvas|https://github.com/DenRakEiw/ComfyUI-InpaintCanvas.git"
    "comfyui-inspire-pack|https://github.com/ltdrdata/ComfyUI-Inspire-Pack.git"
    "comfyui-itools|https://github.com/MohammadAboulEla/ComfyUI-iTools.git"
    "comfyui-jakeupgrade|https://github.com/jakechai/ComfyUI-JakeUpgrade.git"
    "ComfyUI-JoyCaption|https://github.com/1038lab/ComfyUI-JoyCaption.git"
    "ComfyUI-KandinskySR|https://github.com/PedroMarinhoDev/ComfyUI-KandinskySR.git"
    "comfyui-kjnodes|https://github.com/kijai/ComfyUI-KJNodes.git"
    "comfyui-kolors-mz|https://github.com/MinusZoneAI/ComfyUI-Kolors-MZ.git"
    "comfyui-krea-moodboards|https://github.com/Andro-Meta/ComfyUI-Krea-Moodboards.git"
    "comfyui-krea2-controlnet|https://github.com/facok/comfyui-krea2-controlnet.git"
    "comfyui-krea2-ostris-edit|https://github.com/ostris/ComfyUI-Krea2-Ostris-Edit.git"
    "ComfyUI-Krea2-StyleTransfer|https://github.com/jieg9341-lab/ComfyUI-Krea2-StyleTransfer.git"
    "comfyui-krea2-text-encoder|https://github.com/ethanfel/ComfyUI-Krea2TextEncoder.git"
    "comfyui-krea2edit|https://github.com/lbouaraba/comfyui-krea2edit.git"
    "ComfyUI-Krea2Moodboard|https://github.com/TdogCreations/ComfyUI-Krea2Moodboard.git"
    "comfyui-ksr-unofficial|https://github.com/the-aSak/ComfyUI-KSR-Unofficial.git"
    "comfyui-kwaikolorswrapper|https://github.com/kijai/ComfyUI-KwaiKolorsWrapper.git"
    "comfyui-latent-tiled-pid|https://github.com/BennyDaBall930/ComfyUI-Latent-Tiled-PiD.git"
    "ComfyUI-LBMWrapper|https://github.com/kijai/ComfyUI-LBMWrapper.git"
    "comfyui-lcs|https://github.com/facok/ComfyUI-LCS.git"
    "ComfyUI-LLM-text-processor|https://github.com/KingManiya/ComfyUI-LLM-text-processor.git"
    "ComfyUI-LoadVideoCrop|https://github.com/domg73/ComfyUI-LoadVideoCrop.git"
    "comfyui-logicutils|https://github.com/aria1th/ComfyUI-LogicUtils.git"
    "comfyui-lora-tag-hash-metadata|https://github.com/PBandDev/comfyui-lora-tag-hash-metadata.git"
    "ComfyUI-Lotus|https://github.com/kijai/ComfyUI-Lotus.git"
    "ComfyUI-LTXVideo|https://github.com/Lightricks/ComfyUI-LTXVideo.git"
    "comfyui-luminawrapper|https://github.com/kijai/ComfyUI-LuminaWrapper.git"
    "comfyui-mainodes|https://github.com/matlowai/ComfyUI-MAINodes.git"
    "comfyui-marigold|https://github.com/kijai/ComfyUI-Marigold.git"
    "ComfyUI-MelBandRoFormer|https://github.com/kijai/ComfyUI-MelBandRoFormer.git"
    "comfyui-mimicmotionwrapper|https://github.com/kijai/ComfyUI-MimicMotionWrapper.git"
    "ComfyUI-MiniCPM|https://github.com/1038lab/ComfyUI-MiniCPM.git"
    "ComfyUI-MiniMaxH3_LatentUpscaler|https://github.com/Tr1dae/ComfyUI-MiniMaxH3_LatentUpscaler.git"
    "ComfyUI-MiniMaxH3Mod|https://github.com/Luisacaotica/ComfyUI-MiniMaxH3Mod.git"
    "comfyui-mmaudio|https://github.com/kijai/ComfyUI-MMAudio.git"
    "Comfyui-MMH3-UltimateUpscale|https://github.com/bbaudio-2025/Comfyui-MMH3-UltimateUpscale.git"
    "comfyui-moonpack|https://github.com/moonwhaler/comfyui-moonpack.git"
    "ComfyUI-Multiband|https://github.com/PozzettiAndrea/ComfyUI-Multiband.git"
    "ComfyUI-MultiGPU|https://github.com/pollockjj/ComfyUI-MultiGPU.git"
    "comfyui-mxtoolkit|https://github.com/Smirnov75/ComfyUI-mxToolkit.git"
    "ComfyUI-NativeLooping_testing|https://github.com/kijai/ComfyUI-NativeLooping_testing.git"
    "comfyui-negpip-zimage|https://github.com/cyberdeliaAI/comfyui-negpip-zimage.git"
    "ComfyUI-NunchakuFluxLoraStacker|https://github.com/ussoewwin/ComfyUI-NunchakuFluxLoraStacker.git"
    "ComfyUI-omnivoice-tts|https://github.com/Saganaki22/ComfyUI-OmniVoice-TTS.git"
    "ComfyUI-OrbitSheets|https://github.com/lumos675/ComfyUI-OrbitSheets.git"
    "comfyui-orex|https://github.com/orex2121/comfyui-OreX.git"
    "Comfyui-PainterFluxImageEdit|https://github.com/princepainter/Comfyui-PainterFluxImageEdit.git"
    "ComfyUI-Pixaroma|https://github.com/pixaroma/ComfyUI-Pixaroma.git"
    "ComfyUI-PlagueKind-Nodes|https://github.com/PlagueKind/ComfyUI-PlagueKind-Nodes.git"
    "ComfyUI-PromptChain|https://github.com/mobcat40/ComfyUI-PromptChain.git"
    "ComfyUI-PromptRelay|https://github.com/kijai/ComfyUI-PromptRelay.git"
    "ComfyUI-QwenImageLoraLoader|https://github.com/ussoewwin/ComfyUI-QwenImageLoraLoader.git"
    "ComfyUI-QwenVL|https://github.com/1038lab/ComfyUI-QwenVL.git"
    "ComfyUI-RH-DLSS5|https://github.com/RH-RunningHub/ComfyUI-RH-DLSS5.git"
    "comfyui-rmbg|https://github.com/1038lab/ComfyUI-RMBG.git"
    "ComfyUI-S3-IO|https://github.com/olduvai-jp/ComfyUI-S3-IO.git"
    "ComfyUI-SAM3DBody|https://github.com/PozzettiAndrea/ComfyUI-SAM3DBody.git"
    "ComfyUI-Sapiens2|https://github.com/kijai/ComfyUI-Sapiens2.git"
    "ComfyUI-SCAIL-Pose|https://github.com/kijai/ComfyUI-SCAIL-Pose.git"
    "comfyui-seedvr2-tilingupscaler|https://github.com/moonwhaler/comfyui-seedvr2-tilingupscaler.git"
    "comfyui-segment-anything-2|https://github.com/kijai/ComfyUI-segment-anything-2.git"
    "ComfyUI-SolAttn_triton|https://github.com/kijai/ComfyUI-SolAttn_triton.git"
    "comfyui-spectrum-minimax-h3|https://github.com/xmarre/ComfyUI-Spectrum-MiniMax-H3.git"
    "comfyui-tensorops|https://github.com/un-seen/comfyui-tensorops.git"
    "ComfyUI-Unload-Model|https://github.com/SeanScripts/ComfyUI-Unload-Model.git"
    "ComfyUI-VAE-Utils|https://github.com/spacepxl/ComfyUI-VAE-Utils.git"
    "ComfyUI-VFI|https://github.com/GACLove/ComfyUI-VFI.git"
    "ComfyUI-VibeVoice|https://github.com/wildminder/ComfyUI-VibeVoice.git"
    "ComfyUI-VideoColorGrading|https://github.com/kijai/ComfyUI-VideoColorGrading.git"
    "comfyui-videohelpersuite|https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite.git"
    "comfyui-videonoisewarp|https://github.com/kijai/ComfyUI-VideoNoiseWarp.git"
    "comfyui-vrgamedevgirl|https://github.com/vrgamegirl19/comfyui-vrgamedevgirl.git"
    "comfyui-vslinx-nodes|https://github.com/vslinx/ComfyUI-vslinx-nodes.git"
    "ComfyUI-Wan-TimeToMove|https://github.com/GiusTex/ComfyUI-Wan-TimeToMove.git"
    "comfyui-wan-vace-prep|https://github.com/stuttlepress/ComfyUI-Wan-VACE-Prep.git"
    "ComfyUI-WanAnimatePreprocess|https://github.com/kijai/ComfyUI-WanAnimatePreprocess.git"
    "ComfyUI-WanAnimatePreprocessV2|https://github.com/Code2Collapse/ComfyUI-WanAnimatePreprocessV2.git"
    "ComfyUI-WanPromptBuilder|https://github.com/jideka/ComfyUI-WanPromptBuilder.git"
    "ComfyUI-WanVideoWrapper|https://github.com/kijai/ComfyUI-WanVideoWrapper.git"
    "comfyui-workflow-encrypt|https://github.com/jtydhr88/ComfyUI-Workflow-Encrypt.git"
    "ComfyUI-Zlycoris|https://github.com/TripleHeadedMonkey/ComfyUI-Zlycoris.git"
    "comfyui_auto_prompt_schedule|https://github.com/ReinerBforartists/comfyui_auto_prompt_schedule.git"
    "ComfyUI_Comfyroll_CustomNodes|https://github.com/Suzie1/ComfyUI_Comfyroll_CustomNodes.git"
    "comfyui_controlnet_aux|https://github.com/Fannovel16/comfyui_controlnet_aux.git"
    "comfyui_custom_nodes_alekpet|https://github.com/AlekPet/ComfyUI_Custom_Nodes_AlekPet.git"
    "ComfyUI_Eclipse|https://github.com/r-vage/ComfyUI_Eclipse.git"
    "comfyui_essentials|https://github.com/cubiq/ComfyUI_essentials.git"
    "comfyui_fearnworksnodes|https://github.com/fearnworks/ComfyUI_FearnworksNodes.git"
    "comfyui_fill-nodes|https://github.com/filliptm/ComfyUI_Fill-Nodes.git"
    "comfyui_fizznodes|https://github.com/FizzleDorf/ComfyUI_FizzNodes.git"
    "comfyui_fl-cosyvoice3|https://github.com/filliptm/ComfyUI_FL-CosyVoice3.git"
    "comfyui_ipadapter_plus|https://github.com/cubiq/ComfyUI_IPAdapter_plus.git"
    "comfyui_krea2_modelmerger_converter_int8_int4|https://github.com/tritant/ComfyUI_Krea2_ModelMerger_Converter_int8_int4.git"
    "comfyui_layerstyle|https://github.com/chflame163/ComfyUI_LayerStyle.git"
    "ComfyUI_LayerStyle_Advance|https://github.com/chflame163/ComfyUI_LayerStyle_Advance.git"
    "comfyui_lg_samplingutils|https://github.com/LAOGOU-666/ComfyUI-LG_SamplingUtils.git"
    "comfyui_memory_cleanup|https://github.com/LAOGOU-666/Comfyui-Memory_Cleanup.git"
    "Comfyui_Minimax_h3_latent_Upscaler|https://github.com/LBH-123-AI/Comfyui_Minimax_h3_latent_Upscaler.git"
    "comfyui_nvidia_rtx_nodes|https://github.com/Comfy-Org/Nvidia_RTX_Nodes_ComfyUI.git"
    "comfyui_ryanonyheinside|https://github.com/ryanontheinside/ComfyUI_RyanOnTheInside.git"
    "ComfyUI_SeedVR2_Tiler|https://github.com/BacoHubo/ComfyUI_SeedVR2_Tiler.git"
    "comfyui_steudio|https://github.com/Steudio/ComfyUI_Steudio.git"
    "comfyui_tinyterranodes|https://github.com/TinyTerra/ComfyUI_tinyterraNodes.git"
    "comfyui_ultimatesdupscale|https://github.com/ssitu/ComfyUI_UltimateSDUpscale.git"
    "ComfyUI_VNCCS|https://github.com/AHEKOT/ComfyUI_VNCCS.git"
    "ControlFlowUtils|https://github.com/VykosX/ControlFlowUtils.git"
    "crt-nodes|https://github.com/PGCRT/CRT-Nodes.git"
    "demonalone-nodes-comfyui|https://github.com/DemonAlone/DemonAlone-nodes-ComfyUI.git"
    "derfuu_comfyui_moddednodes|https://github.com/Derfuu/Derfuu_ComfyUI_ModdedNodes.git"
    "experimental-dlss-neural-rendering|https://github.com/HECer/ComfyUI-DLSS5.git"
    "fantastic-minimax-h3-prompt-builder|https://github.com/Adudeguyman/ComfyUI-Fantastic-MiniMaxH3-PromptBuilder.git"
    "gguf|https://github.com/calcuis/gguf.git"
    "h3-character-sheet-designer|https://github.com/ukr8b3g-cmyk/H3-Character-Sheet-Designer.git"
    "h3-prompt-ide|https://github.com/ethanfel/ComfyUI-H3-Prompt-IDE.git"
    "kiko-downloader|https://github.com/Comfyassets/kiko-downloader.git"
    "koolook|https://github.com/malkuthro/ComfyUI-Koolook.git"
    "krea2-bbox-prompter|https://github.com/ukr8b3g-cmyk/Krea2-BBOX-Prompter.git"
    "krea2-twostage-sampler|https://github.com/Auryg/Krea-2-Two-Stage-Sampler.git"
    "lokken-videotools|https://github.com/LordLocksley/ComfyUI-Lokken-VideoTools.git"
    "ltx-director-motion-brush|https://github.com/exportAnything/ComfyUI-LTX-Director-Motion-Brush.git"
    "mikey_nodes|https://github.com/bash-j/mikey_nodes.git"
    "minimax-h3-block-cache-t8|https://github.com/T8mars/comfyui-minimax-h3-blockcache-T8.git"
    "minimax-h3-prompt-rewriter|https://github.com/pytraveler/MiniMax-H3-Prompt-Rewriter-ComfyUI.git"
    "Muse-CharacterSheet-H3|https://github.com/muse-collective-26/Muse-CharacterSheet-H3.git"
    "muse-minimax-h3-unified-loader|https://github.com/muse-collective-26/Muse-MiniMax-H3-Unified-Loader.git"
    "muse-model-loader|https://github.com/muse-collective-26/muse-model-loader.git"
    "one-node-gemma-4|https://github.com/yanokusnir-ai/one-node-gemma-4.git"
    "prompt-rewriter|https://github.com/BigStationW/ComfyUI-Prompt-Rewriter.git"
    "rea-video|https://github.com/JuneYaooo/rea-video.git"
    "RES4LYF|https://github.com/ClownsharkBatwing/RES4LYF.git"
    "rgthree-comfy|https://github.com/rgthree/rgthree-comfy.git"
    "sam3_smartinpainter|https://github.com/majidfida/SAM3_SmartInpainter.git"
    "scale-image-to-total-pixels-advanced|https://github.com/BigStationW/ComfyUi-Scale-Image-to-Total-Pixels-Advanced.git"
    "sd-comfyui-style-organizer|https://github.com/KazeKaze93/sd-comfyui-style-organizer.git"
    "seedvr2_videoupscaler|https://github.com/numz/ComfyUI-SeedVR2_VideoUpscaler.git"
    "Slimy_HMR2_VNCCS|https://github.com/Slimy-Comfy/Slimy_HMR2_VNCCS.git"
    "trentnodes|https://github.com/TrentHunter82/TrentNodes.git"
    "tts_audio_suite|https://github.com/diodiogod/TTS-Audio-Suite.git"
    "veda-sparse-attention|https://github.com/veda-sparse/Veda-on-ComfyUI.git"
    "vnccs-utils|https://github.com/AHEKOT/ComfyUI_VNCCS_Utils.git"
    "vnccs-utils-maintained|https://github.com/teenu/ComfyUI-VNCCS-Utils-Maintained.git"
    "was-ns|https://github.com/ltdrdata/was-node-suite-comfyui.git"
    "whiterabbit|https://github.com/Artificial-Sweetener/comfyui-WhiteRabbit.git"
    "wlsh_nodes|https://github.com/wallish77/wlsh_nodes.git"
    "wwaa-customnodes|https://github.com/hgabha/WWAA-CustomNodes.git"
    "z-image-power-nodes|https://github.com/martin-rizzo/ComfyUI-ZImagePowerNodes.git"
) do (
    for /f "tokens=1,2 delims=|" %%a in ("%%~e") do call :sync_node "%%a" "%%b"
)

:nodes_builtin_done
if /i "!NODE_SRC!"=="file" call :nodes_from_file

echo [TOTAL] Репозитории: установлено: !INSTALLED! обновлено: !UPDATED! пропущено: !SKIPPED! без git: !NOGIT! ошибок: !FAILED!
goto :nodes_lock_done

:nodes_clean
echo [SKIP] Чистая установка: ноды из списков не ставились ^(ComfyUI-Manager ставится на шаге 6^)
echo [INFO] Уже установленные ноды не удаляются

:nodes_lock_done
:skip_node_update
cd /d "%ROOT%"
if "%CHOICE%"=="11" goto :menu_return_choice
if "%CHOICE%"=="25" goto :menu_return_choice

:: =======================================
:: 12. УСТАНОВКА ЗАВИСИМОСТЕЙ НОД
:: =======================================
:step_deps
call :step_header 12 "УСТАНОВКА ЗАВИСИМОСТЕЙ НОД И INSTALL.PY"
call :ask_yn "УСТАНОВИТЬ ЗАВИСИМОСТИ НОД? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] установка зависимостей нод пропущена
    goto :skip_dependencies
)

cd /d "%ROOT%"
if not exist "ComfyUI\custom_nodes" (
    echo !C_R![ERROR]!C_Z! Папка ComfyUI\custom_nodes не найдена
    goto :skip_dependencies
)
call :detect_gpu
call :use_venv
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Виртуальное окружение не найдено - сначала выполните пункт 7
    goto :skip_dependencies
)
call :ensure_constraints
if "%TORCH_CU%"=="" set "TORCH_CU=cu132"
call :plan_from_constraints
call :ensure_logdir
call :ensure_git_lfs_skip
set "UV_HTTP_TIMEOUT_OLD=!UV_HTTP_TIMEOUT!"
set "UV_HTTP_TIMEOUT=600"

set "DEPLOG=%LOGDIR%\node_deps.log"
set "FAILLOG=%LOGDIR%\node_deps_failed.txt"
if exist "%DEPLOG%" del /q "%DEPLOG%" >nul 2>&1
if exist "%FAILLOG%" del /q "%FAILLOG%" >nul 2>&1
set /a TOTAL_DEPS=0
set /a OK_DEPS=0
set /a FAILED_DEPS=0

echo [SYSTEM] Устанавливаю зависимости по нодам ^(torch/torchvision/torchaudio зафиксированы в %CONSTRAINTS%^)...
echo [INFO] Полный лог: %DEPLOG%

set /a DEPS_ALL=0
for /d %%d in ("%ROOT%ComfyUI\custom_nodes\*") do if exist "%%d\requirements.txt" set /a DEPS_ALL+=1

for /d %%d in ("%ROOT%ComfyUI\custom_nodes\*") do (
    if exist "%%d\requirements.txt" (
        set /a TOTAL_DEPS+=1
        call :bar !TOTAL_DEPS! !DEPS_ALL!
        echo [DEPS] !BAR! !TOTAL_DEPS!/!DEPS_ALL! %%~nxd
        >> "!DEPLOG!" echo ===== %%~nxd =====
        call :prep_node_reqs "%%~nxd" "%%d\requirements.txt"
        uv pip install -r "!REQFILE!" >> "%DEPLOG%" 2>&1
        set "REQ_RC=!errorlevel!"
        if exist "!REQTMP!" del /q "!REQTMP!" >nul 2>&1
        if not "!REQ_RC!"=="0" (
            set /a FAILED_DEPS+=1
            echo !C_R![FAIL]!C_Z! %%~nxd - см. лог
            >> "!FAILLOG!" echo %%~nxd
        ) else (
            set /a OK_DEPS+=1
        )
    )
)

echo.
echo [REPORT] Нод с requirements.txt: !TOTAL_DEPS!   успешно: !OK_DEPS!   с ошибкой: !FAILED_DEPS!
if exist "%FAILLOG%" (
    echo [REPORT] Список нод с ошибками: !FAILLOG!
    echo [REPORT] Причины - в !DEPLOG! ^(ищите по имени ноды^)
)

call :trace "12: run_install_py begin"
call :run_install_py
call :trace "12: run_install_py end"

:: Повторная синхронизация зависимостей ядра ComfyUI (aimdo, kitchen, frontend), если нода их изменила
echo [SYSTEM] Повторно синхронизирую зависимости ядра ComfyUI...
uv pip install -r "ComfyUI\requirements.txt" >> "%DEPLOG%" 2>&1
if errorlevel 1 (echo !C_Y![WARN]!C_Z! Синхронизация зависимостей ядра сообщила о проблемах - см. лог) else (echo !C_G![OK]!C_Z! Зависимости ядра в порядке)

echo [SYSTEM] Проверяю mslk...
uv pip install -U mslk --index-url https://download.pytorch.org/whl/%TORCH_CU% >> "%DEPLOG%" 2>&1

call :trace "12: reconcile_pkgs"
call :reconcile_pkgs
call :trace "12: fix_onnxruntime"
call :fix_onnxruntime

echo [SYSTEM] Проверяю PyTorch...
call :trace "12: verify_torch"
call :verify_torch
if "%TORCH_BAD%"=="1" (
    echo !C_Y![WARN]!C_Z! PyTorch был изменён или потерял поддержку CUDA - восстанавливаю
    set "RESTORE_TORCH=1"
    if not "%AUTO%"=="1" (
        call :ask_yn "ВОССТАНОВИТЬ TORCH ДО %TORCH_DESC%? (Y - да / N - пропустить)"
        if errorlevel 2 set "RESTORE_TORCH=0"
    )
    if "!RESTORE_TORCH!"=="1" (
        set "UV_CONSTRAINT="
        uv pip install --reinstall-package torch --reinstall-package torchvision --reinstall-package torchaudio !TORCH_PKGS! !TORCH_ARGS!
        call :write_constraints
        call :verify_torch
    )
)

if defined UV_HTTP_TIMEOUT_OLD set "UV_HTTP_TIMEOUT=!UV_HTTP_TIMEOUT_OLD!"
call :trace "12: setuptools below 81 after reconcile"
echo [SYSTEM] Возвращаю setuptools ниже 81 ^(reconcile мог поставить более новую версию без pkg_resources^)...
uv pip install "setuptools<81" >> "%DEPLOG%" 2>&1
if errorlevel 1 (echo !C_Y![WARN]!C_Z! setuptools ниже 81 не поставился) else (echo !C_G![OK]!C_Z! setuptools ниже 81)
call :trace "12: parse_pin_changes"
call :parse_pin_changes
call :trace "12: uv pip check"
echo [SYSTEM] Проверка согласованности зависимостей ^(uv pip check^) - для информации:
if exist "%LOGDIR%\uv_pip_check.log" del /q "%LOGDIR%\uv_pip_check.log" >nul 2>&1
uv pip check >> "%LOGDIR%\uv_pip_check.log" 2>&1
if errorlevel 1 (
    echo [INFO] У некоторых пакетов конфликтующие требования - см. %LOGDIR%\uv_pip_check.log
    call :trace "12: map_check_to_nodes begin"
    call :map_check_to_nodes
    call :trace "12: map_check_to_nodes end"
) else (
    echo !C_G![OK]!C_Z! Конфликтов зависимостей нет
    > "%LOGDIR%\pip_check_nodes.txt" echo No dependency conflicts reported by uv pip check.
)

:skip_dependencies
call :trace "12: done"
cd /d "%ROOT%"
if "%CHOICE%"=="12" goto :menu_return_choice

:: =======================================
:: 13. СОЗДАНИЕ CONFIG.INI ДЛЯ COMFYUI-MANAGER
:: =======================================
:step_manager
cd /d "%ROOT%"
call :step_header 13 "КОНФИГИ: MANAGER, ОБЩАЯ ПАПКА МОДЕЛЕЙ И TAESD"
call :ask_yn "СОЗДАТЬ КОНФИГ ДЛЯ COMFYUI-MANAGER? (Y - да / N - пропустить)"
if errorlevel 2 (
    echo [SKIP] создание конфига пропущено
    goto :skip_manager_config
)

set "CONFIG_PATH=%ROOT%ComfyUI\user\__manager"
set "CONFIG_FILE=%CONFIG_PATH%\config.ini"
if not exist "%CONFIG_PATH%" mkdir "%CONFIG_PATH%" >nul 2>&1

if exist "%CONFIG_FILE%" (
    echo [INFO] config.ini уже есть - в нём ОБЯЗАТЕЛЬНО должны быть: allow_git_url_install = True и allow_pip_install = True
    if "%AUTO%"=="1" (
        echo [AUTO] Оставляю существующий config.ini
        goto :skip_manager_config
    )
    choice /c YN /M "ПЕРЕЗАПИСАТЬ ФАЙЛ? (Y - да / N - нет)"
    if errorlevel 2 (
        echo [SKIP] файл оставлен без изменений
        goto :skip_manager_config
    )
)

(
echo [default]
echo preview_method = auto
echo git_exe = 
echo use_uv = True
echo channel_url = https://raw.githubusercontent.com/ltdrdata/ComfyUI-Manager/main
echo share_option = all
echo bypass_ssl = False
echo file_logging = True
echo component_policy = workflow
echo update_policy = stable-comfyui
echo windows_selector_event_loop_policy = False
echo model_download_by_agent = False
echo downgrade_blacklist = 
echo security_level = weak
echo always_lazy_install = False
echo network_mode = public
echo db_mode = cache
echo allow_git_url_install = True
echo allow_pip_install = True
echo allow_flagged_nodepack_install = True
) > "%CONFIG_FILE%"

if exist "%CONFIG_FILE%" (
    echo !C_G![OK]!C_Z! Конфиг ComfyUI-Manager записан
) else (
    echo !C_R![ERROR]!C_Z! Не удалось создать конфиг
)

:skip_manager_config
call :trace "step13-15: download_taesd"
call :download_taesd
call :trace "step13-15: set_manager_preview"
call :set_manager_preview
call :trace "step13-15: shared_models"
call :shared_models
call :trace "step13-15: folders apply"
call :fp_run apply
cd /d "%ROOT%"
if "%CHOICE%"=="13" goto :menu_return_choice

:: =======================================
:: 14. ОЧИСТКА СИСТЕМЫ
:: =======================================
:step_cleanup
cd /d "%ROOT%"
call :step_header 14 "ОЧИСТКА КЭША UV"
echo [*] ВНИМАНИЕ: после очистки кэша uv переустановка будет дольше.
echo     Уже установленные пакеты в виртуальном окружении это НЕ затрагивает.
if "%AUTO%"=="1" (
    echo [AUTO] Удаляю только неиспользуемые записи кэша uv ^(uv cache prune^)
    uv cache prune >nul 2>&1
    goto :skip_cleanup
)
call :ask_yn "ПОЛНАЯ ОЧИСТКА КЭША? (Y - да, uv cache clean / N - только неиспользуемое)"
if errorlevel 2 (
    uv cache prune >nul 2>&1
    echo !C_G![OK]!C_Z! Неиспользуемые записи кэша удалены
    goto :skip_cleanup
)
uv cache clean >nul 2>&1
echo !C_G![OK]!C_Z! Кэш uv очищен

:skip_cleanup
cd /d "%ROOT%"
if "%CHOICE%"=="14" goto :menu_return_choice

:: =======================================
:: 15. ОБНОВЛЕНИЕ ComfyUI_Start.bat, TAESD И PREVIEW MANAGER
:: =======================================
:step_launcher
cd /d "%ROOT%"
call :step_header 15 "ОБНОВЛЕНИЕ ЗАПУСКА: ComfyUI_Start.bat, TAESD, PREVIEW MANAGER"

if not exist "%ROOT%ComfyUI\" (
    echo [SKIP] папка ComfyUI не найдена: !ROOT!ComfyUI
    echo [INFO] ComfyUI_Start.bat обновляется, только если ComfyUI установлен здесь.
    goto :skip_launcher
)

echo --------------------------------------------
echo ОБНОВЛЕНИЕ ФАЙЛА ЗАПУСКА
echo --------------------------------------------

call :trace "step13-15: detect_gpu"
call :detect_gpu
call :trace "step13-15: launch_extra"
call :launch_extra
call :trace "step13-15: backup_launchers"
call :backup_launchers
call :trace "step13-15: write_start_menu"
call :write_start_menu
call :trace "step13-15: write_start_cfg"
call :write_start_cfg
if exist "%ROOT%ComfyUI_Start.bat" (
    echo [INFO]   Двойной щелчок: вопрос про Sage Attention, затем меню из 8 режимов.
    echo [INFO]   Без меню: ComfyUI_Start.bat 3   ^(режим 3 = ComfyUI_Legacy_NoDype^)
    echo [INFO]   Без Sage: ComfyUI_Start.bat 3 /nosage
) else (
    echo !C_R![ERROR]!C_Z! ComfyUI_Start.bat не создан
)
call :trace "step13-15: download_taesd"
call :download_taesd
call :trace "step13-15: set_manager_preview"
call :set_manager_preview

:skip_launcher
cd /d "%ROOT%"
if "%CHOICE%"=="15" goto :menu_return_choice

:: =======================================
:: 16. АВТОЗАПУСК
:: =======================================
:step_autostart
cd /d "%ROOT%"
call :step_header 16 "ОТЧЁТ И АВТОЗАПУСК"
call :trace "16: finalize begin"
call :finalize
call :trace "16: finalize end"

if "%NOSTART%"=="1" (
    echo [SKIP] указан /nostart - ComfyUI не запускаю
    goto :autostart_done
)
if exist "%ROOT%ComfyUI_Start.bat" (
    call :cleanup_temp
    echo [SYSTEM] Запускаю ComfyUI ^(ComfyUI_Start.bat 3, без меню^)...
    timeout /t 2 >nul
    set "COMFY_EXTRA_ARGS="
    call :trace "16: autostart ComfyUI_Start.bat 3"
    call "%ROOT%ComfyUI_Start.bat" 3
) else (
    echo !C_R![ERROR]!C_Z! Файл запуска ComfyUI_Start.bat не найден
)

:autostart_done
if "%CHOICE%"=="16" goto :menu_return_choice
goto :menu_end

:: =======================================
:: ВОЗВРАТ В МЕНЮ
:: =======================================
:menu_return_choice
cd /d "%ROOT%"
echo.
echo ============================================
echo          ОПЕРАЦИЯ ЗАВЕРШЕНА
echo ============================================
echo.
choice /c CN /M "ВЫБЕРИТЕ: (C - продолжить установку, N - вернуться в меню)"
if errorlevel 2 goto :start_menu

echo [SYSTEM] ПРОДОЛЖАЮ АВТОМАТИЧЕСКУЮ УСТАНОВКУ...
set "CHOICE_NEXT=%CHOICE%"
set "CHOICE=1"
set /a STEP=0
set /a TOTAL_STEPS=16
if %CHOICE_NEXT% lss 6 call :select_root_new
cd /d "%ROOT%"
goto :next_step_after_%CHOICE_NEXT%

:next_step_after_2
goto :step_vc
:next_step_after_3
goto :step_uv
:next_step_after_4
goto :step_git
:next_step_after_5
goto :step_comfyui
:next_step_after_6
goto :step_venv
:next_step_after_7
goto :step_modules
:next_step_after_8
goto :step_sage
:next_step_after_9
goto :step_triton
:next_step_after_10
goto :step_nodes
:next_step_after_11
goto :step_deps
:next_step_after_12
goto :step_manager
:next_step_after_13
goto :step_cleanup
:next_step_after_14
goto :step_launcher
:next_step_after_15
goto :step_autostart
:next_step_after_16
goto :menu_end
:next_step_after_25
goto :step_deps

:: =======================================
:: КОНЕЦ ПОЛНОЙ УСТАНОВКИ
:: =======================================
:menu_end
call :trace "menu_end"
cd /d "%ROOT%"
echo.
echo ============================================
echo        УСТАНОВКА ЗАВЕРШЕНА
echo ============================================
echo.
echo  Класс GPU : !GPU_GEN!    План PyTorch : !TORCH_DESC!
echo  Запуск    : %ROOT%ComfyUI_Start.bat  ^(меню из 8 режимов; без меню: ComfyUI_Start.bat 3^)
echo  Логи      : %LOGDIR%
echo  Отчёт     : %REPORT%   ^(пришлите этот файл, если просите помощи^)
if exist "%LOGDIR%\node_deps_failed.txt" echo  Ноды с ошибками зависимостей: %LOGDIR%\node_deps_failed.txt
if defined BACKUP_DIR echo  Резервная копия переустановки: %BACKUP_DIR%
echo.
if "%AUTO%"=="1" goto :quit0
echo [SYSTEM] Нажмите любую клавишу для выхода...
pause >nul
goto :quit0


:: =======================================================================
::  ПЕРЕУСТАНОВКА СУЩЕСТВУЮЩЕГО COMFYUI
::  Пересобирает код + .venv + ноды + зависимости нод НА МЕСТЕ.
::  Никогда не трогает: models, input, output, user, extra_model_paths.yaml и
::  ноды, которых нет в списке установщика.
:: =======================================================================
:reinstall
set "CHOICE=1"
set "REINSTALL=1"
set /a STEP=0
set /a TOTAL_STEPS=16
call :select_root_existing
cd /d "%ROOT%"
cls
echo ============================================================
echo    ПЕРЕУСТАНОВКА СУЩЕСТВУЮЩЕГО COMFYUI
echo ============================================================
echo  ПЕРЕСОБИРАЕТСЯ : код ComfyUI, окружение .venv, ноды, зависимости нод
echo  СОХРАНЯЕТСЯ    : ComfyUI\models, input, output, user ^(воркфлоу/настройки^),
echo            extra_model_paths.yaml и ноды, которых НЕТ в
echo            списке установщика ^(ваши / отключённые ноды^)
echo  РЕЗЕРВ         : настройки, список нод, локальные правки кода и pip freeze идут в
echo            _backup_reinstall_^<дата_время^> рядом с этим файлом
echo ============================================================
echo.

if not exist "ComfyUI\main.py" (
    echo [INFO] В этой папке нет ComfyUI - вместо этого выполняю обычную полную установку.
    set "REINSTALL=0"
    set "ROOT_SET=0"
    goto :full_install
)

call :ask_yn "ПРОДОЛЖИТЬ ПЕРЕУСТАНОВКУ? (Y - да / N - отмена)"
if errorlevel 2 (
    echo [CANCEL] Переустановка отменена
    if /i "%START_MODE%"=="reinstall" goto :quit0
    goto :start_menu
)
call :folders_ask

:: Не работать, пока ComfyUI держит окружение открытым
if exist "ComfyUI\.venv\Scripts\python.exe" (
    ren "ComfyUI\.venv" ".venv_lockcheck" >nul 2>&1
    if errorlevel 1 (
        call :die "Похоже, ComfyUI ещё запущен - .venv заблокирован. Закройте ComfyUI и повторите."
        goto :abort
    )
    ren "ComfyUI\.venv_lockcheck" ".venv" >nul 2>&1
)

call :ask_yn "СКАЧАТЬ ЗАНОВО ПОСЛЕДНЮЮ СБОРКУ FFMPEG? (Y - да / N - оставить локальную)"
if not errorlevel 2 set "FFMPEG_UPDATE=1"

for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "TS=%%t"
set "BACKUP_DIR=%ROOT%_backup_reinstall_%TS%"
mkdir "%BACKUP_DIR%" >nul 2>&1
echo [BACKUP] Сохраняю в %BACKUP_DIR%

if exist "ComfyUI\user" robocopy "ComfyUI\user" "%BACKUP_DIR%\user" /E /XJ /NFL /NDL /NJH /NJS /NP >nul
if exist "ComfyUI\extra_model_paths.yaml" copy /y "ComfyUI\extra_model_paths.yaml" "%BACKUP_DIR%\" >nul 2>&1
if exist "%CONSTRAINTS%" copy /y "%CONSTRAINTS%" "%BACKUP_DIR%\" >nul 2>&1
if exist "ComfyUI\.git" (
    git -C "ComfyUI" rev-parse HEAD > "%BACKUP_DIR%\comfyui_old_commit.txt" 2>nul
    git -C "ComfyUI" diff > "%BACKUP_DIR%\comfyui_local_changes.patch" 2>nul
)
if exist "%VENV_PY%" (
    uv --version >nul 2>&1
    if not errorlevel 1 uv pip freeze --python "%VENV_PY%" > "%BACKUP_DIR%\pip_freeze_before.txt" 2>nul
)

:: Опись нод: папка | адрес репозитория
>  "%BACKUP_DIR%\custom_nodes_list.txt" echo # folder ^| git remote
for /d %%d in ("%ROOT%ComfyUI\custom_nodes\*") do (
    set "RURL=no-git"
    if exist "%%d\.git" for /f "delims=" %%u in ('git -C "%%d" remote get-url origin 2^>nul') do set "RURL=%%u"
    >> "!BACKUP_DIR!\custom_nodes_list.txt" echo %%~nxd ^| !RURL!
)
call :backup_profile
echo !C_G![OK]!C_Z! Резервная копия готова

:: Сброс состояния, чтобы полный проход пересобрал всё
set "UV_PYTHON="
set "UV_CONSTRAINT="
set "VENV_ACTIVE=0"
set "GPU_DONE=0"
goto :step_cuda


:: =======================================================================
::  ПОДПРОГРАММЫ
:: =======================================================================

:step_header
if defined TMPD if not exist "%TMPD%" mkdir "%TMPD%" >nul 2>&1
call :trace "STEP %~1 begin: %~2"
set "SN=0%~1"
set "SN=!SN:~-2!"
echo.
if "%CHOICE%"=="1" (
    echo !C_C!=== [!SN!/%TOTAL_STEPS%] %~2 ===!C_Z!
) else (
    echo !C_C!=== [ШАГ !SN!] %~2 ===!C_Z!
)
exit /b 0

:ask_yn
if not "%AUTO%"=="1" goto :ask_yn_real
echo %~1 [авто: Y]
exit /b 1
:ask_yn_real
choice /c YN /M "%~1"
exit /b %errorlevel%

:die
echo.
echo !C_R![ERROR]!C_Z! КРИТИЧЕСКАЯ ОШИБКА: %~1
if not "%AUTO%"=="1" pause
exit /b 1

:abort
if "%AUTO%"=="1" goto :quit1
goto :start_menu

:bt_detect
set "BT_OK=0"
where cl >nul 2>&1
if not errorlevel 1 set "BT_OK=1"
if not exist "%VSWHERE%" exit /b 0
"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>nul | findstr /r "." >nul
if not errorlevel 1 set "BT_OK=1"
exit /b 0

:have_winget
where winget >nul 2>&1
exit /b %errorlevel%

:refresh_uv_path
if "%UV_PATH_ADDED%"=="1" exit /b 0
set "PATH=%USERPROFILE%\.local\bin;%LOCALAPPDATA%\Programs\uv;%LOCALAPPDATA%\Microsoft\WinGet\Links;%PATH%"
set "UV_PATH_ADDED=1"
exit /b 0

:refresh_git_path
if "%GIT_PATH_ADDED%"=="1" exit /b 0
set "PATH=%ProgramFiles%\Git\cmd;%PATH%"
set "GIT_PATH_ADDED=1"
exit /b 0

:: ---------------------------------------------------------------
::  Определение GPU (nvidia-smi: compute capability + драйвер)
:: ---------------------------------------------------------------
:detect_gpu
if "%GPU_DONE%"=="1" exit /b 0
set "GPU_NAME="
set "GPU_CC="
set "DRV_VER="
set "VRAM_MB=0"
set "GPU_VENDOR=none"
set /a DRV_MAJ=0
set /a GPU_CCN=0
if exist "%ProgramFiles%\NVIDIA Corporation\NVSMI\nvidia-smi.exe" set "PATH=%PATH%;%ProgramFiles%\NVIDIA Corporation\NVSMI"
where nvidia-smi >nul 2>&1
if errorlevel 1 (
    call :detect_other_gpu
    goto :detect_gpu_classify
)
for /f "tokens=1-4 delims=," %%a in ('nvidia-smi --query-gpu^=name^,compute_cap^,driver_version^,memory.total --format^=csv^,noheader^,nounits 2^>nul') do (
    if not defined GPU_NAME (
        set "GPU_NAME=%%a"
        set "GPU_CC=%%b"
        set "DRV_VER=%%c"
        set "VRAM_MB=%%d"
    )
)
if defined GPU_NAME set "GPU_VENDOR=nvidia"
if not defined GPU_NAME call :detect_gpu_fallback
if defined VRAM_MB set "VRAM_MB=!VRAM_MB: =!"
echo !VRAM_MB!| findstr /R /C:"^[0-9][0-9]*$" >nul
if errorlevel 1 set "VRAM_MB=0"
if defined GPU_CC set "GPU_CC=!GPU_CC: =!"
if defined DRV_VER set "DRV_VER=!DRV_VER: =!"
if defined GPU_CC (
    echo !GPU_CC!| findstr /R /C:"^[0-9][0-9]*\.[0-9][0-9]*$" >nul
    if errorlevel 1 set "GPU_CC="
)
if defined GPU_CC (
    for /f "tokens=1,2 delims=." %%x in ("!GPU_CC!") do (
        set /a GPU_CCN=%%x*10+%%y
    )
)
if defined DRV_VER (
    for /f "tokens=1 delims=." %%x in ("!DRV_VER!") do set /a DRV_MAJ=%%x
)

:detect_gpu_classify
set "GPU_GEN=unknown"
if /i "!GPU_VENDOR!"=="nvidia_nosmi" call :name_guess
if !GPU_CCN! geq 100 set "GPU_GEN=blackwell"
if !GPU_CCN! geq 90 if !GPU_CCN! lss 100 set "GPU_GEN=hopper"
if !GPU_CCN! equ 89 set "GPU_GEN=ada"
if !GPU_CCN! geq 80 if !GPU_CCN! lss 89 set "GPU_GEN=ampere"
if !GPU_CCN! equ 75 set "GPU_GEN=turing"
if !GPU_CCN! geq 1 if !GPU_CCN! lss 75 set "GPU_GEN=legacy"
if /i "!GPU_VENDOR!"=="amd" set "GPU_GEN=cpu"
if /i "!GPU_VENDOR!"=="intel" set "GPU_GEN=cpu"
if /i "!GPU_VENDOR!"=="intel_arc" set "GPU_GEN=intel_arc"
if /i "%COMFY_GPU_GEN%"=="pascal" set "COMFY_GPU_GEN=legacy"
if defined COMFY_GPU_GEN set "GPU_GEN=%COMFY_GPU_GEN%"

call :profile_recommend
set "GPU_DONE=1"
exit /b 0

:apply_gen_modes
set "SAGE_MODE=none"
set "TRITON_MODE=none"
if /i "!GPU_GEN!"=="blackwell" (
    set "SAGE_MODE=2+3"
    set "TRITON_MODE=yes"
)
if /i "!GPU_GEN!"=="hopper" (
    set "SAGE_MODE=2"
    set "TRITON_MODE=yes"
)
if /i "!GPU_GEN!"=="ada" (
    set "SAGE_MODE=2"
    set "TRITON_MODE=yes"
)
if /i "!GPU_GEN!"=="ampere" (
    set "SAGE_MODE=2"
    set "TRITON_MODE=yes"
)
if /i "!GPU_GEN!"=="turing" set "TRITON_MODE=legacy"
echo !TORCH_CU! | findstr /B /C:"cu13" >nul
if errorlevel 1 set "SAGE_MODE=none"
call :set_torch_profile
if /i not "!PLAN_KIND!"=="cuda" set "SAGE_MODE=none"
if /i not "!PLAN_KIND!"=="cuda" set "TRITON_MODE=none"
exit /b 0

:: ---------------------------------------------------------------
::  Работа с виртуальным окружением (через uv, без activate.bat)
:: ---------------------------------------------------------------
:use_venv
if not exist "%VENV_PY%" exit /b 1
if "%VENV_ACTIVE%"=="1" exit /b 0
set "VIRTUAL_ENV=%VENV_DIR%"
set "PATH=%VENV_DIR%\Scripts;%PATH%"
set "VENV_ACTIVE=1"
if exist "%CONSTRAINTS%" set "UV_CONSTRAINT=%CONSTRAINTS%"
exit /b 0

:detect_torch
set "TORCH_INSTALLED="
set "T_MAJ=0"
set "T_MIN=0"
set "T_PAT=0"
set "T_CU="
for /f "delims=" %%v in ('python -c "import torch;print(torch.__version__)" 2^>nul') do set "TORCH_INSTALLED=%%v"
if not defined TORCH_INSTALLED exit /b 1
for /f "tokens=1-4 delims=.+" %%a in ("!TORCH_INSTALLED!") do (
    set "T_MAJ=%%a"
    set "T_MIN=%%b"
    set "T_PAT=%%c"
    set "T_CU=%%d"
)
for /f "tokens=2 delims=+" %%l in ("!TORCH_INSTALLED!") do set "T_CU=%%l"
exit /b 0

:verify_torch
set "TORCH_BAD=0"
set "TORCH_INSTALLED="
set "TORCH_CUDA=False"
for /f "tokens=1,2" %%a in ('python -c "import torch;print(torch.__version__, torch.cuda.is_available())" 2^>nul') do (
    set "TORCH_INSTALLED=%%a"
    set "TORCH_CUDA=%%b"
)
if not defined TORCH_INSTALLED (
    set "TORCH_BAD=1"
    echo !C_Y![WARN]!C_Z! PyTorch не импортируется
    exit /b 0
)
echo [CHECK] torch !TORCH_INSTALLED!  cuda доступна: !TORCH_CUDA!
echo !TORCH_INSTALLED! | findstr /C:"+" >nul
if errorlevel 1 (
    set "TORCH_BAD=1"
    echo !C_Y![WARN]!C_Z! у PyTorch нет метки сборки ^(+cu / +cpu / +xpu^) - его заменила обычная сборка с PyPI
)
if /i "!TORCH_CUDA!"=="False" if /i "!GPU_VENDOR!"=="nvidia" if /i not "!PLAN_KIND!"=="cpu" echo !C_Y![WARN]!C_Z! CUDA недоступна для PyTorch, хотя GPU NVIDIA найден - проверьте драйвер.
exit /b 0

:write_constraints
call :use_venv
uv pip freeze > "%TMPD%\freeze1.txt" 2>nul
findstr /B /I /C:"torch==" /C:"torchvision==" /C:"torchaudio==" "%TMPD%\freeze1.txt" > "%CONSTRAINTS%"
if exist "%TMPD%\freeze1.txt" del /q "%TMPD%\freeze1.txt" >nul 2>&1
if "%OPENCV_CAP%"=="1" (
    >> "!CONSTRAINTS!" echo opencv-python^<5
    >> "!CONSTRAINTS!" echo opencv-contrib-python^<5
    >> "!CONSTRAINTS!" echo opencv-python-headless^<5
)
set "UV_CONSTRAINT=%CONSTRAINTS%"
echo !C_G![OK]!C_Z! Ограничения записаны: %CONSTRAINTS% ^(torch защищён от требований нод^)
exit /b 0

:ensure_constraints
if exist "%CONSTRAINTS%" (
    set "UV_CONSTRAINT=%CONSTRAINTS%"
    exit /b 0
)
call :write_constraints
exit /b 0

:fix_onnxruntime
uv pip freeze > "%TMPD%\freeze2.txt" 2>nul
findstr /B /I /C:"onnxruntime==" "%TMPD%\freeze2.txt" >nul
if errorlevel 1 goto :fix_onnx_done
findstr /B /I /C:"onnxruntime-gpu==" "%TMPD%\freeze2.txt" >nul
if errorlevel 1 goto :fix_onnx_done
echo [FIX] рядом с onnxruntime-gpu найден CPU onnxruntime ^(они перезаписывают друг друга^) - восстанавливаю GPU-сборку
uv pip uninstall onnxruntime >nul 2>&1
uv pip install --reinstall --no-deps onnxruntime-gpu
:fix_onnx_done
if exist "%TMPD%\freeze2.txt" del /q "%TMPD%\freeze2.txt" >nul 2>&1
exit /b 0

:: ---------------------------------------------------------------
::  Синхронизация ComfyUI через git (текущая папка = ComfyUI)
:: ---------------------------------------------------------------
:comfy_sync
set "FORCE_SYNC=%REINSTALL%"
if not exist ".git" (
    echo [INFO] папка ComfyUI не git-репозиторий - преобразую на месте, ваши файлы сохраняются
    git init -q
    git remote add origin "%COMFYUI_REPO%"
    set "FORCE_SYNC=1"
)
git remote set-url origin "%COMFYUI_REPO%" >nul 2>&1
git fetch origin --tags --prune -q
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! git fetch не удался - код ComfyUI не обновлён
    exit /b 1
)
set "CTAG="
if /i "%COMFYUI_CHANNEL%"=="stable" for /f "delims=" %%t in ('git tag --list "v*.*.*" --sort^=-v:refname') do if not defined CTAG set "CTAG=%%t"
if defined CTAG (
    echo [INFO] Канал stable - переключаюсь на !CTAG!
    if "!FORCE_SYNC!"=="1" (
        git checkout -f -q !CTAG!
    ) else (
        git checkout -q !CTAG!
    )
    goto :comfy_sync_done
)
if "!FORCE_SYNC!"=="1" (
    git checkout -f -q -B master origin/master
) else (
    git checkout -q master >nul 2>&1
    git pull --ff-only -q origin master
)
:comfy_sync_done
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! Не удалось обновить ComfyUI fast-forward ^(локальные изменения?^). Для чистой синхронизации используйте ПЕРЕУСТАНОВКУ.
) else (
    for /f "delims=" %%l in ('git log -1 --oneline') do echo !C_G![OK]!C_Z! Код ComfyUI на: %%l
)
call :lock_comfy_commit
exit /b 0

:: ---------------------------------------------------------------
::  Подпрограммы SageAttention
:: ---------------------------------------------------------------
:check_url
set "HTTP="
for /f %%c in ('curl -sIL -o nul -w "%%{http_code}" "%~1"') do set "HTTP=%%c"
if "%HTTP%"=="200" exit /b 0
exit /b 1

:install_sage2
echo [SYSTEM] Устанавливаю SageAttention 2.2.0 ^(woct0rdho post6, abi3-колесо для torch 2.10+ и CUDA 13^)...
uv pip install --no-deps --reinstall "%SAGE2_URL%"
if errorlevel 1 (echo !C_Y![WARN]!C_Z! Не удалось установить SageAttention 2.2.0) else (echo !C_G![OK]!C_Z! SageAttention 2.2.0 установлен)
exit /b 0

:install_sage2_fork
set "SURL=%SAGE_FORK_BASE%/sageattention-2.2.0+!SAGE_TAG!-cp310-abi3-win_amd64.whl"
call :check_url "!SURL!"
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! В релизе mengqin нет колеса SageAttention для !SAGE_TAG! - выберите вариант 2
    exit /b 1
)
echo [SYSTEM] Устанавливаю SageAttention 2.2.0 ^(сборка mengqin !SAGE_TAG!^)...
uv pip install --no-deps --reinstall "!SURL!"
if errorlevel 1 (echo !C_Y![WARN]!C_Z! Не удалось установить форк SageAttention 2.2.0) else (echo !C_G![OK]!C_Z! Форк SageAttention 2.2.0 установлен)
exit /b 0

:install_sage3
set "SURL=%SAGE_FORK_BASE%/sageattn3-1.0.0+!SAGE_TAG!-cp310-abi3-win_amd64.whl"
call :check_url "!SURL!"
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! В релизе mengqin нет колеса SageAttention 3 для !SAGE_TAG!
    exit /b 1
)
echo [SYSTEM] Устанавливаю SageAttention 3 ^(сборка mengqin !SAGE_TAG!, RTX 50xx^)...
uv pip install --no-deps --reinstall "!SURL!"
if errorlevel 1 (echo !C_Y![WARN]!C_Z! Не удалось установить SageAttention 3) else (echo !C_G![OK]!C_Z! SageAttention 3 установлен)
exit /b 0

:: ---------------------------------------------------------------
::  Переустановка: нода, поставленная без git (Manager/ZIP), заменяется git-клоном
::  Старая папка переносится в резервную копию; файлы, которые есть только в старой
::  папке (скачанные модели, конфиги), переносятся обратно в новую.
:: ---------------------------------------------------------------

:: ---------------------------------------------------------------
::  СПИСКИ НОД nodes*.txt (рядом с установщиком, в папке установки ROOT)
::  Формат: имя_папки|https://адрес.git ; строки с # и пустые пропускаются;
::  кавычки, пробелы, CRLF и BOM допускаются. Файлы *.bak.txt и *report*
::  не считаются списками.
:: ---------------------------------------------------------------

:: Python для работы со списками и сканера: .venv -> uv -> py -> python
:nl_find_python
set "NL_PYMODE="
if exist "%VENV_PY%" set "NL_PYMODE=venv"
if not defined NL_PYMODE (
    uv --version >nul 2>&1
    if not errorlevel 1 set "NL_PYMODE=uv"
)
if not defined NL_PYMODE (
    py -3 --version >nul 2>&1
    if not errorlevel 1 set "NL_PYMODE=py"
)
if not defined NL_PYMODE (
    python --version >nul 2>&1
    if not errorlevel 1 set "NL_PYMODE=python"
)
exit /b 0

:: Извлечь встроенный сканер в %TMPD%\scan_nodes_emb.py (сам Python читает этот .bat,
:: без PowerShell и без закодированных команд)
:scan_extract
set "SCAN_MB=:: --- COMFY_SCAN_PY_BEGIN ---"
set "SCAN_ME=:: --- COMFY_SCAN_PY_END ---"
set "SCAN_PY=%TMPD%\scan_nodes_emb.py"
if not defined TMPD set "SCAN_PY=%TEMP%\scan_nodes_emb.py"
if exist "!SCAN_PY!" del /q "!SCAN_PY!" >nul 2>&1
if "%NL_PYMODE%"=="venv" "%VENV_PY%" -c "import os;t=open(os.environ['SELF_BAT'],'r',encoding='utf-8-sig',newline='').read().replace(chr(13)+chr(10),chr(10));B=os.environ['SCAN_MB'];E=os.environ['SCAN_ME'];b=t.rfind(B);e=t.rfind(E);bad=(b<0 or e<=b);c=t[b:e] if not bad else '';o=[l[3:] for l in c.split(chr(10)) if l.startswith('::@')];open(os.environ['SCAN_PY'],'w',encoding='utf-8',newline=chr(13)+chr(10)).write(chr(10).join(o)+chr(10));raise SystemExit(9 if bad else 0)"
if "%NL_PYMODE%"=="uv" uv run --no-project python -c "import os;t=open(os.environ['SELF_BAT'],'r',encoding='utf-8-sig',newline='').read().replace(chr(13)+chr(10),chr(10));B=os.environ['SCAN_MB'];E=os.environ['SCAN_ME'];b=t.rfind(B);e=t.rfind(E);bad=(b<0 or e<=b);c=t[b:e] if not bad else '';o=[l[3:] for l in c.split(chr(10)) if l.startswith('::@')];open(os.environ['SCAN_PY'],'w',encoding='utf-8',newline=chr(13)+chr(10)).write(chr(10).join(o)+chr(10));raise SystemExit(9 if bad else 0)"
if "%NL_PYMODE%"=="py" py -3 -c "import os;t=open(os.environ['SELF_BAT'],'r',encoding='utf-8-sig',newline='').read().replace(chr(13)+chr(10),chr(10));B=os.environ['SCAN_MB'];E=os.environ['SCAN_ME'];b=t.rfind(B);e=t.rfind(E);bad=(b<0 or e<=b);c=t[b:e] if not bad else '';o=[l[3:] for l in c.split(chr(10)) if l.startswith('::@')];open(os.environ['SCAN_PY'],'w',encoding='utf-8',newline=chr(13)+chr(10)).write(chr(10).join(o)+chr(10));raise SystemExit(9 if bad else 0)"
if "%NL_PYMODE%"=="python" python -c "import os;t=open(os.environ['SELF_BAT'],'r',encoding='utf-8-sig',newline='').read().replace(chr(13)+chr(10),chr(10));B=os.environ['SCAN_MB'];E=os.environ['SCAN_ME'];b=t.rfind(B);e=t.rfind(E);bad=(b<0 or e<=b);c=t[b:e] if not bad else '';o=[l[3:] for l in c.split(chr(10)) if l.startswith('::@')];open(os.environ['SCAN_PY'],'w',encoding='utf-8',newline=chr(13)+chr(10)).write(chr(10).join(o)+chr(10));raise SystemExit(9 if bad else 0)"
if not exist "!SCAN_PY!" exit /b 9
exit /b 0

:: Запуск встроенного сканера: %* - его параметры
:scan_run
if "%NL_PYMODE%"=="venv" "%VENV_PY%" "%SCAN_PY%" %*
if "%NL_PYMODE%"=="uv" uv run --no-project python "%SCAN_PY%" %*
if "%NL_PYMODE%"=="py" py -3 "%SCAN_PY%" %*
if "%NL_PYMODE%"=="python" python "%SCAN_PY%" %*
exit /b %errorlevel%

:: Найти файлы nodes*.txt в ROOT и проверить их. Результат:
::   NL_N - число списков, NL_NAME_i, NL_CNT_i, NL_NORM_i (очищенная копия в TMPD)
::   NL_BUILTIN - число нод во встроенном списке
:nl_collect
set /a NL_N=0
set "NL_TMP=%TMPD%\nodelists"
if not defined TMPD set "NL_TMP=%TEMP%\nodelists_%RANDOM%"
if exist "!NL_TMP!" rd /s /q "!NL_TMP!" >nul 2>&1
mkdir "!NL_TMP!" >nul 2>&1
set "NL_PYOK=0"
if defined NL_PYMODE call :scan_extract
if defined NL_PYMODE if exist "!SCAN_PY!" (
    call :scan_run --check-lists "%ROOT%." --tmpd "!NL_TMP!"
    if exist "!NL_TMP!\nodelists.txt" set "NL_PYOK=1"
)
if "!NL_PYOK!"=="1" (
    for /f "usebackq tokens=1-3 delims=|" %%a in ("!NL_TMP!\nodelists.txt") do (
        set /a NL_N+=1
        set "NL_NAME_!NL_N!=%%b"
        set "NL_CNT_!NL_N!=%%c"
        set "NL_NORM_!NL_N!=!NL_TMP!\nodelist_%%a.txt"
    )
) else (
    if exist "%ROOT%nodes*.txt" echo !C_Y![WARN]!C_Z! Python не найден - файлы nodes*.txt не проверяются и в выборе не предлагаются
)
exit /b 0

:: Выбор источника нод. Ставит NODE_SRC = builtin | file | clean
:node_source_choose
set "NL_BUILTIN=211"
call :nl_find_python
call :nl_collect
echo.
echo ============================================
echo  КАКИЕ НОДЫ СТАВИТЬ?
echo ============================================
set /a NL_OPT=0
for /l %%i in (1,1,!NL_N!) do (
    set /a NL_OPT+=1
    set "NL_KIND_!NL_OPT!=file"
    set "NL_IDX_!NL_OPT!=%%i"
    echo  !NL_OPT!. файл !NL_NAME_%%i! ^(нод: !NL_CNT_%%i!^)
)
set /a NL_OPT+=1
set "NL_KIND_!NL_OPT!=builtin"
set "NL_BUILTIN_OPT=!NL_OPT!"
echo  !NL_OPT!. встроенный список ^(!NL_BUILTIN!^)
set /a NL_OPT+=1
set "NL_KIND_!NL_OPT!=clean"
echo  !NL_OPT!. только ComfyUI + ComfyUI-Manager, без нод ^(чистая установка^)
echo.
echo  Ноды, которых нет в выбранном списке, не удаляются.

:: авторежим: без вопросов - nodes_list.txt, если он есть, иначе встроенный
if not "%AUTO%"=="1" goto :nl_interactive
set "NL_PICK=!NL_BUILTIN_OPT!"
for /l %%i in (1,1,!NL_N!) do if /i "!NL_NAME_%%i!"=="nodes_list.txt" set "NL_PICK=%%i"
echo [авто] выбран пункт !NL_PICK!
goto :nl_apply_pick
:nl_interactive
set "NL_DEF=1"
if !NL_N! equ 0 set "NL_DEF=!NL_BUILTIN_OPT!"
:nl_ask_pick
set "NL_IN="
set /p NL_IN="Выберите пункт [Enter = !NL_DEF!]: "
if not defined NL_IN set "NL_IN=!NL_DEF!"
echo !NL_IN!| findstr /R /X /C:"[0-9][0-9]*" >nul || goto :nl_bad_pick
if !NL_IN! lss 1 goto :nl_bad_pick
if !NL_IN! gtr !NL_OPT! goto :nl_bad_pick
set "NL_PICK=!NL_IN!"
goto :nl_apply_pick
:nl_bad_pick
echo !C_R![ERROR]!C_Z! Неверный выбор.
goto :nl_ask_pick

:nl_apply_pick
set "NODE_SRC="
for %%i in (!NL_PICK!) do set "NODE_SRC=!NL_KIND_%%i!"
if /i "!NODE_SRC!"=="file" (
    for %%i in (!NL_PICK!) do set "NL_SEL=!NL_IDX_%%i!"
    for %%i in (!NL_SEL!) do (
        set "NODE_LIST_NAME=!NL_NAME_%%i!"
        set "NODE_LIST_NORM=!NL_NORM_%%i!"
        set /a NODES_TOTAL=!NL_CNT_%%i!
    )
    echo [SYSTEM] Ноды из файла: !NODE_LIST_NAME! ^(нод: !NODES_TOTAL!^)
    call :trace "nodes source: file !NODE_LIST_NAME! (!NODES_TOTAL!)"
) else if /i "!NODE_SRC!"=="clean" (
    echo [SYSTEM] Чистая установка: только ComfyUI + ComfyUI-Manager, ноды не ставятся
    call :trace "nodes source: clean"
) else (
    set "NODE_SRC=builtin"
    set /a NODES_TOTAL=211
    echo [SYSTEM] Ноды из встроенного списка ^(!NL_BUILTIN!^)
    call :trace "nodes source: builtin"
)
echo.
exit /b 0

:: Ноды из выбранного файла (очищенная копия: одна строка имя|url)
:nodes_from_file
if not exist "!NODE_LIST_NORM!" (
    echo !C_Y![WARN]!C_Z! Очищенный список не найден - ноды из файла не ставились
    exit /b 0
)
for /f "usebackq tokens=1,2 delims=|" %%a in ("!NODE_LIST_NORM!") do call :sync_node "%%a" "%%b"
exit /b 0

:: ---------------------------------------------------------------
::  Пункт 24: сохранить список моих нод (скан custom_nodes) -> nodes_list.txt
:: ---------------------------------------------------------------
:tool_scan_nodes
call :select_root_existing
cls
cd /d "%ROOT%"
echo.
echo ============================================
echo  СОХРАНИТЬ СПИСОК МОИХ НОД ^(скан^)
echo ============================================
echo  Папка установки: !ROOT!
if not exist "%ROOT%ComfyUI\custom_nodes\" (
    echo !C_R![ERROR]!C_Z! В !ROOT! нет папки ComfyUI\custom_nodes - сканировать нечего
    goto :tool_return
)
call :nl_find_python
if not defined NL_PYMODE (
    echo !C_R![ERROR]!C_Z! Не найден Python: нет ComfyUI\.venv и нет uv/python в PATH
    goto :tool_return
)
call :scan_extract
if not exist "!SCAN_PY!" (
    echo !C_R![ERROR]!C_Z! Не удалось извлечь сканер из установщика
    goto :tool_return
)
echo [SYSTEM] Сканирую ComfyUI\custom_nodes ...
call :trace "24: scan nodes"
call :scan_run --root "%ROOT%." --list "%ROOT%nodes_list.txt" --report "%ROOT%nodes_scan_report.txt" --no-block
set "SCAN_RC=!errorlevel!"
echo.
if not "!SCAN_RC!"=="0" echo !C_R![ERROR]!C_Z! Сканер завершился с кодом !SCAN_RC!
if exist "%ROOT%nodes_list.txt" (
    echo !C_G![OK]!C_Z! Список нод: %ROOT%nodes_list.txt
    echo      Отчёт:       %ROOT%nodes_scan_report.txt
    echo      Этот список появится в выборе источника нод на шаге 11.
)
goto :tool_return

:: ---------------------------------------------------------------
::  Пункт 26: добавить свои ноды по ссылкам (nodes_my.txt в Блокноте)
:: ---------------------------------------------------------------
:tool_my_nodes
call :select_root_existing
cls
cd /d "%ROOT%"
echo.
echo ============================================
echo  ДОБАВИТЬ СВОИ НОДЫ ПО ССЫЛКАМ ^(nodes_my.txt^)
echo ============================================
echo  Папка установки: !ROOT!
set "MY_NODES=%ROOT%nodes_my.txt"
if not exist "%MY_NODES%" (
    >  "%MY_NODES%" echo # nodes_my.txt - ваши ссылки на кастомные ноды для ComfyUI_Install_v2.bat
    >> "%MY_NODES%" echo # Вставьте по одной ссылке на GitHub-репозиторий на строку и сохраните файл.
    >> "%MY_NODES%" echo # Поддерживаются форматы:
    >> "%MY_NODES%" echo #   https://github.com/user/ComfyUI-NodeName
    >> "%MY_NODES%" echo #   git clone https://github.com/user/ComfyUI-NodeName.git
    >> "%MY_NODES%" echo #   MyFolder^|https://github.com/user/ComfyUI-NodeName.git
    >> "%MY_NODES%" echo # Строки с # и пустые строки игнорируются.
    >> "%MY_NODES%" echo.
    echo [INFO] Создан шаблон: %MY_NODES%
)
echo [INFO] Открываю %MY_NODES% в Блокноте...
echo        Вставьте ссылки, сохраните ^(Ctrl+S^) и закройте Блокнот.
start /wait "" notepad "%MY_NODES%"

if not defined TMPD set "TMPD=%TEMP%\comfy_inst_%RANDOM%"
if not exist "%TMPD%" mkdir "%TMPD%" >nul 2>&1
set "MN_PARSED=%TMPD%\nodes_my_parsed.txt"
if exist "!MN_PARSED!" del /q "!MN_PARSED!" >nul 2>&1
type nul > "!MN_PARSED!"
set /a MN_CNT=0
set /a MN_BAD=0

for /f "usebackq delims=" %%L in ("%MY_NODES%") do (
    set "MN_RAW=%%~L"
    call :parse_my_nodes_line
)

echo.
if !MN_CNT! equ 0 (
    echo !C_Y![WARN]!C_Z! В %MY_NODES% не найдено ни одной корректной https:// ссылки.
    echo        Файл сохранён — вы можете заполнить его позже в пункте 26.
    goto :tool_return
)

echo !C_G![OK]!C_Z! Найдено корректных ссылок на ноды: !MN_CNT!
if !MN_BAD! gtr 0 echo !C_Y![INFO]!C_Z! Пропущено некорректных/дублирующихся строк: !MN_BAD!
echo.
set /a MN_SHOWN=0
for /f "usebackq tokens=1,2 delims=|" %%a in ("!MN_PARSED!") do (
    set /a MN_SHOWN+=1
    if !MN_SHOWN! leq 25 echo   !MN_SHOWN!. %%a  ^<--  %%b
)
if !MN_CNT! gtr 25 echo   ... и ещё нод: !MN_CNT! всего
echo.
echo  Что сделать со списком nodes_my.txt?
echo    1. Установить сейчас в текущую сборку ^(уже установленные не трогаются^)
echo    2. Просто сохранить список на будущее ^(появится в пункте 25 и на шаге 11^)
echo.
set "MN_ACT="
set /p MN_ACT="Выберите [1 / 2, Enter = 2]: "
if not "!MN_ACT!"=="1" (
    echo !C_G![OK]!C_Z! Список сохранён: %MY_NODES%
    echo        Он автоматически появится в выборе файлов nodes*.txt ^(пункт 25 и шаг 11^).
    goto :tool_return
)

if not exist "%ROOT%ComfyUI\custom_nodes\" (
    echo !C_R![ERROR]!C_Z! В !ROOT! нет папки ComfyUI\custom_nodes — сначала установите ComfyUI.
    echo        Список сохранён в %MY_NODES% и будет доступен при установке.
    goto :tool_return
)
where git >nul 2>&1
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Git не найден в PATH — сначала выполните пункт 5 ^(установка Git^).
    goto :tool_return
)

call :trace "26: install nodes_my.txt (!MN_CNT!)"
set /a MN_OK=0
set /a MN_SKIP=0
set /a MN_FAIL=0
set /a MN_I=0
set "GIT_LFS_SKIP_SMUDGE=1"

echo.
for /f "usebackq tokens=1,2 delims=|" %%a in ("!MN_PARSED!") do (
    set /a MN_I+=1
    set "MN_N=%%a"
    set "MN_U=%%b"
    if exist "%ROOT%ComfyUI\custom_nodes\!MN_N!\" (
        set /a MN_SKIP+=1
        echo [SKIP] !MN_I!/!MN_CNT! !MN_N! — уже установлена
    ) else (
        echo [CLONE] !MN_I!/!MN_CNT! !MN_N! ^(!MN_U!^)
        git clone --recurse-submodules "!MN_U!" "%ROOT%ComfyUI\custom_nodes\!MN_N!"
        if errorlevel 1 (
            set /a MN_FAIL+=1
            echo !C_R![ERROR]!C_Z! Не удалось склонировать !MN_N!
        ) else (
            set /a MN_OK+=1
            echo !C_G![OK]!C_Z! !MN_N! установлена
        )
    )
)

echo.
echo [TOTAL] Ноды из nodes_my.txt: установлено: !MN_OK!  уже было: !MN_SKIP!  ошибок: !MN_FAIL!
if !MN_OK! gtr 0 echo [INFO] Если у новых нод есть requirements.txt, запустите пункт 12 ^(зависимости нод^).
if exist "!MN_PARSED!" del /q "!MN_PARSED!" >nul 2>&1
goto :tool_return

:: Разбор одной строки MN_RAW из nodes_my.txt -> запись name|url в MN_PARSED
:parse_my_nodes_line
set "MN_LINE=!MN_RAW!"
if not defined MN_LINE exit /b 0
for /f "tokens=* delims= 	" %%s in ("!MN_LINE!") do set "MN_LINE=%%s"
if not defined MN_LINE exit /b 0
if "!MN_LINE:~0,1!"=="#" exit /b 0
set "MN_NAME="
set "MN_URL="
for /f "tokens=1,2 delims=|" %%a in ("!MN_LINE!") do (
    set "MN_A=%%a"
    set "MN_B=%%b"
)
if defined MN_B (
    for /f "tokens=* delims= 	" %%s in ("!MN_A!") do set "MN_NAME=%%s"
    for /f "tokens=* delims= 	" %%s in ("!MN_B!") do set "MN_URL=%%s"
    set "MN_NAME=!MN_NAME:"=!"
    set "MN_URL=!MN_URL:"=!"
) else (
    set "MN_URL=!MN_LINE:"=!"
)
if /i "!MN_URL:~0,4!"=="git " (
    set "MN_FOUND_URL="
    for %%t in (!MN_URL!) do (
        set "MN_TOK=%%~t"
        if /i "!MN_TOK:~0,8!"=="https://" set "MN_FOUND_URL=!MN_TOK!"
    )
    set "MN_URL=!MN_FOUND_URL!"
)
if not defined MN_URL (
    set /a MN_BAD+=1
    exit /b 0
)
for /f "tokens=1 delims= 	" %%u in ("!MN_URL!") do set "MN_URL=%%u"
if /i not "!MN_URL:~0,8!"=="https://" (
    set /a MN_BAD+=1
    exit /b 0
)
if defined MN_NAME goto :mn_have_name
set "MN_TMP=!MN_URL!"
:mn_strip_slash
if "!MN_TMP:~-1!"=="/" (
    set "MN_TMP=!MN_TMP:~0,-1!"
    goto :mn_strip_slash
)
if /i "!MN_TMP:~-4!"==".git" set "MN_TMP=!MN_TMP:~0,-4!"
for %%F in ("!MN_TMP:/=\!") do set "MN_NAME=%%~nxF"
:mn_have_name
if not defined MN_NAME (
    set /a MN_BAD+=1
    exit /b 0
)
if "!MN_NAME!"=="." set /a MN_BAD+=1 & exit /b 0
if "!MN_NAME!"==".." set /a MN_BAD+=1 & exit /b 0
if not "!MN_NAME:#=!"=="!MN_NAME!" exit /b 0
if /i "!MN_NAME!"=="ComfyUI-Manager" exit /b 0
if /i "!MN_NAME!"=="ComfyUI-Manager.disabled" exit /b 0
findstr /i /b /c:"!MN_NAME!|" "!MN_PARSED!" >nul 2>&1
if not errorlevel 1 (
    set /a MN_BAD+=1
    exit /b 0
)
>> "!MN_PARSED!" echo !MN_NAME!^|!MN_URL!
set /a MN_CNT+=1
exit /b 0

:: ---------------------------------------------------------------
::  Пункт 27: безопасное обновление ядра, UI и шаблонов ComfyUI
::  (без троганья кастомных нод и с защитой PyTorch через torch-constraints.txt)
:: ---------------------------------------------------------------
:tool_update_core
call :select_root_existing
cls
cd /d "%ROOT%"
echo.
echo ============================================
echo  ОБНОВЛЕНИЕ ЯДРА, UI И ШАБЛОНОВ COMFYUI
echo  ^(безопасно: ноды и PyTorch не трогаются^)
echo ============================================
echo  Папка установки: !ROOT!
if not exist "%ROOT%ComfyUI\main.py" (
    echo !C_R![ERROR]!C_Z! В !ROOT! не найден ComfyUI\main.py — обновлять нечего.
    goto :tool_return
)
if not exist "%VENV_PY%" (
    echo !C_R![ERROR]!C_Z! Не найдено виртуальное окружение %VENV_PY%.
    goto :tool_return
)
where git >nul 2>&1
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Git не найден в PATH — сначала выполните пункт 5 ^(установка Git^).
    goto :tool_return
)
where uv >nul 2>&1
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! uv не найден в PATH — сначала выполните пункт 4 ^(установка uv^).
    goto :tool_return
)

echo.
echo [INFO] Перед обновлением закройте работающий ComfyUI.
call :ask_yn "Продолжить безопасное обновление ядра, UI и шаблонов? (Y - да / N - отмена)"
if errorlevel 2 goto :tool_return

:: Проверка, что .venv не заблокирован запущенным процессом ComfyUI
ren "%ROOT%ComfyUI\.venv" ".venv_lockcheck" >nul 2>&1
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Похоже, ComfyUI ещё запущен — папка .venv заблокирована.
    echo        Закройте ComfyUI и повторите пункт 27.
    goto :tool_return
)
ren "%ROOT%ComfyUI\.venv_lockcheck" ".venv" >nul 2>&1

call :use_venv
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Не удалось активировать окружение %VENV_DIR%.
    goto :tool_return
)
call :trace "27: safe update core + UI + templates"

set "CU_CONS="
if exist "%CONSTRAINTS%" (
    set "CU_CONS=-c "%CONSTRAINTS%""
    echo [INFO] Защита PyTorch активна: %CONSTRAINTS%
) else (
    echo !C_Y![WARN]!C_Z! Файл torch-constraints.txt не найден — обновление пойдёт без ограничений
)

echo.
echo [1/3] Обновление ядра ComfyUI ^(git pull --ff-only^)...
git -C "%ROOT%ComfyUI" pull --ff-only
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! git pull --ff-only не выполнен ^(возможно, есть локальные правки в ComfyUI или нет сети^).
    echo        Ядро оставлено без изменений; продолжаю обновление UI и шаблонов...
) else (
    echo !C_G![OK]!C_Z! Ядро ComfyUI обновлено
)

echo.
echo [2/3] Обновление официальных пакетов ^(frontend, workflow-templates, embedded-docs, comfy-kitchen^)...
set "UV_LINK_MODE=copy"
uv pip install -U !CU_CONS! comfyui-frontend-package comfyui-workflow-templates comfyui-embedded-docs comfy-kitchen
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! Не все официальные пакеты обновились без предупреждений — см. вывод выше
) else (
    echo !C_G![OK]!C_Z! Официальные пакеты UI, шаблонов и бэкенда обновлены
)

echo.
echo [3/3] Синхронизация зависимостей ядра ^(ComfyUI\requirements.txt^)...
uv pip install !CU_CONS! -r "%ROOT%ComfyUI\requirements.txt"
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! Синхронизация requirements.txt завершилась с предупреждением — см. вывод выше
) else (
    echo !C_G![OK]!C_Z! Зависимости ядра синхронизированы
)

echo.
echo === АКТУАЛЬНЫЕ ВЕРСИИ ПОСЛЕ ОБНОВЛЕНИЯ ===
set "CU_VER=неизвестно"
for /f "delims=" %%v in ('git -C "%ROOT%ComfyUI" describe --tags --always 2^>nul') do set "CU_VER=%%v"
echo  ComfyUI                    : !CU_VER!
"%VENV_PY%" -c "import importlib.metadata as m; ds={(d.metadata['Name'] or '').lower().replace('_','-'): d.version for d in m.distributions()}; [print(' ' + p.ljust(26) + ' : ' + ds.get(p, 'не установлен')) for p in ('comfyui-frontend-package','comfyui-workflow-templates','comfyui-embedded-docs','comfy-kitchen','torch')]"
echo ==========================================
goto :tool_return

:: ---------------------------------------------------------------
::  Пункт 28: собрать примеры workflow из custom_nodes в workflows\_Examples_Nodes
:: ---------------------------------------------------------------
:tool_collect_workflows
call :select_root_existing
cls
cd /d "%ROOT%"
echo.
echo ============================================
echo  СБОР ПРИМЕРОВ WORKFLOW ИЗ КАСТОМНЫХ НОД
echo ============================================
echo  Папка установки: !ROOT!
if not exist "%ROOT%ComfyUI\custom_nodes\" (
    echo !C_R![ERROR]!C_Z! В !ROOT! нет папки ComfyUI\custom_nodes — сканировать нечего.
    goto :tool_return
)
call :nl_find_python
if not defined NL_PYMODE (
    echo !C_R![ERROR]!C_Z! Не найден Python: нет ComfyUI\.venv и нет uv/python в PATH.
    goto :tool_return
)

if not defined TMPD set "TMPD=%TEMP%\comfy_inst_%RANDOM%"
if not exist "%TMPD%" mkdir "%TMPD%" >nul 2>&1
set "WF_PY=%TMPD%\collect_workflows.py"
if exist "%WF_PY%" del /q "%WF_PY%" >nul 2>&1

>  "%WF_PY%" echo import json, os, shutil, sys
>> "%WF_PY%" echo SKIP_DIRS = {'.git', 'node_modules', '__pycache__', '.venv', 'tests'}
>> "%WF_PY%" echo def find_workflows_dir(root):
>> "%WF_PY%" echo     for ini in (os.path.join(root, 'ComfyUI_Folders.ini'), os.path.join(root, 'ComfyUI', 'ComfyUI_Folders.ini')):
>> "%WF_PY%" echo         if os.path.isfile(ini):
>> "%WF_PY%" echo             try:
>> "%WF_PY%" echo                 for line in open(ini, 'r', encoding='utf-8-sig', errors='ignore'):
>> "%WF_PY%" echo                     s = line.strip()
>> "%WF_PY%" echo                     if s.lower().startswith('workflows='):
>> "%WF_PY%" echo                         val = s.split('=', 1)[1].strip().strip('"')
>> "%WF_PY%" echo                         if val and os.path.isdir(val):
>> "%WF_PY%" echo                             return val
>> "%WF_PY%" echo             except OSError:
>> "%WF_PY%" echo                 pass
>> "%WF_PY%" echo     return os.path.join(root, 'ComfyUI', 'user', 'default', 'workflows')
>> "%WF_PY%" echo def is_workflow(d):
>> "%WF_PY%" echo     if not isinstance(d, dict):
>> "%WF_PY%" echo         return False
>> "%WF_PY%" echo     nodes = d.get('nodes')
>> "%WF_PY%" echo     if isinstance(nodes, list):
>> "%WF_PY%" echo         if isinstance(d.get('links'), list) or 'last_node_id' in d:
>> "%WF_PY%" echo             return True
>> "%WF_PY%" echo         ex = d.get('extra')
>> "%WF_PY%" echo         if isinstance(ex, dict) and ('ds' in ex or 'ue_links' in ex or 'frontendVersion' in ex):
>> "%WF_PY%" echo             return True
>> "%WF_PY%" echo     defs = d.get('definitions')
>> "%WF_PY%" echo     if isinstance(defs, dict) and isinstance(defs.get('subgraphs'), list):
>> "%WF_PY%" echo         return True
>> "%WF_PY%" echo     return False
>> "%WF_PY%" echo def same_file(a, b):
>> "%WF_PY%" echo     try:
>> "%WF_PY%" echo         if not (os.path.getsize(a) == os.path.getsize(b)):
>> "%WF_PY%" echo             return False
>> "%WF_PY%" echo         with open(a, 'rb') as fa, open(b, 'rb') as fb:
>> "%WF_PY%" echo             return fa.read() == fb.read()
>> "%WF_PY%" echo     except OSError:
>> "%WF_PY%" echo         return False
>> "%WF_PY%" echo def main():
>> "%WF_PY%" echo     root = os.path.abspath(sys.argv[1])
>> "%WF_PY%" echo     cn = os.path.join(root, 'ComfyUI', 'custom_nodes')
>> "%WF_PY%" echo     wf_dir = find_workflows_dir(root)
>> "%WF_PY%" echo     out_root = os.path.join(wf_dir, '_Examples_Nodes')
>> "%WF_PY%" echo     os.makedirs(out_root, exist_ok=True)
>> "%WF_PY%" echo     nodes_scanned, nodes_with_wf, copied, skipped = 0, 0, 0, 0
>> "%WF_PY%" echo     for entry in sorted(os.listdir(cn)):
>> "%WF_PY%" echo         node_dir = os.path.join(cn, entry)
>> "%WF_PY%" echo         if not os.path.isdir(node_dir) or entry.startswith('.') or entry in SKIP_DIRS:
>> "%WF_PY%" echo             continue
>> "%WF_PY%" echo         nodes_scanned += 1
>> "%WF_PY%" echo         found_in_node = 0
>> "%WF_PY%" echo         for dp, dns, fns in os.walk(node_dir):
>> "%WF_PY%" echo             dns[:] = [x for x in dns if x not in SKIP_DIRS and not x.startswith('.')]
>> "%WF_PY%" echo             for fn in fns:
>> "%WF_PY%" echo                 if not fn.lower().endswith('.json'):
>> "%WF_PY%" echo                     continue
>> "%WF_PY%" echo                 src = os.path.join(dp, fn)
>> "%WF_PY%" echo                 try:
>> "%WF_PY%" echo                     if os.path.getsize(src) ^> 26214400:
>> "%WF_PY%" echo                         continue
>> "%WF_PY%" echo                     with open(src, 'r', encoding='utf-8-sig', errors='ignore') as f:
>> "%WF_PY%" echo                         data = json.load(f)
>> "%WF_PY%" echo                 except Exception:
>> "%WF_PY%" echo                     continue
>> "%WF_PY%" echo                 if not is_workflow(data):
>> "%WF_PY%" echo                     continue
>> "%WF_PY%" echo                 found_in_node += 1
>> "%WF_PY%" echo                 rel = os.path.relpath(src, node_dir)
>> "%WF_PY%" echo                 dst = os.path.join(out_root, entry, rel)
>> "%WF_PY%" echo                 if os.path.isfile(dst) and same_file(src, dst):
>> "%WF_PY%" echo                     skipped += 1
>> "%WF_PY%" echo                 else:
>> "%WF_PY%" echo                     os.makedirs(os.path.dirname(dst), exist_ok=True)
>> "%WF_PY%" echo                     shutil.copy2(src, dst)
>> "%WF_PY%" echo                     copied += 1
>> "%WF_PY%" echo         if found_in_node ^> 0:
>> "%WF_PY%" echo             nodes_with_wf += 1
>> "%WF_PY%" echo     total = sum(len([f for f in fs if f.lower().endswith('.json')]) for _, _, fs in os.walk(out_root))
>> "%WF_PY%" echo     print(f'[OK] Каталог примеров : {out_root}')
>> "%WF_PY%" echo     print(f'     Проверено нод    : {nodes_scanned}  ^(с примерами: {nodes_with_wf}^)')
>> "%WF_PY%" echo     print(f'     Скопировано новых: {copied}  ^(уже были: {skipped}^)')
>> "%WF_PY%" echo     print(f'     Всего в каталоге : {total}')
>> "%WF_PY%" echo if __name__ == '__main__':
>> "%WF_PY%" echo     main()

echo [SYSTEM] Сканирую ComfyUI\custom_nodes и копирую настоящие workflow...
call :trace "28: collect workflows from custom_nodes"
set "WF_RC=1"
if /i "!NL_PYMODE!"=="venv" (
    "%VENV_PY%" "%WF_PY%" "%ROOT%."
    set "WF_RC=!errorlevel!"
) else if /i "!NL_PYMODE!"=="uv" (
    uv run --no-project --python 3.12 python "%WF_PY%" "%ROOT%."
    set "WF_RC=!errorlevel!"
) else if /i "!NL_PYMODE!"=="py" (
    py -3 "%WF_PY%" "%ROOT%."
    set "WF_RC=!errorlevel!"
) else (
    python "%WF_PY%" "%ROOT%."
    set "WF_RC=!errorlevel!"
)
if exist "%WF_PY%" del /q "%WF_PY%" >nul 2>&1
if not "!WF_RC!"=="0" echo !C_R![ERROR]!C_Z! Сбор примеров завершился с кодом !WF_RC!
goto :tool_return


:: ---------------------------------------------------------------
::  Одна нода: git pull, если папка с .git; сообщение, если папка без git;
::  иначе git clone. Используется встроенным списком и файлами nodes*.txt.
::  Ноды, которых нет в списке, никогда не удаляются.
:: ---------------------------------------------------------------
:sync_node
set "REPO_NAME=%~1"
set "NODE_URL=%~2"
set /a NODE_I+=1
call :bar !NODE_I! %NODES_TOTAL%
echo [SYNC] !BAR! !NODE_I!/%NODES_TOTAL% !REPO_NAME!
if exist "!REPO_NAME!\.git" (
    set "OLDH="
    set "NEWH="
    for /f %%h in ('git -C "!REPO_NAME!" rev-parse HEAD 2^>nul') do set "OLDH=%%h"
    git -C "!REPO_NAME!" pull --ff-only >nul 2>&1
    if errorlevel 1 (
        set /a FAILED+=1
        echo !C_R![ERROR]!C_Z! Не удалось обновить !REPO_NAME!
    ) else (
        for /f %%h in ('git -C "!REPO_NAME!" rev-parse HEAD 2^>nul') do set "NEWH=%%h"
        if "!OLDH!"=="!NEWH!" (
            set /a SKIPPED+=1
            echo [INFO] !REPO_NAME! актуальна
        ) else (
            set /a UPDATED+=1
            echo !C_G![OK]!C_Z! !REPO_NAME! обновлена
        )
        if exist "!REPO_NAME!\.gitmodules" git -C "!REPO_NAME!" submodule update --init --recursive >nul 2>&1
    )
) else if exist "!REPO_NAME!" (
    if "%REINSTALL%"=="1" (
        call :reinstall_nogit_node "!REPO_NAME!" "!NODE_URL!"
    ) else (
        set /a NOGIT+=1
        echo [INFO] !REPO_NAME! установлена без git ^(Manager/ZIP^) - обновляйте её в ComfyUI-Manager
    )
) else (
    echo [DOWNLOAD] Клонирую !NODE_URL!...
    git clone --recurse-submodules !NODE_URL! "!REPO_NAME!" >nul 2>&1
    if errorlevel 1 (
        set /a FAILED+=1
        echo !C_R![ERROR]!C_Z! Не удалось установить !REPO_NAME!
        >> "!CLONELOG!" echo !REPO_NAME!
    ) else (
        set /a INSTALLED+=1
        echo !C_G![OK]!C_Z! !REPO_NAME! установлена
    )
)
exit /b 0

:reinstall_nogit_node
set "RN=%~1"
set "RU=%~2"
if not exist "%BACKUP_DIR%\nogit_nodes" mkdir "%BACKUP_DIR%\nogit_nodes" >nul 2>&1
move "%RN%" "%BACKUP_DIR%\nogit_nodes\%RN%" >nul 2>&1
if errorlevel 1 (
    set /a FAILED+=1
    echo !C_R![ERROR]!C_Z! Не удалось перенести %RN% в резервную копию - пропущено
    exit /b 0
)
git clone --recurse-submodules %RU% "%RN%" >nul 2>&1
if errorlevel 1 (
    set /a FAILED+=1
    echo !C_R![ERROR]!C_Z! Клонирование %RN% не удалось - возвращаю старую папку
    if exist "%RN%" rmdir /s /q "%RN%" >nul 2>&1
    move "%BACKUP_DIR%\nogit_nodes\%RN%" "%RN%" >nul 2>&1
    exit /b 0
)
robocopy "%BACKUP_DIR%\nogit_nodes\%RN%" "%RN%" /E /XC /XN /XO /XD .git __pycache__ /MOV /NFL /NDL /NJH /NJS /NP >nul
set /a INSTALLED+=1
echo !C_G![OK]!C_Z! %RN% пересобрана как git-клон ^(старая копия - в резервной копии^)
exit /b 0


:: ---------------------------------------------------------------
::  Резервная копия и уборка файлов запуска. Копируются в папку
::  _backup_launchers_ДАТА: все старые ярлыки, прежний ComfyUI_Start.bat и
::  ComfyUI_Start.cfg. Старые ярлыки затем переносятся из корня, а
::  ComfyUI_Start.bat позже перезаписывается новым. Если копировать
::  нечего, папка не создаётся.
:: ---------------------------------------------------------------
:backup_launchers
set "LBK_DIR="
set "LBK_HIT=0"
for %%L in (ComfyUI.bat ComfyUI_Frontend.bat ComfyUI_Manager_LegacyUI.bat ComfyUI_Sage.bat ComfyUI_NoDype.bat ComfyUI_Legacy.bat ComfyUI_Legacy_Frontend.bat ComfyUI_Legacy_NoDype.bat ComfyUI_Legacy_Frontend_NoDype.bat ComfyUI_Manager.bat ComfyUI_Manager_Frontend.bat ComfyUI_Manager_NoDype.bat ComfyUI_Manager_Frontend_NoDype.bat ComfyUI_Start.bat) do if exist "%ROOT%%%L" set "LBK_HIT=1"
if "%LBK_HIT%"=="0" exit /b 0
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "LBK_TS=%%t"
set "LBK_DIR=%ROOT%_backup_launchers_%LBK_TS%"
mkdir "%LBK_DIR%" >nul 2>&1
if not exist "%LBK_DIR%\" (
    echo !C_Y![WARN]!C_Z! Не удалось создать папку резервной копии - старые файлы запуска не трогаю
    set "LBK_DIR="
    exit /b 1
)
set /a LBK_N=0
for %%L in (ComfyUI.bat ComfyUI_Frontend.bat ComfyUI_Manager_LegacyUI.bat ComfyUI_Sage.bat ComfyUI_NoDype.bat ComfyUI_Legacy.bat ComfyUI_Legacy_Frontend.bat ComfyUI_Legacy_NoDype.bat ComfyUI_Legacy_Frontend_NoDype.bat ComfyUI_Manager.bat ComfyUI_Manager_Frontend.bat ComfyUI_Manager_NoDype.bat ComfyUI_Manager_Frontend_NoDype.bat ComfyUI_Start.bat ComfyUI_Start.cfg) do (
    if exist "%ROOT%%%L" (
        copy /y "%ROOT%%%L" "%LBK_DIR%\" >nul
        if exist "%LBK_DIR%\%%L" (
            set /a LBK_N+=1
        ) else (
            echo !C_Y![WARN]!C_Z! Не удалось скопировать %%L в резервную копию
        )
    )
)
if !LBK_N! gtr 0 echo !C_G![OK]!C_Z! Резервная копия файлов запуска: !LBK_DIR! ^(файлов: !LBK_N!^)
for %%L in (ComfyUI.bat ComfyUI_Frontend.bat ComfyUI_Manager_LegacyUI.bat ComfyUI_Sage.bat ComfyUI_NoDype.bat ComfyUI_Legacy.bat ComfyUI_Legacy_Frontend.bat ComfyUI_Legacy_NoDype.bat ComfyUI_Legacy_Frontend_NoDype.bat ComfyUI_Manager.bat ComfyUI_Manager_Frontend.bat ComfyUI_Manager_NoDype.bat ComfyUI_Manager_Frontend_NoDype.bat) do (
    if exist "%ROOT%%%L" if exist "%LBK_DIR%\%%L" (
        move /y "%ROOT%%%L" "%LBK_DIR%\" >nul
        if exist "%ROOT%%%L" (
            echo !C_Y![WARN]!C_Z! Не удалось убрать старый файл из корня: %%L
        ) else (
            echo [INFO] Старый файл запуска перенесён в резервную копию: %%L
        )
    )
)
exit /b 0

:: ===================================================================
::  НОВОЕ В ЭТОЙ ВЕРСИИ: самостоятельные подпрограммы (v2.1)
::  Всё ниже добавлено без изменения проверенной логики установки.
:: ===================================================================

:: ---------------------------------------------------------------
::  Выход: любой выход из скрипта проходит через :cleanup_temp
:: ---------------------------------------------------------------
:quit0
set "QCODE=0"
goto :quit
:quit1
set "QCODE=1"
:quit
call :trace "exit code %QCODE%"
if defined COMFY_DONE_FLAG > "%COMFY_DONE_FLAG%" echo done
call :cleanup_temp
if "%FX%"=="1" color
if defined ORIG_CP chcp %ORIG_CP% >nul 2>&1
exit /b %QCODE%

:cleanup_temp
if not defined TMPD exit /b 0
if exist "%TMPD%" rd /s /q "%TMPD%" >nul 2>&1
exit /b 0

:: ---------------------------------------------------------------
::  Цвета / баннер / прогресс-бар (escape-коды в логи не попадают)
:: ---------------------------------------------------------------
:fx_init
set "FX=0"
set "ESC="
set "C_G="
set "C_Y="
set "C_R="
set "C_C="
set "C_Z="
if "%NOFX%"=="1" exit /b 0
ver | findstr /R /C:"Version 1[0-9]\." >nul
if errorlevel 1 exit /b 0
for /f %%a in ('echo prompt $E^| cmd') do set "ESC=%%a"
if not defined ESC exit /b 0
set "FX=1"
color 0A
set "C_G=%ESC%[92m"
set "C_Y=%ESC%[93m"
set "C_R=%ESC%[91m"
set "C_C=%ESC%[96m"
set "C_Z=%ESC%[0m"
exit /b 0

:fx_intro
cls
if "%AUTO%"=="1" goto :fx_banner
if not "%FX%"=="1" goto :fx_banner
powershell -NoProfile -Command "$r=New-Object Random;1..12 | ForEach-Object { $l=-join (1..64 | ForEach-Object {[char]$r.Next(33,126)}); Write-Host $l -ForegroundColor Green; Start-Sleep -Milliseconds 55 };$s='>> INITIALIZING COMFYUI INSTALLER ...';foreach($c in $s.ToCharArray()){Write-Host -NoNewline $c -ForegroundColor Green;Start-Sleep -Milliseconds 12};Write-Host ''" 2>nul
:fx_banner
echo.
echo !C_G!#####  #####  #   #  #####  #   #  #   #  #####!C_Z!
echo !C_G!#      #   #  ## ##  #       # #   #   #    #!C_Z!
echo !C_G!#      #   #  # # #  ####     #    #   #    #!C_Z!
echo !C_G!#      #   #  #   #  #        #    #   #    #!C_Z!
echo !C_G!#####  #####  #   #  #        #    #####  #####!C_Z!
echo !C_C!       У С Т А Н О В Щ И К   v2   -   uv / Python 3.12 / PyTorch 2.15!C_Z!
echo.
exit /b 0

:: вызов: call :bar ТЕКУЩИЙ ВСЕГО   ->  задаёт BAR и PCT
:bar
set "BAR=[--------------------]"
set /a PCT=0
if "%~2"=="0" exit /b 0
set /a PCT=%~1*100/%~2
set /a BF=%~1*20/%~2
set /a BE=20-BF
set "BAR_F=####################"
set "BAR_E=--------------------"
if !BF! gtr 0 set "BAR=[!BAR_F:~0,%BF%!!BAR_E:~0,%BE%!]"
if !BE! leq 0 set "BAR=[!BAR_F!]"
exit /b 0

:ensure_logdir
if not exist "%LOGDIR%" mkdir "%LOGDIR%" >nul 2>&1
exit /b 0

:: Трассировка шагов: logs\install_trace.log (время + шаг). Нужна, чтобы при внезапном обрыве было видно, где он случился.
:trace
if not defined LOGDIR exit /b 0
if not exist "%LOGDIR%" mkdir "%LOGDIR%" >nul 2>&1
>> "%LOGDIR%\install_trace.log" echo %DATE% %TIME% %~1
exit /b 0

:: ---------------------------------------------------------------
::  Окно консоли: настройки для окон с начальным заголовком "ComfyUI Installer"
::  FontSize 0x00140000 = высота 20 px, ширина 0 (авто); WindowSize 0x00280078 = 120x40;
::  ScreenBufferSize 0x23280078 = 120 x 9000. FontFamily 0x36 = TrueType, моноширинный.
:: ---------------------------------------------------------------
:console_setup
reg add "HKCU\Console\ComfyUI Installer" /v FaceName /t REG_SZ /d "Consolas" /f >nul 2>&1
reg add "HKCU\Console\ComfyUI Installer" /v FontFamily /t REG_DWORD /d 0x36 /f >nul 2>&1
reg add "HKCU\Console\ComfyUI Installer" /v FontWeight /t REG_DWORD /d 400 /f >nul 2>&1
reg add "HKCU\Console\ComfyUI Installer" /v FontSize /t REG_DWORD /d 0x00140000 /f >nul 2>&1
reg add "HKCU\Console\ComfyUI Installer" /v WindowSize /t REG_DWORD /d 0x00280078 /f >nul 2>&1
reg add "HKCU\Console\ComfyUI Installer" /v ScreenBufferSize /t REG_DWORD /d 0x23280078 /f >nul 2>&1
exit /b 0

:: ---------------------------------------------------------------
::  Переоткрыть установщик (уже от админа) в новом окне с начальным заголовком
::  "ComfyUI Installer". Временный .cmd в %TEMP% сам выполняет start и ставит
::  COMFY_CONSOLE_OK=1 - этот флаг наследует новое окно, поэтому повторов нет.
::  cmd /c внутри start использует то же правило кавычек, что и страховка:
::      cmd /d /c ""%~f0" %ORIG_ARGS%"
::  При любой ошибке продолжаем в текущем окне.
:: ---------------------------------------------------------------
:console_relaunch
set "CONSOLE_RELAUNCHED=0"
if "%COMFY_NO_CONSOLE_RELAUNCH%"=="1" exit /b 0
set "CONSOLE_CMD=%TEMP%\comfy_relaunch_%RANDOM%%RANDOM%.cmd"
del /q "%TEMP%\comfy_relaunch_*.cmd" >nul 2>&1
> "%CONSOLE_CMD%" echo @echo off
>> "%CONSOLE_CMD%" echo set "COMFY_CONSOLE_OK=1"
>> "%CONSOLE_CMD%" echo start "ComfyUI Installer" /D "%BASE_DIR%." "%SystemRoot%\System32\cmd.exe" /d /c ""%SELF_BAT%" %ORIG_ARGS%"
if not exist "%CONSOLE_CMD%" exit /b 0
findstr /B /C:"start " "%CONSOLE_CMD%" >nul 2>&1
if errorlevel 1 goto :console_relaunch_fail
call "%CONSOLE_CMD%"
if errorlevel 1 goto :console_relaunch_fail
del /q "%CONSOLE_CMD%" >nul 2>&1
set "CONSOLE_RELAUNCHED=1"
exit /b 0
:console_relaunch_fail
del /q "%CONSOLE_CMD%" >nul 2>&1
exit /b 0

:: ---------------------------------------------------------------
::  Выбор корневой папки установки
:: ---------------------------------------------------------------
:set_root
set "ROOT=%~1"
set "VENV_DIR=%~1ComfyUI\.venv"
set "VENV_PY=%~1ComfyUI\.venv\Scripts\python.exe"
set "CONSTRAINTS=%~1torch-constraints.txt"
set "LOGDIR=%~1logs"
set "REPORT=%~1logs\install_report.txt"
set "LOCKFILE=%~1nodes.lock"
set "VENV_ACTIVE=0"
set "UV_CONSTRAINT="
exit /b 0

:: Новая установка: необязательная НОВАЯ нумерованная подпапка (name, name_1, name_2 ... max+1)
:select_root_new
if "%ROOT_SET%"=="1" exit /b 0
set "ROOT_SET=1"
if "%NAME_GIVEN%"=="1" goto :root_name_ready
if not exist "%BASE_DIR%ComfyUI\main.py" goto :root_ask_new
echo [INFO] Рядом с этим файлом уже есть установка ComfyUI
if "%AUTO%"=="1" (
    echo [INFO] Работаю на месте - обновляю её
    exit /b 0
)
set "NAME_IN="
echo.
set /p NAME_IN="Enter = обновить её, или введите имя папки для НОВОЙ установки (латиницей, без пробелов): "
if not defined NAME_IN (
    echo [INFO] Работаю на месте - обновляю существующую установку
    exit /b 0
)
set "COMFY_DIR_NAME=!NAME_IN!"
goto :root_name_ready
:root_ask_new
if "%AUTO%"=="1" exit /b 0
set "NAME_IN="
echo.
set /p NAME_IN="Имя папки для установки - латиницей, без пробелов (пусто = прямо здесь, без подпапки): "
if not defined NAME_IN exit /b 0
set "COMFY_DIR_NAME=!NAME_IN!"
:root_name_ready
set "NEWNAME="
for /f "usebackq delims=" %%n in (`powershell -NoProfile -Command "$d=$env:BASE_DIR; $b=($env:COMFY_DIR_NAME -replace '[\\/:*?\x22<>|]','').Trim().TrimEnd('.').Trim(); if(-not $b){exit 3}; $p=Join-Path $d $b; if(-not (Test-Path -LiteralPath $p)){$b}else{$m=0L; Get-ChildItem -LiteralPath $d -Directory | ForEach-Object { if($_.Name -match ('^'+[regex]::Escape($b)+'_(\d+)$')){ $n=[long]$Matches[1]; if($n -gt $m){$m=$n} } }; '{0}_{1}' -f $b,($m+1)}" 2^>nul`) do set "NEWNAME=%%n"
if not defined NEWNAME (
    echo !C_Y![WARN]!C_Z! Имя папки пустое или недопустимое - ставлю прямо здесь
    exit /b 0
)
mkdir "%BASE_DIR%!NEWNAME!" >nul 2>&1
if not exist "%BASE_DIR%!NEWNAME!\" (
    echo !C_Y![WARN]!C_Z! Не удалось создать папку !NEWNAME! - ставлю прямо здесь
    exit /b 0
)
copy /y "!SELF_BAT!" "%BASE_DIR%!NEWNAME!\" >nul 2>&1
call :set_root "%BASE_DIR%!NEWNAME!\"
echo !C_G![OK]!C_Z! Папка установки: !ROOT!
exit /b 0

:: Обновление / переустановка / отдельные пункты: папку не создают. Берётся установка рядом с
:: этим файлом, либо пользователь выбирает существующую папку.
:select_root_existing
if "%ROOT_SET%"=="1" exit /b 0
set "ROOT_SET=1"
if exist "%BASE_DIR%ComfyUI\main.py" exit /b 0
set /a EXN=0
for /f "usebackq delims=" %%n in (`powershell -NoProfile -Command "$d=$env:BASE_DIR; Get-ChildItem -LiteralPath $d -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'ComfyUI\main.py') } | Sort-Object { if($_.Name -match '_(\d+)$'){[long]$Matches[1]}else{-1} } | ForEach-Object Name" 2^>nul`) do (
    set /a EXN+=1
    set "EX_!EXN!=%%n"
)
if !EXN! equ 0 (
    echo [INFO] Рядом с этим файлом установок нет - использую эту папку
    exit /b 0
)
set "EXPICK=!EXN!"
if !EXN! equ 1 goto :ex_chosen
if "%AUTO%"=="1" goto :ex_chosen
echo.
echo Установки рядом с этим файлом:
for /l %%i in (1,1,!EXN!) do echo   %%i. !EX_%%i!
set "EXIN="
set /p EXIN="Выберите установку [Enter = !EXN!, самая новая]: "
if defined EXIN set "EXPICK=!EXIN!"
:ex_chosen
set "EXSEL="
for %%i in (!EXPICK!) do set "EXSEL=!EX_%%i!"
if not defined EXSEL (
    echo !C_Y![WARN]!C_Z! Неверный выбор - использую эту папку
    exit /b 0
)
call :set_root "%BASE_DIR%!EXSEL!\"
echo !C_G![OK]!C_Z! Работаю с существующей установкой: !EXSEL!
exit /b 0

:: ---------------------------------------------------------------
::  Сервисные пункты 19-22 (для существующей установки)
:: ---------------------------------------------------------------
:tool_lock
call :select_root_existing
call :write_lock
goto :tool_return
:tool_models
call :select_root_existing
call :shared_models
goto :tool_return
:tool_mirror
call :refresh_git_path
git --version >nul 2>&1
if errorlevel 1 (
    echo !C_R![ERROR]!C_Z! Git не установлен - сначала выполните пункт 5
    goto :tool_return
)
call :git_mirror_check
goto :tool_return
:tool_report
call :select_root_existing
call :write_report
if exist "%REPORT%" type "%REPORT%"
goto :tool_return
:tool_folders
call :select_root_existing
cd /d "%ROOT%"
echo.
echo [ПАПКИ] Модели, input, output и workflows для установки: !ROOT!
set "FP_FORCE=1"
call :fp_run ask
call :fp_run apply
call :write_start_menu
set "LAUNCH_EXTRA="
call :write_start_cfg
set "FP_FORCE="
goto :tool_return

:: ---------------------------------------------------------------
::  Папки ComfyUI: модели, input, output, workflows.
::  Логика - PowerShell-блок в конце этого файла (строки ::#, маркеры
::  COMFY_FOLDERS_PS_BEGIN / END). Выбор хранится в ComfyUI_Folders.ini
::  рядом с установщиком (в папке установки).
::  %1 = ask, show, apply, cfg, shared
:: ---------------------------------------------------------------
:folders_ask
set "FP_FORCE="
call :fp_run ask
exit /b 0

:fp_run
set "FP_ACT=%~1"
set "FP_INI=%ROOT%ComfyUI_Folders.ini"
set "FP_INI2="
set "FP_AUTO=%AUTO%"
if not defined TS for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "TS=%%t"
set "FP_TS=%TS%"
call :trace "folders: %~1"
set "FP_PS1=%TMPD%\comfy_folders_%RANDOM%.ps1"
if not defined TMPD set "FP_PS1=%TEMP%\comfy_folders_%RANDOM%.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SELF_BAT,[Text.Encoding]::UTF8); $b=$t.IndexOf(':: --- COMFY_'+'FOLDERS_PS_BEGIN ---'); $e=$t.IndexOf(':: --- COMFY_'+'FOLDERS_PS_END ---'); if($b -lt 0 -or $e -le $b){ exit 9 }; $c=($t.Substring($b,$e-$b) -split [char]10 | Where-Object { $_.StartsWith('::#') } | ForEach-Object { $_.Substring(3).TrimEnd([char]13) }) -join [char]10; [IO.File]::WriteAllText($env:FP_PS1,$c,(New-Object Text.UTF8Encoding($true)))"
set "FP_RC=!errorlevel!"
if not "!FP_RC!"=="0" goto :fp_run_end
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%FP_PS1%"
set "FP_RC=!errorlevel!"
:fp_run_end
del /q "%FP_PS1%" >nul 2>&1
if "!FP_RC!"=="9" echo !C_Y![WARN]!C_Z! В установщике не найден блок настройки папок - папки не изменены
exit /b !FP_RC!

:tool_return
echo.
pause
goto :start_menu

:: ---------------------------------------------------------------
::  Предпроверка: место на диске, длинные пути, путь установки, интернет
:: ---------------------------------------------------------------
:preflight
set "PF_DISK=не проверялось"
set "PF_LP=не проверялось"
set "PF_PATH=ok"
set "PF_NET=не проверялось"
echo.
echo [CHECK] Предпроверка: место на диске, длинные пути, путь установки, интернет
set "FREE_GB="
for /f "delims=" %%f in ('powershell -NoProfile -Command "try{[math]::Floor((Get-PSDrive -Name ($env:ROOT.Substring(0,1))).Free/1GB)}catch{}" 2^>nul') do set "FREE_GB=%%f"
if defined FREE_GB (
    echo !FREE_GB!| findstr /R /C:"^[0-9][0-9]*$" >nul
    if errorlevel 1 set "FREE_GB="
)
if defined FREE_GB (
    set "PF_DISK=!FREE_GB! ГБ свободно"
    if !FREE_GB! lss 30 (
        echo !C_Y![WARN]!C_Z! На диске установки свободно всего !FREE_GB! ГБ - для полной установки нужно около 30 ГБ и больше
    ) else (
        echo !C_G![OK]!C_Z! Свободно на диске установки: !FREE_GB! ГБ
    )
) else (
    echo [INFO] Не удалось узнать свободное место на диске
)

reg query "HKLM\SYSTEM\CurrentControlSet\Control\FileSystem" /v LongPathsEnabled 2>nul | findstr /C:"0x1" >nul
if not errorlevel 1 (
    set "PF_LP=включены"
    echo !C_G![OK]!C_Z! Длинные пути Windows включены
) else (
    reg add "HKLM\SYSTEM\CurrentControlSet\Control\FileSystem" /v LongPathsEnabled /t REG_DWORD /d 1 /f >nul 2>&1
    if errorlevel 1 (
        set "PF_LP=не удалось включить"
        echo !C_Y![WARN]!C_Z! Не удалось включить длинные пути Windows - глубокие папки нод могут не работать
    ) else (
        set "PF_LP=включены сейчас"
        echo !C_G![OK]!C_Z! Длинные пути Windows включены ^(некоторые программы увидят это после перезагрузки^)
    )
)

set "RS=!ROOT!"
if not "!RS: =!"=="!RS!" (
    set "PF_PATH=есть пробелы"
    echo !C_Y![WARN]!C_Z! В пути установки есть пробелы: !ROOT!
    echo        Некоторые пакеты Python и git там ломаются - надёжнее путь вида C:\ComfyUI.
)
powershell -NoProfile -Command "if($env:ROOT -cmatch '[^\x00-\x7F]'){exit 1}else{exit 0}"
if errorlevel 1 (
    set "PF_PATH=есть не-латинские символы"
    echo !C_Y![WARN]!C_Z! В пути установки есть не-латинские символы: !ROOT!
    echo        Инструменты Python там часто ломаются - перенесите файл в простой путь вида C:\ComfyUI.
)
if "!PF_PATH!"=="ok" echo !C_G![OK]!C_Z! Путь установки в порядке
powershell -NoProfile -Command "if(($env:USERPROFILE+$env:TEMP) -cmatch '[^\x00-\x7F]'){exit 1}else{exit 0}"
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! В папке пользователя !USERPROFILE! есть не-латинские символы.
    echo [INFO] ComfyUI_Start.bat будет хранить временные файлы и кэши Triton/torch внутри папки установки.
)

set "PF_NET=OK"
call :net_probe "https://github.com"
call :net_probe "https://pypi.org"
call :net_probe "https://download.pytorch.org"
if "!PF_NET!"=="OK" echo !C_G![OK]!C_Z! Интернет: github.com, pypi.org и download.pytorch.org доступны
exit /b 0

:net_probe
set "HTTP="
for /f %%c in ('curl -s -o nul -L --connect-timeout 8 --max-time 20 -w "%%{http_code}" "%~1"') do set "HTTP=%%c"
if "%HTTP%"=="200" exit /b 0
set "PF_NET=проблема"
echo !C_Y![WARN]!C_Z! Нет доступа к %~1 ^(HTTP %HTTP%^) - проверьте интернет, VPN или прокси
exit /b 1

:: ---------------------------------------------------------------
::  Проверка git-зеркал (подмены url.*.insteadOf) - логика Fix_Git_Mirror.bat
:: ---------------------------------------------------------------
:git_mirror_check
set /a MIRROR_FOUND=0
set /a MIRROR_REMOVED=0
set "MIRROR_STATUS=подмен нет"
set "GIT_PROXY="
echo.
echo [CHECK] Правила подмены URL в git ^(зеркала GitHub^):
for %%S in (global system) do (
    for /f "tokens=1,* delims= " %%a in ('git config --%%S --get-regexp "^url\..*\.(insteadof|pushinsteadof)$" 2^>nul') do (
        set /a MIRROR_FOUND+=1
        echo    !C_Y![WARN]!C_Z! %%S gitconfig: %%a = %%b
    )
)
if !MIRROR_FOUND! equ 0 (
    echo    !C_G![OK]!C_Z! Подмен URL не найдено
    goto :mirror_proxy
)
echo !C_Y![WARN]!C_Z! Эти правила перенаправляют адреса GitHub на другой сервер ^(зеркало^). Клонирование может падать или давать устаревший код.
call :ask_yn "УДАЛИТЬ ЭТИ ПРАВИЛА ПОДМЕНЫ? (Y - да / N - оставить)"
if errorlevel 2 (
    set "MIRROR_STATUS=правила зеркал есть, оставлены"
    goto :mirror_proxy
)
for %%S in (global system) do (
    for /f "tokens=1,* delims= " %%a in ('git config --%%S --get-regexp "^url\..*\.(insteadof|pushinsteadof)$" 2^>nul') do (
        set "KEY=%%a"
        set "SECTION=!KEY:~0,-10!"
        if /i "!KEY:~-14!"==".pushinsteadof" set "SECTION=!KEY:~0,-14!"
        git config --%%S --unset-all "%%a" >nul 2>&1
        if errorlevel 1 (
            echo    !C_R![ERROR]!C_Z! Не удалось удалить %%a - запустите от имени администратора
        ) else (
            set /a MIRROR_REMOVED+=1
            echo    !C_G![FIXED]!C_Z! удалено %%a
            git config --%%S --remove-section "!SECTION!" >nul 2>&1
        )
    )
)
set "MIRROR_STATUS=удалено правил: !MIRROR_REMOVED! из !MIRROR_FOUND!"

:mirror_proxy
echo [CHECK] Настройки прокси:
for /f "tokens=*" %%p in ('git config --get-regexp "^(http|https)\..*proxy$" 2^>nul') do (
    set "GIT_PROXY=yes"
    echo    [INFO] git: %%p
)
if defined HTTP_PROXY (
    set "GIT_PROXY=yes"
    echo    [INFO] HTTP_PROXY=%HTTP_PROXY%
)
if defined HTTPS_PROXY (
    set "GIT_PROXY=yes"
    echo    [INFO] HTTPS_PROXY=%HTTPS_PROXY%
)
if not defined GIT_PROXY echo    !C_G![OK]!C_Z! Прокси не настроен
echo [TEST] git ls-remote https://github.com/comfyanonymous/ComfyUI ...
git ls-remote https://github.com/comfyanonymous/ComfyUI HEAD >nul 2>&1
if errorlevel 1 (
    set "MIRROR_STATUS=!MIRROR_STATUS!; GitHub НЕДОСТУПЕН через git"
    echo    !C_R![FAIL]!C_Z! GitHub недоступен через git - проверьте интернет, VPN или прокси
) else (
    set "MIRROR_STATUS=!MIRROR_STATUS!; GitHub доступен"
    echo    !C_G![OK]!C_Z! GitHub доступен через git
)
exit /b 0

:: ---------------------------------------------------------------
::  Подпрограммы профиля железа (профиль лишь РЕКОМЕНДУЕТ)
:: ---------------------------------------------------------------
:detect_gpu_fallback
:: старый драйвер: запрос compute_cap не поддерживается - берём только имя
for /f "tokens=* delims=" %%a in ('nvidia-smi --query-gpu^=name --format^=csv^,noheader 2^>nul') do (
    if not defined GPU_NAME set "GPU_NAME=%%a"
)
if defined GPU_NAME set "GPU_VENDOR=nvidia"
if defined GPU_NAME call :name_guess
exit /b 0

:name_guess
echo !GPU_NAME!| findstr /I /C:"RTX 50" /C:"RTX PRO 6000 Blackwell" >nul
if not errorlevel 1 set /a GPU_CCN=120
echo !GPU_NAME!| findstr /I /C:"RTX 40" >nul
if not errorlevel 1 set /a GPU_CCN=89
echo !GPU_NAME!| findstr /I /C:"RTX 30" >nul
if not errorlevel 1 set /a GPU_CCN=86
echo !GPU_NAME!| findstr /I /C:"RTX 20" /C:"GTX 16" /C:"TITAN RTX" >nul
if not errorlevel 1 set /a GPU_CCN=75
echo !GPU_NAME!| findstr /I /C:"GTX 10" /C:"GTX 9" /C:"TITAN X" >nul
if not errorlevel 1 set /a GPU_CCN=61
exit /b 0

:detect_other_gpu
set "ANY_N="
set "AMD_N="
set "ARC_N="
set "NV_N="
for /f "usebackq delims=" %%n in (`powershell -NoProfile -Command "(Get-CimInstance Win32_VideoController).Name" 2^>nul`) do call :classify_adapter "%%n"
if defined ANY_N set "GPU_NAME=!ANY_N!"
if defined ANY_N set "GPU_VENDOR=intel"
if defined AMD_N set "GPU_NAME=!AMD_N!"
if defined AMD_N set "GPU_VENDOR=amd"
if defined ARC_N set "GPU_NAME=!ARC_N!"
if defined ARC_N set "GPU_VENDOR=intel_arc"
if defined NV_N set "GPU_NAME=!NV_N!"
if defined NV_N set "GPU_VENDOR=nvidia_nosmi"
exit /b 0

:classify_adapter
set "AN=%~1"
if not defined ANY_N set "ANY_N=!AN!"
echo !AN!| findstr /I /C:"NVIDIA" /C:"GeForce" >nul
if not errorlevel 1 set "NV_N=!AN!"
echo !AN!| findstr /I /C:"Radeon" /C:"AMD" >nul
if not errorlevel 1 set "AMD_N=!AN!"
echo !AN!| findstr /I /C:"Intel" >nul
if not errorlevel 1 (
    echo !AN!| findstr /I /C:"Arc" >nul
    if not errorlevel 1 set "ARC_N=!AN!"
)
exit /b 0

:profile_name
set "PROFILE_NAME=Неизвестный GPU NVIDIA"
if /i "!GPU_GEN!"=="blackwell" set "PROFILE_NAME=Blackwell RTX 50xx - sm_100/sm_120"
if /i "!GPU_GEN!"=="hopper" set "PROFILE_NAME=Hopper - sm_90"
if /i "!GPU_GEN!"=="ada" set "PROFILE_NAME=Ada Lovelace RTX 40xx - sm_89"
if /i "!GPU_GEN!"=="ampere" set "PROFILE_NAME=Ampere RTX 30xx / A100 - sm_80/sm_86"
if /i "!GPU_GEN!"=="turing" set "PROFILE_NAME=Turing RTX 20xx / GTX 16xx - sm_75"
if /i "!GPU_GEN!"=="legacy" set "PROFILE_NAME=Pascal GTX 10xx и старше - sm_6x"
if /i "!GPU_GEN!"=="intel_arc" set "PROFILE_NAME=Intel Arc, XPU"
if /i "!GPU_GEN!"=="cpu" set "PROFILE_NAME=Нет поддерживаемого GPU - только CPU"
exit /b 0

:: Рекомендуемый план по GPU_GEN / драйверу / VRAM. Переменные окружения важнее.
:profile_recommend
set "TORCH_CU=cu132"
if /i "!GPU_GEN!"=="legacy" set "TORCH_CU=cu126"
if !DRV_MAJ! gtr 0 if !DRV_MAJ! lss 580 set "TORCH_CU=cu126"
if /i "!GPU_GEN!"=="blackwell" if !DRV_MAJ! gtr 0 if !DRV_MAJ! lss 580 set "TORCH_CU=cu128"
if /i "!GPU_GEN!"=="cpu" set "TORCH_CU=cpu"
if /i "!GPU_GEN!"=="intel_arc" set "TORCH_CU=xpu"
if defined COMFY_TORCH_CU set "TORCH_CU=%COMFY_TORCH_CU%"
call :apply_gen_modes
call :plan_env_overrides
call :vram_flags
call :plan_snapshot
exit /b 0

:plan_env_overrides
if defined COMFY_TORCH_VERSION (
    set "TORCH_VER=%COMFY_TORCH_VERSION%"
    set TORCH_PKGS="torch==%COMFY_TORCH_VERSION%" torchvision torchaudio
    set "TORCH_DESC=torch %COMFY_TORCH_VERSION% + !TORCH_CU! (COMFY_TORCH_VERSION)"
)
if defined COMFY_TORCH_INDEX (
    set "TORCH_ARGS=--index-url %COMFY_TORCH_INDEX%"
    set "TORCH_CU=custom"
    set "TORCH_DESC=свой индекс %COMFY_TORCH_INDEX%"
)
exit /b 0

:vram_flags
set "VRAM_FLAGS="
if /i "!PLAN_KIND!"=="cpu" set "VRAM_FLAGS=--cpu"
if /i "!PLAN_KIND!"=="cuda" if /i "!GPU_VENDOR!"=="nvidia" if !VRAM_MB! gtr 0 if !VRAM_MB! lss 8000 set "VRAM_FLAGS=--lowvram"
exit /b 0

:plan_snapshot
set "REC_TORCH_CU=!TORCH_CU!"
set "REC_TORCH_VER=!TORCH_VER!"
set "REC_TV_VER=!TV_VER!"
set "REC_TORCH_PKGS=!TORCH_PKGS!"
set "REC_TORCH_ARGS=!TORCH_ARGS!"
set "REC_TORCH_DESC=!TORCH_DESC!"
set "REC_PLAN_KIND=!PLAN_KIND!"
set /a REC_SMIN=PLAN_SMIN
set /a REC_SMAX=PLAN_SMAX
set /a REC_DRV=PLAN_DRV
exit /b 0

:plan_restore
set "TORCH_CU=!REC_TORCH_CU!"
set "TORCH_VER=!REC_TORCH_VER!"
set "TV_VER=!REC_TV_VER!"
set "TORCH_PKGS=!REC_TORCH_PKGS!"
set "TORCH_ARGS=!REC_TORCH_ARGS!"
set "TORCH_DESC=!REC_TORCH_DESC!"
set "PLAN_KIND=!REC_PLAN_KIND!"
set /a PLAN_SMIN=REC_SMIN
set /a PLAN_SMAX=REC_SMAX
set /a PLAN_DRV=REC_DRV
exit /b 0

:: Предупредить (не запрещать), если выбранная сборка PyTorch вряд ли заработает на этом GPU/драйвере
:plan_check
if /i "!PLAN_KIND!"=="cuda" (
    if /i not "!GPU_VENDOR!"=="nvidia" if /i not "!GPU_VENDOR!"=="nvidia_nosmi" echo !C_Y![WARN]!C_Z! GPU NVIDIA не найден - CUDA-сборка не сможет использовать видеокарту
    if !GPU_CCN! gtr 0 if !GPU_CCN! lss !PLAN_SMIN! echo !C_Y![WARN]!C_Z! Ваш GPU ^(sm_!GPU_CCN!^) старше самой старой архитектуры в этой сборке ^(sm_!PLAN_SMIN!^) - работать не будет
    if !GPU_CCN! gtr !PLAN_SMAX! echo !C_Y![WARN]!C_Z! Ваш GPU ^(sm_!GPU_CCN!^) новее самой новой архитектуры в этой сборке ^(sm_!PLAN_SMAX!^) - работать не будет
    if !DRV_MAJ! gtr 0 if !DRV_MAJ! lss !PLAN_DRV! echo !C_Y![WARN]!C_Z! Драйвер NVIDIA !DRV_VER! старше !PLAN_DRV! - этой сборке нужен драйвер новее
)
if /i "!PLAN_KIND!"=="xpu" if /i not "!GPU_VENDOR!"=="intel_arc" echo !C_Y![WARN]!C_Z! XPU-сборка для GPU Intel Arc/Xe - а Intel Arc не найден
if /i "!PLAN_KIND!"=="cpu" echo [INFO] PyTorch только для CPU: очень медленно, Sage и Triton не используются
exit /b 0

:: Блок профиля железа. Читает: GPU_NAME GPU_CC DRV_VER VRAM_MB GPU_GEN и рекомендуемый план.
:print_gpu_profile
call :profile_name
set "SHOW_SAGE=!SAGE_MODE!"
if /i "!SAGE_MODE!"=="2+3" set "SHOW_SAGE=SageAttention 2 + 3"
if /i "!SAGE_MODE!"=="2" set "SHOW_SAGE=SageAttention 2"
if /i "!SAGE_MODE!"=="none" set "SHOW_SAGE=нет"
set "SHOW_TRI=!TRITON_MODE!"
if /i "!TRITON_MODE!"=="yes" set "SHOW_TRI=triton-windows"
if /i "!TRITON_MODE!"=="legacy" set "SHOW_TRI=нет, для Turing нужна старая ветка 3.2"
if /i "!TRITON_MODE!"=="none" set "SHOW_TRI=нет"
set "SHOW_FLAGS=!VRAM_FLAGS!"
if not defined VRAM_FLAGS set "SHOW_FLAGS=нет"
echo.
echo !C_C!+--------------------------------------------------------------+!C_Z!
echo !C_C!^|  ПРОФИЛЬ ЖЕЛЕЗА!C_Z!
echo !C_C!+--------------------------------------------------------------+!C_Z!
if defined GPU_NAME (
    echo   GPU          : !GPU_NAME!
    echo   VRAM         : !VRAM_MB! МБ    Compute cap.: !GPU_CC!    Драйвер: !DRV_VER!
) else (
    echo   GPU          : не найден ^(нет nvidia-smi или старый драйвер^)
)
echo   Профиль      : !PROFILE_NAME!
echo   Рекомендуется: !TORCH_DESC!
echo   SageAttention: !SHOW_SAGE!     Triton: !SHOW_TRI!
echo   Флаги запуска: !SHOW_FLAGS!
echo !C_C!+--------------------------------------------------------------+!C_Z!
if /i "!GPU_VENDOR!"=="amd" echo !C_Y![WARN]!C_Z! GPU AMD: ROCm / DirectML этот установщик НЕ поддерживает - будет PyTorch для CPU.
if /i "!GPU_GEN!"=="intel_arc" echo [INFO] Intel Arc: рекомендуется XPU-сборка PyTorch, Sage и Triton пропускаются.
if /i "!GPU_GEN!"=="unknown" echo !C_Y![WARN]!C_Z! Класс GPU неизвестен - Sage/Triton пропускаются. Выберите профиль вручную или задайте COMFY_GPU_GEN.
if /i "!GPU_GEN!"=="legacy" echo !C_Y![WARN]!C_Z! GPU старше RTX 20xx: сборки CUDA 13 его не поддерживают, ставлю сборку CUDA 12.6, без Sage/Triton.
if /i "!GPU_GEN!"=="turing" echo !C_Y![WARN]!C_Z! RTX 20xx/GTX 16xx: Triton 3.3+ и SageAttention 2 не поддерживают Turing.
if !DRV_MAJ! gtr 0 if !DRV_MAJ! lss 580 echo !C_Y![WARN]!C_Z! Драйвер NVIDIA !DRV_VER! старше 580 - обновите до 595+ для сборок CUDA 13.
if !DRV_MAJ! geq 580 if !DRV_MAJ! lss 595 echo [INFO] Драйвер !DRV_VER! работает с колёсами CUDA 13; 595+ нужен только для новейших функций CUDA 13.2.
if defined VRAM_FLAGS echo [INFO] Мало VRAM - рекомендуемый флаг запуска !VRAM_FLAGS! ^(пункт 15 спросит, добавлять ли его^)
call :plan_check
exit /b 0

:: Ручной выбор класса железа (интерактивно). Рекомендация пересчитывается.
:manual_gpu_profile
echo.
echo   Выберите класс железа:
echo    1. Blackwell  RTX 50xx
echo    2. Ada        RTX 40xx
echo    3. Ampere     RTX 30xx / A100
echo    4. Turing     RTX 20xx / GTX 16xx
echo    5. Pascal     GTX 10xx и старше
echo    6. Hopper     H100 / H200
echo    7. Intel Arc  ^(PyTorch XPU^)
echo    8. AMD / нет GPU - только CPU
set "GP="
set /p GP="ВЫБОР [1-8, Enter = оставить найденный]: "
if not defined GP exit /b 0
if "!GP!"=="1" set "GPU_GEN=blackwell"
if "!GP!"=="2" set "GPU_GEN=ada"
if "!GP!"=="3" set "GPU_GEN=ampere"
if "!GP!"=="4" set "GPU_GEN=turing"
if "!GP!"=="5" set "GPU_GEN=legacy"
if "!GP!"=="6" set "GPU_GEN=hopper"
if "!GP!"=="7" set "GPU_GEN=intel_arc"
if "!GP!"=="8" set "GPU_GEN=cpu"
call :profile_recommend
exit /b 0

:: ---------------------------------------------------------------
::  Выбор PyTorch (интерактивно). Рекомендуемый вариант = Enter.
::  Переменные COMFY_TORCH_CU / _VERSION / _INDEX и /auto пропускают список.
:: ---------------------------------------------------------------
:torch_choose
if "%AUTO%"=="1" exit /b 0
if defined COMFY_TORCH_CU exit /b 0
if defined COMFY_TORCH_VERSION exit /b 0
if defined COMFY_TORCH_INDEX exit /b 0
echo.
echo !C_C!--------------------------------------------------------------!C_Z!
echo  СБОРКА PYTORCH - профиль железа лишь РЕКОМЕНДУЕТ, решаете вы
echo !C_C!--------------------------------------------------------------!C_Z!
echo   1. РЕКОМЕНДУЕТСЯ: !REC_TORCH_DESC!   [по умолчанию - Enter]
echo   2. Последняя стабильная, CUDA 13.2  ^(cu132, torch %TORCH_MAIN%^)
echo   3. Последняя стабильная, CUDA 13.4  ^(cu134, torch %TORCH_MAIN%^)
echo   4. CUDA 13.0                 ^(cu130, torch %TORCH_OLD%^)
echo   5. Последняя стабильная, CUDA 12.8  ^(cu128, torch %TORCH_V128%^)
echo   6. CUDA 12.6                 ^(cu126, torch %TORCH_OLD%, для старых GPU и драйверов^)
echo   7. Nightly / preview         ^(свежая dev-сборка, CUDA 13.2^)
echo   8. Только CPU
echo   9. Intel Arc / Xe            ^(XPU-сборка^)
echo  10. Свой вариант              ^(ваша версия torch и/или URL индекса^)
set "TP="
set /p TP="ВЫБОР [1-10, Enter = 1]: "
if not defined TP set "TP=1"
if "!TP!"=="1" call :plan_restore
if "!TP!"=="2" call :torch_pick cu132
if "!TP!"=="3" call :torch_pick cu134
if "!TP!"=="4" call :torch_pick cu130
if "!TP!"=="5" call :torch_pick cu128
if "!TP!"=="6" call :torch_pick cu126
if "!TP!"=="7" call :torch_pick nightly
if "!TP!"=="8" call :torch_pick cpu
if "!TP!"=="9" call :torch_pick xpu
if "!TP!"=="10" call :torch_custom
call :plan_check
echo [INFO] План PyTorch: !TORCH_DESC!
exit /b 0

:torch_pick
set "TORCH_CU=%~1"
call :set_torch_profile
exit /b 0

:torch_custom
set "TC_VER="
set "TC_IDX="
set /p TC_VER="Версия torch (например 2.14.1, Enter = последняя в индексе): "
set /p TC_IDX="URL индекса (например https://download.pytorch.org/whl/cu130, Enter = без него): "
set "TORCH_CU=custom"
set "PLAN_KIND=cuda"
set "TORCH_VER=!TC_VER!"
set "TV_VER="
set TORCH_PKGS=torch torchvision torchaudio
if defined TC_VER set TORCH_PKGS="torch==!TC_VER!" torchvision torchaudio
set "TORCH_ARGS="
if defined TC_IDX set "TORCH_ARGS=--index-url !TC_IDX!"
if not defined TC_IDX set "TORCH_ARGS=--torch-backend auto"
set "TORCH_DESC=свой torch !TC_VER! !TC_IDX!"
set /a PLAN_SMIN=0
set /a PLAN_SMAX=999
set /a PLAN_DRV=0
exit /b 0

:: Восстановить точную сборку из torch-constraints.txt (для пункта 12 и перезакрепления)
:plan_from_constraints
if not exist "%CONSTRAINTS%" exit /b 0
set "RP_T="
set "RP_TV="
for /f "tokens=2 delims==" %%v in ('findstr /B /I /C:"torch==" "%CONSTRAINTS%"') do set "RP_T=%%v"
for /f "tokens=2 delims==" %%v in ('findstr /B /I /C:"torchvision==" "%CONSTRAINTS%"') do set "RP_TV=%%v"
if not defined RP_T exit /b 0
set "RP_L="
for /f "tokens=2 delims=+" %%l in ("!RP_T!") do set "RP_L=%%l"
if not defined RP_L exit /b 0
set TORCH_PKGS="torch==!RP_T!" torchvision torchaudio
if defined RP_TV set TORCH_PKGS="torch==!RP_T!" "torchvision==!RP_TV!" torchaudio
set "TORCH_ARGS=--torch-backend !RP_L!"
if /i "!RP_L!"=="cu134" set "TORCH_ARGS=--index-url https://download.pytorch.org/whl/cu134"
if /i "!RP_L!"=="xpu" set "TORCH_ARGS=--index-url https://download.pytorch.org/whl/xpu"
echo !RP_T!| findstr /C:".dev" >nul
if not errorlevel 1 set "TORCH_ARGS=--pre --index-url https://download.pytorch.org/whl/nightly/!RP_L!"
set "TORCH_CU=!RP_L!"
set "TORCH_DESC=torch !RP_T! (из torch-constraints.txt)"
echo [INFO] Цель перезакрепления из torch-constraints.txt: !RP_T!
exit /b 0

:: ---------------------------------------------------------------
::  Выбор SageAttention / Triton (рекомендация по умолчанию + свободный выбор)
:: ---------------------------------------------------------------
:sage_rec
:: рекомендация по классу GPU и УСТАНОВЛЕННОЙ сборке torch (T_CU)
set "SAGE_MODE=none"
if /i "!GPU_GEN!"=="blackwell" set "SAGE_MODE=2+3"
if /i "!GPU_GEN!"=="hopper" set "SAGE_MODE=2"
if /i "!GPU_GEN!"=="ada" set "SAGE_MODE=2"
if /i "!GPU_GEN!"=="ampere" set "SAGE_MODE=2"
echo !T_CU! | findstr /B /C:"cu13" >nul
if errorlevel 1 set "SAGE_MODE=none"
exit /b 0

:sage_prompt
set "SAGE_REC=5"
if /i "!SAGE_MODE!"=="2+3" set "SAGE_REC=4"
if /i "!SAGE_MODE!"=="2" set "SAGE_REC=2"
echo.
echo   1. sageattn3  - SageAttention 3, только Blackwell RTX 50xx ^(сборка форка под ваш torch^)
echo   2. sageattention 2.2.0 - woct0rdho post6, RTX 30xx/40xx/50xx
echo   3. sageattention 2.2.0 - сборка mengqin точно под ваш torch/CUDA
echo   4. Оба: 2 и 1 ^(RTX 50xx^)
echo   5. Пропустить
echo   Рекомендуется для вашего железа и torch: вариант !SAGE_REC!
:sage_prompt_ask
set "SP="
set /p SP="ВЫБЕРИТЕ [1-5, Enter = !SAGE_REC!]: "
if not defined SP set "SP=!SAGE_REC!"
echo !SP!| findstr /R /C:"^[1-5]$" >nul
if errorlevel 1 goto :sage_prompt_ask
set "SAGE_PICK=!SP!"
set "SW3=0"
if "!SAGE_PICK!"=="1" set "SW3=1"
if "!SAGE_PICK!"=="4" set "SW3=1"
if "!SW3!"=="1" if !GPU_CCN! gtr 0 if !GPU_CCN! lss 100 echo !C_Y![WARN]!C_Z! SageAttention 3 рассчитан на Blackwell ^(sm_100/sm_120^) - на sm_!GPU_CCN! скорее всего не заработает
if not "!SAGE_PICK!"=="5" if !GPU_CCN! gtr 0 if !GPU_CCN! lss 80 echo !C_Y![WARN]!C_Z! SageAttention 2 требует sm_80 или новее ^(Ampere+^) - ваш GPU sm_!GPU_CCN!
if not "!SAGE_PICK!"=="5" (
    echo !T_CU! | findstr /B /C:"cu13" >nul
    if errorlevel 1 echo !C_Y![WARN]!C_Z! Эти колёса собраны под CUDA 13 - здесь torch !T_CU!, установка может не пройти или модуль не загрузится
)
exit /b 0

:triton_prompt
set "TRI_REC=1"
if /i "!TRITON_MODE!"=="none" set "TRI_REC=3"
if /i "!TRITON_MODE!"=="legacy" set "TRI_REC=3"
echo !T_CU! | findstr /B /C:"cu" >nul
if errorlevel 1 set "TRI_REC=3"
echo   Рекомендуется для вашего железа и torch: вариант !TRI_REC!
:triton_prompt_ask
set "TP2="
set /p TP2="ВЫБЕРИТЕ [1-3, Enter = !TRI_REC!]: "
if not defined TP2 set "TP2=!TRI_REC!"
echo !TP2!| findstr /R /C:"^[1-3]$" >nul
if errorlevel 1 goto :triton_prompt_ask
set "TRI_PICK=!TP2!"
if not "!TRI_PICK!"=="3" if !GPU_CCN! gtr 0 if !GPU_CCN! lss 75 echo !C_Y![WARN]!C_Z! Triton не поддерживает Pascal и более старые GPU ^(sm_!GPU_CCN!^)
if "!TRI_PICK!"=="1" if !GPU_CCN! equ 75 echo !C_Y![WARN]!C_Z! Triton 3.3 и новее не поддерживают Turing ^(sm_75^) - его поддерживает вариант 2
exit /b 0

:: ---------------------------------------------------------------
::  install.py каждой ноды (после requirements.txt).  Лог: logs\node_install_py.log
::  Запуск python из venv, текущая папка = папка ноды, COMFYUI_PATH задан, torch защищён.
:: ---------------------------------------------------------------
:run_install_py
call :ensure_logdir
if not defined INSTALLPY_TIMEOUT set "INSTALLPY_TIMEOUT=600"
set "IPLOG=%LOGDIR%\node_install_py.log"
set "IPFAIL=%LOGDIR%\node_install_py_failed.txt"
if exist "%IPLOG%" del /q "%IPLOG%" >nul 2>&1
if exist "%IPFAIL%" del /q "%IPFAIL%" >nul 2>&1
set /a IP_TOTAL=0
set /a IP_OK=0
set /a IP_FAILED=0
set /a IP_ALL=0
for /d %%d in ("%ROOT%ComfyUI\custom_nodes\*") do if exist "%%d\install.py" set /a IP_ALL+=1
if !IP_ALL! equ 0 (
    echo [INFO] Ни у одной ноды нет install.py
    exit /b 0
)
python -m pip --version >nul 2>&1
if errorlevel 1 (
    echo [SYSTEM] Ставлю pip в окружение ^(некоторые install.py вызывают pip^)...
    uv pip install pip >> "%IPLOG%" 2>&1
)
call :trace "install.py: setuptools below 81"
echo [SYSTEM] Ставлю setuptools ниже 81 ^(в новых версиях нет pkg_resources, а старые install.py его импортируют^)...
uv pip install "setuptools<81" >> "%IPLOG%" 2>&1
if errorlevel 1 (echo !C_Y![WARN]!C_Z! setuptools ниже 81 не поставился - install.py с pkg_resources могут упасть) else (echo !C_G![OK]!C_Z! setuptools ниже 81 установлен)
set "PIP_CONSTRAINT=%CONSTRAINTS%"
set "GIT_LFS_SKIP_SMUDGE=1"
set "PIP_DISABLE_PIP_VERSION_CHECK=1"
set "COMFYUI_PATH=%ROOT%ComfyUI"
if exist "%ROOT%ffmpeg\bin\ffmpeg.exe" set "PATH=%ROOT%ffmpeg\bin;%PATH%"
set "IP_OUT=%TMPD%\ip_out.txt"
set "IP_ERR=%TMPD%\ip_err.txt"
set "IP_RCF=%TMPD%\ip_rc.txt"
echo.
echo [SYSTEM] Запускаю install.py у !IP_ALL! нод ^(torch зафиксирован, таймаут %INSTALLPY_TIMEOUT% с на каждую^)...
echo [INFO] Полный лог: %IPLOG%
for /d %%d in ("%ROOT%ComfyUI\custom_nodes\*") do (
    if exist "%%d\install.py" (
        set /a IP_TOTAL+=1
        set "NODE_DIR=%%~fd"
        call :bar !IP_TOTAL! !IP_ALL!
        echo [INSTALL.PY] !BAR! !IP_TOTAL!/!IP_ALL! %%~nxd
        call :trace "install.py !IP_TOTAL!/!IP_ALL! %%~nxd"
        if exist "!IP_RCF!" del /q "!IP_RCF!" >nul 2>&1
        powershell -NoProfile -ExecutionPolicy Bypass -Command "$p=Start-Process -FilePath $env:VENV_PY -ArgumentList 'install.py' -WorkingDirectory $env:NODE_DIR -NoNewWindow -PassThru -RedirectStandardOutput $env:IP_OUT -RedirectStandardError $env:IP_ERR; $null=$p.Handle; if(-not $p.WaitForExit([int]$env:INSTALLPY_TIMEOUT*1000)){ & taskkill.exe /PID $p.Id /T /F | Out-Null; [IO.File]::WriteAllText($env:IP_RCF,'124'); exit 124 }; $p.WaitForExit(); $c=$p.ExitCode; if($c -eq $null){ $c=1 }; [IO.File]::WriteAllText($env:IP_RCF,[string]$c); exit $c"
        set "IP_RC=!errorlevel!"
        if exist "!IP_RCF!" set /p IP_RC=<"!IP_RCF!"
        set "IP_TB=0"
        findstr /C:"Traceback (most recent call last)" /C:"ModuleNotFoundError" "!IP_OUT!" "!IP_ERR!" >nul 2>&1
        if not errorlevel 1 set "IP_TB=1"
        >> "!IPLOG!" echo ===== %%~nxd  exit code !IP_RC!  traceback !IP_TB! =====
        if exist "!IP_OUT!" type "!IP_OUT!" >> "!IPLOG!"
        if exist "!IP_ERR!" type "!IP_ERR!" >> "!IPLOG!"
        if exist "!IP_OUT!" del /q "!IP_OUT!" >nul 2>&1
        if exist "!IP_ERR!" del /q "!IP_ERR!" >nul 2>&1
        set "IP_BAD=0"
        if not "!IP_RC!"=="0" set "IP_BAD=1"
        if "!IP_TB!"=="1" set "IP_BAD=1"
        if "!IP_BAD!"=="0" (
            set /a IP_OK+=1
        ) else (
            set /a IP_FAILED+=1
            set "IP_WHY=код выхода !IP_RC!"
            if "!IP_RC!"=="124" set "IP_WHY=таймаут !INSTALLPY_TIMEOUT! с, дерево процессов убито"
            if "!IP_RC!"=="0" set "IP_WHY=код 0, но в логе Traceback или ModuleNotFoundError"
            echo !C_R![FAIL]!C_Z! %%~nxd install.py: !IP_WHY! - см. лог
            >> "!IPFAIL!" echo %%~nxd  ^(!IP_WHY!^)
        )
    )
)
set "PIP_CONSTRAINT="
call :check_tiny_models
call :hint_dns
echo [REPORT] Нод с install.py: !IP_TOTAL!   успешно: !IP_OK!   с ошибкой: !IP_FAILED!
if exist "%IPFAIL%" echo [REPORT] Список нод с ошибками: !IPFAIL!
exit /b 0

:: ---------------------------------------------------------------
::  После install.py: нулевые и обрезанные файлы моделей (.pt/.pth меньше 1 МБ) в models\ultralytics,
::  sams, mmdets, grounding-dino. Это следы оборванной загрузки (huggingface.co недоступен без VPN).
::  Такие файлы удаляются, чтобы нода скачала модель заново, а не падала на битом файле.
:: ---------------------------------------------------------------
:check_tiny_models
set "TINYLOG=%LOGDIR%\tiny_models_removed.txt"
if exist "%TINYLOG%" del /q "%TINYLOG%" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -Command "$m=Join-Path $env:ROOT 'ComfyUI\models'; $n=0; foreach($sub in 'ultralytics','sams','mmdets','grounding-dino'){ $d=Join-Path $m $sub; if(-not (Test-Path -LiteralPath $d)){continue}; foreach($f in @(Get-ChildItem -LiteralPath $d -Recurse -File -Include *.pt,*.pth)){ if($f.Length -lt 1048576){ Add-Content -LiteralPath $env:TINYLOG -Value ($f.FullName+'  '+$f.Length+' bytes'); Remove-Item -LiteralPath $f.FullName -Force; $n++ } } }; if($n -gt 200){ $n=200 }; exit $n"
set "TINY_N=!errorlevel!"
if !TINY_N! gtr 0 (
    echo !C_Y![WARN]!C_Z! Удалено битых или обрезанных файлов моделей: !TINY_N! - список: !TINYLOG!
    echo [INFO] Обычно так бывает, когда нет доступа к huggingface.co. Включите VPN и запустите пункт 12 ещё раз - нода скачает модель заново.
    call :trace "install.py: removed tiny model files !TINY_N!"
)
exit /b 0

:: Ошибки DNS в логах: huggingface.co / github.com недоступны без VPN
:hint_dns
set "DNS_HIT=0"
if exist "%IPLOG%" findstr /I /C:"getaddrinfo failed" /C:"NameResolutionError" /C:"Failed to resolve" /C:"Temporary failure in name resolution" "%IPLOG%" >nul 2>&1
if not errorlevel 1 if exist "%IPLOG%" set "DNS_HIT=1"
if "!DNS_HIT!"=="1" (
    echo !C_Y![WARN]!C_Z! В логе install.py есть ошибки DNS ^(не удалось найти адрес сервера^): вероятно, huggingface.co или github.com недоступны без VPN.
    echo [INFO] Включите VPN и запустите пункт 12 ^(зависимости и install.py^) ещё раз - скачивание моделей повторится.
    call :trace "install.py: DNS errors in log - VPN hint shown"
)
exit /b 0

:: ---------------------------------------------------------------
::  nodes.lock: запись / чтение
:: ---------------------------------------------------------------
:lock_detect
set "LOCK_MODE=0"
set "LOCKUSE="
if "%LATEST_FLAG%"=="1" exit /b 0
if exist "%LOCKFILE%" set "LOCKUSE=%LOCKFILE%"
if not defined LOCKUSE if exist "%BASE_DIR%nodes.lock" set "LOCKUSE=%BASE_DIR%nodes.lock"
if defined LOCKUSE set "LOCK_MODE=1"
if "%LOCKED_FLAG%"=="1" if not defined LOCKUSE echo !C_Y![WARN]!C_Z! указан /locked, но nodes.lock не найден - беру последние версии
exit /b 0

:write_lock
if not exist "%ROOT%ComfyUI\custom_nodes" (
    echo !C_R![ERROR]!C_Z! В !ROOT! нет ComfyUI\custom_nodes - фиксировать нечего
    exit /b 1
)
call :refresh_git_path
call :use_venv >nul 2>&1
call :detect_torch >nul 2>&1
set /a LOCK_N=0
> "%LOCKFILE%" echo # nodes.lock - one line per node: FOLDER^|URL^|commit
>> "%LOCKFILE%" echo # written %DATE% %TIME% by ComfyUI_Install_v2.bat
>> "%LOCKFILE%" echo #profile=!GPU_GEN! torch=!TORCH_INSTALLED! cuda=!T_CU!
for /f %%h in ('git -C "%ROOT%ComfyUI" rev-parse HEAD 2^>nul') do >> "%LOCKFILE%" echo #comfyui=%%h
for /d %%d in ("%ROOT%ComfyUI\custom_nodes\*") do (
    if exist "%%d\.git" (
        set "LURL="
        set "LCOM="
        for /f "delims=" %%u in ('git -C "%%d" remote get-url origin 2^>nul') do set "LURL=%%u"
        for /f %%h in ('git -C "%%d" rev-parse HEAD 2^>nul') do set "LCOM=%%h"
        if defined LURL if defined LCOM (
            >> "!LOCKFILE!" echo %%~nxd^|!LURL!^|!LCOM!
            set /a LOCK_N+=1
        )
    )
)
echo !C_G![OK]!C_Z! nodes.lock записан: !LOCKFILE! ^(нод: !LOCK_N!^)
exit /b 0

:nodes_from_lock
call :ensure_logdir
set "CLONELOG=%LOGDIR%\node_clone_failed.txt"
if exist "%CLONELOG%" del /q "%CLONELOG%" >nul 2>&1
set /a INSTALLED=0
set /a UPDATED=0
set /a FAILED=0
set /a SKIPPED=0
set /a NOGIT=0
set /a LOCKED_OK=0
set /a LK_TOTAL=0
set /a LK_I=0
for /f "usebackq eol=# tokens=1 delims=|" %%a in ("%LOCKUSE%") do set /a LK_TOTAL+=1
echo [LOCK] Ставлю ноды точно по коммитам из !LOCKUSE! ^(нод: !LK_TOTAL!^) - ключ /latest игнорирует lock
for /f "usebackq eol=# tokens=1-3 delims=|" %%a in ("%LOCKUSE%") do (
    set /a LK_I+=1
    call :bar !LK_I! !LK_TOTAL!
    echo [LOCK] !BAR! !LK_I!/!LK_TOTAL! %%a
    call :lock_node "%%a" "%%b" "%%c"
)
echo [TOTAL] На зафиксированном коммите: !LOCKED_OK! установлено: !INSTALLED! без git: !NOGIT! ошибок: !FAILED!
exit /b 0

:lock_node
set "LN=%~1"
set "LU=%~2"
set "LC=%~3"
if exist "%LN%\.git" goto :ln_have
if exist "%LN%" (
    set /a NOGIT+=1
    echo [INFO] %LN% есть, но без git - оставлено как есть
    exit /b 0
)
echo [DOWNLOAD] Клонирую %LU% ...
git clone --recurse-submodules "%LU%" "%LN%" >nul 2>&1
if errorlevel 1 (
    set /a FAILED+=1
    echo !C_R![ERROR]!C_Z! Не удалось установить %LN%
    >> "!CLONELOG!" echo %LN%
    exit /b 0
)
set /a INSTALLED+=1
goto :ln_checkout
:ln_have
git -C "%LN%" fetch --all --tags -q >nul 2>&1
:ln_checkout
git -C "%LN%" checkout -q -f %LC% >nul 2>&1
if errorlevel 1 (
    set /a FAILED+=1
    echo !C_R![ERROR]!C_Z! %LN%: зафиксированный коммит %LC% не найден
    >> "!CLONELOG!" echo %LN% commit %LC% not found
    exit /b 0
)
if exist "%LN%\.gitmodules" git -C "%LN%" submodule update --init --recursive >nul 2>&1
set /a LOCKED_OK+=1
echo !C_G![OK]!C_Z! %LN% at %LC:~0,10%
exit /b 0

:: текущая папка = ComfyUI: переключиться на коммит ComfyUI из nodes.lock
:lock_comfy_commit
call :lock_detect
if not "%LOCK_MODE%"=="1" exit /b 0
set "LCC="
for /f "tokens=2 delims==" %%h in ('findstr /B /C:"#comfyui=" "%LOCKUSE%"') do set "LCC=%%h"
if not defined LCC exit /b 0
echo [LOCK] Переключаюсь на коммит ComfyUI из nodes.lock: !LCC!
git checkout -q -f !LCC! >nul 2>&1
if errorlevel 1 echo !C_Y![WARN]!C_Z! Зафиксированный коммит ComfyUI не найден - остаюсь на последнем
exit /b 0

:: ---------------------------------------------------------------
::  Общая папка моделей -> ComfyUI\extra_model_paths.yaml (никогда не перезаписывается)
:: ---------------------------------------------------------------
:shared_models
set "MD="
if defined COMFY_MODELS_DIR set "MD=%COMFY_MODELS_DIR%"
if not defined MD if "%AUTO%"=="1" (
    echo [SKIP] Общая папка моделей: в автоматическом режиме задайте COMFY_MODELS_DIR
    exit /b 0
)
if not defined MD (
    echo.
    echo [MODELS] ComfyUI можно направить на одну общую папку моделей ^(удобно для нескольких установок^).
    set /p MD="Путь к общей папке моделей (Enter = пропустить): "
)
if not defined MD exit /b 0
for %%q in ("!MD!") do set "MD=%%~q"
if not exist "!MD!\" (
    echo !C_Y![WARN]!C_Z! Папка не найдена: !MD! - общая папка моделей пропущена
    exit /b 0
)
if not exist "%ROOT%ComfyUI\" (
    echo !C_Y![WARN]!C_Z! В !ROOT! не установлен ComfyUI - общая папка моделей пропущена
    exit /b 0
)
:: Запись секции shared_models в extra_model_paths.yaml: PowerShell-блок папок в конце файла.
:: Файл, созданный не установщиком, не меняется: секция пишется в extra_model_paths.yaml.new.
set "FP_SHARED=!MD!"
call :fp_run shared
if not errorlevel 1 set "SHARED_MODELS=!MD!"
exit /b 0

:: ---------------------------------------------------------------
::  Доп. флаги запуска: рекомендуемый флаг для малой VRAM (с вопросом) + COMFY_EXTRA_ARGS
:: ---------------------------------------------------------------
:launch_extra
set "LAUNCH_EXTRA="
if not defined VRAM_FLAGS goto :launch_extra_env
call :ask_yn "ДОБАВИТЬ РЕКОМЕНДУЕМЫЙ ФЛАГ !VRAM_FLAGS! В ComfyUI_Start.cfg? (Y - да / N - нет)"
if not errorlevel 2 set "LAUNCH_EXTRA=!VRAM_FLAGS!"
:launch_extra_env
if defined COMFY_EXTRA_ARGS set "LAUNCH_EXTRA=!LAUNCH_EXTRA! !COMFY_EXTRA_ARGS!"
exit /b 0

:: ---------------------------------------------------------------
::  Итоговый отчёт: logs\install_report.txt (+ консоль)
:: ---------------------------------------------------------------
:finalize
if not exist "%ROOT%ComfyUI\main.py" exit /b 0
if "%LOCK_FLAG%"=="1" call :write_lock
call :trace "finalize: write_report"
call :write_report
if exist "%REPORT%" type "%REPORT%"
echo.
echo [REPORT] Сохранён: !REPORT!
echo [REPORT] Если что-то не работает - пришлите этот файл, когда просите помощи.
exit /b 0

:rep_file
:: Без блока if (...): иначе скобки в %~1 рвут разбор cmd и обрывают запись отчёта.
>> "%REPORT%" echo %~1:
if exist "%~2" type "%~2" >> "%REPORT%"
if not exist "%~2" >> "%REPORT%" echo нет
exit /b 0

:write_report
call :trace "write_report: collect versions"
call :ensure_logdir
call :refresh_uv_path
call :refresh_git_path
call :detect_gpu
call :profile_name
set "RT_PY="
set "RT_TORCH="
set "RT_CUDA="
set "RT_AVAIL="
set "RT_DEV="
set "RT_UV="
set "RT_GIT="
set "RT_FFV="
for /f "delims=" %%v in ('uv --version 2^>nul') do set "RT_UV=%%v"
for /f "delims=" %%v in ('git --version 2^>nul') do set "RT_GIT=%%v"
call :use_venv
if not errorlevel 1 (
    for /f "delims=" %%v in ('python --version 2^>nul') do set "RT_PY=%%v"
    for /f "delims=" %%v in ('python -c "import torch;print(torch.__version__)" 2^>nul') do set "RT_TORCH=%%v"
    for /f "tokens=1,2" %%a in ('python -c "import torch;print(torch.version.cuda, torch.cuda.is_available())" 2^>nul') do (
        set "RT_CUDA=%%a"
        set "RT_AVAIL=%%b"
    )
    for /f "delims=" %%v in ('python -c "import torch;print(torch.cuda.get_device_name(0))" 2^>nul') do set "RT_DEV=%%v"
    uv pip freeze > "%TMPD%\rep_freeze.txt" 2>nul
)
if exist "%ROOT%ffmpeg\bin\ffmpeg.exe" (
    pushd "%ROOT%ffmpeg\bin"
    for /f "delims=" %%v in ('ffmpeg -version 2^>nul') do if not defined RT_FFV set "RT_FFV=%%v"
    popd
)
set /a RN_ALL=0
if exist "%ROOT%ComfyUI\custom_nodes" for /d %%d in ("%ROOT%ComfyUI\custom_nodes\*") do set /a RN_ALL+=1
set "RC_ID="
for /f %%h in ('git -C "%ROOT%ComfyUI" rev-parse --short HEAD 2^>nul') do set "RC_ID=%%h"

call :trace "write_report: writing file"
>  "%REPORT%" echo ==============================================================
>> "%REPORT%" echo  Отчёт об установке ComfyUI
>> "%REPORT%" echo ==============================================================
>> "%REPORT%" echo Создан      : %DATE% %TIME%
>> "%REPORT%" echo Установщик  : ComfyUI_Install_v2.bat
>> "%REPORT%" echo Папка       : !ROOT!
>> "%REPORT%" echo ComfyUI     : коммит !RC_ID!   канал %COMFYUI_CHANNEL%
>> "%REPORT%" echo.
>> "%REPORT%" echo [Профиль железа]
>> "%REPORT%" echo GPU         : !GPU_NAME!
>> "%REPORT%" echo VRAM        : !VRAM_MB! МБ    compute capability: !GPU_CC!    драйвер: !DRV_VER!
>> "%REPORT%" echo Профиль     : !PROFILE_NAME!    класс: !GPU_GEN!
>> "%REPORT%" echo План torch  : !TORCH_DESC! ^(выбран в этом запуске или рекомендация^)
>> "%REPORT%" echo Флаги запуска: !VRAM_FLAGS!
>> "%REPORT%" echo.
>> "%REPORT%" echo [Версии]
>> "%REPORT%" echo Python      : !RT_PY!
>> "%REPORT%" echo uv          : !RT_UV!
>> "%REPORT%" echo Git         : !RT_GIT!
>> "%REPORT%" echo PyTorch     : !RT_TORCH!    CUDA runtime: !RT_CUDA!    cuda доступна: !RT_AVAIL!
>> "%REPORT%" echo Устройство  : !RT_DEV!
>> "%REPORT%" echo FFmpeg      : !RT_FFV!
>> "%REPORT%" echo Пакеты ^(torch / triton / sage / mslk / onnxruntime / xformers^):
if exist "%TMPD%\rep_freeze.txt" findstr /B /I /C:"torch" /C:"triton" /C:"sageattention" /C:"sageattn3" /C:"mslk" /C:"onnxruntime" /C:"xformers" "%TMPD%\rep_freeze.txt" >> "%REPORT%" 2>nul
if exist "%TMPD%\rep_freeze.txt" del /q "%TMPD%\rep_freeze.txt" >nul 2>&1
>> "%REPORT%" echo.
>> "%REPORT%" echo [Ноды]
>> "%REPORT%" echo Папок нод в custom_nodes: !RN_ALL!
>> "%REPORT%" echo Режим нод   : LOCK_MODE=!LOCK_MODE! ^(1 = установлены по nodes.lock^)
call :trace "write_report: annex files"
call :rep_file "Ноды, не склонированные" "%LOGDIR%\node_clone_failed.txt"
if defined TOTAL_DEPS >> "%REPORT%" echo requirements.txt: нод !TOTAL_DEPS!, успешно !OK_DEPS!, с ошибкой !FAILED_DEPS!
call :rep_file "Ноды с ошибкой requirements.txt" "%LOGDIR%\node_deps_failed.txt"
call :rep_file "Ноды с ошибкой install.py" "%LOGDIR%\node_install_py_failed.txt"
call :rep_file "Удалены битые файлы моделей" "%LOGDIR%\tiny_models_removed.txt"
call :rep_file "Изменения версий пакетов по нодам" "%LOGDIR%\pin_changes.txt"
call :rep_file "uv pip check - ноды с конфликтующими версиями пакетов" "%LOGDIR%\pip_check_nodes.txt"
>> "%REPORT%" echo.
call :trace "write_report: system section"
>> "%REPORT%" echo [Система]
>> "%REPORT%" echo Место       : !PF_DISK!
>> "%REPORT%" echo Длинные пути: !PF_LP!
>> "%REPORT%" echo Путь        : !PF_PATH!
>> "%REPORT%" echo Интернет    : !PF_NET!
>> "%REPORT%" echo Git-зеркала : !MIRROR_STATUS!
if defined SHARED_MODELS >> "%REPORT%" echo Общие модели: !SHARED_MODELS!
if exist "%ROOT%ComfyUI\extra_model_paths.yaml" >> "%REPORT%" echo extra_model_paths.yaml: есть
>> "%REPORT%" echo.
>> "%REPORT%" echo Логи: !LOGDIR!
>> "%REPORT%" echo Трасса шагов: !LOGDIR!\install_trace.log
>> "%REPORT%" echo Когда просите помощи, пришлите ЭТОТ файл ^(install_report.txt^) и папку logs.
>> "%REPORT%" echo ==============================================================
call :trace "write_report: to_utf8_bom"
call :to_utf8_bom "%REPORT%" "%REPORT%"
call :trace "write_report: done"
echo !C_G![OK]!C_Z! Отчёт записан: !REPORT!
exit /b 0

:: %1 = исходный текстовый файл (UTF-8), %2 = куда записать UTF-8 с BOM (можно тот же файл)
:to_utf8_bom
set "BOM_SRC=%~1"
set "BOM_DST=%~2"
if not exist "%BOM_SRC%" exit /b 1
powershell -NoProfile -Command "$s=[IO.File]::ReadAllText($env:BOM_SRC,[Text.Encoding]::UTF8); [IO.File]::WriteAllText($env:BOM_DST,$s,(New-Object Text.UTF8Encoding $true))" >nul 2>&1
exit /b 0

:: ---------------------------------------------------------------
::  Таблица сборок PyTorch (ПРОВЕРЕНО 2026-12-06) -> TORCH_VER TV_VER TORCH_ARGS TORCH_PKGS
::  PLAN_SMIN/SMAX = самая старая/новая архитектура GPU (sm) в колёсах, PLAN_DRV = мин. драйвер
:: ---------------------------------------------------------------
:set_torch_profile
set "TORCH_VER=%TORCH_MAIN%"
set "TV_VER=%TV_MAIN%"
set "PLAN_KIND=cuda"
set /a PLAN_SMIN=75
set /a PLAN_SMAX=120
set /a PLAN_DRV=580
:: uv знает --torch-backend до cu132; для cu134 индекс PyTorch указывается напрямую
set "TORCH_ARGS=--torch-backend !TORCH_CU!"
if /i "!TORCH_CU!"=="cu134" set "TORCH_ARGS=--index-url https://download.pytorch.org/whl/cu134"
if /i "!TORCH_CU!"=="cu130" (
    set "TORCH_VER=%TORCH_OLD%"
    set "TV_VER=%TV_OLD%"
)
if /i "!TORCH_CU!"=="cu126" (
    set "TORCH_VER=%TORCH_OLD%"
    set "TV_VER=%TV_OLD%"
    set /a PLAN_SMIN=50
    set /a PLAN_SMAX=90
    set /a PLAN_DRV=525
)
if /i "!TORCH_CU!"=="cu128" (
    set "TORCH_VER=%TORCH_V128%"
    set "TV_VER=%TV_V128%"
    set /a PLAN_SMIN=70
    set /a PLAN_SMAX=120
    set /a PLAN_DRV=570
)
set TORCH_PKGS="torch==!TORCH_VER!" "torchvision==!TV_VER!" torchaudio
set "TORCH_DESC=torch !TORCH_VER! + !TORCH_CU! (torchvision !TV_VER!)"
if /i "!TORCH_CU!"=="cpu" (
    set "PLAN_KIND=cpu"
    set /a PLAN_SMIN=0
    set /a PLAN_SMAX=999
    set /a PLAN_DRV=0
    set TORCH_PKGS="torch==!TORCH_VER!" torchvision torchaudio
    set "TORCH_DESC=torch !TORCH_VER! только CPU"
)
if /i "!TORCH_CU!"=="xpu" (
    set "PLAN_KIND=xpu"
    set /a PLAN_SMIN=0
    set /a PLAN_SMAX=999
    set /a PLAN_DRV=0
    set "TORCH_ARGS=--index-url https://download.pytorch.org/whl/xpu"
    set TORCH_PKGS="torch==!TORCH_VER!" torchvision torchaudio
    set "TORCH_DESC=torch !TORCH_VER! + xpu (Intel Arc)"
)
if /i "!TORCH_CU!"=="nightly" (
    set "TORCH_VER="
    set "TV_VER="
    set "TORCH_ARGS=--pre --index-url https://download.pytorch.org/whl/nightly/cu132"
    set TORCH_PKGS=torch torchvision torchaudio
    set "TORCH_DESC=ночная dev-сборка + cu132"
)
exit /b 0

:: Переустановка: сохранить профиль железа рядом с резервной копией
:backup_profile
call :detect_gpu
call :profile_name
> "%BACKUP_DIR%\profile.txt" echo GPU: !GPU_NAME!   VRAM !VRAM_MB! MB   cc !GPU_CC!   driver !DRV_VER!
>> "%BACKUP_DIR%\profile.txt" echo Profile: !PROFILE_NAME!   class !GPU_GEN!
>> "%BACKUP_DIR%\profile.txt" echo Torch plan: !TORCH_DESC!
if exist "%LOCKFILE%" copy /y "%LOCKFILE%" "%BACKUP_DIR%\" >nul 2>&1
exit /b 0


:: ---------------------------------------------------------------
::  preview_method in existing Manager config.ini: taesd if a decoder
::  is present, otherwise auto. Only that key is changed.
:: ---------------------------------------------------------------
:set_manager_preview
set "PM_VAL=auto"
if exist "%ROOT%ComfyUI\models\vae_approx\" (
    for %%F in ("%ROOT%ComfyUI\models\vae_approx\*_decoder.pth") do (
        if exist "%%~fF" if %%~zF GTR 0 set "PM_VAL=taesd"
    )
)
set "PM_N=0"
if exist "%ROOT%ComfyUI\user\__manager\config.ini" call :patch_one_ini "%ROOT%ComfyUI\user\__manager\config.ini"
if exist "%ROOT%ComfyUI\user\default\ComfyUI-Manager\config.ini" call :patch_one_ini "%ROOT%ComfyUI\user\default\ComfyUI-Manager\config.ini"
for /d %%D in ("%ROOT%ComfyUI\user\*") do (
    if exist "%%~fD\ComfyUI-Manager\config.ini" call :patch_one_ini "%%~fD\ComfyUI-Manager\config.ini"
    if exist "%%~fD\__manager\config.ini" call :patch_one_ini "%%~fD\__manager\config.ini"
)
if !PM_N! gtr 0 (
    echo !C_G![OK]!C_Z! preview_method = !PM_VAL! записан в конфигах Manager: !PM_N!
) else (
    echo [INFO] config.ini Manager не найден - ключ preview_method не менялся
)
exit /b 0

:patch_one_ini
set "PM_FILE=%~1"
if not exist "%PM_FILE%" exit /b 0
if not defined PM_VAL set "PM_VAL=auto"
powershell -NoProfile -Command "$p=$env:PM_FILE; $v=$env:PM_VAL; if(-not $v){$v='auto'}; if(-not (Test-Path -LiteralPath $p)){exit 0}; $t=[IO.File]::ReadAllText($p); $n=[regex]::Replace($t,'(?im)^(\s*preview_method\s*=\s*).*$',('${1}'+$v)); if($n -eq $t){ if($t -notmatch '(?im)^\s*preview_method\s*='){ if($t -match '(?im)^\[default\]'){ $n=[regex]::Replace($t,'(?im)^(\[default\][^\r\n]*\r?\n)',('${1}'+'preview_method = '+$v+$([Environment]::NewLine)),1) } else { $n=$t.TrimEnd()+$([Environment]::NewLine)+'preview_method = '+$v+$([Environment]::NewLine) } } }; if($n -ne $t){ [IO.File]::WriteAllText($p,$n); exit 2 } else { exit 0 }" >nul 2>&1
if errorlevel 2 (
    echo [INFO] !PM_FILE! : preview_method = !PM_VAL!
    set /a PM_N+=1
)
exit /b 0

:: ---------------------------------------------------------------
::  Write ComfyUI_Start.bat into ROOT from the payload embedded at
::  the end of this file (markers COMFY_START_MENU_BEGIN / END).
:: ---------------------------------------------------------------
:write_start_menu
if not defined ROOT exit /b 0
if not defined SELF_BAT (
    echo !C_Y![WARN]!C_Z! Не известен путь к этому .bat - ComfyUI_Start.bat не записан
    exit /b 0
)
set "SM_SRC=%SELF_BAT%"
set "SM_FINAL=%ROOT%ComfyUI_Start.bat"
set "SM_DST=%ROOT%ComfyUI_Start.bat.new"
if exist "%SM_DST%" del /q "%SM_DST%" >nul 2>&1
powershell -NoProfile -Command "$src=$env:SM_SRC; $dst=$env:SM_DST; if(-not (Test-Path -LiteralPath $src)){exit 1}; $t=[IO.File]::ReadAllText($src,[Text.Encoding]::UTF8); $markB=':: --- '+'COMFY_START_MENU_BEGIN'+' ---'; $markE=':: --- '+'COMFY_START_MENU_END'+' ---'; $a=$t.IndexOf($markB); $b=$t.IndexOf($markE); if($a -lt 0 -or $b -le $a){exit 1}; $chunk=$t.Substring($a,$b-$a); $lines=New-Object System.Collections.Generic.List[string]; foreach($l in ($chunk -split '\r\n|\n')){ if($l.StartsWith('::|')){ [void]$lines.Add($l.Substring(3)) } }; if($lines.Count -lt 10){exit 1}; $out=([string]::Join(\"`r`n\",$lines))+\"`r`n\"; [IO.File]::WriteAllText($dst,$out,(New-Object Text.UTF8Encoding $false))" >nul 2>&1
if not exist "%SM_DST%" (
    echo !C_Y![WARN]!C_Z! Не удалось записать ComfyUI_Start.bat - прежний файл оставлен без изменений
    exit /b 0
)
move /y "%SM_DST%" "%SM_FINAL%" >nul
if exist "%SM_DST%" (
    del /q "%SM_DST%" >nul 2>&1
    echo !C_Y![WARN]!C_Z! Не удалось заменить ComfyUI_Start.bat - прежний файл оставлен без изменений
    exit /b 0
)
echo !C_G![OK]!C_Z! Единый файл запуска записан: !SM_FINAL!
exit /b 0

:: ---------------------------------------------------------------
::  Доп. флаги запуска (LAUNCH_EXTRA) -> ComfyUI_Start.cfg: строка добавляется, если её ещё нет.
::  Остальные строки пользователя не трогаются.
:: ---------------------------------------------------------------
:write_start_cfg
:: Свои строки пользователя в cfg сохраняются; блок COMFY_FOLDERS (input/output) пишет установщик.
set "SC_X="
if defined LAUNCH_EXTRA for /f "tokens=*" %%a in ("!LAUNCH_EXTRA!") do set "SC_X=%%a"
call :fp_run cfg
set "SC_X="
exit /b 0

:: ---------------------------------------------------------------
::  TAESD preview decoders -> ComfyUI\models\vae_approx
::  Existing files with size > 0 are never overwritten.
::  A 0-byte file is treated as a broken download and replaced.
::  Download goes to a temp name and is renamed only on success.
:: ---------------------------------------------------------------
:download_taesd
if not exist "%ROOT%ComfyUI\main.py" (
    echo [SKIP] папка ComfyUI не найдена - модели предпросмотра TAESD пропущены
    exit /b 0
)
set "TAE_DIR=%ROOT%ComfyUI\models\vae_approx"
if not exist "%TAE_DIR%" mkdir "%TAE_DIR%" >nul 2>&1
if not exist "%TAE_DIR%\" (
    echo !C_Y![WARN]!C_Z! Не удалось создать папку !TAE_DIR! - модели TAESD пропущены
    exit /b 0
)
if not defined TMPD set "TMPD=%TEMP%\comfy_taesd_%RANDOM%"
if not exist "%TMPD%" mkdir "%TMPD%" >nul 2>&1
echo [SYSTEM] Модели предпросмотра TAESD в !TAE_DIR!
set /a TAE_OK=0
set /a TAE_SKIP=0
set /a TAE_FAIL=0
call :taesd_one "taesd_decoder.pth"
call :taesd_one "taesdxl_decoder.pth"
call :taesd_one "taesd3_decoder.pth"
call :taesd_one "taef1_decoder.pth"
call :taesd_one "taef2_decoder.pth"
call :taesd_one "taeqi2_1_decoder.pth"
echo [TOTAL] TAESD: скачано: !TAE_OK!  уже есть: !TAE_SKIP!  ошибок: !TAE_FAIL!
if !TAE_FAIL! gtr 0 echo !C_Y![WARN]!C_Z! Часть моделей TAESD не скачалась - это не прерывает установку. Повторите пункт 13 или 15.
exit /b 0

:taesd_one
set "TAE_NAME=%~1"
set "TAE_DST=%TAE_DIR%\%TAE_NAME%"
if exist "%TAE_DST%" (
    set "TAE_SZ=0"
    for %%Z in ("%TAE_DST%") do set "TAE_SZ=%%~zZ"
    if !TAE_SZ! GTR 0 (
        echo [SKIP] !TAE_NAME! уже есть
        set /a TAE_SKIP+=1
        exit /b 0
    )
    echo !C_Y![WARN]!C_Z! !TAE_NAME! пустой ^(0 байт^) - удаляю и скачиваю заново
    del /q "%TAE_DST%" >nul 2>&1
)
set "TAE_TMP=%TMPD%\%TAE_NAME%.part"
if exist "%TAE_TMP%" del /q "%TAE_TMP%" >nul 2>&1
set "TAE_URL1=https://github.com/madebyollin/taesd/raw/main/%TAE_NAME%"
set "TAE_URL2=https://raw.githubusercontent.com/madebyollin/taesd/main/%TAE_NAME%"
echo [DOWNLOAD] !TAE_NAME!...
call :taesd_fetch "%TAE_URL1%" "%TAE_TMP%"
if not exist "%TAE_TMP%" call :taesd_fetch "%TAE_URL2%" "%TAE_TMP%"
if not exist "%TAE_TMP%" (
    echo [INFO] повторная попытка: !TAE_NAME!
    call :taesd_fetch "%TAE_URL1%" "%TAE_TMP%"
)
if not exist "%TAE_TMP%" call :taesd_fetch "%TAE_URL2%" "%TAE_TMP%"
if exist "%TAE_TMP%" (
    set "TAE_SZ=0"
    for %%Z in ("%TAE_TMP%") do set "TAE_SZ=%%~zZ"
    if !TAE_SZ! GTR 0 (
        move /y "%TAE_TMP%" "%TAE_DST%" >nul
        if exist "%TAE_DST%" (
            echo !C_G![OK]!C_Z! !TAE_NAME! скачан
            set /a TAE_OK+=1
            if exist "%TAE_TMP%" del /q "%TAE_TMP%" >nul 2>&1
            exit /b 0
        )
    )
    if exist "%TAE_TMP%" del /q "%TAE_TMP%" >nul 2>&1
)
echo !C_Y![WARN]!C_Z! Не удалось скачать !TAE_NAME!
set /a TAE_FAIL+=1
exit /b 0

:taesd_fetch
set "TAE_FURL=%~1"
set "TAE_FOUT=%~2"
if exist "%TAE_FOUT%" del /q "%TAE_FOUT%" >nul 2>&1
where curl >nul 2>&1
if errorlevel 1 goto :taesd_fetch_ps
curl -L -f --connect-timeout 15 --max-time 180 -o "%TAE_FOUT%" "%TAE_FURL%" >nul 2>&1
goto :taesd_fetch_chk
:taesd_fetch_ps
powershell -NoProfile -Command "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; try { Invoke-WebRequest -UseBasicParsing -Uri $env:TAE_FURL -OutFile $env:TAE_FOUT -TimeoutSec 180 } catch { if(Test-Path -LiteralPath $env:TAE_FOUT){ Remove-Item -LiteralPath $env:TAE_FOUT -Force -ErrorAction SilentlyContinue } }" >nul 2>&1
:taesd_fetch_chk
if exist "%TAE_FOUT%" (
    for %%Z in ("%TAE_FOUT%") do if %%~zZ EQU 0 del /q "%TAE_FOUT%" >nul 2>&1
)
exit /b 0

:: ---------------------------------------------------------------
::  FFmpeg: ВСЕГДА локальная портативная SHARED-сборка в <папка>\ffmpeg (torchcodec /
::  torchaudio нужны shared DLL; статического системного ffmpeg недостаточно).
::  Системный PATH не меняется - ComfyUI_Start.bat ставит ffmpeg\bin первым.
:: ---------------------------------------------------------------
:ensure_ffmpeg
if exist "%ROOT%ffmpeg\bin\ffmpeg.exe" if not "%FFMPEG_UPDATE%"=="1" (
    echo !C_G![OK]!C_Z! Локальный FFmpeg найден - скачивание пропущено
    goto :ffmpeg_version
)
echo [INSTALL] Скачиваю последнюю shared-сборку FFmpeg ^(Gyan.dev, запасной BtbN; без GitHub API^) в папку ffmpeg...
set "FF_ZIP=%TMPD%\ffmpeg.zip"
set "FF_TMP=%TMPD%\ffmpeg_x"
set "FF_DEST=%ROOT%ffmpeg"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $u=$null; try { $p=Invoke-WebRequest -UseBasicParsing 'https://github.com/GyanD/codexffmpeg/releases/latest' -Headers @{'User-Agent'='comfy-installer'}; if($p.BaseResponse.ResponseUri){$f=$p.BaseResponse.ResponseUri.AbsoluteUri}else{$f=$p.BaseResponse.RequestMessage.RequestUri.AbsoluteUri}; $t=$f.Split('/')[-1]; $h=(Invoke-WebRequest -UseBasicParsing ('https://github.com/GyanD/codexffmpeg/releases/expanded_assets/'+$t) -Headers @{'User-Agent'='comfy-installer'}).Content; $m=[regex]::Match($h,'href=.(/GyanD/codexffmpeg/releases/download/[^\x22\x27]*full_build-shared\.zip)'); if($m.Success){$u='https://github.com'+$m.Groups[1].Value} } catch {}; if(-not $u){$u='https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl-shared.zip'; Write-Host '[INFO] Gyan build not resolved - using BtbN shared build'}; Invoke-WebRequest -UseBasicParsing $u -OutFile $env:FF_ZIP; if(Test-Path $env:FF_TMP){Remove-Item $env:FF_TMP -Recurse -Force}; Expand-Archive $env:FF_ZIP -DestinationPath $env:FF_TMP -Force; $d=Get-ChildItem $env:FF_TMP -Directory | Select-Object -First 1; if(Test-Path $env:FF_DEST){Remove-Item $env:FF_DEST -Recurse -Force}; Move-Item $d.FullName $env:FF_DEST -Force"
if exist "%FF_ZIP%" del /q "%FF_ZIP%" >nul 2>&1
if exist "%FF_TMP%" rd /s /q "%FF_TMP%" >nul 2>&1
if exist "%ROOT%ffmpeg\bin\ffmpeg.exe" (
    echo !C_G![OK]!C_Z! Shared-сборка FFmpeg установлена в !ROOT!ffmpeg\bin ^(ComfyUI_Start.bat ставит её первой в PATH^)
) else (
    echo !C_Y![WARN]!C_Z! FFmpeg не скачался - он нужен видео-нодам. Повторите этот шаг или поставьте вручную.
)
:ffmpeg_version
set "FFV="
if exist "%ROOT%ffmpeg\bin\ffmpeg.exe" (
    pushd "%ROOT%ffmpeg\bin"
    for /f "delims=" %%v in ('ffmpeg -version 2^>nul') do if not defined FFV set "FFV=%%v"
    popd
)
if defined FFV echo [INFO] !FFV!
exit /b 0

:: ---------------------------------------------------------------
::  Git LFS: пропуск smudge, чтобы отсутствие git-lfs.exe не ломало клонирование
::  (иначе uv / git reset запустят smudge-фильтр и упадут).
:: ---------------------------------------------------------------
:ensure_git_lfs_skip
set "GIT_LFS_SKIP_SMUDGE=1"
if "%GIT_LFS_READY%"=="1" exit /b 0
where git >nul 2>&1
if errorlevel 1 exit /b 0
where git-lfs >nul 2>&1
if errorlevel 1 (
    echo [INFO] git-lfs не установлен - задан GIT_LFS_SKIP_SMUDGE=1 и filter.lfs.required=false, чтобы отсутствие git-lfs.exe не ломало клонирование
    echo [INFO] Если нужны LFS-файлы: winget install --id GitHub.GitLFS -e   ^(потом перезапустите окно^)
    set "GIT_CONFIG_COUNT=1"
    set "GIT_CONFIG_KEY_0=filter.lfs.required"
    set "GIT_CONFIG_VALUE_0=false"
    set "GIT_LFS_READY=1"
    exit /b 0
)
git lfs install --skip-smudge >nul 2>&1
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! git-lfs найден, но git lfs install --skip-smudge не сработал
) else (
    echo !C_G![OK]!C_Z! git-lfs есть - smudge пропущен, LFS-файлы при установке не скачиваются
)
set "GIT_LFS_READY=1"
exit /b 0

:: ---------------------------------------------------------------
::  requirements каждой ноды: копия во временный файл и встроенные замены.
::  Собственный requirements.txt ноды НИКОГДА не меняется.
::  %1 = имя папки ноды, %2 = путь к её requirements.txt
::  REQFILE = путь к временной копии.
:: ---------------------------------------------------------------
:prep_node_reqs
set "REQFILE=%~2"
set "REQNODE=%~1"
:: Копия лежит В ПАПКЕ НОДЫ: относительные -r includes внутри requirements.txt (Muse и др.) считаются от папки файла
set "REQTMP=%~dp2.comfy_req_tmp.txt"
if exist "%REQTMP%" del /q "%REQTMP%" >nul 2>&1
if not exist "%~2" exit /b 1
copy /y "%~2" "%REQTMP%" >nul 2>&1
if errorlevel 1 (
    set "REQTMP=%TMPD%\req_one.txt"
    copy /y "%~2" "!REQTMP!" >nul
    if errorlevel 1 exit /b 1
)
set "REQFILE=%REQTMP%"
set "REQ_REW=0"
findstr /I /C:"git+" /C:"git://" "%REQTMP%" >nul
if not errorlevel 1 (
    echo [INFO] !REQNODE! тянет пакеты из git - это может занять несколько минут
    >> "!DEPLOG!" echo [INFO] !REQNODE! has git+ dependencies - GIT_LFS_SKIP_SMUDGE=1, timeout UV_HTTP_TIMEOUT=!UV_HTTP_TIMEOUT! s
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:REQTMP; if(-not (Test-Path -LiteralPath $p)){exit 0}; $n=0; $o=foreach($l in (Get-Content -LiteralPath $p)){ if($l -notmatch '^^\s*#' -and $l -match '(?i)transformers' -and $l -match '(?i)git\+'){ $n++; 'transformers' } else { $l } }; if($n -gt 0){ $o | Set-Content -LiteralPath $p -Encoding ascii }; exit $n"
set "REQ_REW=!errorlevel!"
if !REQ_REW! gtr 0 (
    echo !C_Y![WARN]!C_Z! !REQNODE!: transformers из git заменён на пакет 'transformers' с PyPI ^(исходный requirements.txt не изменён^)
    >> "!DEPLOG!" echo [WARN] !REQNODE!: git transformers pin rewritten to PyPI transformers
)
if /i "!REQNODE!"=="ComfyUI-HunyuanVideo-Foley" (
    echo !C_Y![WARN]!C_Z! ComfyUI-HunyuanVideo-Foley хочет transformers из git-ветки v4.49.0-SigLIP-2. Установщик ставит transformers с PyPI; проход reconcile вернёт его, если другая нода понизила версию.
    >> "!DEPLOG!" echo [WARN] Foley v4.49.0-SigLIP-2 transformers branch not installed - using PyPI transformers
)
if /i "!REQNODE!"=="comfyui-if_videoprompts" (
    echo !C_Y![WARN]!C_Z! comfyui-if_videoprompts хочет transformers из git HEAD - клонирование может занять много минут. Установщик ставит transformers с PyPI.
    >> "!DEPLOG!" echo [WARN] if_videoprompts git HEAD transformers pin rewritten to PyPI transformers
)
exit /b 0

:: ---------------------------------------------------------------
::  Финальный проход RECONCILE: обновить уже установленные общие пакеты
::  до последних версий, совместимых с venv и ограничениями torch.
::  Список: RECONCILE_PKGS ^(переменная окружения важнее^). Torch остаётся зафиксирован.
:: ---------------------------------------------------------------
:reconcile_pkgs
echo.
echo [SYSTEM] Обновляю общие пакеты до последних версий, совместимых с venv и ограничениями torch...
call :ensure_constraints
uv pip freeze > "%TMPD%\recon_before.txt" 2>nul
if not exist "%TMPD%\recon_before.txt" (
    echo !C_Y![WARN]!C_Z! Не удалось прочитать список пакетов - reconcile пропущен
    exit /b 0
)
set "RECON_LIST="
for %%p in (%RECONCILE_PKGS%) do (
    findstr /I /B /C:"%%p==" "%TMPD%\recon_before.txt" >nul
    if not errorlevel 1 set "RECON_LIST=!RECON_LIST! %%p"
)
if not defined RECON_LIST (
    echo [INFO] Ни один пакет из списка не установлен - reconcile пропущен
    if exist "%TMPD%\recon_before.txt" del /q "%TMPD%\recon_before.txt" >nul 2>&1
    exit /b 0
)
echo [INFO] Обновляю уже установленные общие пакеты:!RECON_LIST!
echo [INFO] Torch остаётся зафиксирован в %CONSTRAINTS%
if defined DEPLOG >> "!DEPLOG!" echo ===== RECONCILE shared packages =====
uv pip install --upgrade !RECON_LIST! >> "%DEPLOG%" 2>&1
if errorlevel 1 (
    echo !C_Y![WARN]!C_Z! Проход reconcile сообщил о проблемах - см. лог
) else (
    echo !C_G![OK]!C_Z! Общие пакеты согласованы
)
:: Если варианты OpenCV стоят разных версий - выровнять их
call :reconcile_opencv
exit /b 0

:reconcile_opencv
uv pip freeze > "%TMPD%\cvfreeze.txt" 2>nul
if not exist "%TMPD%\cvfreeze.txt" exit /b 0
set "CV_ALIGN="
set "CVPS=%TMPD%\cv_align.ps1"
set "CVOUT=%TMPD%\cv_align.txt"
if exist "%CVOUT%" del /q "%CVOUT%" >nul 2>&1
>  "%CVPS%" echo $ErrorActionPreference='Continue'
>> "%CVPS%" echo $m=@{}
>> "%CVPS%" echo foreach($l in (Get-Content -LiteralPath (Join-Path $env:TMPD 'cvfreeze.txt'))){ if($l -match '^(opencv-python^|opencv-contrib-python^|opencv-python-headless)==(\S+)'){ $m[$Matches[1]]=$Matches[2] } }
>> "%CVPS%" echo if($m.Count -lt 2){ exit 0 }
>> "%CVPS%" echo $vers=@($m.Values ^| Select-Object -Unique)
>> "%CVPS%" echo if($vers.Count -le 1){ exit 0 }
>> "%CVPS%" echo function Nums($s){ @(($s -replace '[^^0-9.].*','') -split '\.' ^| ForEach-Object { if($_ -eq ''){0}else{[int]$_} }) }
>> "%CVPS%" echo function Cmp($a,$b){ $x=Nums $a; $y=Nums $b; $n=[Math]::Max($x.Count,$y.Count); for($i=0;$i -lt $n;$i++){ $dx=0;$dy=0; if($i -lt $x.Count){$dx=$x[$i]}; if($i -lt $y.Count){$dy=$y[$i]}; if($dx -lt $dy){return -1}; if($dx -gt $dy){return 1} }; return 0 }
>> "%CVPS%" echo $best=$vers[0]
>> "%CVPS%" echo foreach($v in $vers){ if((Cmp $v $best) -gt 0){$best=$v} }
>> "%CVPS%" echo $s=($m.Keys ^| ForEach-Object { $_+'=='+$best }) -join ' '
>> "%CVPS%" echo Set-Content -LiteralPath (Join-Path $env:TMPD 'cv_align.txt') -Value $s -Encoding ascii
powershell -NoProfile -ExecutionPolicy Bypass -File "%CVPS%"
if exist "%CVPS%" del /q "%CVPS%" >nul 2>&1
if exist "%CVOUT%" for /f "usebackq delims=" %%a in ("%CVOUT%") do set "CV_ALIGN=%%a"
if exist "%TMPD%\cvfreeze.txt" del /q "%TMPD%\cvfreeze.txt" >nul 2>&1
if exist "%CVOUT%" del /q "%CVOUT%" >nul 2>&1
if not defined CV_ALIGN exit /b 0
echo [INFO] Варианты OpenCV были разных версий - выравниваю до: !CV_ALIGN!
if defined DEPLOG >> "!DEPLOG!" echo ===== RECONCILE opencv align !CV_ALIGN! =====
uv pip install --upgrade !CV_ALIGN! >> "%DEPLOG%" 2>&1
if errorlevel 1 (echo !C_Y![WARN]!C_Z! Выравнивание версий OpenCV сообщило о проблемах) else (echo !C_G![OK]!C_Z! Варианты OpenCV выровнены)
exit /b 0

:: ---------------------------------------------------------------
::  По node_deps.log составить список понижений версий пакетов по нодам
::  (строки uv вида " - pkg==old" / " + pkg==new").
:: ---------------------------------------------------------------
:parse_pin_changes
set "PINLOG=%LOGDIR%\pin_changes.txt"
if exist "%PINLOG%" del /q "%PINLOG%" >nul 2>&1
if not defined DEPLOG set "DEPLOG=%LOGDIR%\node_deps.log"
if not exist "%DEPLOG%" (
    echo [INFO] Нет лога зависимостей нод - сводка изменений версий пропущена
    exit /b 0
)
set "PS1=%TMPD%\pin_changes.ps1"
>  "%PS1%" echo $ErrorActionPreference='Continue'
>> "%PS1%" echo $lines=@(Get-Content -LiteralPath $env:DEPLOG)
>> "%PS1%" echo $cur=''
>> "%PS1%" echo $minus=@{}
>> "%PS1%" echo $plus=@{}
>> "%PS1%" echo $all=New-Object System.Collections.Generic.List[string]
>> "%PS1%" echo function Nums($s){ @(($s -replace '[^^0-9.].*','') -split '\.' ^| ForEach-Object { if($_ -eq ''){0}else{[int]$_} }) }
>> "%PS1%" echo function Cmp($a,$b){ $x=Nums $a; $y=Nums $b; $n=[Math]::Max($x.Count,$y.Count); for($i=0;$i -lt $n;$i++){ $dx=0;$dy=0; if($i -lt $x.Count){$dx=$x[$i]}; if($i -lt $y.Count){$dy=$y[$i]}; if($dx -lt $dy){return -1}; if($dx -gt $dy){return 1} }; return 0 }
>> "%PS1%" echo function Flush { if(-not $script:cur){return}; $rows=@(); foreach($k in @($script:minus.Keys)){ if(-not $script:plus.ContainsKey($k)){continue}; $a=$script:minus[$k]; $b=$script:plus[$k]; if($a -eq $b){continue}; $tag='changed'; if((Cmp $b $a) -lt 0){$tag='DOWNGRADE'}; $rows += ('    '+$k+'  '+$a+' -^> '+$b+'  ['+$tag+']') }; if($rows.Count){ $script:all.Add('NODE  '+$script:cur); foreach($r in $rows){ $script:all.Add($r) }; $script:all.Add('') } }
>> "%PS1%" echo foreach($line in $lines){ if($line -match '^^===== (.+?) ====='){ Flush; $script:cur=$Matches[1].Trim(); $script:minus=@{}; $script:plus=@{}; continue }; if($line -match '^^\s*-\s+([A-Za-z0-9_.-]+)==(\S+)'){ $script:minus[$Matches[1].ToLower()]=$Matches[2] }; if($line -match '^^\s*\+\s+([A-Za-z0-9_.-]+)==(\S+)'){ $script:plus[$Matches[1].ToLower()]=$Matches[2] } }
>> "%PS1%" echo Flush
>> "%PS1%" echo if($all.Count -eq 0){ $all.Add('No per-node package version changes were recorded in the deps log.') }
>> "%PS1%" echo Set-Content -LiteralPath $env:PINLOG -Value $all -Encoding ascii
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%"
if exist "%PS1%" del /q "%PS1%" >nul 2>&1
if exist "%PINLOG%" (
    echo [REPORT] Изменения версий пакетов по нодам: !PINLOG!
    findstr /C:"DOWNGRADE" "%PINLOG%" >nul
    if not errorlevel 1 (
        echo !C_Y![WARN]!C_Z! Некоторые ноды понизили версии общих пакетов - они перечислены в логе изменений, проход reconcile по возможности вернул версии
        findstr /C:"DOWNGRADE" "%PINLOG%"
    )
) else (
    echo [INFO] Сводка изменений версий не записана
)
exit /b 0

:: ---------------------------------------------------------------
::  Связать конфликты `uv pip check` с нодами, которые фиксируют эти пакеты
:: ---------------------------------------------------------------
:map_check_to_nodes
set "CHECKLOG=%LOGDIR%\uv_pip_check.log"
set "CHECKNODES=%LOGDIR%\pip_check_nodes.txt"
if exist "%CHECKNODES%" del /q "%CHECKNODES%" >nul 2>&1
if not exist "%CHECKLOG%" exit /b 0
set "PS2=%TMPD%\pip_check_nodes.ps1"
>  "%PS2%" echo $ErrorActionPreference='Continue'
>> "%PS2%" echo $check=@()
>> "%PS2%" echo if(Test-Path -LiteralPath $env:CHECKLOG){ $check=@(Get-Content -LiteralPath $env:CHECKLOG) }
>> "%PS2%" echo $names=New-Object 'System.Collections.Generic.HashSet[string]'
>> "%PS2%" echo foreach($line in $check){ if($line -match 'The package `([^^`]+)` requires `([^^`]+)`'){ [void]$names.Add($Matches[1].ToLower()); $req=($Matches[2] -replace '[=\x3c\x3e\x21~\[,;\s].*',''); if($req -and @('torch','torchvision','torchaudio') -notcontains $req.ToLower()){ [void]$names.Add($req.ToLower()) } } }
>> "%PS2%" echo $out=New-Object System.Collections.Generic.List[string]
>> "%PS2%" echo $out.Add('uv pip check:')
>> "%PS2%" echo if($check.Count -eq 0){ $out.Add('  (empty log)') } else { foreach($l in $check){ $out.Add('  '+$l) } }
>> "%PS2%" echo $out.Add('')
>> "%PS2%" echo $out.Add('Nodes whose requirements mention a package involved in a conflict:')
>> "%PS2%" echo $root=Join-Path $env:ROOT 'ComfyUI\custom_nodes'
>> "%PS2%" echo $found=0
>> "%PS2%" echo if(Test-Path -LiteralPath $root){ Get-ChildItem -LiteralPath $root -Directory ^| ForEach-Object { $rf=Join-Path $_.FullName 'requirements.txt'; if(-not (Test-Path -LiteralPath $rf)){return}; $hits=@(); foreach($rl in (Get-Content -LiteralPath $rf)){ $t=$rl.Trim(); if(-not $t -or $t -match '^^\s*#'){continue}; $pkg=(($t -replace '^^\s*-\s*e\s+','' -replace '[\s=\x3c\x3e\x21~\[@].*','').ToLower()); if($pkg -and $names.Contains($pkg)){ $hits += $t } }; if($hits.Count){ $found++; $out.Add('  '+$_.Name); foreach($h in $hits){ $out.Add('    '+$h) } } } }
>> "%PS2%" echo if($found -eq 0){ $out.Add('  (none found in node requirements.txt)') }
>> "%PS2%" echo Set-Content -LiteralPath $env:CHECKNODES -Value $out -Encoding ascii
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS2%"
if exist "%PS2%" del /q "%PS2%" >nul 2>&1
if exist "%CHECKNODES%" echo [REPORT] uv pip check по нодам: !CHECKNODES!
exit /b 0

:: --- COMFY_START_MENU_BEGIN ---
::|@echo off
::|for /f "tokens=2 delims=:." %%a in ('chcp') do set "ORIG_CP=%%a"
::|if defined ORIG_CP set "ORIG_CP=%ORIG_CP: =%"
::|chcp 65001 >nul
::|setlocal
::|:: ====================================================================
::|::  ComfyUI_Start.bat - единый файл запуска ComfyUI. UTF-8 без BOM.
::|::  НЕ пересохраняйте в ANSI / Windows-1251. Блокнот: Кодировка UTF-8.
::|::
::|::  Двойной щелчок: вопрос про Sage Attention, затем меню из 8 режимов.
::|::  С параметрами меню пропускается:
::|::    ComfyUI_Start.bat 3             сразу режим 3 (ComfyUI_Legacy_NoDype)
::|::    ComfyUI_Start.bat 3 /nosage     режим 3 без Sage Attention
::|::    ComfyUI_Start.bat /nosage       меню без вопроса, Sage выключен
::|::  Переменная NOSAGE=1 действует так же, как /nosage.
::|::  Доп. флаги ComfyUI: файл ComfyUI_Start.cfg рядом с этим файлом
::|::  (все строки, кроме начинающихся с #, например --lowvram) и переменная
::|::  COMFY_EXTRA_ARGS. Блок COMFY_FOLDERS в cfg пишет установщик (input/output).
::|::  Режимы 1-4 запускаются без флагов Manager: классический Manager из
::|::  custom_nodes (синяя кнопка). Режимы 5-8: --enable-manager.
::|::  Режимы: 1 Legacy, 2 Legacy_Frontend, 3 Legacy_NoDype,
::|::  4 Legacy_Frontend_NoDype, 5 Manager, 6 Manager_Frontend,
::|::  7 Manager_NoDype, 8 Manager_Frontend_NoDype.
::|:: ====================================================================
::|title ComfyUI
::|set "SELF=%~f0"
::|set "HERE=%~dp0"
::|set "SEL="
::|set "PRE_NOSAGE="
::|if "%NOSAGE%"=="1" set "PRE_NOSAGE=1"
::|call :arg "%~1"
::|call :arg "%~2"
::|call :arg "%~3"
::|call :arg "%~4"
::|set "NOSAGE="
::|if defined PRE_NOSAGE set "NOSAGE=1"
::|if not exist "%HERE%ComfyUI\main.py" goto nocomfy
::|call :prep
::|if defined SEL goto picked
::|
::|powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SELF,[Text.Encoding]::UTF8); $i=$t.IndexOf('#PS'+'START'); iex $t.Substring($i)"
::|set "RC=%errorlevel%"
::|:: 10-18 Sage вкл (10 = выход, 11-18 = режимы 1-8). 30-38 Sage выкл (30 = выход).
::|:: Любой другой код - запасной выбор через choice.
::|for %%n in (0 1 2 3 4 5 6 7 8) do (
::|    if "%RC%"=="1%%n" (set "SEL=%%n"& goto picked)
::|    if "%RC%"=="3%%n" (set "SEL=%%n"& set "NOSAGE=1"& goto picked)
::|)
::|
::|:fallback
::|cls
::|echo.
::|echo [INFO] Меню со стрелками недоступно, выбор цифрой.
::|echo.
::|if "%NOSAGE%"=="1" goto sage_done
::|choice /c YN /t 5 /d N /m "Отключить Sage Attention? [Y - да / N - нет] "
::|if errorlevel 2 goto sage_done
::|set "NOSAGE=1"
::|:sage_done
::|echo.
::|echo   1. ComfyUI_Legacy                    - старый Manager, DyPE вкл
::|echo   2. ComfyUI_Legacy_Frontend           - старый Manager + свежий фронтенд
::|echo   3. ComfyUI_Legacy_NoDype             - без DyPE, старый Manager (рекомендуется)
::|echo   4. ComfyUI_Legacy_Frontend_NoDype    - старый Manager + фронтенд, без DyPE
::|echo   5. ComfyUI_Manager                   - новый Manager, DyPE вкл
::|echo   6. ComfyUI_Manager_Frontend          - новый Manager + свежий фронтенд
::|echo   7. ComfyUI_Manager_NoDype            - новый Manager, без DyPE
::|echo   8. ComfyUI_Manager_Frontend_NoDype   - новый Manager + фронтенд, без DyPE
::|echo   0. Выход
::|choice /c 123456780 /n /t 10 /d 3 /m "Выбор [1-8, 0 - выход, через 10 сек - 3]: "
::|set "SEL=%errorlevel%"
::|if "%SEL%"=="9" set "SEL=0"
::|
::|:picked
::|if not defined SEL goto quit
::|if "%SEL%"=="0" goto quit
::|set "MODE_NAME=ComfyUI_Manager_Frontend_NoDype"
::|if "%SEL%"=="1" set "MODE_NAME=ComfyUI_Legacy"
::|if "%SEL%"=="2" set "MODE_NAME=ComfyUI_Legacy_Frontend"
::|if "%SEL%"=="3" set "MODE_NAME=ComfyUI_Legacy_NoDype"
::|if "%SEL%"=="4" set "MODE_NAME=ComfyUI_Legacy_Frontend_NoDype"
::|if "%SEL%"=="5" set "MODE_NAME=ComfyUI_Manager"
::|if "%SEL%"=="6" set "MODE_NAME=ComfyUI_Manager_Frontend"
::|if "%SEL%"=="7" set "MODE_NAME=ComfyUI_Manager_NoDype"
::|set "MODE_FLAGS=--enable-manager"
::|for %%n in (1 2 3 4) do if "%SEL%"=="%%n" set "MODE_FLAGS="
::|for %%n in (2 4 6 8) do if "%SEL%"=="%%n" set "MODE_FLAGS=%MODE_FLAGS% --front-end-version Comfy-Org/ComfyUI_frontend@latest"
::|set "MODE_SHOW=%MODE_FLAGS%"
::|for %%n in (1 2 3 4) do if "%SEL%"=="%%n" set "MODE_SHOW=без флагов Manager%MODE_FLAGS%"
::|set "DYPE_MODE=0"
::|for %%n in (1 2 5 6) do if "%SEL%"=="%%n" set "DYPE_MODE=1"
::|
::|:launch
::|cls
::|echo.
::|echo [INFO] Режим %SEL%: %MODE_NAME%
::|set "SAGEFLAG=--use-sage-attention"
::|if "%NOSAGE%"=="1" set "SAGEFLAG="
::|if "%NOSAGE%"=="1" echo [INFO] Sage Attention выключен ^(NOSAGE=1^)
::|if defined SAGEFLAG if not exist "%HERE%ComfyUI\.venv\Lib\site-packages\sageattention" if not exist "%HERE%ComfyUI\venv\Lib\site-packages\sageattention" (
::|    set "SAGEFLAG="
::|    echo [INFO] SageAttention не установлен — запуск без --use-sage-attention
::|)
::|pushd "%HERE%ComfyUI"
::|set "PATH=%HERE%ffmpeg\bin;%HERE%ComfyUI\ffmpeg\bin;%PATH%"
::|if exist "%HERE%torch-constraints.txt" set "UV_CONSTRAINT=%HERE%torch-constraints.txt"
::|if exist "%HERE%torch-constraints.txt" set "PIP_CONSTRAINT=%HERE%torch-constraints.txt"
::|set "UV_LINK_MODE=copy"
::|set "GIT_LFS_SKIP_SMUDGE=1"
::|set "NONLATIN=0"
::|powershell -NoProfile -Command "if(($env:USERPROFILE+$env:TEMP) -cmatch '[^\x00-\x7F]'){exit 1}else{exit 0}" >nul 2>&1 || set "NONLATIN=1"
::|if "%NONLATIN%"=="1" set "TEMP=%HERE%temp"
::|if "%NONLATIN%"=="1" set "TMP=%HERE%temp"
::|if "%NONLATIN%"=="1" set "TRITON_CACHE_DIR=%HERE%cache\triton"
::|if "%NONLATIN%"=="1" set "TORCHINDUCTOR_CACHE_DIR=%HERE%cache\torchinductor"
::|if "%NONLATIN%"=="1" if not exist "%HERE%temp" mkdir "%HERE%temp"
::|if "%NONLATIN%"=="1" echo [INFO] Не-латинская папка пользователя - временные файлы и кэши Triton/torch хранятся в папке установки
::|set "DYPE_ENABLE_QWEN2D_VAE="
::|if "%DYPE_MODE%"=="1" set "DYPE_ENABLE_QWEN2D_VAE=1"
::|echo [INFO] Превью: %PREVIEW%   Флаги режима: %MODE_SHOW% %LAUNCH_EXTRA%
::|uv run --no-project --python ".venv\Scripts\python.exe" main.py --windows-standalone-build --auto-launch --preview-method %PREVIEW% --preview-size 512 %SAGEFLAG% %MODE_FLAGS% %LAUNCH_EXTRA%
::|popd
::|goto end
::|
::|:nocomfy
::|echo.
::|echo [ERROR] Не найден ComfyUI\main.py рядом с этим файлом: %HERE%
::|echo [INFO] Положите ComfyUI_Start.bat в папку установки, рядом с папкой ComfyUI.
::|
::|:end
::|echo.
::|pause
::|
::|:quit
::|if defined ORIG_CP chcp %ORIG_CP% >nul
::|endlocal
::|exit /b
::|
::|:: Разбор параметра: цифра 1-8 или /nosage
::|:arg
::|if "%~1"=="" exit /b 0
::|if /i "%~1"=="/nosage" set "PRE_NOSAGE=1"
::|if /i "%~1"=="-nosage" set "PRE_NOSAGE=1"
::|if /i "%~1"=="--nosage" set "PRE_NOSAGE=1"
::|for %%n in (1 2 3 4 5 6 7 8) do if "%~1"=="%%n" set "SEL=%%n"
::|exit /b 0
::|
::|:: Метод превью и доп. флаги (cfg + COMFY_EXTRA_ARGS)
::|:prep
::|set "PREVIEW=auto"
::|for %%F in ("%HERE%ComfyUI\models\vae_approx\*_decoder.pth") do if exist "%%~fF" if %%~zF GTR 0 set "PREVIEW=taesd"
::|set "LAUNCH_EXTRA="
::|if exist "%HERE%ComfyUI_Start.cfg" for /f "usebackq eol=# delims=" %%L in ("%HERE%ComfyUI_Start.cfg") do call :addx %%L
::|if defined COMFY_EXTRA_ARGS set "LAUNCH_EXTRA=%LAUNCH_EXTRA% %COMFY_EXTRA_ARGS%"
::|exit /b 0
::|
::|:: Одна строка cfg - добавить к доп. флагам
::|:addx
::|set "LAUNCH_EXTRA=%LAUNCH_EXTRA% %*"
::|exit /b 0
::|#PSSTART
::|$ErrorActionPreference = 'Stop'
::|try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
::|$items = @(
::|  @{ n = 'ComfyUI_Legacy'; dy = 1;
::|     fl = @(, @('без флагов Manager', 'классический Manager из custom_nodes'));
::|     h = 'старый Manager, DyPE вкл';
::|     d = 'Классический Manager, патч DyPE включен. Sage по умолчанию включен.' },
::|  @{ n = 'ComfyUI_Legacy_Frontend'; dy = 1;
::|     fl = @(@('без флагов Manager', 'классический Manager из custom_nodes'), @('--front-end-version ...@latest', 'самый свежий интерфейс, возможны баги'));
::|     h = 'старый Manager + свежий фронтенд';
::|     d = 'Классический Manager и последний фронтенд. Новые функции, но бывают баги.' },
::|  @{ n = 'ComfyUI_Legacy_NoDype'; dy = 0;
::|     fl = @(, @('без флагов Manager', 'классический Manager из custom_nodes'));
::|     h = 'без DyPE, старый Manager (рекомендуется)';
::|     d = 'Повседневный запуск: классический Manager (синяя кнопка), без DyPE. Нужен для SeedVR2 и видео-VAE.' },
::|  @{ n = 'ComfyUI_Legacy_Frontend_NoDype'; dy = 0;
::|     fl = @(@('без флагов Manager', 'классический Manager из custom_nodes'), @('--front-end-version ...@latest', 'самый свежий интерфейс, возможны баги'));
::|     h = 'старый Manager + фронтенд, без DyPE';
::|     d = 'Классический Manager, свежий фронтенд, без DyPE. Для SeedVR2, если нужен новый интерфейс.' },
::|  @{ n = 'ComfyUI_Manager'; dy = 1;
::|     fl = @(, @('--enable-manager', 'новый Manager внутри фронтенда'));
::|     h = 'новый Manager, DyPE вкл';
::|     d = 'Новый Manager встроен в интерфейс. Тот же бэкенд, что у Legacy: ноды и настройки общие.' },
::|  @{ n = 'ComfyUI_Manager_Frontend'; dy = 1;
::|     fl = @(@('--enable-manager', 'новый Manager внутри фронтенда'), @('--front-end-version ...@latest', 'самый свежий интерфейс, возможны баги'));
::|     h = 'новый Manager + свежий фронтенд';
::|     d = 'Новый Manager и последний фронтенд. Новые функции, но бывают баги.' },
::|  @{ n = 'ComfyUI_Manager_NoDype'; dy = 0;
::|     fl = @(, @('--enable-manager', 'новый Manager внутри фронтенда'));
::|     h = 'новый Manager, без DyPE';
::|     d = 'Новый Manager, без патча DyPE. Для SeedVR2 и видео-VAE, если удобнее новый интерфейс Manager.' },
::|  @{ n = 'ComfyUI_Manager_Frontend_NoDype'; dy = 0;
::|     fl = @(@('--enable-manager', 'новый Manager внутри фронтенда'), @('--front-end-version ...@latest', 'самый свежий интерфейс, возможны баги'));
::|     h = 'новый Manager + фронтенд, без DyPE';
::|     d = 'Новый Manager, свежий фронтенд, без DyPE. Для SeedVR2, если нужен новый интерфейс.' }
::|)
::|$DETAIL_ROWS = 12
::|$script:noSage = $false
::|
::|function AskSage {
::|  $left = 5
::|  $last = [DateTime]::Now
::|  try { [Console]::CursorVisible = $false } catch {}
::|  while ($left -ge 0) {
::|    [Console]::SetCursorPosition(0, 0)
::|    $w = [Math]::Max(40, [Console]::WindowWidth - 1)
::|    $pad = { param($s,$fg='Gray') $s = $s.PadRight($w).Substring(0, $w); Write-Host $s -ForegroundColor $fg }
::|    & $pad '  SAGE ATTENTION' 'Cyan'
::|    & $pad ''
::|    & $pad '  Отключить Sage Attention?  [Y/N]' 'Yellow'
::|    & $pad '  Y - выключить,  N или Enter - оставить включенным' 'Gray'
::|    & $pad ('  Автовыбор: оставить включенным через ' + $left + ' сек') 'DarkGray'
::|    if ([Console]::KeyAvailable) {
::|      $key = [Console]::ReadKey($true)
::|      if ($key.Key -eq 'Enter') { return $false }
::|      $c = [string]$key.KeyChar
::|      if ($c -eq 'y' -or $c -eq 'Y') { return $true }
::|      if ($c -eq 'n' -or $c -eq 'N') { return $false }
::|    }
::|    Start-Sleep -Milliseconds 100
::|    if (([DateTime]::Now - $last).TotalSeconds -ge 1) { $last = [DateTime]::Now; $left-- }
::|  }
::|  return $false
::|}
::|
::|function Details($it, $num) {
::|  $r = New-Object System.Collections.ArrayList
::|  $prev = $env:PREVIEW
::|  if (-not $prev) { $prev = 'auto' }
::|  [void]$r.Add(@(('  Что запустится (режим ' + $num + ', ' + $it.n + '):'), 'Cyan'))
::|  [void]$r.Add(@('    cd ComfyUI, uv run main.py           запуск ComfyUI из его окружения .venv', 'Gray'))
::|  [void]$r.Add(@('    --windows-standalone-build           режим портативной сборки Windows', 'Gray'))
::|  [void]$r.Add(@('    --auto-launch --preview-size 512     сам открывает браузер, размер превью 512', 'Gray'))
::|  if ($prev -eq 'taesd') {
::|    [void]$r.Add(@('    --preview-method taesd               найден декодер TAESD в vae_approx', 'White'))
::|  } else {
::|    [void]$r.Add(@('    --preview-method auto                декодеров TAESD в vae_approx нет', 'White'))
::|  }
::|  if ($script:noSage) {
::|    [void]$r.Add(@('    --use-sage-attention                 выключен', 'DarkYellow'))
::|  } else {
::|    [void]$r.Add(@('    --use-sage-attention                 включен', 'White'))
::|  }
::|  foreach ($x in $it.fl) { [void]$r.Add(@(((('    ' + $x[0]).PadRight(41)) + $x[1]), 'White')) }
::|  if ($it.dy -eq 1) { [void]$r.Add(@('    DYPE_ENABLE_QWEN2D_VAE=1             патч DyPE для VAE включен', 'White')) }
::|  else { [void]$r.Add(@('    DYPE_ENABLE_QWEN2D_VAE очищен        патч выключен, для SeedVR2 и видео-VAE', 'White')) }
::|  $ex = ''
::|  if ($env:LAUNCH_EXTRA) { $ex = $env:LAUNCH_EXTRA.Trim() }
::|  if ($ex) { [void]$r.Add(@(((('    ' + $ex).PadRight(41)) + 'доп. флаги: ComfyUI_Start.cfg или COMFY_EXTRA_ARGS'), 'White')) }
::|  [void]$r.Add(@('    + ffmpeg в PATH, torch-constraints.txt, GIT_LFS_SKIP_SMUDGE=1, temp и кэши в папке установки при кириллице в пути', 'DarkGray'))
::|  return ,$r
::|}
::|$sel = 2; $timer = 10; $timerOn = $true
::|$last = [DateTime]::Now
::|$w = [Math]::Max(40, [Console]::WindowWidth - 1)
::|function Line([string]$s, $fg = 'Gray', $bg = $null) {
::|  $s = $s.PadRight($w).Substring(0, $w)
::|  if ($bg) { Write-Host $s -ForegroundColor $fg -BackgroundColor $bg } else { Write-Host $s -ForegroundColor $fg }
::|}
::|function SageLabel { if ($script:noSage) { 'Sage: выкл' } else { 'Sage: вкл' } }
::|function Draw {
::|  [Console]::SetCursorPosition(0, 0)
::|  $title = '  COMFYUI - ВЫБОР РЕЖИМА ЗАПУСКА'
::|  Line (($title.PadRight(52)) + (SageLabel)) 'Cyan'
::|  Line ''
::|  for ($k = 0; $k -lt $items.Count; $k++) {
::|    $txt = '   ' + ($k + 1) + '. ' + $items[$k].n.PadRight(36) + ' - ' + $items[$k].h
::|    if ($k -eq $sel) { Line (' > ' + $txt.TrimStart()) 'Black' 'Cyan' } else { Line $txt }
::|  }
::|  Line ''
::|  Line ('  ' + $items[$sel].d) 'Yellow'
::|  Line ''
::|  $det = Details $items[$sel] ($sel + 1)
::|  for ($k = 0; $k -lt $DETAIL_ROWS; $k++) {
::|    if ($k -lt $det.Count) { Line $det[$k][0] $det[$k][1] } else { Line '' }
::|  }
::|  Line ''
::|  Line '  Стрелки - выбор, Enter - запуск, 1-8 - сразу, Esc или 0 - выход' 'DarkGray'
::|  if ($timerOn) { Line ('  Автовыбор пункта ' + ($sel + 1) + ' через ' + $timer + ' сек (любая клавиша - отмена таймера)') 'DarkGray' } else { Line '' }
::|}
::|Clear-Host
::|if ($env:NOSAGE -eq '1') { $script:noSage = $true } else { $script:noSage = AskSage }
::|Clear-Host
::|try { [Console]::CursorVisible = $false } catch {}
::|$result = -1
::|$last = [DateTime]::Now
::|while ($result -lt 0) {
::|  Draw
::|  while (-not [Console]::KeyAvailable) {
::|    Start-Sleep -Milliseconds 100
::|    if ($timerOn -and ([DateTime]::Now - $last).TotalSeconds -ge 1) {
::|      $last = [DateTime]::Now; $timer--
::|      if ($timer -le 0) { $result = $sel + 1; break }
::|      Draw
::|    }
::|  }
::|  if ($result -ge 0) { break }
::|  $key = [Console]::ReadKey($true)
::|  $timerOn = $false
::|  switch ($key.Key) {
::|    'UpArrow'   { $sel = ($sel - 1 + $items.Count) % $items.Count }
::|    'DownArrow' { $sel = ($sel + 1) % $items.Count }
::|    'Home'      { $sel = 0 }
::|    'End'       { $sel = $items.Count - 1 }
::|    'Enter'     { $result = $sel + 1 }
::|    'Escape'    { $result = 0 }
::|    default {
::|      $c = [string]$key.KeyChar
::|      if ($c -match '^[1-8]$') { $result = [int]$c }
::|      elseif ($c -eq '0') { $result = 0 }
::|    }
::|  }
::|}
::|try { [Console]::CursorVisible = $true } catch {}
::|$base = 10
::|if ($script:noSage) { $base = 30 }
::|[Environment]::Exit(($base + $result))
::|
:: --- COMFY_START_MENU_END ---

:: --- COMFY_FOLDERS_PS_BEGIN ---
::  PowerShell-блок папок ComfyUI. Запускается из :fp_run, строки ::# - код.
::## ComfyUI folders helper (embedded in ComfyUI_Install_v2.bat as ::# lines).
::## Action in $env:FP_ACT: ask | show | apply | cfg | shared
::#$ErrorActionPreference = 'Stop'
::#try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
::#$U8 = New-Object System.Text.UTF8Encoding($false)
::#$KEYS = @('models', 'input', 'output', 'workflows')
::#$LABEL = @{ models = 'Модели'; input = 'Input'; output = 'Output'; workflows = 'Workflows' }
::#$ROOTDIR = [string]$env:ROOT
::#$COMFY = Join-Path $ROOTDIR 'ComfyUI'
::#$STD = @{
::#  models    = (Join-Path $COMFY 'models')
::#  input     = (Join-Path $COMFY 'input')
::#  output    = (Join-Path $COMFY 'output')
::#  workflows = (Join-Path (Join-Path (Join-Path $COMFY 'user') 'default') 'workflows')
::#}
::#$YMARK = 'generated by ComfyUI_Install_v2.bat'
::#$TS = [string]$env:FP_TS
::#if (-not $TS) { $TS = Get-Date -Format 'yyyyMMdd_HHmmss' }
::#
::#function Say([string]$s, $c = 'Gray') { Write-Host $s -ForegroundColor $c }
::#
::#function Norm([string]$p) {
::#  if (-not $p) { return '' }
::#  $p = $p.Trim().Trim('"')
::#  if (-not $p) { return '' }
::#  try { $p = [IO.Path]::GetFullPath($p) } catch {}
::#  if ($p -match '^[A-Za-z]:[\\/]?$') { return ($p.Substring(0, 2) + '\') }
::#  return $p.TrimEnd('\', '/')
::#}
::#
::#function SamePath([string]$a, [string]$b) {
::#  if (-not $a -or -not $b) { return $false }
::#  return ((Norm $a) -ieq (Norm $b))
::#}
::#
::#function Check([string]$p) {
::#  if (-not $p) { return '' }
::#  $p = Norm $p
::#  if ($p -match '[&%^"]' -or $p.Contains([string][char]33)) {
::#    Say ('  [WARN] В пути есть символы & % ^, восклицательный знак или кавычка - такой путь не поддерживается: ' + $p) 'Yellow'
::#    return ''
::#  }
::#  if (-not (Test-Path -LiteralPath $p -PathType Container)) {
::#    Say ('  [WARN] Папка не найдена: ' + $p) 'Yellow'
::#    return ''
::#  }
::#  if ($p -match '[^\x00-\x7F]') {
::#    Say ('  [WARN] В пути есть не-латинские символы: ' + $p) 'Yellow'
::#    Say '         Некоторые ноды могут с таким путём не работать, латиница надёжнее.' 'Yellow'
::#  }
::#  return $p
::#}
::#
::#function Pick([string]$title, [string]$start) {
::#  try {
::#    Add-Type -AssemblyName System.Windows.Forms
::#    Add-Type -AssemblyName System.Drawing
::#    $owner = New-Object System.Windows.Forms.Form
::#    $owner.TopMost = $true
::#    $owner.ShowInTaskbar = $false
::#    $owner.Opacity = 0
::#    $owner.StartPosition = 'CenterScreen'
::#    $owner.Size = New-Object System.Drawing.Size(1, 1)
::#    $owner.Show()
::#    $owner.Activate()
::#    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
::#    $dlg.Description = $title
::#    $dlg.ShowNewFolderButton = $true
::#    if ($start -and (Test-Path -LiteralPath $start -PathType Container)) { $dlg.SelectedPath = $start }
::#    $res = $dlg.ShowDialog($owner)
::#    $owner.Close()
::#    if ($res -eq [System.Windows.Forms.DialogResult]::OK) { return [string]$dlg.SelectedPath }
::#  } catch {
::#    Say ('  [WARN] Окно выбора папки не открылось: ' + $_.Exception.Message) 'Yellow'
::#  }
::#  return ''
::#}
::#
::## Enter -> 'ENTER'; letters are mapped from the Russian layout too (И=B, Н=Y, Т=N)
::#function AskKey([string]$prompt, $allowed) {
::#  $map = @{ ([string][char]0x418) = 'B'; ([string][char]0x41D) = 'Y'; ([string][char]0x422) = 'N' }
::#  Write-Host $prompt -ForegroundColor Yellow -NoNewline
::#  while ($true) {
::#    $c = ''
::#    try {
::#      $k = [Console]::ReadKey($true)
::#      if ($k.Key -eq 'Enter') { Write-Host ''; return 'ENTER' }
::#      $c = ([string]$k.KeyChar).ToUpper()
::#    } catch {
::#      $line = [string](Read-Host)
::#      if (-not $line) { return 'ENTER' }
::#      $c = $line.Trim().Substring(0, 1).ToUpper()
::#    }
::#    if ($map.ContainsKey($c)) { $c = $map[$c] }
::#    if ($allowed -contains $c) { Write-Host $c; return $c }
::#  }
::#}
::#
::#function FindSub($dirs, $names) {
::#  foreach ($n in $names) { foreach ($d in $dirs) { if ($d.Name -ieq $n) { return [string]$d.FullName } } }
::#  return ''
::#}
::#
::#function Detect([string]$root) {
::#  $res = @{ models = ''; input = ''; output = ''; workflows = '' }
::#  $subs = @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue)
::#  $res.models = FindSub $subs @('models', 'model')
::#  $res.input = FindSub $subs @('input', 'inputs')
::#  $res.output = FindSub $subs @('output', 'outputs')
::#  $w = FindSub $subs @('workflows', 'workflow')
::#  if (-not $w) {
::#    $u = FindSub $subs @('user')
::#    if ($u) {
::#      $d = FindSub @(Get-ChildItem -LiteralPath $u -Directory -Force -ErrorAction SilentlyContinue) @('default')
::#      if ($d) { $w = FindSub @(Get-ChildItem -LiteralPath $d -Directory -Force -ErrorAction SilentlyContinue) @('workflows') }
::#    }
::#  }
::#  $res.workflows = $w
::#  return $res
::#}
::#
::#function IniPaths {
::#  $l = New-Object System.Collections.Generic.List[string]
::#  foreach ($p in @($env:FP_INI, $env:FP_INI2)) {
::#    if (-not $p) { continue }
::#    $dup = $false
::#    foreach ($q in $l) { if (SamePath $q $p) { $dup = $true } }
::#    if (-not $dup) { $l.Add([string]$p) }
::#  }
::#  return ,$l
::#}
::#
::#function ReadIni {
::#  foreach ($p in (IniPaths)) {
::#    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { continue }
::#    $h = @{}
::#    foreach ($l in [IO.File]::ReadAllLines($p, $U8)) {
::#      if ($l -match '^\s*([A-Za-z]+)\s*=\s*(.*)$') { $h[$Matches[1].ToLower()] = $Matches[2].Trim() }
::#    }
::#    if ($h.ContainsKey('mode')) { return $h }
::#  }
::#  return @{}
::#}
::#
::#function WriteIni($h) {
::#  $lines = @(
::#    '# ComfyUI_Folders.ini - папки ComfyUI, записано ComfyUI_Install_v2.bat',
::#    '# Пустое значение (например, models=) = стандартная папка внутри ComfyUI.',
::#    '#',
::#    '# Формат при ручном редактировании (полный путь, БЕЗ кавычек, лучше латиницей):',
::#    '#   models=D:\ComfyUI_Library\models',
::#    '#   input=D:\ComfyUI_Library\input',
::#    '#   output=D:\ComfyUI_Library\output',
::#    '#   workflows=D:\ComfyUI_Library\workflows',
::#    '#',
::#    '# mode=standard (все стандартные) или mode=custom (если задан хотя бы один свой путь).',
::#    '# Чтобы применить правки или выбрать папки через окно, запустите пункт 23 меню установщика.',
::#    ('mode=' + $h.mode)
::#  )
::#  foreach ($k in $KEYS) { $lines += ($k + '=' + [string]$h[$k]) }
::#  foreach ($p in (IniPaths)) {
::#    try {
::#      [IO.File]::WriteAllLines($p, [string[]]$lines, $U8)
::#      Say ('[OK] Папки сохранены: ' + $p) 'Green'
::#    } catch {
::#      Say ('[WARN] Не удалось записать ' + $p + ': ' + $_.Exception.Message) 'Yellow'
::#    }
::#  }
::#}
::#
::#function Summary($h) {
::#  Say ''
::#  Say '  ПАПКИ COMFYUI' 'Cyan'
::#  foreach ($k in $KEYS) {
::#    $v = [string]$h[$k]
::#    if ($v) { Say (('    ' + $LABEL[$k]).PadRight(16) + $v) 'White' }
::#    else { Say (('    ' + $LABEL[$k]).PadRight(16) + 'стандартная: ' + $STD[$k]) 'Gray' }
::#  }
::#  Say ''
::#}
::#
::#function SetMode($h) {
::#  $h.mode = 'standard'
::#  foreach ($k in $KEYS) { if ($h[$k]) { $h.mode = 'custom' } }
::#}
::#
::#function DoAsk {
::#  $ini = ReadIni
::#  if ($env:FP_FORCE -ne '1' -and $ini.ContainsKey('mode')) {
::#    Say '[INFO] Папки ComfyUI берутся из сохранённого файла ComfyUI_Folders.ini:'
::#    Summary $ini
::#    Say '       Изменить их можно пунктом 23 меню установщика.' 'DarkGray'
::#    WriteIni $ini
::#    return 0
::#  }
::#  if ($env:FP_AUTO -eq '1' -and $env:FP_FORCE -ne '1') {
::#    Say '[AUTO] Папки ComfyUI: стандартные, внутри ComfyUI'
::#    return 0
::#  }
::#  $h = @{ mode = 'standard'; models = ''; input = ''; output = ''; workflows = '' }
::#  Say ''
::#  Say '  ПАПКИ: МОДЕЛИ, INPUT, OUTPUT, WORKFLOWS' 'Cyan'
::#  Say '    Enter - стандартные папки внутри ComfyUI'
::#  Say '    B     - выбрать общую папку в окне Windows, подпапки найдутся сами'
::#  Say '    Ищутся: models или model, input или inputs, output или outputs,' 'DarkGray'
::#  Say '            workflows, workflow или user\default\workflows' 'DarkGray'
::#  Say ''
::#  Say '  Пример общей библиотеки (если она уже есть):' 'DarkGray'
::#  Say '    D:\ComfyUI_Library\' 'Gray'
::#  Say '      ├─ models\      ├─ input\' 'DarkGray'
::#  Say '      ├─ output\      └─ workflows\' 'DarkGray'
::#  Say '    • Если библиотека есть — нажмите B и укажите корневую папку (D:\ComfyUI_Library).' 'DarkGray'
::#  Say '    • Если её нет — просто нажмите Enter, всё установится стандартно внутри ComfyUI.' 'DarkGray'
::#  $a = AskKey '  Ваш выбор [Enter / B]: ' @('B')
::#  if ($a -eq 'B') {
::#    $r = Check (Pick 'Выберите общую папку: в ней ищутся models, input, output и workflows' $ROOTDIR)
::#    if ($r) {
::#      $det = Detect $r
::#      $found = @(); $miss = @()
::#      foreach ($k in $KEYS) {
::#        $v = [string]$det[$k]
::#        if ($v -and (SamePath $v $STD[$k])) { $v = '' }
::#        if ($v) { $v = Check $v }
::#        $h[$k] = $v
::#        if ($v) { $found += $LABEL[$k] } else { $miss += $LABEL[$k] }
::#      }
::#      if ($found.Count) { Say ('  Найдены: ' + ($found -join ', ')) 'Green' }
::#      if ($miss.Count) { Say ('  Не найдены, останутся стандартными: ' + ($miss -join ', ')) 'Yellow' }
::#    } else {
::#      Say '  Папка не выбрана - стандартные папки'
::#    }
::#  }
::#  SetMode $h
::#  while ($true) {
::#    Summary $h
::#    $y = AskKey '  Всё верно? Y / N: ' @('Y', 'N')
::#    if ($y -ne 'N') { break }
::#    foreach ($k in $KEYS) {
::#      $q = AskKey ('  ' + $LABEL[$k] + ': Enter - стандартная, B - выбрать в окне: ') @('B')
::#      $v = ''
::#      if ($q -eq 'B') {
::#        $v = Check (Pick ('Папка: ' + $LABEL[$k]) ([string]$h[$k]))
::#        if ($v -and (SamePath $v $STD[$k])) { $v = '' }
::#      }
::#      $h[$k] = $v
::#    }
::#    SetMode $h
::#  }
::#  WriteIni $h
::#  return 0
::#}
::#
::#function YamlSection([string]$name, [string]$base, [bool]$isDefault) {
::#  $b = $base.Replace('\', '/').Replace("'", "''")
::#  $d = 'false'
::#  if ($isDefault) { $d = 'true' }
::#  return @(
::#    ($name + ':'),
::#    ("    base_path: '" + $b + "'"),
::#    ('    is_default: ' + $d),
::#    '    checkpoints: checkpoints',
::#    '    configs: configs',
::#    '    loras: loras',
::#    '    vae: vae',
::#    '    text_encoders: |',
::#    '        text_encoders',
::#    '        clip',
::#    '    diffusion_models: |',
::#    '        diffusion_models',
::#    '        unet',
::#    '    clip_vision: clip_vision',
::#    '    style_models: style_models',
::#    '    embeddings: embeddings',
::#    '    diffusers: diffusers',
::#    '    vae_approx: vae_approx',
::#    '    controlnet: |',
::#    '        controlnet',
::#    '        t2i_adapter',
::#    '    gligen: gligen',
::#    '    upscale_models: upscale_models',
::#    '    latent_upscale_models: latent_upscale_models',
::#    '    hypernetworks: hypernetworks',
::#    '    photomaker: photomaker',
::#    '    classifiers: classifiers',
::#    '    model_patches: model_patches',
::#    '    audio_encoders: audio_encoders',
::#    '    background_removal: background_removal',
::#    '    frame_interpolation: frame_interpolation',
::#    '    geometry_estimation: geometry_estimation',
::#    '    optical_flow: optical_flow',
::#    '    detection: detection'
::#  )
::#}
::#
::## $base = '' removes the section. A file not written by the installer is never changed.
::#function SetYamlSection([string]$name, [string]$base, [bool]$isDefault) {
::#  $yf = Join-Path $COMFY 'extra_model_paths.yaml'
::#  $lines = @()
::#  if (Test-Path -LiteralPath $yf -PathType Leaf) {
::#    $lines = @([IO.File]::ReadAllLines($yf, $U8))
::#    $ours = ($lines.Count -gt 0 -and $lines[0].StartsWith('#') -and $lines[0].Contains($YMARK))
::#    if (-not $ours) {
::#      if (-not $base) { return $true }
::#      $new = $yf + '.new'
::#      $nl = @('# ComfyUI folders - ' + $YMARK + ' (перенесите эту секцию в extra_model_paths.yaml)') + (YamlSection $name $base $isDefault)
::#      [IO.File]::WriteAllLines($new, [string[]]$nl, $U8)
::#      Say '[WARN] extra_model_paths.yaml создан не установщиком - он не изменён.' 'Yellow'
::#      Say ('       Секция ' + $name + ' записана в ' + $new + ' - перенесите её вручную.') 'Yellow'
::#      return $false
::#    }
::#    Copy-Item -LiteralPath $yf -Destination ($yf + '.bak_' + $TS) -Force
::#  } elseif (-not $base) {
::#    return $true
::#  }
::#  $out = New-Object System.Collections.Generic.List[string]
::#  $skip = $false
::#  foreach ($l in $lines) {
::#    if ($l -match '^[A-Za-z0-9_]+:\s*$') {
::#      $skip = ($l -match ('^' + [regex]::Escape($name) + ':'))
::#      if ($skip) { continue }
::#    } elseif ($skip -and ($l -match '^\s' -or $l -eq '')) {
::#      continue
::#    } else {
::#      $skip = $false
::#    }
::#    $out.Add($l)
::#  }
::#  while ($out.Count -gt 1 -and $out[$out.Count - 1].Trim() -eq '') { $out.RemoveAt($out.Count - 1) }
::#  if ($base) { foreach ($x in (YamlSection $name $base $isDefault)) { $out.Add($x) } }
::#  if ($out.Count -eq 0 -or -not ($out[0].StartsWith('#') -and $out[0].Contains($YMARK))) {
::#    $out.Insert(0, '# ComfyUI folders - ' + $YMARK)
::#  }
::#  $sections = @($out | Where-Object { $_ -match '^[A-Za-z0-9_]+:\s*$' }).Count
::#  if ($sections -eq 0) {
::#    if (Test-Path -LiteralPath $yf) {
::#      Remove-Item -LiteralPath $yf -Force
::#      Say ('[INFO] extra_model_paths.yaml убран: секций установщика в нём не осталось, копия ' + $yf + '.bak_' + $TS)
::#    }
::#    return $true
::#  }
::#  [IO.File]::WriteAllLines($yf, [string[]]$out, $U8)
::#  return $true
::#}
::#
::#function IsReparse($item) {
::#  return [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
::#}
::#
::#function LinkTarget([string]$p) {
::#  try {
::#    $t = (Get-Item -LiteralPath $p -Force).Target
::#    if ($t -is [array]) { $t = $t[0] }
::#    $t = [string]$t
::#    if ($t.StartsWith('\??\')) { $t = $t.Substring(4) }
::#    return $t
::#  } catch { return '' }
::#}
::#
::#function DoJunction([string]$target) {
::#  $link = $STD.workflows
::#  $parent = Split-Path -Parent $link
::#  if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
::#  $it = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
::#  if ($it -and (IsReparse $it)) {
::#    if ($target -and (SamePath (LinkTarget $link) $target)) {
::#      Say ('[OK] Workflows уже связаны с ' + $target) 'Green'
::#      return
::#    }
::#    if (-not $target -and $env:FP_FORCE -ne '1') {
::#      Say ('[INFO] Workflows: ' + $link + ' - ссылка на ' + (LinkTarget $link) + ', оставлена как есть') 'Gray'
::#      return
::#    }
::#    & cmd.exe /d /c rmdir "$link" | Out-Null
::#    $it = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
::#    if ($it) { Say ('[WARN] Не удалось убрать прежнюю ссылку ' + $link) 'Yellow'; return }
::#  } elseif ($it) {
::#    if (-not $target) { return }
::#    $has = @(Get-ChildItem -LiteralPath $link -Force -ErrorAction SilentlyContinue).Count -gt 0
::#    if ($has) {
::#      $bk = $link + '_backup_' + $TS
::#      Move-Item -LiteralPath $link -Destination $bk
::#      Say ('[INFO] Прежняя папка workflows перенесена в ' + $bk) 'Yellow'
::#      Say '       Ничего не удалено: при желании перенесите эти файлы в новую папку.' 'Yellow'
::#    } else {
::#      Remove-Item -LiteralPath $link -Force
::#    }
::#  }
::#  if ($target) {
::#    if (-not (Test-Path -LiteralPath $target -PathType Container)) {
::#      Say ('[WARN] Папка workflows сейчас недоступна: ' + $target + ' - ссылка всё равно создаётся') 'Yellow'
::#    }
::#    $o = & cmd.exe /d /c mklink /J "$link" "$target" 2>&1
::#    if ($LASTEXITCODE -eq 0) { Say ('[OK] Workflows: ' + $link + ' -> ' + $target) 'Green' }
::#    else { Say ('[WARN] Не удалось создать ссылку workflows: ' + ($o -join ' ')) 'Yellow' }
::#  } else {
::#    if (-not (Test-Path -LiteralPath $link)) { New-Item -ItemType Directory -Path $link -Force | Out-Null }
::#    Say '[OK] Workflows: стандартная папка' 'Green'
::#  }
::#}
::#
::#function CfgPath([string]$p) {
::#  if ($p.EndsWith('\')) { $p = $p + '.' }
::#  return '"' + $p + '"'
::#}
::#
::#function DoCfg {
::#  $h = ReadIni
::#  $cf = Join-Path $ROOTDIR 'ComfyUI_Start.cfg'
::#  $existed = Test-Path -LiteralPath $cf -PathType Leaf
::#  $lines = @()
::#  if ($existed) { $lines = @([IO.File]::ReadAllLines($cf, $U8)) }
::#  $user = New-Object System.Collections.Generic.List[string]
::#  $in = $false
::#  foreach ($l in $lines) {
::#    if ($l -match '^#\s*--- COMFY_FOLDERS BEGIN') { $in = $true; continue }
::#    if ($l -match '^#\s*--- COMFY_FOLDERS END') { $in = $false; continue }
::#    if (-not $in) { $user.Add($l) }
::#  }
::#  while ($user.Count -gt 0 -and $user[$user.Count - 1].Trim() -eq '') { $user.RemoveAt($user.Count - 1) }
::#  $x = ([string]$env:SC_X).Trim()
::#  if ($x) {
::#    $have = $false
::#    foreach ($l in $user) { if ($l.Trim() -eq $x) { $have = $true } }
::#    if ($have) { Say ('[INFO] Флаг ' + $x + ' уже есть в ComfyUI_Start.cfg') }
::#    else { $user.Add($x); Say ('[OK] Доп. флаги добавлены в ComfyUI_Start.cfg: ' + $x) 'Green' }
::#  }
::#  $fl = @()
::#  if ($h.input) { $fl += ('--input-directory ' + (CfgPath $h.input)) }
::#  if ($h.output) { $fl += ('--output-directory ' + (CfgPath $h.output)) }
::#  $out = New-Object System.Collections.Generic.List[string]
::#  if (-not $existed) { $out.Add('# ComfyUI_Start.cfg - доп. флаги ComfyUI, строки с # пропускаются') }
::#  if ($fl.Count) {
::#    $out.Add('# --- COMFY_FOLDERS BEGIN: папки input/output, пишет установщик, пункт 23 ---')
::#    $out.Add(($fl -join ' '))
::#    $out.Add('# --- COMFY_FOLDERS END ---')
::#  }
::#  foreach ($l in $user) { $out.Add($l) }
::#  $allTxt = ($out -join ([char]10))
::#  if ($allTxt -notmatch 'diffusion_graphs' -and $allTxt -notmatch 'enable-triton-backend' -and $allTxt -notmatch 'disable-product-tips') {
::#    $out.Add('#')
::#    $out.Add('# --- Опциональные флаги ComfyUI v0.49+ (уберите # перед флагом для включения) ---')
::#    $out.Add('# CUDA-графы в ComfyUI v0.49+ (ускорение новых моделей на RTX 30xx/40xx/50xx):')
::#    $out.Add('# --fast diffusion_graphs')
::#    $out.Add('# Opt-in Triton-бэкенд для comfy-kitchen:')
::#    $out.Add('# --enable-triton-backend')
::#    $out.Add('# Скрыть подсказки в консоли ComfyUI:')
::#    $out.Add('# --disable-product-tips')
::#  }
::#  [IO.File]::WriteAllLines($cf, [string[]]$out, $U8)
::#  if ($fl.Count) { Say ('[OK] Папки input/output записаны в ComfyUI_Start.cfg') 'Green' }
::#  elseif ($existed) { Say '[INFO] ComfyUI_Start.cfg: input/output стандартные' }
::#}
::#
::#function DoApply {
::#  $h = ReadIni
::#  if (-not (Test-Path -LiteralPath $COMFY -PathType Container)) {
::#    Say '[SKIP] Папка ComfyUI не найдена - папки применятся при следующем запуске'
::#    return 0
::#  }
::#  if (-not $h.ContainsKey('mode')) { $h = @{ mode = 'standard'; models = ''; input = ''; output = ''; workflows = '' } }
::#  Summary $h
::#  foreach ($k in $KEYS) {
::#    $v = [string]$h[$k]
::#    if ($v -and -not (Test-Path -LiteralPath $v -PathType Container)) {
::#      Say ('[WARN] Папка ' + $LABEL[$k] + ' сейчас недоступна: ' + $v) 'Yellow'
::#    }
::#  }
::#  $yok = SetYamlSection 'comfy_folders' ([string]$h.models) $true
::#  if ($h.models -and $yok) { Say ('[OK] Модели: extra_model_paths.yaml -> ' + $h.models) 'Green' }
::#  DoJunction ([string]$h.workflows)
::#  return 0
::#}
::#
::#$rc = 0
::#try {
::#  switch ([string]$env:FP_ACT) {
::#    'ask'    { $rc = DoAsk }
::#    'show'   { Summary (ReadIni) }
::#    'apply'  { $rc = DoApply }
::#    'cfg'    { DoCfg }
::#    'shared' {
::#      if (SetYamlSection 'shared_models' ([string]$env:FP_SHARED) $false) {
::#        Say ('[OK] Общая папка моделей записана в extra_model_paths.yaml: ' + $env:FP_SHARED) 'Green'
::#      } else { $rc = 2 }
::#    }
::#    default  { Say ('[WARN] Неизвестное действие: ' + $env:FP_ACT) 'Yellow'; $rc = 1 }
::#  }
::#} catch {
::#  Say ('[WARN] Ошибка при настройке папок: ' + $_.Exception.Message) 'Yellow'
::#  $rc = 1
::#}
::#exit $rc
:: --- COMFY_FOLDERS_PS_END ---

:: --- COMFY_SCAN_PY_BEGIN ---
::  Python-сканер нод (scan_nodes.py v2.1), строки ::@ - код. Извлекается в :scan_extract.
::  Держать одинаковым с /workspace/comfy/node_scanner/scan_nodes.py
::@# -*- coding: utf-8 -*-
::@"""
::@scan_nodes.py - сканер custom_nodes для ComfyUI_Install_v2.bat
::@
::@Проходит по папкам ComfyUI\\custom_nodes и для каждой ищет URL репозитория:
::@  1. git      - настоящий remote из <папка>\\.git\\config (в т.ч. если .git - файл
::@                "gitdir: ..."), иначе `git -C <папка> remote get-url origin`
::@  2. pyproject- pyproject.toml -> [project.urls] (Repository / Source / Homepage ...)
::@  3. manager  - список ComfyUI-Manager custom-node-list.json, только точные совпадения:
::@                имя репо/папки из files или registry id (без учёта регистра)
::@  4. registry - Comfy Registry API https://api.comfy.org/nodes/<id>
::@                (id = [project].name из pyproject.toml, иначе имя папки)
::@  5. manager  - тот же список, "похожее имя": без '-', '_', '.', 'comfyui'
::@  6. lock     - nodes.lock рядом с ComfyUI (только если больше ничего не нашлось;
::@                с --use-lock берётся первым)
::@
::@Режим списка (--list): дополнительно пишет nodes_list.txt в простом формате
::@"имя_папки|https://...git" (его читает установщик ComfyUI_Install_v2.bat).
::@Прежний nodes_list.txt переименовывается в nodes_list_ГГГГММДД_ЧЧММСС.bak.txt.
::@Режим проверки (--check-lists ПАПКА): проверяет файлы nodes*.txt в папке и пишет
::@рядом очищенные копии (для установщика).
::@"""
::@import argparse
::@import datetime
::@import json
::@import os
::@import re
::@import shutil
::@import subprocess
::@import sys
::@import urllib.error
::@import urllib.parse
::@import urllib.request
::@
::@try:
::@    import tomllib  # Python 3.11+
::@except ImportError:
::@    tomllib = None
::@
::@VERSION = "2.1"
::@
::@MANAGER_URLS = [
::@    "https://raw.githubusercontent.com/Comfy-Org/ComfyUI-Manager/main/custom-node-list.json",
::@    "https://raw.githubusercontent.com/ltdrdata/ComfyUI-Manager/main/custom-node-list.json",
::@]
::@REGISTRY_API = "https://api.comfy.org/nodes/"
::@CACHE_NAME = "node_list_cache.json"
::@DEFAULT_EXCLUDE = {"meytl", "thf", "comfyui-manager"}  # Manager ставит сам установщик
::@PYPROJECT_URL_KEYS = [
::@    "repository", "source", "source code", "code", "github", "git",
::@    "homepage", "home", "url", "documentation", "docs",
::@]
::@GIT_HOSTS = (
::@    "github.com", "gitlab.com", "codeberg.org", "bitbucket.org", "gitea.com",
::@    "git.mmaker.moe", "huggingface.co",
::@)
::@UA = "Mozilla/5.0 (comfy-node-scanner/%s)" % VERSION
::@
::@
::@# ----------------------------------------------------------------- helpers
::@def out(msg=""):
::@    try:
::@        print(msg)
::@    except UnicodeEncodeError:
::@        enc = sys.stdout.encoding or "utf-8"
::@        print(msg.encode(enc, "replace").decode(enc, "replace"))
::@
::@
::@def read_text(path):
::@    try:
::@        with open(path, "r", encoding="utf-8", errors="replace") as f:
::@            return f.read()
::@    except OSError:
::@        return None
::@
::@
::@def write_text(path, text):
::@    # CRLF для Windows
::@    data = text.replace("\r\n", "\n").replace("\n", "\r\n")
::@    with open(path, "w", encoding="utf-8", newline="") as f:
::@        f.write(data)
::@
::@
::@def is_link_or_junction(path):
::@    try:
::@        if os.path.islink(path):
::@            return True
::@        isj = getattr(os.path, "isjunction", None)
::@        if isj is not None and isj(path):
::@            return True
::@    except OSError:
::@        pass
::@    return False
::@
::@
::@def http_get(url, timeout):
::@    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "*/*"})
::@    with urllib.request.urlopen(req, timeout=timeout) as r:
::@        return r.read()
::@
::@
::@def fuzzy_key(s):
::@    s = s.strip().lower()
::@    if s.endswith(".git"):
::@        s = s[:-4]
::@    s = re.sub(r"[-_. ]", "", s)
::@    return s.replace("comfyui", "")
::@
::@
::@def repo_basename(url):
::@    u = url.strip().rstrip("/")
::@    name = u.split("/")[-1]
::@    if ":" in name and not name.startswith("http"):
::@        name = name.split(":")[-1]
::@    if name.lower().endswith(".git"):
::@        name = name[:-4]
::@    return name
::@
::@
::@# ------------------------------------------------------- URL normalization
::@_SCP_RE = re.compile(r"^(?:(?P<user>[^@/]+)@)?(?P<host>[A-Za-z0-9.\-]+\.[A-Za-z]{2,}):(?P<path>[^/].*)$")
::@
::@
::@def normalize_git_url(url):
::@    """Приводит URL git к виду https://host/owner/repo.git (без логина/токена)."""
::@    if not url:
::@        return None
::@    u = url.strip().strip('"').strip("'").strip()
::@    if not u:
::@        return None
::@    u = u.rstrip("/")
::@    if u.lower().startswith("git+"):
::@        u = u[4:]
::@    m = re.match(r"^(?P<scheme>[A-Za-z][A-Za-z0-9+.\-]*)://(?P<rest>.*)$", u)
::@    if m:
::@        rest = m.group("rest")
::@        # логин/токен: user:token@host
::@        slash = rest.find("/")
::@        at = rest.rfind("@", 0, slash if slash >= 0 else len(rest))
::@        if at >= 0:
::@            rest = rest[at + 1:]
::@        # ssh-порт: ssh://git@host:22/owner/repo
::@        rest = re.sub(r"^([^/:]+):\d+/", r"\1/", rest)
::@        u = rest
::@    else:
::@        m2 = _SCP_RE.match(u)
::@        if not m2:
::@            return None
::@        u = m2.group("host") + "/" + m2.group("path")
::@    u = u.rstrip("/")
::@    host, _, path = u.partition("/")
::@    host = host.lower()
::@    if host.startswith("www."):
::@        host = host[4:]
::@    if not path:
::@        return None
::@    # ссылки вида https://github.com/owner/repo/tree/main -> owner/repo
::@    if host == "github.com":
::@        parts = path.split("/")
::@        if len(parts) >= 2:
::@            path = parts[0] + "/" + parts[1]
::@    path = re.sub(r"\.git$", "", path, flags=re.I).rstrip("/")
::@    if not path:
::@        return None
::@    return "https://%s/%s.git" % (host, path)
::@
::@
::@def is_git_host_url(url):
::@    if not url or "://" not in url:
::@        return False
::@    host = url.split("://", 1)[1].split("/", 1)[0].lower()
::@    if host in GIT_HOSTS:
::@        return True
::@    return host.startswith("git.") or ".git." in host or host.startswith("gitlab.")
::@
::@
::@def url_key(url):
::@    return url.lower()
::@
::@
::@def same_repo(a, b):
::@    return url_key(a) == url_key(b)
::@
::@
::@# ------------------------------------------------------------- git remote
::@def resolve_git_dir(folder):
::@    g = os.path.join(folder, ".git")
::@    if os.path.isdir(g):
::@        return g
::@    if os.path.isfile(g):
::@        txt = read_text(g) or ""
::@        m = re.search(r"^\s*gitdir:\s*(.+?)\s*$", txt, re.M)
::@        if m:
::@            gd = m.group(1).strip()
::@            if not os.path.isabs(gd):
::@                gd = os.path.normpath(os.path.join(folder, gd))
::@            if os.path.isdir(gd):
::@                return gd
::@    return None
::@
::@
::@def parse_git_config_remotes(cfg_path):
::@    remotes = {}
::@    txt = read_text(cfg_path)
::@    if txt is None:
::@        return remotes
::@    section = None
::@    for raw in txt.splitlines():
::@        line = raw.strip().lstrip("\ufeff")
::@        if not line or line[0] in "#;":
::@            continue
::@        sm = re.match(r'^\[\s*([A-Za-z0-9.\-]+)(?:\s+"((?:[^"\\]|\\.)*)")?\s*\](?:\s*[#;].*)?$', line)
::@        if sm:
::@            section = (sm.group(1).lower(), (sm.group(2) or "").replace('\\"', '"'))
::@            continue
::@        if section is None:
::@            m_inline = re.match(r'^\[\s*([A-Za-z0-9.\-]+)\s+"((?:[^"\\]|\\.)*)"\s*\]\s*(.+)$', line)
::@            if m_inline:
::@                section = (m_inline.group(1).lower(), m_inline.group(2))
::@                line = m_inline.group(3)
::@            else:
::@                continue
::@        if section[0] != "remote":
::@            continue
::@        km = re.match(r"^([A-Za-z][A-Za-z0-9\-]*)\s*=\s*(.*)$", line)
::@        if km and km.group(1).lower() == "url":
::@            val = km.group(2).strip()
::@            if len(val) >= 2 and val[0] == '"' and val[-1] == '"':
::@                val = val[1:-1]
::@            remotes.setdefault(section[1].lower(), val)
::@    return remotes
::@
::@
::@def git_remote_from_files(folder):
::@    gd = resolve_git_dir(folder)
::@    if not gd:
::@        return None, None
::@    candidates = [os.path.join(gd, "config")]
::@    # worktree: общий config лежит в commondir
::@    cd = read_text(os.path.join(gd, "commondir"))
::@    if cd and cd.strip():
::@        common = cd.strip()
::@        if not os.path.isabs(common):
::@            common = os.path.normpath(os.path.join(gd, common))
::@        candidates.append(os.path.join(common, "config"))
::@    for cfg in candidates:
::@        remotes = parse_git_config_remotes(cfg)
::@        if "origin" in remotes:
::@            return remotes["origin"], "git"
::@    # origin нет - пробуем любой другой remote (например upstream)
::@    for cfg in candidates:
::@        remotes = parse_git_config_remotes(cfg)
::@        if remotes:
::@            return remotes[sorted(remotes)[0]], "git"
::@    return None, gd
::@
::@
::@def git_remote_from_cli(folder, git_exe):
::@    if not git_exe:
::@        return None
::@    kw = {}
::@    if os.name == "nt":
::@        kw["creationflags"] = 0x08000000  # CREATE_NO_WINDOW
::@    for args in (["remote", "get-url", "origin"], ["config", "--get", "remote.origin.url"]):
::@        try:
::@            p = subprocess.run([git_exe, "-C", folder] + args, stdout=subprocess.PIPE,
::@                               stderr=subprocess.DEVNULL, timeout=20, **kw)
::@        except (OSError, subprocess.SubprocessError):
::@            return None
::@        if p.returncode == 0:
::@            val = p.stdout.decode("utf-8", "replace").strip()
::@            if val:
::@                return val
::@    return None
::@
::@
::@# ---------------------------------------------------------- pyproject.toml
::@def load_pyproject(folder):
::@    p = os.path.join(folder, "pyproject.toml")
::@    if not os.path.isfile(p):
::@        return None
::@    txt = read_text(p)
::@    if txt is None:
::@        return None
::@    if tomllib is not None:
::@        try:
::@            return tomllib.loads(txt.lstrip("\ufeff"))
::@        except Exception:
::@            pass
::@    return parse_pyproject_simple(txt)
::@
::@
::@def parse_pyproject_simple(txt):
::@    """Минимальный разбор для Python < 3.11: [project] name и [project.urls]."""
::@    data = {"project": {"urls": {}}}
::@    section = None
::@    for raw in txt.lstrip("\ufeff").splitlines():
::@        line = raw.strip()
::@        if not line or line.startswith("#"):
::@            continue
::@        sm = re.match(r"^\[([^\]]+)\]\s*$", line)
::@        if sm:
::@            section = sm.group(1).strip().lower()
::@            continue
::@        km = re.match(r'^("?[^"=]+"?)\s*=\s*(.+)$', line)
::@        if not km:
::@            continue
::@        key = km.group(1).strip().strip('"').strip("'")
::@        val = km.group(2).strip()
::@        vm = re.match(r'^"((?:[^"\\]|\\.)*)"|^\'([^\']*)\'', val)
::@        if vm:
::@            val = vm.group(1) if vm.group(1) is not None else vm.group(2)
::@        else:
::@            val = val.split("#", 1)[0].strip()
::@        if section == "project" and key.lower() == "name":
::@            data["project"]["name"] = val
::@        elif section == "project.urls":
::@            data["project"]["urls"][key] = val
::@    return data
::@
::@
::@def pyproject_info(folder):
::@    data = load_pyproject(folder)
::@    if not isinstance(data, dict):
::@        return None, [], False
::@    proj = data.get("project") if isinstance(data.get("project"), dict) else {}
::@    name = proj.get("name")
::@    if isinstance(name, str):
::@        name = name.strip().lower() or None
::@    else:
::@        name = None
::@    urls = proj.get("urls") if isinstance(proj.get("urls"), dict) else {}
::@    low = {str(k).strip().lower(): v for k, v in urls.items()}
::@    ordered = []
::@    for k in PYPROJECT_URL_KEYS:
::@        v = low.get(k)
::@        if isinstance(v, str) and v.strip():
::@            ordered.append(v.strip())
::@    for k, v in low.items():
::@        if k not in PYPROJECT_URL_KEYS and isinstance(v, str) and v.strip():
::@            ordered.append(v.strip())
::@    return name, ordered, True
::@
::@
::@# ------------------------------------------------------------ Manager list
::@class ManagerIndex:
::@    def __init__(self, data):
::@        self.entries = []
::@        self.exact = {}   # lower repo/files basename -> set(reference)
::@        self.fuzzy = {}   # fuzzy key -> set(reference)
::@        self.by_id = {}   # registry id -> reference
::@        for c in data.get("custom_nodes", []):
::@            ref = (c.get("reference") or "").strip()
::@            if not ref:
::@                continue
::@            it = (c.get("install_type") or "git-clone").lower()
::@            if it != "git-clone":
::@                continue
::@            self.entries.append(c)
::@            names = [ref] + [f for f in (c.get("files") or []) if isinstance(f, str)]
::@            for n in names:
::@                n = n.strip()
::@                if not n or " " in n:
::@                    continue
::@                base = repo_basename(n).lower()
::@                if base:
::@                    self.exact.setdefault(base, set()).add(ref)
::@                    fk = fuzzy_key(base)
::@                    if len(fk) >= 3:
::@                        self.fuzzy.setdefault(fk, set()).add(ref)
::@            cid = c.get("id")
::@            if isinstance(cid, str) and cid.strip():
::@                self.by_id.setdefault(cid.strip().lower(), ref)
::@
::@    def lookup(self, names, cnr_id=None):
::@        """names: кандидаты (имя папки, имя из pyproject). -> (url, note, candidates)
::@        Порядок: точное имя репо/папки из files -> registry id -> похожее имя
::@        (без '-', '_', '.', 'comfyui')."""
::@        for n in names:
::@            if not n:
::@                continue
::@            hits = self.exact.get(n.strip().lower())
::@            if hits:
::@                return self._pick(hits, n, "manager: имя репо")
::@        ids = [cnr_id] if cnr_id else []
::@        ids += [n.strip().lower() for n in names if n]
::@        for i in ids:
::@            if i in self.by_id:
::@                return self._pick({self.by_id[i]}, i, "manager: registry id")
::@        for n in names:
::@            if not n:
::@                continue
::@            fk = fuzzy_key(n)
::@            if len(fk) < 3:
::@                continue
::@            hits = self.fuzzy.get(fk)
::@            if hits:
::@                return self._pick(hits, n, "manager: похожее имя")
::@        return None, None, []
::@
::@    def _pick(self, hits, name, how):
::@        norm = {}
::@        for h in hits:
::@            nu = normalize_git_url(h)
::@            if nu:
::@                norm.setdefault(url_key(nu), nu)
::@        vals = sorted(norm.values(), key=str.lower)
::@        if not vals:
::@            return None, None, []
::@        if len(vals) == 1:
::@            return vals[0], how, []
::@        # несколько разных репозиториев с похожим именем: берём точное совпадение
::@        # имени репо с именем папки без учёта регистра, иначе первый
::@        for v in vals:
::@            if repo_basename(v).lower() == name.strip().lower():
::@                return v, how + " (несколько вариантов)", vals
::@        return vals[0], how + " (несколько вариантов)", vals
::@
::@
::@def load_manager_list(args, out_dir, notes):
::@    if args.manager_file:
::@        try:
::@            with open(args.manager_file, "r", encoding="utf-8") as f:
::@                data = json.load(f)
::@            notes.append("Список Manager: локальный файл %s" % args.manager_file)
::@            return data
::@        except Exception as e:
::@            notes.append("Список Manager: не удалось прочитать %s (%s)" % (args.manager_file, e))
::@            return None
::@    cache = os.path.join(out_dir, CACHE_NAME)
::@    if not args.offline:
::@        for url in MANAGER_URLS:
::@            try:
::@                raw = http_get(url, args.timeout)
::@                data = json.loads(raw.decode("utf-8"))
::@                if isinstance(data, dict) and data.get("custom_nodes"):
::@                    try:
::@                        with open(cache, "wb") as f:
::@                            f.write(raw)
::@                    except OSError:
::@                        pass
::@                    notes.append("Список Manager: скачан (%s, записей: %d)"
::@                                 % (url.split("/")[3], len(data["custom_nodes"])))
::@                    return data
::@            except Exception as e:
::@                notes.append("Список Manager: %s недоступен (%s)" % (url.split("/")[3], type(e).__name__))
::@    if os.path.isfile(cache):
::@        try:
::@            with open(cache, "r", encoding="utf-8") as f:
::@                data = json.load(f)
::@            notes.append("Список Manager: взят из кэша %s" % CACHE_NAME)
::@            return data
::@        except Exception:
::@            pass
::@    notes.append("Список Manager: недоступен")
::@    return None
::@
::@
::@# ---------------------------------------------------------------- registry
::@class Registry:
::@    def __init__(self, args):
::@        self.args = args
::@        self.cache = {}
::@        self.errors = 0
::@        self.disabled = args.offline or args.no_registry
::@
::@    def lookup(self, node_id):
::@        if self.disabled or not node_id or self.errors >= 3:
::@            return None
::@        node_id = node_id.strip().lower()
::@        if not re.match(r"^[a-z0-9][a-z0-9._\-]*$", node_id):
::@            return None
::@        if node_id in self.cache:
::@            return self.cache[node_id]
::@        res = None
::@        try:
::@            raw = http_get(REGISTRY_API + urllib.parse.quote(node_id), self.args.timeout)
::@            data = json.loads(raw.decode("utf-8"))
::@            repo = data.get("repository") if isinstance(data, dict) else None
::@            if isinstance(repo, str) and repo.strip():
::@                res = normalize_git_url(repo)
::@            self.errors = 0
::@        except urllib.error.HTTPError as e:
::@            if e.code == 404:
::@                self.errors = 0
::@            else:
::@                self.errors += 1
::@        except Exception:
::@            self.errors += 1
::@            if self.errors >= 3:
::@                out("  [!] Comfy Registry недоступен, дальше его не спрашиваю")
::@        self.cache[node_id] = res
::@        return res
::@
::@
::@# ------------------------------------------------------------ nodes.lock
::@def load_lock(root):
::@    for p in (os.path.join(root, "nodes.lock"),):
::@        if os.path.isfile(p):
::@            res = {}
::@            for line in (read_text(p) or "").splitlines():
::@                line = line.strip()
::@                if not line or line.startswith("#"):
::@                    continue
::@                parts = line.split("|")
::@                if len(parts) >= 2:
::@                    u = normalize_git_url(parts[1])
::@                    if u:
::@                        res[parts[0].strip().lower()] = u
::@            return p, res
::@    return None, {}
::@
::@
::@# ------------------------------------------------------------------ scan
::@class Result:
::@    def __init__(self, folder, disabled=False):
::@        self.folder = folder
::@        self.disabled = disabled
::@        self.url = None
::@        self.source = None
::@        self.note = ""
::@        self.candidates = []
::@        self.raw_remote = None
::@        self.py_name = None
::@        self.has_git = False
::@        self.has_tracking = False
::@        self.link = False
::@
::@
::@def scan_folder(path, name, ctx, disabled=False):
::@    r = Result(name, disabled)
::@    r.link = is_link_or_junction(path)
::@    if os.path.exists(os.path.join(path, ".git")):
::@        r.has_git = True
::@    r.has_tracking = os.path.isfile(os.path.join(path, ".tracking"))
::@    py_name, py_urls, has_py = pyproject_info(path)
::@    r.py_name = py_name
::@
::@    # 0) nodes.lock (необязательно)
::@    lock = ctx["lock"].get(name.lower())
::@    if lock and ctx["prefer_lock"]:
::@        r.url, r.source = lock, "lock"
::@        return r
::@
::@    # 1) git remote
::@    raw, info = git_remote_from_files(path)
::@    if not raw and os.path.exists(os.path.join(path, ".git")):
::@        # git CLI только если у папки СВОЙ .git, иначе git поднимется
::@        # к родительскому репозиторию ComfyUI и вернёт его адрес
::@        raw = git_remote_from_cli(path, ctx["git"])
::@    if raw:
::@        r.raw_remote = raw
::@        nu = normalize_git_url(raw)
::@        if nu and nu.lower().rstrip("/").endswith(("/comfyanonymous/comfyui.git", "/comfy-org/comfyui.git")):
::@            nu = None  # это сам ComfyUI, а не нода
::@        if nu:
::@            r.url, r.source = nu, "git"
::@            return r
::@        r.note = "remote не распознан: %s" % raw
::@
::@    # 2) pyproject [project.urls]
::@    non_git = []
::@    for u in py_urls:
::@        if is_git_host_url(u if "://" in u else "https://" + u):
::@            nu = normalize_git_url(u)
::@            if nu:
::@                r.url, r.source = nu, "pyproject"
::@                return r
::@        else:
::@            non_git.append(u)
::@
::@    # 3) Manager list (быстро, без сети после скачивания списка)
::@    manager_guess = (None, None, [])
::@    if ctx["manager"] is not None:
::@        names = [name]
::@        if py_name:
::@            names.append(py_name)
::@        manager_guess = ctx["manager"].lookup(names, py_name)
::@        u, how, cands = manager_guess
::@        # точное совпадение имени репо/id - надёжно; "похожее имя" проверяем реестром
::@        if u and "похожее" not in (how or ""):
::@            r.url, r.source, r.note = u, "manager", how
::@            r.candidates = cands
::@            return r
::@
::@    # 4) Comfy Registry API (по id из pyproject, потом по имени папки)
::@    ids = []
::@    for i in (py_name, name.lower()):
::@        if i and i not in ids:
::@            ids.append(i)
::@    for i in ids:
::@        u = ctx["registry"].lookup(i)
::@        if u:
::@            r.url, r.source = u, "registry"
::@            if i != name.lower():
::@                r.note = "id=%s" % i
::@            if manager_guess[0] and not same_repo(manager_guess[0], u):
::@                r.note = (r.note + "; " if r.note else "") + "Manager предлагал: " + manager_guess[0]
::@            return r
::@
::@    # 5) Manager list - "похожее имя" (последний вариант)
::@    if manager_guess[0]:
::@        u, how, cands = manager_guess
::@        r.url, r.source, r.note = u, "manager", how
::@        r.candidates = cands
::@        return r
::@
::@    if lock:
::@        r.url, r.source = lock, "lock"
::@        return r
::@
::@    if non_git and not r.note:
::@        r.note = "в pyproject только не-git ссылка: %s" % non_git[0]
::@    if not r.note:
::@        marks = []
::@        if not r.has_git:
::@            marks.append("нет .git")
::@        if has_py:
::@            marks.append("pyproject без Repository")
::@        r.note = ", ".join(marks) if marks else "не найдено ни одним способом"
::@    return r
::@
::@
::@def list_node_dirs(custom_nodes, include_disabled, exclude):
::@    active, disabled, skipped = [], [], []
::@    try:
::@        names = sorted(os.listdir(custom_nodes), key=str.lower)
::@    except OSError as e:
::@        raise SystemExit("[ОШИБКА] Не могу прочитать %s: %s" % (custom_nodes, e))
::@    for n in names:
::@        p = os.path.join(custom_nodes, n)
::@        if not os.path.isdir(p):
::@            continue
::@        low = n.lower()
::@        if low == "__pycache__" or low.startswith("."):
::@            if low == ".disabled":
::@                for d in sorted(os.listdir(p), key=str.lower):
::@                    dp = os.path.join(p, d)
::@                    if os.path.isdir(dp) and not d.lower().startswith("__"):
::@                        if include_disabled:
::@                            disabled.append((dp, d, True))
::@                        else:
::@                            skipped.append((".disabled\\" + d, "папка .disabled (бэкапы Manager)"))
::@            continue
::@        if low in exclude:
::@            skipped.append((n, "в списке исключений"))
::@            continue
::@        if low.endswith(".disabled"):
::@            if include_disabled:
::@                disabled.append((p, n[: -len(".disabled")], True))
::@            else:
::@                skipped.append((n, "отключена (.disabled)"))
::@            continue
::@        active.append((p, n, False))
::@    return active, disabled, skipped
::@
::@
::@def find_custom_nodes(args):
::@    if args.custom_nodes:
::@        return os.path.abspath(args.custom_nodes)
::@    root = os.path.abspath(args.root or os.getcwd())
::@    cands = [
::@        os.path.join(root, "ComfyUI", "custom_nodes"),
::@        os.path.join(root, "custom_nodes"),
::@    ]
::@    # если сам скрипт лежит внутри ...\ComfyUI\custom_nodes
::@    here = os.path.dirname(os.path.abspath(__file__))
::@    if os.path.basename(here).lower() == "custom_nodes":
::@        cands.append(here)
::@    for c in cands:
::@        if os.path.isdir(c):
::@            return c
::@    return cands[0]
::@
::@
::@# ---------------------------------------------------------------- outputs
::@def build_block(results):
::@    lines = ["set /a NODES_TOTAL=%d" % len(results), "", "for %%e in ("]
::@    for folder, url in results:
::@        lines.append('    "%s|%s"' % (folder, url))
::@    lines.append(") do (")
::@    return "\n".join(lines) + "\n"
::@
::@
::@def build_old(results):
::@    urls = [u for _, u in results]
::@    if not urls:
::@        return ""
::@    lines = ["set NODE_URLS=^", urls[0]]
::@    lines += [" " + u for u in urls[1:]]
::@    for i in range(1, len(lines) - 1):
::@        lines[i] += "^"
::@    return "\n".join(lines) + "\n"
::@
::@
::@def unsafe_for_for(folder, url):
::@    bad = set('&|<>^()%!"')
::@    return any(ch in bad for ch in folder) or any(ch in bad for ch in url)
::@
::@
::@# ------------------------------------------------------- nodes*.txt lists
::@# Правила проверки строк списка (те же, что в установщике):
::@#   формат имя_папки|https://адрес
::@#   строки с # (в начале, после пробелов) и пустые - пропускаются
::@#   допускаются кавычки вокруг строки, пробелы, CRLF, BOM
::@LIST_BAD_CHARS = '&|<>^%!"'
::@LIST_NAME_BAD = LIST_BAD_CHARS + '\\/:*?'
::@LIST_URL_BAD = LIST_BAD_CHARS + ' ()'
::@
::@
::@def list_line_check(line, lineno=0):
::@    """-> (status, name, url, reason); status: ok | comment | manager | bad"""
::@    s = line.lstrip("\ufeff").strip()
::@    while len(s) >= 2 and s[0] == '"' and s[-1] == '"':
::@        s = s[1:-1].strip()
::@    if not s or s.startswith("#"):
::@        return "comment", "", "", ""
::@    s = s.rstrip("\\").strip()
::@    if "|" in s:
::@        name, url = s.split("|", 1)
::@        name = name.strip().strip('"').strip()
::@        url = url.strip().strip('"').strip()
::@    else:
::@        u = s
::@        if u.lower().startswith("git "):
::@            parts = [p.strip('"') for p in u.split() if p.strip('"').lower().startswith("https://")]
::@            u = parts[0] if parts else ""
::@        if not u.lower().startswith("https://"):
::@            return "bad", "", "", "нет разделителя | и не https:// ссылка"
::@        url = u.split()[0].strip('"')
::@        base = url.rstrip("/")
::@        if base.lower().endswith(".git"):
::@            base = base[:-4]
::@        name = base.rsplit("/", 1)[-1] if "/" in base else ""
::@    if not name:
::@        return "bad", name, url, "пустое имя папки"
::@    if name in (".", "..") or name.endswith(".") or name.endswith(" "):
::@        return "bad", name, url, "недопустимое имя папки"
::@    bad = sorted({c for c in name if c in LIST_NAME_BAD or ord(c) < 32})
::@    if bad:
::@        return "bad", name, url, "недопустимые символы в имени: " + " ".join(bad)
::@    if name.lower() in ("comfyui-manager", "comfyui-manager.disabled"):
::@        return "manager", name, url, "ComfyUI-Manager ставится отдельно (шаг 6)"
::@    if not url.lower().startswith("https://"):
::@        return "bad", name, url, "адрес должен начинаться с https://"
::@    bad = sorted({c for c in url if c in LIST_URL_BAD or ord(c) < 33})
::@    if bad:
::@        return "bad", name, url, "недопустимые символы в адресе: " + " ".join(bad)
::@    return "ok", name, url, ""
::@
::@
::@def read_list_file(path):
::@    """-> (entries [(name,url)], problems [(lineno, text, reason)], skipped_manager [lineno])"""
::@    with open(path, "rb") as f:
::@        raw = f.read()
::@    if raw.startswith(b"\xef\xbb\xbf"):
::@        raw = raw[3:]
::@    try:
::@        txt = raw.decode("utf-8")
::@    except UnicodeDecodeError:
::@        txt = raw.decode("cp1251", errors="replace")
::@    entries, problems, mgr = [], [], []
::@    seen = {}
::@    for i, line in enumerate(txt.splitlines(), 1):
::@        st, name, url, why = list_line_check(line, i)
::@        if st == "comment":
::@            continue
::@        if st == "manager":
::@            mgr.append(i)
::@            continue
::@        if st == "bad":
::@            problems.append((i, line.strip(), why))
::@            continue
::@        k = name.lower()
::@        if k in seen:
::@            problems.append((i, line.strip(), "повтор имени папки (строка %d) - пропущено" % seen[k]))
::@            continue
::@        seen[k] = i
::@        entries.append((name, url))
::@    return entries, problems, mgr
::@
::@
::@def is_list_candidate(fname):
::@    low = fname.lower()
::@    return (low.startswith("nodes") and low.endswith(".txt")
::@            and ".bak." not in low and "report" not in low)
::@
::@
::@def check_lists(list_dir, tmpd):
::@    """Проверяет nodes*.txt в list_dir, пишет сводку и очищенные копии в tmpd."""
::@    names = []
::@    try:
::@        for f in os.listdir(list_dir):
::@            if is_list_candidate(f) and os.path.isfile(os.path.join(list_dir, f)):
::@                names.append(f)
::@    except OSError as e:
::@        out("[ОШИБКА] Не могу прочитать %s: %s" % (list_dir, e))
::@        return 2
::@    names.sort(key=lambda x: (x.lower() != "nodes_list.txt", x.lower()))
::@    try:
::@        os.makedirs(tmpd, exist_ok=True)
::@    except OSError as e:
::@        out("[ОШИБКА] Не могу создать временную папку %s: %s" % (tmpd, e))
::@        return 2
::@    summary = []
::@    for idx, f in enumerate(names, 1):
::@        src = os.path.join(list_dir, f)
::@        try:
::@            entries, problems, mgr = read_list_file(src)
::@        except OSError as e:
::@            out("[WARN] %s: не удалось прочитать (%s)" % (f, e))
::@            continue
::@        norm = os.path.join(tmpd, "nodelist_%d.txt" % (len(summary) + 1))
::@        write_text(norm, "".join("%s|%s\n" % (n, u) for n, u in entries))
::@        if not entries:
::@            out("  %s: нет ни одной строки имя|https://... - не похоже на список нод, в выборе не предлагается" % f)
::@            continue
::@        summary.append("%d|%s|%d" % (len(summary) + 1, f, len(entries)))
::@        if (problems or mgr) and entries:
::@            out("  %s:" % f)
::@            for ln in mgr:
::@                out("    строка %d: ComfyUI-Manager - пропущен (ставится отдельно, шаг 6)" % ln)
::@            for ln, text, why in problems:
::@                out("    строка %d: %s  -> %s" % (ln, text[:90], why))
::@    write_text(os.path.join(tmpd, "nodelists.txt"), "".join(x + "\n" for x in summary))
::@    return 0
::@
::@
::@def backup_old_list(path):
::@    if not os.path.isfile(path):
::@        return None
::@    ts = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
::@    base = os.path.basename(path)
::@    stem = base[:-4] if base.lower().endswith(".txt") else base
::@    bak = os.path.join(os.path.dirname(path), "%s_%s.bak.txt" % (stem, ts))
::@    n = 1
::@    while os.path.exists(bak):
::@        bak = os.path.join(os.path.dirname(path), "%s_%s_%d.bak.txt" % (stem, ts, n))
::@        n += 1
::@    os.replace(path, bak)
::@    return bak
::@
::@
::@def build_plain_list(final, custom_nodes):
::@    now = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
::@    lines = [
::@        "# nodes_list.txt - список нод для ComfyUI_Install_v2.bat",
::@        "# Формат: имя_папки|https://адрес_репозитория.git",
::@        "# Строки с # и пустые строки пропускаются. Создан сканером нод v%s: %s" % (VERSION, now),
::@        "# Просканировано: %s" % custom_nodes,
::@        "# Нод: %d" % len(final),
::@    ]
::@    for folder, url in final:
::@        lines.append("%s|%s" % (folder, url))
::@    return "\n".join(lines) + "\n"
::@
::@
::@def main(argv=None):
::@    ap = argparse.ArgumentParser(description="Сканер нод ComfyUI -> список для установщика")
::@    ap.add_argument("--root", help="папка, где лежит ComfyUI (по умолчанию - папка скрипта)")
::@    ap.add_argument("--custom-nodes", help="прямой путь к custom_nodes")
::@    ap.add_argument("--out-dir", help="куда писать результаты (по умолчанию - папка, где лежит ComfyUI)")
::@    ap.add_argument("--include-disabled", action="store_true", help="включить отключённые ноды (*.disabled)")
::@    ap.add_argument("--exclude", default=",".join(sorted(DEFAULT_EXCLUDE)),
::@                    help="папки-исключения через запятую (по умолчанию meytl,thf,comfyui-manager)")
::@    ap.add_argument("--use-lock", action="store_true",
::@                    help="брать URL из nodes.lock в первую очередь")
::@    ap.add_argument("--offline", action="store_true", help="без интернета (только git/pyproject/кэш)")
::@    ap.add_argument("--no-registry", action="store_true", help="не спрашивать Comfy Registry API")
::@    ap.add_argument("--manager-file", help="локальный custom-node-list.json")
::@    ap.add_argument("--timeout", type=float, default=20.0, help="таймаут сети, сек")
::@    ap.add_argument("--old", action="store_true",
::@                    help="дополнительно записать старый формат в node_urls_old_format.txt")
::@    ap.add_argument("--list", nargs="?", const="", default=None, metavar="FILE",
::@                    help="дополнительно записать простой список nodes_list.txt "
::@                         "(имя|url); без значения - nodes_list.txt в папке результатов; "
::@                         "прежний файл сохраняется как .bak.txt")
::@    ap.add_argument("--report", metavar="FILE",
::@                    help="имя файла отчёта (по умолчанию node_scan_report.txt в папке результатов)")
::@    ap.add_argument("--no-block", action="store_true",
::@                    help="не писать node_urls_result.txt (блок для вставки в батник)")
::@    ap.add_argument("--check-lists", metavar="DIR",
::@                    help="только проверить файлы nodes*.txt в папке DIR")
::@    ap.add_argument("--tmpd", metavar="DIR",
::@                    help="папка для сводки и очищенных копий списков (с --check-lists)")
::@    args = ap.parse_args(argv)
::@
::@    if args.check_lists:
::@        tmpd = args.tmpd or args.check_lists
::@        return check_lists(os.path.abspath(args.check_lists), os.path.abspath(tmpd))
::@
::@    custom_nodes = find_custom_nodes(args)
::@    # результаты - в папку, где лежит ComfyUI (обычно D:\ComfyUI_App)
::@    if os.path.basename(os.path.dirname(custom_nodes)).lower() == "comfyui":
::@        comfy_root = os.path.dirname(os.path.dirname(custom_nodes))
::@    else:
::@        comfy_root = os.path.dirname(custom_nodes)
::@    out_dir = os.path.abspath(args.out_dir or args.root or comfy_root)
::@    root = os.path.abspath(args.root) if args.root else comfy_root
::@    exclude = {x.strip().lower() for x in args.exclude.split(",") if x.strip()} | {"__pycache__"}
::@
::@    out("=== Сканер нод ComfyUI v%s ===" % VERSION)
::@    out("custom_nodes: %s" % custom_nodes)
::@    if not os.path.isdir(custom_nodes):
::@        out("[ОШИБКА] Папка custom_nodes не найдена.")
::@        out("Положи scan_nodes.bat и scan_nodes.py в папку рядом с ComfyUI (например D:\\ComfyUI_App).")
::@        return 2
::@
::@    notes = []
::@    manager_data = load_manager_list(args, out_dir, notes)
::@    manager = ManagerIndex(manager_data) if manager_data else None
::@    lock_path, lock = load_lock(root)
::@    if lock_path:
::@        notes.append("nodes.lock найден: %s (записей: %d)" % (lock_path, len(lock)))
::@    ctx = {
::@        "manager": manager,
::@        "registry": Registry(args),
::@        "git": shutil.which("git"),
::@        "lock": lock,
::@        "prefer_lock": args.use_lock,
::@    }
::@
::@    active, disabled, skipped = list_node_dirs(custom_nodes, args.include_disabled, exclude)
::@    todo = active + disabled
::@    out("Папок к проверке: %d" % len(todo))
::@
::@    results = []
::@    for i, (p, n, dis) in enumerate(todo, 1):
::@        r = scan_folder(p, n, ctx, dis)
::@        results.append(r)
::@        mark = r.source if r.url else "НЕ НАЙДЕНО"
::@        out("  [%3d/%d] %-45s %s" % (i, len(todo), n[:45], mark))
::@
::@    found = [r for r in results if r.url]
::@    notfound = [r for r in results if not r.url]
::@
::@    # дубликаты по URL
::@    seen = {}
::@    kept = []
::@    dups = []
::@    def dedup_rank(x):
::@        # при дублях оставляем папку, чьё имя совпадает с именем репозитория
::@        match = 0 if repo_basename(x.url).lower() == x.folder.lower() else 1
::@        return (match, x.folder.lower(), x.folder)
::@
::@    for r in sorted(found, key=dedup_rank):
::@        k = url_key(r.url)
::@        if k in seen:
::@            dups.append((r, seen[k]))
::@            continue
::@        seen[k] = r
::@        kept.append(r)
::@        if unsafe_for_for(r.folder, r.url):
::@            r.note = (r.note + "; " if r.note else "") + "спецсимволы - проверь вручную"
::@
::@    try:
::@        os.makedirs(out_dir, exist_ok=True)
::@    except OSError as e:
::@        out("[ОШИБКА] Не могу создать папку для результатов %s: %s" % (out_dir, e))
::@        return 2
::@
::@    final = [(r.folder, r.url) for r in sorted(kept, key=lambda x: (x.folder.lower(), x.folder))]
::@    res_path = None
::@    if not args.no_block:
::@        block = build_block(final)
::@        res_path = os.path.join(out_dir, "node_urls_result.txt")
::@        write_text(res_path, block)
::@    list_path = None
::@    list_bak = None
::@    if args.list is not None:
::@        list_path = os.path.abspath(args.list) if args.list else os.path.join(out_dir, "nodes_list.txt")
::@        try:
::@            list_bak = backup_old_list(list_path)
::@            write_text(list_path, build_plain_list(final, custom_nodes))
::@        except OSError as e:
::@            out("[ОШИБКА] Не могу записать %s: %s" % (list_path, e))
::@            return 2
::@    if args.old:
::@        write_text(os.path.join(out_dir, "node_urls_old_format.txt"), build_old(final))
::@
::@    # ---------------- отчёт
::@    src_count = {}
::@    for r in found:
::@        src_count[r.source] = src_count.get(r.source, 0) + 1
::@    rep = []
::@    rep.append("Отчёт сканера нод ComfyUI v%s" % VERSION)
::@    rep.append("Дата: %s" % datetime.datetime.now().strftime("%Y-%m-%d %H:%M"))
::@    rep.append("custom_nodes: %s" % custom_nodes)
::@    for n in notes:
::@        rep.append(n)
::@    rep.append("")
::@    rep.append("Папок проверено: %d | найдено URL: %d | в списке после удаления дублей: %d | НЕ НАЙДЕНО: %d"
::@               % (len(results), len(found), len(final), len(notfound)))
::@    rep.append("Источники: " + (", ".join("%s=%d" % (k, src_count[k]) for k in
::@                                        ("git", "pyproject", "registry", "manager", "lock") if k in src_count) or "-"))
::@    rep.append("")
::@    rep.append("%-45s %-10s %s" % ("ПАПКА", "ИСТОЧНИК", "URL / ПРИМЕЧАНИЕ"))
::@    rep.append("-" * 120)
::@    for r in sorted(results, key=lambda x: (x.folder.lower(), x.folder)):
::@        extra = r.url or "НЕ НАЙДЕНО"
::@        tags = []
::@        if r.disabled:
::@            tags.append("отключена")
::@        if r.link:
::@            tags.append("ссылка/junction")
::@        if r.note:
::@            tags.append(r.note)
::@        if r.candidates:
::@            tags.append("варианты: " + " , ".join(r.candidates))
::@        if tags:
::@            extra += "   [" + "; ".join(tags) + "]"
::@        rep.append("%-45s %-10s %s" % (r.folder, r.source or "-", extra))
::@    if dups:
::@        rep.append("")
::@        rep.append("Дубликаты (один и тот же URL, в список попала первая папка):")
::@        for r, first in dups:
::@            rep.append("  %s = %s -> %s" % (r.folder, first.folder, r.url))
::@    if skipped:
::@        rep.append("")
::@        rep.append("Пропущено:")
::@        for n, why in skipped:
::@            rep.append("  %-45s %s" % (n, why))
::@    if notfound:
::@        rep.append("")
::@        rep.append("НЕ НАЙДЕНО (добавь URL вручную, если репозиторий публичный):")
::@        for r in notfound:
::@            rep.append("  %s" % r.folder)
::@    rep_path = os.path.abspath(args.report) if args.report else os.path.join(out_dir, "node_scan_report.txt")
::@    write_text(rep_path, "\n".join(rep) + "\n")
::@
::@    # ---------------- консоль
::@    out("")
::@    for n in notes:
::@        out("  " + n)
::@    out("")
::@    out("ИТОГ: папок %d, найдено %d, в списке %d, не найдено %d"
::@        % (len(results), len(found), len(final), len(notfound)))
::@    if src_count:
::@        out("  по источникам: " + ", ".join("%s: %d" % (k, src_count[k]) for k in sorted(src_count)))
::@    if dups:
::@        out("  дубликатов URL: %d (см. отчёт)" % len(dups))
::@    if notfound:
::@        out("  НЕ НАЙДЕНО:")
::@        for r in notfound:
::@            out("    - %s" % r.folder)
::@    multi = [r for r in found if r.candidates]
::@    if multi:
::@        out("  несколько похожих репозиториев (проверь в отчёте):")
::@        for r in multi:
::@            out("    - %s -> %s" % (r.folder, r.url))
::@    out("")
::@    if res_path:
::@        out("Список для установщика: %s" % res_path)
::@    if list_path:
::@        out("Список нод (имя|url):   %s  (нод: %d)" % (list_path, len(final)))
::@        if list_bak:
::@            out("Прежний список сохранён: %s" % list_bak)
::@    out("Подробный отчёт:        %s" % rep_path)
::@    return 0
::@
::@
::@if __name__ == "__main__":
::@    sys.exit(main())
:: --- COMFY_SCAN_PY_END ---
