param(
    [string]$DumpDir = 'E:\Games\Crimson Desert\bin64\shader-dump',
    [string]$OutDir  = 'E:\Games\Crimson Desert\bin64\shader-substitute',
    [string]$Csv     = 'C:\Users\Filip\Git\RX-VEGA-CRIMSON-DESERT-FIX\docs\vega-faults.csv'
)

# Collapse high-fanout IsHelperInvocation reads in real shader modules.
# Unlike the no-op stubs, this preserves the entire shader body; only the
# repeated reads of the helper-invocation builtin are replaced by one cached load.
$code = @'
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;

public static class HelperCollapse
{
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

            int helperVar = -1, helperPtr = -1, boolType = -1, privatePtr = -1;
            int entryId = -1, mainIdx = -1, mainEnd = -1;
            for (int k = 0; k < instrs.Count; k++)
            {
                int[] ins = instrs[k];
                int op = ins[0] & 0xFFFF;
                if (op == 71 && ins.Length >= 4 && ins[2] == 11 && ins[3] == 23) helperVar = ins[1];
                if (op == 15 && ins.Length >= 3 && (ins[1] == 4 || ins[1] == 5) && entryId < 0) entryId = ins[2];
                if (op == 54 && ins.Length >= 5 && entryId > 0 && ins[2] == entryId) mainIdx = k;
                if (op == 56 && mainIdx >= 0 && k > mainIdx && mainEnd < 0) mainEnd = k;
            }
            if (helperVar < 0) { report.AppendLine(hash + ": no HelperInvocation variable"); continue; }
            if (mainIdx < 0 || mainEnd < 0) { report.AppendLine(hash + ": main not found"); continue; }

            for (int k = 0; k < instrs.Count; k++)
            {
                int[] ins = instrs[k];
                int op = ins[0] & 0xFFFF;
                if (op == 59 && ins.Length >= 3 && ins[2] == helperVar) helperPtr = ins[1];
            }
            if (helperPtr < 0) { report.AppendLine(hash + ": no pointer type for helper var"); continue; }
            for (int k = 0; k < instrs.Count; k++)
            {
                int[] ins = instrs[k];
                int op = ins[0] & 0xFFFF;
                if (op == 32 && ins.Length >= 4 && ins[1] == helperPtr) boolType = ins[3];
                if (op == 32 && ins.Length >= 4 && ins[2] == 6 && ins[3] == boolType && privatePtr < 0) privatePtr = ins[1];
            }
            if (boolType < 0) { report.AppendLine(hash + ": no bool type"); continue; }

            int loads = 0;
            for (int k = mainIdx + 1; k < mainEnd; k++)
                if ((instrs[k][0] & 0xFFFF) == 61 && instrs[k].Length >= 4 && instrs[k][3] == helperVar) loads++;
            if (loads < 2) { report.AppendLine(hash + ": only " + loads + " load(s), nothing to collapse"); continue; }

            int next = w[3];
            bool newPtr = privatePtr < 0;
            if (newPtr) privatePtr = ++next;
            int varId = ++next, firstId = ++next;

            var res = new List<int>();
            res.Add(w[0]); res.Add(w[1]); res.Add(w[2]); res.Add(0); res.Add(w[4]);

            for (int k = 0; k < mainIdx; k++) Emit(res, instrs[k]);
            if (newPtr) { res.Add(Make(4, 32)); res.Add(6); res.Add(privatePtr); res.Add(boolType); }
            res.Add(Make(4, 59)); res.Add(privatePtr); res.Add(varId); res.Add(6); // private bool

            Emit(res, instrs[mainIdx]); // OpFunction
            bool inserted = false;
            for (int k = mainIdx + 1; k < mainEnd; k++)
            {
                int[] ins = instrs[k];
                int op = ins[0] & 0xFFFF;
                Emit(res, ins);
                if (!inserted && op == 248)
                {
                    res.Add(Make(4, 61)); res.Add(boolType); res.Add(firstId); res.Add(helperVar);
                    res.Add(Make(3, 62)); res.Add(varId); res.Add(firstId);
                    inserted = true;
                }
            }
            // rewrite loads pointing at the helper variable by editing the emitted words
            int loadPos = 0;
            for (int i = 0; i < res.Count - 3; i++)
            {
                if ((res[i] & 0xFFFF) == 61 && (res[i] >> 16) == 4 && res[i + 3] == helperVar)
                {
                    if (loadPos == 0) { loadPos++; continue; } // keep the cached first load
                    res[i + 3] = varId;
                }
            }
            Emit(res, instrs[mainEnd]);
            for (int k = mainEnd + 1; k < instrs.Count; k++) Emit(res, instrs[k]);
            res[3] = next + 1;

            byte[] outBytes = new byte[res.Count * 4];
            Buffer.BlockCopy(res.ToArray(), 0, outBytes, 0, outBytes.Length);
            File.WriteAllBytes(Path.Combine(outDir, hash + ".spv"), outBytes);
            report.AppendLine(hash + ": " + loads + " loads -> cached, " + res.Count + " words, bound=" + res[3]);
        }
        return report.ToString();
    }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
$hashes = Import-Csv -LiteralPath $Csv | ForEach-Object { $_.Hash }
Write-Output ([HelperCollapse]::Build($DumpDir, $OutDir, $hashes))
