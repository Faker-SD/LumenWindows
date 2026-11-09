# Draws the bold Vesper mark into a square PNG.
# Usage: make-png.ps1 -Size 192 -Out x.png [-Fill 0.62] [-Ground]
param([int]$Size, [string]$Out, [double]$Fill = 0.62, [switch]$Ground)
Add-Type -AssemblyName System.Drawing
$gold = [Drawing.Color]::FromArgb(255, 0xC9, 0xA4, 0x5C)
$n = $Size
$bmp = New-Object Drawing.Bitmap $n, $n, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
$g.Clear($(if ($Ground) { [Drawing.Color]::FromArgb(255, 0x05, 0x06, 0x0A) } else { [Drawing.Color]::Transparent }))
$m = $n * $Fill; $o = ($n - $m) / 2
$g.TranslateTransform($o, $o); $g.ScaleTransform($m / 100, $m / 100)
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
$g.Dispose()
$bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
