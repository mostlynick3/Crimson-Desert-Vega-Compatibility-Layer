param(
  [string]$Path = '',
  [Alias('Pid')][int]$ProcessId = 0,
  [int]$Tail = 40,
  [switch]$All,
  [string]$SaveUtf8 = ''
)

# Read a Crimson Desert engine log safely.
#
# The engine writes UTF-8, but two things make it awkward: the running game holds
# the file open, so [IO.File]::ReadAllBytes() throws - open with FileShare.ReadWrite;
# and the console encoding mangles Korean, while decoding as CP949 (the obvious
# guess) produces mojibake. Read as UTF-8.
#
# Usage:
#   powershell -File tools\read_engine_log.ps1                 # newest log, last 40 lines
#   powershell -File tools\read_engine_log.ps1 -All            # whole log
#   powershell -File tools\read_engine_log.ps1 -Pid 1440       # match the running pid
#   powershell -File tools\read_engine_log.ps1 -SaveUtf8 C:\tmp\log.txt
#
# Milestones to look for, in order:
#   [데이터] (12/12): 로드가 완료되었습니다.   all data loaded
#   현재 언어 타입 변경 (15->1)               language switched to English
#   RunThread[..] begin.                      the run thread starts
# Nothing after RunThread begin means the engine has gone silent.

$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:LOCALAPPDATA 'Pearl Abyss\log'

if ($Path -eq '') {
  if ($ProcessId -ne 0) {
    $cand = Get-ChildItem $dir -Filter "Launcher_*_$ProcessId.log" -File -ErrorAction SilentlyContinue
    if (-not $cand) { throw "no Launcher_*_$ProcessId.log in $dir" }
    $Path = ($cand | Sort-Object LastWriteTime -Descending)[0].FullName
  } else {
    $cand = Get-ChildItem $dir -Filter 'Launcher_*.log' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending
    if (-not $cand) { throw "no Launcher_*.log in $dir" }
    $Path = $cand[0].FullName
  }
}
if (-not (Test-Path $Path)) { throw "log not found: $Path" }

$fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
try {
  $sr = New-Object System.IO.StreamReader($fs, [System.Text.UTF8Encoding]::new($false))
  $text = $sr.ReadToEnd()
  $sr.Close()
} finally {
  $fs.Close()
}

if ($SaveUtf8 -ne '') {
  [System.IO.File]::WriteAllText($SaveUtf8, $text, [System.Text.UTF8Encoding]::new($false))
}

$lines = $text -split "`r?`n"
"file: $Path"
"lines: $($lines.Count)"
if ($All) { $lines } else { $lines | Select-Object -Last $Tail }
