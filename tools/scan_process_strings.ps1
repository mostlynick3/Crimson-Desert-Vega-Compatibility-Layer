# scan_process_strings.ps1 - search a live process's *private* memory for strings.
#
# Answers "is the front-end UI actually constructed?" without guessing from
# pixels: the game builds its UI from named widgets (`selector-*`), so if memory
# has no such names at all the engine never built the front-end and the black
# screen is a flow problem, not a draw problem.
#
# It deliberately skips MEM_IMAGE (the exe's own string table would produce
# false positives) and MEM_MAPPED (the 30 GB of `.paz` packs and other
# file-backed sections).
#
# Two modes:
#   -Needles  literal strings expected on the heap (ASCII + UTF-16LE)
#   -Prefix   e.g. 'selector-' : collect every distinct ASCII token that follows
#
# Usage:
#   powershell -File scan_process_strings.ps1 -ProcessName CrimsonDesert `
#       -Needles selector-start-singleplay,selector-new-singleplay,LoadLevel
#   powershell -File scan_process_strings.ps1 -ProcessName CrimsonDesert -Prefix selector-

param(
    [string]$ProcessName = 'CrimsonDesert',
    [int]$ProcessId = 0,
    [string[]]$Needles = @(),
    [string]$Prefix = '',
    [int]$MaxSamples = 3,
    [int]$MaxPrefixHits = 40000,
    [switch]$IncludeMapped,
    [switch]$AsJson
)

$ErrorActionPreference = 'Stop'

# `-File` passes "a,b" as one string, so split any comma-joined needle lists.
$Needles = @($Needles |
    ForEach-Object { $_ -split ',' } |
    ForEach-Object { $_.Trim() } |
    Where-Object { $_ -ne '' } |
    Select-Object -Unique)

Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class MemScan {
    [StructLayout(LayoutKind.Sequential)]
    public struct MEMORY_BASIC_INFORMATION {
        public IntPtr BaseAddress;
        public IntPtr AllocationBase;
        public uint AllocationProtect;
        public IntPtr RegionSize;
        public uint State;
        public uint Protect;
        public uint Type;
    }

    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern IntPtr VirtualQueryEx(IntPtr h, IntPtr addr, out MEMORY_BASIC_INFORMATION mbi, IntPtr len);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, IntPtr size, out IntPtr read);

    const uint MEM_COMMIT  = 0x1000;
    const uint MEM_PRIVATE = 0x20000;
    const uint MEM_MAPPED  = 0x40000;
    const uint PAGE_NOACCESS = 0x01;
    const uint PAGE_GUARD    = 0x100;

    static bool Readable(uint p) {
        uint baseProt = p & 0xFF;
        if ((p & PAGE_GUARD) != 0 || baseProt == PAGE_NOACCESS) return false;
        switch (baseProt) {
            case 0x02: case 0x04: case 0x08:
            case 0x20: case 0x40: case 0x80:
                return true;
        }
        return false;
    }

    public class NeedleResult {
        public string Needle;
        public long AsciiHits;
        public long Utf16Hits;
        public List<string> Samples = new List<string>();
    }

    public class ScanResult {
        public long Regions;
        public long BytesRead;
        public List<NeedleResult> Needles = new List<NeedleResult>();
        public Dictionary<string, long> PrefixTokens = new Dictionary<string, long>();
        public long PrefixHits;
        public string Error;
    }

    // Search buf[start..end) for needle; returns an absolute index or -1.
    static int Find(byte[] hay, int start, int end, byte[] needle) {
        int last = end - needle.Length;
        for (int i = start; i <= last; i++) {
            if (hay[i] != needle[0]) continue;
            int j = 1;
            while (j < needle.Length && hay[i + j] == needle[j]) j++;
            if (j == needle.Length) return i;
        }
        return -1;
    }

    static string Context(byte[] buf, int at, int len, int before, int after) {
        int s = Math.Max(0, at - before);
        int e = Math.Min(len, at + after);
        var sb = new StringBuilder();
        for (int i = s; i < e; i++) {
            byte b = buf[i];
            sb.Append((b >= 0x20 && b < 0x7F) ? (char)b : '.');
        }
        return sb.ToString();
    }

    public static ScanResult Run(int pid, string[] needles, string prefix, int maxSamples,
                                 int maxPrefixHits, bool includeMapped) {
        var res = new ScanResult();
        IntPtr h = OpenProcess(0x0410 /*QUERY_INFORMATION|VM_READ*/, false, pid);
        if (h == IntPtr.Zero) { res.Error = "OpenProcess failed err=" + Marshal.GetLastWin32Error(); return res; }
        try {
            var nr = new List<NeedleResult>();
            var nAscii = new List<byte[]>();
            var nUtf16 = new List<byte[]>();
            foreach (var n in needles) {
                var r = new NeedleResult(); r.Needle = n; nr.Add(r);
                nAscii.Add(Encoding.ASCII.GetBytes(n));
                nUtf16.Add(Encoding.Unicode.GetBytes(n));
            }
            byte[] prefixAscii = prefix.Length > 0 ? Encoding.ASCII.GetBytes(prefix) : null;

            const int CHUNK = 8 * 1024 * 1024;
            byte[] buf = new byte[CHUNK + 4096];
            IntPtr addr = IntPtr.Zero;
            long maxAddr = 0x7FFFFFFF0000L;

            while ((long)addr < maxAddr) {
                MEMORY_BASIC_INFORMATION mbi;
                IntPtr q = VirtualQueryEx(h, addr, out mbi, (IntPtr)Marshal.SizeOf(typeof(MEMORY_BASIC_INFORMATION)));
                if (q == IntPtr.Zero) break;
                long regionSize = (long)mbi.RegionSize;
                long baseAddr = (long)mbi.BaseAddress;
                if (regionSize <= 0) break;

                bool want = mbi.State == MEM_COMMIT && Readable(mbi.Protect) &&
                            (mbi.Type == MEM_PRIVATE || (includeMapped && mbi.Type == MEM_MAPPED));
                if (want) {
                    res.Regions++;
                    long off = 0;
                    while (off < regionSize) {
                        int want2 = (int)Math.Min((long)CHUNK, regionSize - off);
                        IntPtr readAddr = (IntPtr)(baseAddr + off);
                        IntPtr got;
                        if (!ReadProcessMemory(h, readAddr, buf, (IntPtr)want2, out got) || (long)got <= 0) break;
                        int n = (int)got;
                        res.BytesRead += n;

                        for (int k = 0; k < nr.Count; k++) {
                            int p = 0;
                            while (true) {
                                int at = Find(buf, p, n, nAscii[k]);
                                if (at < 0) break;
                                nr[k].AsciiHits++;
                                if (nr[k].Samples.Count < maxSamples)
                                    nr[k].Samples.Add("ascii@" + (baseAddr + off + at).ToString("X") + " ..." + Context(buf, at, n, 40, 60) + "...");
                                p = at + 1;
                            }
                            p = 0;
                            while (true) {
                                int at = Find(buf, p, n, nUtf16[k]);
                                if (at < 0) break;
                                nr[k].Utf16Hits++;
                                if (nr[k].Samples.Count < maxSamples)
                                    nr[k].Samples.Add("utf16@" + (baseAddr + off + at).ToString("X") + " ..." + Context(buf, at, n, 40, 60) + "...");
                                p = at + 1;
                            }
                        }

                        if (prefixAscii != null && res.PrefixHits < maxPrefixHits) {
                            int p = 0;
                            while (true) {
                                int at = Find(buf, p, n, prefixAscii);
                                if (at < 0) break;
                                res.PrefixHits++;
                                int s = at + prefixAscii.Length;
                                var sb = new StringBuilder();
                                for (int i = s; i < n && sb.Length < 80; i++) {
                                    byte b2 = buf[i];
                                    if ((b2 >= 'a' && b2 <= 'z') || (b2 >= 'A' && b2 <= 'Z') ||
                                        (b2 >= '0' && b2 <= '9') || b2 == '_' || b2 == '-' || b2 == '.') sb.Append((char)b2);
                                    else break;
                                }
                                if (sb.Length >= 1) {
                                    string key = sb.ToString();
                                    long c;
                                    if (res.PrefixTokens.TryGetValue(key, out c)) res.PrefixTokens[key] = c + 1;
                                    else res.PrefixTokens[key] = 1;
                                }
                                p = at + 1;
                            }
                        }

                        // Overlap so a needle straddling two chunks is still found.
                        const int OVERLAP = 512;
                        off += (n > OVERLAP) ? (n - OVERLAP) : n;
                        if (n < want2) break;
                    }
                }

                long next = baseAddr + regionSize;
                if (next <= baseAddr) break;
                addr = (IntPtr)next;
            }
            res.Needles = nr;
        } finally {
            CloseHandle(h);
        }
        return res;
    }
}
'@

if ($ProcessId -eq 0) {
    $p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { throw "process '$ProcessName' not running" }
    $ProcessId = $p.Id
}

Write-Host ("scanning pid {0} (private{1} memory)..." -f $ProcessId, $(if ($IncludeMapped) { '+mapped' } else { '' }))
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$r = [MemScan]::Run($ProcessId, $Needles, $Prefix, $MaxSamples, $MaxPrefixHits, [bool]$IncludeMapped)
$sw.Stop()

if ($r.Error) { throw $r.Error }

Write-Host ("regions={0} read={1:N1} MB elapsed={2:N1}s" -f $r.Regions, ($r.BytesRead / 1MB), $sw.Elapsed.TotalSeconds)
Write-Host ""
if ($Needles.Count -gt 0) {
    Write-Host "===== needles ====="
    foreach ($n in $r.Needles) {
        $total = $n.AsciiHits + $n.Utf16Hits
        Write-Host ("{0,-42} total={1,7}  ascii={2,7}  utf16={3,7}" -f $n.Needle, $total, $n.AsciiHits, $n.Utf16Hits)
        foreach ($s in $n.Samples) { Write-Host ("    " + $s) }
    }
    Write-Host ""
}
if ($Prefix.Length -gt 0) {
    Write-Host ("===== prefix '{0}' : hits={1} distinct={2} =====" -f $Prefix, $r.PrefixHits, $r.PrefixTokens.Count)
    $r.PrefixTokens.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 80 | ForEach-Object {
        Write-Host ("{0,7}  {1}" -f $_.Value, ($Prefix + $_.Key))
    }
    Write-Host ""
}

if ($AsJson) {
    $out = [pscustomobject]@{
        pid          = $ProcessId
        regions      = $r.Regions
        bytesRead    = $r.BytesRead
        elapsedSec   = [math]::Round($sw.Elapsed.TotalSeconds, 1)
        needles      = @($r.Needles | ForEach-Object {
            [pscustomobject]@{ needle = $_.Needle; ascii = $_.AsciiHits; utf16 = $_.Utf16Hits; samples = $_.Samples }
        })
        prefixHits   = $r.PrefixHits
        prefixTokens = $r.PrefixTokens
    }
    $out | ConvertTo-Json -Depth 5
}
