// test_sel.cs - offline check of COM vtable layout: an interface declared as
// `IMFPresentationDescriptor : IMFAttributes` should put the base methods
// first. Calls SelectStream(0) through that declaration, then reads the
// selected flag back through the full explicit declaration.
//
// Run: csc /r:MediaShim.dll test_sel.cs && test_sel.exe

using System;
using System.Runtime.InteropServices;
using MediaShim;

class TestSel
{
    [DllImport("mfplat.dll")]
    static extern int MFStartup(int version, int flags);
    [DllImport("mfplat.dll")]
    static extern int MFShutdown();

    const int MFStartupFull = 0x00020070;

    // Derived-style declaration: IMFAttributes inherited from MediaShim.
    [ComImport, Guid("03cb2711-24d7-4db6-a17f-f3a7a479a536"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFPresentationDescriptorEx : IMFAttributes
    {
        [PreserveSig] int GetStreamDescriptorCount(out uint count);
        [PreserveSig] int GetStreamDescriptorByIndex(uint index, [MarshalAs(UnmanagedType.Bool)] out bool selected, out IntPtr descriptor);
        [PreserveSig] int SelectStream(uint index);
        [PreserveSig] int DeselectStream(uint index);
        [PreserveSig] int Clone(out IntPtr clone);
    }

    // Full explicit declaration for reading the flag back.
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

    static void ReadSelected(IntPtr pdPtr, string tag)
    {
        IMFPresentationDescriptor pd = (IMFPresentationDescriptor)Marshal.GetObjectForIUnknown(pdPtr);
        bool sel; IntPtr sd;
        int hr = pd.GetStreamDescriptorByIndex(0, out sel, out sd);
        Console.WriteLine("{0}: byIndex -> 0x{1:X8} selected={2} sd=0x{3:X}", tag, hr, sel, sd.ToInt64());
        if (sd != IntPtr.Zero) Marshal.Release(sd);
        Marshal.ReleaseComObject(pd);
    }

    static void Main()
    {
        Console.WriteLine("MFStartup -> 0x{0:X8}", MFStartup(MFStartupFull, 0));
        EosSource src = new EosSource();
        IntPtr pdPtr;
        int hr = src.CreatePresentationDescriptor(out pdPtr);
        Console.WriteLine("CreatePresentationDescriptor -> 0x{0:X8}", hr);
        ReadSelected(pdPtr, "before");

        IMFPresentationDescriptorEx pd = (IMFPresentationDescriptorEx)Marshal.GetObjectForIUnknown(pdPtr);
        Console.WriteLine("SelectStream(0) via inherited decl -> 0x{0:X8}", pd.SelectStream(0));
        Marshal.ReleaseComObject(pd);

        ReadSelected(pdPtr, "after ");
        src.Shutdown();
        MFShutdown();
        Console.WriteLine("done");
    }
}
