// MediaShim - per-user COM replacement for the game's MPEG4 byte-stream handler.
//
// Registered in HKCU\Software\Classes\CLSID\{271C3902-...} in place of
// mfmp4srcsnk.dll's handler: on this Vega + vkd3d stack the Media Foundation MP4
// path fails in the D3D11->D3D12 shared-texture handoff, so the handler completes
// source creation itself.
//
// Modes (mediashim.mode next to this file, or MEDIASHIM_MODE):
//   fail  - invoke the caller's callback asynchronously, then EndCreateObject
//           returns MF_E_UNSUPPORTED_BYTESTREAM_TYPE (probe mode).
//   eos   - return EosSource, a minimal media source that reports end-of-stream.
//   wav   - return a real system WAV media source playing silence.
//
// Every entry point is logged to mediashim.log.

using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace MediaShim
{
    public static class Log
    {
        static readonly object Gate = new object();
        static string path = null;
        static string dir = null;

        // The CLR can shadow-copy the assembly, so Assembly.Location is not
        // reliable inside another process; CodeBase keeps the original path.
        public static string Dir
        {
            get
            {
                if (dir == null)
                {
                    try
                    {
                        string cb = typeof(Log).Assembly.CodeBase;
                        dir = cb != null && cb.StartsWith("file:///", StringComparison.OrdinalIgnoreCase)
                            ? System.IO.Path.GetDirectoryName(new Uri(cb).LocalPath)
                            : System.IO.Path.GetDirectoryName(typeof(Log).Assembly.Location);
                    }
                    catch { dir = System.IO.Path.GetDirectoryName(typeof(Log).Assembly.Location); }
                }
                return dir;
            }
        }

        public static string Path
        {
            get
            {
                if (path == null)
                {
                    string env = Environment.GetEnvironmentVariable("MEDIASHIM_LOG");
                    path = string.IsNullOrEmpty(env) ? System.IO.Path.Combine(Dir, "mediashim.log") : env;
                }
                return path;
            }
        }
        public static void W(string s)
        {
            lock (Gate)
            {
                try { File.AppendAllText(Path, DateTime.Now.ToString("HH:mm:ss.fff") + " [" + Thread.CurrentThread.ManagedThreadId + "] " + s + Environment.NewLine); }
                catch { }
            }
        }
    }

    public static class Hr
    {
        public const int S_OK = 0;
        public const int S_FALSE = 1;
        public const int E_NOINTERFACE = unchecked((int)0x80004002);
        public const int E_POINTER = unchecked((int)0x80004003);
        public const int E_NOTIMPL = unchecked((int)0x80004001);
        public const int E_FAIL = unchecked((int)0x80004005);
        public const int E_INVALIDARG = unchecked((int)0x80070057);
        public const int MF_E_ATTRIBUTENOTFOUND = unchecked((int)0xC00D36C4);
        public const int MF_E_INVALIDREQUEST = unchecked((int)0xC00D36B2);
        public const int MF_E_UNSUPPORTED_BYTESTREAM_TYPE = unchecked((int)0xC00D36C8);
        public static bool Ok(int hr) { return hr >= 0; }
    }

    // Safe memory inspection for logging: reads through ReadProcessMemory (never
    // faults) and resolves addresses against the process's module list, so a
    // pointer handed to us by the game can be named as module+offset.
    public static class MemProbe
    {
        [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool ReadProcessMemory(IntPtr hProcess, IntPtr lpBaseAddress, byte[] lpBuffer, IntPtr nSize, out IntPtr lpNumberOfBytesRead);

        static System.Collections.Generic.List<System.Diagnostics.ProcessModule> modules;

        public static byte[] Read(IntPtr addr, int n)
        {
            if (addr == IntPtr.Zero) return null;
            byte[] buf = new byte[n];
            IntPtr got;
            if (!ReadProcessMemory(GetCurrentProcess(), addr, buf, (IntPtr)n, out got) || got.ToInt64() < n) return null;
            return buf;
        }

        public static string ModuleOf(IntPtr addr)
        {
            try
            {
                if (modules == null)
                {
                    modules = new System.Collections.Generic.List<System.Diagnostics.ProcessModule>();
                    foreach (System.Diagnostics.ProcessModule m in System.Diagnostics.Process.GetCurrentProcess().Modules) modules.Add(m);
                }
                long a = addr.ToInt64();
                foreach (System.Diagnostics.ProcessModule m in modules)
                {
                    long b = m.BaseAddress.ToInt64();
                    if (a >= b && a < b + m.ModuleMemorySize)
                        return m.ModuleName + "+0x" + (a - b).ToString("X");
                }
            }
            catch { }
            return null;
        }

        public static string Describe(IntPtr addr)
        {
            if (addr == IntPtr.Zero) return "null";
            string mod = ModuleOf(addr);
            string s = "0x" + addr.ToInt64().ToString("X") + (mod == null ? "" : " (" + mod + ")");
            byte[] b = Read(addr, 64);
            if (b != null)
            {
                for (int i = 0; i < 8; i++)
                {
                    IntPtr q = (IntPtr)BitConverter.ToInt64(b, i * 8);
                    if (q == IntPtr.Zero) continue;
                    string qm = ModuleOf(q);
                    if (qm != null) s += " | q" + i + "=" + qm;
                }
                // printable string at the address itself?
                byte[] raw = Read(addr, 64);
                if (raw != null)
                {
                    System.Text.StringBuilder sb = new System.Text.StringBuilder();
                    foreach (byte x in raw) { if (x >= 0x20 && x < 0x7F) sb.Append((char)x); else break; }
                    if (sb.Length >= 4) s += " | str='" + sb + "'";
                }
            }
            return s;
        }
    }

    [ComImport, Guid("2cd2d921-c447-44a7-a13c-4adabfc247e3"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFAttributes
    {
        [PreserveSig] int GetItem(IntPtr pguidKey, IntPtr pValue);
        [PreserveSig] int GetItemType(ref Guid guidKey, out uint pType);
        [PreserveSig] int CompareItem(ref Guid guidKey, IntPtr value, [MarshalAs(UnmanagedType.Bool)] out bool pbResult);
        [PreserveSig] int Compare(IntPtr pTheirs, uint matchType, [MarshalAs(UnmanagedType.Bool)] out bool pbResult);
        [PreserveSig] int GetUINT32(ref Guid guidKey, out uint punValue);
        [PreserveSig] int GetUINT64(ref Guid guidKey, out ulong punValue);
        [PreserveSig] int GetDouble(ref Guid guidKey, out double pfValue);
        [PreserveSig] int GetGUID(ref Guid guidKey, out Guid pguidValue);
        [PreserveSig] int GetStringLength(ref Guid guidKey, out uint pcchLength);
        [PreserveSig] int GetString(ref Guid guidKey, [MarshalAs(UnmanagedType.LPWStr)] string pwszValue, uint cchBufSize, out uint pcchLength);
        [PreserveSig] int GetAllocatedString(ref Guid guidKey, out IntPtr ppwszValue, out uint pcchLength);
        [PreserveSig] int GetBlobSize(ref Guid guidKey, out uint pcbBlobSize);
        [PreserveSig] int GetBlob(ref Guid guidKey, IntPtr pBuf, uint cbBufSize, out uint pcbBlobSize);
        [PreserveSig] int GetAllocatedBlob(ref Guid guidKey, out IntPtr ppBuf, out uint pcbSize);
        [PreserveSig] int GetUnknown(ref Guid guidKey, ref Guid riid, out IntPtr ppv);
        [PreserveSig] int SetItem(ref Guid guidKey, IntPtr value);
        [PreserveSig] int DeleteItem(ref Guid guidKey);
        [PreserveSig] int DeleteAllItems();
        [PreserveSig] int SetUINT32(ref Guid guidKey, uint unValue);
        [PreserveSig] int SetUINT64(ref Guid guidKey, ulong unValue);
        [PreserveSig] int SetDouble(ref Guid guidKey, double fValue);
        [PreserveSig] int SetGUID(ref Guid guidKey, ref Guid guidValue);
        [PreserveSig] int SetString(ref Guid guidKey, [MarshalAs(UnmanagedType.LPWStr)] string wszValue);
        [PreserveSig] int SetBlob(ref Guid guidKey, IntPtr pBuf, uint cbBufSize);
        [PreserveSig] int SetUnknown(ref Guid guidKey, IntPtr pUnknown);
        [PreserveSig] int LockStore();
        [PreserveSig] int UnlockStore();
        [PreserveSig] int GetCount(out uint pcItems);
        [PreserveSig] int GetItemByIndex(uint unIndex, out Guid pguidKey, IntPtr pValue);
        [PreserveSig] int CopyAllItems(IntPtr pDest);
    }

    // IMFByteStreamHandler : IUnknown + 4 methods. IMFAttributes is a separate
    // interface the handler object also implements; the source resolver QIs it
    // separately.
    [ComImport, Guid("bb420aa4-765b-4a1f-91fe-d6a8a143924c"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFByteStreamHandler
    {
        [PreserveSig] int BeginCreateObject(IntPtr pByteStream, [MarshalAs(UnmanagedType.LPWStr)] string pwszURL, uint dwFlags,
                              IntPtr pProps, out IntPtr ppIUnknownCancelCookie, IntPtr pCallback, IntPtr punkState);
        [PreserveSig] int EndCreateObject(IntPtr pResult, out uint pObjectType, out IntPtr ppObject);
        [PreserveSig] int CancelObjectCreation(IntPtr pIUnknownCancelCookie);
        [PreserveSig] int GetMaxNumberOfBytesRequiredForResolution(out ulong pqwBytes);
    }

    // IMFActivate : IMFAttributes. Same 30 attribute methods, then activation.
    [ComImport, Guid("7fee9e9a-4a89-47a6-899c-b6a53a70fb67"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFActivate
    {
        [PreserveSig] int GetItem(IntPtr pguidKey, IntPtr pValue);
        [PreserveSig] int GetItemType(ref Guid guidKey, out uint pType);
        [PreserveSig] int CompareItem(ref Guid guidKey, IntPtr value, [MarshalAs(UnmanagedType.Bool)] out bool pbResult);
        [PreserveSig] int Compare(IntPtr pTheirs, uint matchType, [MarshalAs(UnmanagedType.Bool)] out bool pbResult);
        [PreserveSig] int GetUINT32(ref Guid guidKey, out uint punValue);
        [PreserveSig] int GetUINT64(ref Guid guidKey, out ulong punValue);
        [PreserveSig] int GetDouble(ref Guid guidKey, out double pfValue);
        [PreserveSig] int GetGUID(ref Guid guidKey, out Guid pguidValue);
        [PreserveSig] int GetStringLength(ref Guid guidKey, out uint pcchLength);
        [PreserveSig] int GetString(ref Guid guidKey, [MarshalAs(UnmanagedType.LPWStr)] string pwszValue, uint cchBufSize, out uint pcchLength);
        [PreserveSig] int GetAllocatedString(ref Guid guidKey, out IntPtr ppwszValue, out uint pcchLength);
        [PreserveSig] int GetBlobSize(ref Guid guidKey, out uint pcbBlobSize);
        [PreserveSig] int GetBlob(ref Guid guidKey, IntPtr pBuf, uint cbBufSize, out uint pcbBlobSize);
        [PreserveSig] int GetAllocatedBlob(ref Guid guidKey, out IntPtr ppBuf, out uint pcbSize);
        [PreserveSig] int GetUnknown(ref Guid guidKey, ref Guid riid, out IntPtr ppv);
        [PreserveSig] int SetItem(ref Guid guidKey, IntPtr value);
        [PreserveSig] int DeleteItem(ref Guid guidKey);
        [PreserveSig] int DeleteAllItems();
        [PreserveSig] int SetUINT32(ref Guid guidKey, uint unValue);
        [PreserveSig] int SetUINT64(ref Guid guidKey, ulong unValue);
        [PreserveSig] int SetDouble(ref Guid guidKey, double fValue);
        [PreserveSig] int SetGUID(ref Guid guidKey, ref Guid guidValue);
        [PreserveSig] int SetString(ref Guid guidKey, [MarshalAs(UnmanagedType.LPWStr)] string wszValue);
        [PreserveSig] int SetBlob(ref Guid guidKey, IntPtr pBuf, uint cbBufSize);
        [PreserveSig] int SetUnknown(ref Guid guidKey, IntPtr pUnknown);
        [PreserveSig] int LockStore();
        [PreserveSig] int UnlockStore();
        [PreserveSig] int GetCount(out uint pcItems);
        [PreserveSig] int GetItemByIndex(uint unIndex, out Guid pguidKey, IntPtr pValue);
        [PreserveSig] int CopyAllItems(IntPtr pDest);
        [PreserveSig] int ActivateObject(ref Guid riid, out IntPtr ppv);
        [PreserveSig] int ShutdownObject();
        [PreserveSig] int DetachObject();
    }

    // IMFGetService - lets us log which services the resolver asks for.
    [ComImport, Guid("fa993888-4383-415a-a930-dd472a8cf6f7"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFGetService
    {
        [PreserveSig] int GetService(ref Guid guidService, ref Guid riid, out IntPtr ppvObject);
    }

    // IMFSourceResolver : IUnknown + 7 methods, in this order (mfidl.idl).
    // Used by "wav" mode to create a real system media source from a local file.
    [ComImport, Guid("fbe5a32d-a497-4b61-bb85-97b1a848a6e3"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFSourceResolver
    {
        [PreserveSig] int CreateObjectFromURL([MarshalAs(UnmanagedType.LPWStr)] string url, uint flags, IntPtr props, out uint objectType, out IntPtr ppObject);
        [PreserveSig] int CreateObjectFromByteStream(IntPtr stream, [MarshalAs(UnmanagedType.LPWStr)] string url, uint flags, IntPtr props, out uint objectType, out IntPtr ppObject);
        [PreserveSig] int BeginCreateObjectFromURL([MarshalAs(UnmanagedType.LPWStr)] string url, uint flags, IntPtr props, out IntPtr cancelCookie, IntPtr callback, IntPtr state);
        [PreserveSig] int EndCreateObjectFromURL(IntPtr result, out uint objectType, out IntPtr ppObject);
        [PreserveSig] int BeginCreateObjectFromByteStream(IntPtr stream, [MarshalAs(UnmanagedType.LPWStr)] string url, uint flags, IntPtr props, out IntPtr cancelCookie, IntPtr callback, IntPtr state);
        [PreserveSig] int EndCreateObjectFromByteStream(IntPtr result, out uint objectType, out IntPtr ppObject);
        [PreserveSig] int CancelObjectCreation(IntPtr cancelCookie);
    }

    // IClassFactory - standard COM class factory used to instantiate the
    // real MPEG-4 handler from mfmp4srcsnk.dll directly (bypassing the
    // per-user CLSID override that points at this shim).
    [ComImport, Guid("00000001-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IClassFactory
    {
        [PreserveSig] int CreateInstance(IntPtr pUnkOuter, ref Guid riid, out IntPtr ppvObject);
        [PreserveSig] int LockServer([MarshalAs(UnmanagedType.Bool)] bool fLock);
    }

    [ComVisible(true)]
    [Guid("271C3902-6095-4C45-A22F-20091816EE9E")]
    [ClassInterface(ClassInterfaceType.None)]
    public class Mp4Handler : IMFByteStreamHandler, IMFAttributes, IMFActivate, IMFGetService, ICustomQueryInterface
    {
        // Logs every QueryInterface the native caller issues; NotHandled keeps
        // the CLR's default interface resolution intact.
        public CustomQueryInterfaceResult GetInterface(ref Guid iid, out IntPtr ppv)
        {
            Log.W("QueryInterface " + iid);
            ppv = IntPtr.Zero;
            return CustomQueryInterfaceResult.NotHandled;
        }

        readonly IMFAttributes store;
        int beginCount;

        // "real" mode: the genuine MPEG-4 handler from mfmp4srcsnk.dll, loaded
        // directly through DllGetClassObject so the per-user CLSID override does
        // not recurse back into this shim. Everything is forwarded to it while
        // the native hooks watch the D3D11/D3D12 shared-texture handoff.
        IMFByteStreamHandler realHandler;
        IMFActivate realActivate;
        IMFGetService realGetService;
        bool realMode;

        [DllImport("mfmp4srcsnk.dll", ExactSpelling = true)]
        static extern int DllGetClassObject(ref Guid rclsid, ref Guid riid, out IntPtr ppv);

        void CreateRealHandler()
        {
            realMode = true;
            Guid clsid = new Guid("271C3902-6095-4C45-A22F-20091816EE9E");
            Guid iidCf = new Guid("00000001-0000-0000-C000-000000000046");
            IntPtr cfPtr;
            int hr = DllGetClassObject(ref clsid, ref iidCf, out cfPtr);
            Log.W("real: DllGetClassObject(mfmp4srcsnk) -> 0x" + hr.ToString("X8") + " cf=0x" + cfPtr.ToInt64().ToString("X"));
            if (hr < 0 || cfPtr == IntPtr.Zero) return;
            IClassFactory factory = (IClassFactory)Marshal.GetObjectForIUnknown(cfPtr);
            Marshal.Release(cfPtr);
            Guid iidHandler = new Guid("bb420aa4-765b-4a1f-91fe-d6a8a143924c");
            IntPtr handlerPtr;
            hr = factory.CreateInstance(IntPtr.Zero, ref iidHandler, out handlerPtr);
            Log.W("real: CreateInstance(IMFByteStreamHandler) -> 0x" + hr.ToString("X8") + " obj=0x" + handlerPtr.ToInt64().ToString("X"));
            Marshal.ReleaseComObject(factory);
            if (hr < 0 || handlerPtr == IntPtr.Zero) return;
            try
            {
                realHandler = (IMFByteStreamHandler)Marshal.GetObjectForIUnknown(handlerPtr);
                // Attributes: the resolver sets them on this object; hand them
                // to the real handler by using its attribute store directly.
                Guid iidAttrs = new Guid("2cd2d921-c447-44a7-a13c-4adabfc247e3");
                IntPtr attrsPtr;
                if (Marshal.QueryInterface(handlerPtr, ref iidAttrs, out attrsPtr) == 0 && attrsPtr != IntPtr.Zero)
                {
                    realAttributes = (IMFAttributes)Marshal.GetObjectForIUnknown(attrsPtr);
                    Marshal.Release(attrsPtr);
                }
                Guid iidAct = new Guid("7fee9e9a-4a89-47a6-899c-b6a53a70fb67");
                IntPtr actPtr;
                if (Marshal.QueryInterface(handlerPtr, ref iidAct, out actPtr) == 0 && actPtr != IntPtr.Zero)
                {
                    realActivate = (IMFActivate)Marshal.GetObjectForIUnknown(actPtr);
                    Marshal.Release(actPtr);
                }
                Guid iidGs = new Guid("fa993888-4383-415a-a930-dd472a8cf6f7");
                IntPtr gsPtr;
                if (Marshal.QueryInterface(handlerPtr, ref iidGs, out gsPtr) == 0 && gsPtr != IntPtr.Zero)
                {
                    realGetService = (IMFGetService)Marshal.GetObjectForIUnknown(gsPtr);
                    Marshal.Release(gsPtr);
                }
                Log.W("real: handler ready (attrs=" + (realAttributes != null) + " activate=" + (realActivate != null) + " getservice=" + (realGetService != null) + ")");
            }
            finally
            {
                Marshal.Release(handlerPtr);
            }
        }

        IMFAttributes realAttributes;

        static string Mode
        {
            get
            {
                string m = Environment.GetEnvironmentVariable("MEDIASHIM_MODE");
                if (!string.IsNullOrEmpty(m)) return m;
                try
                {
                    string p = System.IO.Path.Combine(Log.Dir, "mediashim.mode");
                    if (File.Exists(p)) return File.ReadAllText(p).Trim();
                }
                catch { }
                return "fail";
            }
        }

        public Mp4Handler()
        {
            Log.W("== Mp4Handler created in pid " + System.Diagnostics.Process.GetCurrentProcess().Id + " ==");
            if (Mode == "real")
            {
                NativeHooks.Install();
                CreateRealHandler();
            }
            if (realAttributes != null)
            {
                store = realAttributes;
                Log.W("  attribute store = real mfmp4srcsnk handler");
                return;
            }
            IntPtr raw;
            int hr = MFCreateAttributesReal(out raw, 4);
            Log.W("  MFCreateAttributes -> 0x" + hr.ToString("X8"));
            if (hr >= 0)
            {
                store = (IMFAttributes)Marshal.GetObjectForIUnknown(raw);
                Marshal.Release(raw);
            }
        }

        [DllImport("mfplat.dll", EntryPoint = "MFCreateAttributes", ExactSpelling = true)]
        static extern int MFCreateAttributesReal(out IntPtr ppMFAttributes, uint cInitialSize);

        [DllImport("kernel32.dll", EntryPoint = "RtlCaptureStackBackTrace")]
        static extern ushort RtlCaptureStackBackTrace(uint framesToSkip, uint framesToCapture, IntPtr[] backTrace, out uint backTraceHash);

        [DllImport("ntdll.dll")]
        static extern void RtlCaptureContext(IntPtr contextRecord);

        [StructLayout(LayoutKind.Sequential)]
        struct MEMORY_BASIC_INFORMATION
        {
            public IntPtr BaseAddress;
            public IntPtr AllocationBase;
            public uint AllocationProtect;
            public UIntPtr RegionSize;
            public uint State;
            public uint Protect;
            public uint Type;
        }
        [DllImport("kernel32.dll")]
        static extern IntPtr VirtualQuery(IntPtr lpAddress, out MEMORY_BASIC_INFORMATION lpBuffer, IntPtr dwLength);

        static bool IsExecutable(IntPtr addr)
        {
            MEMORY_BASIC_INFORMATION mbi;
            if (VirtualQuery(addr, out mbi, (IntPtr)Marshal.SizeOf(typeof(MEMORY_BASIC_INFORMATION))) == IntPtr.Zero) return false;
            const uint EXEC = 0x10, EXEC_READ = 0x20, EXEC_RW = 0x40, EXEC_WC = 0x80;
            return (mbi.Protect & (EXEC | EXEC_READ | EXEC_RW | EXEC_WC)) != 0;
        }

        // Native (not managed) stack of the current thread, with every return
        // address resolved to module+offset to name the caller of a COM entry point.
        static void LogStack(string tag)
        {
            try
            {
                IntPtr[] frames = new IntPtr[48];
                uint hash;
                ushort n = RtlCaptureStackBackTrace(0, (uint)frames.Length, frames, out hash);
                for (int i = 0; i < n; i++)
                {
                    string m = MemProbe.ModuleOf(frames[i]);
                    Log.W("  " + tag + " bt[" + i + "] " + (m ?? ("0x" + frames[i].ToString("X"))));
                }
            }
            catch (Exception ex) { Log.W("  " + tag + " stack capture failed: " + ex.Message); }
        }

        // RtlCaptureStackBackTrace cannot unwind past the CLR interop stub, so the
        // native caller chain is recovered by scanning the raw stack from RSP for
        // qwords that point into executable module memory.
        static void LogNativeStack(string tag)
        {
            try
            {
                const int ContextSize = 1232;
                IntPtr ctx = Marshal.AllocHGlobal(ContextSize);
                try
                {
                    for (int i = 0; i < ContextSize; i += 8) Marshal.WriteInt64(ctx, i, 0);
                    RtlCaptureContext(ctx);
                    long rsp = Marshal.ReadInt64(ctx, 0x98); // x64 CONTEXT.Rsp
                    Log.W("  " + tag + " rsp=0x" + rsp.ToString("X"));
                    int misses = 0, printed = 0;
                    for (int i = 0; i < 32768 && printed < 80; i++)
                    {
                        byte[] b = MemProbe.Read((IntPtr)(rsp + i * 8), 8);
                        if (b == null) { if (++misses > 32) break; continue; }
                        misses = 0;
                        ulong v = BitConverter.ToUInt64(b, 0);
                        if (v < 0x10000) continue;
                        IntPtr a = (IntPtr)(long)v;
                        if (!IsExecutable(a)) continue;
                        string m = MemProbe.ModuleOf(a);
                        if (m == null) continue;
                        Log.W("  " + tag + " stk+" + (i * 8).ToString("X4") + ": " + m);
                        printed++;
                    }
                }
                finally { Marshal.FreeHGlobal(ctx); }
            }
            catch (Exception ex) { Log.W("  " + tag + " stack scan failed: " + ex.Message); }
        }

        ~Mp4Handler()
        {
            Log.W("== Mp4Handler finalized (released by the game) ==");
        }

        // ---------------- IMFAttributes (shared bodies) ----------------
        // The store is a real MF attribute store (MFCreateAttributes), keeping
        // the exact PROPVARIANT / GUID semantics MF expects.
        int A_GetItem(IntPtr pKey, IntPtr p)
        {
            Guid k;
            try { k = (Guid)Marshal.PtrToStructure(pKey, typeof(Guid)); } catch { k = Guid.Empty; }
            Log.W("GetItem " + k + " key=" + MemProbe.Describe(pKey));
            LogStack("GetItem");
            LogNativeStack("GetItem");
            // Diagnostic hold (MEDIASHIM_HOLD=<seconds>): lets an external tool
            // dump the process while the native caller is still on the stack.
            string hold = Environment.GetEnvironmentVariable("MEDIASHIM_HOLD");
            int holdSecs;
            if (!string.IsNullOrEmpty(hold) && int.TryParse(hold, out holdSecs) && holdSecs > 0)
            {
                Log.W("  HOLDING GetItem for " + holdSecs + "s (pid " + System.Diagnostics.Process.GetCurrentProcess().Id + ")");
                Thread.Sleep(holdSecs * 1000);
                Log.W("  HOLD done");
            }
            if (Environment.GetEnvironmentVariable("MEDIASHIM_BREAK") == "1") { Log.W("  DebugBreak requested"); DebugBreak(); }
            int hr = store.GetItem(pKey, p);
            if (realAttributes == null && hr == Hr.MF_E_ATTRIBUTENOTFOUND && p != IntPtr.Zero)
            {
                // The caller's key is not a GUID here (it points at an
                // MFMediaEngine object). Reply is selectable:
                //   MEDIASHIM_GETITEM_REPLY = empty (default) | u32 | unknown
                string reply = Environment.GetEnvironmentVariable("MEDIASHIM_GETITEM_REPLY") ?? "empty";
                Marshal.WriteInt64(p, 0);
                Marshal.WriteInt64(p, 8, 0);
                Marshal.WriteInt64(p, 16, 0);
                if (reply == "u32")
                {
                    Marshal.WriteInt16(p, 0, 19 /*VT_UI4*/);
                    Marshal.WriteInt32(p, 8, 1);
                }
                else if (reply == "unknown")
                {
                    Marshal.WriteInt16(p, 0, 13 /*VT_UNKNOWN*/);
                    Marshal.WriteIntPtr(p, 8, Marshal.GetIUnknownForObject(this));
                }
                Log.W("  -> not found; answering S_OK + " + reply);
                return Hr.S_OK;
            }
            return hr;
        }
        int A_GetItemType(ref Guid k, out uint t) { Log.W("GetItemType " + k); return store.GetItemType(ref k, out t); }
        int A_CompareItem(ref Guid k, IntPtr v, out bool r) { return store.CompareItem(ref k, v, out r); }
        int A_Compare(IntPtr o, uint m, out bool r) { return store.Compare(o, m, out r); }
        int A_GetUINT32(ref Guid k, out uint v) { Log.W("GetUINT32 " + k); return store.GetUINT32(ref k, out v); }
        int A_GetUINT64(ref Guid k, out ulong v) { return store.GetUINT64(ref k, out v); }
        int A_GetDouble(ref Guid k, out double v) { return store.GetDouble(ref k, out v); }
        int A_GetGUID(ref Guid k, out Guid v) { return store.GetGUID(ref k, out v); }
        int A_GetStringLength(ref Guid k, out uint l) { return store.GetStringLength(ref k, out l); }
        int A_GetString(ref Guid k, string s, uint n, out uint l) { return store.GetString(ref k, s, n, out l); }
        int A_GetAllocatedString(ref Guid k, out IntPtr s, out uint l) { return store.GetAllocatedString(ref k, out s, out l); }
        int A_GetBlobSize(ref Guid k, out uint n) { return store.GetBlobSize(ref k, out n); }
        int A_GetBlob(ref Guid k, IntPtr b, uint n, out uint m) { return store.GetBlob(ref k, b, n, out m); }
        int A_GetAllocatedBlob(ref Guid k, out IntPtr b, out uint n) { return store.GetAllocatedBlob(ref k, out b, out n); }
        int A_GetUnknown(ref Guid k, ref Guid iid, out IntPtr p) { Log.W("GetUnknown " + k); return store.GetUnknown(ref k, ref iid, out p); }
        int A_SetItem(ref Guid k, IntPtr v) { Log.W("SetItem " + k); return store.SetItem(ref k, v); }
        int A_DeleteItem(ref Guid k) { return store.DeleteItem(ref k); }
        int A_DeleteAllItems() { return store.DeleteAllItems(); }
        int A_SetUINT32(ref Guid k, uint v) { Log.W("SetUINT32 " + k + " = " + v); return store.SetUINT32(ref k, v); }
        int A_SetUINT64(ref Guid k, ulong v) { Log.W("SetUINT64 " + k + " = " + v); return store.SetUINT64(ref k, v); }
        int A_SetDouble(ref Guid k, double v) { return store.SetDouble(ref k, v); }
        int A_SetGUID(ref Guid k, ref Guid v) { Log.W("SetGUID " + k); return store.SetGUID(ref k, ref v); }
        int A_SetString(ref Guid k, string v) { Log.W("SetString " + k + " = " + v); return store.SetString(ref k, v); }
        int A_SetBlob(ref Guid k, IntPtr b, uint n) { Log.W("SetBlob " + k + " size=" + n); return store.SetBlob(ref k, b, n); }
        int A_SetUnknown(ref Guid k, IntPtr o) { Log.W("SetUnknown " + k); return store.SetUnknown(ref k, o); }
        int A_LockStore() { return store.LockStore(); }
        int A_UnlockStore() { return store.UnlockStore(); }
        int A_GetCount(out uint n) { return store.GetCount(out n); }
        int A_GetItemByIndex(uint i, out Guid k, IntPtr p) { return store.GetItemByIndex(i, out k, p); }
        int A_CopyAllItems(IntPtr d) { return store.CopyAllItems(d); }
        // ---------------- IMFAttributes explicit ----------------
        int IMFAttributes.GetItem(IntPtr k, IntPtr p) { return A_GetItem(k, p); }
        int IMFAttributes.GetItemType(ref Guid k, out uint t) { return A_GetItemType(ref k, out t); }
        int IMFAttributes.CompareItem(ref Guid k, IntPtr v, out bool r) { return A_CompareItem(ref k, v, out r); }
        int IMFAttributes.Compare(IntPtr o, uint m, out bool r) { return A_Compare(o, m, out r); }
        int IMFAttributes.GetUINT32(ref Guid k, out uint v) { return A_GetUINT32(ref k, out v); }
        int IMFAttributes.GetUINT64(ref Guid k, out ulong v) { return A_GetUINT64(ref k, out v); }
        int IMFAttributes.GetDouble(ref Guid k, out double v) { return A_GetDouble(ref k, out v); }
        int IMFAttributes.GetGUID(ref Guid k, out Guid v) { return A_GetGUID(ref k, out v); }
        int IMFAttributes.GetStringLength(ref Guid k, out uint l) { return A_GetStringLength(ref k, out l); }
        int IMFAttributes.GetString(ref Guid k, string s, uint n, out uint l) { return A_GetString(ref k, s, n, out l); }
        int IMFAttributes.GetAllocatedString(ref Guid k, out IntPtr s, out uint l) { return A_GetAllocatedString(ref k, out s, out l); }
        int IMFAttributes.GetBlobSize(ref Guid k, out uint n) { return A_GetBlobSize(ref k, out n); }
        int IMFAttributes.GetBlob(ref Guid k, IntPtr b, uint n, out uint m) { return A_GetBlob(ref k, b, n, out m); }
        int IMFAttributes.GetAllocatedBlob(ref Guid k, out IntPtr b, out uint n) { return A_GetAllocatedBlob(ref k, out b, out n); }
        int IMFAttributes.GetUnknown(ref Guid k, ref Guid iid, out IntPtr p) { return A_GetUnknown(ref k, ref iid, out p); }
        int IMFAttributes.SetItem(ref Guid k, IntPtr v) { return A_SetItem(ref k, v); }
        int IMFAttributes.DeleteItem(ref Guid k) { return A_DeleteItem(ref k); }
        int IMFAttributes.DeleteAllItems() { return A_DeleteAllItems(); }
        int IMFAttributes.SetUINT32(ref Guid k, uint v) { return A_SetUINT32(ref k, v); }
        int IMFAttributes.SetUINT64(ref Guid k, ulong v) { return A_SetUINT64(ref k, v); }
        int IMFAttributes.SetDouble(ref Guid k, double v) { return A_SetDouble(ref k, v); }
        int IMFAttributes.SetGUID(ref Guid k, ref Guid v) { return A_SetGUID(ref k, ref v); }
        int IMFAttributes.SetString(ref Guid k, string v) { return A_SetString(ref k, v); }
        int IMFAttributes.SetBlob(ref Guid k, IntPtr b, uint n) { return A_SetBlob(ref k, b, n); }
        int IMFAttributes.SetUnknown(ref Guid k, IntPtr o) { return A_SetUnknown(ref k, o); }
        int IMFAttributes.LockStore() { return A_LockStore(); }
        int IMFAttributes.UnlockStore() { return A_UnlockStore(); }
        int IMFAttributes.GetCount(out uint n) { return A_GetCount(out n); }
        int IMFAttributes.GetItemByIndex(uint i, out Guid k, IntPtr p) { return A_GetItemByIndex(i, out k, p); }
        int IMFAttributes.CopyAllItems(IntPtr d) { return A_CopyAllItems(d); }

        // ---------------- IMFByteStreamHandler explicit ----------------


        [DllImport("mfplat.dll", ExactSpelling = true)]
        static extern int MFCreateAsyncResult(IntPtr punkObject, IntPtr pCallback, IntPtr punkState, out IntPtr ppAsyncResult);
        [DllImport("mfplat.dll", ExactSpelling = true)]
        static extern int MFInvokeCallback(IntPtr pAsyncResult);
        [DllImport("kernel32.dll", ExactSpelling = true)]
        static extern void DebugBreak();

        IntPtr asyncResult;

        int IMFByteStreamHandler.BeginCreateObject(IntPtr pByteStream, string pwszURL, uint dwFlags,
                                                   IntPtr pProps, out IntPtr ppIUnknownCancelCookie,
                                                   IntPtr pCallback, IntPtr punkState)
        {
            beginCount++;
            ppIUnknownCancelCookie = IntPtr.Zero;
            Log.W("BeginCreateObject #" + beginCount + " stream=0x" + pByteStream.ToString("X") + " url='" + (pwszURL ?? "<null>") + "' flags=0x" + dwFlags.ToString("X") +
                  " props=0x" + pProps.ToString("X") + " cb=0x" + pCallback.ToString("X") + " state=0x" + punkState.ToString("X"));
            if (realHandler != null)
            {
                int rhr = realHandler.BeginCreateObject(pByteStream, pwszURL, dwFlags, pProps, out ppIUnknownCancelCookie, pCallback, punkState);
                Log.W("real BeginCreateObject -> 0x" + rhr.ToString("X8") + " cookie=0x" + ppIUnknownCancelCookie.ToString("X"));
                return rhr;
            }
            // Create the async result while the caller's arguments are alive: it
            // AddRefs the object, callback and state, so only the later
            // invocation is asynchronous.
            IntPtr self = Marshal.GetIUnknownForObject(this);
            int hr;
            try { hr = MFCreateAsyncResult(self, pCallback, punkState, out asyncResult); }
            finally { if (self != IntPtr.Zero) Marshal.Release(self); }
            Log.W("MFCreateAsyncResult -> 0x" + hr.ToString("X8") + " result=0x" + asyncResult.ToString("X"));
            if (!Hr.Ok(hr)) return hr;
            ThreadPool.QueueUserWorkItem(delegate { CompleteAsync(); });
            return Hr.S_OK;
        }

        void CompleteAsync()
        {
            Thread.Sleep(50);
            if (Mode == "wav") PrepareWavSource();
            IntPtr result = asyncResult;
            int hr = MFInvokeCallback(result);
            Log.W("MFInvokeCallback -> 0x" + hr.ToString("X8"));
            if (result != IntPtr.Zero) Marshal.Release(result);
            asyncResult = IntPtr.Zero;
        }

        // "wav" mode: hand the media engine a real system WAV media source
        // playing silence. A genuine MF source ends normally, so the media
        // engine raises ENDED. Created on the worker thread so the source
        // resolver's critical section (held while EndCreateObject runs) is not
        // re-entered.
        IntPtr wavSource;

        void PrepareWavSource()
        {
            try
            {
                string path = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "dx12bridge-title-silence.wav");
                int secs = 1;
                string s = Environment.GetEnvironmentVariable("MEDIASHIM_WAV_SECONDS");
                if (!string.IsNullOrEmpty(s)) int.TryParse(s, out secs);
                if (secs <= 0) secs = 1;
                if (!File.Exists(path) || new FileInfo(path).Length < 100) WriteSilenceWav(path, secs);
                Log.W("PrepareWavSource: " + path + " (" + new FileInfo(path).Length + " B)");
                IntPtr resPtr;
                int hr = MFCreateSourceResolver(out resPtr);
                Log.W("  MFCreateSourceResolver -> 0x" + hr.ToString("X8"));
                if (!Hr.Ok(hr)) return;
                IMFSourceResolver res = (IMFSourceResolver)Marshal.GetObjectForIUnknown(resPtr);
                Marshal.Release(resPtr);
                uint objType; IntPtr obj;
                hr = res.CreateObjectFromURL(path, 1 /*MF_RESOLUTION_MEDIASOURCE*/ | 0x10000 /*MF_RESOLUTION_READ*/, IntPtr.Zero, out objType, out obj);
                Log.W("  CreateObjectFromURL -> 0x" + hr.ToString("X8") + " type=" + objType + " obj=0x" + obj.ToString("X"));
                if (Hr.Ok(hr)) wavSource = obj;
                Marshal.ReleaseComObject(res);
            }
            catch (Exception ex) { Log.W("PrepareWavSource failed: " + ex); }
        }

        static void WriteSilenceWav(string path, int seconds)
        {
            int rate = 48000, ch = 2, bits = 16;
            int dataLen = rate * ch * (bits / 8) * seconds;
            using (FileStream fs = File.Create(path))
            using (BinaryWriter bw = new BinaryWriter(fs))
            {
                bw.Write(System.Text.Encoding.ASCII.GetBytes("RIFF"));
                bw.Write(36 + dataLen);
                bw.Write(System.Text.Encoding.ASCII.GetBytes("WAVE"));
                bw.Write(System.Text.Encoding.ASCII.GetBytes("fmt "));
                bw.Write(16);
                bw.Write((short)1);
                bw.Write((short)ch);
                bw.Write(rate);
                bw.Write(rate * ch * bits / 8);
                bw.Write((short)(ch * bits / 8));
                bw.Write((short)bits);
                bw.Write(System.Text.Encoding.ASCII.GetBytes("data"));
                bw.Write(dataLen);
                bw.Write(new byte[dataLen]);
            }
        }

        [DllImport("mfplat.dll", ExactSpelling = true)]
        static extern int MFCreateSourceResolver(out IntPtr ppISourceResolver);

        int IMFByteStreamHandler.EndCreateObject(IntPtr pResult, out uint pObjectType, out IntPtr ppObject)
        {
            pObjectType = 0;
            ppObject = IntPtr.Zero;
            if (realHandler != null)
            {
                int rhr = realHandler.EndCreateObject(pResult, out pObjectType, out ppObject);
                Log.W("real EndCreateObject -> 0x" + rhr.ToString("X8") + " type=" + pObjectType + " obj=0x" + ppObject.ToString("X"));
                return rhr;
            }
            string mode = Mode;
            Log.W("EndCreateObject result=0x" + pResult.ToString("X") + " mode=" + mode);
            if (mode == "eos")
            {
                try
                {
                    EosSource src = new EosSource();
                    ppObject = Marshal.GetIUnknownForObject(src);
                    pObjectType = 0; // MF_OBJECT_MEDIASOURCE
                    Log.W("EndCreateObject -> EosSource 0x" + ppObject.ToString("X"));
                    return Hr.S_OK;
                }
                catch (Exception ex)
                {
                    Log.W("EndCreateObject: EosSource failed: " + ex);
                    return Hr.E_FAIL;
                }
            }
            if (mode == "wav")
            {
                if (wavSource == IntPtr.Zero) { Log.W("EndCreateObject: wav mode but no source was prepared"); return Hr.E_FAIL; }
                Marshal.AddRef(wavSource);
                ppObject = wavSource;
                pObjectType = 0; // MF_OBJECT_MEDIASOURCE
                Log.W("EndCreateObject -> WAV source 0x" + ppObject.ToString("X"));
                return Hr.S_OK;
            }
            if (mode == "fail")
                return Hr.MF_E_UNSUPPORTED_BYTESTREAM_TYPE;
            return Hr.E_NOTIMPL;
        }

        int IMFByteStreamHandler.CancelObjectCreation(IntPtr pIUnknownCancelCookie)
        {
            Log.W("CancelObjectCreation cookie=0x" + pIUnknownCancelCookie.ToString("X"));
            if (realHandler != null) return realHandler.CancelObjectCreation(pIUnknownCancelCookie);
            return Hr.S_OK;
        }

        int IMFByteStreamHandler.GetMaxNumberOfBytesRequiredForResolution(out ulong pqwBytes)
        {
            pqwBytes = 0;
            Log.W("GetMaxNumberOfBytesRequiredForResolution");
            if (realHandler != null) return realHandler.GetMaxNumberOfBytesRequiredForResolution(out pqwBytes);
            return Hr.S_OK;
        }

        // ---------------- IMFActivate explicit ----------------
        int IMFActivate.GetItem(IntPtr k, IntPtr p) { return A_GetItem(k, p); }
        int IMFActivate.GetItemType(ref Guid k, out uint t) { return A_GetItemType(ref k, out t); }
        int IMFActivate.CompareItem(ref Guid k, IntPtr v, out bool r) { return A_CompareItem(ref k, v, out r); }
        int IMFActivate.Compare(IntPtr o, uint m, out bool r) { return A_Compare(o, m, out r); }
        int IMFActivate.GetUINT32(ref Guid k, out uint v) { return A_GetUINT32(ref k, out v); }
        int IMFActivate.GetUINT64(ref Guid k, out ulong v) { return A_GetUINT64(ref k, out v); }
        int IMFActivate.GetDouble(ref Guid k, out double v) { return A_GetDouble(ref k, out v); }
        int IMFActivate.GetGUID(ref Guid k, out Guid v) { return A_GetGUID(ref k, out v); }
        int IMFActivate.GetStringLength(ref Guid k, out uint l) { return A_GetStringLength(ref k, out l); }
        int IMFActivate.GetString(ref Guid k, string s, uint n, out uint l) { return A_GetString(ref k, s, n, out l); }
        int IMFActivate.GetAllocatedString(ref Guid k, out IntPtr s, out uint l) { return A_GetAllocatedString(ref k, out s, out l); }
        int IMFActivate.GetBlobSize(ref Guid k, out uint n) { return A_GetBlobSize(ref k, out n); }
        int IMFActivate.GetBlob(ref Guid k, IntPtr b, uint n, out uint m) { return A_GetBlob(ref k, b, n, out m); }
        int IMFActivate.GetAllocatedBlob(ref Guid k, out IntPtr b, out uint n) { return A_GetAllocatedBlob(ref k, out b, out n); }
        int IMFActivate.GetUnknown(ref Guid k, ref Guid iid, out IntPtr p) { return A_GetUnknown(ref k, ref iid, out p); }
        int IMFActivate.SetItem(ref Guid k, IntPtr v) { return A_SetItem(ref k, v); }
        int IMFActivate.DeleteItem(ref Guid k) { return A_DeleteItem(ref k); }
        int IMFActivate.DeleteAllItems() { return A_DeleteAllItems(); }
        int IMFActivate.SetUINT32(ref Guid k, uint v) { return A_SetUINT32(ref k, v); }
        int IMFActivate.SetUINT64(ref Guid k, ulong v) { return A_SetUINT64(ref k, v); }
        int IMFActivate.SetDouble(ref Guid k, double v) { return A_SetDouble(ref k, v); }
        int IMFActivate.SetGUID(ref Guid k, ref Guid v) { return A_SetGUID(ref k, ref v); }
        int IMFActivate.SetString(ref Guid k, string v) { return A_SetString(ref k, v); }
        int IMFActivate.SetBlob(ref Guid k, IntPtr b, uint n) { return A_SetBlob(ref k, b, n); }
        int IMFActivate.SetUnknown(ref Guid k, IntPtr o) { return A_SetUnknown(ref k, o); }
        int IMFActivate.LockStore() { return A_LockStore(); }
        int IMFActivate.UnlockStore() { return A_UnlockStore(); }
        int IMFActivate.GetCount(out uint n) { return A_GetCount(out n); }
        int IMFActivate.GetItemByIndex(uint i, out Guid k, IntPtr p) { return A_GetItemByIndex(i, out k, p); }
        int IMFActivate.CopyAllItems(IntPtr d) { return A_CopyAllItems(d); }

        int IMFActivate.ActivateObject(ref Guid riid, out IntPtr ppv)
        {
            Log.W("ActivateObject riid=" + riid);
            if (realActivate != null)
            {
                int rhr = realActivate.ActivateObject(ref riid, out ppv);
                Log.W("  real ActivateObject -> 0x" + rhr.ToString("X8") + " ppv=0x" + ppv.ToString("X"));
                return rhr;
            }
            ppv = IntPtr.Zero;
            IntPtr unk = Marshal.GetIUnknownForObject(this);
            try
            {
                int hr = Marshal.QueryInterface(unk, ref riid, out ppv);
                Log.W("  QueryInterface -> 0x" + hr.ToString("X8") + " ppv=0x" + ppv.ToString("X"));
                return hr;
            }
            finally { Marshal.Release(unk); }
        }

        int IMFActivate.ShutdownObject()
        {
            Log.W("ShutdownObject");
            if (realActivate != null) return realActivate.ShutdownObject();
            return Hr.S_OK;
        }

        int IMFActivate.DetachObject()
        {
            Log.W("DetachObject");
            if (realActivate != null) return realActivate.DetachObject();
            return Hr.S_OK;
        }

        int IMFGetService.GetService(ref Guid guidService, ref Guid riid, out IntPtr ppvObject)
        {
            Log.W("GetService service=" + guidService + " iid=" + riid);
            if (realGetService != null) return realGetService.GetService(ref guidService, ref riid, out ppvObject);
            ppvObject = IntPtr.Zero;
            return Hr.E_NOINTERFACE;
        }
    }
}






