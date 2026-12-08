// NativeHooks - managed COM vtable hooks installed from inside the game
// process by the media shim.
//
// Two hooks are installed when the shim runs in "real" mode:
//
//   ID3D11Device1::OpenSharedResource1   (d3d11.dll, vtable slot 48)
//   ID3D12Device::CreateSharedHandle    (vkd3d d3d12.dll, vtable slot 31)
//
// CreateSharedHandle is called by the game on its D3D12 video texture; the
// returned NT handle is remembered together with the resource. When the game
// opens that handle through D3D11 we hand it an ordinary D3D11 texture of the
// same description instead of the unimportable Vulkan allocation.
//
// The vtable addresses are found from throw-away devices: COM vtables are
// static per class, so patching the entry seen on a temporary device patches
// it for the game's device too. Verified offline: the D3D11 device vtable is
// shared between instances and the vkd3d D3D12 device is a process singleton.

using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;

namespace MediaShim
{
    public static class NativeHooks
    {
        // ------------------------------------------------------------ generic
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool VirtualProtect(IntPtr lpAddress, IntPtr dwSize, uint flNewProtect, out uint lpflOldProtect);

        static readonly List<Delegate> keepAlive = new List<Delegate>();
        static readonly object installGate = new object();
        static bool installed;

        static IntPtr PatchSlot(IntPtr comObject, int slot, Delegate hook)
        {
            IntPtr vt = Marshal.ReadIntPtr(comObject);
            IntPtr original = Marshal.ReadIntPtr(vt, slot * IntPtr.Size);
            IntPtr size = (IntPtr)((slot + 1) * IntPtr.Size);
            uint old;
            if (!VirtualProtect(vt, size, 0x04 /* PAGE_READWRITE */, out old))
            {
                Log.W("vtable hook: VirtualProtect failed at slot " + slot);
                return IntPtr.Zero;
            }
            Marshal.WriteIntPtr(vt, slot * IntPtr.Size, Marshal.GetFunctionPointerForDelegate(hook));
            uint ignored;
            VirtualProtect(vt, size, old, out ignored);
            keepAlive.Add(hook);
            Log.W("vtable hook installed: vtable=0x" + vt.ToInt64().ToString("X") + " slot " + slot +
                  " 0x" + original.ToInt64().ToString("X") + " -> 0x" + Marshal.GetFunctionPointerForDelegate(hook).ToString("X"));
            return original;
        }

        // ------------------------------------------------------------- D3D11
        [DllImport("d3d11.dll")]
        static extern int D3D11CreateDevice(IntPtr adapter, int driverType, IntPtr software, uint flags,
            IntPtr featureLevels, uint numLevels, uint sdkVersion, out IntPtr device, out uint featureLevel, out IntPtr context);

        const int D3D11_SLOT_CREATE_TEXTURE2D = 5;          // ID3D11Device::CreateTexture2D
        const int D3D11_SLOT_OPEN_SHARED_RESOURCE1 = 48;    // ID3D11Device1::OpenSharedResource1

        [StructLayout(LayoutKind.Sequential)]
        struct D3D11_TEXTURE2D_DESC
        {
            public uint Width, Height, MipLevels, ArraySize;
            public int Format;
            public uint SampleCount, SampleQuality;
            public int Usage;
            public uint BindFlags, CPUAccessFlags, MiscFlags;
        }

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int OpenSharedResource1Fn(IntPtr self, IntPtr hResource, ref Guid iid, out IntPtr ppv);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CreateTexture2DFn(IntPtr self, ref D3D11_TEXTURE2D_DESC desc, IntPtr initialData, out IntPtr texture);

        static OpenSharedResource1Fn openSharedResource1Hook;
        static IntPtr openSharedResource1Original;

        // ------------------------------------------------------------- D3D12
        [DllImport("d3d12.dll")]
        static extern int D3D12CreateDevice(IntPtr adapter, int minimumFeatureLevel, ref Guid riid, out IntPtr device);

        const int D3D12_SLOT_CREATE_SHARED_HANDLE = 31;     // ID3D12Device::CreateSharedHandle
        const int D3D12_SLOT_GET_DESC = 10;                 // ID3D12Resource::GetDesc

        [StructLayout(LayoutKind.Sequential)]
        public struct D3D12_SAMPLE_DESC { public uint Count, Quality; }

        [StructLayout(LayoutKind.Sequential)]
        public struct D3D12_RESOURCE_DESC
        {
            public int Dimension;
            public ulong Alignment;
            public ulong Width;
            public uint Height;
            public ushort DepthOrArraySize;
            public ushort MipLevels;
            public int Format;
            public D3D12_SAMPLE_DESC SampleDesc;
            public int Layout;
            public int Flags;
        }

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CreateSharedHandleFn(IntPtr self, IntPtr pObject, IntPtr pAttributes, uint access, IntPtr pName, out IntPtr pHandle);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate IntPtr GetDescFn(IntPtr self, IntPtr outDesc);

        static CreateSharedHandleFn createSharedHandleHook;
        static IntPtr createSharedHandleOriginal;

        class SharedEntry
        {
            public IntPtr Resource;
            public IntPtr Device;
            public D3D12_RESOURCE_DESC Desc;
        }

        static readonly Dictionary<IntPtr, SharedEntry> shared = new Dictionary<IntPtr, SharedEntry>();
        static readonly Dictionary<string, IntPtr> substitutes = new Dictionary<string, IntPtr>();
        static readonly object gate = new object();

        // ------------------------------------------------------------- install
        public static void Install()
        {
            lock (installGate)
            {
                if (installed) return;
                installed = true;
                try { InstallD3D11(); }
                catch (Exception ex) { Log.W("D3D11 hook install failed: " + ex); }
                try { InstallD3D12(); }
                catch (Exception ex) { Log.W("D3D12 hook install failed: " + ex); }
            }
        }

        static void InstallD3D11()
        {
            IntPtr dev, ctx; uint fl;
            int hr = D3D11CreateDevice(IntPtr.Zero, 1 /* HARDWARE */, IntPtr.Zero, 0, IntPtr.Zero, 0, 7,
                out dev, out fl, out ctx);
            Log.W("hook probe: D3D11CreateDevice -> 0x" + hr.ToString("X8") + " dev=0x" + dev.ToInt64().ToString("X"));
            if (hr < 0 || dev == IntPtr.Zero) return;
            try
            {
                openSharedResource1Hook = OpenSharedResource1Hook;
                openSharedResource1Original = PatchSlot(dev, D3D11_SLOT_OPEN_SHARED_RESOURCE1, openSharedResource1Hook);
            }
            finally
            {
                Marshal.Release(dev);
                if (ctx != IntPtr.Zero) Marshal.Release(ctx);
            }
        }

        static void InstallD3D12()
        {
            Guid iid = new Guid("189819f1-1db6-4b57-be54-1821339b85f7");
            IntPtr dev;
            int hr = D3D12CreateDevice(IntPtr.Zero, 0xB000, ref iid, out dev);
            Log.W("hook probe: D3D12CreateDevice -> 0x" + hr.ToString("X8") + " dev=0x" + dev.ToInt64().ToString("X"));
            if (hr < 0 || dev == IntPtr.Zero) return;
            try
            {
                createSharedHandleHook = CreateSharedHandleHook;
                createSharedHandleOriginal = PatchSlot(dev, D3D12_SLOT_CREATE_SHARED_HANDLE, createSharedHandleHook);
            }
            finally
            {
                Marshal.Release(dev);
            }
        }

        // -------------------------------------------------------------- hooks
        static int CreateSharedHandleHook(IntPtr self, IntPtr pObject, IntPtr pAttributes, uint access, IntPtr pName, out IntPtr pHandle)
        {
            CreateSharedHandleFn orig = (CreateSharedHandleFn)Marshal.GetDelegateForFunctionPointer(createSharedHandleOriginal, typeof(CreateSharedHandleFn));
            int hr = orig(self, pObject, pAttributes, access, pName, out pHandle);
            try
            {
                if (hr >= 0 && pObject != IntPtr.Zero && pHandle != IntPtr.Zero)
                {
                    D3D12_RESOURCE_DESC desc = ReadDesc(pObject);
                    Log.W(string.Format("CreateSharedHandle: dev=0x{0:X} obj=0x{1:X} access=0x{2:X} -> handle=0x{3:X} desc: dim={4} {5}x{6} mips={7} array={8} fmt={9} flags=0x{10:X}",
                        self.ToInt64(), pObject.ToInt64(), access, pHandle.ToInt64(),
                        desc.Dimension, desc.Width, desc.Height, desc.MipLevels, desc.DepthOrArraySize, desc.Format, desc.Flags));
                    Marshal.AddRef(pObject);
                    SharedEntry entry = new SharedEntry();
                    entry.Resource = pObject;
                    entry.Device = self;
                    entry.Desc = desc;
                    lock (gate)
                    {
                        SharedEntry old;
                        if (shared.TryGetValue(pHandle, out old) && old.Resource != IntPtr.Zero)
                            Marshal.Release(old.Resource);
                        shared[pHandle] = entry;
                    }
                }
            }
            catch (Exception ex)
            {
                Log.W("CreateSharedHandle hook failed: " + ex);
            }
            return hr;
        }

        static D3D12_RESOURCE_DESC ReadDesc(IntPtr resource)
        {
            IntPtr vt = Marshal.ReadIntPtr(resource);
            GetDescFn getDesc = (GetDescFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, D3D12_SLOT_GET_DESC * IntPtr.Size), typeof(GetDescFn));
            IntPtr buf = Marshal.AllocHGlobal(64);
            try
            {
                getDesc(resource, buf);
                return (D3D12_RESOURCE_DESC)Marshal.PtrToStructure(buf, typeof(D3D12_RESOURCE_DESC));
            }
            finally { Marshal.FreeHGlobal(buf); }
        }

        static int openCount;
        static DateTime nextOpenLog;

        static int OpenSharedResource1Hook(IntPtr self, IntPtr hResource, ref Guid iid, out IntPtr ppv)
        {
            ppv = IntPtr.Zero;
            openCount++;
            bool doLog = openCount <= 5 || DateTime.UtcNow >= nextOpenLog;
            if (doLog)
            {
                nextOpenLog = DateTime.UtcNow.AddSeconds(5);
                Log.W("OpenSharedResource1 #" + openCount + ": dev=0x" + self.ToInt64().ToString("X") +
                      " handle=0x" + hResource.ToInt64().ToString("X") + " iid=" + iid);
            }
            SharedEntry entry = null;
            lock (gate)
            {
                // Entries stay: the game keeps one handle for a whole video and
                // re-opens it every frame. A new CreateSharedHandle replaces it.
                shared.TryGetValue(hResource, out entry);
            }
            if (entry != null)
            {
                try
                {
                    IntPtr tex;
                    int hr = CreateSubstitute(self, entry, out tex);
                    if (hr >= 0)
                    {
                        ppv = tex;
                        d3d11Device = self;
                        ReadbackProbe(self, tex, entry);
                        PresentToGameTexture(entry);
                        return 0;
                    }
                    Log.W("substitute texture creation failed: 0x" + hr.ToString("X8"));
                }
                catch (Exception ex)
                {
                    Log.W("OpenSharedResource1 hook failed: " + ex);
                }
            }
            else
            {
                // Unknown handle: do not let the original Vulkan import crash the
                // game. Return a best-effort texture and log loudly.
                Log.W("OpenSharedResource1: handle not captured - using fallback texture");
                try
                {
                    SharedEntry fallback = new SharedEntry();
                    fallback.Desc.Dimension = 3;
                    fallback.Desc.Width = 1280;
                    fallback.Desc.Height = 720;
                    fallback.Desc.DepthOrArraySize = 1;
                    fallback.Desc.MipLevels = 1;
                    fallback.Desc.Format = 103; // NV12
                    fallback.Desc.SampleDesc.Count = 1;
                    IntPtr tex;
                    if (CreateSubstitute(self, fallback, out tex) >= 0)
                    {
                        ppv = tex;
                        return 0;
                    }
                }
                catch (Exception ex)
                {
                    Log.W("OpenSharedResource1 fallback failed: " + ex);
                }
            }
            OpenSharedResource1Fn orig = (OpenSharedResource1Fn)Marshal.GetDelegateForFunctionPointer(openSharedResource1Original, typeof(OpenSharedResource1Fn));
            return orig(self, hResource, ref iid, out ppv);
        }

        // ------------------------------------------------------ readback probe
        // Copies the (previous frame's) substitute texture to a staging texture
        // and maps it, proving whether CPU readback works inside the game and
        // whether real decoded pixels arrive. Throttled; never throws.
        [StructLayout(LayoutKind.Sequential)]
        struct D3D11_MAPPED_SUBRESOURCE { public IntPtr pData; public uint RowPitch; public uint DepthPitch; }

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int GetImmediateContextFn(IntPtr self, out IntPtr context);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate void CopyResourceFn(IntPtr self, IntPtr dst, IntPtr src);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int MapFn(IntPtr self, IntPtr resource, uint subresource, int mapType, uint mapFlags, out D3D11_MAPPED_SUBRESOURCE mapped);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate void UnmapFn(IntPtr self, IntPtr resource, uint subresource);

        static IntPtr immediateContext;
        static IntPtr stagingTexture;
        static string stagingKey;
        static DateTime lastProbe;

        static void ReadbackProbe(IntPtr device, IntPtr texture, SharedEntry entry)
        {
            try
            {
                if ((DateTime.UtcNow - lastProbe).TotalSeconds < 1.0) return;
                lastProbe = DateTime.UtcNow;
                if (immediateContext == IntPtr.Zero)
                {
                    IntPtr vt = Marshal.ReadIntPtr(device);
                    GetImmediateContextFn gic = (GetImmediateContextFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, 40 * IntPtr.Size), typeof(GetImmediateContextFn));
                    gic(device, out immediateContext);
                    Log.W("readback probe: immediate context = 0x" + immediateContext.ToInt64().ToString("X"));
                }
                if (immediateContext == IntPtr.Zero) return;
                D3D12_RESOURCE_DESC d = entry.Desc;
                string key = d.Width + "x" + d.Height + "x" + d.DepthOrArraySize + "x" + d.MipLevels + ":" + d.Format;
                if (stagingTexture == IntPtr.Zero || stagingKey != key)
                {
                    D3D11_TEXTURE2D_DESC sd = new D3D11_TEXTURE2D_DESC();
                    sd.Width = (uint)d.Width;
                    sd.Height = d.Height;
                    sd.MipLevels = d.MipLevels == 0 ? 1u : d.MipLevels;
                    sd.ArraySize = d.DepthOrArraySize == 0 ? 1u : d.DepthOrArraySize;
                    sd.Format = d.Format;
                    sd.SampleCount = d.SampleDesc.Count == 0 ? 1u : d.SampleDesc.Count;
                    sd.Usage = 3; // STAGING
                    sd.CPUAccessFlags = 0x20000; // READ (D3D11_CPU_ACCESS_READ)
                    IntPtr vt = Marshal.ReadIntPtr(device);
                    CreateTexture2DFn create = (CreateTexture2DFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, D3D11_SLOT_CREATE_TEXTURE2D * IntPtr.Size), typeof(CreateTexture2DFn));
                    int chr = create(device, ref sd, IntPtr.Zero, out stagingTexture);
                    Log.W("readback probe: staging texture for " + key + " -> 0x" + chr.ToString("X8") + " tex=0x" + stagingTexture.ToInt64().ToString("X"));
                    stagingKey = key;
                    if (chr < 0) { stagingTexture = IntPtr.Zero; return; }
                }
                IntPtr cvt = Marshal.ReadIntPtr(immediateContext);
                CopyResourceFn copy = (CopyResourceFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(cvt, 47 * IntPtr.Size), typeof(CopyResourceFn));
                copy(immediateContext, stagingTexture, texture);
                MapFn map = (MapFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(cvt, 14 * IntPtr.Size), typeof(MapFn));
                D3D11_MAPPED_SUBRESOURCE m;
                int mhr = map(immediateContext, stagingTexture, 0, 1 /* READ */, 0, out m);
                if (mhr >= 0)
                {
                    int stride = (int)m.RowPitch;
                    int rows = (int)entry.Desc.Height;
                    int cols = (int)entry.Desc.Width * 4;
                    long sum = 0; int nz = 0; int samples = 0;
                    for (int y = 0; y < rows; y += 16)
                    {
                        IntPtr row = (IntPtr)(m.pData.ToInt64() + (long)y * stride);
                        for (int x = 0; x < cols; x += 64)
                        {
                            byte bb = Marshal.ReadByte(row, x);
                            sum += bb; if (bb != 0) nz++; samples++;
                        }
                    }
                    IntPtr center = (IntPtr)(m.pData.ToInt64() + (long)(rows / 2) * stride + (cols / 2));
                    Log.W(string.Format("readback probe: MAP OK pitch={0} sum={1} nz={2}/{3} center={4:X8} {5:X8}",
                        m.RowPitch, sum, nz, samples, Marshal.ReadInt32(center), Marshal.ReadInt32(center, 4)));
                    UnmapFn unmap = (UnmapFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(cvt, 15 * IntPtr.Size), typeof(UnmapFn));
                    unmap(immediateContext, stagingTexture, 0);
                }
                else
                {
                    Log.W("readback probe: MAP FAILED 0x" + mhr.ToString("X8"));
                }
            }
            catch (Exception ex)
            {
                Log.W("readback probe failed: " + ex);
            }
        }

        // ------------------------------------------------ copy into game texture
        // The media engine decodes into the D3D11 substitute, but the game
        // composites its own D3D12 texture. Each frame (throttled) we read the
        // substitute back through a staging texture and copy it into the game's
        // texture with a private command queue on the game's device.
        [StructLayout(LayoutKind.Sequential)]
        struct D3D12_HEAP_PROPERTIES { public int Type, CpuPageProperty, MemoryPoolPreference; public uint CreationNodeMask, VisibleNodeMask; }

        [StructLayout(LayoutKind.Sequential)]
        struct D3D12_PLACED_SUBRESOURCE_FOOTPRINT
        {
            public ulong Offset;
            public int Format;
            public uint Width, Height, Depth, RowPitch;
        }

        [StructLayout(LayoutKind.Explicit)]
        struct D3D12_TEXTURE_COPY_LOCATION
        {
            [FieldOffset(0)] public IntPtr pResource;
            [FieldOffset(8)] public int Type;
            [FieldOffset(16)] public ulong Offset;
            [FieldOffset(24)] public int Format;
            [FieldOffset(28)] public uint Width, Height, Depth, RowPitch;
            [FieldOffset(16)] public uint Subresource;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct D3D12_RESOURCE_BARRIER
        {
            public int Type, Flags;
            public IntPtr Resource;
            public uint Subresource;
            public int StateBefore, StateAfter;
            public int Pad;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct D3D12_COMMAND_QUEUE_DESC { public int Type, Priority, Flags; public uint NodeMask; }

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CreateCommandQueueFn(IntPtr self, ref D3D12_COMMAND_QUEUE_DESC desc, ref Guid iid, out IntPtr queue);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CreateCommandAllocatorFn(IntPtr self, int type, ref Guid iid, out IntPtr alloc);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CreateCommandListFn(IntPtr self, uint nodeMask, int type, IntPtr allocator, IntPtr initialState, ref Guid iid, out IntPtr list);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CreateCommittedResourceFn(IntPtr self, ref D3D12_HEAP_PROPERTIES heap, int heapFlags, ref D3D12_RESOURCE_DESC desc, int initialState, IntPtr clearValue, ref Guid iid, out IntPtr resource);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CreateFenceFn(IntPtr self, ulong initial, int flags, ref Guid iid, out IntPtr fence);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate void GetCopyableFootprintsFn(IntPtr self, ref D3D12_RESOURCE_DESC desc, uint first, uint num, ulong baseOffset, ref D3D12_PLACED_SUBRESOURCE_FOOTPRINT layout, out uint numRows, out ulong rowSize, out ulong totalBytes);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int MapResourceFn(IntPtr self, uint subresource, IntPtr readRange, out IntPtr data);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate void UnmapResourceFn(IntPtr self, uint subresource, IntPtr writtenRange);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CommandListCloseFn(IntPtr self);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int CommandListResetFn(IntPtr self, IntPtr allocator, IntPtr initialState);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate void CopyTextureRegionFn(IntPtr self, ref D3D12_TEXTURE_COPY_LOCATION dst, uint dstX, uint dstY, uint dstZ, ref D3D12_TEXTURE_COPY_LOCATION src, IntPtr box);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate void ResourceBarrierFn(IntPtr self, uint numBarriers, ref D3D12_RESOURCE_BARRIER barriers);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate void ExecuteCommandListsFn(IntPtr self, uint numLists, IntPtr lists);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate int QueueSignalFn(IntPtr self, IntPtr fence, ulong value);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate ulong FenceGetCompletedValueFn(IntPtr self);

        [DllImport("kernel32.dll", EntryPoint = "RtlMoveMemory")]
        static extern void MoveMemory(IntPtr dst, IntPtr src, IntPtr count);

        static IntPtr d3d11Device;

        // Diagnostics toggles. Defaults come from the environment, but they can
        // also be flipped live with files next to the game executable:
        //   mediashim-pattern        fill the game texture with a moving gradient
        //                            instead of the video frame (tests the write)
        //   mediashim-barrier.txt    0 = COMMON <-> COPY_DEST, 1 = no barriers,
        //                            2 = RENDER_TARGET <-> COPY_DEST
        static readonly string toggleDir = AppDomain.CurrentDomain.BaseDirectory;
        static readonly bool presentPatternEnv = Environment.GetEnvironmentVariable("MEDIASHIM_PATTERN") == "1";
        static readonly int copyIntervalMs = ParseInt(Environment.GetEnvironmentVariable("MEDIASHIM_COPY_MS"), 100);
        static readonly int barrierModeEnv = ParseInt(Environment.GetEnvironmentVariable("MEDIASHIM_BARRIER"), 0);

        static bool PresentPatternOn()
        {
            if (presentPatternEnv) return true;
            try { return File.Exists(Path.Combine(toggleDir, "mediashim-pattern")); } catch { return false; }
        }

        static int BarrierMode()
        {
            try
            {
                string f = Path.Combine(toggleDir, "mediashim-barrier.txt");
                if (File.Exists(f))
                {
                    int v;
                    if (int.TryParse(File.ReadAllText(f).Trim(), out v)) return v;
                }
            }
            catch { }
            return barrierModeEnv;
        }

        static int ParseInt(string s, int d)
        {
            int v;
            return int.TryParse(s, out v) ? v : d;
        }

        static readonly object presentGate = new object();
        static IntPtr copyStaging;
        static string copyStagingKey;
        static IntPtr copyUpload, copyUploadPtr;
        static IntPtr copyList, copyAlloc, copyQueue, copyFence;
        static IntPtr copyListArray;
        static D3D12_PLACED_SUBRESOURCE_FOOTPRINT copyLayout;
        static ulong copyFenceValue;
        static string copyKey;
        static DateTime nextPresent = DateTime.MinValue;
        static long presentCount;
        static DateTime lastPresentLog;

        static int BytesPerPixel(int format)
        {
            switch (format)
            {
                case 87: case 28: case 29: case 65: case 66: return 4;   // BGRA8/RGBA8 variants
                case 10: case 11: return 8;                              // R16G16B16A16
                case 2: return 4;                                        // R32_FLOAT
                default: return 4;
            }
        }

        static void PresentToGameTexture(SharedEntry entry)
        {
            if (entry.Resource == IntPtr.Zero || entry.Device == IntPtr.Zero) return;
            if (DateTime.UtcNow < nextPresent) return;
            nextPresent = DateTime.UtcNow.AddMilliseconds(copyIntervalMs);
            lock (presentGate)
            {
                try { PresentToGameTextureLocked(entry); }
                catch (Exception ex) { Log.W("present to game texture failed: " + ex); }
            }
        }

        static void PresentToGameTextureLocked(SharedEntry entry)
        {
            D3D12_RESOURCE_DESC d = entry.Desc;
            string key = d.Width + "x" + d.Height + "x" + d.DepthOrArraySize + "x" + d.MipLevels + ":" + d.Format;
            IntPtr sub;
            lock (gate)
            {
                if (!substitutes.TryGetValue(key, out sub)) return;
            }
            if (immediateContext == IntPtr.Zero || d3d11Device == IntPtr.Zero) return;
            bool pattern = PresentPatternOn();
            int bmode = BarrierMode();

            // ---- D3D11 staging copy of the substitute
            if (copyStaging == IntPtr.Zero || copyStagingKey != key)
            {
                D3D11_TEXTURE2D_DESC sd = new D3D11_TEXTURE2D_DESC();
                sd.Width = (uint)d.Width;
                sd.Height = d.Height;
                sd.MipLevels = d.MipLevels == 0 ? 1u : d.MipLevels;
                sd.ArraySize = d.DepthOrArraySize == 0 ? 1u : d.DepthOrArraySize;
                sd.Format = d.Format;
                sd.SampleCount = d.SampleDesc.Count == 0 ? 1u : d.SampleDesc.Count;
                sd.Usage = 3; // STAGING
                sd.CPUAccessFlags = 0x20000; // READ
                IntPtr vt = Marshal.ReadIntPtr(d3d11Device);
                CreateTexture2DFn create = (CreateTexture2DFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, D3D11_SLOT_CREATE_TEXTURE2D * IntPtr.Size), typeof(CreateTexture2DFn));
                int chr = create(d3d11Device, ref sd, IntPtr.Zero, out copyStaging);
                if (chr < 0) { Log.W("present: staging texture creation failed 0x" + chr.ToString("X8")); copyStaging = IntPtr.Zero; return; }
                copyStagingKey = key;
                Log.W("present: staging texture for " + key + " = 0x" + copyStaging.ToInt64().ToString("X"));
            }

            // ---- D3D12 upload buffer + objects
            if (copyUpload == IntPtr.Zero || copyKey != key)
            {
                if (!CreateCopyObjects(entry, d, key)) return;
            }

            DateTime started = DateTime.UtcNow;

            IntPtr ctxVt = Marshal.ReadIntPtr(immediateContext);
            CopyResourceFn copyRes = (CopyResourceFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(ctxVt, 47 * IntPtr.Size), typeof(CopyResourceFn));
            MapFn map11 = (MapFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(ctxVt, 14 * IntPtr.Size), typeof(MapFn));
            UnmapFn unmap11 = (UnmapFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(ctxVt, 15 * IntPtr.Size), typeof(UnmapFn));

            D3D11_MAPPED_SUBRESOURCE m = new D3D11_MAPPED_SUBRESOURCE();
            int rowBytes = (int)d.Width * BytesPerPixel(d.Format);
            if (!pattern)
            {
                copyRes(immediateContext, copyStaging, sub);
                int mhr = map11(immediateContext, copyStaging, 0, 1 /* READ */, 0, out m);
                if (mhr < 0) { Log.W("present: map staging failed 0x" + mhr.ToString("X8")); return; }
                if (rowBytes > (int)m.RowPitch) rowBytes = (int)m.RowPitch;
            }
            if (rowBytes > (int)copyLayout.RowPitch) rowBytes = (int)copyLayout.RowPitch;
            if (pattern)
            {
                byte[] row = new byte[rowBytes];
                for (int y = 0; y < (int)d.Height; y++)
                {
                    byte bb = (byte)((y + presentCount * 8) & 0xFF);
                    for (int x = 0; x < rowBytes; x += 4)
                    {
                        row[x] = bb; row[x + 1] = 0; row[x + 2] = (byte)(255 - bb); row[x + 3] = 255;
                    }
                    Marshal.Copy(row, 0, (IntPtr)(copyUploadPtr.ToInt64() + (long)copyLayout.Offset + y * copyLayout.RowPitch), rowBytes);
                }
            }
            else
            {
                for (int y = 0; y < d.Height; y++)
                {
                    MoveMemory((IntPtr)(copyUploadPtr.ToInt64() + (long)copyLayout.Offset + y * copyLayout.RowPitch),
                              (IntPtr)(m.pData.ToInt64() + y * m.RowPitch), (IntPtr)rowBytes);
                }
                unmap11(immediateContext, copyStaging, 0);
            }

            // ---- record and submit
            CommandListResetFn reset = (CommandListResetFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyList), 10 * IntPtr.Size), typeof(CommandListResetFn));
            CommandListCloseFn close = (CommandListCloseFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyList), 9 * IntPtr.Size), typeof(CommandListCloseFn));
            CopyTextureRegionFn copyTex = (CopyTextureRegionFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyList), 16 * IntPtr.Size), typeof(CopyTextureRegionFn));
            ResourceBarrierFn barrier = (ResourceBarrierFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyList), 26 * IntPtr.Size), typeof(ResourceBarrierFn));
            int rhr = reset(copyList, copyAlloc, IntPtr.Zero);
            if (rhr < 0) { Log.W("present: list reset failed 0x" + rhr.ToString("X8")); return; }

            D3D12_RESOURCE_BARRIER b = new D3D12_RESOURCE_BARRIER();
            b.Type = 0; // TRANSITION
            b.Resource = entry.Resource;
            b.Subresource = 0xFFFFFFFF;
            int assumed = bmode == 2 ? 0x4 : 0; // 0x4 = RENDER_TARGET
            if (bmode != 1)
            {
                b.StateBefore = assumed;
                b.StateAfter = 0x400; // COPY_DEST
                barrier(copyList, 1, ref b);
            }

            D3D12_TEXTURE_COPY_LOCATION dst = new D3D12_TEXTURE_COPY_LOCATION();
            dst.pResource = entry.Resource; dst.Type = 0; dst.Subresource = 0;
            D3D12_TEXTURE_COPY_LOCATION src = new D3D12_TEXTURE_COPY_LOCATION();
            src.pResource = copyUpload; src.Type = 1;
            src.Offset = copyLayout.Offset; src.Format = copyLayout.Format;
            src.Width = copyLayout.Width; src.Height = copyLayout.Height; src.Depth = copyLayout.Depth; src.RowPitch = copyLayout.RowPitch;
            copyTex(copyList, ref dst, 0, 0, 0, ref src, IntPtr.Zero);

            if (bmode != 1)
            {
                b.StateBefore = 0x400;
                b.StateAfter = assumed;
                barrier(copyList, 1, ref b);
            }

            int chr2 = close(copyList);
            if (chr2 < 0) { Log.W("present: list close failed 0x" + chr2.ToString("X8")); return; }
            Marshal.WriteIntPtr(copyListArray, copyList);
            ExecuteCommandListsFn execute = (ExecuteCommandListsFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyQueue), 10 * IntPtr.Size), typeof(ExecuteCommandListsFn));
            execute(copyQueue, 1, copyListArray);
            QueueSignalFn signal = (QueueSignalFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyQueue), 14 * IntPtr.Size), typeof(QueueSignalFn));
            FenceGetCompletedValueFn completed = (FenceGetCompletedValueFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyFence), 8 * IntPtr.Size), typeof(FenceGetCompletedValueFn));
            copyFenceValue++;
            int shr = signal(copyQueue, copyFence, copyFenceValue);
            if (shr < 0) { Log.W("present: signal failed 0x" + shr.ToString("X8")); return; }
            for (int i = 0; i < 2000 && completed(copyFence) < copyFenceValue; i++) System.Threading.Thread.Sleep(1);

            presentCount++;
            double ms = (DateTime.UtcNow - started).TotalMilliseconds;
            if (presentCount <= 3 || DateTime.UtcNow >= lastPresentLog)
            {
                lastPresentLog = DateTime.UtcNow.AddSeconds(5);
                Log.W(string.Format("present #{0}: {1} rows, {2} ms, fence={3}", presentCount, d.Height, ms.ToString("F1"), completed(copyFence)));
            }
        }

        static bool CreateCopyObjects(SharedEntry entry, D3D12_RESOURCE_DESC d, string key)
        {
            IntPtr dev = entry.Device;
            IntPtr vt = Marshal.ReadIntPtr(dev);
            CreateCommittedResourceFn createRes = (CreateCommittedResourceFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, 27 * IntPtr.Size), typeof(CreateCommittedResourceFn));
            GetCopyableFootprintsFn footprints = (GetCopyableFootprintsFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, 38 * IntPtr.Size), typeof(GetCopyableFootprintsFn));

            Guid iidRes = new Guid("696442be-a72e-4059-bc79-5b5c98040fad");
            copyLayout = new D3D12_PLACED_SUBRESOURCE_FOOTPRINT();
            uint numRows; ulong rowSize, totalBytes;
            footprints(dev, ref d, 0, 1, 0, ref copyLayout, out numRows, out rowSize, out totalBytes);

            D3D12_HEAP_PROPERTIES heap = new D3D12_HEAP_PROPERTIES();
            heap.Type = 2; // UPLOAD
            D3D12_RESOURCE_DESC bd = new D3D12_RESOURCE_DESC();
            bd.Dimension = 1; bd.Width = totalBytes; bd.Height = 1; bd.DepthOrArraySize = 1; bd.MipLevels = 1;
            bd.SampleDesc.Count = 1; bd.Layout = 1; // ROW_MAJOR
            int hr = createRes(dev, ref heap, 0, ref bd, 0xAC3 /* GENERIC_READ */, IntPtr.Zero, ref iidRes, out copyUpload);
            if (hr < 0) { Log.W("present: upload buffer creation failed 0x" + hr.ToString("X8")); copyUpload = IntPtr.Zero; return false; }
            MapResourceFn map12 = (MapResourceFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyUpload), 8 * IntPtr.Size), typeof(MapResourceFn));
            hr = map12(copyUpload, 0, IntPtr.Zero, out copyUploadPtr);
            if (hr < 0) { Log.W("present: upload map failed 0x" + hr.ToString("X8")); return false; }

            Guid iidQueue = new Guid("0ec870a6-5d7e-4c22-8cfc-5baae07616ed");
            D3D12_COMMAND_QUEUE_DESC qd = new D3D12_COMMAND_QUEUE_DESC();
            CreateCommandQueueFn createQueue = (CreateCommandQueueFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, 8 * IntPtr.Size), typeof(CreateCommandQueueFn));
            hr = createQueue(dev, ref qd, ref iidQueue, out copyQueue);
            if (hr < 0) { Log.W("present: queue creation failed 0x" + hr.ToString("X8")); return false; }
            Guid iidAlloc = new Guid("6102dee4-af59-4b09-b999-b44d73f09b24");
            CreateCommandAllocatorFn createAlloc = (CreateCommandAllocatorFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, 9 * IntPtr.Size), typeof(CreateCommandAllocatorFn));
            hr = createAlloc(dev, 0, ref iidAlloc, out copyAlloc);
            if (hr < 0) { Log.W("present: allocator creation failed 0x" + hr.ToString("X8")); return false; }
            Guid iidList = new Guid("5b160d0f-ac1b-4185-8ba8-b3ae42a5a455");
            CreateCommandListFn createList = (CreateCommandListFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, 12 * IntPtr.Size), typeof(CreateCommandListFn));
            hr = createList(dev, 0, 0, copyAlloc, IntPtr.Zero, ref iidList, out copyList);
            if (hr < 0) { Log.W("present: list creation failed 0x" + hr.ToString("X8")); return false; }
            // CreateCommandList returns the list already open; close it so the
            // first present can start with a Reset.
            CommandListCloseFn closeNew = (CommandListCloseFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(Marshal.ReadIntPtr(copyList), 9 * IntPtr.Size), typeof(CommandListCloseFn));
            hr = closeNew(copyList);
            if (hr < 0) { Log.W("present: initial list close failed 0x" + hr.ToString("X8")); return false; }
            Guid iidFence = new Guid("0a753dcf-c4d8-4b91-adf6-be5a60d95a76");
            CreateFenceFn createFence = (CreateFenceFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, 36 * IntPtr.Size), typeof(CreateFenceFn));
            hr = createFence(dev, 0, 0, ref iidFence, out copyFence);
            if (hr < 0) { Log.W("present: fence creation failed 0x" + hr.ToString("X8")); return false; }
            copyListArray = Marshal.AllocHGlobal(8);

            copyKey = key;
            Log.W(string.Format("present: objects for {0}: upload=0x{1:X} {2} bytes rowPitch={3} queue=0x{4:X} list=0x{5:X} fence=0x{6:X}",
                key, copyUpload.ToInt64(), totalBytes, copyLayout.RowPitch, copyQueue.ToInt64(), copyList.ToInt64(), copyFence.ToInt64()));
            return true;
        }

        static int CreateSubstitute(IntPtr device, SharedEntry entry, out IntPtr texture)
        {
            D3D12_RESOURCE_DESC d = entry.Desc;
            texture = IntPtr.Zero;
            string key = d.Width + "x" + d.Height + "x" + d.DepthOrArraySize + "x" + d.MipLevels + ":" + d.Format;
            lock (gate)
            {
                IntPtr cached;
                if (substitutes.TryGetValue(key, out cached) && cached != IntPtr.Zero)
                {
                    Marshal.AddRef(cached);
                    texture = cached;
                    return 0;
                }
            }
            D3D11_TEXTURE2D_DESC td = new D3D11_TEXTURE2D_DESC();
            td.Width = (uint)d.Width;
            td.Height = d.Height;
            td.MipLevels = d.MipLevels == 0 ? 1u : d.MipLevels;
            td.ArraySize = d.DepthOrArraySize == 0 ? 1u : d.DepthOrArraySize;
            td.Format = d.Format;
            td.SampleCount = d.SampleDesc.Count == 0 ? 1u : d.SampleDesc.Count;
            td.SampleQuality = d.SampleDesc.Quality;
            td.Usage = 0; // DEFAULT
            td.BindFlags = 0x8 | 0x20; // SHADER_RESOURCE | RENDER_TARGET
            IntPtr vt = Marshal.ReadIntPtr(device);
            CreateTexture2DFn create = (CreateTexture2DFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, D3D11_SLOT_CREATE_TEXTURE2D * IntPtr.Size), typeof(CreateTexture2DFn));
            IntPtr tex;
            int hr = create(device, ref td, IntPtr.Zero, out tex);
            Log.W(string.Format("substitute texture: {0} bind=0x{1:X} -> 0x{2:X8} tex=0x{3:X}", key, td.BindFlags, hr, tex.ToInt64()));
            if (hr < 0 && td.BindFlags != 0)
            {
                td.BindFlags = 0;
                hr = create(device, ref td, IntPtr.Zero, out tex);
                Log.W(string.Format("substitute texture retry without bind flags -> 0x{0:X8} tex=0x{1:X}", hr, tex.ToInt64()));
            }
            if (hr >= 0)
            {
                lock (gate) { substitutes[key] = tex; }
                Marshal.AddRef(tex);
                texture = tex;
            }
            return hr;
        }
    }
}
