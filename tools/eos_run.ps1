# eos_run.ps1 - run the game with the media shim in EOS mode and watch the
# title/media sequence after the handler's BeginCreateObject is reached.
#
# Waits (up to -Minutes) for BeginCreateObject/EndCreateObject in mediashim.log;
# after EndCreateObject it captures the game window and keeps the game alive
# until it exits on its own or the time cap is reached.
#
# Usage:
#   powershell -File tools\eos_run.ps1
#   powershell -File tools\eos_run.ps1 -Minutes 27

param(
    [int]$Minutes = 27,
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$shimLog = Join-Path $repo 'mediashim\mediashim.log'
$bin = 'E:\Games\Crimson Desert\bin64'
$logDir = Join-Path $env:LOCALAPPDATA 'Pearl Abyss\log'

if (-not $OutDir) {
    $OutDir = Join-Path $repo ('captures\{0}-eos' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Archive the previous shim log, then let the run write a fresh one.
if (Test-Path $shimLog) {
    Copy-Item $shimLog (Join-Path $OutDir 'mediashim.prev.log') -Force
    Remove-Item $shimLog -Force
}

$launch = & (Join-Path $PSScriptRoot 'launch_game.ps1') -DismissMinutes ($Minutes + 5) -OutDir $OutDir
$start = Get-Date
"game pid $($launch.Pid), dismisser pid $($launch.DismisserPid), out $OutDir"

$deadline = $start.AddMinutes($Minutes)
$sawBegin = $false
$sawEnd = $false
$exited = $false
$watcher = $null
while ((Get-Date) -lt $deadline) {
    if (Test-Path $shimLog) {
        $txt = Get-Content $shimLog -Raw -ErrorAction SilentlyContinue
        if ($txt) {
            if ($txt -match 'BeginCreateObject') { $sawBegin = $true }
            if ($txt -match 'EndCreateObject') { $sawEnd = $true }
            if ($sawEnd -and -not $watcher) {
                $watcher = Start-Process powershell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass',
                    '-File', (Join-Path $PSScriptRoot 'capture_window.ps1'),
                    '-Count', '80', '-IntervalSeconds', '15', '-OutDir', (Join-Path $OutDir 'window') `
                    -WindowStyle Hidden -PassThru
                "window watcher started at $(Get-Date -Format HH:mm:ss)"
            }
        }
    }
    if (-not (Get-Process -Id $launch.Pid -ErrorAction SilentlyContinue)) { $exited = $true; break }
    Start-Sleep -Seconds 10
}

if ($watcher -and -not $watcher.HasExited) { cmd /c "taskkill /PID $($watcher.Id) /T /F >nul 2>&1" }

# Ask the game to close first: its engine logger is buffered and flushes on exit.
$hwnd = (Get-Process -Id $launch.Pid -ErrorAction SilentlyContinue).MainWindowHandle
if ($hwnd -and $hwnd -ne 0) {
    Add-Type -Namespace Win -Name U32 -MemberDefinition '[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr w, IntPtr l);' -ErrorAction SilentlyContinue
    [Win.U32]::PostMessage($hwnd, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
    'WM_CLOSE posted'
    for ($i = 0; $i -lt 30; $i++) {
        if (-not (Get-Process -Id $launch.Pid -ErrorAction SilentlyContinue)) { $exited = $true; break }
        Start-Sleep -Seconds 1
    }
}

cmd /c "taskkill /PID $($launch.Pid) /T /F >nul 2>&1"
cmd /c "taskkill /PID $($launch.DismisserPid) /T /F >nul 2>&1"

if (Test-Path $shimLog) { Copy-Item $shimLog (Join-Path $OutDir 'mediashim.log') -Force }
foreach ($f in 'dx12bridge.d3d12.log', 'dx12bridge.dxgi.log', 'vkd3d-capture2.log') {
    $p = Join-Path $bin $f
    if (Test-Path $p) { Copy-Item $p (Join-Path $OutDir $f) -Force }
}
# The engine logger buffers and flushes on exit: keep the newest engine log.
if ($exited -and (Test-Path $logDir)) {
    $latest = Get-ChildItem $logDir -Filter 'Launcher_*.log' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($latest) { Copy-Item $latest.FullName (Join-Path $OutDir 'engine.log') -Force; "engine log: $($latest.FullName)" }
}

"begin=$sawBegin end=$sawEnd exited=$exited elapsed=$([int]((Get-Date) - $start).TotalSeconds)s"
if (Test-Path $shimLog) { Get-Content $shimLog | Select-Object -Last 120 }
