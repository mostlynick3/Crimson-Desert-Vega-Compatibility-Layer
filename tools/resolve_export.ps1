param([string]$Dll = 'C:\Windows\System32\win32u.dll', [int]$Rva = 0x1064)
$code = @'
using System; using System.IO; using System.Text;
public static class ExportResolver {
  static int Map(byte[] b,int r,int nsec,int sec){
    for(int i=0;i<nsec;i++){ int s=sec+i*40; int va=BitConverter.ToInt32(b,s+12); int vs=BitConverter.ToInt32(b,s+8); int raw=BitConverter.ToInt32(b,s+20);
      if(r>=va && r<va+vs) return raw+(r-va); }
    return r;
  }
  public static string Go(string path,int rva){
    byte[] b=File.ReadAllBytes(path);
    int pe=BitConverter.ToInt32(b,0x3C); int opt=pe+24; int nsec=BitConverter.ToInt16(b,pe+6); int sec=opt+240;
    int expRva=BitConverter.ToInt32(b,opt+96); int exp=Map(b,expRva,nsec,sec);
    int nnam=BitConverter.ToInt32(b,exp+28); int ftab=BitConverter.ToInt32(b,exp+32); int ntab=BitConverter.ToInt32(b,exp+36); int otab=BitConverter.ToInt32(b,exp+40);
    var sb=new StringBuilder();
    for(int i=0;i<nnam;i++){
      int ord=BitConverter.ToInt16(b,Map(b,otab,nsec,sec)+i*2);
      int f=BitConverter.ToInt32(b,Map(b,ftab,nsec,sec)+ord*4);
      if(Math.Abs(f-rva)>256) continue;
      int nr=BitConverter.ToInt32(b,Map(b,ntab,nsec,sec)+i*4); int no=Map(b,nr,nsec,sec);
      var s=new StringBuilder(); while(no<b.Length && b[no]!=0){ s.Append((char)b[no]); no++; }
      sb.AppendLine(s+" rva=0x"+f.ToString("X"));
    }
    return sb.ToString();
  }
}
'@
Add-Type -TypeDefinition $code -Language CSharp
Write-Output ([ExportResolver]::Go($Dll,$Rva))
