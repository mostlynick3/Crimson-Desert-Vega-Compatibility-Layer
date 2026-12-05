param(
    [string]$SpirvToolsDll = 'E:\Games\Crimson Desert\bin64\spirv-tools-shared.dll',
    [string]$DumpDir      = 'E:\Games\Crimson Desert\bin64\shader-dump',
    [string]$OutDir       = 'E:\Games\Crimson Desert\bin64\shader-substitute',
    [string[]]$Hashes = @(
        '2739195a44606b8f','9b3567d08cbb0aea','38a9d344e433c494','063ef335d41e3d00',
        '78d358387a040344','9fb199af79588f04','c48f153db073054e','14ffdf3d321a56ed',
        'c3aeae6f7d8fbfca'
    )
)

$code = @'
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;

public static class VegaStubBuilder
{
    [StructLayout(LayoutKind.Sequential)] struct SpvBinary { public IntPtr code; public UIntPtr wordCount; }
    [StructLayout(LayoutKind.Sequential)] struct SpvText { public IntPtr str; public UIntPtr length; }
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate IntPtr ContextCreate(int env);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int BinaryToText(IntPtr ctx, IntPtr code, UIntPtr wordCount, uint options, out IntPtr text, out IntPtr diag);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int TextToBinary(IntPtr ctx, IntPtr text, UIntPtr len, out IntPtr bin, out IntPtr diag);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int Validate(IntPtr ctx, SpvBinary bin, IntPtr diag);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void TextDestroy(SpvText text);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void BinaryDestroy(SpvBinary bin);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate void ContextDestroy(IntPtr ctx);
    [DllImport("kernel32.dll", CharSet = CharSet.Ansi)] static extern IntPtr LoadLibrary(string p);
    [DllImport("kernel32.dll", CharSet = CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr h, string n);

    static T Fn<T>(IntPtr h, string n)
    {
        return (T)(object)Marshal.GetDelegateForFunctionPointer(GetProcAddress(h, n), typeof(T));
    }

    public static string Build(string dll, string dumpDir, string outDir, string[] hashes)
    {
        IntPtr lib = LoadLibrary(dll);
        if (lib == IntPtr.Zero) return "cannot load " + dll;

        ContextCreate create = Fn<ContextCreate>(lib, "spvContextCreate");
        BinaryToText b2t = Fn<BinaryToText>(lib, "spvBinaryToText");
        TextToBinary t2b = Fn<TextToBinary>(lib, "spvTextToBinary");
        Validate validate = Fn<Validate>(lib, "spvValidate");
        TextDestroy textDestroy = Fn<TextDestroy>(lib, "spvTextDestroy");
        BinaryDestroy binDestroy = Fn<BinaryDestroy>(lib, "spvBinaryDestroy");
        ContextDestroy ctxDestroy = Fn<ContextDestroy>(lib, "spvContextDestroy");

        IntPtr ctx = create(0); // universal env: validation profile is not the GPU driver
        Directory.CreateDirectory(outDir);
        var report = new StringBuilder();

        Regex anyId = new Regex(@"%(\d+)");
        Regex reEntry = new Regex(@"^\s*OpEntryPoint\s+Fragment\s+%(\d+)\s+""main""");
        Regex rePtr = new Regex(@"^\s*%(\d+)\s*=\s*OpTypePointer\s+Output\s+%(\d+)");
        Regex reOut = new Regex(@"^\s*%(\d+)\s*=\s*OpVariable\s+%(\d+)\s+Output\b");
        Regex reFn = new Regex(@"^\s*%(\d+)\s*=\s*OpFunction\s+%(\d+)\s+(\S+)\s+%(\d+)");

        foreach (string hash in hashes)
        {
            string path = Path.Combine(dumpDir, hash + ".spv");
            if (!File.Exists(path)) { report.AppendLine(hash + ": missing dump"); continue; }

            byte[] bytes = File.ReadAllBytes(path);
            if (bytes.Length < 20 || bytes.Length % 4 != 0) { report.AppendLine(hash + ": bad binary"); continue; }
            IntPtr code = Marshal.AllocHGlobal(bytes.Length);
            Marshal.Copy(bytes, 0, code, bytes.Length);
            IntPtr text; IntPtr diag;
            Console.WriteLine("STEP b2t " + hash + " words=" + bytes.Length / 4);
            int r = b2t(ctx, code, (UIntPtr)(bytes.Length / 4), 0, out text, out diag);
            Console.WriteLine("STEP b2t done " + r);
            Marshal.FreeHGlobal(code);
            if (r != 0 || text == IntPtr.Zero) { report.AppendLine(hash + ": BinaryToText failed " + r); continue; }
            SpvText txt = new SpvText();
            txt.str = Marshal.ReadIntPtr(text, 0);
            txt.length = (UIntPtr)(long)Marshal.ReadIntPtr(text, 8);
            Console.WriteLine("STEP text len=" + txt.length.ToUInt64() + " ptr=" + txt.str.ToInt64().ToString("X"));
            string asm = Marshal.PtrToStringAnsi(txt.str, (int)txt.length.ToUInt64());
            Console.WriteLine("STEP text copied");
            // textDestroy is skipped: the shipped DLL's ABI differs from upstream; short-lived tool.
            Console.WriteLine("STEP text destroy skipped");

            string[] lines = asm.Split('\n');
            string entryId = null, retId = null, fnType = null;
            int fnLine = -1, fnEnd = -1;
            var outputs = new List<string>();
            var pointerTypes = new Dictionary<string, string>();
            int maxId = 0;
            for (int i = 0; i < lines.Length; i++)
            {
                string line = lines[i];
                Match m = reEntry.Match(line);
                if (m.Success && entryId == null) entryId = m.Groups[1].Value;
                m = rePtr.Match(line);
                if (m.Success) pointerTypes[m.Groups[1].Value] = m.Groups[2].Value;
                m = reOut.Match(line);
                if (m.Success) outputs.Add(m.Groups[1].Value + "|" + m.Groups[2].Value);
                m = reFn.Match(line);
                if (m.Success && entryId != null && m.Groups[1].Value == entryId)
                {
                    fnLine = i; retId = m.Groups[2].Value; fnType = m.Groups[4].Value;
                }
                foreach (Match id in anyId.Matches(line))
                {
                    int v; if (int.TryParse(id.Groups[1].Value, out v) && v > maxId) maxId = v;
                }
            }
            if (fnLine < 0) { report.AppendLine(hash + ": main function not found"); continue; }
            for (int i = fnLine + 1; i < lines.Length; i++)
            {
                if (lines[i].Contains("OpFunctionEnd")) { fnEnd = i; break; }
            }
            if (fnEnd < 0) { report.AppendLine(hash + ": no OpFunctionEnd"); continue; }
            if (outputs.Count == 0) { report.AppendLine(hash + ": no Output variables"); continue; }

            var constDecls = new StringBuilder();
            var body = new StringBuilder();
            body.AppendLine("%" + entryId + " = OpFunction %" + retId + " None %" + fnType);
            body.AppendLine("%" + (maxId + 1) + " = OpLabel");
            foreach (string outSpec in outputs)
            {
                string[] parts = outSpec.Split('|');
                string varId = parts[0], ptrId = parts[1];
                string pointee;
                if (!pointerTypes.TryGetValue(ptrId, out pointee))
                {
                    report.AppendLine(hash + ": no pointee for output " + varId);
                    continue;
                }
                maxId++;
                string nullId = (maxId + 1).ToString();
                constDecls.AppendLine("%" + nullId + " = OpConstantNull %" + pointee);
                body.AppendLine("OpStore %" + varId + " %" + nullId);
            }
            body.AppendLine("OpReturn");
            body.AppendLine("OpFunctionEnd");

            var result = new StringBuilder();
            for (int i = 0; i < fnLine; i++) result.AppendLine(lines[i]);
            result.Append(constDecls.ToString());
            result.Append(body.ToString());
            for (int i = fnEnd + 1; i < lines.Length; i++) result.AppendLine(lines[i]);

            string newAsm = result.ToString();
            IntPtr ntxt = Marshal.StringToHGlobalAnsi(newAsm);
            IntPtr nbin, ndiag;
            Console.WriteLine("STEP t2b chars=" + newAsm.Length);
            r = t2b(ctx, ntxt, (UIntPtr)newAsm.Length, out nbin, out ndiag);
            Console.WriteLine("STEP t2b done " + r);
            Marshal.FreeHGlobal(ntxt);
            if (r != 0 || nbin == IntPtr.Zero) { report.AppendLine(hash + ": reassemble failed " + r); continue; }
            SpvBinary nb = new SpvBinary();
            nb.code = Marshal.ReadIntPtr(nbin, 0);
            nb.wordCount = (UIntPtr)(long)Marshal.ReadIntPtr(nbin, 8);
            int vr = validate(ctx, nb, IntPtr.Zero);
            if (vr != 0) { report.AppendLine(hash + ": VALIDATION FAILED " + vr); continue; }
            IntPtr ncode = nb.code;
            int nwords = (int)nb.wordCount.ToUInt64();
            byte[] res = new byte[nwords * 4];
            Marshal.Copy(ncode, res, 0, res.Length);
            string dest = Path.Combine(outDir, hash + ".spv");
            File.WriteAllBytes(dest, res);
            report.AppendLine(hash + ": OK " + outputs.Count + " outputs, " + nwords + " words");
            // binDestroy skipped (ABI mismatch)
        }
        // ctxDestroy skipped (ABI mismatch)
        return report.ToString();
    }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
Write-Output ([VegaStubBuilder]::Build($SpirvToolsDll, $DumpDir, $OutDir, $Hashes))
