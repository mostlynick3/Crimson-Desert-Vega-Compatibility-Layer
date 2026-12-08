// EosSource - a minimal Media Foundation media source for the MediaShim handler.
//
// It lets the game's title/logo media element finish where the real MP4 video
// cannot be presented (D3D11->D3D12 shared-texture interop fails under vkd3d).
// One stream is exposed (NV12 video, or PCM audio with MEDIASHIM_STREAM=audio).
// Start queues MESourceStarted -> MENewStream -> MEStreamStarted; RequestSample
// delivers silent samples and, once the duration is reached, ends the stream
// and the presentation - the same events a finished intro video produces.
//
// Everything that can be a real MF object is one: the event queue, descriptors
// and media type come from mfplat. Only IMFMediaSource and IMFMediaStream are
// hand-written.

using System;
using System.Runtime.InteropServices;

namespace MediaShim
{
    [ComImport, Guid("36f846fc-2256-48b6-b58e-e2b638316581"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaEventQueue
    {
        [PreserveSig] int GetEvent(uint dwFlags, out IntPtr ppEvent);
        [PreserveSig] int BeginGetEvent(IntPtr pCallback, IntPtr punkState);
        [PreserveSig] int EndGetEvent(IntPtr pResult, out IntPtr ppEvent);
        [PreserveSig] int QueueEvent(IntPtr pEvent);
        [PreserveSig] int QueueEventParamVar(int met, ref Guid guidExtendedType, int hrStatus, IntPtr pvValue);
        [PreserveSig] int QueueEventParamUnk(int met, ref Guid guidExtendedType, int hrStatus, IntPtr punk);
        [PreserveSig] int Shutdown();
    }

    [ComImport, Guid("279a808d-aec7-40c8-9c6b-a6b492c78a66"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaSource
    {
        [PreserveSig] int GetEvent(uint dwFlags, out IntPtr ppEvent);
        [PreserveSig] int BeginGetEvent(IntPtr pCallback, IntPtr punkState);
        [PreserveSig] int EndGetEvent(IntPtr pResult, out IntPtr ppEvent);
        [PreserveSig] int QueueEvent(int met, ref Guid guidExtendedType, int hrStatus, IntPtr pvValue);
        [PreserveSig] int GetCharacteristics(out uint pdwCharacteristics);
        [PreserveSig] int CreatePresentationDescriptor(out IntPtr ppPresentationDescriptor);
        [PreserveSig] int Start(IntPtr pPresentationDescriptor, IntPtr pguidTimeFormat, IntPtr pvarStartPosition);
        [PreserveSig] int Stop();
        [PreserveSig] int Pause();
        [PreserveSig] int Shutdown();
    }

    [ComImport, Guid("d182108f-4ec6-443f-aa42-a71106ec825f"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaStream
    {
        [PreserveSig] int GetEvent(uint dwFlags, out IntPtr ppEvent);
        [PreserveSig] int BeginGetEvent(IntPtr pCallback, IntPtr punkState);
        [PreserveSig] int EndGetEvent(IntPtr pResult, out IntPtr ppEvent);
        [PreserveSig] int QueueEvent(int met, ref Guid guidExtendedType, int hrStatus, IntPtr pvValue);
        [PreserveSig] int GetMediaSource(out IntPtr ppMediaSource);
        [PreserveSig] int GetStreamDescriptor(out IntPtr ppStreamDescriptor);
        [PreserveSig] int RequestSample(IntPtr pToken);
    }

    [ComImport, Guid("045fa593-8799-42b8-bc8d-8968c6453507"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaBuffer
    {
        [PreserveSig] int Lock(out IntPtr ppbBuffer, out uint pcbMaxLength, out uint pcbCurrentLength);
        [PreserveSig] int Unlock();
        [PreserveSig] int GetCurrentLength(out uint pcbCurrentLength);
        [PreserveSig] int SetCurrentLength(uint cbCurrentLength);
        [PreserveSig] int GetMaxLength(out uint pcbMaxLength);
    }

    // IMFSample : IMFAttributes + 14 methods. Declared in full because .NET
    // interop does not lay out an inherited [ComImport] interface's base methods.
    [ComImport, Guid("c40a00f2-b93a-4d80-ae8c-5a1c634f58e4"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFSample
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
        [PreserveSig] int GetSampleFlags(out uint pdwSampleFlags);
        [PreserveSig] int SetSampleFlags(uint dwSampleFlags);
        [PreserveSig] int GetSampleTime(out long phnsSampleTime);
        [PreserveSig] int SetSampleTime(long hnsSampleTime);
        [PreserveSig] int GetSampleDuration(out long phnsSampleDuration);
        [PreserveSig] int SetSampleDuration(long hnsSampleDuration);
        [PreserveSig] int GetBufferCount(out uint pdwBufferCount);
        [PreserveSig] int GetBufferByIndex(uint dwIndex, out IntPtr ppBuffer);
        [PreserveSig] int ConvertToContiguousBuffer(out IntPtr ppBuffer);
        [PreserveSig] int AddBuffer(IMFMediaBuffer pBuffer);
        [PreserveSig] int RemoveBufferByIndex(uint dwIndex);
        [PreserveSig] int RemoveAllBuffers();
        [PreserveSig] int GetTotalLength(out uint pcbTotalLength);
        [PreserveSig] int CopyToBuffer(IMFMediaBuffer pBuffer);
    }

    // IMFMediaSourceEx : IMFMediaSource + 3 methods. The media engine uses it to
    // hand over a D3D manager and to read source/stream attributes.
    [ComImport, Guid("3c9b2eb9-86d5-4514-a394-f56664f9f0d8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaSourceEx
    {
        [PreserveSig] int GetEvent(uint dwFlags, out IntPtr ppEvent);
        [PreserveSig] int BeginGetEvent(IntPtr pCallback, IntPtr punkState);
        [PreserveSig] int EndGetEvent(IntPtr pResult, out IntPtr ppEvent);
        [PreserveSig] int QueueEvent(int met, ref Guid guidExtendedType, int hrStatus, IntPtr pvValue);
        [PreserveSig] int GetCharacteristics(out uint pdwCharacteristics);
        [PreserveSig] int CreatePresentationDescriptor(out IntPtr ppPresentationDescriptor);
        [PreserveSig] int Start(IntPtr pPresentationDescriptor, IntPtr pguidTimeFormat, IntPtr pvarStartPosition);
        [PreserveSig] int Stop();
        [PreserveSig] int Pause();
        [PreserveSig] int Shutdown();
        [PreserveSig] int GetSourceAttributes(out IntPtr ppAttributes);
        [PreserveSig] int GetStreamAttributes(uint dwStreamIdentifier, out IntPtr ppAttributes);
        [PreserveSig] int SetD3DManager(IntPtr pManager);
    }

    // IMFPresentationDescriptor : IMFAttributes + 5 methods. Declared in full:
    // .NET COM interop does not lay out base-interface methods first for
    // inherited [ComImport] interfaces.
    [ComImport, Guid("03cb2711-24d7-4db6-a17f-f3a7a479a536"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFPresentationDescriptor
    {
        [PreserveSig] int GetItem(IntPtr k, IntPtr v);
        [PreserveSig] int GetItemType(IntPtr k, IntPtr t);
        [PreserveSig] int CompareItem(IntPtr k, IntPtr v, IntPtr r);
        [PreserveSig] int Compare(IntPtr o, uint m, IntPtr r);
        [PreserveSig] int GetUINT32(IntPtr k, IntPtr v);
        [PreserveSig] int GetUINT64(IntPtr k, IntPtr v);
        [PreserveSig] int GetDouble(IntPtr k, IntPtr v);
        [PreserveSig] int GetGUID(IntPtr k, IntPtr v);
        [PreserveSig] int GetStringLength(IntPtr k, IntPtr l);
        [PreserveSig] int GetString(IntPtr k, IntPtr s, uint n, IntPtr l);
        [PreserveSig] int GetAllocatedString(IntPtr k, IntPtr s, IntPtr l);
        [PreserveSig] int GetBlobSize(IntPtr k, IntPtr n);
        [PreserveSig] int GetBlob(IntPtr k, IntPtr b, uint n, IntPtr m);
        [PreserveSig] int GetAllocatedBlob(IntPtr k, IntPtr b, IntPtr n);
        [PreserveSig] int GetUnknown(IntPtr k, IntPtr iid, IntPtr p);
        [PreserveSig] int SetItem(IntPtr k, IntPtr v);
        [PreserveSig] int DeleteItem(IntPtr k);
        [PreserveSig] int DeleteAllItems();
        [PreserveSig] int SetUINT32(IntPtr k, uint v);
        [PreserveSig] int SetUINT64(IntPtr k, ulong v);
        [PreserveSig] int SetDouble(IntPtr k, double v);
        [PreserveSig] int SetGUID(IntPtr k, IntPtr v);
        [PreserveSig] int SetString(IntPtr k, IntPtr v);
        [PreserveSig] int SetBlob(IntPtr k, IntPtr b, uint n);
        [PreserveSig] int SetUnknown(IntPtr k, IntPtr o);
        [PreserveSig] int LockStore();
        [PreserveSig] int UnlockStore();
        [PreserveSig] int GetCount(out uint n);
        [PreserveSig] int GetItemByIndex(uint i, out Guid k, IntPtr p);
        [PreserveSig] int CopyAllItems(IntPtr d);
        [PreserveSig] int GetStreamDescriptorCount(out uint count);
        [PreserveSig] int GetStreamDescriptorByIndex(uint index, [MarshalAs(UnmanagedType.Bool)] out bool selected, out IntPtr descriptor);
        [PreserveSig] int SelectStream(uint index);
        [PreserveSig] int DeselectStream(uint index);
        [PreserveSig] int Clone(out IntPtr clone);
    }

    public static class Mf
    {
        public const int MESourceStarted = 201;
        public const int MEStreamStarted = 202;
        public const int MENewStream = 205;
        public const int MEEndOfPresentation = 211;
        public const int MEEndOfStream = 212;
        public const int MEMediaSample = 213;
        public const int MF_E_END_OF_STREAM = unchecked((int)0xC00D3E84);

        [DllImport("mfplat.dll", ExactSpelling = true)]
        public static extern int MFCreateEventQueue(out IntPtr ppMediaEventQueue);
        [DllImport("mfplat.dll", ExactSpelling = true)]
        public static extern int MFCreateMediaType(out IntPtr ppMFType);
        [DllImport("mfplat.dll", ExactSpelling = true)]
        public static extern int MFCreateStreamDescriptor(uint dwStreamIdentifier, uint cMediaTypes, IntPtr[] apMediaTypes, out IntPtr ppDescriptor);
        [DllImport("mfplat.dll", ExactSpelling = true)]
        public static extern int MFCreatePresentationDescriptor(uint cStreamDescriptors, IntPtr[] apStreamDescriptors, out IntPtr ppPresentationDescriptor);
        [DllImport("mfplat.dll", ExactSpelling = true)]
        public static extern int MFCreateAttributes(out IntPtr ppMFAttributes, uint cInitialSize);
        [DllImport("mfplat.dll", ExactSpelling = true)]
        public static extern int MFCreateSample(out IntPtr ppIMFSample);
        [DllImport("mfplat.dll", ExactSpelling = true)]
        public static extern int MFCreateMemoryBuffer(uint cbMaxLength, out IntPtr ppBuffer);

        public static readonly Guid MF_MT_MAJOR_TYPE = new Guid("48eba18e-f8c9-4687-bf11-0a74c9f96a8f");
        public static readonly Guid MF_MT_SUBTYPE = new Guid("f7e34c9a-42e8-4714-b74b-cb29d72c35e5");
        public static readonly Guid MF_MT_FRAME_SIZE = new Guid("1652c33d-d6b2-4012-b834-72030849a37d");
        public static readonly Guid MF_MT_INTERLACE_MODE = new Guid("e2724bb8-e676-4806-b4b2-a8d6efb44ccd");
        public static readonly Guid MF_MT_ALL_SAMPLES_INDEPENDENT = new Guid("c9173739-5e56-461c-b713-46fb995cb95f");
        public static readonly Guid MFMediaType_Video = new Guid("73646976-0000-0010-8000-00AA00389B71");
        public static readonly Guid MFVideoFormat_NV12 = new Guid("3231564E-0000-0010-8000-00AA00389B71");
        public static readonly Guid MFMediaType_Audio = new Guid("73647561-0000-0010-8000-00AA00389B71");
        public static readonly Guid MFAudioFormat_PCM = new Guid("00000001-0000-0010-8000-00AA00389B71");
        public static readonly Guid MF_MT_AUDIO_NUM_CHANNELS = new Guid("37e48bf5-645e-4c5b-89de-ada9e29b696a");
        public static readonly Guid MF_MT_AUDIO_SAMPLES_PER_SECOND = new Guid("5faeeae7-0290-4c31-9e8a-c534f68d9dba");
        public static readonly Guid MF_MT_AUDIO_BITS_PER_SAMPLE = new Guid("f2deb57f-40fa-4764-aa33-ed4f2d1ff669");
        public static readonly Guid MF_MT_AUDIO_BLOCK_ALIGNMENT = new Guid("322de230-9eeb-43bd-ab7a-ff412251541d");
        public static readonly Guid MF_MT_AUDIO_AVG_BYTES_PER_SECOND = new Guid("1aab75c8-cfef-451c-ab95-ac034b8e1731");
        public static readonly Guid MF_PD_DURATION = new Guid("6c990d33-bb8e-477a-8598-0d5d96fcd88a");
        public static readonly Guid MF_BYTESTREAM_SERVICE = new Guid("ab025e2b-16d9-4180-a127-ba6c70156161");
        public static readonly Guid IID_IPropertyStore = new Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99");

        [DllImport("propsys.dll", ExactSpelling = true)]
        public static extern int PSCreateMemoryPropertyStore(ref Guid riid, out IntPtr ppv);
    }

    [ComVisible(true)]
    [ClassInterface(ClassInterfaceType.None)]
    public class EosSource : IMFMediaSource, IMFMediaSourceEx, IMFAttributes, IMFGetService, ICustomQueryInterface
    {
        // A managed exception can be swallowed by the CLR interop layer, which
        // only returns an HRESULT to COM; log every first-chance exception.
        static bool exceptionLogInstalled;
        static void InstallExceptionLog()
        {
            if (exceptionLogInstalled) return;
            exceptionLogInstalled = true;
            AppDomain.CurrentDomain.FirstChanceException += delegate (object s, System.Runtime.ExceptionServices.FirstChanceExceptionEventArgs e)
            {
                Log.W("!!! FirstChanceException: " + e.Exception);
            };
        }

        public CustomQueryInterfaceResult GetInterface(ref Guid iid, out IntPtr ppv)
        {
            Log.W("EosSource QueryInterface " + iid);
            ppv = IntPtr.Zero;
            return CustomQueryInterfaceResult.NotHandled;
        }
        readonly IMFMediaEventQueue queue;
        readonly IMFAttributes sourceAttributes;
        IntPtr presentationDescriptor;
        EosStream stream;
        int started;
        internal readonly long DurationHns;

        static long ReadDurationHns()
        {
            string s = Environment.GetEnvironmentVariable("MEDIASHIM_EOS_SECONDS");
            double secs;
            if (string.IsNullOrEmpty(s) || !double.TryParse(s, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out secs) || secs <= 0)
                secs = 2.0;
            return (long)(secs * 10000000.0);
        }

        public EosSource()
        {
            Log.W("EosSource ctor");
            DurationHns = ReadDurationHns();
            Log.W("  presentation duration: " + (DurationHns / 10000000.0).ToString("F2") + " s");
            InstallExceptionLog();
            IntPtr queuePtr;
            int hr = Mf.MFCreateEventQueue(out queuePtr);
            Log.W("  MFCreateEventQueue -> 0x" + hr.ToString("X8") + " q=0x" + queuePtr.ToString("X"));
            if (!Hr.Ok(hr)) throw new COMException("MFCreateEventQueue", hr);
            queue = (IMFMediaEventQueue)Marshal.GetObjectForIUnknown(queuePtr);
            Marshal.Release(queuePtr);

            IntPtr attrPtr;
            hr = Mf.MFCreateAttributes(out attrPtr, 8);
            Log.W("  MFCreateAttributes -> 0x" + hr.ToString("X8") + " attrs=0x" + attrPtr.ToString("X"));
            if (Hr.Ok(hr))
            {
                sourceAttributes = (IMFAttributes)Marshal.GetObjectForIUnknown(attrPtr);
                Marshal.Release(attrPtr);
            }

            IntPtr mediaType;
            hr = Mf.MFCreateMediaType(out mediaType);
            Log.W("  MFCreateMediaType -> 0x" + hr.ToString("X8") + " mt=0x" + mediaType.ToString("X"));
            IMFAttributes attrs = (IMFAttributes)Marshal.GetObjectForIUnknown(mediaType);
            Guid k;
            bool audio = string.Equals(Environment.GetEnvironmentVariable("MEDIASHIM_STREAM"), "audio", StringComparison.OrdinalIgnoreCase);
            Log.W("  stream kind: " + (audio ? "audio" : "video"));
            if (audio)
            {
                Guid v = Mf.MFMediaType_Audio;
                k = Mf.MF_MT_MAJOR_TYPE; attrs.SetGUID(ref k, ref v);
                Guid sub = Mf.MFAudioFormat_PCM;
                k = Mf.MF_MT_SUBTYPE; attrs.SetGUID(ref k, ref sub);
                k = Mf.MF_MT_AUDIO_NUM_CHANNELS; attrs.SetUINT32(ref k, 2);
                k = Mf.MF_MT_AUDIO_SAMPLES_PER_SECOND; attrs.SetUINT32(ref k, 48000);
                k = Mf.MF_MT_AUDIO_BITS_PER_SAMPLE; attrs.SetUINT32(ref k, 16);
                k = Mf.MF_MT_AUDIO_BLOCK_ALIGNMENT; attrs.SetUINT32(ref k, 4);
                k = Mf.MF_MT_AUDIO_AVG_BYTES_PER_SECOND; attrs.SetUINT32(ref k, 192000);
            }
            else
            {
                Guid v = Mf.MFMediaType_Video;
                k = Mf.MF_MT_MAJOR_TYPE; attrs.SetGUID(ref k, ref v);
                Guid sub = Mf.MFVideoFormat_NV12;
                k = Mf.MF_MT_SUBTYPE; attrs.SetGUID(ref k, ref sub);
                k = Mf.MF_MT_FRAME_SIZE; attrs.SetUINT64(ref k, ((ulong)1280 << 32) | 720);
                k = Mf.MF_MT_INTERLACE_MODE; attrs.SetUINT32(ref k, 2);
                k = Mf.MF_MT_ALL_SAMPLES_INDEPENDENT; attrs.SetUINT32(ref k, 1);
            }
            Marshal.ReleaseComObject(attrs);

            IntPtr streamDescriptor;
            hr = Mf.MFCreateStreamDescriptor(1, 1, new IntPtr[] { mediaType }, out streamDescriptor);
            Log.W("  MFCreateStreamDescriptor -> 0x" + hr.ToString("X8") + " sd=0x" + streamDescriptor.ToString("X"));
            Marshal.Release(mediaType);

            hr = Mf.MFCreatePresentationDescriptor(1, new IntPtr[] { streamDescriptor }, out presentationDescriptor);
            Log.W("  MFCreatePresentationDescriptor -> 0x" + hr.ToString("X8") + " pd=0x" + presentationDescriptor.ToString("X"));
            if (Hr.Ok(hr) && presentationDescriptor != IntPtr.Zero)
            {
                IMFAttributes pdAttrs = (IMFAttributes)Marshal.GetObjectForIUnknown(presentationDescriptor);
                k = Mf.MF_PD_DURATION;
                int ahr = pdAttrs.SetUINT64(ref k, (ulong)DurationHns);
                Log.W("  PD SetUINT64(MF_PD_DURATION) -> 0x" + ahr.ToString("X8"));
                // A source hands out a PD with its default streams selected.
                int shr = ((IMFPresentationDescriptor)pdAttrs).SelectStream(0);
                Log.W("  PD SelectStream(0) -> 0x" + shr.ToString("X8"));
                Marshal.ReleaseComObject(pdAttrs);
            }

            stream = new EosStream(this, streamDescriptor);
            Marshal.Release(streamDescriptor);
        }

        internal IMFMediaEventQueue Queue { get { return queue; } }

        public int GetEvent(uint dwFlags, out IntPtr ppEvent) { return queue.GetEvent(dwFlags, out ppEvent); }
        public int BeginGetEvent(IntPtr pCallback, IntPtr punkState) { return queue.BeginGetEvent(pCallback, punkState); }
        public int EndGetEvent(IntPtr pResult, out IntPtr ppEvent) { return queue.EndGetEvent(pResult, out ppEvent); }
        public int QueueEvent(int met, ref Guid guidExtendedType, int hrStatus, IntPtr pvValue) { return queue.QueueEventParamVar(met, ref guidExtendedType, hrStatus, pvValue); }

        public int GetCharacteristics(out uint pdwCharacteristics)
        {
            pdwCharacteristics = 0;
            Log.W("EosSource::GetCharacteristics");
            return Hr.S_OK;
        }

        public int CreatePresentationDescriptor(out IntPtr ppPresentationDescriptor)
        {
            Log.W("EosSource::CreatePresentationDescriptor");
            ppPresentationDescriptor = presentationDescriptor;
            if (ppPresentationDescriptor == IntPtr.Zero) return Hr.MF_E_INVALIDREQUEST;
            Marshal.AddRef(ppPresentationDescriptor);
            return Hr.S_OK;
        }

        public int Start(IntPtr pPresentationDescriptor, IntPtr pguidTimeFormat, IntPtr pvarStartPosition)
        {
            Log.W("EosSource::Start pd=0x" + pPresentationDescriptor.ToString("X") + " started=" + started);
            if (started != 0) return Hr.MF_E_INVALIDREQUEST;
            started = 1;
            Guid ext = Guid.Empty;
            int hr = queue.QueueEventParamVar(Mf.MESourceStarted, ref ext, 0, IntPtr.Zero);
            Log.W("  QueueEvent(MESourceStarted) -> 0x" + hr.ToString("X8"));
            IntPtr unk = Marshal.GetIUnknownForObject(stream);
            hr = queue.QueueEventParamUnk(Mf.MENewStream, ref ext, 0, unk);
            Log.W("  QueueEventParamUnk(MENewStream) -> 0x" + hr.ToString("X8"));
            Marshal.Release(unk);
            hr = stream.QueueEvent(Mf.MEStreamStarted);
            Log.W("  Stream QueueEvent(MEStreamStarted) -> 0x" + hr.ToString("X8"));
            // End of stream/presentation is raised only after the sink has
            // pulled every sample (see EosStream.RequestSample). Ending the
            // stream here, before any sample was requested, leaves the media
            // engine's clock at 0: it raises TIMEUPDATE but never ENDED.
            return Hr.S_OK;
        }

        internal int EndPresentation()
        {
            Guid ext = Guid.Empty;
            int hr = queue.QueueEventParamVar(Mf.MEEndOfPresentation, ref ext, 0, IntPtr.Zero);
            Log.W("  QueueEvent(MEEndOfPresentation) -> 0x" + hr.ToString("X8"));
            return hr;
        }

        public int Stop()
        {
            Log.W("EosSource::Stop");
            Guid ext = Guid.Empty;
            queue.QueueEventParamVar(207 /*MESourceStopped*/, ref ext, 0, IntPtr.Zero);
            return Hr.S_OK;
        }

        public int Pause()
        {
            Log.W("EosSource::Pause");
            return Hr.S_OK;
        }

        public int Shutdown()
        {
            Log.W("EosSource::Shutdown");
            string hold = Environment.GetEnvironmentVariable("MEDIASHIM_HOLD");
            int holdSecs;
            if (!string.IsNullOrEmpty(hold) && int.TryParse(hold, out holdSecs) && holdSecs > 0)
            {
                Log.W("  HOLDING Shutdown for " + holdSecs + "s (pid " + System.Diagnostics.Process.GetCurrentProcess().Id + ")");
                System.Threading.Thread.Sleep(holdSecs * 1000);
                Log.W("  HOLD done");
            }
            queue.Shutdown();
            return Hr.S_OK;
        }

        // ---------------- IMFMediaSourceEx ----------------
        int IMFMediaSourceEx.GetEvent(uint f, out IntPtr e) { return GetEvent(f, out e); }
        int IMFMediaSourceEx.BeginGetEvent(IntPtr cb, IntPtr st) { return BeginGetEvent(cb, st); }
        int IMFMediaSourceEx.EndGetEvent(IntPtr r, out IntPtr e) { return EndGetEvent(r, out e); }
        int IMFMediaSourceEx.QueueEvent(int met, ref Guid ext, int st, IntPtr v) { return QueueEvent(met, ref ext, st, v); }
        int IMFMediaSourceEx.GetCharacteristics(out uint c) { return GetCharacteristics(out c); }
        int IMFMediaSourceEx.CreatePresentationDescriptor(out IntPtr pd) { return CreatePresentationDescriptor(out pd); }
        int IMFMediaSourceEx.Start(IntPtr pd, IntPtr tf, IntPtr sp) { return Start(pd, tf, sp); }
        int IMFMediaSourceEx.Stop() { return Stop(); }
        int IMFMediaSourceEx.Pause() { return Pause(); }
        int IMFMediaSourceEx.Shutdown() { return Shutdown(); }

        public int GetSourceAttributes(out IntPtr ppAttributes)
        {
            Log.W("EosSource::GetSourceAttributes");
            ppAttributes = sourceAttributes == null ? IntPtr.Zero : Marshal.GetIUnknownForObject(sourceAttributes);
            return ppAttributes == IntPtr.Zero ? Hr.E_FAIL : Hr.S_OK;
        }

        public int GetStreamAttributes(uint streamId, out IntPtr ppAttributes)
        {
            Log.W("EosSource::GetStreamAttributes id=" + streamId);
            ppAttributes = stream == null ? IntPtr.Zero : stream.GetAttributes();
            return ppAttributes == IntPtr.Zero ? Hr.E_FAIL : Hr.S_OK;
        }

        public int SetD3DManager(IntPtr pManager)
        {
            Log.W("EosSource::SetD3DManager 0x" + pManager.ToString("X"));
            return Hr.S_OK;
        }

        // ---------------- IMFAttributes (on the source itself) ----------------
        int IMFAttributes.GetItem(IntPtr k, IntPtr p) { return sourceAttributes.GetItem(k, p); }
        int IMFAttributes.GetItemType(ref Guid k, out uint t) { return sourceAttributes.GetItemType(ref k, out t); }
        int IMFAttributes.CompareItem(ref Guid k, IntPtr v, out bool r) { return sourceAttributes.CompareItem(ref k, v, out r); }
        int IMFAttributes.Compare(IntPtr o, uint m, out bool r) { return sourceAttributes.Compare(o, m, out r); }
        int IMFAttributes.GetUINT32(ref Guid k, out uint v) { return sourceAttributes.GetUINT32(ref k, out v); }
        int IMFAttributes.GetUINT64(ref Guid k, out ulong v) { return sourceAttributes.GetUINT64(ref k, out v); }
        int IMFAttributes.GetDouble(ref Guid k, out double v) { return sourceAttributes.GetDouble(ref k, out v); }
        int IMFAttributes.GetGUID(ref Guid k, out Guid v) { return sourceAttributes.GetGUID(ref k, out v); }
        int IMFAttributes.GetStringLength(ref Guid k, out uint l) { return sourceAttributes.GetStringLength(ref k, out l); }
        int IMFAttributes.GetString(ref Guid k, string s, uint n, out uint l) { return sourceAttributes.GetString(ref k, s, n, out l); }
        int IMFAttributes.GetAllocatedString(ref Guid k, out IntPtr s, out uint l) { return sourceAttributes.GetAllocatedString(ref k, out s, out l); }
        int IMFAttributes.GetBlobSize(ref Guid k, out uint n) { return sourceAttributes.GetBlobSize(ref k, out n); }
        int IMFAttributes.GetBlob(ref Guid k, IntPtr b, uint n, out uint m) { return sourceAttributes.GetBlob(ref k, b, n, out m); }
        int IMFAttributes.GetAllocatedBlob(ref Guid k, out IntPtr b, out uint n) { return sourceAttributes.GetAllocatedBlob(ref k, out b, out n); }
        int IMFAttributes.GetUnknown(ref Guid k, ref Guid iid, out IntPtr p) { return sourceAttributes.GetUnknown(ref k, ref iid, out p); }
        int IMFAttributes.SetItem(ref Guid k, IntPtr v) { return sourceAttributes.SetItem(ref k, v); }
        int IMFAttributes.DeleteItem(ref Guid k) { return sourceAttributes.DeleteItem(ref k); }
        int IMFAttributes.DeleteAllItems() { return sourceAttributes.DeleteAllItems(); }
        int IMFAttributes.SetUINT32(ref Guid k, uint v) { return sourceAttributes.SetUINT32(ref k, v); }
        int IMFAttributes.SetUINT64(ref Guid k, ulong v) { return sourceAttributes.SetUINT64(ref k, v); }
        int IMFAttributes.SetDouble(ref Guid k, double v) { return sourceAttributes.SetDouble(ref k, v); }
        int IMFAttributes.SetGUID(ref Guid k, ref Guid v) { return sourceAttributes.SetGUID(ref k, ref v); }
        int IMFAttributes.SetString(ref Guid k, string v) { return sourceAttributes.SetString(ref k, v); }
        int IMFAttributes.SetBlob(ref Guid k, IntPtr b, uint n) { return sourceAttributes.SetBlob(ref k, b, n); }
        int IMFAttributes.SetUnknown(ref Guid k, IntPtr o) { return sourceAttributes.SetUnknown(ref k, o); }
        int IMFAttributes.LockStore() { return sourceAttributes.LockStore(); }
        int IMFAttributes.UnlockStore() { return sourceAttributes.UnlockStore(); }
        int IMFAttributes.GetCount(out uint n) { return sourceAttributes.GetCount(out n); }
        int IMFAttributes.GetItemByIndex(uint i, out Guid k, IntPtr p) { return sourceAttributes.GetItemByIndex(i, out k, p); }
        int IMFAttributes.CopyAllItems(IntPtr d) { return sourceAttributes.CopyAllItems(d); }

        // ---------------- IMFGetService ----------------
        public int GetService(ref Guid guidService, ref Guid riid, out IntPtr ppvObject)
        {
            Log.W("EosSource::GetService service=" + guidService + " iid=" + riid);
            ppvObject = IntPtr.Zero;
            if (guidService == Mf.MF_BYTESTREAM_SERVICE && riid == Mf.IID_IPropertyStore)
            {
                Guid iid = riid;
                int hr = Mf.PSCreateMemoryPropertyStore(ref iid, out ppvObject);
                Log.W("  -> PSCreateMemoryPropertyStore 0x" + hr.ToString("X8") + " store=0x" + ppvObject.ToString("X"));
                return hr;
            }
            return Hr.E_NOINTERFACE;
        }
    }

    [ComVisible(true)]
    [ClassInterface(ClassInterfaceType.None)]
    public class EosStream : IMFMediaStream, ICustomQueryInterface
    {
        public CustomQueryInterfaceResult GetInterface(ref Guid iid, out IntPtr ppv)
        {
            Log.W("EosStream QueryInterface " + iid);
            ppv = IntPtr.Zero;
            return CustomQueryInterfaceResult.NotHandled;
        }
        readonly EosSource source;
        readonly IMFMediaEventQueue queue;
        IntPtr streamDescriptor;
        int ended;
        long position;          // samples delivered so far, in 100-ns units
        const long SampleHns = 1000000; // 100 ms per sample

        public EosStream(EosSource source, IntPtr streamDescriptor)
        {
            this.source = source;
            IntPtr q;
            int hr = Mf.MFCreateEventQueue(out q);
            Log.W("EosStream MFCreateEventQueue -> 0x" + hr.ToString("X8") + " q=0x" + q.ToString("X"));
            queue = (IMFMediaEventQueue)Marshal.GetObjectForIUnknown(q);
            Marshal.Release(q);
            this.streamDescriptor = streamDescriptor;
            Marshal.AddRef(streamDescriptor);
        }

        // One chunk of silent 16-bit stereo PCM at 48 kHz (192000 bytes/s).
        static IntPtr CreateSilentSample(long time, long dur, IntPtr token)
        {
            int bytes = (int)(dur * 192000 / 10000000);
            if (bytes < 4) bytes = 4;
            bytes &= ~3;
            IntPtr bufPtr;
            int hr = Mf.MFCreateMemoryBuffer((uint)bytes, out bufPtr);
            if (!Hr.Ok(hr)) { Log.W("MFCreateMemoryBuffer -> 0x" + hr.ToString("X8")); return IntPtr.Zero; }
            IMFMediaBuffer buf = (IMFMediaBuffer)Marshal.GetObjectForIUnknown(bufPtr);
            IntPtr p; uint max, cur;
            buf.Lock(out p, out max, out cur);
            for (int i = 0; i < bytes; i += 8) Marshal.WriteInt64(p, i, 0);
            buf.Unlock();
            buf.SetCurrentLength((uint)bytes);

            IntPtr samplePtr;
            hr = Mf.MFCreateSample(out samplePtr);
            if (!Hr.Ok(hr)) { Marshal.Release(bufPtr); return IntPtr.Zero; }
            IMFSample sample = (IMFSample)Marshal.GetObjectForIUnknown(samplePtr);
            sample.AddBuffer(buf);
            sample.SetSampleTime(time);
            sample.SetSampleDuration(dur);
            if (token != IntPtr.Zero)
            {
                // IMFMediaStream::RequestSample's token must come back on the
                // sample as MFSampleExtension_Token; the audio sink matches its
                // outstanding requests by it.
                Guid tk = new Guid("8294da66-f328-4805-b551-00deb4c57a61");
                sample.SetUnknown(ref tk, token);
            }
            Marshal.ReleaseComObject(buf);
            Marshal.Release(bufPtr);
            // Keep one reference on the sample for the caller; release the RCW's.
            Marshal.ReleaseComObject(sample);
            return samplePtr;
        }

        // Queue a simple event (no extended type, success status, no value).
        internal int QueueEvent(int met)
        {
            Guid ext = Guid.Empty;
            return queue.QueueEventParamVar(met, ref ext, 0, IntPtr.Zero);
        }

        // The stream descriptor is itself an IMFAttributes; expose it as the
        // stream attribute store for IMFMediaSourceEx::GetStreamAttributes.
        internal IntPtr GetAttributes()
        {
            if (streamDescriptor == IntPtr.Zero) return IntPtr.Zero;
            Marshal.AddRef(streamDescriptor);
            return streamDescriptor;
        }

        public int GetEvent(uint dwFlags, out IntPtr ppEvent) { return queue.GetEvent(dwFlags, out ppEvent); }
        public int BeginGetEvent(IntPtr pCallback, IntPtr punkState) { return queue.BeginGetEvent(pCallback, punkState); }
        public int EndGetEvent(IntPtr pResult, out IntPtr ppEvent) { return queue.EndGetEvent(pResult, out ppEvent); }
        public int QueueEvent(int met, ref Guid guidExtendedType, int hrStatus, IntPtr pvValue) { return queue.QueueEventParamVar(met, ref guidExtendedType, hrStatus, pvValue); }

        public int GetMediaSource(out IntPtr ppMediaSource)
        {
            ppMediaSource = Marshal.GetIUnknownForObject(source);
            return Hr.S_OK;
        }

        public int GetStreamDescriptor(out IntPtr ppStreamDescriptor)
        {
            ppStreamDescriptor = streamDescriptor;
            Marshal.AddRef(ppStreamDescriptor);
            return Hr.S_OK;
        }

        public int RequestSample(IntPtr pToken)
        {
            Log.W("EosStream::RequestSample ended=" + ended + " pos=" + position + "/" + source.DurationHns);
            if (ended != 0) return Mf.MF_E_END_OF_STREAM;
            Guid ext = Guid.Empty;
            // Deliver a short silent tail past the declared duration: the media
            // engine reports ENDED only if the presentation clock is already at
            // the duration when the end is queued, and the audio clock lags the
            // last delivered sample.
            long tail;
            string ts = Environment.GetEnvironmentVariable("MEDIASHIM_EOS_TAIL_MS");
            if (string.IsNullOrEmpty(ts) || !long.TryParse(ts, out tail) || tail < 0) tail = 1000;
            long span = source.DurationHns + tail * 10000;
            if (position >= span)
            {
                if (ended != 0) return Mf.MF_E_END_OF_STREAM;
                ended = 1;
                int drain;
                string ds = Environment.GetEnvironmentVariable("MEDIASHIM_EOS_DRAIN_MS");
                if (string.IsNullOrEmpty(ds) || !int.TryParse(ds, out drain) || drain < 0) drain = 400;
                Log.W("  all samples delivered; ending after " + drain + " ms drain");
                // The sink still holds buffered audio. Ending now stops the
                // clock before it reaches the duration and the media engine
                // never raises ENDED, so give the sink time to play out first.
                string endMode = Environment.GetEnvironmentVariable("MEDIASHIM_EOS_END") ?? "stream";
                System.Threading.ThreadPool.QueueUserWorkItem(delegate
                {
                    if (drain > 0) System.Threading.Thread.Sleep(drain);
                    Guid e2 = Guid.Empty;
                    int ehr = queue.QueueEventParamVar(Mf.MEEndOfStream, ref e2, 0, IntPtr.Zero);
                    Log.W("  QueueEvent(MEEndOfStream) -> 0x" + ehr.ToString("X8") + " endMode=" + endMode);
                    if (endMode != "stream") source.EndPresentation();
                });
                return Hr.S_OK;
            }
            long dur = Math.Min(SampleHns, span - position);
            IntPtr sample = CreateSilentSample(position, dur, pToken);
            if (sample == IntPtr.Zero) return Hr.E_FAIL;
            int hr = queue.QueueEventParamUnk(Mf.MEMediaSample, ref ext, 0, sample);
            Marshal.Release(sample);
            position += dur;
            return hr;
        }
    }
}



