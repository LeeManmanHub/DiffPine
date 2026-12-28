# 以与界面一致的路径生成多尺寸 Windows 图标。@author liy
function New-ZhiLanIcon {
    param([Parameter(Mandatory)][string] $Destination)
    Add-Type -AssemblyName System.Drawing
    $entries = [System.Collections.Generic.List[byte[]]]::new()
    $sizes = @(16, 24, 32, 48, 64, 128, 256)
    foreach ($size in $sizes) {
        $bitmap = [Drawing.Bitmap]::new($size,$size)
        $g = [Drawing.Graphics]::FromImage($bitmap)
        $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.ScaleTransform(($size/36.0),($size/36.0))
        $bg = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(8,125,114))
        $leaf = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(191,246,162))
        $pen = [Drawing.Pen]::new([Drawing.Color]::White,2.55)
        $path = [Drawing.Drawing2D.GraphicsPath]::new()
        $path.AddArc(0,0,18,18,180,90)
        $path.AddArc(18,0,18,18,270,90)
        $path.AddArc(18,18,18,18,0,90)
        $path.AddArc(0,18,18,18,90,90)
        $path.CloseFigure()
        $g.FillPath($bg,$path)
        $g.DrawLine($pen,11,9,11,27)
        $g.DrawLine($pen,11,19,18,19)
        $g.DrawBezier($pen,18,19,23,19,25,16,25,10)
        foreach ($y in @(6,24)) {
            $g.FillEllipse($bg,8,$y,6,6)
            $g.DrawEllipse($pen,8,$y,6,6)
        }
        $path.Reset()
        $path.AddBezier(20,13,19,6,23,4,30,4)
        $path.AddBezier(30,4,30,11,28,14,20,13)
        $g.FillPath($leaf,$path)
        $buffer = [IO.MemoryStream]::new()
        $bitmap.Save($buffer,[Drawing.Imaging.ImageFormat]::Png)
        $entries.Add($buffer.ToArray())
        foreach ($resource in @($buffer,$path,$pen,$leaf,$bg,$g,$bitmap)) { $resource.Dispose() }
    }
    $stream = [IO.BinaryWriter]::new([IO.File]::Create($Destination))
    try {
        $stream.Write([uint16]0)
        $stream.Write([uint16]1)
        $stream.Write([uint16]$entries.Count)
        $offset = 6 + 16 * $entries.Count
        for ($i = 0; $i -lt $entries.Count; $i++) {
            $n = [byte]($sizes[$i] % 256)
            $stream.Write($n)
            $stream.Write($n)
            $stream.Write([uint16]0)
            $stream.Write([uint16]1)
            $stream.Write([uint16]32)
            $stream.Write([int]$entries[$i].Length)
            $stream.Write([int]$offset)
            $offset += $entries[$i].Length
        }
        foreach ($item in $entries) { $stream.Write($item) }
    } finally { $stream.Dispose() }
}
