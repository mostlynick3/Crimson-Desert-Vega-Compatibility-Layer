# skip_video_mp4.ps1
#
# DIAGNOSTIC, NOT A FIX.
#
# Stops Media Foundation from opening the game's MP4 intro by overriding the seven
# mfmp4srcsnk.dll COM classes for the *current user only*
# (HKCU\Software\Classes\CLSID). No admin, no game files touched, fully reversible.
#
# Effect: removes the D3D11 E_FAIL from the video path (the D3D12->D3D11
# shared-texture import that vkd3d cannot do on real Windows). The overrides are
# per-user and survive a reboot.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tools\skip_video_mp4.ps1
#   powershell -ExecutionPolicy Bypass -File tools\skip_video_mp4.ps1 -Restore

param(
    [switch]$Restore,
    [int]$TimeoutSeconds = 0
)

$ErrorActionPreference = 'Stop'

$clsids = @(
    '{271C3902-6095-4c45-A22F-20091816EE9E}', # MPEG4 Byte Stream Handler
    '{59899957-02f6-44ac-a369-7704e65a1364}', # MF MPEG4 Parser Factory
    '{620E38AE-D62C-486B-8339-3DF3C04D88C3}',
    '{A22C4FC7-6E91-4e1d-89E9-53B2667B72BA}',
    '{f81b1b56-7613-4ee4-bc05-1fab5de5c07e}',
    '{11275A82-5E5A-47fd-A01C-3683C12FB196}', # MF 3GP Sink Class Factory
    '{60F9F51E-4613-4b35-AE88-332542B567B8}'
)
$bogus = 'C:\__no_such_dir__\mfmp4srcsnk.dll'
$bin   = 'E:\Games\Crimson Desert\bin64'

function Remove-Overrides {
    foreach ($c in $clsids) {
        $key = "HKCU:\Software\Classes\CLSID\$c"
        if (Test-Path $key) {
            Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

if ($Restore) {
    Remove-Overrides
    Write-Host 'Per-user MP4 overrides removed.'
    return
}

$created = @()
$p = $null
try {
    foreach ($c in $clsids) {
        $key = "HKCU:\Software\Classes\CLSID\$c\InprocServer32"
        if (-not (Test-Path $key)) {
            New-Item -Path $key -Force | Out-Null
            $created += "HKCU:\Software\Classes\CLSID\$c"
        }
        Set-ItemProperty -Path $key -Name '(default)' -Value $bogus
        New-ItemProperty -Path $key -Name 'ThreadingModel' -Value 'Both' `
            -PropertyType String -Force | Out-Null
    }
    Write-Host "MP4 handlers disabled for this user ($($clsids.Count) CLSIDs)."

    $p = Start-Process -FilePath (Join-Path $bin 'CrimsonDesert.exe') `
        -WorkingDirectory $bin -PassThru
    Write-Host "CrimsonDesert.exe started (pid $($p.Id))."

    if ($TimeoutSeconds -gt 0) {
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
            Write-Host "Timed out after $TimeoutSeconds s; stopping the game."
            Get-Process CrimsonDesert -ErrorAction SilentlyContinue |
                Stop-Process -Force -ErrorAction SilentlyContinue
        }
    } else {
        Write-Host 'Waiting for the game to exit (Ctrl+C to stop)...'
        $p.WaitForExit()
    }
}
finally {
    foreach ($k in $created) {
        if (Test-Path $k) { Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue }
    }
    Write-Host 'Per-user MP4 overrides removed.'
}
