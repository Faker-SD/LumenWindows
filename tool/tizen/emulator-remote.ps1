# Drives the Samsung TV emulator through its control tool, with Linux key codes,
# and takes true screen pictures through QEMU's monitor.
# Usage: . tvremote.ps1; K Down 3; T 'text'; Snap name
$env:JAVA_HOME = 'D:\tizen-dl\jre8\jdk8u504-b01-jre'
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"
$script:bin = 'D:\tizen-sdk\tools\emulator\bin'
$script:shots = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:codes = @{ Up = 103; Down = 108; Left = 105; Right = 106; OK = 28; Back = 1; Bksp = 14; Shift = 42 }
$script:chars = @{}
$row = @{ a=30;b=48;c=46;d=32;e=18;f=33;g=34;h=35;i=23;j=36;k=37;l=38;m=50;n=49;o=24;p=25;q=16;r=19;s=31;t=20;u=22;v=47;w=17;x=45;y=21;z=44;'1'=2;'2'=3;'3'=4;'4'=5;'5'=6;'6'=7;'7'=8;'8'=9;'9'=10;'0'=11;'.'=52;'/'=53;'-'=12;' '=57 }
foreach ($k in $row.Keys) { $script:chars[$k] = @($row[$k], $false) }
$script:chars[':'] = @(39, $true)

function Ecp([string[]]$a) { Push-Location $script:bin; & .\ecp-cli.bat @a 2>&1 | Out-Null; Pop-Location }
function K($name, $times = 1) { for ($i = 0; $i -lt $times; $i++) { Ecp @('keycode', "$($script:codes[$name])", '80'); Start-Sleep -Milliseconds 400 } }
function T([string]$text) {
  foreach ($ch in $text.ToCharArray()) {
    $c = $script:chars["$ch"]
    if ($c[1]) { Ecp @('keycode', '42', 'press'); Ecp @('keycode', "$($c[0])", '90'); Start-Sleep -Milliseconds 300; Ecp @('keycode', '42', 'release') }
    else { Ecp @('keycode', "$($c[0])", '90'); Start-Sleep -Milliseconds 300 }
  }
}
Add-Type -AssemblyName System.Drawing
function Snap($name, [int]$wait = 1200) {
  Start-Sleep -Milliseconds $wait
  $ppm = 'D:\tizen-dl\screen.ppm'
  Remove-Item $ppm -ErrorAction SilentlyContinue
  Ecp @('hmp', 'screendump D:/tizen-dl/screen.ppm')
  $bytes = [IO.File]::ReadAllBytes($ppm)
  # P6 header: magic, width, height, max, then RGB bytes.
  $pos = 0; $fields = @()
  while ($fields.Count -lt 4) {
    while ([char]$bytes[$pos] -match '\s') { $pos++ }
    $start = $pos
    while (-not ([char]$bytes[$pos] -match '\s')) { $pos++ }
    $fields += [Text.Encoding]::ASCII.GetString($bytes, $start, $pos - $start)
  }
  $pos++
  $w = [int]$fields[1]; $h = [int]$fields[2]
  $bmp = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
  $data = $bmp.LockBits((New-Object System.Drawing.Rectangle 0, 0, $w, $h), 'WriteOnly', $bmp.PixelFormat)
  $row = New-Object byte[] ($data.Stride)
  for ($y = 0; $y -lt $h; $y++) {
    for ($x = 0; $x -lt $w; $x++) { $o = $pos + ($y * $w + $x) * 3; $row[$x*3] = $bytes[$o+2]; $row[$x*3+1] = $bytes[$o+1]; $row[$x*3+2] = $bytes[$o] }
    [Runtime.InteropServices.Marshal]::Copy($row, 0, [IntPtr]($data.Scan0.ToInt64() + $y * $data.Stride), $data.Stride)
  }
  $bmp.UnlockBits($data)
  $small = New-Object System.Drawing.Bitmap ([int]($w / 2)), ([int]($h / 2))
  $g = [System.Drawing.Graphics]::FromImage($small); $g.InterpolationMode = 'HighQualityBilinear'; $g.DrawImage($bmp, 0, 0, $small.Width, $small.Height); $g.Dispose()
  $small.Save("$script:shots\$name.png"); $small.Dispose(); $bmp.Dispose()
}

Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Runtime.InteropServices; using System.Drawing;
public class EmuWin {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
  [DllImport("user32.dll")] public static extern bool RedrawWindow(IntPtr h, IntPtr r, IntPtr g, uint f);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  public static void Shot(IntPtr h, string path) {
    RedrawWindow(h, IntPtr.Zero, IntPtr.Zero, 0x1 | 0x100 | 0x80 | 0x4);
    System.Threading.Thread.Sleep(300);
    RECT r; GetWindowRect(h, out r);
    var bmp = new Bitmap(r.R - r.L, r.B - r.T);
    using (var g = Graphics.FromImage(bmp)) { var dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
    bmp.Save(path);
  }
}
"@
function See($name, [int]$wait = 1500) { Start-Sleep -Milliseconds $wait; [EmuWin]::Shot((Get-Process emulator-x86_64).MainWindowHandle, "$script:shots\$name.png") }


