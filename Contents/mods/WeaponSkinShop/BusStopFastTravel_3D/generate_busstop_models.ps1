# Gera os modelos 3D (OBJ + MTL + PNG) da placa de parada de onibus para o Viewpoint.
# Uso:  powershell -File generate_busstop_models.ps1 -IconPng <bus_stop_sign_icon.png> -OutDir <.../media/viewpoint> [-FlipV]
# Se a arte da placa aparecer de cabeca para baixo no jogo, rode de novo com -FlipV.
param(
    [Parameter(Mandatory)] [string] $IconPng,
    [Parameter(Mandatory)] [string] $OutDir,
    [switch] $FlipV
)
Add-Type -AssemblyName System.Drawing
$inv = [Globalization.CultureInfo]::InvariantCulture
function F($n) { return ([double]$n).ToString('0.0000', $inv) }

# ---------- dimensoes (unidades de tile; Z para cima; origem = centro do tile) ----------
$poleHalf   = 0.02
$poleHeight = 1.65
$signHalfW  = 0.25
$signZ0     = 1.05
$signZ1     = 1.60
$signThick  = 0.015

# ---------- atlas de textura 256x256 ----------
# [0..191 , 0..191] px = face da placa ; (232,232) = cinza liso do poste/verso/bordas
$tex = 256
function New-Atlas([string]$path) {
    $icon = [Drawing.Image]::FromFile($IconPng)
    $bmp  = New-Object Drawing.Bitmap $tex, $tex
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.Clear([Drawing.Color]::FromArgb(255, 110, 108, 112))
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.PixelOffsetMode   = 'Half'
    # recorta so a placa azul (sem o fundo branco do icone) e estica em 192x192
    $g.DrawImage($icon, [Drawing.Rectangle]::new(0, 0, 192, 192), [Drawing.Rectangle]::new(150, 135, 725, 743), [Drawing.GraphicsUnit]::Pixel)
    $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose(); $icon.Dispose()
}
function UV([double]$px, [double]$py) {      # pixel (origem no topo-esquerdo) -> u,v
    $u = $px / $tex
    $v = 1.0 - $py / $tex
    if ($FlipV) { $v = 1.0 - $v }
    return @($u, $v)
}
$faceU0 = 1.5 / $tex; $faceU1 = 190.5 / $tex
$faceUV = @{ u0 = (UV 1.5 190.5)[0]; u1 = (UV 190.5 190.5)[0]; vBottom = (UV 0 190.5)[1]; vTop = (UV 0 1.5)[1] }
$solid = UV 232 232

# ---------- construtor de malha ----------
class Mesh {
    [Collections.Generic.List[string]] $V  = (New-Object 'Collections.Generic.List[string]')
    [Collections.Generic.List[string]] $VT = (New-Object 'Collections.Generic.List[string]')
    [Collections.Generic.List[string]] $VN = (New-Object 'Collections.Generic.List[string]')
    [Collections.Generic.List[string]] $F  = (New-Object 'Collections.Generic.List[string]')
}
function Add-Quad($m, $p, $n, $uv) {       # p = 4 cantos CCW visto de fora ; uv = 4 pares
    $b = $m.V.Count
    $vn = $m.VN.Count + 1
    $m.VN.Add("vn $(F $n[0]) $(F $n[1]) $(F $n[2])")
    $ids = @()
    for ($i = 0; $i -lt 4; $i++) {
        $m.V.Add("v $(F $p[$i][0]) $(F $p[$i][1]) $(F $p[$i][2])")
        $m.VT.Add("vt $(($uv[$i][0]).ToString('0.000000',$inv)) $(($uv[$i][1]).ToString('0.000000',$inv))")
        $ids += ($b + $i + 1)
    }
    $vt0 = $m.VT.Count - 3
    $m.F.Add("f $($ids[0])/$($vt0)/$vn $($ids[1])/$($vt0+1)/$vn $($ids[2])/$($vt0+2)/$vn")
    $m.F.Add("f $($ids[0])/$($vt0)/$vn $($ids[2])/$($vt0+2)/$vn $($ids[3])/$($vt0+3)/$vn")
}
function Add-Box($m, $x0, $x1, $y0, $y1, $z0, $z1, $frontFace) {
    # $frontFace: '' (tudo cinza), '+Y' ou '+X' recebe a arte da placa
    $s = @($solid, $solid, $solid, $solid)
    $art = @(
        @($faceUV.u1, $faceUV.vBottom), @($faceUV.u0, $faceUV.vBottom),
        @($faceUV.u0, $faceUV.vTop),    @($faceUV.u1, $faceUV.vTop))
    $artX = @(   # +X: u cresce para -Y (visto de leste, norte fica a direita)
        @($faceUV.u1, $faceUV.vBottom), @($faceUV.u0, $faceUV.vBottom),
        @($faceUV.u0, $faceUV.vTop),    @($faceUV.u1, $faceUV.vTop))
    Add-Quad $m @(@($x1,$y0,$z0),@($x1,$y1,$z0),@($x1,$y1,$z1),@($x1,$y0,$z1)) @(1,0,0)  $(if ($frontFace -eq '+X') { $artX } else { $s })
    Add-Quad $m @(@($x0,$y1,$z0),@($x0,$y0,$z0),@($x0,$y0,$z1),@($x0,$y1,$z1)) @(-1,0,0) $s
    Add-Quad $m @(@($x1,$y1,$z0),@($x0,$y1,$z0),@($x0,$y1,$z1),@($x1,$y1,$z1)) @(0,1,0)  $(if ($frontFace -eq '+Y') { $art } else { $s })
    Add-Quad $m @(@($x0,$y0,$z0),@($x1,$y0,$z0),@($x1,$y0,$z1),@($x0,$y0,$z1)) @(0,-1,0) $s
    Add-Quad $m @(@($x0,$y0,$z1),@($x1,$y0,$z1),@($x1,$y1,$z1),@($x0,$y1,$z1)) @(0,0,1)  $s
    Add-Quad $m @(@($x0,$y1,$z0),@($x1,$y1,$z0),@($x1,$y0,$z0),@($x0,$y0,$z0)) @(0,0,-1) $s
}
function Save-Model($m, [string]$dir, [string]$title) {
    New-Item -ItemType Directory -Force $dir | Out-Null
    $o = New-Object Collections.Generic.List[string]
    $o.Add("# Bus Stop Fast Travel - $title (Z up, tile units)")
    $o.Add('mtllib model.mtl'); $o.Add('usemtl atlas')
    $o.AddRange($m.V); $o.AddRange($m.VT); $o.AddRange($m.VN); $o.AddRange($m.F)
    [IO.File]::WriteAllLines("$dir\model.obj", $o, (New-Object Text.UTF8Encoding $false))
    [IO.File]::WriteAllLines("$dir\model.mtl", @('newmtl atlas', 'Kd 1 1 1', 'd 1', 'map_Kd texture.png'), (New-Object Text.UTF8Encoding $false))
    New-Atlas "$dir\texture.png"
}

# ---------- bus_0 : placa no plano X, face voltada para +Y ----------
$m0 = New-Object Mesh
Add-Box $m0 (-$poleHalf) $poleHalf (-$poleHalf) $poleHalf 0 $poleHeight ''
Add-Box $m0 (-$signHalfW) $signHalfW $poleHalf ($poleHalf + $signThick) $signZ0 $signZ1 '+Y'
Save-Model $m0 "$OutDir\bus_0" 'bus_0'

# ---------- bus_1 : placa no plano Y, face voltada para +X ----------
$m1 = New-Object Mesh
Add-Box $m1 (-$poleHalf) $poleHalf (-$poleHalf) $poleHalf 0 $poleHeight ''
Add-Box $m1 $poleHalf ($poleHalf + $signThick) (-$signHalfW) $signHalfW $signZ0 $signZ1 '+X'
Save-Model $m1 "$OutDir\bus_1" 'bus_1'

"OK -> $OutDir"
