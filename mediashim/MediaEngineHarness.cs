// MediaEngineHarness - drives the real Windows Media Foundation Media Engine
// through the registered MPEG4 byte-stream handler (the MediaShim) outside the
// game, logging every media-engine event.
//
// It creates the media engine like the game does - CoCreateInstance on
// CLSID_MFMediaEngineClassFactory with MF_MEDIA_ENGINE_CALLBACK - then
// SetSource() on a local file; the source resolver picks up the per-user MP4
// handler override, which is our MediaShim.
//
// Usage:
//   MediaEngineHarness.exe <url-or-path> [seconds] [flags] [event]
//     flags : MF_MEDIA_ENGINE_CREATEFLAGS (1=audioonly 2=waitforstable 4=forcemute ...)
//     event : "video" also sets MF_MEDIA_ENGINE_VIDEO_OUTPUT_FORMAT + a hidden
//             playback window; default is headless.
//
// Build:
//   csc /nologo /target:exe /out:MediaEngineHarness.exe MediaEngineHarness.cs

using System;
using System.Runtime.InteropServices;
using System.Threading;

class Harness
{
    // ------------------------------------------------------------------ MF
    [DllImport("mfplat.dll", ExactSpelling = true)]
    static extern int MFStartup(int Version, int dwFlags);
    [DllImport("mfplat.dll", ExactSpelling = true)]
    static extern int MFShutdown();
    [DllImport("mfplat.dll", ExactSpelling = true)]
    static extern int MFCreateAttributes(out IntPtr ppMFAttributes, uint cInitialSize);

    [DllImport("user32.dll")]
    static extern IntPtr CreateWindowExW(uint exStyle, [MarshalAs(UnmanagedType.LPWStr)] string cls, [MarshalAs(UnmanagedType.LPWStr)] string name,
        uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);

    const int MF_VERSION = 0x20070;

    // ------------------------------------------------------- COM interfaces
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

    // IMFMediaEngine - full declaration, method order from the SDK IDL. Every
    // method is PreserveSig because several return raw values (double/USHORT/BOOL)
    // rather than HRESULT.
    [ComImport, Guid("98a1b0bb-03eb-4935-ae7c-93c1fa0e1c93"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaEngine
    {
        [PreserveSig] int GetError(out IntPtr error);
        [PreserveSig] int SetErrorCode(int error);
        [PreserveSig] int SetSourceElements(IntPtr elements);
        [PreserveSig] int SetSource([MarshalAs(UnmanagedType.BStr)] string url);
        [PreserveSig] int GetCurrentSource(out IntPtr url);
        [PreserveSig] ushort GetNetworkState();
        [PreserveSig] int GetPreload();
        [PreserveSig] int SetPreload(int preload);
        [PreserveSig] int GetBuffered(out IntPtr buffered);
        [PreserveSig] int Load();
        [PreserveSig] int CanPlayType([MarshalAs(UnmanagedType.BStr)] string type, out int answer);
        [PreserveSig] ushort GetReadyState();
        [PreserveSig] int IsSeeking();
        [PreserveSig] double GetCurrentTime();
        [PreserveSig] int SetCurrentTime(double time);
        [PreserveSig] double GetStartTime();
        [PreserveSig] double GetDuration();
        [PreserveSig] int IsPaused();
        [PreserveSig] double GetDefaultPlaybackRate();
        [PreserveSig] int SetDefaultPlaybackRate(double rate);
        [PreserveSig] double GetPlaybackRate();
        [PreserveSig] int SetPlaybackRate(double rate);
        [PreserveSig] int GetPlayed(out IntPtr played);
        [PreserveSig] int GetSeekable(out IntPtr seekable);
        [PreserveSig] int IsEnded();
        [PreserveSig] int GetAutoPlay();
        [PreserveSig] int SetAutoPlay(int autoplay);
        [PreserveSig] int GetLoop();
        [PreserveSig] int SetLoop(int loop);
        [PreserveSig] int Play();
        [PreserveSig] int Pause();
        [PreserveSig] int GetMuted();
        [PreserveSig] int SetMuted(int muted);
        [PreserveSig] double GetVolume();
        [PreserveSig] int SetVolume(double volume);
        [PreserveSig] int HasVideo();
        [PreserveSig] int HasAudio();
        [PreserveSig] int GetNativeVideoSize(out uint cx, out uint cy);
        [PreserveSig] int GetVideoAspectRatio(out uint cx, out uint cy);
        [PreserveSig] int Shutdown();
        [PreserveSig] int TransferVideoFrame(IntPtr surface, IntPtr src, IntPtr dst, IntPtr color);
        [PreserveSig] int OnVideoStreamTick(out long time);
    }

    [ComImport, Guid("4d645ace-26aa-4688-9be1-df3516990b93"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaEngineClassFactory
    {
        [PreserveSig] int CreateInstance(uint dwFlags, IMFAttributes pAttr, out IntPtr ppEngine);
        [PreserveSig] int CreateTimeRange(out IntPtr ppRange);
        [PreserveSig] int CreateError(out IntPtr ppError);
    }

    [ComImport, Guid("b44392da-499b-446b-a4cb-005fead0e6d5")]
    public class MFMediaEngineClassFactory { }

    [ComImport, Guid("fee7c112-e776-42b5-9bbf-0048524e2bd5"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaEngineNotify
    {
        [PreserveSig] int EventNotify(uint ev, IntPtr param1, uint param2);
    }

    [ComVisible(true)]
    [ClassInterface(ClassInterfaceType.None)]
    public class Notify : IMFMediaEngineNotify
    {
        static readonly object gate = new object();

        public static string Name(uint e)
        {
            switch (e)
            {
                case 1: return "LOADSTART";
                case 2: return "PROGRESS";
                case 3: return "SUSPEND";
                case 4: return "ABORT";
                case 5: return "ERROR";
                case 6: return "EMPTIED";
                case 7: return "STALLED";
                case 8: return "PLAY";
                case 9: return "PAUSE";
                case 10: return "LOADEDMETADATA";
                case 11: return "LOADEDDATA";
                case 12: return "WAITING";
                case 13: return "PLAYING";
                case 14: return "CANPLAY";
                case 15: return "CANPLAYTHROUGH";
                case 16: return "SEEKING";
                case 17: return "SEEKED";
                case 18: return "TIMEUPDATE";
                case 19: return "ENDED";
                case 20: return "RATECHANGE";
                case 21: return "DURATIONCHANGE";
                case 22: return "VOLUMECHANGE";
                case 1000: return "FORMATCHANGE";
                case 1001: return "PURGEQUEUEDEVENTS";
                case 1002: return "TIMELINE_MARKER";
                case 1003: return "BALANCECHANGE";
                case 1004: return "DOWNLOADCOMPLETE";
                case 1005: return "BUFFERINGSTARTED";
                case 1006: return "BUFFERINGENDED";
                case 1007: return "FRAMESTEPCOMPLETED";
                case 1008: return "NOTIFYSTABLESTATE";
                case 1009: return "FIRSTFRAMEREADY";
                case 1010: return "TRACKSCHANGE";
                case 1011: return "OPMINFO";
                case 1012: return "RESOURCELOST";
                case 1013: return "DELAYLOADEVENT_CHANGED";
                case 1014: return "STREAMRENDERINGERROR";
                case 1015: return "SUPPORTEDRATES_CHANGED";
                case 1016: return "AUDIOENDPOINTCHANGE";
                default: return "EVENT_" + e;
            }
        }

        public int EventNotify(uint ev, IntPtr param1, uint param2)
        {
            lock (gate)
                Console.WriteLine("{0,8:F3}  EVENT {1,-22} p1=0x{2:X} p2=0x{3:X}",
                    (DateTime.Now - Program.t0).TotalSeconds, Name(ev), param1.ToInt64(), param2);
            return 0;
        }
    }

    static class Program
    {
        public static DateTime t0;

        static void Main(string[] args)
        {
            string url = args.Length > 0 ? args[0] : @"C:\Users\Filip\AppData\Local\Temp\opencode\titleview_01.mp4";
            int seconds = args.Length > 1 ? int.Parse(args[1]) : 30;
            uint flags = args.Length > 2 ? uint.Parse(args[2]) : 0;
            bool video = args.Length > 3 && args[3] == "video";
            t0 = DateTime.Now;

            int hr = MFStartup(MF_VERSION, 0);
            Console.WriteLine("MFStartup -> 0x{0:X8}", hr);

            IntPtr attrPtr;
            hr = MFCreateAttributes(out attrPtr, 8);
            Console.WriteLine("MFCreateAttributes -> 0x{0:X8}", hr);
            IMFAttributes attrs = (IMFAttributes)Marshal.GetObjectForIUnknown(attrPtr);
            Marshal.Release(attrPtr);

            Notify notify = new Notify();
            IntPtr notifyUnk = Marshal.GetIUnknownForObject(notify);
            Guid cb = new Guid("c60381b8-83a4-41f8-a3d0-de05076849a9"); // MF_MEDIA_ENGINE_CALLBACK
            attrs.SetUnknown(ref cb, notifyUnk);

            if (video)
            {
                IntPtr hwnd = CreateWindowExW(0, "STATIC", "harness", 0x10000000 /*WS_VISIBLE*/,
                    0, 0, 320, 180, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
                Guid hw = new Guid("d988879b-67c9-4d92-baa7-6eadd446039d"); // MF_MEDIA_ENGINE_PLAYBACK_HWND
                attrs.SetUINT64(ref hw, (ulong)hwnd.ToInt64());
                Guid vf = new Guid("5066893c-8cf9-42bc-8b8a-472212e52726"); // MF_MEDIA_ENGINE_VIDEO_OUTPUT_FORMAT
                attrs.SetUINT32(ref vf, 22 /*DXGI_FORMAT_R8G8B8A8_UNORM*/);
                Console.WriteLine("video mode: hwnd=0x{0:X}", hwnd.ToInt64());
            }

            MFMediaEngineClassFactory factoryCo = new MFMediaEngineClassFactory();
            IMFMediaEngineClassFactory factory = (IMFMediaEngineClassFactory)factoryCo;
            IntPtr enginePtr;
            hr = factory.CreateInstance(flags, attrs, out enginePtr);
            Console.WriteLine("CreateInstance(flags=0x{0:X}) -> 0x{1:X8} engine=0x{2:X}", flags, hr, enginePtr.ToInt64());
            if (hr < 0 || enginePtr == IntPtr.Zero) { MFShutdown(); return; }

            IMFMediaEngine engine = (IMFMediaEngine)Marshal.GetObjectForIUnknown(enginePtr);
            Marshal.Release(enginePtr);

            hr = engine.SetSource(url);
            Console.WriteLine("SetSource('{0}') -> 0x{1:X8}", url, hr);
            hr = engine.Play();
            Console.WriteLine("Play -> 0x{0:X8}", hr);

            for (int i = 0; i < seconds * 10; i++)
            {
                Thread.Sleep(100);
                if (i % 5 == 4)
                    Console.WriteLine("{0,8:F3}  state    ended={1} paused={2} t={3:F3} dur={4:F3} ready={5} net={6} video={7} audio={8}",
                        (DateTime.Now - t0).TotalSeconds, engine.IsEnded(), engine.IsPaused(),
                        engine.GetCurrentTime(), engine.GetDuration(), engine.GetReadyState(),
                        engine.GetNetworkState(), engine.HasVideo(), engine.HasAudio());
                if (engine.IsEnded() != 0)
                {
                    Console.WriteLine("{0,8:F3}  ENDED observed", (DateTime.Now - t0).TotalSeconds);
                    Thread.Sleep(1500);
                    break;
                }
            }

            engine.Shutdown();
            Marshal.ReleaseComObject(engine);
            Marshal.Release(notifyUnk);
            MFShutdown();
            Console.WriteLine("done");
        }
    }
}
