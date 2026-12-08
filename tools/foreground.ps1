param([int]$ProcessId = 0)

# Report the desktop foreground window and, for -ProcessId, that process's
# top-level windows with class/style - a fullscreen game that is not focused is
# the usual way a game "keeps running but stops updating".

Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class FgProbe {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowLongW(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
  public static string Describe(IntPtr h) {
    if (h == IntPtr.Zero) return "hwnd=0";
    uint p; GetWindowThreadProcessId(h, out p);
    var c = new StringBuilder(96); GetClassNameW(h, c, 96);
    var t = new StringBuilder(160); GetWindowTextW(h, t, 160);
    return "hwnd=0x" + h.ToString("X") + " pid=" + p + " class='" + c + "' text='" + t + "'" +
           " style=0x" + GetWindowLongW(h, -16).ToString("X8") +
           " ex=0x" + GetWindowLongW(h, -20).ToString("X8") +
           " visible=" + IsWindowVisible(h) + " iconic=" + IsIconic(h);
  }
  public static List<string> OfPid(uint pid) {
    var res = new List<string>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid) res.Add(Describe(h)); return true; }, IntPtr.Zero);
    return res;
  }
}
'@

$fg = [FgProbe]::GetForegroundWindow()
"foreground: " + [FgProbe]::Describe($fg)
if ($ProcessId -gt 0) {
  "`nwindows of pid ${ProcessId}:"
  [FgProbe]::OfPid([uint32]$ProcessId) | ForEach-Object { "  $_" }
}
