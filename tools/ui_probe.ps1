param(
    [int]$WaitMaxSec = 1500,
    [string]$OutDir    = (Join-Path $PSScriptRoot '..\captures\2026-12-06-run10')
)

# Probe an invisible front-end: is the UI there but not drawn?
#
# In the steady state the game owns one responsive window, presents ~66 fps and
# the frame is bit-identical black across minutes and launches; input is
# delivered yet nothing changes. That is either (a) a front-end whose widgets
# exist but do not draw, or (b) a bare frame loop with no UI.
#
# If (a), the widgets still hit-test, so a blind click on "start singleplay"
# starts the game - and the oracle is not pixels: a new game writes into
# %LOCALAPPDATA%\Pearl Abyss\CD\save\<account> and the shim's draw profile
# changes. If (b), nothing moves.
#
# Two pixel-free detectors run first: a hover over an interactive widget usually
# swaps the cursor, which GetCursorInfo reads even when hidden; and the debug
# console, if a key opens it, is engine text - and engine text renders here.
#
# Every launch takes ~8-10 minutes to reach steady state, so everything happens
# in one run with one line logged per probe.

$ErrorActionPreference = 'Stop'
$exe      = 'E:\Games\Crimson Desert\bin64\CrimsonDesert.exe'
$shim     = 'E:\Games\Crimson Desert\bin64\dx12bridge.d3d12.log'
$saveRoot = 'C:\Users\Filip\AppData\Local\Pearl Abyss\CD\save'
$logDir   = 'C:\Users\Filip\AppData\Local\Pearl Abyss\log'
$blackMd5 = '53C581910531C6CE8D7B885E456F0891'   # the steady black frame, all runs

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$transcript = Join-Path $OutDir 'sweep.txt'
function Say([string]$s) {
    $line = ('{0} {1}' -f (Get-Date -Format 'HH:mm:ss'), $s)
    Write-Host $line
    Add-Content -LiteralPath $transcript -Value $line
}

if (-not ('UiProbe' -as [type])) {
    Add-Type -Path 'C:\Users\Filip\AppData\Local\Temp\opencode\wincap2.dll'
    Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class UiProbe {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct CURSORINFO { public int cbSize; public int flags; public IntPtr hCursor; public int x, y; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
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
  [DllImport("user32.dll")] public static extern bool GetCursorInfo(ref CURSORINFO ci);
  [DllImport("user32.dll")] public static extern IntPtr LoadCursorW(IntPtr inst, IntPtr name);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();

  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct HARDWAREINPUT { public uint uMsg; public ushort wParamL, wParamH; }
  [StructLayout(LayoutKind.Explicit)] public struct INPUTUNION {
    [FieldOffset(0)] public MOUSEINPUT mi;
    [FieldOffset(0)] public KEYBDINPUT ki;
    [FieldOffset(0)] public HARDWAREINPUT hi;
  }
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public INPUTUNION u; }

  public static IntPtr MainWindow(uint pid) {
    IntPtr best = IntPtr.Zero; long area = 0;
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p != pid || !IsWindowVisible(h)) return true;
      RECT r; if (!GetWindowRect(h, out r)) return true;
      long a = (long)(r.Right - r.Left) * (r.Bottom - r.Top);
      if (a > area) { area = a; best = h; }
      return true;
    }, IntPtr.Zero);
    return best;
  }
  public static string Describe(IntPtr h) {
    var cn = new StringBuilder(64); GetClassNameW(h, cn, 64);
    var tx = new StringBuilder(256); GetWindowTextW(h, tx, 256);
    RECT r; GetWindowRect(h, out r);
    return "class='" + cn + "' text='" + tx + "' rect=" + r.Left + "," + r.Top + ".." + r.Right + "," + r.Bottom;
  }
  public static bool Rect(IntPtr h, out int l, out int t, out int r, out int b) {
    RECT x; bool ok = GetWindowRect(h, out x);
    l = x.Left; t = x.Top; r = x.Right; b = x.Bottom; return ok;
  }
  public static string Focus(IntPtr h) {
    uint d; uint gameT = GetWindowThreadProcessId(h, out d); uint cur = GetCurrentThreadId();
    AttachThreadInput(cur, gameT, true);
    SwitchToThisWindow(h, true);
    SetFocus(h); SetActiveWindow(h); SetForegroundWindow(h);
    AttachThreadInput(cur, gameT, false);
    return "gameThread=" + gameT + " focus=0x" + GetFocus().ToString("X") +
           " fg=0x" + GetForegroundWindow().ToString("X");
  }
  public static void Key(IntPtr h, int vk, int holdMs) {
    uint scan = MapVirtualKeyW((uint)vk, 0);
    SendMessageW(h, 0x0006, (IntPtr)2, IntPtr.Zero);
    SendMessageW(h, 0x0007, IntPtr.Zero, IntPtr.Zero);
    var down = new INPUT(); down.type = 1; down.u.ki.wVk = (ushort)vk; down.u.ki.wScan = (ushort)scan; down.u.ki.dwFlags = 0x0008;
    var up   = new INPUT(); up.type   = 1; up.u.ki.wVk   = (ushort)vk; up.u.ki.wScan   = (ushort)scan; up.u.ki.dwFlags = 0x000A;
    SendInput(1, new INPUT[] { down }, Marshal.SizeOf(typeof(INPUT)));
    System.Threading.Thread.Sleep(holdMs);
    SendInput(1, new INPUT[] { up }, Marshal.SizeOf(typeof(INPUT)));
    System.Threading.Thread.Sleep(60);
  }
  public static void Move(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(60); }
  public static void Click(int x, int y) {
    int w = 2560, hgt = 1440;
    var a = new INPUT(); a.type = 0; a.u.mi.dx = (int)(x * 65535L / (w - 1)); a.u.mi.dy = (int)(y * 65535L / (hgt - 1)); a.u.mi.dwFlags = 0x0001 | 0x8000;
    var b = new INPUT(); b.type = 0; b.u.mi.dwFlags = 0x0002;
    var c = new INPUT(); c.type = 0; c.u.mi.dwFlags = 0x0004;
    SetCursorPos(x, y); System.Threading.Thread.Sleep(70);
    SendInput(1, new INPUT[] { a }, Marshal.SizeOf(typeof(INPUT)));
    System.Threading.Thread.Sleep(40);
    SendInput(1, new INPUT[] { b }, Marshal.SizeOf(typeof(INPUT)));
    System.Threading.Thread.Sleep(60);
    SendInput(1, new INPUT[] { c }, Marshal.SizeOf(typeof(INPUT)));
  }
  public static string Cursor() {
    var ci = new CURSORINFO(); ci.cbSize = Marshal.SizeOf(typeof(CURSORINFO));
    if (!GetCursorInfo(ref ci)) return "hcur=?";
    return "hcur=0x" + ci.hCursor.ToString("X") + " flags=" + ci.flags;
  }
}
'@
}

function ShimFrames {
    $n = 0; $last = ''
    try {
        $fs = [System.IO.File]::Open($shim, 'Open', 'Read', 'ReadWrite')
        $sr = New-Object System.IO.StreamReader($fs); $txt = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
    } catch { return @{ n = -1; last = 'unreadable' } }
    foreach ($l in ($txt -split "`r?`n")) { if ($l.Contains('drawcount[window] per frame')) { $n++; $last = $l.Trim() } }
    return @{ n = $n; last = $last }
}
function SaveCount { (Get-ChildItem $saveRoot -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count }
function LogState {
    $f = Get-ChildItem $logDir -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $f) { return 'log=none' }
    return ("log={0} size={1}" -f $f.Name, $f.Length)
}
function HashShot([IntPtr]$h, [string]$tag) {
    $p = Join-Path $OutDir ("frame_{0}.png" -f $tag)
    try { [WinCap2]::Cap($h, $p, 0.0) | Out-Null } catch { return 'hash=err' }
    if (-not (Test-Path $p)) { return 'hash=none' }
    $h2 = (Get-FileHash -LiteralPath $p -Algorithm MD5).Hash
    $same = if ($h2 -eq $blackMd5) { 'BLACK' } else { 'CHANGED' }
    Remove-Item -LiteralPath $p -ErrorAction SilentlyContinue
    return ("hash={0} {1}" -f $h2.Substring(0,8), $same)
}

# ---------------------------------------------------------------- launch
Say "=== UI PROBE run ==="
$existing = Get-Process CrimsonDesert -ErrorAction SilentlyContinue
if ($existing) { throw "CrimsonDesert already running (pid $($existing.Id)) - refusing to start a second copy" }
Say "launching $exe"
$p = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -PassThru
Say "pid=$($p.Id)"

# ---------------------------------------------------------------- wait for steady state
$t0 = Get-Date
$hwnd = [IntPtr]::Zero
$ready = $false
$lastSize = ''
while (((Get-Date) - $t0).TotalSeconds -lt $WaitMaxSec) {
    Start-Sleep -Seconds 5
    $p.Refresh()
    if ($p.HasExited) { Say "PROCESS EXITED at t=$([int]((Get-Date)-$t0).TotalSeconds)s code=$($p.ExitCode)"; break }
    $h = [UiProbe]::MainWindow([uint32]$p.Id)
    if ($h -eq [IntPtr]::Zero) { continue }
    $hwnd = $h
    $l=0;$t=0;$r=0;$b=0; [UiProbe]::Rect($h,[ref]$l,[ref]$t,[ref]$r,[ref]$b) | Out-Null
    $size = "$($r-$l)x$($b-$t)"
    $fr = ShimFrames
    $el = [int]((Get-Date) - $t0).TotalSeconds
    if ($size -ne $lastSize -or ($el % 60) -lt 6) {
        Say ("t=${el}s size=$size resp=$($p.Responding) frames=$($fr.n) saves=$(SaveCount) $([UiProbe]::Describe($h))")
        $lastSize = $size
    }
    # steady state = big window, responsive, and the per-frame profile is ticking
    if ($size -eq '2560x1440' -and $p.Responding -and $fr.n -gt 2) { $ready = $true; break }
}
if (-not $ready) { Say "did not reach steady state within ${WaitMaxSec}s"; }

# Dismiss the GPU/driver dialog if it is up (previous runs needed this). The
# helper is a long-running watcher by default (-Minutes 60), so call it for a
# few seconds only, with its own log, and never let it outlive this probe.
try {
    & (Join-Path $PSScriptRoot 'dismiss_dialogs.ps1') `
        -Minutes 0.1 -Interval 1 -Log (Join-Path $OutDir 'dialogs.txt') 2>&1 |
        ForEach-Object { Say "dialog: $_" }
} catch { Say "dialog helper failed: $_" }

$p.Refresh()
if (-not $p.HasExited) {
    Say ("steady: " + [UiProbe]::Focus($hwnd))
    Say ("cursor before sweep: " + [UiProbe]::Cursor())
    $saves0 = SaveCount
    $fr0 = ShimFrames
    Say ("baseline saves=$saves0 frames=$($fr0.n) $($fr0.last)")
    Say ("baseline shot: " + (HashShot $hwnd 'baseline'))

    # ------------------------------------------------------------ console keys
    # The engine registers PearlAbyssEngine.ShowDebugConsole/HideDebugConsole and
    # this is an alpha ("cd_alpha") build, so a dev console is plausible. Engine
    # text is known to render, so a console opening is a visible CHANGED.
    $keys = @(
        @(0xC0,'grave'), @(0xC0,'grave again'),
        @(0x70,'F1'), @(0x71,'F2'), @(0x72,'F3'), @(0x73,'F4'),
        @(0x74,'F5'), @(0x76,'F7'), @(0x7B,'F12'),
        @(0x2D,'Insert'), @(0x2E,'Delete'), @(0x24,'Home'), @(0x0D,'Enter'), @(0x1B,'Esc')
    )
    foreach ($k in $keys) {
        [UiProbe]::Key($hwnd, [int]$k[0], 90)
        Start-Sleep -Milliseconds 500
        $shot = HashShot $hwnd 'key'
        $fr = ShimFrames
        Say ("key $($k[1]) -> $shot frames=$($fr.n) saves=$(SaveCount)")
        if ($shot -match 'CHANGED') { Say "*** SCREEN CHANGED after $($k[1]) - console or UI responded ***" }
    }

    # ------------------------------------------------------------ hover sweep
    # A widget that does not draw still hit-tests, and most engines swap the
    # cursor for it. GetCursorInfo reports the handle even when hidden.
    $l=0;$t=0;$r=0;$b=0; [UiProbe]::Rect($hwnd,[ref]$l,[ref]$t,[ref]$r,[ref]$b) | Out-Null
    $baseCur = [UiProbe]::Cursor()
    $hits = @()
    for ($gy = 1; $gy -le 9; $gy++) {
        for ($gx = 0; $gx -le 12; $gx++) {
            $x = $l + [int](($r-$l) * ($gx/12.0))
            $y = $t + [int](($b-$t) * ($gy/10.0))
            [UiProbe]::Move($x, $y)
            $c = [UiProbe]::Cursor()
            if ($c -ne $baseCur) {
                $hits += "$x,$y $c"
                Say ("hover change at $x,$y -> $c")
            }
            if ($p.HasExited) { break }
        }
        if ($p.HasExited) { break }
    }
    Say "hover sweep done: $($hits.Count) cursor changes (base $baseCur)"

    # ------------------------------------------------------------ blind clicks
    # Left column, centre and lower centre are where a title/launcher menu lives.
    $targets = @()
    foreach ($hy in 0.30,0.40,0.50,0.60,0.70) { foreach ($hx in 0.12,0.18,0.25,0.50,0.75,0.88) { $targets += ,@($hx,$hy) } }
    $seenSaves = $saves0
    $i = 0
    foreach ($tg in $targets) {
        if ($p.HasExited) { break }
        $x = $l + [int](($r-$l) * $tg[0]); $y = $t + [int](($b-$t) * $tg[1])
        [UiProbe]::Click($x, $y)
        Start-Sleep -Milliseconds 1200
        $sc = SaveCount; $fr = ShimFrames; $ls = LogState
        $i++
        $mark = ''
        if ($sc -ne $seenSaves) { $mark = ' *** SAVE DIR CHANGED ***'; $seenSaves = $sc }
        Say ("click #$i at $x,$y saves=$sc frames=$($fr.n) $ls$mark")
        if ($mark) {
            Say ("shot after save change: " + (HashShot $hwnd "saved$i"))
        }
    }

    # ------------------------------------------------------------ final
    Start-Sleep -Seconds 8
    $p.Refresh()
    $fr = ShimFrames
    Say ("final: resp=$($p.Responding) cpu=$([math]::Round($p.CPU,0)) saves=$(SaveCount) frames=$($fr.n) $($fr.last)")
    Say ("final shot: " + (HashShot $hwnd 'final'))
    Say ("final cursor: " + [UiProbe]::Cursor())
}
Say "=== done; log: $transcript ==="
