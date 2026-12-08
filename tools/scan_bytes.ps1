param(
    [Parameter(Mandatory=$true)][string]$Path,
    # Literal patterns separated by '||'. Kept as one string because
    # powershell.exe -File re-tokenises comma arrays: the second element is eaten
    # by the next parameter and the search silently reports zero hits.
    [Parameter(Mandatory=$true)][string]$Text,
    [ValidateSet('ascii','utf16','both')][string]$Encoding = 'both',
    [int]$MaxHits = 200,
    [int]$Context = 0                                  # optional: dump printable strings around each hit
)

$patterns = @($Text -split '\|\|' | Where-Object { $_ -ne '' })
if ($patterns.Count -eq 0) { throw 'no patterns given' }

# Fast multi-pattern scanner for big binaries.
#
# scan_strings.ps1 does the matching in PowerShell, i.e. minutes per pattern on
# a 360 MB exe; this compiles the search once with Add-Type and runs it in native
# code, so a batch of a dozen patterns finishes in seconds. Patterns are matched
# literally (no regex) in ASCII and/or UTF-16LE, which is how a C++ binary stores
# log messages and format strings.
#
# -Context N also prints printable ASCII runs within N bytes of each hit.

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Collections.Generic;
using System.Text;

public static class ByteScan {
    public static List<long> Find(string path, string[] literals, bool ascii, bool utf16, int maxHits) {
        var hits = new List<long>();
        var patsAscii = new List<byte[]>();
        var patsU16 = new List<byte[]>();
        foreach (var t in literals) {
            if (ascii) patsAscii.Add(Encoding.ASCII.GetBytes(t));
            if (utf16) patsU16.Add(Encoding.Unicode.GetBytes(t));
        }
        const int CHUNK = 16 * 1024 * 1024;
        const int OVER = 512;
        using (var fs = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite))
        {
            var buf = new byte[CHUNK + OVER];
            long off = 0;
            while (true) {
                int n = fs.Read(buf, 0, CHUNK);
                if (n <= 0) break;
                foreach (var p in patsAscii) {
                    for (int i = 0; i <= n - p.Length; i++) {
                        if (buf[i] != p[0]) continue;
                        bool ok = true;
                        for (int j = 1; j < p.Length; j++) { if (buf[i + j] != p[j]) { ok = false; break; } }
                        if (ok) { hits.Add(off + i); if (hits.Count >= maxHits) return hits; i += p.Length - 1; }
                    }
                }
                foreach (var p in patsU16) {
                    for (int i = 0; i <= n - p.Length; i += 2) {
                        if (buf[i] != p[0]) continue;
                        bool ok = true;
                        for (int j = 1; j < p.Length; j++) { if (buf[i + j] != p[j]) { ok = false; break; } }
                        if (ok) { hits.Add(off + i); if (hits.Count >= maxHits) return hits; i += p.Length - 1; }
                    }
                }
                if (n < CHUNK) break;
                off += n;
                fs.Seek(off, System.IO.SeekOrigin.Begin);
            }
        }
        return hits;
    }

    public static string Region(string path, long off, int len) {
        using (var fs = new System.IO.FileStream(path, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.ReadWrite))
        {
            fs.Seek(off, System.IO.SeekOrigin.Begin);
            var b = new byte[len];
            int n = fs.Read(b, 0, len);
            var sb = new StringBuilder();
            var cur = new StringBuilder();
            for (int i = 0; i < n; i++) {
                byte v = b[i];
                if (v >= 0x20 && v < 0x7f) cur.Append((char)v);
                else {
                    if (cur.Length >= 4) sb.AppendLine((off + i - cur.Length).ToString("X") + " " + cur.ToString());
                    cur.Clear();
                }
            }
            if (cur.Length >= 4) sb.AppendLine((off + n - cur.Length).ToString("X") + " " + cur.ToString());
            return sb.ToString();
        }
    }
}
'@

$ascii = ($Encoding -ne 'utf16')
$utf16 = ($Encoding -ne 'ascii')
$sw = [Diagnostics.Stopwatch]::StartNew()
$hits = [ByteScan]::Find($Path, $patterns, $ascii, $utf16, $MaxHits)
$sw.Stop()
"patterns: $($patterns -join ' || ')  encoding: $Encoding  hits: $($hits.Count)  elapsed: $([math]::Round($sw.Elapsed.TotalSeconds,1))s"
foreach ($h in $hits) {
    "0x{0:X}" -f $h
    if ($Context -gt 0) {
        $start = [math]::Max(0, $h - $Context)
        [ByteScan]::Region($Path, $start, ($Context * 2)) | ForEach-Object { "    $_" }
    }
}
