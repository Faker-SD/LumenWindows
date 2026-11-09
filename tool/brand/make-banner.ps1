# Draws the Android TV banner: the gold mark and VESPER on the dark ground.
# Usage: make-banner.ps1 <out.png> [-NoWords]
param([string]$Out, [switch]$NoWords, [int]$W = 320, [int]$H = 180)
Add-Type -AssemblyName System.Drawing
$gold = [Drawing.Color]::FromArgb(255, 0xC9, 0xA4, 0x5C)
$bmp = New-Object Drawing.Bitmap $W, $H, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g.TextRenderingHint = 'AntiAliasGridFit'
$g.Clear([Drawing.Color]::FromArgb(255, 0x05, 0x06, 0x0A))
$brush = New-Object Drawing.SolidBrush $gold

function Draw-Mark([single]$x, [single]$y, [single]$size) {
  $s = $g.Save()
  $g.TranslateTransform($x, $y); $g.ScaleTransform($size / 100, $size / 100)
  $star = New-Object Drawing.Drawing2D.GraphicsPath
  $star.AddBezier(50, 6, 52, 27, 54, 33, 70, 35); $star.AddBezier(70, 35, 54, 37, 52, 43, 50, 56)
  $star.AddBezier(50, 56, 48, 43, 46, 37, 30, 35); $star.AddBezier(30, 35, 46, 33, 48, 27, 50, 6); $star.CloseFigure()
  $g.FillPath($brush, $star)
  $h = New-Object Drawing.Drawing2D.GraphicsPath
  $h.AddBezier(6, 64, 35.33, 61.33, 64.67, 61.33, 94, 64); $h.AddBezier(94, 64, 64.67, 66.67, 35.33, 66.67, 6, 64); $h.CloseFigure()
  $g.FillPath($brush, $h)
  $pen = New-Object Drawing.Pen $gold, 4.5
  $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
  foreach ($l in @(@(72, 12), @(79, 8), @(86, 4.5), @(93, 1.5))) { $g.DrawLine($pen, [single](50 - $l[1]), [single]$l[0], [single](50 + $l[1]), [single]$l[0]) }
  $g.Restore($s)
}

if ($NoWords) {
  $m = $H * 0.62
  Draw-Mark (($W - $m) / 2) (($H - $m) / 2) $m
} else {
  $m = $H * 0.42
  $font = New-Object Drawing.Font 'Segoe UI Semibold', ($H * 0.17), ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
  $fmt = [Drawing.StringFormat]::GenericTypographic
  $track = $font.Size * 0.21
  $letters = 'VESPER'.ToCharArray()
  $widths = foreach ($c in $letters) { $g.MeasureString([string]$c, $font, 1000, $fmt).Width }
  $textW = ($widths | Measure-Object -Sum).Sum + $track * ($letters.Count - 1)
  $gap = $m * 0.3
  $x = ($W - ($m + $gap + $textW)) / 2
  Draw-Mark $x (($H - $m) / 2) $m
  $tx = $x + $m + $gap
  $ty = ($H - $font.Size * 1.0) / 2 - $font.Size * 0.08
  for ($i = 0; $i -lt $letters.Count; $i++) { $g.DrawString([string]$letters[$i], $font, $brush, [single]$tx, [single]$ty, $fmt); $tx += $widths[$i] + $track }
}
$g.Dispose()
$bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
