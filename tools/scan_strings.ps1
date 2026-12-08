param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][string[]]$Patterns,
    [int]$Context = 72,
    [int]$MaxHits = 400
)

# Scan a large binary for ASCII and UTF-16LE strings matching any regex.
#
# Why not Select-String: a 358 MB exe has no newlines for long stretches, so
# line-oriented tools try to load megabyte "lines" and print binary noise. This
# reads 8 MB chunks with overlap, finds printable runs, and keeps a window
# around each match (deduplicated by context).

Add-Type @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

public class StrScan {
    public static List<string> Hits(string path, string[] patterns, int context, int maxHits) {
        var res = new List<string>();
        var seen = new HashSet<string>();
        var rx = new List<Regex>();
        foreach (var p in patterns) rx.Add(new Regex(p, RegexOptions.IgnoreCase | RegexOptions.Compiled));
        const int CHUNK = 8 * 1024 * 1024;
        const int OVERLAP = 512;
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 20)) {
            var buf = new byte[CHUNK + OVERLAP];
            long baseOff = 0;
            int carry = 0;
            while (true) {
                int read = fs.Read(buf, carry, CHUNK);
                if (read <= 0) break;
                int len = carry + read;
                // ASCII pass
                int i = 0;
                while (i < len) {
                    if (buf[i] >= 0x20 && buf[i] < 0x7f) {
                        int s = i;
                        while (i < len && buf[i] >= 0x20 && buf[i] < 0x7f) i++;
                        int n = i - s;
                        if (n >= 4) {
                            var str = Encoding.ASCII.GetString(buf, s, n);
                            foreach (var r in rx) {
                                if (r.IsMatch(str)) {
                                    int cs = Math.Max(0, s - context), cl = Math.Min(len - cs, n + context * 2);
                                    var ctx = Encoding.ASCII.GetString(buf, cs, cl).Replace("\r", " ").Replace("\n", " ");
                                    var key = ctx.GetHashCode() + "|" + r.ToString();
                                    if (seen.Add(key)) {
                                        res.Add("ascii @" + (baseOff + s) + " [" + r + "] " + ctx);
                                        if (res.Count >= maxHits) return res;
                                    }
                                    break;
                                }
                            }
                        }
                    } else i++;
                }
                // UTF-16LE pass: printable ASCII low byte, zero high byte.
                i = 0;
                while (i + 1 < len) {
                    if (buf[i] >= 0x20 && buf[i] < 0x7f && buf[i+1] == 0) {
                        int s = i;
                        while (i + 1 < len && buf[i] >= 0x20 && buf[i] < 0x7f && buf[i+1] == 0) i += 2;
                        int n = (i - s) / 2;
                        if (n >= 4) {
                            var sb = new StringBuilder(n);
                            for (int k = s; k < i; k += 2) sb.Append((char)buf[k]);
                            var str = sb.ToString();
                            foreach (var r in rx) {
                                if (r.IsMatch(str)) {
                                    int cs = Math.Max(0, s - context), cl = Math.Min(len - cs, n * 2 + context * 2);
                                    var ctx = Encoding.Unicode.GetString(buf, cs, cl).Replace("\r", " ").Replace("\n", " ");
                                    var key = ctx.GetHashCode() + "|u|" + r.ToString();
                                    if (seen.Add(key)) {
                                        res.Add("utf16 @" + (baseOff + s) + " [" + r + "] " + ctx);
                                        if (res.Count >= maxHits) return res;
                                    }
                                    break;
                                }
                            }
                        }
                    } else i++;
                }
                baseOff += read;
                // carry the tail so a run crossing the boundary is seen whole
                Array.Copy(buf, len - OVERLAP, buf, 0, OVERLAP);
                carry = OVERLAP;
            }
        }
        return res;
    }
}
'@

# `powershell -File` passes "a,b" as one literal string, so split here too.
$Patterns = @($Patterns | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })
$hits = [StrScan]::Hits($Path, $Patterns, $Context, $MaxHits)
"path=$Path size=$([math]::Round((Get-Item $Path).Length/1MB,1))MB patterns=$($Patterns -join ', ') hits=$($hits.Count)"
$hits
