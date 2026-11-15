# -*- coding: utf-8 -*-
"""Gera as skins exclusivas do '78 Lamborghini Countach da KI5 (tema GTA 6).

Uso:  python tools/build_countach_skins.py [pasta_de_saida]
Saida padrao: 42/media/textures/Vehicles

Variantes (dict VARIANTS la embaixo):
  ViceNeon  gradiente turquesa->roxo->magenta->laranja + listras que acendem com o farol
  Miami     turquesa na frente virando rosa no traseiro, sem listra (estilo Testarossa Miami)

Como funciona
-------------
A pintura base e o shell branco da KI5 remapeado por um gradiente frente->tras
(o UV do carro esta deitado no eixo X: bico na esquerda, traseira na direita).

As listras acendem porque os pixels delas viram zona de farol na MASCARA:
colZone19 (192,0,0) = "Lights L H" e colZone18 (64,0,0) = "Lights R H" no
media/shaders/vehicle.frag. O shader faz  col = mix(col, lights.rgb, lights.a * zona_ligada),
entao esses mesmos pixels recebem a cor neon na textura de LIGHTS com alpha 255:
com o farol ligado a listra aparece em brilho total; com ele quebrado/desligado, some.
Variante sem listra nao gera mask/lights -- usa as texturas originais da KI5.

Nunca pintamos sobre as zonas de luz originais nem sobre as zonas de vidro
(NOPAINT), para nao estragar farois, lanternas e reflexo das janelas.

CY = 395.5 e o eixo de simetria do UV (medido comparando a textura com ela mesma
espelhada); por isso cada listra e desenhada em par, uma de cada lado do carro.
"""
from PIL import Image
import numpy as np, os, sys

SRC = r"C:\Program Files (x86)\Steam\steamapps\workshop\content\108600\3726526329\mods\78lamboCountach\common\media\textures\Vehicles"
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "42", "media", "textures", "Vehicles")
SCALE = 2                      # 512 -> 1024
CY = 395.5                     # eixo de simetria do UV (medido)

PINK = (255, 45, 150)
CYAN = (40, 240, 255)

VARIANTS = {
    "ViceNeon": {
        "grad": [(30,  (0x1E, 0xD8, 0xE6)),
                 (120, (0x5B, 0x2B, 0xE0)),
                 (215, (0xFF, 0x2D, 0x7E)),
                 (320, (0xFF, 0x5E, 0x3A))],
        "lref": 232.0,
        # (distancia do eixo CY, meia-largura, x inicial, x final, cor)
        "stripes": [(13.0, 3.0, 42, 334, PINK),
                    (20.5, 1.2, 42, 334, PINK),
                    (76.0, 2.5, 40, 334, CYAN)],
    },
    "Miami": {
        # turquesa segura ate a porta, vira rosa no para-lama traseiro
        "grad": [(30,  (0x3C, 0xC4, 0xDB)),
                 (160, (0x3C, 0xC4, 0xDB)),
                 (262, (0xED, 0x2E, 0x9A)),
                 (340, (0xED, 0x2E, 0x9A))],
        "lref": 228.0,
        "stripes": [],
    },
    "MiamiGlow": {
        # mesma pintura da Miami, com um friso duplo na lateral que acende com o farol.
        "grad": [(30,  (0x3C, 0xC4, 0xDB)),
                 (160, (0x3C, 0xC4, 0xDB)),
                 (262, (0xED, 0x2E, 0x9A)),
                 (340, (0xED, 0x2E, 0x9A))],
        "lref": 228.0,
        # gradiente do friso = o da pintura ao contrario: rosa sobre o turquesa da
        # frente, turquesa sobre o rosa da traseira, sempre contrastando com a chapa.
        "stripe_grad": [(30,  (0xFF, 0x3F, 0xB4)),
                        (160, (0xFF, 0x3F, 0xB4)),
                        (262, (0x5A, 0xF0, 0xFF)),
                        (340, (0x5A, 0xF0, 0xFF))],
        "stripes": [(76.0, 2.5, 40, 334, None),
                    (68.0, 0.9, 40, 334, None)],
    },
}

# Zonas da mascara em que nunca pintamos: as zonas de luz (colZone18-25) e as de
# vidro (colZone7-12). Capo/tampa/portas/paralamas SAO chapa e podem ser pintados.
NOPAINT = [(64, 0, 0), (192, 0, 0), (0, 192, 0), (0, 64, 0), (128, 64, 0), (128, 192, 0),
           (192, 192, 192), (64, 64, 64),
           (0, 128, 128), (128, 128, 0), (128, 0, 128), (0, 0, 128), (128, 0, 0), (0, 128, 0)]
TOL = 3


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def gradient_row(grad, width):
    g = np.zeros((width, 3), dtype=np.float32)
    for x in range(width):
        if x <= grad[0][0]:
            c = grad[0][1]
        elif x >= grad[-1][0]:
            c = grad[-1][1]
        else:
            for i in range(len(grad) - 1):
                x0, c0 = grad[i]; x1, c1 = grad[i + 1]
                if x0 <= x <= x1:
                    c = lerp(c0, c1, (x - x0) / (x1 - x0)); break
        g[x] = c
    return g


def stripe_coverage(stripes, H, W, scale, gradmap=None):
    """mapas de cobertura, um por lado do carro (metade de cima = L, de baixo = R).

    Cor None na listra = usa gradmap (o gradiente da listra) naquele pixel."""
    ys = np.arange(H)[:, None].astype(np.float32)
    xs = np.arange(W)[None, :]
    up = np.zeros((H, W), np.float32); dn = np.zeros((H, W), np.float32)
    col = np.zeros((H, W, 3), np.float32)
    for off, hw, x0, x1, c in stripes:
        src = gradmap if c is None else np.broadcast_to(np.array(c, np.float32), (H, W, 3))
        for sgn, acc in ((-1, up), (1, dn)):
            cy = (CY + sgn * off) * scale
            cov = np.clip(hw * scale + 0.5 - np.abs(ys - cy), 0, 1)
            cov = cov * ((xs >= x0 * scale) & (xs <= x1 * scale))
            acc[:] = np.maximum(acc, cov)
            hit = cov > 0
            col[hit] = src[hit]
    return up, dn, col


def build(tag, cfg, nopaint, H, W):
    sgrad = None
    if cfg.get("stripe_grad"):
        g = np.repeat(gradient_row(cfg["stripe_grad"], 512), SCALE, axis=0)[:W]
        sgrad = np.broadcast_to(g[None, :, :], (H, W, 3))
    up, dn, scol = stripe_coverage(cfg["stripes"], H, W, SCALE, sgrad)
    up[nopaint] = 0; dn[nopaint] = 0
    cov = np.maximum(up, dn)

    grad = np.repeat(gradient_row(cfg["grad"], 512), SCALE, axis=0)[:W]
    gradmap = np.broadcast_to(grad[None, :, :], (H, W, 3))

    for suffix, src in (("", "Vehicles_78lamboCountach_Shell_biancoPoloPark.png"),
                        ("S", "Vehicles_78lamboCountachS_Shell_biancoPoloPark.png")):
        base = Image.open(os.path.join(SRC, src)).convert("RGB").resize((W, H), Image.LANCZOS)
        arr = np.asarray(base, np.float32)
        L = (0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2])[:, :, None]
        shell = np.clip(gradmap * (L / cfg["lref"]), 0, 255)
        # um fio do shading original (brilho/sujeira) por cima da cor chapada
        shell = np.clip(shell * 0.92 + arr * 0.08, 0, 255)
        if cfg["stripes"]:
            paint = np.clip(np.array(scol) * 0.88 + 30, 0, 255)   # listra como pintura
            c3 = cov[:, :, None]
            shell = shell * (1 - c3) + paint * c3
        name = "Vehicles_78lamboCountach%s_Shell_REFZ_%s.png" % (suffix, tag)
        Image.fromarray(shell.astype(np.uint8)).convert("RGB").save(os.path.join(OUT, name))
        print("shell ->", name)

    if not cfg["stripes"]:
        print("  (sem listra: usa a mask/lights originais da KI5)")
        return

    # mascara: os pixels da listra viram zona de farol (L em cima, R embaixo)
    m = np.asarray(Image.open(os.path.join(SRC, "Vehicles_78lamboCountach_Mask.png")).convert("RGB")
                   .resize((W, H), Image.NEAREST), np.uint8).copy()
    m[up > 0.5] = (192, 0, 0)      # colZone19 Lights L H
    m[dn > 0.5] = (64, 0, 0)       # colZone18 Lights R H
    Image.fromarray(m, "RGB").save(os.path.join(OUT, "Vehicles_78lamboCountach_REFZ_%s_mask.png" % tag))

    # lights: os mesmos pixels levam a cor neon com alpha cheio
    l = np.asarray(Image.open(os.path.join(SRC, "Vehicles_78lamboCountach_Lights.png")).convert("RGBA")
                   .resize((W, H), Image.NEAREST), np.uint8).copy()
    sel = cov > 0.5
    glow = np.clip(np.array(scol), 0, 255).astype(np.uint8)
    for ch in range(3):
        l[:, :, ch][sel] = glow[:, :, ch][sel]
    l[:, :, 3][sel] = 255
    Image.fromarray(l, "RGBA").save(os.path.join(OUT, "Vehicles_78lamboCountach_REFZ_%s_lights.png" % tag))
    print("  mask/lights ok, pixels de listra:", int(sel.sum()))


def main():
    mask512 = np.asarray(Image.open(os.path.join(SRC, "Vehicles_78lamboCountach_Mask.png")).convert("RGB"),
                         np.int16)
    nopaint512 = np.zeros(mask512.shape[:2], bool)
    for z in NOPAINT:
        nopaint512 |= np.all(np.abs(mask512 - np.array(z, np.int16)) <= TOL, axis=2)
    H = W = 512 * SCALE
    nopaint = np.asarray(Image.fromarray((nopaint512 * 255).astype(np.uint8))
                         .resize((W, H), Image.NEAREST)) > 127
    only = sys.argv[2] if len(sys.argv) > 2 else None
    for tag, cfg in VARIANTS.items():
        if only and only != tag:
            continue
        print("==", tag)
        build(tag, cfg, nopaint, H, W)


main()
