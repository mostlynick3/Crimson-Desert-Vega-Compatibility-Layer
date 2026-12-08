param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][string]$Signature,   # e.g. "12,9,12,15,9,6,9"
    [int]$MaxHits = 40
)

# Find the string whose word lengths match a signature.
#
# The game's logger writes '?' for every non-ASCII character, so a Korean
# message becomes a run of '?' with word lengths preserved exactly. This reports
# strings whose word-length vector equals the signature, turning an unreadable
# log line back into its format string.

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Collections.Generic;
using System.Text;

public static class SigScan {
    static int SeqLen(byte b) {
        if (b < 0x80) return 1;
        if (b >= 0xC2 && b <= 0xDF) return 2;
        if (b >= 0xE0 && b <= 0xEF) return 3;
        if (b >= 0xF0 && b <= 0xF4) return 4;
        return 0;
    }

    public static List<string> Run(string path, string signature, int maxHits) {
        var want = signature.Split(',');
        var res = new List<string>();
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
                    byte b0 = buf[i];
                    bool starts = (b0 >= 0x20 && b0 < 0x7f) || b0 >= 0xC2;
                    if (!starts) { i++; continue; }
                    int start = i, end = i;
                    while (i < n) {
                        byte b = buf[i];
                        if (b < 0x80) {
                            if (b < 0x20 || b == 0x7f) break;
                            i++; end = i; continue;
                        }
                        int len = SeqLen(b);
                        if (len == 0 || i + len > n) break;
                        bool ok = true;
                        for (int k = 1; k < len; k++) { byte c = buf[i + k]; if (c < 0x80 || c > 0xBF) { ok = false; break; } }
                        if (!ok) break;
                        i += len; end = i;
                    }
                    int runLen = end - start;
                    if (runLen > 0) {
                        string s = utf8.GetString(buf, start, runLen);
                        // Only consider strings made of a single message: split
                        // on spaces and compare the word count first.
                        var words = s.Split(' ');
                        if (words.Length == want.Length) {
                            bool match = true;
                            for (int w = 0; w < words.Length; w++) {
                                int len = words[w].Length;
                                // trailing punctuation is part of the word in the
                                // signature only when the original had none
                                if (len.ToString() != want[w] && (len - 1).ToString() != want[w]) { match = false; break; }
                            }
                            if (match) {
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
$hits = [SigScan]::Run($Path, $Signature, $MaxHits)
$sw.Stop()
"signature='$Signature' hits=$($hits.Count) elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1))s"
$hits
