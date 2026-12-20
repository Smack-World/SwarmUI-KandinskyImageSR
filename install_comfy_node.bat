@echo off
setlocal EnableExtensions EnableDelayedExpansion
title KandinskyImageSR - install ComfyUI node
rem ============================================================
rem  Installs / updates the ComfyUI node NidAll/ComfyUI-Kandinsky-ImageSR2
rem  into SwarmUI's built-in ComfyUI backend (and optionally into
rem  external ComfyUI folders configured in Data\Backends.fds).
rem  Only uses plain "git clone" / "git pull". No admin rights needed.
rem ============================================================

set "REPO_URL=https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2.git"
set "NODE_NAME=ComfyUI-Kandinsky-ImageSR2"

echo.
echo === KandinskyImageSR: ComfyUI node installer ===
echo.

where git >nul 2>nul
if errorlevel 1 (
    echo [ERROR] Git was not found in PATH.
    echo Install Git for Windows: https://git-scm.com/download/win
    echo Or clone manually: %REPO_URL%
    echo into ^<SWARMUI_DIR^>\dlbackend\comfy\ComfyUI\custom_nodes
    goto :end
)

rem --- Detect SwarmUI folder: 3 levels up from this script (src\Extensions\KandinskyImageSR) ---
set "SWARM_DIR="
for %%I in ("%~dp0..\..\..") do set "CAND=%%~fI"
call :check_swarm "!CAND!"
if not defined SWARM_DIR call :check_swarm "%CD%"
if not defined SWARM_DIR (
    echo SwarmUI folder was not detected automatically.
    set /p "CAND=Enter your SwarmUI folder path (e.g. C:\SwarmUI): "
    call :check_swarm "!CAND!"
)
if not defined SWARM_DIR (
    echo [ERROR] Not a SwarmUI folder ^(no dlbackend\comfy\ComfyUI or Data\Backends.fds^).
    goto :end
)
echo SwarmUI folder: !SWARM_DIR!
echo.

rem --- Built-in ComfyUI backend ---
set "BUILTIN=!SWARM_DIR!\dlbackend\comfy\ComfyUI"
if exist "!BUILTIN!\main.py" (
    echo [1] Built-in ComfyUI backend: !BUILTIN!
    call :install_node "!BUILTIN!"
) else (
    echo [1] Built-in ComfyUI backend not found at !BUILTIN! - skipped.
)
echo.

rem --- External ComfyUI backends from Data\Backends.fds (read-only) ---
set "FDS=!SWARM_DIR!\Data\Backends.fds"
if exist "!FDS!" (
    for /f "usebackq tokens=1,* delims=:" %%A in (`findstr /r /c:"StartScript:" "!FDS!"`) do (
        set "SCRIPT=%%B"
        for /f "tokens=* delims= " %%S in ("!SCRIPT!") do set "SCRIPT=%%S"
        if not "!SCRIPT!"=="" (
            for %%P in ("!SCRIPT!") do set "EXTDIR=%%~dpP"
            if "!EXTDIR:~-1!"=="\" set "EXTDIR=!EXTDIR:~0,-1!"
            for %%Q in ("!EXTDIR!") do set "EXTFULL=%%~fQ"
            for %%R in ("!BUILTIN!") do set "BUILTFULL=%%~fR"
            if /i not "!EXTFULL!"=="!BUILTFULL!" if exist "!EXTFULL!\custom_nodes" (
                echo [2] External ComfyUI backend found in Backends.fds: !EXTFULL!
                set "ANSWER=N"
                set /p "ANSWER=Install/update %NODE_NAME% there too? [Y/N], default N: "
                if /i "!ANSWER!"=="Y" call :install_node "!EXTFULL!"
                echo.
            )
        )
    )
)

echo ============================================================
echo Done. Now restart SwarmUI: Server -^> Restart
echo Then check Server -^> Logs for: KandinskyImageSR detected ComfyUI packs
echo ============================================================
goto :end

:check_swarm
if exist "%~1\dlbackend\comfy\ComfyUI" set "SWARM_DIR=%~f1"
if not defined SWARM_DIR if exist "%~1\Data\Backends.fds" set "SWARM_DIR=%~f1"
exit /b 0

:install_node
set "CN=%~1\custom_nodes"
if not exist "%CN%" mkdir "%CN%"
if exist "%CN%\%NODE_NAME%\.git" (
    echo     Updating: git pull --ff-only
    git -C "%CN%\%NODE_NAME%" pull --ff-only
) else if exist "%CN%\%NODE_NAME%" (
    echo     [WARN] %CN%\%NODE_NAME% exists but is not a git folder - left untouched.
) else (
    echo     Installing: git clone %REPO_URL%
    git clone "%REPO_URL%" "%CN%\%NODE_NAME%"
)
exit /b 0

:end
echo.
pause
endlocal
