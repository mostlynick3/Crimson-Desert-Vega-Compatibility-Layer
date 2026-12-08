param(
    [int]$HoldMs = 120,
    [int]$SettleSeconds = 4,
    [string]$OutDir = (Join-Path $PSScriptRoot '..\captures\2026-12-06-run8')
)

# Deliver input to Crimson Desert and measure whether the game noticed.
#
# While loading, the foreground is usually a DWM "Ghost" window, so attaching
# to it is useless. This attaches to the game's GUI thread, forces it foreground
# with SwitchToThisWindow (the Alt+Tab path, which ignores the foreground lock),
# sends WM_ACTIVATE/WA_CLICKACTIVE, then uses SendInput (scan-code keys,
# absolute mouse) so DirectInput / Raw Input see it.
#
# Liveness is judged by the shim's per-frame draw profile, the engine log, the
# save directory and process I/O - pixels stay black either way.

$ErrorActionPreference = 'Stop'
$shim = 'E:\Games\Crimson Desert\bin64\dx12bridge.d3d12.log'
$saveRoot = 'C:\Users\Filip\AppData\Local\Pearl Abyss\CD\save'
Add-Type -Path 'C:\Users\Filip\AppData\Local\Temp\opencode\wincap2.dll'
Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class Inp2 {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct IO_COUNTERS {
    public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount,
                 ReadTransferCount, WriteTransferCount, OtherTransferCount;
  }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct HARDWAREINPUT { public uint uMsg; public ushort wParamL, wParamH; }
  [StructLayout(LayoutKind.Explicit)] public struct INPUTUNION {
    [FieldOffset(0)] public MOUSEINPUT mi;
    [FieldOffset(0)] public KEYBDINPUT ki;
    [FieldOffset(0)] public HARDWAREINPUT hi;
  }
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public INPUTUNION u; }

  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SetActiveWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern IntPtr GetFocus();
  [DllImport("user32.dll")] public static extern uint MapVirtualKeyW(uint code, uint type);
  [DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr h, bool altTab);
  [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("kernel32.dll")] public static extern bool GetProcessIoCounters(IntPtr h, out IO_COUNTERS c);

  public static List<long> Windows(uint pid) {
    var res = new List<long>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid && IsWindowVisible(h)) res.Add(h.ToInt64()); return true; }, IntPtr.Zero);
    return res;
  }
  public static string Describe(long h) {
    var cn = new StringBuilder(64); GetClassNameW(new IntPtr(h), cn, 64);
    var tx = new StringBuilder(160); GetWindowTextW(new IntPtr(h), tx, 160);
    RECT r; GetWindowRect(new IntPtr(h), out r);
    return "hwnd=0x" + h.ToString("X") + " class='" + cn + "' text='" + tx + "' rect=" + r.Left + "," + r.Top + ".." + r.Right + "," + r.Bottom;
  }
  public static string FocusGame(IntPtr h) {
    uint dummy;
    uint fgT = GetWindowThreadProcessId(GetForegroundWindow(), out dummy);
    uint gameT = GetWindowThreadProcessId(h, out dummy);
    uint cur = GetCurrentThreadId();
    bool a1 = AttachThreadInput(cur, gameT, true);
    SwitchToThisWindow(h, true);
    IntPtr prev = SetFocus(h);
    IntPtr act = SetActiveWindow(h);
    bool fg = SetForegroundWindow(h);
    AttachThreadInput(cur, gameT, false);
    return "gameThread=" + gameT + " fgThread=" + fgT + " attach=" + a1 +
           " setfg=" + fg + " prevfocus=0x" + prev.ToString("X") + " active=0x" + act.ToString("X") +
           " focusNow=0x" + GetFocus().ToString("X") + " fgNow=0x" + GetForegroundWindow().ToString("X");
  }
  static void KeyDown(int scan, int vk) {
    var i = new INPUT(); i.type = 1;
    i.u.ki.wVk = (ushort)vk; i.u.ki.wScan = (ushort)scan;
    i.u.ki.dwFlags = 0x0008; // KEYEVENTF_SCANCODE
    SendInput(1, new INPUT[] { i }, Marshal.SizeOf(typeof(INPUT)));
  }
  static void KeyUp(int scan, int vk) {
    var i = new INPUT(); i.type = 1;
    i.u.ki.wVk = (ushort)vk; i.u.ki.wScan = (ushort)scan;
    i.u.ki.dwFlags = 0x0008 | 0x0002; // SCANCODE | KEYUP
    SendInput(1, new INPUT[] { i }, Marshal.SizeOf(typeof(INPUT)));
  }
  public static void Key(IntPtr h, int vk, int holdMs) {
    uint scan = MapVirtualKeyW((uint)vk, 0);
    SendMessageW(h, 0x0006, (IntPtr)2, IntPtr.Zero); // WM_ACTIVATE WA_CLICKACTIVE
    SendMessageW(h, 0x0007, IntPtr.Zero, IntPtr.Zero); // WM_SETFOCUS
    KeyDown((int)scan, vk);
    System.Threading.Thread.Sleep(holdMs);
    KeyUp((int)scan, vk);
    System.Threading.Thread.Sleep(60);
  }
  public static void MouseClick(int screenX, int screenY) {
    int w = GetSystemMetrics(0), hgt = GetSystemMetrics(1);
    var inputs = new INPUT[3];
    inputs[0].type = 0; // MOUSE
    inputs[0].u.mi.dx = (int)(screenX * 65535L / (w - 1));
    inputs[0].u.mi.dy = (int)(screenY * 65535L / (hgt - 1));
    inputs[0].u.mi.dwFlags = 0x0001 | 0x8000; // MOVE | ABSOLUTE
    inputs[1].type = 0; inputs[1].u.mi.dwFlags = 0x0002; // LEFTDOWN
    inputs[2].type = 0; inputs[2].u.mi.dwFlags = 0x0004; // LEFTUP
    SetCursorPos(screenX, screenY);
    System.Threading.Thread.Sleep(80);
    SendInput(3, inputs, Marshal.SizeOf(typeof(INPUT)));
  }
  public static string Io(IntPtr h) {
    IO_COUNTERS c;
    if (!GetProcessIoCounters(h, out c)) return "io=unavailable";
    return "readMB=" + (c.ReadTransferCount / 1048576.0).ToString("F1")
         + " readOps=" + c.ReadOperationCount
         + " writeMB=" + (c.WriteTransferCount / 1048576.0).ToString("F1");
  }
}
'@

function ShimProfile {
  try {
    $fs = [System.IO.File]::Open($shim, 'Open', 'Read', 'ReadWrite')
    $sr = New-Object System.IO.StreamReader($fs)
    $txt = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
  } catch { return 'shim=unreadable' }
  $dc = 0; $last = ''
  foreach ($l in ($txt -split "`r?`n")) { if ($l.Contains('drawcount[window] per frame')) { $dc++; $last = $l.Trim() } }
  return "dc=$dc last=[$last]"
}

$p = Get-Process CrimsonDesert -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { throw 'CrimsonDesert.exe is not running' }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Force -Path $OutDir | Out-Null }

$wins = [Inp2]::Windows([uint32]$p.Id)
$hwnd = $p.MainWindowHandle
if ($hwnd -eq [IntPtr]::Zero) { $hwnd = [IntPtr]($wins | Select-Object -First 1) }
"pid=$($p.Id) responding=$($p.Responding) cpu=$([math]::Round($p.CPU,0))"
"foreground before: 0x" + ([Inp2]::GetForegroundWindow()).ToString('X')
foreach ($w in $wins) { "window: " + [Inp2]::Describe($w) }
"main: " + [Inp2]::Describe($hwnd.ToInt64())
"focus: " + [Inp2]::FocusGame($hwnd)
Start-Sleep -Milliseconds 300
"foreground after focus: 0x" + ([Inp2]::GetForegroundWindow()).ToString('X')

$before = ShimProfile
$savesBefore = (Get-ChildItem $saveRoot -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count
"before: $before saves=$savesBefore $([Inp2]::Io($p.Handle))"
[WinCap2]::Cap($hwnd, (Join-Path $OutDir 'inp_before.png'), 0.0005) | Out-Null

# A real click first: this is what gives a game WA_CLICKACTIVE and starts it
# reading devices, and it needs no cooperation from the ghost window.
$r = New-Object Inp2+RECT
[Inp2]::GetWindowRect($hwnd, [ref]$r) | Out-Null
$cx = [int](($r.Left + $r.Right) / 2); $cy = [int](($r.Top + $r.Bottom) / 2)
"click at $cx,$cy"
[Inp2]::MouseClick($cx, $cy)
Start-Sleep -Milliseconds 600

foreach ($vk in 0x0D, 0x1B, 0x20, 0x57, 0x41, 0x53, 0x44, 0x26, 0x28, 0x25, 0x27, 0x09, 0x70) {
  [Inp2]::Key($hwnd, $vk, $HoldMs)
  Start-Sleep -Milliseconds 250
  "sent vk=0x{0:X2}  {1}" -f $vk, (ShimProfile)
}

# Taps are enough for "press any key", but a tutorial that wants you to walk
# needs a sustained hold. Do that with the game re-focused first.
"foreground before holds: 0x" + ([Inp2]::GetForegroundWindow()).ToString('X')
[Inp2]::FocusGame($hwnd) | Out-Null
foreach ($move in @(@(0x57,'W'), @(0x26,'Up'), @(0x53,'S'), @(0x20,'Space'))) {
  [Inp2]::Key($hwnd, [int]$move[0], 3000)
  "held $($move[1]) 3s  $(ShimProfile)"
  Start-Sleep -Milliseconds 400
}

Start-Sleep -Seconds $SettleSeconds
$p.Refresh()
$after = ShimProfile
$savesAfter = (Get-ChildItem $saveRoot -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count
"after: $after saves=$savesAfter $([Inp2]::Io($p.Handle))"
"responding=$($p.Responding) cpu=$([math]::Round($p.CPU,0))"
[WinCap2]::Cap($hwnd, (Join-Path $OutDir 'inp_after.png'), 0.0005) | Out-Null
"wrote inp_before.png / inp_after.png to $OutDir"
