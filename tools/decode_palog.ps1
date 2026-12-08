# decode_palog.ps1 - decode a Pearl Abyss engine log.
#
# The logger mixes encodings: ASCII/control bytes stay one byte each, while any
# character above U+007F is emitted as a big-endian UTF-16 code unit. Reading the
# file as UTF-8, CP949 or UTF-16LE mangles it; "현재 언어 타입 변경 (15->1)" shows up as
#     28 ... D6 04 C7 AC 20 C5 B8 C5 B4 ...
#
# Usage:
#   powershell -File decode_palog.ps1 -Path <log> [-Out <txt>]
#   powershell -File decode_palog.ps1 -Path <log> -Encoded     # show what was detected

param(
    [Parameter(Mandatory=$true)][string]$Path,
    [string]$Out = '',
    [switch]$Encoded
)

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Text;
public static class PaLog {
    // Decode the logger's mixed stream: <0x80 = one ASCII byte,
    // >=0x80 = a 16-bit big-endian code unit.
    public static string Decode(byte[] b, int n) {
        var sb = new StringBuilder(n);
        int i = 0;
        while (i < n) {
            byte c = b[i];
            if (c == 0x0D) { i++; continue; }          // CR
            if (c < 0x80) { sb.Append((char)c); i++; continue; }
            if (i + 1 < n) {
                int u = (b[i] << 8) | b[i + 1];
                sb.Append((char)u);
                i += 2;
            } else { i++; }
        }
        return sb.ToString();
    }
}
'@

$bytes = [System.IO.File]::ReadAllBytes($Path)
$decoded = [PaLog]::Decode($bytes, $bytes.Length)

if ($Encoded) {
    # Show the byte-level view of the first non-ASCII stretch, for the record.
    $i = 0
    while ($i -lt $bytes.Length -and $bytes[$i] -lt 0x80) { $i++ }
    $s = [Math]::Max(0, $i - 40)
    $e = [Math]::Min($bytes.Length, $i + 80)
    ($s..($e-1) | ForEach-Object { $bytes[$_].ToString('X2') }) -join ' '
    ''
}

if ($Out) {
    [System.IO.File]::WriteAllText($Out, $decoded, (New-Object System.Text.UTF8Encoding($true)))
    "wrote $Out ($($decoded.Length) chars)"
} else {
    $decoded
}
