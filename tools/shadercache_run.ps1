# shadercache_run.ps1 - run the game with a stable AMDVLK pipeline archive.
#
# Why: AMDVLK names its PAL archive from a hash of the exe plus the platform key,
# so every launch can get a new archive. AMD_VK_PIPELINE_CACHE_FILENAME pins the
# name so compiled pipelines are reused, and AMD_VK_PIPELINE_CACHE_PATH keeps it
# out of the shared %LOCALAPPDATA% cache where other Vulkan processes (our
# probes) could lock it.
#
# Also sets AMD_CONFIG_DIR for amdVulkanSettings.cfg, where AMDVLK reads
# ShaderCacheMode (0 disable, 1 runtime only [default], 2 on disk,
# 3 force internal on disk).
#
# Usage:
#   powershell -File tools\shadercache_run.ps1 -Minutes 27

param(
    [int]$Minutes = 27,
    [string]$OutDir = '',
    [string]$CacheName = 'CrimsonVega'   # the driver appends ".parc" itself
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$settings = Join-Path $repo 'driver-settings'
$cacheDir = Join-Path $settings 'GameVkCache'
New-Item -ItemType Directory -Force $settings, $cacheDir | Out-Null
if (-not (Test-Path (Join-Path $settings 'amdVulkanSettings.cfg'))) {
    Set-Content -Path (Join-Path $settings 'amdVulkanSettings.cfg') -Value 'ShaderCacheMode,2' -Encoding ASCII
}

$env:AMD_CONFIG_DIR = $settings
$env:AMD_SHADER_DISK_CACHE_PATH = $cacheDir
$env:AMD_VK_PIPELINE_CACHE_PATH = $cacheDir
$env:AMD_VK_PIPELINE_CACHE_FILENAME = $CacheName
$env:AMD_VK_ENABLE_INTERNAL_PIPELINECACHING_TO_DISK = '1'
$env:AMD_VK_USE_PIPELINE_CACHE = '1'
$env:MEDIASHIM_MODE = 'wav'

"cache dir : $cacheDir"
"cache name: $CacheName"
Get-ChildItem $cacheDir -ErrorAction SilentlyContinue | Select-Object Name, Length, LastWriteTime | Format-Table -AutoSize | Out-String -Width 160

& (Join-Path $PSScriptRoot 'eos_run.ps1') -Minutes $Minutes -OutDir $OutDir
