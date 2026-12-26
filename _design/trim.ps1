# 把 Edge 无头截图裁成精确内容区（html 背景会铺满窗口，故以"窗口底部/右侧的填充色"为基准）
param(
  [Parameter(Mandatory=$true)][string]$In,
  [string]$Out = "",
  [int]$Size = 0
)
Add-Type -AssemblyName System.Drawing
$src = [System.Drawing.Bitmap]::FromFile($In)
$W = $src.Width; $H = $src.Height

$ref = $src.GetPixel(2, $H - 2)          # 窗口填充色基准（取左下角）
function Same($c) {
  return ([Math]::Abs($c.R - $ref.R) -le 1) -and ([Math]::Abs($c.G - $ref.G) -le 1) -and ([Math]::Abs($c.B - $ref.B) -le 1)
}

$cx = [int]($W / 2)
$bottom = $H - 1
for ($y = $H - 1; $y -ge 0; $y--) { if (-not (Same $src.GetPixel($cx, $y))) { $bottom = $y; break } }
$cy = [int]($bottom / 2)
$right = $W - 1
for ($x = $W - 1; $x -ge 0; $x--) { if (-not (Same $src.GetPixel($x, $cy))) { $right = $x; break } }

$cw = $right + 1; $ch = $bottom + 1
Write-Output "content = ${cw}x${ch} (ref #$($ref.R)$($ref.G)$($ref.B))"

if ($Size -gt 0) {
  $s = [Math]::Min($cw, $ch)
  $rect = New-Object System.Drawing.Rectangle ([int](($cw-$s)/2)), ([int](($ch-$s)/2)), $s, $s
  $bmp = New-Object System.Drawing.Bitmap $Size, $Size
} else {
  $s = 0
  $rect = New-Object System.Drawing.Rectangle 0, 0, $cw, $ch
  $bmp = New-Object System.Drawing.Bitmap $cw, $ch
}
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$g.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height), $rect, [System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose()
if ($Out -eq "") { $Out = $In }
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
Write-Output "saved $Out ($($bmp.Width) x $($bmp.Height))"
$bmp.Dispose(); $src.Dispose()
