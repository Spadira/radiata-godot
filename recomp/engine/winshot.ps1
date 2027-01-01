# winshot.ps1 PID OUT.png [show] -- picture of an engine window; 'show' first un-minimises it at the bottom of the pile, without focus
param([int]$Id, [string]$Out, [string]$Mode)
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Text; using System.Drawing; using System.Runtime.InteropServices;
public static class WS {
 public delegate bool CB(IntPtr h, IntPtr p); public struct R { public int l,t,r,b; } public struct LI { public uint s, t; }
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool EnumWindows(CB c, IntPtr p);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
 [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int v, uint f);
 [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out R r);
 [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
 [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LI l);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
 public static uint Idle() { LI l = new LI(); l.s = 8; GetLastInputInfo(ref l); return ((uint)Environment.TickCount - l.t) / 1000; }
 public static IntPtr Find(uint want) { IntPtr r = IntPtr.Zero; EnumWindows((h,p) => { uint q; GetWindowThreadProcessId(h, out q); if (q == want) { var s = new StringBuilder(64); GetClassNameW(h, s, 64); if (s.ToString() == "GLFW30" && IsWindowVisible(h)) { r = h; return false; } } return true; }, IntPtr.Zero); return r; }
}
'@
[void][WS]::SetProcessDPIAware()
$idle = [WS]::Idle(); if ($idle -lt 120) { "PC in use ($idle s)"; exit 1 }
$h = [WS]::Find($Id); if ($h -eq [IntPtr]::Zero) { 'no window'; exit 1 }
$f = [WS]::GetForegroundWindow()
if ($Mode -eq 'show') { [void][WS]::ShowWindow($h, 4); [void][WS]::SetWindowPos($h, [IntPtr]1, 0,0,0,0, 0x13); Start-Sleep -Milliseconds 700 }
$r = New-Object WS+R; [void][WS]::GetClientRect($h, [ref]$r)
$b = New-Object Drawing.Bitmap $r.r, $r.b; $g = [Drawing.Graphics]::FromImage($b); $dc = $g.GetHdc(); $ok = [WS]::PrintWindow($h, $dc, 3); $g.ReleaseHdc($dc); $b.Save($Out)
"size $($r.r) x $($r.b), printed $ok, idle $idle s, foreground unchanged: $($f -eq [WS]::GetForegroundWindow())"
