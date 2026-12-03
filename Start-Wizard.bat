@echo off
chcp 65001 >nul
setlocal EnableExtensions

echo ==================================================
echo   DeepSeek Harness Multi-Instance Setup Wizard
echo ==================================================
echo.

set /p "INST_NAME=1. Enter instance name (letters/numbers/-/_ e.g. work): "
if "%INST_NAME%"=="" (
    echo [Error] Instance name cannot be empty.
    pause
    exit /b 1
)

echo.
echo 2. Choose isolation mode:
echo    [1] Shared - Lightweight (shares main binaries, isolates data & sessions) [Recommended]
echo    [2] Copy   - Full copy   (copies binaries excluding uninstaller, fully independent)
set /p "MODE_CHOICE=Select 1 or 2 [default 1]: "

set "MODE_VAL=Shared"
if "%MODE_CHOICE%"=="2" set "MODE_VAL=Copy"

echo.
set /p "SRC_DIR=3. Primary DSH install folder (leave blank for auto-detect): "
set /p "ROOT_DIR=4. Where to store instances (leave blank for %USERPROFILE%\dsh-instances): "

echo.
echo Creating instance [%INST_NAME%] in [%MODE_VAL%] mode...
echo.

set "PS_ARGS=-NoProfile -ExecutionPolicy Bypass -File "%~dp0New-DshInstance.ps1" -Name "%INST_NAME%" -Mode "%MODE_VAL%""
if not "%SRC_DIR%"=="" set "PS_ARGS=%PS_ARGS% -SourceDir "%SRC_DIR%""
if not "%ROOT_DIR%"=="" set "PS_ARGS=%PS_ARGS% -RootDir "%ROOT_DIR%""

powershell %PS_ARGS%

echo.
pause
