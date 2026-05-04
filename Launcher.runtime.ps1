#######
###### .SYNOPSIS
#####    Quick launch of llama-server using the ready-made turboquant:runtime image
####    (contains compiled binary from bin/llama-server).
### .DESCRIPTION
##    Checks for Docker, if necessary builds a lightweight image from Dockerfile.runtime,
#    then reads settings.json, prompts to select a model and runs the container with llama-server.
#

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ScriptDir
Write-Host "=== TurboQuant Runtime Launcher ===" -ForegroundColor Cyan
Write-Host "[*] Checking Docker..." -ForegroundColor Yellow
$dockerVersion = docker --version 2>$null
if (-not $dockerVersion) { Write-Host "Docker not found or not running. Install Docker Desktop." -ForegroundColor Red; pause; exit 1 }
Write-Host "    Docker available: $dockerVersion"
$imageName = "turboquant:runtime"
$binArchive = Join-Path $ScriptDir "bin\bin.7z"
if (-not (Test-Path $binArchive)) { Write-Host "Binary archive not found: bin\bin.7z" -ForegroundColor Red; pause; exit 1 }
if (-not (docker images -q $imageName 2>$null)) {
    Write-Host "[*] Image $imageName not found. Building from Dockerfile.runtime..." -ForegroundColor Yellow
    docker build -t $imageName -f Dockerfile.runtime .
    if ($LASTEXITCODE -ne 0) { Write-Host "Image build failed." -ForegroundColor Red; Write-Host "Check: 1) bin\bin.7z exists and is not corrupted, 2) Dockerfile.runtime is present, 3) enough disk space." -ForegroundColor Yellow; pause; exit 1 }
    Write-Host "[✓] Image $imageName built successfully." -ForegroundColor Green
} else { Write-Host "[✓] Image $imageName already exists." -ForegroundColor Green }
$settingsPath = Join-Path $ScriptDir "settings.json"
if (-not (Test-Path $settingsPath)) { Write-Host "Configuration file not found: settings.json" -ForegroundColor Red; pause; exit 1 }
try { $config = Get-Content $settingsPath -Raw | ConvertFrom-Json } catch { Write-Host "Error reading settings.json: $_" -ForegroundColor Red; pause; exit 1 }
$modelNames = $config.PSObject.Properties.Name
if ($modelNames.Count -eq 0) { Write-Host "No models found in settings.json." -ForegroundColor Red; pause; exit 1 }
Write-Host "`nAvailable models:" -ForegroundColor Yellow
for ($i = 0; $i -lt $modelNames.Count; $i++) { Write-Host "  $($i+1). $($modelNames[$i])" }
$choice = Read-Host "Select model number (or 'q' to exit)"
if ($choice -eq 'q') { exit 0 }
$index = [int]$choice - 1
if ($index -lt 0 -or $index -ge $modelNames.Count) { Write-Host "Invalid choice." -ForegroundColor Red; pause; exit 1 }
$selectedName = $modelNames[$index]
$selected = $config.$selectedName
Write-Host "[✓] Selected model: $selectedName" -ForegroundColor Green
$modelPath = $selected.model
if (-not $modelPath) { Write-Host "Missing 'model' key in configuration." -ForegroundColor Red; pause; exit 1 }
if (-not (Test-Path $modelPath)) { Write-Host "Model file not found: $modelPath" -ForegroundColor Red; pause; exit 1 }
$mmprojPath = $selected.mmproj
if ($mmprojPath -and -not (Test-Path $mmprojPath)) { Write-Host "Warning: mmproj file not found: $mmprojPath, will be ignored." -ForegroundColor Yellow; $mmprojPath = $null }
$port = if ($selected.port) { $selected.port } else { 8180 }
$modelHostPath = $modelPath -replace '\\', '/'
$modelFileName = Split-Path $modelPath -Leaf
$modelContainerPath = "/models/$modelFileName"
$dockerArgs = @("run", "--rm", "--gpus", "all", "-v", "${modelHostPath}:${modelContainerPath}:ro", "-p", "${port}:${port}", $imageName, "llama-server", "--model", $modelContainerPath, "--host", "0.0.0.0", "--port", "$port")
if ($mmprojPath) { $mmprojHostPath = $mmprojPath -replace '\\', '/'; $mmprojFileName = Split-Path $mmprojPath -Leaf; $mmprojContainerPath = "/models/$mmprojFileName"; $dockerArgs += @("-v", "${mmprojHostPath}:${mmprojContainerPath}:ro", "--mmproj", $mmprojContainerPath) }
$flagsStr = $selected.flags
if ($flagsStr) { $dockerArgs += ($flagsStr -split ' ') }
Write-Host "`nStarting model: $selectedName" -ForegroundColor Cyan
Write-Host "Command: docker $($dockerArgs -join ' ')" -ForegroundColor Gray
Write-Host "Server will be available at http://localhost:$port" -ForegroundColor Green
Write-Host "`nPress Ctrl+C to stop.`n" -ForegroundColor Yellow
& "docker" $dockerArgs
if ($LASTEXITCODE -ne 0) { Write-Host "Server exited with error (code $LASTEXITCODE)." -ForegroundColor Red; pause; exit 1 }