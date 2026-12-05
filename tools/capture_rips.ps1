param([int]$TargetPid = 0, [string]$Out = "C:\Users\Filip\AppData\Local\Temp\opencode\crimson\rips.txt")

# Captures the current instruction pointer (module+offset) of every thread.
$code = @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public static class RipCapture
{
    const uint CONTEXT_FULL = 0x10000B;
    const uint THREAD_ALL_ACCESS = 0x1FFFFF;
    const uint PROCESS_ALL_ACCESS = 0x1FFFFF;
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Ansi)]
    struct MODULEINFO {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string ModuleName;
        public ulong BaseOfImage; public uint SizeOfImage, TimeDateStamp, CheckSum;
    }
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenProcess(uint a, bool b, int p);
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenThread(uint a, bool b, int t);
    [DllImport("kernel32.dll")] static extern int SuspendThread(IntPtr h);
    [DllImport("kernel32.dll")] static extern int ResumeThread(IntPtr h);
    [DllImport("kernel32.dll")] static extern bool GetThreadContext(IntPtr h, IntPtr c);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("dbghelp.dll")] static extern bool SymInitialize(IntPtr h, string p, bool l);
    [DllImport("dbghelp.dll")] static extern bool SymCleanup(IntPtr h);
    [DllImport("dbghelp.dll")] static extern IntPtr SymGetModuleBase64(IntPtr h, ulong a);
    [DllImport("dbghelp.dll")] static extern bool SymGetModuleInfo64(IntPtr h, ulong a, out MODULEINFO m);
    [DllImport("psapi.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetModuleFileNameEx(IntPtr h, IntPtr m, StringBuilder f, uint n);

    public static string Dump(int pid)
    {
        var sb = new StringBuilder();
        IntPtr hp = OpenProcess(PROCESS_ALL_ACCESS, false, pid);
        if (hp == IntPtr.Zero) return "OpenProcess failed";
        SymInitialize(hp, null, true);
        foreach (System.Diagnostics.ProcessThread th in System.Diagnostics.Process.GetProcessById(pid).Threads)
        {
            IntPtr ht = OpenThread(THREAD_ALL_ACCESS, false, th.Id);
            if (ht == IntPtr.Zero) continue;
            SuspendThread(ht);
            IntPtr ctx = Marshal.AllocHGlobal(2048);
            for (int i = 0; i < 2048; i++) Marshal.WriteByte(ctx, i, 0);
            Marshal.WriteInt32(ctx, 0x30, (int)CONTEXT_FULL);
            if (GetThreadContext(ht, ctx))
            {
                ulong rip = (ulong)Marshal.ReadInt64(ctx, 0xF8);
                ulong baseAddr = (ulong)SymGetModuleBase64(hp, rip).ToInt64();
                MODULEINFO mi; string name = "?";
                if (baseAddr != 0 && SymGetModuleInfo64(hp, baseAddr, out mi)) name = mi.ModuleName;
                if (name == "?" && baseAddr != 0) {
                    var sb2 = new StringBuilder(512);
                    if (GetModuleFileNameEx(hp, new IntPtr((long)baseAddr), sb2, 512) > 0) name = System.IO.Path.GetFileName(sb2.ToString());
                }
                sb.AppendLine(th.Id + " " + name + "+0x" + (rip - baseAddr).ToString("X") + " rip=0x" + rip.ToString("X"));
            }
            Marshal.FreeHGlobal(ctx);
            ResumeThread(ht);
            CloseHandle(ht);
        }
        SymCleanup(hp);
        CloseHandle(hp);
        return sb.ToString();
    }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
$result = [RipCapture]::Dump($TargetPid)
Set-Content -LiteralPath $Out -Value $result
Write-Output $result
