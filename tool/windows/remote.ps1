# Remote presses and pictures for a Vesper window, without taking focus.
# Usage: . remote.ps1; Use-Window <pid>; Press Up; Shot name
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text; using System.Drawing;
public class VRemote {
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  public static IntPtr View(IntPtr top) {
    IntPtr found = IntPtr.Zero;
    EnumChildWindows(top, (h, l) => { var s = new StringBuilder(256); GetClassName(h, s, 256); if (s.ToString() == "FLUTTERVIEW") { found = h; return false; } return true; }, IntPtr.Zero);
    return found;
  }
  public static void Press(IntPtr h, int vk, int scan, bool ext, int holdMs) {
    long down = 1 | ((long)scan << 16) | (ext ? (1L << 24) : 0);
    long up = down | (1L << 30) | (1L << 31);
    PostMessage(h, 0x100, (IntPtr)vk, (IntPtr)down);
    System.Threading.Thread.Sleep(holdMs);
    PostMessage(h, 0x101, (IntPtr)vk, (IntPtr)unchecked((int)up));
    System.Threading.Thread.Sleep(350);
  }
  public static void Shot(IntPtr h, string path) {
    RECT r; GetWindowRect(h, out r);
    var bmp = new Bitmap(r.R - r.L, r.B - r.T);
    using (var g = Graphics.FromImage(bmp)) { var dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
    bmp.Save(path);
  }
}
'@
$script:keys = @{ Up = @(0x26, 0x48, $true); Down = @(0x28, 0x50, $true); Left = @(0x25, 0x4B, $true); Right = @(0x27, 0x4D, $true); OK = @(0x0D, 0x1C, $false); Back = @(0x1B, 0x01, $false) }
# Pictures go to a temp folder, never into the project.
$script:shots = Join-Path $env:TEMP 'vesper-shots'
New-Item -ItemType Directory -Force $script:shots | Out-Null
function Use-Window($id) { $script:top = (Get-Process -Id $id).MainWindowHandle; $script:view = [VRemote]::View($script:top) }
function Press($name, $times = 1, $hold = 60) { $k = $script:keys[$name]; for ($i = 0; $i -lt $times; $i++) { [VRemote]::Press($script:view, $k[0], $k[1], $k[2], $hold) } }
function Shot($name) { [VRemote]::Shot($script:top, "$script:shots\$name.png") }
