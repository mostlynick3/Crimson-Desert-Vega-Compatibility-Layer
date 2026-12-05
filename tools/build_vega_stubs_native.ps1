param(
    [string]$DumpDir = 'E:\Games\Crimson Desert\bin64\shader-dump',
    [string]$OutDir  = 'E:\Games\Crimson Desert\bin64\shader-substitute',
    [string[]]$Hashes = @(
        '2739195a44606b8f','9b3567d08cbb0aea','38a9d344e433c494','063ef335d41e3d00',
        '78d358387a040344','9fb199af79588f04','c48f153db073054e','14ffdf3d321a56ed',
        'c3aeae6f7d8fbfca'
    )
)

# Dependency-free: parses SPIR-V binary directly and rewrites only the Fragment main.
# Keeps every type/decoration/output variable so the pipeline interface is unchanged.
$code = @'
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;

public static class NativeStubBuilder
{
    static int Make(int wordCount, int opcode) { return (wordCount << 16) | opcode; }
    static void Emit(List<int> res, int[] ins)
    {
        res.Add(Make(ins.Length, ins[0] & 0xFFFF));
        for (int j = 1; j < ins.Length; j++) res.Add(ins[j]);
    }

    public static string Build(string dumpDir, string outDir, string[] hashes)
    {
        Directory.CreateDirectory(outDir);
        var report = new StringBuilder();

        foreach (string hash in hashes)
        {
            string path = Path.Combine(dumpDir, hash + ".spv");
            if (!File.Exists(path)) { report.AppendLine(hash + ": missing dump"); continue; }
            byte[] bytes = File.ReadAllBytes(path);
            if (bytes.Length < 20 || bytes.Length % 4 != 0) { report.AppendLine(hash + ": bad file"); continue; }

            int[] w = new int[bytes.Length / 4];
            Buffer.BlockCopy(bytes, 0, w, 0, bytes.Length);
            if (w[0] != 0x07230203) { report.AppendLine(hash + ": not SPIR-V"); continue; }

            var instrs = new List<int[]>();
            int pos = 5;
            while (pos < w.Length)
            {
                int wc = w[pos] >> 16;
                if (wc == 0 || pos + wc > w.Length) break;
                int[] ins = new int[wc];
                Array.Copy(w, pos, ins, 0, wc);
                instrs.Add(ins);
                pos += wc;
            }

            int entryId = -1, mainIdx = -1, mainEnd = -1;
            var outputs = new List<int[]>(); // varId, ptrId
            var ptrMap = new Dictionary<int, int>();
            int maxId = w[3];
            for (int k = 0; k < instrs.Count; k++)
            {
                int[] ins = instrs[k];
                int op = ins[0] & 0xFFFF;
                if (op == 15 && ins.Length >= 3 && (ins[1] == 4 || ins[1] == 5) && entryId < 0) entryId = ins[2];
                if (op == 32 && ins.Length >= 4) ptrMap[ins[1]] = ins[3];
                if (op == 59 && ins.Length >= 4 && ins[3] == 3) outputs.Add(new int[] { ins[2], ins[1] });
                if (op == 54 && ins.Length >= 5 && entryId > 0 && ins[2] == entryId) mainIdx = k;
                if (op == 56 && mainIdx >= 0 && k > mainIdx && mainEnd < 0) mainEnd = k;
                // do not scan literal words: string literals would corrupt the ID bound
            }
            if (entryId < 0) { report.AppendLine(hash + ": no Fragment entry"); continue; }
            if (mainIdx < 0 || mainEnd < 0) { report.AppendLine(hash + ": main not found"); continue; }
            // compute shaders legitimately have no Output variables; an empty main is fine.

            int[] mainFn = instrs[mainIdx];
            int retType = mainFn[1], fnControl = mainFn[3], fnType = mainFn[4];
            var nullIds = new List<int>();
            var res = new List<int>();
            res.Add(w[0]); res.Add(w[1]); res.Add(w[2]); res.Add(maxId + 1); res.Add(w[4]);

            for (int k = 0; k < mainIdx; k++) Emit(res, instrs[k]);

            foreach (int[] outSpec in outputs)
            {
                int varId = outSpec[0], ptrId = outSpec[1];
                int pointee;
                if (!ptrMap.TryGetValue(ptrId, out pointee)) { report.AppendLine(hash + ": no pointee"); pointee = 0; }
                if (pointee == 0) continue;
                maxId++;
                nullIds.Add(maxId);
                res.Add(Make(3, 46)); res.Add(pointee); res.Add(maxId); // OpConstantNull
            }

            res.Add(Make(5, 54)); res.Add(retType); res.Add(entryId); res.Add(fnControl); res.Add(fnType);
            maxId++;
            int labelId = maxId;
            res.Add(Make(2, 248)); res.Add(labelId); // OpLabel
            for (int i = 0; i < outputs.Count && i < nullIds.Count; i++)
            {
                res.Add(Make(3, 62)); res.Add(outputs[i][0]); res.Add(nullIds[i]); // OpStore
            }
            res.Add(Make(1, 253)); // OpReturn
            res.Add(Make(1, 56));  // OpFunctionEnd

            for (int k = mainEnd + 1; k < instrs.Count; k++) Emit(res, instrs[k]);
            res[3] = maxId + 1;

            byte[] outBytes = new byte[res.Count * 4];
            Buffer.BlockCopy(res.ToArray(), 0, outBytes, 0, outBytes.Length);
            string dest = Path.Combine(outDir, hash + ".spv");
            File.WriteAllBytes(dest, outBytes);
            report.AppendLine(hash + ": OK " + outputs.Count + " outputs, " + res.Count + " words, bound=" + res[3]);
        }
        return report.ToString();
    }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
Write-Output ([NativeStubBuilder]::Build($DumpDir, $OutDir, $Hashes))
