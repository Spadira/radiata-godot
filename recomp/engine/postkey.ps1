# postkey.ps1 PID "SCAN:VK:HOLDMS:WAITMS ..." -- keys as window messages to one engine window only: no focus, nothing reaches other programs
param([int]$Id, [string]$Keys)
Add-Type -TypeDefinition @'
using System; using System.Text; using System.Runtime.InteropServices;
public static class PK {
 public delegate bool CB(IntPtr h, IntPtr p);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool EnumWindows(CB c, IntPtr p);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
 [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
 public static IntPtr Find(uint want) { IntPtr r = IntPtr.Zero; EnumWindows((h,p) => { uint q; GetWindowThreadProcessId(h, out q); if (q == want) { var s = new StringBuilder(64); GetClassNameW(h, s, 64); if (s.ToString() == "GLFW30" && IsWindowVisible(h)) { r = h; return false; } } return true; }, IntPtr.Zero); return r; }
}
'@
$h = [PK]::Find($Id); if ($h -eq [IntPtr]::Zero) { 'no window'; exit 1 }
foreach ($k in $Keys.Split(' ')) { $a = $k.Split(':'); $sc = [Convert]::ToInt64($a[0],16); $vk = [Convert]::ToInt32($a[1],16)
 [void][PK]::PostMessageW($h, 0x100, [IntPtr]$vk, [IntPtr](1 + $sc*65536)); Start-Sleep -Milliseconds ([int]$a[2])
 [void][PK]::PostMessageW($h, 0x101, [IntPtr]$vk, [IntPtr](1 + $sc*65536 + 3221225472)); Start-Sleep -Milliseconds ([int]$a[3]) }
