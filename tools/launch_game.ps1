# launch_game.ps1 - start Crimson Desert and monitor for the driver popup.
#
# Every launch must be accompanied by the modal-dialog dismisser: the engine
# raises a "#32770 Message" dialog ("Driver update recommended...") a few
# seconds in and stalls until someone clicks OK. This launches the game
# detached and runs tools\dismiss_dialogs.ps1 hidden for the same lifetime.
#
# Usage:
#   $r = powershell -File tools\launch_game.ps1 -DismissMinutes 10
#   $r.Pid                      # game process id
#   powershell -File tools\launch_game.ps1 -DismissMinutes 10 -WaitSeconds 600
#
# -WaitSeconds waits for the game (0 = return immediately after launching).
# Returns an object: Pid, DismisserPid, DialogLog.

param(
    [int]$DismissMinutes = 10,
    [int]$WaitSeconds = 0,
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$bin  = 'E:\Games\Crimson Desert\bin64'
$exe  = Join-Path $bin 'CrimsonDesert.exe'

if (Get-Process CrimsonDesert -ErrorAction SilentlyContinue) { throw 'CrimsonDesert already running' }

if (-not $OutDir) {
    $OutDir = Join-Path $repo ('captures\{0}-launch' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$dialogLog = Join-Path $OutDir 'dialogs.txt'

$dismisser = Start-Process powershell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', (Join-Path $PSScriptRoot 'dismiss_dialogs.ps1'),
    '-Minutes', $DismissMinutes, '-Interval', '2', '-Log', $dialogLog `
    -WindowStyle Hidden -PassThru

$game = Start-Process -FilePath $exe -WorkingDirectory $bin -PassThru
# AboveNormal for play: shader-compile workers live in this process and every
# pipeline compile blocks the render thread; BelowNormal made the stalls longer.
try { $game.PriorityClass = 'AboveNormal' } catch {}

if ($WaitSeconds -gt 0) {
    [void]$game.WaitForExit($WaitSeconds * 1000)
    if (-not $game.HasExited) { taskkill /PID $game.Id /T /F | Out-Null }
    if ($dismisser -and -not $dismisser.HasExited) { taskkill /PID $dismisser.Id /T /F | Out-Null }
}

[pscustomobject]@{
    Pid          = $game.Id
    DismisserPid = $dismisser.Id
    DialogLog    = $dialogLog
}
