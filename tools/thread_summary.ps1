# thread_summary.ps1 - compress a cdb `~*kb` dump into one line per thread.
#
# A 67-thread `~*kb` dump is ~1 MB of noise; the useful question is which threads
# are busy and which subsystems are on their stacks. This prints one row per
# thread with CPU time (when !runaway output is present), the first
# CrimsonDesert/system frames, and flags for vkd3d/amdvlk (render),
# d3d11/atidxx64 (the media device) and mf* (video).
#
# Usage: powershell -File thread_summary.ps1 -File <cdb dump> [-Top 6]

param(
  [Parameter(Mandatory = $true)][string]$File,
  [int]$Top = 5
)

$lines = Get-Content $File

# thread headers: "  12  Id: 3244.1c80 Suspend: 1 Teb: ... Unfrozen "name""
$hdrs = @()
for ($i = 0; $i -lt $lines.Count; $i++) {
  if ($lines[$i] -match '^\s*(\d+)\s+Id:\s+(\S+)') {
    $num = [int]$Matches[1]; $id = $Matches[2]
    $name = ''
    if ($lines[$i] -match '"([^"]+)"') { $name = $Matches[1] }
    $hdrs += [pscustomobject]@{ Idx = $i; Num = $num; Id = $id; Name = $name }
  }
}

# optional !runaway CPU times, keyed by tid hex
$cpu = @{}
foreach ($l in $lines) {
  if ($l -match '^\s+(\d+):([0-9a-f]+)\s+0 days (\d+):(\d+):(\d+)\.(\d+)') {
    $t = [int]$Matches[3] * 3600 + [int]$Matches[4] * 60 + [int]$Matches[5]
    $cpu[$Matches[2]] = $t
  }
}

function Short($frame) {
  $f = $frame.Trim()
  $f = $f -replace '^[0-9a-f]{8}`[0-9a-f]{8}\s+:\s+.*:\s+', ''
  return $f
}

"threads: $($hdrs.Count)"
"{0,4} {1,-10} {2,6} {3,-22} {4}" -f '#', 'tid', 'cpu_s', 'name', 'top frames'
foreach ($h in $hdrs) {
  $end = if ($h.Idx + 1) { ($hdrs | Where-Object { $_.Idx -gt $h.Idx } | Select-Object -First 1).Idx } else { $lines.Count }
  if (-not $end) { $end = $lines.Count }
  $frames = @()
  for ($j = $h.Idx + 1; $j -lt $end; $j++) {
    if ($lines[$j] -match '^RetAddr\s+:\s+Args to Child') { continue }
    $s = Short $lines[$j]
    if ($s.Length -gt 0 -and $s -notmatch '^RetAddr') { $frames += $s }
  }
  $tidHex = ($h.Id -split '\.')[-1]
  $c = if ($cpu.ContainsKey($tidHex)) { $cpu[$tidHex] } else { '' }
  $flags = @()
  if ($frames -match 'amdvlk') { $flags += 'amdvlk' }
  if ($frames -match 'vkd3d') { $flags += 'vkd3d' }
  if ($frames -match 'atidxx64|d3d11') { $flags += 'D3D11' }
  if ($frames -match '(?i)mfplat|mfmediaengine|mfreadwrite|mfsrcsnk|mfnet') { $flags += 'MF' }
  $shown = ($frames | Select-Object -First $Top) -join ' <- '
  if ($flags.Count) { $shown = "[$($flags -join ',')] " + $shown }
  "{0,4} {1,-10} {2,6} {3,-22} {4}" -f $h.Num, $h.Id, $c, $h.Name, $shown
}
