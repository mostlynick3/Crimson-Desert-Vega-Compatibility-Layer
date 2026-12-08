# video_decoder_ab.ps1
#
# DIAGNOSTIC, NOT A FIX.
#
# Tests a third configuration: leave the MP4 source handler alone but override
# the *video decoder* MFTs per-user, so the media pipeline gets a source and then
# fails (or falls back to software decode) at the decoder stage instead of
# reaching the D3D12->D3D11 shared-texture import that vkd3d cannot do on real
# Windows. If the game handles that failure by skipping the video, the title
# screen may finally appear.
#
# Modes (-Block):
#   AMD    only AMD's hardware decoder MFTs (forces MF to pick another decoder)
#   ALL    every registered video decoder MFT found (decode setup must fail)
#   Restore  remove the per-user overrides again
#
# The overrides are per-user (HKCU\Software\Classes\CLSID) and fully reversible.
# The tool always restores them when it launched the game itself.
#
# Usage:
#   powershell -File tools\video_decoder_ab.ps1 -Block AMD -WaitSeconds 780
#   powershell -File tools\video_decoder_ab.ps1 -Block ALL -WaitSeconds 780
#   powershell -File tools\video_decoder_ab.ps1 -Block Restore

param(
    [ValidateSet('AMD', 'ALL', 'Restore')][string]$Block = 'AMD',
    [int]$WaitSeconds = 780,
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'

# Decoder MFT CLSIDs (from HKLM\SOFTWARE\Classes\MediaFoundation\Transforms).
$amd = @(
    '{17796aeb-0f66-4663-b8fb-99cbee0224ce}', # AMD D3D11 Hardware MFT Playback Decoder
    '{687cbc51-25da-4ffc-a678-1e64943285a7}'  # AMD MFT MJPEG Decoder
)
$all = @(
    '{62CE7E72-4C71-4D20-B15D-452831A87D9D}', # Microsoft H264 Video Decoder MFT
    '{2D709E52-123F-49b5-9CBC-9AF5CDE28FB9}', # Microsoft MPEG Video Decoder MFT
    '{212690FB-83E5-4526-8FD7-74478B7939CD}',
    '{10FEF81C-0DAA-4af0-B714-1F1689C08C8C}',
    '{05A47EBB-8BF0-4CBF-AD2F-3B71D75866F5}',
    '{5686a0d9-fe39-409f-9dff-3fdbc849f9f5}', # Mpeg4s Decoder MFT
    '{f371728a-6052-4d47-827c-d039335dfe0a}'  # Mpeg4 Decoder MFT
) + $amd

$bogus = 'C:\__no_such_dir__\no_decoder.dll'

function Remove-Overrides([string[]]$clsids) {
    foreach ($c in $clsids) {
        $key = "HKCU:\Software\Classes\CLSID\$c"
        if (Test-Path $key) { Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Add-Overrides([string[]]$clsids) {
    foreach ($c in $clsids) {
        $key = "HKCU:\Software\Classes\CLSID\$c\InprocServer32"
        New-Item -Path $key -Force | Out-Null
        Set-ItemProperty -Path $key -Name '(default)' -Value $bogus
        New-ItemProperty -Path $key -Name 'ThreadingModel' -Value 'Both' -PropertyType String -Force | Out-Null
    }
}

if ($Block -eq 'Restore') {
    Remove-Overrides $amd
    Remove-Overrides $all
    Write-Host 'Video decoder overrides removed.'
    return
}

$bin = 'E:\Games\Crimson Desert\bin64'
$exe = Join-Path $bin 'CrimsonDesert.exe'
if (Get-Process CrimsonDesert -ErrorAction SilentlyContinue) { throw 'CrimsonDesert already running' }
if (-not $OutDir) { $OutDir = Join-Path (Split-Path -Parent $PSScriptRoot) ('captures\{0}-vdec-{1}' -f (Get-Date -Format 'yyyy-MM-dd-HHmm'), $Block) }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$clsids = if ($Block -eq 'AMD') { $amd } else { $all }
$p = $null
try {
    Add-Overrides $clsids
    Write-Host "blocked $($clsids.Count) decoder CLSID(s) ($Block)"
    $p = Start-Process -FilePath $exe -WorkingDirectory $bin -PassThru
    Write-Host "pid=$($p.Id) launched; watching $WaitSeconds s"
    Start-Sleep -Seconds 60
    # dismiss the driver-recommendation dialog if it appears (long-running helper)
    $dism = Start-Process powershell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'dismiss_dialogs.ps1'), '-Minutes', '20', '-Interval', '5', '-Log', (Join-Path $OutDir 'dialogs.txt') -WindowStyle Hidden -PassThru
    $elapsed = 60
    while ($elapsed -lt $WaitSeconds) {
        if ($p.HasExited) { break }
        Start-Sleep -Seconds 120; $elapsed += 120
        if ($p.HasExited) { break }
        powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'capture_window.ps1') -OutDir $OutDir -Count 1 | Out-Host
    }
    if ($p.HasExited) { Write-Host "process exited, code=$($p.ExitCode)" }
} finally {
    if ($dism -and -not $dism.HasExited) { taskkill /PID $dism.Id /T /F | Out-Null }
    if ($p -and -not $p.HasExited) { taskkill /PID $p.Id /T /F | Out-Null; Write-Host 'killed' }
    Start-Sleep -Seconds 1
    Remove-Overrides $clsids
    Write-Host 'decoder overrides restored'
}
