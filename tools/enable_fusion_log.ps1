# enable_fusion_log.ps1 - turn the CLR assembly-bind log on or off for this user.
#
# If MediaShim.dll fails to load inside the game process, the fusion log says
# which bind failed and why. Settings live in HKCU; -Disable removes them.
#
# Usage:
#   powershell -File tools\enable_fusion_log.ps1            # enable, log to %TEMP%\Fusion
#   powershell -File tools\enable_fusion_log.ps1 -Read     # list the produced logs
#   powershell -File tools\enable_fusion_log.ps1 -Disable   # remove the settings

param(
    [switch]$Disable,
    [switch]$Read,
    [string]$LogPath = ''
)

$ErrorActionPreference = 'Stop'
$key = 'HKCU:\Software\Microsoft\Fusion'

if ($Disable) {
    Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'fusion logging disabled (HKCU\Software\Microsoft\Fusion removed)'
    return
}

if ($Read) {
    $dir = if ($LogPath) { $LogPath } else { Join-Path $env:TEMP 'Fusion' }
    if (-not (Test-Path $dir)) { Write-Host "no fusion logs in $dir"; return }
    Get-ChildItem $dir -Recurse -File | Sort-Object LastWriteTime -Descending | Select-Object -First 10 FullName, Length, LastWriteTime | Format-Table -AutoSize
    return
}

if (-not $LogPath) { $LogPath = Join-Path $env:TEMP 'Fusion' }
New-Item -ItemType Directory -Force -Path $LogPath | Out-Null
New-Item -Path $key -Force | Out-Null
Set-ItemProperty -Path $key -Name 'EnableLog'         -Value 1 -Type DWord
Set-ItemProperty -Path $key -Name 'ForceLog'          -Value 1 -Type DWord
Set-ItemProperty -Path $key -Name 'LogFailures'       -Value 1 -Type DWord
Set-ItemProperty -Path $key -Name 'LogResourceBinds'  -Value 1 -Type DWord
Set-ItemProperty -Path $key -Name 'LogPath'           -Value ($LogPath + '\') -Type String
Write-Host "fusion logging enabled -> $LogPath"
