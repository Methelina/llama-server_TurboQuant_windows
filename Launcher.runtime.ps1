#######
###### .SYNOPSIS
#####    Быстрый запуск llama-server через готовый образ turboquant:runtime
####    (содержит скомпилированный бинарник из bin/llama-server).
### .DESCRIPTION
##    Проверяет наличие Docker, при необходимости собирает облегчённый образ
#    из Dockerfile.runtime, затем читает settings.json, предлагает выбрать модель
##    и запускает контейнер с llama-server.
#

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ScriptDir
Write-Host "=== TurboQuant Runtime Launcher ===" -ForegroundColor Cyan
Write-Host "[*] Проверка Docker..." -ForegroundColor Yellow
$dockerVersion = docker --version 2>$null
if (-not $dockerVersion) { Write-Host "Docker не найден или не запущен. Установите Docker Desktop." -ForegroundColor Red; pause; exit 1 }
Write-Host "    Docker доступен: $dockerVersion"
$imageName = "turboquant:runtime"
$binArchive = Join-Path $ScriptDir "bin\bin.7z"
if (-not (Test-Path $binArchive)) { Write-Host "Архив с бинарником не найден: bin\bin.7z" -ForegroundColor Red; pause; exit 1 }
if (-not (docker images -q $imageName 2>$null)) {
    Write-Host "[*] Образ $imageName не найден. Собираю из Dockerfile.runtime..." -ForegroundColor Yellow
    docker build -t $imageName -f Dockerfile.runtime .
    if ($LASTEXITCODE -ne 0) { Write-Host "Ошибка сборки образа." -ForegroundColor Red; Write-Host "Проверьте: 1) bin\bin.7z существует и не повреждён, 2) Dockerfile.runtime на месте, 3) достаточно места на диске." -ForegroundColor Yellow; pause; exit 1 }
    Write-Host "[✓] Образ $imageName успешно собран." -ForegroundColor Green
} else { Write-Host "[✓] Образ $imageName уже существует." -ForegroundColor Green }
$settingsPath = Join-Path $ScriptDir "settings.json"
if (-not (Test-Path $settingsPath)) { Write-Host "Файл конфигурации не найден: settings.json" -ForegroundColor Red; pause; exit 1 }
try { $config = Get-Content $settingsPath -Raw | ConvertFrom-Json } catch { Write-Host "Ошибка чтения settings.json: $_" -ForegroundColor Red; pause; exit 1 }
$modelNames = $config.PSObject.Properties.Name
if ($modelNames.Count -eq 0) { Write-Host "В settings.json нет ни одной модели." -ForegroundColor Red; pause; exit 1 }
Write-Host "`nДоступные модели:" -ForegroundColor Yellow
for ($i = 0; $i -lt $modelNames.Count; $i++) { Write-Host "  $($i+1). $($modelNames[$i])" }
$choice = Read-Host "Выберите номер модели (или 'q' для выхода)"
if ($choice -eq 'q') { exit 0 }
$index = [int]$choice - 1
if ($index -lt 0 -or $index -ge $modelNames.Count) { Write-Host "Неверный выбор." -ForegroundColor Red; pause; exit 1 }
$selectedName = $modelNames[$index]
$selected = $config.$selectedName
Write-Host "[✓] Выбрана модель: $selectedName" -ForegroundColor Green
$modelPath = $selected.model
if (-not $modelPath) { Write-Host "В конфигурации отсутствует ключ 'model'." -ForegroundColor Red; pause; exit 1 }
if (-not (Test-Path $modelPath)) { Write-Host "Файл модели не найден: $modelPath" -ForegroundColor Red; pause; exit 1 }
$mmprojPath = $selected.mmproj
if ($mmprojPath -and -not (Test-Path $mmprojPath)) { Write-Host "Предупреждение: файл mmproj не найден: $mmprojPath, будет проигнорирован." -ForegroundColor Yellow; $mmprojPath = $null }
$port = if ($selected.port) { $selected.port } else { 8180 }
$modelHostPath = $modelPath -replace '\\', '/'
$modelFileName = Split-Path $modelPath -Leaf
$modelContainerPath = "/models/$modelFileName"
$dockerArgs = @("run", "--rm", "--gpus", "all", "-v", "${modelHostPath}:${modelContainerPath}:ro", "-p", "${port}:${port}", $imageName, "llama-server", "--model", $modelContainerPath, "--host", "0.0.0.0", "--port", "$port")
if ($mmprojPath) { $mmprojHostPath = $mmprojPath -replace '\\', '/'; $mmprojFileName = Split-Path $mmprojPath -Leaf; $mmprojContainerPath = "/models/$mmprojFileName"; $dockerArgs += @("-v", "${mmprojHostPath}:${mmprojContainerPath}:ro", "--mmproj", $mmprojContainerPath) }
$flagsStr = $selected.flags
if ($flagsStr) { $dockerArgs += ($flagsStr -split ' ') }
Write-Host "`nЗапуск модели: $selectedName" -ForegroundColor Cyan
Write-Host "Команда: docker $($dockerArgs -join ' ')" -ForegroundColor Gray
Write-Host "Сервер будет доступен на http://localhost:$port" -ForegroundColor Green
Write-Host "`nНажмите Ctrl+C для остановки.`n" -ForegroundColor Yellow
& "docker" $dockerArgs
if ($LASTEXITCODE -ne 0) { Write-Host "Сервер завершился с ошибкой (код $LASTEXITCODE)." -ForegroundColor Red; pause; exit 1 }