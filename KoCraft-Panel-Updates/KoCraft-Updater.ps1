param(
    [Parameter(Mandatory = $true)][string]$Root,
    [Parameter(Mandatory = $true)][string]$BaseUrl
)
$ErrorActionPreference = 'Stop'
$Root = [System.IO.Path]::GetFullPath($Root)
$BaseUrl = $BaseUrl.TrimEnd('/')
function Step([string]$s) { Write-Host "`n==> $s" -ForegroundColor Cyan }
$tempRoot = Join-Path $env:TEMP ("KoCraft-Updater-" + [guid]::NewGuid().ToString('N'))
$changed = New-Object System.Collections.Generic.List[string]
$hadOriginal = @{}
$backupRoot = $null
try {
    if (-not (Test-Path -LiteralPath (Join-Path $Root 'app.py') -PathType Leaf)) { throw "Не найдена app.py. Запускай BAT из корневой папки Panel." }
    if (-not (Test-Path -LiteralPath (Join-Path $Root 'templates') -PathType Container)) { throw "Не найдена папка templates." }
    New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
    Step 'Получаю сведения о последней версии'
    $manifestPath = Join-Path $tempRoot 'latest.json'
    Invoke-WebRequest -Uri "$BaseUrl/latest.json" -OutFile $manifestPath -UseBasicParsing
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ([string]$manifest.product -ne 'KoCraft Panel') { throw 'Неверный product в latest.json.' }
    if ([string]$manifest.version -notmatch '^\d+\.\d+\.\d+$') { throw 'Некорректный номер версии.' }
    if (-not $manifest.patch_chunks -or $manifest.patch_chunks.Count -lt 1) { throw 'В latest.json отсутствуют части ZIP-патча.' }
    if ([string]$manifest.patch_sha256 -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Неверный SHA-256 патча.' }
    if (-not $manifest.files -or $manifest.files.Count -lt 1) { throw 'Нет списка обновляемых файлов.' }
    $remoteVersion = [version]$manifest.version
    $localVersionText = '0.0.0'
    $localVersionFile = Join-Path $Root 'VERSION'
    if (Test-Path -LiteralPath $localVersionFile -PathType Leaf) {
        $rawVersion = (Get-Content -LiteralPath $localVersionFile -Raw -Encoding UTF8).Trim()
        if ($rawVersion -match '(\d+\.\d+\.\d+)') { $localVersionText = $Matches[1] }
    }
    $localVersion = [version]$localVersionText
    Write-Host "Установлено: $localVersionText"
    Write-Host "Доступно:     $($manifest.version)"
    if ($remoteVersion -le $localVersion) {
        Write-Host 'У тебя уже установлена последняя версия.' -ForegroundColor Green
        return
    }
    Step 'Скачиваю части обновления'
    $builder = New-Object System.Text.StringBuilder
    foreach ($chunkName in $manifest.patch_chunks) {
        $chunkName = [string]$chunkName
        if ($chunkName -notmatch '^[A-Za-z0-9._-]+$') { throw "Недопустимое имя части: $chunkName" }
        $chunkPath = Join-Path $tempRoot $chunkName
        Write-Host "Скачиваю $chunkName ..."
        Invoke-WebRequest -Uri "$BaseUrl/$chunkName" -OutFile $chunkPath -UseBasicParsing
        [void]$builder.Append([System.IO.File]::ReadAllText($chunkPath).Trim())
    }
    $patchPath = Join-Path $tempRoot 'KoCraft-patch.zip'
    [System.IO.File]::WriteAllBytes($patchPath, [System.Convert]::FromBase64String($builder.ToString()))
    $actualHash = (Get-FileHash -LiteralPath $patchPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne ([string]$manifest.patch_sha256).ToLowerInvariant()) { throw 'SHA-256 не совпадает. Архив повреждён; установка отменена.' }
    Step 'Проверяю содержимое архива'
    $extractRoot = Join-Path $tempRoot 'extracted'
    Expand-Archive -LiteralPath $patchPath -DestinationPath $extractRoot -Force
    $relativeFiles = @($manifest.files | ForEach-Object { [string]$_ })
    foreach ($rel in $relativeFiles) {
        if ([string]::IsNullOrWhiteSpace($rel) -or [System.IO.Path]::IsPathRooted($rel) -or $rel -match '(^|[\\/])\.\.([\\/]|$)') { throw "Недопустимый путь в манифесте: $rel" }
        if (-not (Test-Path -LiteralPath (Join-Path $extractRoot $rel) -PathType Leaf)) { throw "В патче отсутствует файл: $rel" }
    }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backupRoot = Join-Path $Root (Join-Path 'update-backups' ("$($manifest.version)-$stamp"))
    Step 'Создаю резервные копии'
    foreach ($rel in $relativeFiles) {
        $target = Join-Path $Root $rel
        $backup = Join-Path $backupRoot $rel
        $hadOriginal[$rel] = Test-Path -LiteralPath $target -PathType Leaf
        if ($hadOriginal[$rel]) {
            New-Item -ItemType Directory -Path (Split-Path -Parent $backup) -Force | Out-Null
            Copy-Item -LiteralPath $target -Destination $backup -Force
        }
    }
    Step "Устанавливаю KoCraft Panel $($manifest.version)"
    foreach ($rel in $relativeFiles) {
        $target = Join-Path $Root $rel
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $extractRoot $rel) -Destination $target -Force
        $changed.Add($rel)
    }
    Step 'Проверяю Python'
    $python = Join-Path $Root '.venv\Scripts\python.exe'
    if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
        $py = Get-Command 'py.exe' -ErrorAction SilentlyContinue
        if ($py) { $python = $py.Source } else { $python = $null }
    }
    if ($python) {
        if ($python -like '*py.exe') { & $python -3 -m py_compile (Join-Path $Root 'app.py') }
        else { & $python -m py_compile (Join-Path $Root 'app.py') }
        if ($LASTEXITCODE -ne 0) { throw 'Проверка синтаксиса app.py завершилась ошибкой.' }
    } else { Write-Warning 'Python не найден. Запусти install.bat после обновления.' }
    Write-Host "`nKoCraft Panel $($manifest.version) успешно обновлена!" -ForegroundColor Green
    Write-Host "Резервная копия: $backupRoot" -ForegroundColor Yellow
    Write-Host 'Миры, плагины, server.jar и настройки сервера не изменялись.' -ForegroundColor Green
}
catch {
    Write-Host "`nОШИБКА: $($_.Exception.Message)" -ForegroundColor Red
    if ($changed.Count -gt 0 -and $backupRoot) {
        Write-Host 'Пробую восстановить старые файлы...' -ForegroundColor Yellow
        foreach ($rel in $changed.ToArray()) {
            $target = Join-Path $Root $rel
            if ($hadOriginal.ContainsKey($rel) -and $hadOriginal[$rel]) {
                $backup = Join-Path $backupRoot $rel
                if (Test-Path -LiteralPath $backup -PathType Leaf) { Copy-Item -LiteralPath $backup -Destination $target -Force }
            } elseif (Test-Path -LiteralPath $target -PathType Leaf) { Remove-Item -LiteralPath $target -Force }
        }
        Write-Host 'Откат выполнен.' -ForegroundColor Yellow
    }
    throw
}
finally {
    if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
