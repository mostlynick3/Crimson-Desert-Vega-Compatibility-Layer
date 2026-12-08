param(
    [Parameter(Mandatory=$true)][string]$Path,
    [string]$Match = '',          # substring, case-insensitive; empty = every string
    [int]$MinLength = 8,
    [int]$MaxHits = 400,
    [switch]$Unique
)

# Grep-style search over a huge binary, decoding ASCII + UTF-8 string runs.
#
# scan_strings.ps1 does the same in PowerShell and takes minutes on a 358 MB
# exe; this compiles the extractor and scans the whole file in seconds. UTF-8 is
# validated by hand instead of a try/catch decoder, which was slower. The engine
# stores Korean messages as UTF-8, so this search can actually see them.

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Collections.Generic;
using System.Text;

public static class BinGrep {
    static int SeqLen(byte b) {
        if (b < 0x80) return 1;
        if (b >= 0xC2 && b <= 0xDF) return 2;
        if (b >= 0xE0 && b <= 0xEF) return 3;
        if (b >= 0xF0 && b <= 0xF4) return 4;
        return 0;
    }
    static bool StartsString(byte b) {
        return (b >= 0x20 && b < 0x7f) || b >= 0xC2;
    }

    public static List<string> Run(string path, string match, int minLen, int maxHits, bool unique) {
        var res = new List<string>();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var utf8 = new UTF8Encoding(false, false);
        const int CHUNK = 16 * 1024 * 1024;
        const int OVER = 4096;
        using (var fs = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite)) {
            var buf = new byte[CHUNK + OVER];
            long off = 0;
            while (true) {
                int n = fs.Read(buf, 0, CHUNK);
                if (n <= 0) break;
                int i = 0;
                while (i < n) {
                    if (!StartsString(buf[i])) { i++; continue; }
                    int start = i;
                    int end = i;
                    while (i < n) {
                        byte b = buf[i];
                        if (b < 0x80) {
                            if (b < 0x20 || b == 0x7f) break;
                            i++; end = i;
                            continue;
                        }
                        int len = SeqLen(b);
                        if (len == 0 || i + len > n) break;
                        bool ok = true;
                        for (int k = 1; k < len; k++) { byte c = buf[i + k]; if (c < 0x80 || c > 0xBF) { ok = false; break; } }
                        if (!ok) break;
                        i += len; end = i;
                    }
                    int runLen = end - start;
                    if (runLen >= minLen) {
                        string s = utf8.GetString(buf, start, runLen);
                        if (match.Length == 0 || s.IndexOf(match, StringComparison.OrdinalIgnoreCase) >= 0) {
                            if (!unique || seen.Add(s)) {
                                res.Add((off + start).ToString("X8") + "  " + s);
                                if (res.Count >= maxHits) return res;
                            }
                        }
                    }
                    if (i == start) i++;
                }
                if (n < CHUNK) break;
                off += n;
                fs.Seek(off, System.IO.SeekOrigin.Begin);
            }
        }
        return res;
    }
}
'@

$sw = [Diagnostics.Stopwatch]::StartNew()
$hits = [BinGrep]::Run($Path, $Match, $MinLength, $MaxHits, [bool]$Unique)
$sw.Stop()
"match='$Match' hits=$($hits.Count) elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1))s"
$hits
