param(
    [string]$SpirvToolsDll = 'E:\Games\Crimson Desert\bin64\spirv-tools-shared.dll',
    [string]$OutDir        = 'E:\Games\Crimson Desert\bin64\shader-substitute',
    [string[]]$Hashes      = @('7200a1374b563eec','81a73d6ac41ead4d','e6a23b2bbe250201','fe7361223c65057b'),
    [ValidateSet('white','magenta','red','green','blue','yellow','cyan','zero')]
    [string]$Fill          = 'white'
)

# Replacement pixel shaders that keep the four vec4<float32> Output variables of
# the modules they replace, but write a constant colour instead of nothing.
#
# make_ps_stub.ps1 / build_vega_stubs_native.ps1 write OpConstantNull (0,0,0,0),
# which is invisible under alpha blending: if the game draws its UI with these
# modules the UI vanishes while the rest of the frame renders. Writing
# (1,1,1,1) instead makes the same draws obvious on screen.
#
# Usage:
#   powershell -File tools\make_ps_stub_fill.ps1 -Fill white
#   powershell -File tools\make_ps_stub_fill.ps1 -Fill magenta -OutDir C:\tmp\test
#
# Restore the original stubs afterwards with tools\make_ps_stub.ps1 or a backup.

$ErrorActionPreference = 'Stop'

# Decimal literals: the assembler in spirv-tools-shared.dll takes C-style floats,
# not raw IEEE-754 bit patterns.
$colours = @{
    white   = @('1', '1', '1', '1')
    magenta = @('1', '0', '1', '1')
    red     = @('1', '0', '0', '1')
    green   = @('0', '1', '0', '1')
    blue    = @('0', '0', '1', '1')
    yellow  = @('1', '1', '0', '1')
    cyan    = @('0', '1', '1', '1')
    zero    = @('0', '0', '0', '0')
}
$c = $colours[$Fill]

# SPIR-V assembly. Entry point is "m" - the name the game's pipelines use.
$asm = @"
OpCapability Shader
OpMemoryModel Logical GLSL450
OpEntryPoint Fragment %m "m" %o0 %o1 %o2 %o3
OpExecutionMode %m OriginUpperLeft
OpDecorate %o0 Location 0
OpDecorate %o1 Location 1
OpDecorate %o2 Location 2
OpDecorate %o3 Location 3
%void = OpTypeVoid
%float = OpTypeFloat 32
%v4f = OpTypeVector %float 4
%ptr = OpTypePointer Output %v4f
%o0 = OpVariable %ptr Output
%o1 = OpVariable %ptr Output
%o2 = OpVariable %ptr Output
%o3 = OpVariable %ptr Output
%c0 = OpConstant %float $($c[0])
%c1 = OpConstant %float $($c[1])
%c2 = OpConstant %float $($c[2])
%c3 = OpConstant %float $($c[3])
%fill = OpConstantComposite %v4f %c0 %c1 %c2 %c3
%fn = OpTypeFunction %void
%m = OpFunction %void None %fn
%bb = OpLabel
OpStore %o0 %fill
OpStore %o1 %fill
OpStore %o2 %fill
OpStore %o3 %fill
OpReturn
OpFunctionEnd
"@

$code = @'
using System;
using System.Runtime.InteropServices;
using System.IO;
public static class FillStub {
 [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate IntPtr CC(int e);
 [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int T2B(IntPtr c, IntPtr t, UIntPtr l, out IntPtr b, out IntPtr d);
 [DllImport("kernel32.dll",CharSet=CharSet.Ansi)] static extern IntPtr LoadLibrary(string p);
 [DllImport("kernel32.dll",CharSet=CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr h,string n);
 public static string Go(string dll,string dir,string[] hashes,string asm){
  IntPtr h=LoadLibrary(dll);
  if(h==IntPtr.Zero) return "LoadLibrary failed: "+dll;
  CC cc=(CC)Marshal.GetDelegateForFunctionPointer(GetProcAddress(h,"spvContextCreate"),typeof(CC));
  T2B t2b=(T2B)Marshal.GetDelegateForFunctionPointer(GetProcAddress(h,"spvTextToBinary"),typeof(T2B));
  IntPtr ctx=cc(0);
  IntPtr t=Marshal.StringToHGlobalAnsi(asm); IntPtr b,d;
  int r=t2b(ctx,t,(UIntPtr)asm.Length,out b,out d); Marshal.FreeHGlobal(t);
  if(r!=0||b==IntPtr.Zero) return "assemble failed "+r;
  IntPtr code=Marshal.ReadIntPtr(b,0); int words=(int)Marshal.ReadIntPtr(b,8);
  byte[] bytes=new byte[words*4]; Marshal.Copy(code,bytes,0,bytes.Length);
  Directory.CreateDirectory(dir);
  var sb=new System.Text.StringBuilder();
  foreach(string hash in hashes){
    string p=Path.Combine(dir,hash+".spv"); File.WriteAllBytes(p,bytes);
    sb.AppendLine(hash+": wrote "+bytes.Length+" bytes");
  }
  return sb.ToString();
 }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
Write-Output ([FillStub]::Go($SpirvToolsDll, $OutDir, $Hashes, $asm))
