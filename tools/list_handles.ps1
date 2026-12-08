param(
    [int]$ProcessId = 0,
    [switch]$AllObjects
)

# List the named kernel objects a process has open, grouped by type.
#
# handle.exe and !handle are either not installed or need kernel debugging; this
# walks SystemExtendedHandleInformation, duplicates each handle into this
# process and asks ntdll for its name - enough to answer "is the game holding a
# .paz, a movie file, or a save file open?". Names are only queried for File
# handles unless -AllObjects is given, because querying some pipe objects blocks
# forever.

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class HandleList {
    [DllImport("ntdll.dll")] static extern int NtQuerySystemInformation(int cls, IntPtr buf, int len, out int ret);
    [DllImport("ntdll.dll")] static extern int NtQueryObject(IntPtr h, int cls, IntPtr buf, int len, out int ret);
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool DuplicateHandle(IntPtr src, IntPtr h, IntPtr dst, out IntPtr dup, uint access, bool inherit, uint opts);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();

    const int SystemExtendedHandleInformation = 64;
    const uint PROCESS_DUP_HANDLE = 0x0040;
    const uint DUPLICATE_SAME_ACCESS = 0x0002;

    [StructLayout(LayoutKind.Sequential)]
    struct Entry {
        public IntPtr Object;
        public IntPtr Pid;
        public IntPtr Handle;
        public uint GrantedAccess;
        public ushort CreatorBackTraceIndex;
        public ushort ObjectTypeIndex;
        public uint HandleAttributes;
        public uint Reserved;
    }

    static string Query(IntPtr h, int cls) {
        int len = 2048;
        IntPtr buf = Marshal.AllocHGlobal(len);
        try {
            int ret;
            int status = NtQueryObject(h, cls, buf, len, out ret);
            if (status < 0) return null;
            // UNICODE_STRING at the start of the returned buffer
            ushort strLen = (ushort)Marshal.ReadInt16(buf, 0);
            IntPtr strBuf = Marshal.ReadIntPtr(buf, IntPtr.Size);
            if (strLen == 0 || strBuf == IntPtr.Zero) return "";
            return Marshal.PtrToStringUni(strBuf, strLen / 2);
        } finally { Marshal.FreeHGlobal(buf); }
    }

    public static List<string> Run(uint pid, bool all) {
        var res = new List<string>();
        IntPtr proc = OpenProcess(PROCESS_DUP_HANDLE, false, pid);
        if (proc == IntPtr.Zero) return new List<string> { "OpenProcess failed err=" + Marshal.GetLastWin32Error() };
        IntPtr me = GetCurrentProcess();
        int buflen = 1 << 24;
        IntPtr buf = IntPtr.Zero;
        try {
            for (int attempt = 0; attempt < 4; attempt++) {
                buf = Marshal.AllocHGlobal(buflen);
                int ret;
                int status = NtQuerySystemInformation(SystemExtendedHandleInformation, buf, buflen, out ret);
                if (status == 0) break;
                Marshal.FreeHGlobal(buf); buf = IntPtr.Zero;
                buflen *= 2;
            }
            if (buf == IntPtr.Zero) return new List<string> { "NtQuerySystemInformation failed" };
            long count = (long)Marshal.ReadIntPtr(buf, 0);
            int entrySize = Marshal.SizeOf(typeof(Entry));
            IntPtr first = new IntPtr(buf.ToInt64() + IntPtr.Size * 2);
            for (long i = 0; i < count; i++) {
                var e = (Entry)Marshal.PtrToStructure(new IntPtr(first.ToInt64() + i * entrySize), typeof(Entry));
                if ((uint)e.Pid.ToInt64() != pid) continue;
                IntPtr dup;
                if (!DuplicateHandle(proc, e.Handle, me, out dup, 0, false, DUPLICATE_SAME_ACCESS)) continue;
                try {
                    string type = Query(dup, 2);          // ObjectTypeInformation
                    if (type == null) type = "?";
                    if (!all && type != "File") continue;
                    string name = Query(dup, 1);          // ObjectNameInformation
                    if (name == null) continue;
                    res.Add(type + "\t" + name);
                } finally { CloseHandle(dup); }
            }
        } finally {
            if (buf != IntPtr.Zero) Marshal.FreeHGlobal(buf);
            CloseHandle(proc);
        }
        res.Sort(StringComparer.OrdinalIgnoreCase);
        return res;
    }
}
'@

if ($ProcessId -eq 0) {
    $p = Get-Process CrimsonDesert -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { throw 'CrimsonDesert.exe is not running' }
    $ProcessId = $p.Id
}
"pid=$ProcessId"
$rows = [HandleList]::Run([uint32]$ProcessId, [bool]$AllObjects)
"objects=$($rows.Count)"
$rows
