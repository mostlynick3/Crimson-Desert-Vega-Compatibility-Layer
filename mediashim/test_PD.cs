// test_PD.cs - offline check of EosSource's presentation descriptor, walking it
// the same way MFMediaEngine does: stream count, stream 0, its media type
// handler, and the major type.
//
// Run: csc /r:MediaShim.dll test_PD.cs && test_PD.exe

using System;
using System.Runtime.InteropServices;
using MediaShim;

class TestPD
{
    [DllImport("mfplat.dll")]
    static extern int MFStartup(int version, int flags);
    [DllImport("mfplat.dll")]
    static extern int MFShutdown();

    const int MFStartupFull = 0x00020070;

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

    [ComImport, Guid("56c03d9c-9dbb-45f5-ab4b-d80f47c05938"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFStreamDescriptor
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
        [PreserveSig] int GetStreamIdentifier(out uint id);
        [PreserveSig] int GetMediaTypeHandler(out IntPtr handler);
    }

    [ComImport, Guid("e93dcf6c-4b07-4e1e-8123-aa16ed6eadf5"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFMediaTypeHandler
    {
        [PreserveSig] int IsMediaTypeSupported(IntPtr inType, out IntPtr outType);
        [PreserveSig] int GetMediaTypeCount(out uint count);
        [PreserveSig] int GetMediaTypeByIndex(uint index, out IntPtr type);
        [PreserveSig] int SetCurrentMediaType(IntPtr type);
        [PreserveSig] int GetCurrentMediaType(out IntPtr type);
        [PreserveSig] int GetMajorType(out Guid major);
    }

    static void Main()
    {
        Console.WriteLine("MFStartup -> 0x{0:X8}", MFStartup(MFStartupFull, 0));
        EosSource src = new EosSource();
        IntPtr pdPtr;
        int hr = src.CreatePresentationDescriptor(out pdPtr);
        Console.WriteLine("CreatePresentationDescriptor -> 0x{0:X8} pd=0x{1:X}", hr, pdPtr.ToInt64());
        if (hr < 0) { Console.WriteLine("FAIL"); return; }

        IMFPresentationDescriptor pd = (IMFPresentationDescriptor)Marshal.GetObjectForIUnknown(pdPtr);
        uint count;
        hr = pd.GetStreamDescriptorCount(out count);
        Console.WriteLine("GetStreamDescriptorCount -> 0x{0:X8} count={1}", hr, count);

        bool selected;
        IntPtr sdPtr;
        hr = pd.GetStreamDescriptorByIndex(0, out selected, out sdPtr);
        Console.WriteLine("GetStreamDescriptorByIndex(0) -> 0x{0:X8} selected={1} sd=0x{2:X}", hr, selected, sdPtr.ToInt64());
        if (hr < 0) { Console.WriteLine("FAIL"); return; }

        IMFStreamDescriptor sd = (IMFStreamDescriptor)Marshal.GetObjectForIUnknown(sdPtr);
        uint id;
        hr = sd.GetStreamIdentifier(out id);
        Console.WriteLine("GetStreamIdentifier -> 0x{0:X8} id={1}", hr, id);

        IntPtr mthPtr;
        hr = sd.GetMediaTypeHandler(out mthPtr);
        Console.WriteLine("GetMediaTypeHandler -> 0x{0:X8} mth=0x{1:X}", hr, mthPtr.ToInt64());
        if (hr < 0) { Console.WriteLine("FAIL"); return; }

        IMFMediaTypeHandler mth = (IMFMediaTypeHandler)Marshal.GetObjectForIUnknown(mthPtr);
        uint mtCount;
        hr = mth.GetMediaTypeCount(out mtCount);
        Console.WriteLine("GetMediaTypeCount -> 0x{0:X8} count={1}", hr, mtCount);

        Guid major;
        hr = mth.GetMajorType(out major);
        Console.WriteLine("GetMajorType -> 0x{0:X8} {1}", hr, major);
        Console.WriteLine("  is video: {0}  is audio: {1}", major == Mf.MFMediaType_Video, major == Mf.MFMediaType_Audio);

        src.Shutdown();
        MFShutdown();
        Console.WriteLine("done");
    }
}
