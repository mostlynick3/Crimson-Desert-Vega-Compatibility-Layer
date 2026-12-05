param([string]$Exe='C:\Users\Filip\Git\Crimson-Desert-Vega-Compat\backups\CrimsonDesert.exe.original')
$code = @'
using System; using System.IO; using System.Text; using System.Collections.Generic;
public static class CallFinder {
  static byte[] b;
  static ushort U16(int o){ return BitConverter.ToUInt16(b,o); }
  static uint U32(int o){ return BitConverter.ToUInt32(b,o); }
  static ulong U64(int o){ return BitConverter.ToUInt64(b,o); }
  static int Map(int r,int nsec,int sec){
    for(int i=0;i<nsec;i++){ int s=sec+i*40; uint vs=U32(s+8), vr=U32(s+12), raw=U32(s+20);
      if(r>=vr && r<vr+vs) return (int)(raw+(r-vr)); }
    return -1;
  }
  public static string Go(string path){
    b=File.ReadAllBytes(path);
    var sb=new StringBuilder();
    int pe=(int)U32(0x3C), nsec=U16(pe+6), so=U16(pe+20), opt=pe+24, sec=opt+so;
    ulong ib=U64(opt+24);
    int imp=Map((int)U32(opt+120),nsec,sec);
    var iat=new Dictionary<string,ulong>();
    int p=imp;
    while(p>0 && U32(p)!=0 && U32(p+16)!=0){
      int no=Map((int)U32(p+12),nsec,sec); string dll="";
      if(no>0){ int j=no; while(b[j]!=0){dll+=(char)b[j];j++;} }
      if(dll.Contains("user32")){
        int oft=Map((int)U32(p),nsec,sec), ft=Map((int)U32(p+16),nsec,sec), idx=0;
        while(oft>0 && U64(oft+idx*8)!=0){
          ulong v=U64(oft+idx*8);
          if((v & 0x8000000000000000UL)==0){
            int nno=Map((int)(v & 0xFFFFFFFF),nsec,sec);
            if(nno>0){ string nm=""; int k=nno+2; while(k<b.Length && b[k]!=0){nm+=(char)b[k];k++;}
              if(nm=="MessageBoxW"||nm=="MessageBoxA"||nm=="MessageBoxTimeoutW"||nm=="MessageBoxTimeoutA")
                iat[nm]=ib+U32(p+16)+(ulong)idx*8;
            }
          }
          idx++;
        }
      }
      p+=20;
    }
    foreach(var kv in iat) sb.AppendLine(kv.Key+" IAT VA=0x"+kv.Value.ToString("X"));
    foreach(var kv in iat){
      int count=0;
      for(int i=0;i<nsec;i++){
        int s=sec+i*40; uint fl=U32(s+36);
        if((fl & 0x20000000)==0) continue;
        uint vr=U32(s+12), raw=U32(s+20), rs=U32(s+16);
        int start=(int)raw, end=(int)(raw+rs);
        for(int o=start;o<end-6;o++){
          if(b[o]==0xFF && b[o+1]==0x15){
            int rel=(int)U32(o+2);
            ulong instr=ib+vr+(ulong)(o-start);
            ulong tgt=(ulong)((long)instr+6+rel);
            if(tgt==kv.Value){
              count++;
              sb.AppendLine(kv.Key+" call@ VA=0x"+instr.ToString("X")+" fileOff=0x"+o.ToString("X")+
                " bytes="+b[o].ToString("X2")+b[o+1].ToString("X2")+b[o+2].ToString("X2")+b[o+3].ToString("X2")+b[o+4].ToString("X2")+b[o+5].ToString("X2"));
            }
          }
        }
      }
      sb.AppendLine(kv.Key+" total call sites: "+count);
    }
    return sb.ToString();
  }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
Write-Output ([CallFinder]::Go($Exe))
