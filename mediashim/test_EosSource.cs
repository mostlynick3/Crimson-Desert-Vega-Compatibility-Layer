// test_EosSource.cs - offline smoke test for MediaShim's EosSource.
//
// Run: csc /r:MediaShim.dll test_EosSource.cs && test_EosSource.exe
//
// Starts MF, exercises the event queue directly, then creates the source
// (which builds a real event queue and descriptors through mfplat), starts it
// and drains the queued events without blocking - a check that the COM interop
// marshals correctly.

using System;
using System.Runtime.InteropServices;
using MediaShim;

class TestEosSource
{
    [DllImport("mfplat.dll")]
    static extern int MFStartup(int version, int flags);
    [DllImport("mfplat.dll")]
    static extern int MFShutdown();

    const int MFStartupFull = 0x00020070;
    const uint NoWait = 1; // MF_EVENT_FLAG_NO_WAIT

    static void Main()
    {
        Console.WriteLine("MFStartup        -> 0x{0:X8}", MFStartup(MFStartupFull, 0));

        // the event queue in isolation: does the IMFMediaEventQueue declaration work?
        IntPtr qp;
        int qhr = Mf.MFCreateEventQueue(out qp);
        Console.WriteLine("MFCreateEventQueue -> 0x{0:X8} q=0x{1:X}", qhr, qp.ToInt64());
        IMFMediaEventQueue q = (IMFMediaEventQueue)Marshal.GetObjectForIUnknown(qp);
        Guid ext = Guid.Empty;
        Console.WriteLine("QueueEvent(201)  -> 0x{0:X8}", q.QueueEventParamVar(201, ref ext, 0, IntPtr.Zero));
        IntPtr ev;
        Console.WriteLine("GetEvent(no wait)-> 0x{0:X8}", q.GetEvent(NoWait, out ev));
        Console.WriteLine("Shutdown         -> 0x{0:X8}", q.Shutdown());
        Marshal.Release(qp);

        EosSource src = new EosSource();
        Console.WriteLine("EosSource ctor   -> ok");
        Console.WriteLine("Start            -> 0x{0:X8}", src.Start(IntPtr.Zero, IntPtr.Zero, IntPtr.Zero));
        for (int i = 0; i < 8; i++)
        {
            IntPtr e;
            int hr = src.GetEvent(NoWait, out e);
            Console.WriteLine("GetEvent[{0}]     -> 0x{1:X8} event=0x{2:X}", i, hr, e.ToInt64());
            if (hr < 0) break;
            Marshal.Release(e);
        }
        Console.WriteLine("Shutdown         -> 0x{0:X8}", src.Shutdown());
        MFShutdown();
        Console.WriteLine("done");
    }
}

