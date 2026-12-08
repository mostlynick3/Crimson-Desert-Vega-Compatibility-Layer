# clsid_name.ps1 - name one or more COM class IDs from the local registry.
#
# The COM trace (cdb breakpoints on ole32!CoCreateInstance) logs raw GUID bytes;
# this turns them back into names:
#
#   powershell -File tools\clsid_name.ps1 -Clsid "{271C3902-6095-4c45-A22F-20091816EE9E}"
#   powershell -File tools\clsid_name.ps1 -Clsid a,b,c        # comma-separated
#   ... -FromDump <file>   # parse "db rcx L 10" lines out of a cdb log
#
# A GUID dump is the 16 bytes in memory order: Data1/Data2/Data3 little-endian,
# Data4 big-endian.

param(
    [string[]]$Clsid = @(),
    [string]$FromDump = ''
)

$ErrorActionPreference = 'Stop'

function Name-Of([string]$c) {
    $c = $c.Trim().TrimEnd('}').TrimStart('{').ToUpperInvariant()
    $guid = "{$c}"
    $key = "HKLM:\SOFTWARE\Classes\CLSID\$guid"
    if (-not (Test-Path $key)) { $key = "HKCU:\Software\Classes\CLSID\$guid" }
    if (-not (Test-Path $key)) { return "$guid  (not registered)" }
    $name = (Get-ItemProperty $key -ErrorAction SilentlyContinue).'(default)'
    $inproc = (Get-ItemProperty "$key\InprocServer32" -ErrorAction SilentlyContinue).'(default)'
    $out = "$guid  '$name'"
    if ($inproc) { $out += "  [$inproc]" }
    return $out
}

function Convert-DumpLine([string]$hex) {
    # hex like: "c2 39 1c 27 95 60 45 4c a3 69 03 3d f3 c0 4d 88"
    $b = $hex -split '\s+' | Where-Object { $_ -match '^[0-9a-fA-F]{2}$' } | ForEach-Object { [Convert]::ToByte($_, 16) }
    if ($b.Count -lt 16) { return $null }
    $d1 = [BitConverter]::ToUInt32($b, 0)
    $d2 = [BitConverter]::ToUInt16($b, 4)
    $d3 = [BitConverter]::ToUInt16($b, 6)
    $d4 = ($b[8..15] | ForEach-Object { $_.ToString('x2') }) -join ''
    return '{0:x8}-{1:x4}-{2:x4}-{3}-{4}' -f $d1, $d2, $d3, $d4.Substring(0, 4), $d4.Substring(4)
}

foreach ($c in $Clsid) {
    foreach ($one in ($c -split ',')) {
        if ($one.Trim()) { Name-Of $one }
    }
}

if ($FromDump) {
    "=== GUIDs in $FromDump ==="
    $lines = @(Get-Content $FromDump)
    for ($i = 0; $i -lt $lines.Count; $i++) {
        # cdb db output: "00000000`013ff0c8  95 03 de bc 2f e5 7c 46-8e 3d c4 57 92 91 69 2e  ...."
        if ($lines[$i] -match '^[0-9a-f`]+\s+((?:[0-9a-f]{2}[ -]?){16})') {
            $g = Convert-DumpLine $Matches[1]
            if ($g) { Name-Of $g }
        }
    }
}
