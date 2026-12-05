param(
    [string]$DumpDir = 'E:\Games\Crimson Desert\bin64\shader-dump',
    [string]$OutDir  = 'E:\Games\Crimson Desert\bin64\shader-substitute',
    [string]$Csv     = 'C:\Users\Filip\Git\Crimson-Desert-Vega-Compat\docs\vega-faults.csv'
)

# Collapse repeated OpIsHelperInvocationEXT (opcode 5381) reads to one hoisted
# instruction, while leaving every other instruction of the shader untouched.
$code = @'
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;

public static class IsHelperCollapse
{
    const int OP_ISHELPER = 5381;
    static int Make(int wc, int op) { return (wc << 16) | op; }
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
            for (int k = 0; k < instrs.Count; k++)
            {
                int[] ins = instrs[k];
                int op = ins[0] & 0xFFFF;
                if (op == 15 && ins.Length >= 3 && (ins[1] == 4 || ins[1] == 5) && entryId < 0) entryId = ins[2];
                if (op == 54 && ins.Length >= 5 && entryId > 0 && ins[2] == entryId) mainIdx = k;
                if (op == 56 && mainIdx >= 0 && k > mainIdx && mainEnd < 0) mainEnd = k;
            }
            if (mainIdx < 0 || mainEnd < 0) { report.AppendLine(hash + ": main not found"); continue; }

            var helperIds = new HashSet<int>();
            int firstType = -1, firstId = -1;
            for (int k = mainIdx + 1; k < mainEnd; k++)
            {
                int[] ins = instrs[k];
                if ((ins[0] & 0xFFFF) == OP_ISHELPER && ins.Length >= 3)
                {
                    if (firstId < 0) { firstType = ins[1]; firstId = ins[2]; }
                    helperIds.Add(ins[2]);
                }
            }
            if (helperIds.Count < 2) { report.AppendLine(hash + ": only " + helperIds.Count + " call(s)"); continue; }

            var res = new List<int>();
            res.Add(w[0]); res.Add(w[1]); res.Add(w[2]); res.Add(w[3]); res.Add(w[4]);
            for (int k = 0; k < mainIdx; k++) Emit(res, instrs[k]);
            Emit(res, instrs[mainIdx]); // OpFunction

            bool inserted = false;
            for (int k = mainIdx + 1; k < mainEnd; k++)
            {
                int[] ins = instrs[k];
                int op = ins[0] & 0xFFFF;
                if (op == OP_ISHELPER) continue;
                int[] copy = new int[ins.Length];
                Array.Copy(ins, copy, ins.Length);
                for (int j = 1; j < copy.Length; j++)
                    if (helperIds.Contains(copy[j])) copy[j] = firstId;
                Emit(res, copy);
                if (!inserted && op == 248)
                {
                    res.Add(Make(3, OP_ISHELPER)); res.Add(firstType); res.Add(firstId);
                    inserted = true;
                }
            }
            if (!inserted) { report.AppendLine(hash + ": no label in main"); continue; }
            Emit(res, instrs[mainEnd]);
            for (int k = mainEnd + 1; k < instrs.Count; k++) Emit(res, instrs[k]);

            byte[] outBytes = new byte[res.Count * 4];
            Buffer.BlockCopy(res.ToArray(), 0, outBytes, 0, outBytes.Length);
            File.WriteAllBytes(Path.Combine(outDir, hash + ".spv"), outBytes);
            report.AppendLine(hash + ": " + helperIds.Count + " -> 1 call, " + res.Count + " words");
        }
        return report.ToString();
    }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
$hashes = Import-Csv -LiteralPath $Csv | ForEach-Object { $_.Hash }
Write-Output ([IsHelperCollapse]::Build($DumpDir, $OutDir, $hashes))
