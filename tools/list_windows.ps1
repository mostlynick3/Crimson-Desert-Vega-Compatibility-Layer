param(
    [int]$ProcessId = 0
)

# List every window the game owns, including hidden ones and child windows.
#
# A black main window does not prove nothing is drawn: video playback, overlays
# and some UI live in separate HWNDs. This walks top-level and child windows and
# reports class, title, owner, visibility, style bits and rectangle.

$ErrorActionPreference = 'Stop'
Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public class WinEnum {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }

    public static List<string> Rows(uint pid) {
        var rows = new List<string>();
        var tops = new List<IntPtr>();
        EnumWindows((h, l) => { tops.Add(h); return true; }, IntPtr.Zero);
        foreach (var h in tops) {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != pid) continue;
            rows.Add(Describe(h, pid, "top"));
            var kids = new List<IntPtr>();
            EnumChildWindows(h, (c, l) => { kids.Add(c); return true; }, IntPtr.Zero);
            foreach (var c in kids) rows.Add(Describe(c, pid, "  child"));
        }
        return rows;
    }

    static string Describe(IntPtr h, uint pid, string tag) {
        var cls = new StringBuilder(128); GetClassNameW(h, cls, 128);
        var txt = new StringBuilder(256); GetWindowTextW(h, txt, 256);
        RECT r; GetWindowRect(h, out r);
        IntPtr owner = GetWindow(h, 4 /*GW_OWNER*/);
        return string.Format("{0} hwnd=0x{1:X} class={2} vis={3} owner=0x{4:X} rect=({5},{6})-({7},{8}) {9}x{10} title=[{11}]",
            tag, h.ToInt64(), cls, IsWindowVisible(h) ? 1 : 0, owner.ToInt64(),
            r.L, r.T, r.R, r.B, r.R - r.L, r.B - r.T, txt);
    }
}
'@

if ($ProcessId -eq 0) {
    $p = Get-Process CrimsonDesert -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { throw 'CrimsonDesert.exe is not running' }
    $ProcessId = $p.Id
}
"pid=$ProcessId"
[WinEnum]::Rows([uint32]$ProcessId)
