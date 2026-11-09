# Draws the installer's pictures as 24-bit BMPs, at 100% to 250% scaling.
# Large: the welcome page's left panel, 164 x 314. Small: the header corner, 55 x 58.
param([string]$Dir)
Add-Type -AssemblyName System.Drawing
$gold = [Drawing.Color]::FromArgb(255, 0xC9, 0xA4, 0x5C)
$ground = [Drawing.Color]::FromArgb(255, 0x05, 0x06, 0x0A)

function Draw-Mark($g, [single]$x, [single]$y, [single]$size) {
  $s = $g.Save()
  $g.TranslateTransform($x, $y); $g.ScaleTransform($size / 100, $size / 100)
  $brush = New-Object Drawing.SolidBrush $gold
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
  $g.Restore($s)
}

function New-Canvas([int]$w, [int]$h) {
  $b = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
  $g = [Drawing.Graphics]::FromImage($b)
  $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g.TextRenderingHint = 'AntiAliasGridFit'
  $g.Clear($ground)
  return $b, $g
}

foreach ($k in 100, 125, 150, 175, 200, 225, 250) {
  $f = $k / 100
  # Large: the mark above VESPER, a little above the middle.
  $w = [int](164 * $f); $h = [int](314 * $f)
  $b, $g = New-Canvas $w $h
  $m = $w * 0.52
  Draw-Mark $g (($w - $m) / 2) ($h * 0.30) $m
  $font = New-Object Drawing.Font 'Segoe UI Semibold', ($w * 0.11), ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
  $fmt = [Drawing.StringFormat]::GenericTypographic
  $track = $font.Size * 0.21
  $letters = 'VESPER'.ToCharArray()
  $widths = foreach ($c in $letters) { $g.MeasureString([string]$c, $font, 1000, $fmt).Width }
  $tw = ($widths | Measure-Object -Sum).Sum + $track * ($letters.Count - 1)
  $tx = ($w - $tw) / 2; $ty = $h * 0.30 + $m + $h * 0.06
  $brush = New-Object Drawing.SolidBrush $gold
  for ($i = 0; $i -lt $letters.Count; $i++) { $g.DrawString([string]$letters[$i], $font, $brush, [single]$tx, [single]$ty, $fmt); $tx += $widths[$i] + $track }
  $g.Dispose(); $b.Save((Join-Path $Dir "wizard-large-$k.bmp"), [Drawing.Imaging.ImageFormat]::Bmp); $b.Dispose()
  # Small: the mark alone on the dark ground.
  $w = [int](55 * $f); $h = [int](58 * $f)
  $b, $g = New-Canvas $w $h
  $m = $w * 0.78
  Draw-Mark $g (($w - $m) / 2) (($h - $m) / 2) $m
  $g.Dispose(); $b.Save((Join-Path $Dir "wizard-small-$k.bmp"), [Drawing.Imaging.ImageFormat]::Bmp); $b.Dispose()
}
