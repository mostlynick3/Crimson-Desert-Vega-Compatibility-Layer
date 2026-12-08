param(
    [string]$ProcessName = 'CrimsonDesert',
    [string]$OutDir      = '',
    [int]$Count          = 1,
    [int]$IntervalSeconds = 5,
    [double]$SaveNonBlackFraction = 0.002
)

# Capture a game window that GDI CopyFromScreen cannot see.
#
# Crimson Desert presents through a flip-model swapchain, so BitBlt/CopyFromScreen
# return the desktop instead of the game; PrintWindow with PW_RENDERFULLCONTENT (2)
# does read the presented surface. Frames are all-black while compiling and real
# as soon as anything is presented, so non-black fraction is a progress signal.
#
# Usage:
#   powershell -File tools\capture_window.ps1
#   powershell -File tools\capture_window.ps1 -Count 20 -IntervalSeconds 30 -OutDir captures\watch
#
# Each capture prints t=...s WxH mean=... nonblack=... saved=...; a frame is saved
# only when its non-black fraction reaches -SaveNonBlackFraction (default 0.2%).

$ErrorActionPreference = 'Stop'

if (-not $OutDir) {
    $OutDir = Join-Path (Split-Path -Parent $PSScriptRoot) ("captures\{0}-window" -f (Get-Date -Format 'yyyy-MM-dd-HHmm'))
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Add-Type -ReferencedAssemblies 'System.Drawing.dll' -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public class WindowCapture {
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT r);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

    public static string Capture(IntPtr hwnd, string path, double saveFrac) {
        RECT r;
        if (!GetWindowRect(hwnd, out r)) return "GetWindowRect failed";
        int w = r.Right - r.Left, h = r.Bottom - r.Top;
        if (w <= 0 || h <= 0) return "bad window size";
        using (var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb))
        using (var g = Graphics.FromImage(bmp)) {
            IntPtr hdc = g.GetHdc();
            bool ok = PrintWindow(hwnd, hdc, 2);
            g.ReleaseHdc(hdc);
            var data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            int stride = data.Stride, bytes = stride * h;
            byte[] buf = new byte[bytes];
            Marshal.Copy(data.Scan0, buf, 0, bytes);
            bmp.UnlockBits(data);
            long sum = 0, nonBlack = 0, sampled = 0;
            for (int y = 0; y < h; y += 3) {
                int row = y * stride;
                for (int x = 0; x < w; x += 3) {
                    int i = row + x * 4;
                    int lum = (buf[i + 2] * 30 + buf[i + 1] * 59 + buf[i] * 11) / 100;
                    sum += lum; sampled++;
                    if (lum > 8) nonBlack++;
                }
            }
            double mean = sampled > 0 ? (double)sum / sampled : 0;
            double frac = sampled > 0 ? (double)nonBlack / sampled : 0;
            bool saved = false;
            if (frac >= saveFrac) { bmp.Save(path, ImageFormat.Png); saved = true; }
            return string.Format("ok={0} {1}x{2} mean={3:F1} nonblack={4:P2} saved={5} path={6}",
                ok, w, h, mean, frac, saved, saved ? path : "");
        }
    }
}
'@

$start = Get-Date
for ($n = 0; $n -lt $Count; $n++) {
    $p = Get-Process $ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { "process '$ProcessName' not running"; break }
    $p.Refresh()
    $el = [int]((Get-Date) - $start).TotalSeconds
    $path = Join-Path $OutDir ("frame_{0:D5}.png" -f $el)
    $line = [WindowCapture]::Capture($p.MainWindowHandle, $path, $SaveNonBlackFraction)
    "t=${el}s $line"
    if ($n -lt $Count - 1) { Start-Sleep -Seconds $IntervalSeconds }
}
