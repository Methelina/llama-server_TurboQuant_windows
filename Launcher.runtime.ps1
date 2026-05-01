<#
.SYNOPSIS
    Быстрый запуск llama-server через готовый образ turboquant:runtime
    (содержит скомпилированный бинарник из bin/llama-server).
.DESCRIPTION
    Проверяет наличие Docker, при необходимости собирает облегчённый образ
    из Dockerfile.runtime, затем читает settings.json, предлагает выбрать модель
    и запускает контейнер с llama-server.
#>

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ScriptDir

Write-Host "=== TurboQuant Runtime Launcher ===" -ForegroundColor Cyan

# 1. Проверка Docker
Write-Host "[*] Проверка Docker..." -ForegroundColor Yellow
$dockerVersion = docker --version 2>$null
if (-not $dockerVersion) {
    Write-Host "❌ Docker не найден или не запущен. Установите Docker Desktop и попробуйте снова." -ForegroundColor Red
    pause
    exit 1
}
Write-Host "    Docker доступен: $dockerVersion"

# 2. Проверка/сборка образа turboquant:runtime
$imageName = "turboquant:runtime"
$imageExists = docker images -q $imageName 2>$null
if (-not $imageExists) {
    Write-Host "[*] Образ $imageName не найден. Собираю из Dockerfile.runtime..." -ForegroundColor Yellow
    docker build -t $imageName -f Dockerfile.runtime .
    if ($LASTEXITCODE -ne 0) {
        Write-Host "❌ Ошибка сборки образа. Проверьте наличие bin/llama-server и Dockerfile.runtime." -ForegroundColor Red
        pause
        exit 1
    }
    Write-Host "[✓] Образ $imageName успешно собран." -ForegroundColor Green
} else {
    Write-Host "[✓] Образ $imageName уже существует." -ForegroundColor Green
}

# 3. Чтение настроек моделей из settings.json
$settingsPath = Join-Path $ScriptDir "settings.json"
if (-not (Test-Path $settingsPath)) {
    Write-Host "❌ Файл конфигурации не найден: $settingsPath" -ForegroundColor Red
    pause
    exit 1
}

try {
    $config = Get-Content $settingsPath -Raw | ConvertFrom-Json
} catch {
    Write-Host "❌ Ошибка чтения settings.json: $_" -ForegroundColor Red
    pause
    exit 1
}

# 4. Интерактивный выбор модели
$modelNames = $config.PSObject.Properties.Name
if ($modelNames.Count -eq 0) {
    Write-Host "❌ В settings.json нет ни одной модели." -ForegroundColor Red
    pause
    exit 1
}

Write-Host "`nДоступные модели:" -ForegroundColor Yellow
for ($i = 0; $i -lt $modelNames.Count; $i++) {
    Write-Host "  $($i+1). $($modelNames[$i])"
}

$choice = Read-Host "Выберите номер модели (или 'q' для выхода)"
if ($choice -eq 'q') {
    exit 0
}

$index = [int]$choice - 1
if ($index -lt 0 -or $index -ge $modelNames.Count) {
    Write-Host "❌ Неверный выбор." -ForegroundColor Red
    pause
    exit 1
}

$selectedName = $modelNames[$index]
$selected = $config.$selectedName
Write-Host "[✓] Выбрана модель: $selectedName" -ForegroundColor Green

# 5. Проверка файла модели
$modelPath = $selected.model
if (-not $modelPath) {
    Write-Host "❌ В конфигурации отсутствует ключ 'model'." -ForegroundColor Red
    pause
    exit 1
}
if (-not (Test-Path $modelPath)) {
    Write-Host "❌ Файл модели не найден: $modelPath" -ForegroundColor Red
    pause
    exit 1
}

# 6. Проверка mmproj (если указан)
$mmprojPath = $selected.mmproj
if ($mmprojPath -and -not (Test-Path $mmprojPath)) {
    Write-Host "⚠️ Предупреждение: файл mmproj не найден: $mmprojPath, будет проигнорирован." -ForegroundColor Yellow
    $mmprojPath = $null
}

# 7. Формирование команды Docker
$port = if ($selected.port) { $selected.port } else { 8180 }

# Преобразование Windows-путей для монтирования (обратные слеши -> прямые)
$modelHostPath = $modelPath -replace '\\', '/'
$modelFileName = Split-Path $modelPath -Leaf
$modelContainerPath = "/models/$modelFileName"

$dockerArgs = @(
    "run", "--rm", "--gpus", "all",
    "-v", "${modelHostPath}:${modelContainerPath}:ro",
    "-p", "${port}:${port}",
    $imageName,
    "llama-server",
    "--model", $modelContainerPath,
    "--host", "0.0.0.0",
    "--port", $port
)

# Монтирование mmproj, если задано
if ($mmprojPath) {
    $mmprojHostPath = $mmprojPath -replace '\\', '/'
    $mmprojFileName = Split-Path $mmprojPath -Leaf
    $mmprojContainerPath = "/models/$mmprojFileName"
    $dockerArgs += @("-v", "${mmprojHostPath}:${mmprojContainerPath}:ro")
    $dockerArgs += @("--mmproj", $mmprojContainerPath)
}

# Добавление пользовательских флагов из поля "flags"
$flagsStr = $selected.flags
if ($flagsStr) {
    # Разбиваем строку по пробелам; если значения флагов могут содержать пробелы, нужен более сложный парсинг
    $flagArray = $flagsStr -split ' '
    $dockerArgs += $flagArray
}

# 8. Запуск контейнера
Write-Host "`n▶ Запуск модели: $selectedName" -ForegroundColor Cyan
Write-Host "▶ Команда: docker $($dockerArgs -join ' ')" -ForegroundColor Gray
Write-Host "▶ Сервер будет доступен на http://localhost:$port" -ForegroundColor Green
Write-Host "`nНажмите Ctrl+C для остановки.`n" -ForegroundColor Yellow

# Запускаем процесс docker с аргументами
& "docker" $dockerArgs

# Если команда завершилась с ошибкой
if ($LASTEXITCODE -ne 0) {
    Write-Host "❌ Сервер завершился с ошибкой (код $LASTEXITCODE)." -ForegroundColor Red
    pause
    exit 1
}