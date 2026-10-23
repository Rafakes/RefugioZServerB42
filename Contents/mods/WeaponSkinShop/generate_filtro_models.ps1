# Gera os modelos 3D (OBJ + MTL + PNG) do Filtro de Barro para o Viewpoint.
# Uso: powershell -File generate_filtro_models.ps1 -OutDir <.../media/viewpoint> [-FlipV]
param(
    [Parameter(Mandatory)] [string] $OutDir,
    [switch] $FlipV
)
Add-Type -AssemblyName System.Drawing
$inv = [Globalization.CultureInfo]::InvariantCulture
$SEG = 20

# ---------- atlas 64x64: 4x4 celulas de 16px, cada celula = uma cor lisa ----------
$colors = @(
    @(206, 126, 96),   # 0 terracota
    @(146, 72, 62),    # 1 faixa vermelha escura
    @(126, 140, 146),  # 2 base metalica
    @(96, 62, 52),     # 3 torneira
    @(186, 110, 84)    # 4 tampa
)
function New-Atlas([string]$path) {
    $bmp = New-Object Drawing.Bitmap 64, 64
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.Clear([Drawing.Color]::FromArgb(255, 206, 126, 96))
    for ($i = 0; $i -lt $colors.Count; $i++) {
        $c = $colors[$i]
        $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, $c[0], $c[1], $c[2]))
        $g.FillRectangle($br, ($i % 4) * 16, [math]::Floor($i / 4) * 16, 16, 16)
        $br.Dispose()
    }
    $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}
function SwatchUV([int]$s) {
    $px = ($s % 4) * 16 + 8
    $py = [math]::Floor($s / 4) * 16 + 8
    $v = 1.0 - $py / 64.0
    if ($FlipV) { $v = 1.0 - $v }
    return @(($px / 64.0), $v)
}

# ---------- malha ----------
class Mesh {
    [Collections.Generic.List[string]] $V  = (New-Object 'Collections.Generic.List[string]')
    [Collections.Generic.List[string]] $VT = (New-Object 'Collections.Generic.List[string]')
    [Collections.Generic.List[string]] $VN = (New-Object 'Collections.Generic.List[string]')
    [Collections.Generic.List[string]] $F  = (New-Object 'Collections.Generic.List[string]')
}
function N($x) { return ([double]$x).ToString('0.0000', $inv) }
function Add-Vert($m, $p, $n, $s) {
    $uv = SwatchUV $s
    $m.V.Add("v $(N $p[0]) $(N $p[1]) $(N $p[2])")
    $m.VT.Add("vt $(([double]$uv[0]).ToString('0.000000',$inv)) $(([double]$uv[1]).ToString('0.000000',$inv))")
    $m.VN.Add("vn $(N $n[0]) $(N $n[1]) $(N $n[2])")
    return $m.V.Count
}
function Add-Tri($m, $a, $b, $c) { $m.F.Add("f $a/$a/$a $b/$b/$b $c/$c/$c") }

# Solido de revolucao: perfil = lista de @(r0,z0,r1,z1,swatch). Topo opcional.
function Add-Revolve($m, $segs, $capTop, $capSwatch) {
    foreach ($s in $segs) {
        $r0 = $s[0]; $z0 = $s[1]; $r1 = $s[2]; $z1 = $s[3]; $sw = $s[4]
        $dr = $r1 - $r0; $dz = $z1 - $z0
        $len = [math]::Sqrt($dr * $dr + $dz * $dz); if ($len -lt 1e-9) { continue }
        $nr = $dz / $len; $nz = -$dr / $len
        for ($i = 0; $i -lt $SEG; $i++) {
            $a0 = 2 * [math]::PI * $i / $SEG; $a1 = 2 * [math]::PI * ($i + 1) / $SEG
            $c0 = [math]::Cos($a0); $s0 = [math]::Sin($a0); $c1 = [math]::Cos($a1); $s1 = [math]::Sin($a1)
            $A = Add-Vert $m @(($r0*$c0), ($r0*$s0), $z0) @(($nr*$c0), ($nr*$s0), $nz) $sw
            $B = Add-Vert $m @(($r0*$c1), ($r0*$s1), $z0) @(($nr*$c1), ($nr*$s1), $nz) $sw
            $C = Add-Vert $m @(($r1*$c1), ($r1*$s1), $z1) @(($nr*$c1), ($nr*$s1), $nz) $sw
            $D = Add-Vert $m @(($r1*$c0), ($r1*$s0), $z1) @(($nr*$c0), ($nr*$s0), $nz) $sw
            Add-Tri $m $A $B $C
            Add-Tri $m $A $C $D
        }
    }
    if ($capTop) {
        $r = $capTop[0]; $z = $capTop[1]
        for ($i = 0; $i -lt $SEG; $i++) {
            $a0 = 2 * [math]::PI * $i / $SEG; $a1 = 2 * [math]::PI * ($i + 1) / $SEG
            $O = Add-Vert $m @(0, 0, $z) @(0, 0, 1) $capSwatch
            $P = Add-Vert $m @(($r*[math]::Cos($a0)), ($r*[math]::Sin($a0)), $z) @(0, 0, 1) $capSwatch
            $Q = Add-Vert $m @(($r*[math]::Cos($a1)), ($r*[math]::Sin($a1)), $z) @(0, 0, 1) $capSwatch
            Add-Tri $m $O $P $Q
        }
    }
}
function Add-Quad($m, $p, $n, $s) {
    $i0 = Add-Vert $m $p[0] $n $s; $i1 = Add-Vert $m $p[1] $n $s; $i2 = Add-Vert $m $p[2] $n $s; $i3 = Add-Vert $m $p[3] $n $s
    Add-Tri $m $i0 $i1 $i2; Add-Tri $m $i0 $i2 $i3
}
function Add-Box($m, $x0, $x1, $y0, $y1, $z0, $z1, $s) {
    Add-Quad $m @(@($x1,$y0,$z0),@($x1,$y1,$z0),@($x1,$y1,$z1),@($x1,$y0,$z1)) @(1,0,0)  $s
    Add-Quad $m @(@($x0,$y1,$z0),@($x0,$y0,$z0),@($x0,$y0,$z1),@($x0,$y1,$z1)) @(-1,0,0) $s
    Add-Quad $m @(@($x1,$y1,$z0),@($x0,$y1,$z0),@($x0,$y1,$z1),@($x1,$y1,$z1)) @(0,1,0)  $s
    Add-Quad $m @(@($x0,$y0,$z0),@($x1,$y0,$z0),@($x1,$y0,$z1),@($x0,$y0,$z1)) @(0,-1,0) $s
    Add-Quad $m @(@($x0,$y0,$z1),@($x1,$y0,$z1),@($x1,$y1,$z1),@($x0,$y1,$z1)) @(0,0,1)  $s
}

function New-Filter([string]$spigotDir) {
    $m = New-Object Mesh
    # perfil do corpo: aro, base metalica, corpo, faixa, ombro, tampa
    $prof = @(
        @(0.208, 0.000, 0.208, 0.012, 1),
        @(0.208, 0.012, 0.205, 0.012, 1),
        @(0.205, 0.012, 0.205, 0.045, 2),
        @(0.205, 0.045, 0.150, 0.045, 2),
        @(0.150, 0.045, 0.162, 0.120, 0),
        @(0.162, 0.120, 0.166, 0.300, 0),
        @(0.166, 0.300, 0.172, 0.400, 1),
        @(0.172, 0.400, 0.172, 0.500, 1),
        @(0.172, 0.500, 0.166, 0.520, 0),
        @(0.166, 0.520, 0.166, 0.700, 0),
        @(0.166, 0.700, 0.150, 0.780, 0),
        @(0.150, 0.780, 0.138, 0.800, 0),
        @(0.138, 0.800, 0.138, 0.830, 4),
        @(0.138, 0.830, 0.100, 0.845, 4)
    )
    Add-Revolve $m $prof @(0.100, 0.845) 4
    Add-Revolve $m @(,@(0.020, 0.845, 0.020, 0.875, 3)) @(0.020, 0.875) 3     # botao da tampa
    if ($spigotDir -eq '+Y') {
        Add-Box $m (-0.02) 0.02 0.14 0.22 0.13 0.17 3
        Add-Box $m (-0.015) 0.015 0.20 0.22 0.09 0.13 3
    } else {
        Add-Box $m 0.14 0.22 (-0.02) 0.02 0.13 0.17 3
        Add-Box $m 0.20 0.22 (-0.015) 0.015 0.09 0.13 3
    }
    return $m
}
function Save-Model($m, [string]$dir, [string]$title) {
    New-Item -ItemType Directory -Force $dir | Out-Null
    $o = New-Object Collections.Generic.List[string]
    $o.Add("# Filtro de Barro - $title (Z up, tile units; base em z=0)")
    $o.Add('mtllib model.mtl'); $o.Add('usemtl atlas')
    $o.AddRange($m.V); $o.AddRange($m.VT); $o.AddRange($m.VN); $o.AddRange($m.F)
    $utf8 = New-Object Text.UTF8Encoding $false
    [IO.File]::WriteAllLines("$dir\model.obj", $o, $utf8)
    [IO.File]::WriteAllLines("$dir\model.mtl", @('newmtl atlas', 'Kd 1 1 1', 'd 1', 'map_Kd texture.png'), $utf8)
    New-Atlas "$dir\texture.png"
}

Save-Model (New-Filter '+Y') "$OutDir\filtro_barro_0" 'filtro_barro_0'
Save-Model (New-Filter '+X') "$OutDir\filtro_barro_1" 'filtro_barro_1'
"OK -> $OutDir"
