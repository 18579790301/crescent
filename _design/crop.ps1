param([string]$In,[string]$Out,[int]$W,[int]$H,[int]$X=0,[int]$Y=0)
Add-Type -AssemblyName System.Drawing
$src=[System.Drawing.Bitmap]::FromFile($In)
$rect=New-Object System.Drawing.Rectangle $X,$Y,$W,$H
$bmp=New-Object System.Drawing.Bitmap $W,$H
$g=[System.Drawing.Graphics]::FromImage($bmp)
$g.PixelOffsetMode=[System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$g.DrawImage($src,(New-Object System.Drawing.Rectangle 0,0,$W,$H),$rect,[System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose()
$bmp.Save($Out,[System.Drawing.Imaging.ImageFormat]::Png)
Write-Output "cropped ${W}x${H} -> $Out"
$bmp.Dispose();$src.Dispose()
