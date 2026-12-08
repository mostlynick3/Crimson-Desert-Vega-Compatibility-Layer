// VkPsoProbe - minimal Vulkan compute-pipeline + pipeline-cache serialization probe.
// Build (x64): C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /nologo /target:exe /platform:x64 /out:VkPsoProbe.exe VkPsoProbe.cs
// Usage: VkPsoProbe.exe [nopipe]
// Each stage prints and flushes a line, so if the process dies the last printed line attributes the crash.
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

static class Vk
{
    public const int VK_SUCCESS = 0;

    public const int VK_STRUCTURE_TYPE_APPLICATION_INFO = 0;
    public const int VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO = 1;
    public const int VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO = 2;
    public const int VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO = 3;
    public const int VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO = 16;
    public const int VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO = 17;
    public const int VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO = 18;
    public const int VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO = 29;
    public const int VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO = 30;

    public const uint VK_QUEUE_GRAPHICS_BIT = 0x1;
    public const uint VK_QUEUE_COMPUTE_BIT = 0x2;
    public const uint VK_QUEUE_TRANSFER_BIT = 0x4;
    public const uint VK_SHADER_STAGE_COMPUTE_BIT = 0x20;

    [StructLayout(LayoutKind.Sequential)]
    public struct VkApplicationInfo
    {
        public int sType;              // 0
        public IntPtr pNext;           // 8
        public IntPtr pApplicationName;// 16
        public uint applicationVersion;// 24
        public IntPtr pEngineName;     // 32
        public uint engineVersion;     // 40
        public uint apiVersion;        // 44
    }                                  // size 48

    [StructLayout(LayoutKind.Sequential)]
    public struct VkInstanceCreateInfo
    {
        public int sType;                    // 0
        public IntPtr pNext;                 // 8
        public uint flags;                   // 16
        public IntPtr pApplicationInfo;      // 24
        public uint enabledLayerCount;       // 32
        public IntPtr ppEnabledLayerNames;   // 40
        public uint enabledExtensionCount;   // 48
        public IntPtr ppEnabledExtensionNames;// 56
    }                                        // size 64

    [StructLayout(LayoutKind.Sequential)]
    public struct VkDeviceQueueCreateInfo
    {
        public int sType;            // 0
        public IntPtr pNext;         // 8
        public uint flags;           // 16
        public uint queueFamilyIndex;// 20
        public uint queueCount;      // 24
        public IntPtr pQueuePriorities; // 32
    }                                  // size 40

    [StructLayout(LayoutKind.Sequential)]
    public struct VkDeviceCreateInfo
    {
        public int sType;                      // 0
        public IntPtr pNext;                   // 8
        public uint flags;                     // 16
        public uint queueCreateInfoCount;      // 20
        public IntPtr pQueueCreateInfos;       // 24
        public uint enabledLayerCount;         // 32
        public IntPtr ppEnabledLayerNames;     // 40
        public uint enabledExtensionCount;     // 48
        public IntPtr ppEnabledExtensionNames; // 56
        public IntPtr pEnabledFeatures;        // 64
    }                                          // size 72

    [StructLayout(LayoutKind.Sequential)]
    public struct VkExtent3D
    {
        public uint width;
        public uint height;
        public uint depth;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct VkQueueFamilyProperties
    {
        public uint queueFlags;              // 0
        public uint queueCount;              // 4
        public uint timestampValidBits;      // 8
        public VkExtent3D minImageTransferGranularity; // 12
    }                                          // size 24

    [StructLayout(LayoutKind.Sequential)]
    public struct VkShaderModuleCreateInfo
    {
        public int sType;      // 0
        public IntPtr pNext;   // 8
        public uint flags;     // 16
        public UIntPtr codeSize;// 24 (size_t, 8-byte aligned on x64)
        public IntPtr pCode;   // 32
    }                          // size 40

    [StructLayout(LayoutKind.Sequential)]
    public struct VkPipelineShaderStageCreateInfo
    {
        public int sType;         // 0
        public IntPtr pNext;      // 8
        public uint flags;        // 16
        public uint stage;        // 20
        public IntPtr module;     // 24
        public IntPtr pName;      // 32
        public IntPtr pSpecializationInfo; // 40
    }                             // size 48

    [StructLayout(LayoutKind.Sequential)]
    public struct VkPipelineLayoutCreateInfo
    {
        public int sType;                 // 0
        public IntPtr pNext;              // 8
        public uint flags;                // 16
        public uint setLayoutCount;       // 20
        public IntPtr pSetLayouts;        // 24
        public uint pushConstantRangeCount;// 32
        public IntPtr pPushConstantRanges; // 40
    }                                      // size 48

    [StructLayout(LayoutKind.Sequential)]
    public struct VkComputePipelineCreateInfo
    {
        public int sType;                        // 0
        public IntPtr pNext;                     // 8
        public uint flags;                       // 16
        public VkPipelineShaderStageCreateInfo stage; // 24
        public IntPtr layout;                    // 72
        public IntPtr basePipelineHandle;        // 80
        public int basePipelineIndex;            // 88
    }                                            // size 96

    [StructLayout(LayoutKind.Sequential)]
    public struct VkPipelineCacheCreateInfo
    {
        public int sType;          // 0
        public IntPtr pNext;       // 8
        public uint flags;         // 16
        public UIntPtr initialDataSize; // 24 (size_t, 8-byte aligned on x64)
        public IntPtr pInitialData; // 32
    }                              // size 40

    [DllImport("vulkan-1.dll")]
    public static extern int vkCreateInstance(ref VkInstanceCreateInfo pCreateInfo, IntPtr pAllocator, out IntPtr pInstance);

    [DllImport("vulkan-1.dll")]
    public static extern int vkEnumeratePhysicalDevices(IntPtr instance, ref uint pPhysicalDeviceCount, IntPtr pPhysicalDevices);

    [DllImport("vulkan-1.dll")]
    public static extern void vkGetPhysicalDeviceProperties(IntPtr physicalDevice, IntPtr pProperties);

    [DllImport("vulkan-1.dll")]
    public static extern void vkGetPhysicalDeviceQueueFamilyProperties(IntPtr physicalDevice, ref uint pQueueFamilyPropertyCount, IntPtr pQueueFamilyProperties);

    [DllImport("vulkan-1.dll")]
    public static extern int vkCreateDevice(IntPtr physicalDevice, ref VkDeviceCreateInfo pCreateInfo, IntPtr pAllocator, out IntPtr pDevice);

    [DllImport("vulkan-1.dll")]
    public static extern void vkGetDeviceQueue(IntPtr device, uint queueFamilyIndex, uint queueIndex, out IntPtr pQueue);

    [DllImport("vulkan-1.dll")]
    public static extern int vkCreatePipelineCache(IntPtr device, ref VkPipelineCacheCreateInfo pCreateInfo, IntPtr pAllocator, out IntPtr pPipelineCache);

    [DllImport("vulkan-1.dll")]
    public static extern int vkGetPipelineCacheData(IntPtr device, IntPtr pipelineCache, ref UIntPtr pDataSize, IntPtr pData);

    [DllImport("vulkan-1.dll")]
    public static extern int vkCreateShaderModule(IntPtr device, ref VkShaderModuleCreateInfo pCreateInfo, IntPtr pAllocator, out IntPtr pShaderModule);

    [DllImport("vulkan-1.dll")]
    public static extern int vkCreatePipelineLayout(IntPtr device, ref VkPipelineLayoutCreateInfo pCreateInfo, IntPtr pAllocator, out IntPtr pPipelineLayout);

    [DllImport("vulkan-1.dll")]
    public static extern int vkCreateComputePipelines(IntPtr device, IntPtr pipelineCache, uint createInfoCount, IntPtr pCreateInfos, IntPtr pAllocator, IntPtr pPipelines);

    [DllImport("vulkan-1.dll")]
    public static extern void vkDestroyPipeline(IntPtr device, IntPtr pipeline, IntPtr pAllocator);

    [DllImport("vulkan-1.dll")]
    public static extern void vkDestroyPipelineCache(IntPtr device, IntPtr pipelineCache, IntPtr pAllocator);

    [DllImport("vulkan-1.dll")]
    public static extern void vkDestroyPipelineLayout(IntPtr device, IntPtr pipelineLayout, IntPtr pAllocator);

    [DllImport("vulkan-1.dll")]
    public static extern void vkDestroyShaderModule(IntPtr device, IntPtr shaderModule, IntPtr pAllocator);

    [DllImport("vulkan-1.dll")]
    public static extern void vkDestroyDevice(IntPtr device, IntPtr pAllocator);

    [DllImport("vulkan-1.dll")]
    public static extern void vkDestroyInstance(IntPtr instance, IntPtr pAllocator);
}

static class Program
{
    static void Say(string s)
    {
        Console.WriteLine(s);
        Console.Out.Flush();
    }

    static bool CheckSize(Type t, int expected)
    {
        int actual = Marshal.SizeOf(t);
        bool ok = actual == expected;
        Say("  sizeof(" + t.Name + ") = " + actual + (ok ? " OK" : " MISMATCH expected " + expected));
        return ok;
    }

    static string ReadAnsi(IntPtr p, int max)
    {
        byte[] b = new byte[max];
        Marshal.Copy(p, b, 0, max);
        int n = Array.IndexOf(b, (byte)0);
        if (n < 0) n = max;
        return Encoding.ASCII.GetString(b, 0, n);
    }

    static void HexDump(IntPtr p, int count)
    {
        if (count <= 0)
        {
            Say("  first 16 bytes: (no data)");
            return;
        }
        byte[] b = new byte[count];
        Marshal.Copy(p, b, 0, count);
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < b.Length; i++)
        {
            if (i > 0) sb.Append(' ');
            sb.Append(b[i].ToString("x2"));
        }
        Say("  first " + count + " bytes: " + sb);
    }

    static int Main(string[] args)
    {
        bool nopipe = false;
        int loops = 1;
        string dumpPath = null, loadPath = null;
        for (int i = 0; i < args.Length; i++)
        {
            string a = args[i];
            if (string.Equals(a, "nopipe", StringComparison.OrdinalIgnoreCase)) nopipe = true;
            else if (a.StartsWith("loops=", StringComparison.OrdinalIgnoreCase)) int.TryParse(a.Substring(6), out loops);
            else if (a.StartsWith("dump=", StringComparison.OrdinalIgnoreCase)) dumpPath = a.Substring(5);
            else if (a.StartsWith("load=", StringComparison.OrdinalIgnoreCase)) loadPath = a.Substring(5);
        }
        if (loops < 1) loops = 1;

        Say("VkPsoProbe start (nopipe=" + nopipe + ", loops=" + loops +
            ", load=" + (loadPath == null ? "-" : loadPath) + ", dump=" + (dumpPath == null ? "-" : dumpPath) + ")");

        bool sizesOk = true;
        sizesOk &= CheckSize(typeof(Vk.VkApplicationInfo), 48);
        sizesOk &= CheckSize(typeof(Vk.VkInstanceCreateInfo), 64);
        sizesOk &= CheckSize(typeof(Vk.VkDeviceQueueCreateInfo), 40);
        sizesOk &= CheckSize(typeof(Vk.VkDeviceCreateInfo), 72);
        sizesOk &= CheckSize(typeof(Vk.VkQueueFamilyProperties), 24);
        sizesOk &= CheckSize(typeof(Vk.VkShaderModuleCreateInfo), 40);
        sizesOk &= CheckSize(typeof(Vk.VkPipelineShaderStageCreateInfo), 48);
        sizesOk &= CheckSize(typeof(Vk.VkPipelineLayoutCreateInfo), 48);
        sizesOk &= CheckSize(typeof(Vk.VkComputePipelineCreateInfo), 96);
        sizesOk &= CheckSize(typeof(Vk.VkPipelineCacheCreateInfo), 40);
        if (!sizesOk) { Say("struct size mismatch -> abort"); return 2; }

        // Exact minimal valid SPIR-V compute shader (bound = 5).
        uint[] spirv = new uint[]
        {
            0x07230203, 0x00010000, 0x00000000, 0x00000005, 0x00000000,
            0x00020011, 0x00000001,
            0x0003000E, 0x00000000, 0x00000001,
            0x0005000F, 0x00000005, 0x00000001, 0x6E69616D, 0x00000000,
            0x00060010, 0x00000001, 0x00000011, 0x00000001, 0x00000001, 0x00000001,
            0x00020013, 0x00000002,
            0x00030021, 0x00000003, 0x00000002,
            0x00050036, 0x00000002, 0x00000001, 0x00000000, 0x00000003,
            0x000200F8, 0x00000004,
            0x000100FD,
            0x00010038
        };

        IntPtr instance = IntPtr.Zero, device = IntPtr.Zero, cache = IntPtr.Zero,
               module = IntPtr.Zero, layout = IntPtr.Zero, queue = IntPtr.Zero;
        IntPtr[] pipelines = new IntPtr[loops];
        IntPtr appName = IntPtr.Zero, engineName = IntPtr.Zero, entryName = IntPtr.Zero;
        IntPtr appInfoPtr = IntPtr.Zero, deviceArray = IntPtr.Zero, propsPtr = IntPtr.Zero,
               qfPtr = IntPtr.Zero, prioPtr = IntPtr.Zero, queueInfoPtr = IntPtr.Zero,
               cpPtr = IntPtr.Zero, pipeOutPtr = IntPtr.Zero, dataPtr = IntPtr.Zero,
               initialPtr = IntPtr.Zero;
        GCHandle spirvPin = default(GCHandle);

        try
        {
            appName = Marshal.StringToHGlobalAnsi("VkPsoProbe");
            engineName = Marshal.StringToHGlobalAnsi("VkPsoProbe");
            entryName = Marshal.StringToHGlobalAnsi("main");

            // ---------------- instance ----------------
            Vk.VkApplicationInfo app = new Vk.VkApplicationInfo();
            app.sType = Vk.VK_STRUCTURE_TYPE_APPLICATION_INFO;
            app.pApplicationName = appName;
            app.applicationVersion = 1;
            app.pEngineName = engineName;
            app.engineVersion = 1;
            app.apiVersion = 0x00401000; // Vulkan 1.1.0
            appInfoPtr = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(Vk.VkApplicationInfo)));
            Marshal.StructureToPtr(app, appInfoPtr, false);

            Vk.VkInstanceCreateInfo ici = new Vk.VkInstanceCreateInfo();
            ici.sType = Vk.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
            ici.pApplicationInfo = appInfoPtr;

            int r = Vk.vkCreateInstance(ref ici, IntPtr.Zero, out instance);
            Say("[1] vkCreateInstance(apiVersion 1.1.0, no layers/extensions) -> " + r);
            if (r != 0) return 11;

            // ---------------- physical device ----------------
            uint devCount = 0;
            r = Vk.vkEnumeratePhysicalDevices(instance, ref devCount, IntPtr.Zero);
            Say("[2] vkEnumeratePhysicalDevices(count) -> " + r + " count=" + devCount);
            if (r != 0 || devCount == 0) return 12;
            deviceArray = Marshal.AllocHGlobal(IntPtr.Size * (int)devCount);
            r = Vk.vkEnumeratePhysicalDevices(instance, ref devCount, deviceArray);
            if (r != 0) { Say("[2] vkEnumeratePhysicalDevices(list) -> " + r); return 12; }

            propsPtr = Marshal.AllocHGlobal(1024);
            int chosen = -1;
            for (int i = 0; i < (int)devCount; i++)
            {
                IntPtr pd = Marshal.ReadIntPtr(deviceArray, i * IntPtr.Size);
                Vk.vkGetPhysicalDeviceProperties(pd, propsPtr);
                uint vendor = (uint)Marshal.ReadInt32(propsPtr, 8);
                uint api = (uint)Marshal.ReadInt32(propsPtr, 0);
                uint drv = (uint)Marshal.ReadInt32(propsPtr, 4);
                string name = ReadAnsi(IntPtr.Add(propsPtr, 20), 256);
                Say("[2] device " + i + ": \"" + name + "\" vendor=0x" + vendor.ToString("x4") +
                    " api=0x" + api.ToString("x8") + " driver=0x" + drv.ToString("x8"));
                if (vendor == 0x1002 && chosen < 0) chosen = i;
            }
            if (chosen < 0) chosen = 0;
            IntPtr physicalDevice = Marshal.ReadIntPtr(deviceArray, chosen * IntPtr.Size);
            Vk.vkGetPhysicalDeviceProperties(physicalDevice, propsPtr);
            string devName = ReadAnsi(IntPtr.Add(propsPtr, 20), 256);
            Say("[2] using device " + chosen + ": \"" + devName + "\"");
            Say("[2] deviceName = " + devName);

            // ---------------- queue families ----------------
            uint qfCount = 0;
            Vk.vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice, ref qfCount, IntPtr.Zero);
            Say("[3] queue family count = " + qfCount);
            int qfStride = Marshal.SizeOf(typeof(Vk.VkQueueFamilyProperties));
            qfPtr = Marshal.AllocHGlobal(qfStride * (int)qfCount);
            Vk.vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice, ref qfCount, qfPtr);
            int qfIndex = -1;
            for (int i = 0; i < (int)qfCount; i++)
            {
                Vk.VkQueueFamilyProperties qp = (Vk.VkQueueFamilyProperties)Marshal.PtrToStructure(
                    IntPtr.Add(qfPtr, i * qfStride), typeof(Vk.VkQueueFamilyProperties));
                Say("[3] family " + i + ": flags=0x" + qp.queueFlags.ToString("x") + " queues=" + qp.queueCount);
                if (qfIndex < 0 && (qp.queueFlags & Vk.VK_QUEUE_COMPUTE_BIT) != 0 && qp.queueCount > 0)
                    qfIndex = i;
            }
            if (qfIndex < 0) { Say("[3] no compute queue family"); return 14; }

            // ---------------- device ----------------
            prioPtr = Marshal.AllocHGlobal(4);
            Marshal.StructureToPtr(1.0f, prioPtr, false);

            Vk.VkDeviceQueueCreateInfo qci = new Vk.VkDeviceQueueCreateInfo();
            qci.sType = Vk.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
            qci.queueFamilyIndex = (uint)qfIndex;
            qci.queueCount = 1;
            qci.pQueuePriorities = prioPtr;
            queueInfoPtr = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(Vk.VkDeviceQueueCreateInfo)));
            Marshal.StructureToPtr(qci, queueInfoPtr, false);

            Vk.VkDeviceCreateInfo dci = new Vk.VkDeviceCreateInfo();
            dci.sType = Vk.VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
            dci.queueCreateInfoCount = 1;
            dci.pQueueCreateInfos = queueInfoPtr;

            r = Vk.vkCreateDevice(physicalDevice, ref dci, IntPtr.Zero, out device);
            Say("[4] vkCreateDevice(queue family " + qfIndex + ") -> " + r);
            if (r != 0) return 15;
            Vk.vkGetDeviceQueue(device, (uint)qfIndex, 0, out queue);

            // ---------------- pipeline cache ----------------
            Vk.VkPipelineCacheCreateInfo pcci = new Vk.VkPipelineCacheCreateInfo();
            pcci.sType = Vk.VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO;
            pcci.initialDataSize = UIntPtr.Zero;
            pcci.pInitialData = IntPtr.Zero;
            if (loadPath != null)
            {
                byte[] blob = File.ReadAllBytes(loadPath);
                initialPtr = Marshal.AllocHGlobal(blob.Length);
                Marshal.Copy(blob, 0, initialPtr, blob.Length);
                pcci.initialDataSize = (UIntPtr)(uint)blob.Length;
                pcci.pInitialData = initialPtr;
                Say("[5] loaded initial cache data: " + blob.Length + " bytes from " + loadPath);
            }
            r = Vk.vkCreatePipelineCache(device, ref pcci, IntPtr.Zero, out cache);
            Say("[5] vkCreatePipelineCache(initialData=" + (loadPath == null ? "NULL" : pcci.initialDataSize.ToUInt64() + " bytes") + ") -> " + r);
            if (r != 0) return 16;

            // ---------------- pipeline layout ----------------
            Vk.VkPipelineLayoutCreateInfo plci = new Vk.VkPipelineLayoutCreateInfo();
            plci.sType = Vk.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
            r = Vk.vkCreatePipelineLayout(device, ref plci, IntPtr.Zero, out layout);
            Say("[7] vkCreatePipelineLayout(empty) -> " + r);
            if (r != 0) return 18;

            // ---------------- shader module(s) + compute pipeline(s) ----------------
            int variants = nopipe ? 1 : loops;
            for (int k = 0; k < variants; k++)
            {
                // Vary LocalSize so each pipeline is distinct and the cache grows.
                spirv[18] = (uint)(1 + (k % 8));
                spirv[19] = (uint)(1 + ((k / 8) % 8));
                spirv[20] = (uint)(1 + ((k / 64) % 4));

                spirvPin = GCHandle.Alloc(spirv, GCHandleType.Pinned);
                Vk.VkShaderModuleCreateInfo smci = new Vk.VkShaderModuleCreateInfo();
                smci.sType = Vk.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
                smci.codeSize = (UIntPtr)(uint)(spirv.Length * 4);
                smci.pCode = spirvPin.AddrOfPinnedObject();
                r = Vk.vkCreateShaderModule(device, ref smci, IntPtr.Zero, out module);
                if (k == 0) Say("[6] vkCreateShaderModule(" + (spirv.Length * 4) + " bytes SPIR-V) -> " + r);
                if (r != 0) return 17;

                if (nopipe)
                {
                    Say("[8] vkCreateComputePipelines SKIPPED (nopipe)");
                }
                else
                {
                    Vk.VkComputePipelineCreateInfo cp = new Vk.VkComputePipelineCreateInfo();
                    cp.sType = Vk.VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO;
                    cp.stage.sType = Vk.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
                    cp.stage.stage = Vk.VK_SHADER_STAGE_COMPUTE_BIT;
                    cp.stage.module = module;
                    cp.stage.pName = entryName;
                    cp.layout = layout;
                    cpPtr = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(Vk.VkComputePipelineCreateInfo)));
                    Marshal.StructureToPtr(cp, cpPtr, false);
                    pipeOutPtr = Marshal.AllocHGlobal(IntPtr.Size);
                    Marshal.WriteIntPtr(pipeOutPtr, IntPtr.Zero);

                    Stopwatch sw = Stopwatch.StartNew();
                    r = Vk.vkCreateComputePipelines(device, cache, 1, cpPtr, IntPtr.Zero, pipeOutPtr);
                    sw.Stop();
                    pipelines[k] = Marshal.ReadIntPtr(pipeOutPtr);
                    Say("[8] pipeline " + k + " LocalSize " + spirv[18] + "x" + spirv[19] + "x" + spirv[20] + " -> " + r +
                        " compile=" + sw.ElapsedMilliseconds + " ms");
                    if (r != 0) return 19;

                    Marshal.FreeHGlobal(cpPtr); cpPtr = IntPtr.Zero;
                    Marshal.FreeHGlobal(pipeOutPtr); pipeOutPtr = IntPtr.Zero;
                }

                Vk.vkDestroyShaderModule(device, module, IntPtr.Zero);
                module = IntPtr.Zero;
                spirvPin.Free();
                spirvPin = default(GCHandle);
            }

            // ---------------- pipeline cache serialization ----------------
            UIntPtr dataSize = UIntPtr.Zero;
            r = Vk.vkGetPipelineCacheData(device, cache, ref dataSize, IntPtr.Zero);
            Say("[9] vkGetPipelineCacheData(size query, pData=NULL) -> " + r + " size=" + dataSize.ToUInt64());
            if (r != 0) return 20;

            ulong sz = dataSize.ToUInt64();
            int alloc = (int)(sz == 0 ? 1 : sz);
            dataPtr = Marshal.AllocHGlobal(alloc);
            UIntPtr dataSize2 = (UIntPtr)sz;

            Say("[10] ABOUT TO CALL second vkGetPipelineCacheData (buffer=" + alloc + " bytes, pDataSize=" + sz + ") -- if the process dies, the crash is HERE");
            r = Vk.vkGetPipelineCacheData(device, cache, ref dataSize2, dataPtr);
            Say("[11] second vkGetPipelineCacheData(pData!=NULL) -> " + r + " written=" + dataSize2.ToUInt64());
            if (r != 0) return 21;
            HexDump(dataPtr, (int)Math.Min(16UL, dataSize2.ToUInt64()));

            if (dumpPath != null && dataSize2.ToUInt64() > 0)
            {
                byte[] blob = new byte[(int)dataSize2.ToUInt64()];
                Marshal.Copy(dataPtr, blob, 0, blob.Length);
                File.WriteAllBytes(dumpPath, blob);
                Say("[11] dumped " + blob.Length + " bytes to " + dumpPath);
            }

            Say("[12] DONE (all stages completed)");
            return 0;
        }
        finally
        {
            if (pipelines != null)
                for (int i = 0; i < pipelines.Length; i++)
                    if (pipelines[i] != IntPtr.Zero) Vk.vkDestroyPipeline(device, pipelines[i], IntPtr.Zero);
            if (layout != IntPtr.Zero) Vk.vkDestroyPipelineLayout(device, layout, IntPtr.Zero);
            if (module != IntPtr.Zero) Vk.vkDestroyShaderModule(device, module, IntPtr.Zero);
            if (cache != IntPtr.Zero) Vk.vkDestroyPipelineCache(device, cache, IntPtr.Zero);
            if (device != IntPtr.Zero) Vk.vkDestroyDevice(device, IntPtr.Zero);
            if (instance != IntPtr.Zero) Vk.vkDestroyInstance(instance, IntPtr.Zero);

            if (spirvPin.IsAllocated) spirvPin.Free();
            if (appName != IntPtr.Zero) Marshal.FreeHGlobal(appName);
            if (engineName != IntPtr.Zero) Marshal.FreeHGlobal(engineName);
            if (entryName != IntPtr.Zero) Marshal.FreeHGlobal(entryName);
            if (appInfoPtr != IntPtr.Zero) Marshal.FreeHGlobal(appInfoPtr);
            if (deviceArray != IntPtr.Zero) Marshal.FreeHGlobal(deviceArray);
            if (propsPtr != IntPtr.Zero) Marshal.FreeHGlobal(propsPtr);
            if (qfPtr != IntPtr.Zero) Marshal.FreeHGlobal(qfPtr);
            if (prioPtr != IntPtr.Zero) Marshal.FreeHGlobal(prioPtr);
            if (queueInfoPtr != IntPtr.Zero) Marshal.FreeHGlobal(queueInfoPtr);
            if (cpPtr != IntPtr.Zero) Marshal.FreeHGlobal(cpPtr);
            if (pipeOutPtr != IntPtr.Zero) Marshal.FreeHGlobal(pipeOutPtr);
            if (dataPtr != IntPtr.Zero) Marshal.FreeHGlobal(dataPtr);
            if (initialPtr != IntPtr.Zero) Marshal.FreeHGlobal(initialPtr);
        }
    }
}
