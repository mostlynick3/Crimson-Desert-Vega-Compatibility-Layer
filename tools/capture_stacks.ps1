param([int]$TargetPid = 0, [string]$Out = "C:\Users\Filip\AppData\Local\Temp\opencode\crimson\stacks.txt")

# Live x64 thread-stack capture via dbghelp StackWalk64. No debugger install needed.
$code = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Collections.Generic;

public static class StackCapture
{
    const uint IMAGE_FILE_MACHINE_AMD64 = 0x8664;
    const uint CONTEXT_FULL = 0x10000B;
    const uint THREAD_ALL_ACCESS = 0x1FFFFF;
    const uint PROCESS_ALL_ACCESS = 0x1FFFFF;

    [StructLayout(LayoutKind.Sequential)]
    struct ADDRESS64 { public ulong Offset; public ushort Segment; public uint Mode; }
    [StructLayout(LayoutKind.Sequential)]
    struct KDHELP64 {
        public ulong Thread; public uint ThCallbackStack, ThCallbackBStore, NextCallback, FramePointer;
        public ulong KiCallUserMode, KeUserCallbackDispatcher, SystemRangeStart, KiUserExceptionDispatcher;
        public ulong StackBase, StackLimit, BuildVersion, RetpolineStubFunctionTableSize;
        public ulong RetpolineStubFuncTable, RetpolineStubFuncCount;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst=5)] public ulong[] Reserved;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct STACKFRAME64 {
        public ADDRESS64 AddrPC, AddrReturn, AddrFrame, AddrStack, AddrBStore;
        public IntPtr FuncTableEntry;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst=4)] public ulong[] Params;
        public int Far, Virtual;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst=3)] public ulong[] Reserved;
        public KDHELP64 KdHelp;
    }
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
    delegate IntPtr FnTableAccess(IntPtr h, IntPtr a);
    delegate IntPtr ModBase(IntPtr h, ulong a);
    [DllImport("dbghelp.dll", EntryPoint="StackWalk64")] static extern bool StackWalk64(uint m, IntPtr hp, IntPtr ht, ref STACKFRAME64 f, IntPtr c, IntPtr rm, FnTableAccess ft, ModBase mb, IntPtr inst);
    [DllImport("dbghelp.dll")] static extern IntPtr SymFunctionTableAccess64(IntPtr h, IntPtr a);
    [DllImport("dbghelp.dll")] static extern IntPtr SymGetModuleBase64(IntPtr h, ulong a);
    [DllImport("dbghelp.dll")] static extern bool SymGetModuleInfo64(IntPtr h, ulong a, out MODULEINFO m);

    public static string Dump(int pid)
    {
        var sb = new StringBuilder();
        IntPtr hp = OpenProcess(PROCESS_ALL_ACCESS, false, pid);
        if (hp == IntPtr.Zero) return "OpenProcess failed " + Marshal.GetLastWin32Error();
        SymInitialize(hp, null, true);
        var procs = System.Diagnostics.Process.GetProcessById(pid).Threads;
        foreach (System.Diagnostics.ProcessThread th in procs)
        {
            IntPtr ht = OpenThread(THREAD_ALL_ACCESS, false, th.Id);
            if (ht == IntPtr.Zero) continue;
            sb.AppendLine("=== thread " + th.Id + " ===");
            SuspendThread(ht);
            IntPtr ctx = Marshal.AllocHGlobal(2048);
            for (int i = 0; i < 2048; i++) Marshal.WriteByte(ctx, i, 0);
            Marshal.WriteInt32(ctx, 0x30, (int)CONTEXT_FULL);
            if (GetThreadContext(ht, ctx))
            {
                STACKFRAME64 f = new STACKFRAME64();
                f.AddrPC.Offset = (ulong)Marshal.ReadInt64(ctx, 0xF8);
                f.AddrFrame.Offset = (ulong)Marshal.ReadInt64(ctx, 0xA0);
                f.AddrStack.Offset = (ulong)Marshal.ReadInt64(ctx, 0x98);
                f.AddrPC.Mode = 3; f.AddrReturn.Mode = 3; f.AddrFrame.Mode = 3; f.AddrStack.Mode = 3;
                Console.WriteLine("  dbg rip=0x" + f.AddrPC.Offset.ToString("X") + " rsp=0x" + f.AddrStack.Offset.ToString("X") + " rbp=0x" + f.AddrFrame.Offset.ToString("X"));
                f.Params = new ulong[4]; f.Reserved = new ulong[3];
                f.KdHelp.Reserved = new ulong[5];
                for (int frame = 0; frame < 40; frame++)
                {
                    bool ok = StackWalk64(IMAGE_FILE_MACHINE_AMD64, hp, ht, ref f, ctx,
                        IntPtr.Zero, SymFunctionTableAccess64, SymGetModuleBase64, IntPtr.Zero);
                    if (!ok || f.AddrPC.Offset == 0) break;
                    ulong baseAddr = (ulong)SymGetModuleBase64(hp, f.AddrPC.Offset).ToInt64();
                    MODULEINFO mi; string name = "?";
                    if (baseAddr != 0 && SymGetModuleInfo64(hp, baseAddr, out mi)) name = mi.ModuleName;
                    sb.AppendLine("  " + name + "+0x" + (f.AddrPC.Offset - baseAddr).ToString("X") + "  pc=0x" + f.AddrPC.Offset.ToString("X"));
                    if (f.AddrReturn.Offset == 0) break;
                    f.AddrPC.Offset = f.AddrReturn.Offset;
                }
            }
            else sb.AppendLine("  GetThreadContext failed");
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
$result = [StackCapture]::Dump($TargetPid)
Set-Content -LiteralPath $Out -Value $result
Write-Output $result
