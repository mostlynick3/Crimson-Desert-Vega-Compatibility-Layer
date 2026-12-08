param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][long]$Offset,
    [int]$Length = 65536,
    [int]$MinLength = 3,
    [int]$CodePage = 949,
    [string]$Filter = ''
)

# Dump the strings in a binary region, decoding CP949 (Korean) as well as ASCII.
# The engine stores user-facing text as CP949, not UTF-16 or UTF-8, so an
# ASCII-only dumper loses every Korean message and the game's '?'-mangled log
# lines cannot be matched back to their format strings. Each run is printed with
# its file offset, decoded with the requested code page.

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Collections.Generic;
using System.Text;

public static class Cp949Dump {
    public static List<string> Run(string path, long off, int len, int minLen, int codePage, string filter) {
        var enc = Encoding.GetEncoding(codePage);
        var res = new List<string>();
        using (var fs = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite)) {
            fs.Seek(off, System.IO.SeekOrigin.Begin);
            var b = new byte[len];
            int n = fs.Read(b, 0, len);
            int start = -1;
            for (int i = 0; i <= n; i++) {
                bool printable = i < n && b[i] >= 0x20 && b[i] != 0x7f;
                if (printable) { if (start < 0) start = i; }
                else {
                    if (start >= 0 && i - start >= minLen) {
                        // Decode the run. A CP949 lead byte is >= 0x81 and is
                        // followed by one trail byte, so decoding from the run
                        // start is correct as long as the run starts on ASCII.
                        string s;
                        try { s = enc.GetString(b, start, i - start); }
                        catch { s = Encoding.ASCII.GetString(b, start, i - start); }
                        if (filter.Length == 0 || s.IndexOf(filter, StringComparison.OrdinalIgnoreCase) >= 0) {
                            res.Add((off + start).ToString("X8") + "  " + s);
                        }
                    }
                    start = -1;
                }
            }
        }
        return res;
    }
}
'@

[Cp949Dump]::Run($Path, $Offset, $Length, $MinLength, $CodePage, $Filter)
