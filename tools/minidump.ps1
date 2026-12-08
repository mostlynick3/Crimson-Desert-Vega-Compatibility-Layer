param(
    [Parameter(Mandatory=$true)][int]$ProcessId,
    [Parameter(Mandatory=$true)][string]$Path,
    [ValidateSet('stack','full')][string]$Kind = 'stack'
)

# Write a minidump of a live process with dbghelp!MiniDumpWriteDump.
#
# Why: cdb can only attach one debugger per process, so once cdb is watching for
# an exit path there is no way to ask it for stacks. A stack dump is
# non-invasive (the process pauses while it runs) and cdb -z can render it with
# ~*kb / !runaway. `stack` is MiniDumpNormal + thread info (tens of MB); `full`
# adds every mapped page (hundreds of MB).

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.IO;
using System.Runtime.InteropServices;

public static class MiniDump {
    [DllImport("dbghelp.dll", SetLastError = true)]
    static extern bool MiniDumpWriteDump(IntPtr hProcess, uint pid, IntPtr hFile, uint dumpType,
                                         IntPtr exceptionParam, IntPtr userStreamParam, IntPtr callbackParam);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool CloseHandle(IntPtr h);

    // PROCESS_QUERY_INFORMATION | PROCESS_VM_READ | PROCESS_DUP_HANDLE
    const uint ACCESS = 0x0400 | 0x0010 | 0x0040;

    public static string Write(uint pid, string path, bool full) {
        uint type = full ? 0x00000002u /*WithFullMemory*/ : 0u /*MiniDumpNormal*/;
        type |= 0x00001000u; // MiniDumpWithThreadInfo (thread times, names)
        IntPtr proc = OpenProcess(ACCESS, false, pid);
        if (proc == IntPtr.Zero) return "OpenProcess failed err=" + Marshal.GetLastWin32Error();
        try {
            using (var fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None)) {
                if (!MiniDumpWriteDump(proc, pid, fs.SafeFileHandle.DangerousGetHandle(), type,
                                       IntPtr.Zero, IntPtr.Zero, IntPtr.Zero))
                    return "MiniDumpWriteDump failed err=" + Marshal.GetLastWin32Error();
            }
        } finally { CloseHandle(proc); }
        return "ok";
    }
}
'@

$p = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
if (-not $p) { throw "process $ProcessId not found" }
$dir = Split-Path -Parent $Path
if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

$sw = [Diagnostics.Stopwatch]::StartNew()
$res = [MiniDump]::Write([uint32]$ProcessId, $Path, ($Kind -eq 'full'))
$sw.Stop()
"result=$res elapsed=$([math]::Round($sw.Elapsed.TotalSeconds,1))s"
if (Test-Path $Path) { "dump=$Path sizeMB=$([math]::Round((Get-Item $Path).Length/1MB,1))" }
