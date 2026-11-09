# Draws the Vesper mark (evening star over water) into a multi-size .ico.
# Usage: make-icon.ps1 <out.ico> [<preview.png>]
param([string]$Out, [string]$Preview)
Add-Type -AssemblyName System.Drawing
$gold = [Drawing.Color]::FromArgb(255, 0xC9, 0xA4, 0x5C)
$ground = [Drawing.Color]::FromArgb(255, 0x0D, 0x0C, 0x0A)

function Draw-Icon([int]$n) {
  $bmp = New-Object Drawing.Bitmap $n, $n, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
  $g.Clear([Drawing.Color]::Transparent)
  # The gold mark alone on a clear background, its 100 unit square filling the icon.
  $k = $n / 100; $o = 0
  $g.TranslateTransform($o, $o); $g.ScaleTransform($k, $k)
  $brush = New-Object Drawing.SolidBrush $gold
  # A bolder cut of the mark for icons: a fuller star that fills the square,
  # a thick horizon and three heavy ripples, so it weighs as much as its neighbours.
  $star = New-Object Drawing.Drawing2D.GraphicsPath
  $star.AddBezier(50, 1, 53.5, 24, 59, 30, 84, 33); $star.AddBezier(84, 33, 59, 36, 53.5, 42, 50, 63)
  $star.AddBezier(50, 63, 46.5, 42, 41, 36, 16, 33); $star.AddBezier(16, 33, 41, 30, 46.5, 24, 50, 1); $star.CloseFigure()
  $g.FillPath($brush, $star)
  $h = New-Object Drawing.Drawing2D.GraphicsPath
  $h.AddBezier(1, 72, 30, 66, 70, 66, 99, 72); $h.AddBezier(99, 72, 70, 78, 30, 78, 1, 72); $h.CloseFigure()
  $g.FillPath($brush, $h)
  $pen = New-Object Drawing.Pen $gold, 7
  $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
  foreach ($l in @(@(84, 16), @(95, 7))) { $g.DrawLine($pen, [single](50 - $l[1]), [single]$l[0], [single](50 + $l[1]), [single]$l[0]) }
  $g.Dispose()
  return $bmp
}

$sizes = 16, 24, 32, 48, 64, 128, 256
# 256 goes in as PNG; the small sizes as classic 32-bit bitmaps, which every reader takes.
function To-Dib($b) {
  $n = $b.Width; $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $ms
  $w.Write([UInt32]40); $w.Write([Int32]$n); $w.Write([Int32]($n * 2)); $w.Write([UInt16]1); $w.Write([UInt16]32)
  $w.Write([UInt32]0); $w.Write([UInt32]0); $w.Write([Int32]0); $w.Write([Int32]0); $w.Write([UInt32]0); $w.Write([UInt32]0)
  for ($y = $n - 1; $y -ge 0; $y--) { for ($x = 0; $x -lt $n; $x++) { $c = $b.GetPixel($x, $y); $w.Write([byte]$c.B); $w.Write([byte]$c.G); $w.Write([byte]$c.R); $w.Write([byte]$c.A) } }
  $maskRow = [Math]::Ceiling($n / 32) * 4
  $w.Write((New-Object byte[] ($maskRow * $n)))
  $w.Flush(); return , $ms.ToArray()
}
$pngs = foreach ($s in $sizes) {
  $b = Draw-Icon $s
  if ($s -eq 256) { $ms = New-Object IO.MemoryStream; $b.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $bytes = $ms.ToArray() } else { $bytes = To-Dib $b }
  if ($Preview -and $s -eq 256) { $b.Save($Preview) }
  $b.Dispose(); , $bytes
}
$fs = [IO.File]::Create($Out); $bw = New-Object IO.BinaryWriter $fs
$bw.Write([UInt16]0); $bw.Write([UInt16]1); $bw.Write([UInt16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
  $s = $sizes[$i]; $len = $pngs[$i].Length
  $bw.Write([byte]($s % 256)); $bw.Write([byte]($s % 256)); $bw.Write([byte]0); $bw.Write([byte]0)
  $bw.Write([UInt16]1); $bw.Write([UInt16]32); $bw.Write([UInt32]$len); $bw.Write([UInt32]$offset)
  $offset += $len
}
foreach ($p in $pngs) { $bw.Write($p) }
$bw.Close()
