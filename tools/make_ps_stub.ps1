param(
    [string]$SpirvToolsDll = 'E:\Games\Crimson Desert\bin64\spirv-tools-shared.dll',
    [string]$OutDir        = 'E:\Games\Crimson Desert\bin64\shader-substitute',
    [string]$Hash          = 'e6a23b2bbe250201'
)

# Minimal fragment shader: four vec4 outputs, all zeroed.
$code = @'
using System; using System.Runtime.InteropServices; using System.IO;
public static class PsStub {
 [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate IntPtr CC(int e);
 [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate int T2B(IntPtr c, IntPtr t, UIntPtr l, out IntPtr b, out IntPtr d);
 [DllImport("kernel32.dll",CharSet=CharSet.Ansi)] static extern IntPtr LoadLibrary(string p);
 [DllImport("kernel32.dll",CharSet=CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr h,string n);
 public static string Go(string dll,string dir,string hash){
  IntPtr h=LoadLibrary(dll);
  CC cc=(CC)Marshal.GetDelegateForFunctionPointer(GetProcAddress(h,"spvContextCreate"),typeof(CC));
  T2B t2b=(T2B)Marshal.GetDelegateForFunctionPointer(GetProcAddress(h,"spvTextToBinary"),typeof(T2B));
  IntPtr ctx=cc(0);
  string a =
   "OpCapability Shader\n"+
   "OpMemoryModel Logical GLSL450\n"+
   "OpEntryPoint Fragment %main \"main\" %o0 %o1 %o2 %o3\n"+
   "OpExecutionMode %main OriginUpperLeft\n"+
   "OpDecorate %o0 Location 0\n"+
   "OpDecorate %o1 Location 1\n"+
   "OpDecorate %o2 Location 2\n"+
   "OpDecorate %o3 Location 3\n"+
   "%void = OpTypeVoid\n"+
   "%float = OpTypeFloat 32\n"+
   "%v4f = OpTypeVector %float 4\n"+
   "%ptr = OpTypePointer Output %v4f\n"+
   "%o0 = OpVariable %ptr Output\n"+
   "%o1 = OpVariable %ptr Output\n"+
   "%o2 = OpVariable %ptr Output\n"+
   "%o3 = OpVariable %ptr Output\n"+
   "%z = OpConstantNull %v4f\n"+
   "%fn = OpTypeFunction %void\n"+
   "%main = OpFunction %void None %fn\n"+
   "%bb = OpLabel\n"+
   "OpStore %o0 %z\n"+
   "OpStore %o1 %z\n"+
   "OpStore %o2 %z\n"+
   "OpStore %o3 %z\n"+
   "OpReturn\n"+
   "OpFunctionEnd\n";
  IntPtr t=Marshal.StringToHGlobalAnsi(a); IntPtr b,d;
  int r=t2b(ctx,t,(UIntPtr)a.Length,out b,out d); Marshal.FreeHGlobal(t);
  if(r!=0||b==IntPtr.Zero) return "assemble failed "+r;
  IntPtr code=Marshal.ReadIntPtr(b,0); int words=(int)Marshal.ReadIntPtr(b,8);
  byte[] bytes=new byte[words*4]; Marshal.Copy(code,bytes,0,bytes.Length);
  Directory.CreateDirectory(dir);
  string p=Path.Combine(dir,hash+".spv"); File.WriteAllBytes(p,bytes);
  return "wrote "+p+" ("+bytes.Length+" bytes)";
 }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
Write-Output ([PsStub]::Go($SpirvToolsDll, $OutDir, $Hash))
