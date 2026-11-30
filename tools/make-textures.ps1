param([string]$OutDir)
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force $OutDir | Out-Null

function Save-Tga([System.Drawing.Bitmap]$bmp, [string]$path) {
    $w = $bmp.Width; $h = $bmp.Height
    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $bytes = New-Object byte[] ($w * $h * 4)
    for ($y = 0; $y -lt $h; $y++) {
        [System.Runtime.InteropServices.Marshal]::Copy([IntPtr]($data.Scan0.ToInt64() + $y * $data.Stride), $bytes, $y * $w * 4, $w * 4)
    }
    $bmp.UnlockBits($data)
    $hdr = New-Object byte[] 18
    $hdr[2] = 2
    $hdr[12] = $w -band 255; $hdr[13] = $w -shr 8
    $hdr[14] = $h -band 255; $hdr[15] = $h -shr 8
    $hdr[16] = 32; $hdr[17] = 0x28   # 8 alpha bits, top-left origin
    $fs = [System.IO.File]::Create($path)
    $fs.Write($hdr, 0, 18); $fs.Write($bytes, 0, $bytes.Length); $fs.Close()
}

function New-TextBitmap([string]$text, [bool]$glow) {
    $bmp = New-Object System.Drawing.Bitmap 1024, 256, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.Clear([System.Drawing.Color]::Transparent)
    $family = New-Object System.Drawing.FontFamily 'Impact'
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
    $fmt.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddString($text, $family, 0, 118, (New-Object System.Drawing.RectangleF 0, 0, 1024, 256), $fmt)
    if ($glow) {
        # soft halo: wide translucent strokes, drawn with ADD blend in game
        foreach ($wd in 44, 34, 26, 18, 12) {
            $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(34, 255, 255, 255)), $wd
            $pen.LineJoin = 'Round'; $g.DrawPath($pen, $path); $pen.Dispose()
        }
        $g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(90, 255, 255, 255))), $path)
    } else {
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 0, 0, 0)), 12
        $pen.LineJoin = 'Round'; $g.DrawPath($pen, $path); $pen.Dispose()
        $g.FillPath([System.Drawing.Brushes]::White, $path)
    }
    $g.Dispose(); return $bmp
}

$b = New-TextBitmap 'LIGHTNING BOLT!' $false; Save-Tga $b (Join-Path $OutDir 'text.tga')
if ($env:MWA_PREVIEW) { $b.Save($env:MWA_PREVIEW, [System.Drawing.Imaging.ImageFormat]::Png) }
$b.Dispose()
$b = New-TextBitmap 'LIGHTNING BOLT!' $true;  Save-Tga $b (Join-Path $OutDir 'textglow.tga'); $b.Dispose()

# Screen-edge vignette: white, opaque at the border, fading toward the centre.
# 512x256 stretched over a 16:9 screen gives a band of roughly 100px per side.
$W = 512; $H = 256; $edge = New-Object System.Drawing.Bitmap $W, $H, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
for ($y = 0; $y -lt $H; $y++) {
    for ($x = 0; $x -lt $W; $x++) {
        $d = [Math]::Min([Math]::Min($x, $W - 1 - $x), [Math]::Min($y, $H - 1 - $y))
        $t = [Math]::Max(0.0, 1.0 - $d / 26.0)
        $edge.SetPixel($x, $y, [System.Drawing.Color]::FromArgb([int](255 * $t * $t), 255, 255, 255))
    }
}
Save-Tga $edge (Join-Path $OutDir 'edge.tga'); $edge.Dispose()
Get-ChildItem $OutDir | Select-Object Name, Length
