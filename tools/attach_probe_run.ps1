# attach_probe_run.ps1 - launch the game, attach cdb after the load starts, break
# on MFMediaEngine!CMediaEngine::HandleAsyncLoadError and print the HRESULT
# argument plus the native stack.
#
# Usage:
#   powershell -File tools\attach_probe_run.ps1
#   powershell -File tools\attach_probe_run.ps1 -AttachAfterSeconds 120 -Minutes 27

param(
    [int]$Minutes = 27,
    [int]$AttachAfterSeconds = 120,
    [string]$CmdsFile = '',
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$cdb = 'C:\Users\Filip\Git\windbg-expanded\x64\amd64\cdb.exe'
$sym = 'C:\Users\Filip\Git\windbg-expanded\x64\amd64\sym'
$bin = 'E:\Games\Crimson Desert\bin64'

if (-not $OutDir) {
    $OutDir = Join-Path $repo ('captures\{0}-attach' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$launch = & (Join-Path $PSScriptRoot 'launch_game.ps1') -DismissMinutes ($Minutes + 5) -OutDir $OutDir
$start = Get-Date
"game pid $($launch.Pid), dismisser pid $($launch.DismisserPid), out $OutDir"
Start-Sleep -Seconds $AttachAfterSeconds

$cmds = Join-Path $OutDir 'cdb_cmds.txt'
if ($CmdsFile) {
    Copy-Item $CmdsFile $cmds -Force
} else {
@'
bp MFMediaEngine!CMediaEngine::HandleAsyncLoadError "r rdx; qd"
g
'@ | Set-Content $cmds -Encoding ASCII
}

$cdbOut = Join-Path $OutDir 'cdb.txt'
$proc = Start-Process -FilePath $cdb -ArgumentList '-y', $sym, '-p', $launch.Pid, '-cf', $cmds `
    -RedirectStandardOutput $cdbOut -RedirectStandardError ($cdbOut + '.err') -PassThru -WindowStyle Hidden
"cdb pid $($proc.Id) attached at $(Get-Date -Format HH:mm:ss)"

$deadline = $start.AddMinutes($Minutes)
while (-not $proc.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 5 }
if (-not $proc.HasExited) { cmd /c "taskkill /PID $($proc.Id) /T /F >nul 2>&1" }
cmd /c "taskkill /PID $($launch.Pid) /T /F >nul 2>&1"
cmd /c "taskkill /PID $($launch.DismisserPid) /T /F >nul 2>&1"

"elapsed=$([int]((Get-Date) - $start).TotalSeconds)s"
if (Test-Path $cdbOut) { Get-Content $cdbOut | Select-Object -Last 70 }
