# driver_cache_run.ps1 - test whether an alternative AMDVLK ICD can serialize
# the pipeline cache (the current driver faults in vkGetPipelineCacheData).
#
# Selects the ICD for the game process only, enables the shim's
# PersistentPipelineCache, launches through launch_game.ps1, and stops once the
# cache file is written or the time cap is hit. The ini is restored unless -KeepIni.
#
# Usage:
#   powershell -File tools\driver_cache_run.ps1 -IcdJson <amd-vulkan64.json>
#   powershell -File tools\driver_cache_run.ps1 -IcdJson ... -Minutes 20

param(
    [string]$IcdJson = '',
    [int]$Minutes = 20,
    [switch]$KeepIni,
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$bin = 'E:\Games\Crimson Desert\bin64'
$ini = Join-Path $bin 'dx12bridge.ini'
$cache = Join-Path $bin 'vega-pipeline.cache'
$d3d12log = Join-Path $bin 'dx12bridge.d3d12.log'

if (-not $OutDir) { $OutDir = Join-Path $repo ('captures\{0}-drvcache' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss')) }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Keep the original ini and cache state for the restore.
Copy-Item $ini (Join-Path $OutDir 'dx12bridge.ini.before') -Force
if (Test-Path $cache) { Move-Item $cache (Join-Path $OutDir 'vega-pipeline.cache.before') -Force }

(Get-Content $ini -Raw) -replace '(?m)^PersistentPipelineCache=0\s*$', 'PersistentPipelineCache=1' | Set-Content $ini -Encoding ASCII

if ($IcdJson) {
    if (-not (Test-Path $IcdJson)) { throw "ICD json not found: $IcdJson" }
    $env:VK_ICD_FILENAMES = $IcdJson
    $env:VK_DRIVER_FILES = $IcdJson
}
try {
    $launch = & (Join-Path $PSScriptRoot 'launch_game.ps1') -DismissMinutes ($Minutes + 5) -OutDir $OutDir
} finally {
    Remove-Item Env:VK_ICD_FILENAMES, Env:VK_DRIVER_FILES -ErrorAction SilentlyContinue
}

$start = Get-Date
"game pid $($launch.Pid) icd='$IcdJson' out $OutDir"
Start-Sleep -Seconds 30

$mod = Get-Process -Id $launch.Pid -ErrorAction SilentlyContinue |
    ForEach-Object { $_.Modules } | Where-Object { $_.ModuleName -like 'amdvlk*' } | Select-Object -First 1
"amdvlk loaded from: $(if ($mod) { $mod.FileName } else { '<not loaded yet>' })"

$deadline = $start.AddMinutes($Minutes)
$cacheWritten = $false
$lastLogLen = 0
while ((Get-Date) -lt $deadline) {
    if (-not (Get-Process -Id $launch.Pid -ErrorAction SilentlyContinue)) { "game exited"; break }
    if (Test-Path $cache) {
        $sz = (Get-Item $cache).Length
        if ($sz -gt 1MB) { $cacheWritten = $true; "pipeline cache written: $sz bytes"; break }
    }
    Start-Sleep -Seconds 10
}

cmd /c "taskkill /PID $($launch.Pid) /T /F >nul 2>&1"
cmd /c "taskkill /PID $($launch.DismisserPid) /T /F >nul 2>&1"

# Collect evidence before restoring.
if (Test-Path $d3d12log) {
    Copy-Item $d3d12log (Join-Path $OutDir 'dx12bridge.d3d12.log') -Force
    $psolines = Select-String -Path $d3d12log -Pattern 'psocache' | ForEach-Object { $_.Line }
    '--- psocache log lines ---'
    $psolines | Select-Object -First 40
}
if (Test-Path $cache) {
    Copy-Item $cache (Join-Path $OutDir 'vega-pipeline.cache') -Force
    "cache file kept: $((Get-Item $cache).Length) bytes"
}

if (-not $KeepIni) {
    Copy-Item (Join-Path $OutDir 'dx12bridge.ini.before') $ini -Force
    if (Test-Path (Join-Path $OutDir 'vega-pipeline.cache.before')) {
        Move-Item (Join-Path $OutDir 'vega-pipeline.cache.before') $cache -Force
    } else {
        Remove-Item $cache -Force -ErrorAction SilentlyContinue
    }
    'ini and cache state restored'
}
"cacheWritten=$cacheWritten elapsed=$([int]((Get-Date) - $start).TotalSeconds)s"
