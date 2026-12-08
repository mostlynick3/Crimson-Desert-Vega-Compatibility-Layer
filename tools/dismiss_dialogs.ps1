# dismiss_dialogs.ps1 - find and dismiss modal message boxes in a game process.
#
# The engine raises modal #32770 dialogs that block the whole process, render
# thread included, until someone presses OK. Every dialog closed is logged with
# its full static text so the engine's complaints survive the run.
#
# Usage:
#   powershell -File dismiss_dialogs.ps1 [-ProcessName CrimsonDesert] [-Minutes 60] [-Interval 5]

param(
  [string]$ProcessName = 'CrimsonDesert',
  [int]$Minutes = 60,
  [int]$Interval = 5,
  [string]$Log = (Join-Path $PSScriptRoot '..\captures\2026-12-06-run5\dialogs.txt')
)

Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class DlgScan {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);

  // Every dialog window (class #32770) belonging to pid, as "hwnd|title".
  public static List<string> Find(uint pid) {
    var res = new List<string>();
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p != pid) return true;
      var cn = new StringBuilder(128); GetClassNameW(h, cn, 128);
      if (cn.ToString() != "#32770") return true;
      if (!IsWindowVisible(h)) return true;
      var tx = new StringBuilder(512); GetWindowTextW(h, tx, 512);
      res.Add(h.ToInt64().ToString() + "|" + tx.ToString());
      return true;
    }, IntPtr.Zero);
    return res;
  }

  // Full static text + button hwnds of one dialog.
  public static string Text(long hwnd) {
    IntPtr h = new IntPtr(hwnd);
    var sb = new StringBuilder();
    EnumChildWindows(h, (c, l) => {
      var cn = new StringBuilder(128); GetClassNameW(c, cn, 128);
      var tx = new StringBuilder(2048); GetWindowTextW(c, tx, 2048);
      string cls = cn.ToString();
      if (cls == "Static" && tx.Length > 0) sb.AppendLine("    " + tx.ToString().Replace("\r", " ").Replace("\n", " | "));
      if (cls == "Button") sb.AppendLine("    [button " + c.ToInt64() + " '" + tx.ToString() + "']");
      return true;
    }, IntPtr.Zero);
    return sb.ToString();
  }

  // Click the first button whose text is want (case-insensitive); else the first button.
  public static long ClickButton(long hwnd, string want) {
    IntPtr h = new IntPtr(hwnd);
    long chosen = 0;
    EnumChildWindows(h, (c, l) => {
      var cn = new StringBuilder(128); GetClassNameW(c, cn, 128);
      if (cn.ToString() != "Button") return true;
      var tx = new StringBuilder(128); GetWindowTextW(c, tx, 128);
      string t = tx.ToString();
      if (chosen == 0) chosen = c.ToInt64();
      if (kwant(t, want)) { chosen = c.ToInt64(); return false; }
      return true;
    }, IntPtr.Zero);
    if (chosen != 0) SendMessageW(new IntPtr(chosen), 0x00F5, IntPtr.Zero, IntPtr.Zero);
    return chosen;
  }
  static bool kwant(string t, string w) { return string.Equals(t.Trim(), w, StringComparison.OrdinalIgnoreCase); }

  // Close a dialog that has no usable button.
  public static void Close(long hwnd) { PostMessageW(new IntPtr(hwnd), 0x0010, IntPtr.Zero, IntPtr.Zero); }
}
'@

function LogLine($m) { $m | Out-File -FilePath $Log -Append -Encoding utf8 }

$deadline = (Get-Date).AddMinutes($Minutes)
$seen = @{}
while ((Get-Date) -lt $deadline) {
  $p = Get-Process $ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($p) {
    foreach ($entry in [DlgScan]::Find([uint32]$p.Id)) {
      $parts = $entry.Split('|', 2)
      $hdl = [long]$parts[0]
      $title = $parts[1]
      $txt = [DlgScan]::Text($hdl)
      $stamp = Get-Date -Format 'HH:mm:ss'
      if (-not $seen.ContainsKey($hdl)) {
        $seen[$hdl] = $true
        LogLine "$stamp DIALOG pid=$($p.Id) hwnd=$hdl title='$title'"
        LogLine $txt.TrimEnd()
      }
      $btn = [DlgScan]::ClickButton($hdl, 'OK')
      if ($btn -eq 0) { [DlgScan]::Close($hdl); LogLine "$stamp   -> no button, sent WM_CLOSE" }
      else { LogLine "$stamp   -> clicked button $btn" }
      Start-Sleep -Milliseconds 400
    }
  }
  Start-Sleep -Seconds $Interval
}
LogLine "$(Get-Date -Format 'HH:mm:ss') dismisser exit"
