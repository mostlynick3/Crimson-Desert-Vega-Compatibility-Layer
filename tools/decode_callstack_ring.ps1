# decode_callstack_ring.ps1 - decode the CallStackContext ring dumped by cdb.
#
# The Media Engine keeps a ring of (function-name string, line) records per
# thread (see tools\attach_probe_run.ps1). The probe prints it with `dps`; this
# resolves each string pointer against MFMediaEngine.dll and prints the records
# oldest to newest.
#
# Usage:
#   powershell -File tools\decode_callstack_ring.ps1 -CdbOut captures\...\cdb.txt

param(
    [Parameter(Mandatory=$true)][string]$CdbOut,
    [string]$Dll = 'C:\Windows\System32\MFMediaEngine.dll'
)

$lines = Get-Content $CdbOut

# Module base from any ModLoad line for MFMediaEngine.
$base = $null
foreach ($line in $lines) {
    if ($line -match 'ModLoad:\s+([0-9a-fA-F`]+)\s+[0-9a-fA-F`]+\s+.*MFMediaEngine\.dll') {
        $base = [Convert]::ToUInt64(($matches[1] -replace '`', ''), 16)
    }
}
if ($base -eq $null) { throw 'MFMediaEngine base not found in the cdb output' }

# PE section map of the DLL on disk: RVA -> file offset.
$b = [IO.File]::ReadAllBytes($Dll)
$pe = [BitConverter]::ToInt32($b, 0x3C)
$nsec = [BitConverter]::ToUInt16($b, $pe + 6)
$sizeOpt = [BitConverter]::ToUInt16($b, $pe + 20)
$sec = $pe + 24 + $sizeOpt
$sections = @()
for ($i = 0; $i -lt $nsec; $i++) {
    $s = $sec + $i * 40
    $sections += [pscustomobject]@{
        VA = [BitConverter]::ToUInt32($b, $s + 12)
        VS = [BitConverter]::ToUInt32($b, $s + 8)
        RP = [BitConverter]::ToUInt32($b, $s + 20)
    }
}
function RvaToOff([uint64]$rva) {
    foreach ($s in $sections) { if ($rva -ge $s.VA -and $rva -lt $s.VA + $s.VS) { return [int]($s.RP + ($rva - $s.VA)) } }
    return -1
}
function ReadAnsi([uint64]$addr) {
    $off = RvaToOff ($addr - $base)
    if ($off -lt 0) { return $null }
    $e = $off
    while ($e -lt $b.Length -and $b[$e] -ne 0) { $e++ }
    return [Text.Encoding]::ASCII.GetString($b, $off, $e - $off)
}

# Records: qword string pointer, qword (low dword = line).
$indexLine = $lines | Where-Object { $_ -match '^\s*[0-9a-fA-F]{16}\s+[0-9a-fA-F]{8}\s+[0-9a-fA-F]{8}\s+[0-9a-fA-F]{8}' } | Select-Object -First 1
$index = $cap = $lastHr = $null
if ($indexLine) {
    $t = ($indexLine.Trim() -split '\s+')
    $index = [uint32]$t[1]; $cap = [uint32]$t[2]; $lastHr = [uint32]$t[3]
    "ring index=$index capacity=$cap lastHr=0x$($lastHr.ToString('X8'))"
}

$vals = @()
$inRing = $false
foreach ($line in $lines) {
    if ($line -match '^\s*[0-9a-fA-F]{16}\s+[0-9a-fA-F]{16}') {
        if ($line -match 'MFMediaEngine!') { $inRing = $true }
        if ($inRing) { $vals += [Convert]::ToUInt64((($line.Trim() -split '\s+')[1] -replace '`', ''), 16) }
    }
}
"ring qwords: $($vals.Count)"
$n = [Math]::Min($(if ($cap) { $cap } else { [int]($vals.Count / 2) }), [int]($vals.Count / 2))
if ($index -ne $null -and $index -lt $n) {
    # Print oldest -> newest starting at index (ring wraps).
    for ($k = 0; $k -lt $n; $k++) {
        $i = ($index + $k) % $n
        $sp = $vals[$i * 2]
        $ln = $vals[$i * 2 + 1] -band 0xFFFFFFFF
        if ($sp -eq 0) { continue }
        $str = ReadAnsi $sp
        if ($str) { "{0,3}: line {1,5}  {2}" -f $i, $ln, $str }
    }
} else {
    for ($i = 0; $i -lt $n; $i++) {
        $sp = $vals[$i * 2]; $ln = $vals[$i * 2 + 1] -band 0xFFFFFFFF
        if ($sp -eq 0) { continue }
        $str = ReadAnsi $sp
        if ($str) { "{0,3}: line {1,5}  {2}" -f $i, $ln, $str }
    }
}
