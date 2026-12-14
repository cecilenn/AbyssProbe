@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "AP_FILES=%~dp0Files"
set "AP_TARGET=%~1"
set "AP_MODE=@ACTION@"
if not exist "%AP_FILES%\Setup.ps1" (
    echo Please extract the entire ZIP before running this file.
    pause
    exit /b 1
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -Command ^
  "$ErrorActionPreference='Stop';" ^
  "$path=Join-Path $env:AP_FILES 'Setup.ps1';" ^
  "$data=[IO.File]::ReadAllBytes($path);" ^
  "$sha=[Security.Cryptography.SHA256]::Create();" ^
  "if([BitConverter]::ToString($sha.ComputeHash($data)).Replace('-','') -ne '@SETUP_SHA@'){throw 'Setup.ps1 checksum mismatch. Extract the complete archive again.'};" ^
  "$script=[Text.Encoding]::UTF8.GetString($data).TrimStart([char]65279);" ^
  "& ([scriptblock]::Create($script)) -Action $env:AP_MODE -Package $env:AP_FILES -Target $env:AP_TARGET"
set "AP_RESULT=%ERRORLEVEL%"
if not "%AP_RESULT%"=="0" echo [ERROR] %AP_MODE% failed. See message above.
if "%AP_RESULT%"=="0" echo [OK] %AP_MODE% - AbyssProbe @VERSION@
pause
exit /b %AP_RESULT%
