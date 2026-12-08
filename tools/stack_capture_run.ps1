# stack_capture_run.ps1 - one run that captures the native caller stack at
# the media shim's GetItem entry.
#
# The shim logs a raw stack scan and, with MEDIASHIM_HOLD set, blocks inside
# GetItem long enough for this script to write a minidump - the dump holds the
# exact native thread stack.
#
# Usage:
#   powershell -File tools\stack_capture_run.ps1
#   powershell -File tools\stack_capture_run.ps1 -Minutes 27 -HoldSeconds 60

param(
    [int]$Minutes = 27,
    [int]$HoldSeconds = 60,
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$shimLog = Join-Path $repo 'mediashim\mediashim.log'
$bin = 'E:\Games\Crimson Desert\bin64'

if (-not $OutDir) {
    $OutDir = Join-Path $repo ('captures\{0}-stackcap' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Archive the previous shim log, then let the run write a fresh one.
if (Test-Path $shimLog) {
    Copy-Item $shimLog (Join-Path $OutDir 'mediashim.prev.log') -Force
    Remove-Item $shimLog -Force
}

# The game inherits this; GetItem sleeps for it and we dump during the sleep.
$env:MEDIASHIM_HOLD = "$HoldSeconds"
try {
    $launch = & (Join-Path $PSScriptRoot 'launch_game.ps1') -DismissMinutes ($Minutes + 5) -OutDir $OutDir
} finally {
    Remove-Item Env:MEDIASHIM_HOLD -ErrorAction SilentlyContinue
}
$start = Get-Date
"game pid $($launch.Pid), dismisser pid $($launch.DismisserPid), out $OutDir"

$deadline = $start.AddMinutes($Minutes)
$sawHandler = $false
$sawHold = $false
$dump = Join-Path $OutDir 'getitem.dmp'
while ((Get-Date) -lt $deadline) {
    if (Test-Path $shimLog) {
        $txt = Get-Content $shimLog -Raw -ErrorAction SilentlyContinue
        if ($txt) {
            if ($txt -match 'Mp4Handler created') { $sawHandler = $true }
            if ($txt -match 'HOLDING') {
                $sawHold = $true
                # GetItem is blocked in Sleep right now: dump the exact stack.
                & (Join-Path $PSScriptRoot 'minidump.ps1') -ProcessId $launch.Pid -Path $dump -Kind stack
                break
            }
        }
    }
    if (-not (Get-Process -Id $launch.Pid -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Seconds 5
}

Start-Sleep -Seconds 2
taskkill /PID $launch.Pid /T /F 2>$null | Out-Null
taskkill /PID $launch.DismisserPid /T /F 2>$null | Out-Null

if (Test-Path $shimLog) { Copy-Item $shimLog (Join-Path $OutDir 'mediashim.log') -Force }
foreach ($f in 'dx12bridge.d3d12.log', 'dx12bridge.dxgi.log', 'vkd3d-capture2.log') {
    $p = Join-Path $bin $f
    if (Test-Path $p) { Copy-Item $p (Join-Path $OutDir $f) -Force }
}

"handler=$sawHandler hold=$sawHold dump=$(if (Test-Path $dump) { $dump } else { 'none' }) elapsed=$([int]((Get-Date) - $start).TotalSeconds)s"
if (Test-Path $shimLog) { Get-Content $shimLog | Select-Object -Last 150 }
