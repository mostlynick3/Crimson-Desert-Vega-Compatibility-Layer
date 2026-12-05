param(
  [string]$Target = 'E:\Games\Crimson Desert\bin64\CrimsonDesert.exe',
  [string]$Backup = 'C:\Users\Filip\Git\Crimson-Desert-Vega-Compat\backups\CrimsonDesert.exe.original',
  [switch]$Apply
)
$sites = @(
  @{ Offset = 0xDDB58A7; Before = 'FF 15 13 E9 63 08' },
  @{ Offset = 0x166A1839; Before = 'FF 15 81 01 D5 FF' }
)
$after  = [byte[]](0xB8,0x01,0x00,0x00,0x00,0x90)  # mov eax,1; nop

$hashT = (Get-FileHash -Algorithm SHA256 $Target).Hash.ToLower()
$hashB = (Get-FileHash -Algorithm SHA256 $Backup).Hash.ToLower()
Write-Output ("target hash: " + $hashT)
Write-Output ("backup hash: " + $hashB)
if ($hashT -ne $hashB) { Write-Output "ABORT: target differs from backup"; exit 1 }

$fs = [IO.File]::Open($Target, 'Open', 'ReadWrite', 'None')
try {
  foreach ($site in $sites) {
    $o = $site.Offset
    $fs.Position = [int64]$o
    $buf = New-Object byte[] 6
    $fs.Read($buf,0,6) | Out-Null
    $cur = ($buf | ForEach-Object { $_.ToString('X2') }) -join ' '
    Write-Output ("offset 0x{0:X}: current {1} expected {2}" -f $o, $cur, $site.Before)
    if ($Apply) {
      if ($cur -eq $site.Before) {
        $fs.Position = [int64]$o
        $fs.Write($after,0,6)
        $fs.Flush()
        Write-Output ("  PATCHED to " + (($after | ForEach-Object {$_.ToString('X2')}) -join ' '))
      } else { Write-Output "  SKIPPED: unexpected bytes" }
    }
  }
} finally { $fs.Close() }
Write-Output ("new hash: " + (Get-FileHash -Algorithm SHA256 $Target).Hash.ToLower())
