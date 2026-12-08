param(
    [int]$SettleSeconds = 6
)

# Force an app-level activation cycle and measure whether the game wakes up.
# The DWM "Ghost" window during load can leave the game stuck on WM_ACTIVATEAPP
# (black frame, no audio, input ignored), so this drives the message both with a
# real foreground cycle and by posting it directly, then reports draw profile,
# engine log size, I/O and a captured frame.

$ErrorActionPreference = 'Stop'
$shim = 'E:\Games\Crimson Desert\bin64\dx12bridge.d3d12.log'
Add-Type -Path 'C:\Users\Filip\AppData\Local\Temp\opencode\wincap2.dll'
Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class Act2 {
  [StructLayout(LayoutKind.Sequential)] public struct IO_COUNTERS {
    public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount,
                 ReadTransferCount, WriteTransferCount, OtherTransferCount;
  }
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("kernel32.dll")] public static extern bool GetProcessIoCounters(IntPtr h, out IO_COUNTERS c);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);

  public static string ClassOf(IntPtr h) { var sb = new StringBuilder(64); GetClassNameW(h, sb, 64); return sb.ToString(); }
  public static void Activate(IntPtr game) {
    // 1) real cycle: shell becomes foreground, then the game
    IntPtr shell = FindWindow("Progman", null);
    if (shell == IntPtr.Zero) shell = FindWindow("Shell_TrayWnd", null);
    if (shell != IntPtr.Zero) { SetForegroundWindow(shell); System.Threading.Thread.Sleep(500); }
    uint dummy; uint t = GetCurrentThreadId();
    AttachThreadInput(t, GetWindowThreadProcessId(game, out dummy), true);
    SetForegroundWindow(game);
    AttachThreadInput(t, GetWindowThreadProcessId(game, out dummy), false);
    System.Threading.Thread.Sleep(400);
    // 2) direct app-activation messages
    SendMessageW(game, 0x001C, (IntPtr)1, IntPtr.Zero);   // WM_ACTIVATEAPP TRUE
    SendMessageW(game, 0x0086, (IntPtr)1, IntPtr.Zero);   // WM_NCACTIVATE TRUE
    SendMessageW(game, 0x0006, (IntPtr)1, IntPtr.Zero);   // WM_ACTIVATE WA_ACTIVE
    SendMessageW(game, 0x0007, IntPtr.Zero, IntPtr.Zero); // WM_SETFOCUS
    PostMessageW(game, 0x0006, (IntPtr)1, IntPtr.Zero);
    PostMessageW(game, 0x001C, (IntPtr)1, IntPtr.Zero);
  }
  public static string Io(IntPtr h) {
    IO_COUNTERS c;
    if (!GetProcessIoCounters(h, out c)) return "io=unavailable";
    return "readMB=" + (c.ReadTransferCount / 1048576.0).ToString("F1") + " readOps=" + c.ReadOperationCount;
  }
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
}
'@

function ShimProfile {
  $fs = [System.IO.File]::Open($shim, 'Open', 'Read', 'ReadWrite')
  $sr = New-Object System.IO.StreamReader($fs)
  $txt = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
  $dc = 0; $last = ''
  foreach ($l in ($txt -split "`r?`n")) { if ($l.Contains('drawcount[window] per frame')) { $dc++; $last = $l.Trim() } }
  "dc=$dc last=[$last]"
}

$p = Get-Process CrimsonDesert -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { throw 'CrimsonDesert.exe is not running' }
$hwnd = $p.MainWindowHandle
"pid=$($p.Id) hwnd=0x$($hwnd.ToString('X')) class=$([Act2]::ClassOf($hwnd)) responding=$($p.Responding)"
"fg before = 0x$(([Act2]::GetForegroundWindow()).ToString('X'))  iconic=$([Act2]::IsIconic($hwnd))"
"before: $(ShimProfile) $([Act2]::Io($p.Handle))"

[Act2]::Activate($hwnd)
Start-Sleep -Milliseconds 800
"fg after  = 0x$(([Act2]::GetForegroundWindow()).ToString('X'))  isGame=$(([Act2]::GetForegroundWindow()) -eq $hwnd)"

Start-Sleep -Seconds $SettleSeconds
$p.Refresh()
"after: $(ShimProfile) $([Act2]::Io($p.Handle)) responding=$($p.Responding)"
$cap = Join-Path $env:TEMP ('act_after_{0}.png' -f (Get-Date -Format 'HHmmss'))
[WinCap2]::Cap($hwnd, $cap, 0.0005) | Out-Null
"frame: $cap"

# engine log: did the shutdown/startup messages grow?
$log = (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Pearl Abyss\log') -Filter 'Launcher_*.log' | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
$fs = [System.IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
$sr = New-Object System.IO.StreamReader($fs)
$txt = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
$lines = $txt -split "`r?`n" | Where-Object { $_.Trim() -ne '' }
"engine log lines=$($lines.Count) last=[$($lines[-1])]"
