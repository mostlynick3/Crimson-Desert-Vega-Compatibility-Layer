# input_probe.ps1 - prove whether the game is interactive.
#
# A frozen draw profile is either a stuck loop or a game that is alive but not
# being driven. This sends real movement input and compares the presented
# pixels and the game's draw counts (drawcount[window] in the shim log): if
# either moves the engine is interactive; if neither moves across several
# different inputs, the loop is internal.
#
# Usage: powershell -File input_probe.ps1 [-Pid 1234] [-OutDir <dir>]

param(
  [int]$Pid_ = 0,
  [string]$OutDir = (Join-Path $PSScriptRoot '..\captures\2026-12-06-run5')
)

Add-Type -Path 'C:\Users\Filip\AppData\Local\Temp\opencode\wincap2.dll'
Add-Type @'
using System;
using System.Runtime.InteropServices;
public class Inp {
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr h);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern IntPtr GetFocus();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool SetActiveWindow(IntPtr h);

  public static void ForceForeground(IntPtr h) {
    uint dummy;
    uint fg = GetWindowThreadProcessId(GetForegroundWindow(), out dummy);
    uint cur = GetCurrentThreadId();
    AttachThreadInput(cur, fg, true);
    SetForegroundWindow(h);
    SetActiveWindow(h);
    SetFocus(h);
    AttachThreadInput(cur, fg, false);
  }
  public static string FocusState(IntPtr h) {
    return "fg=0x" + GetForegroundWindow().ToInt64().ToString("X") + " focus=0x" + GetFocus().ToInt64().ToString("X");
  }
  public static void Key(byte vk, byte scan, int holdMs) {
    keybd_event(vk, scan, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(holdMs);
    keybd_event(vk, scan, 2, UIntPtr.Zero);
  }
  public static void MouseMove(int totalDx, int totalDy, int steps) {
    for (int i = 0; i < steps; i++) {
      mouse_event(0x0001, totalDx / steps, totalDy / steps, 0, UIntPtr.Zero);
      System.Threading.Thread.Sleep(16);
    }
  }
}
'@

function Get-ShimTail {
  $l = 'E:\Games\Crimson Desert\bin64\dx12bridge.d3d12.log'
  if (-not (Test-Path $l)) { return '(no log)' }
  $last = Get-Content $l -Tail 40 | Where-Object { $_ -match 'drawcount\[window\] (frames|per frame)' }
  return ($last | ForEach-Object { $_ -replace '^\[\d+\]\[\d+\]\s*','' }) -join ' || '
}

$p = if ($Pid_ -ne 0) { Get-Process -Id $Pid_ -ErrorAction SilentlyContinue } else { Get-Process CrimsonDesert -ErrorAction SilentlyContinue | Select-Object -First 1 }
if (-not $p) { 'game not running'; exit 1 }
$hwnd = $p.MainWindowHandle
"pid=$($p.Id) hwnd=0x$($hwnd.ToInt64().ToString('X')) responding=$($p.Responding)"

[Inp]::ForceForeground($hwnd)
Start-Sleep -Milliseconds 500
"focus: $([Inp]::FocusState($hwnd))"

$before = Join-Path $OutDir 'input_before.png'
$r0 = [WinCap2]::Cap($hwnd, $before, 0.0)
"before: $r0"
$d0 = Get-ShimTail
"drawcount before: $d0"

$steps = @(
  @{ name = 'W held 2s (forward)';    act = { [Inp]::Key(0x57, 0x11, 2000) } },
  @{ name = 'mouse right 400px';      act = { [Inp]::MouseMove(400, 0, 25) } },
  @{ name = 'S held 2s (back)';       act = { [Inp]::Key(0x53, 0x1F, 2000) } },
  @{ name = 'mouse down 400px';       act = { [Inp]::MouseMove(0, 400, 25) } },
  @{ name = 'Space held 2s';          act = { [Inp]::Key(0x20, 0x39, 2000) } },
  @{ name = 'Enter';                  act = { [Inp]::Key(0x0D, 0x1C, 100) } }
)

foreach ($s in $steps) {
  & $s.act
  Start-Sleep -Milliseconds 900
  $shot = Join-Path $OutDir ("input_" + ($s.name -replace '[^A-Za-z0-9]+','_') + ".png")
  $r = [WinCap2]::Cap($hwnd, $shot, 0.0)
  $d = Get-ShimTail
  "AFTER [$($s.name)] : $r"
  "   drawcount: $d"
}

$after = Join-Path $OutDir 'input_after.png'
"`n=== pixel diff before vs after ==="
Add-Type -AssemblyName System.Drawing
$a = [System.Drawing.Bitmap]::FromFile($before)
$b = [System.Drawing.Bitmap]::FromFile($after)
if ($a.Width -ne $b.Width -or $a.Height -ne $b.Height) {
  "size differs: $($a.Width)x$($a.Height) vs $($b.Width)x$($b.Height)"
} else {
  $diff = 0; $maxd = 0
  for ($y = 0; $y -lt $a.Height; $y += 3) {
    for ($x = 0; $x -lt $a.Width; $x += 3) {
      $ca = $a.GetPixel($x, $y); $cb = $b.GetPixel($x, $y)
      $dd = [math]::Abs($ca.R - $cb.R) + [math]::Abs($ca.G - $cb.G) + [math]::Abs($ca.B - $cb.B)
      if ($dd -gt 6) { $diff++ }
      if ($dd -gt $maxd) { $maxd = $dd }
    }
  }
  "sampled pixels differing by >6: $diff (of $([math]::Floor($a.Width/3)*[math]::Floor($a.Height/3))), max channel-sum delta=$maxd"
}
$a.Dispose(); $b.Dispose()
