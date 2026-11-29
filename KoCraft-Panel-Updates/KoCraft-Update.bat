@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"
title KoCraft Panel - Online Updater
set "KOCARFT_ROOT=%~dp0"
set "KOCARFT_BASE=https://raw.githubusercontent.com/Sasha683387/hi/main/KoCraft-Panel-Updates"
set "KOCARFT_BOOTSTRAP_SHA1=b8efef1977ddb284772683036577dabf8505cb05"
set "KOCARFT_BOOTSTRAP=%TEMP%\KoCraft-Updater.ps1"
echo ==================================================
echo          KoCraft Panel - ONLINE UPDATER
echo ==================================================
echo.
if not exist "%KOCARFT_ROOT%app.py" (
  echo [ОШИБКА] Не найден app.py. Помести BAT в корневую папку Panel.
  pause
  exit /b 1
)
where powershell.exe >nul 2>nul
if errorlevel 1 (
  echo [ОШИБКА] Windows PowerShell не найден.
  pause
  exit /b 1
)
echo Проверяю безопасное подключение к серверу обновлений...
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; try { Invoke-WebRequest -Uri ($env:KOCARFT_BASE + '/KoCraft-Updater.ps1') -OutFile $env:KOCARFT_BOOTSTRAP -UseBasicParsing; $raw=[IO.File]::ReadAllBytes($env:KOCARFT_BOOTSTRAP); $header=[Text.Encoding]::ASCII.GetBytes('blob ' + $raw.Length + [char]0); $all=New-Object byte[] ($header.Length + $raw.Length); [Buffer]::BlockCopy($header,0,$all,0,$header.Length); [Buffer]::BlockCopy($raw,0,$all,$header.Length,$raw.Length); $sha=[BitConverter]::ToString(([Security.Cryptography.SHA1]::Create().ComputeHash($all))).Replace('-','').ToLowerInvariant(); if ($sha -ne $env:KOCARFT_BOOTSTRAP_SHA1) { throw 'Проверка SHA-1 установщика не пройдена' }; & $env:KOCARFT_BOOTSTRAP -Root $env:KOCARFT_ROOT -BaseUrl $env:KOCARFT_BASE } catch { Write-Host ('ОШИБКА: ' + $_.Exception.Message) -ForegroundColor Red; exit 1 }"
set "RC=%ERRORLEVEL%"
echo.
if "%RC%"=="0" (echo Проверка обновления завершена.) else (echo Обновление не выполнено. Проверь интернет и доступность GitHub.)
echo.
pause
exit /b %RC%
