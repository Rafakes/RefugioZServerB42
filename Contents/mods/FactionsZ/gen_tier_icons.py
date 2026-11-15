"""Gera os emblemas das ligas do Factions Z (arte propria, desenhada por script).

Saida: 42/media/ui/FactionsZ/tier_<id>_<16|24|48>.png  (ids em FactionsZ.League.tiers)

Cada liga tem COR e FORMA proprias (nao depende so de cor):
  brass     escudo liso
  bronze    escudo + 1 divisa
  silver    escudo + 2 divisas
  gold      escudo + 3 divisas + coroa
  platinum  escudo alado + estrela
  diamond   escudo alado + gema facetada + brilho

Uso:  python gen_tier_icons.py            (requer: pip install pillow)
"""
import math
import pathlib

from PIL import Image, ImageDraw, ImageFilter

OUT = pathlib.Path(__file__).resolve().parent / "42" / "media" / "ui" / "FactionsZ"
SS = 8                  # supersampling: desenha em 8x e reduz
BASE = 48               # tamanho de projeto
CANVAS = BASE * SS

# (id, cor clara, cor escura, cor de brilho)
TIERS = [
    ("brass",    (214, 170, 84),  (120, 84, 34),   (255, 230, 160)),
    ("bronze",   (214, 130, 76),  (110, 56, 28),   (255, 200, 150)),
    ("silver",   (214, 220, 230), (98, 106, 122),  (255, 255, 255)),
    ("gold",     (255, 214, 72),  (160, 104, 12),  (255, 244, 170)),
    ("platinum", (120, 226, 230), (36, 112, 124),  (220, 255, 255)),
    ("diamond",  (120, 190, 255), (36, 70, 190),   (235, 248, 255)),
]


def P(x, y):
    """Coordenada de projeto (0..48) -> pixel do canvas supersampled."""
    return (x * SS, y * SS)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def shield_points():
    # topo reto levemente curvo, laterais descendo e ponta no fundo
    pts = [(10, 8), (24, 4), (38, 8), (38, 26)]
    # lado direito curvando ate a ponta
    for i in range(1, 8):
        t = i / 8
        pts.append((38 - 14 * t - 4 * math.sin(t * math.pi) * 0.0, 26 + 17 * t * t + 2 * t))
    pts.append((24, 45))
    for i in range(7, 0, -1):
        t = i / 8
        pts.append((10 + 14 * t + 4 * math.sin(t * math.pi) * 0.0, 26 + 17 * t * t + 2 * t))
    pts.append((10, 26))
    return pts


def gradient_layer(color_top, color_bottom, mask):
    layer = Image.new("RGBA", (CANVAS, CANVAS))
    px = layer.load()
    for y in range(CANVAS):
        c = lerp(color_top, color_bottom, y / CANVAS)
        for x in range(CANVAS):
            px[x, y] = c + (255,)
    layer.putalpha(mask)
    return layer


def draw_wings(img, light, dark, glow):
    d = ImageDraw.Draw(img)
    for side in (-1, 1):
        cx = 24 + side * 14
        pts = [
            (24 + side * 13, 14),
            (24 + side * 23, 8),
            (24 + side * 22, 14),
            (24 + side * 20, 17),
            (24 + side * 21, 22),
            (24 + side * 17, 22),
            (24 + side * 17, 27),
            (24 + side * 13, 26),
        ]
        d.polygon([P(*p) for p in pts], fill=lerp(light, dark, 0.35) + (255,), outline=dark + (255,))
        d.line([P(*pts[1]), P(*pts[4])], fill=glow + (200,), width=SS)


def draw_chevron(d, cy, light, dark, glow):
    w = 9
    pts = [(24 - w, cy), (24, cy - 5), (24 + w, cy), (24 + w, cy + 3), (24, cy - 2), (24 - w, cy + 3)]
    d.polygon([P(*p) for p in pts], fill=glow + (255,), outline=dark + (255,))


def draw_crown(d, light, dark, glow):
    pts = [(16, 12), (18, 7), (21, 10), (24, 5), (27, 10), (30, 7), (32, 12)]
    d.polygon([P(*p) for p in pts], fill=glow + (255,), outline=dark + (255,))
    d.rectangle([P(16, 12), P(32, 14)], fill=glow + (255,), outline=dark + (255,))


def draw_star(d, cx, cy, r, glow, dark):
    pts = []
    for i in range(10):
        ang = -math.pi / 2 + i * math.pi / 5
        rad = r if i % 2 == 0 else r * 0.42
        pts.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    d.polygon([P(*p) for p in pts], fill=glow + (255,), outline=dark + (255,))


def draw_gem(d, glow, light, dark):
    # gema facetada: topo, cintura, ponta
    top = [(17, 19), (21, 15), (27, 15), (31, 19)]
    waist_l, waist_r, tip = (17, 19), (31, 19), (24, 34)
    d.polygon([P(*p) for p in [top[0], top[1], top[2], top[3], tip]], fill=lerp(light, glow, 0.35) + (255,), outline=dark + (255,))
    d.polygon([P(*p) for p in [waist_l, (24, 19), tip]], fill=lerp(light, dark, 0.25) + (255,))
    d.polygon([P(*p) for p in [(24, 19), waist_r, tip]], fill=lerp(light, dark, 0.55) + (255,))
    d.polygon([P(*p) for p in [top[0], top[1], (24, 19)]], fill=glow + (255,))
    d.line([P(*p) for p in [top[0], top[1], top[2], top[3], tip, top[0]]], fill=dark + (255,), width=SS)


def render(tier_id, light, dark, glow):
    img = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))

    if tier_id in ("platinum", "diamond"):
        draw_wings(img, light, dark, glow)

    pts = [P(*p) for p in shield_points()]
    mask = Image.new("L", (CANVAS, CANVAS), 0)
    ImageDraw.Draw(mask).polygon(pts, fill=255)
    img.alpha_composite(gradient_layer(light, dark, mask))

    d = ImageDraw.Draw(img)
    # aro escuro e filete claro interno
    d.line(pts + [pts[0]], fill=dark + (255,), width=2 * SS)
    inner = Image.new("L", (CANVAS, CANVAS), 0)
    ImageDraw.Draw(inner).polygon(pts, fill=255)
    inner = inner.filter(ImageFilter.MinFilter(5 * SS | 1))
    ring = Image.new("RGBA", (CANVAS, CANVAS), glow + (0,))
    ring.putalpha(inner.point(lambda v: 90 if v else 0))
    img.alpha_composite(ring)
    d = ImageDraw.Draw(img)

    chevrons = {"bronze": 1, "silver": 2, "gold": 3}.get(tier_id, 0)
    for i in range(chevrons):
        draw_chevron(d, 33 - i * 6 + (0 if chevrons == 3 else 2), light, dark, glow)
    if tier_id == "gold":
        draw_crown(d, light, dark, glow)
    if tier_id == "platinum":
        draw_star(d, 24, 25, 9, glow, dark)
    if tier_id == "diamond":
        draw_gem(d, glow, light, dark)

    # reflexo no topo do escudo
    hl = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    ImageDraw.Draw(hl).polygon([P(12, 9), P(24, 5.5), P(24, 12), P(12, 15)], fill=(255, 255, 255, 46))
    hl_masked = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    hl_masked.paste(hl, (0, 0), mask)
    img.alpha_composite(hl_masked)
    return img


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    sheet = Image.new("RGBA", (len(TIERS) * 112, 112), (28, 28, 32, 255))
    for i, (tid, light, dark, glow) in enumerate(TIERS):
        big = render(tid, light, dark, glow)
        for size in (48, 24, 16):
            small = big.resize((size, size), Image.LANCZOS)
            small.save(OUT / f"tier_{tid}_{size}.png")
        sheet.alpha_composite(big.resize((96, 96), Image.LANCZOS), (i * 112 + 8, 8))
    sheet.save(OUT.parents[3] / "tier_preview.png")   # fora de media/: nao vai no pacote
    print("emblemas em", OUT)


if __name__ == "__main__":
    main()
