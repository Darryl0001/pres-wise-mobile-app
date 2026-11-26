param([switch]$Shorthand)
Add-Type -AssemblyName System.Drawing
$bitmap = New-Object System.Drawing.Bitmap 720,900
$g = [System.Drawing.Graphics]::FromImage($bitmap)
$g.SmoothingMode = 'AntiAlias'
$g.Clear([System.Drawing.Color]::White)
function Draw-Label($text,$size,$x,$y,$color) {
  $font = New-Object System.Drawing.Font 'Segoe UI',$size
  $brush = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml($color))
  $g.DrawString($text,$font,$brush,$x,$y)
  $font.Dispose(); $brush.Dispose()
}
Draw-Label 'Marketplace  /  Sample listing' 21 36 26 '#555C5B'
$bg = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#E4E8E5'))
$g.FillRectangle($bg,0,88,720,458)
$phone = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#263E39'))
$path = New-Object System.Drawing.Drawing2D.GraphicsPath
$path.AddArc(246,126,42,42,180,90)
$path.AddArc(442,126,42,42,270,90)
$path.AddArc(442,474,42,42,0,90)
$path.AddArc(246,474,42,42,90,90)
$path.CloseFigure()
$g.FillPath($phone,$path)
$cam = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#111B19'))
$g.FillEllipse($cam,266,148,50,50)
$g.FillEllipse($cam,322,208,50,50)
$g.FillEllipse([System.Drawing.Brushes]::WhiteSmoke,329,159,20,20)
$g.FillEllipse($cam,349,322,34,40)
Draw-Label 'iPhone 13 - 128 GB' 30 36 574 '#171919'
Draw-Label ($(if ($Shorthand) { 'PHP22' } else { 'PHP 22,000' })) 34 36 636 '#171919'
Draw-Label 'Used, good condition  |  Factory unlocked' 18 36 716 '#555C5B'
Draw-Label 'Quezon City, Metro Manila' 18 36 758 '#555C5B'
Draw-Label 'Bundled example - not a live listing' 16 36 842 '#555C5B'
$bitmap.Save((Join-Path $PSScriptRoot $(if ($Shorthand) { 'sample_shorthand.png' } else { 'sample_listing.png' })),[System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bitmap.Dispose()

