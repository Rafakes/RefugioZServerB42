#!/usr/bin/env python3
"""Trofeus do top 3 no chat (RefugioZChat): taca em ouro, prata e bronze com o numero do lugar
dentro, feitos para ficar legiveis do tamanho de uma linha de texto (16 a 24 px).

Arte propria: formas e algarismos desenhados aqui (sem fonte de terceiros).
Saida: Contents/mods/RefugioZChat/42/media/ui/RefugioZChat/rank_<1|2|3>_<24|48>.png

Requisitos: pip install pillow. Uso: python gen_chat_rank.py
"""
import pathlib

from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[4]
OUT = ROOT / "Contents/mods/RefugioZChat/42/media/ui/RefugioZChat"
U = 64          # desenho em unidades de 0..64
SS = 16         # supersample

METALS = {  # corpo, sombra, luz
    1: ((232, 182, 60), (160, 112, 24), (255, 226, 130)),
    2: ((190, 198, 210), (118, 126, 140), (236, 240, 246)),
    3: ((206, 130, 74), (132, 76, 40), (240, 176, 124)),
}
INK = (34, 26, 22)          # numero e contorno
OL = 2.6                    # espessura do contorno (unidades)


def P(x, y):
    return (round(x * SS), round(y * SS))


def W(w):
    return max(1, round(w * SS))


def stroke(d, seq, color, w):
    """Traco com pontas redondas."""
    seq = [P(*p) for p in seq]
    d.line(seq, fill=color, width=W(w), joint="curve")
    r = W(w) / 2
    for (x, y) in (seq[0], seq[-1]):
        d.ellipse((x - r, y - r, x + r, y + r), fill=color)


def arc_pts(cx, cy, rx, ry, a0, a1, n=24):
    import math
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


# Algarismos em grade 0..1 (x) por 0..1 (y), desenhados com traco grosso.
DIGITS = {
    1: [[(0.25, 0.22), (0.55, 0.0), (0.55, 1.0)], [(0.22, 1.0), (0.85, 1.0)]],
    2: [arc_pts(0.5, 0.28, 0.36, 0.28, 200, 380, 16) + [(0.14, 1.0), (0.88, 1.0)]],
    3: [arc_pts(0.48, 0.25, 0.34, 0.25, 205, 450, 16),
        arc_pts(0.48, 0.73, 0.38, 0.27, 270, 515, 16)],
}


def trophy(place):
    body, dark, light = METALS[place]
    img = Image.new("RGBA", (U * SS, U * SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # alcas (contorno escuro e metal por cima)
    for side in (-1, 1):
        cx = 32 + side * 23
        a0, a1 = (90, 270) if side < 0 else (-90, 90)
        seq = arc_pts(cx, 17, 7, 9, a0, a1, 20)
        stroke(d, seq, INK, 4.6 + OL)
        stroke(d, seq, dark, 4.6)

    # taca grande: topo reto, fundo arredondado (o numero mora aqui)
    cup = [(7, 2), (57, 2), (57, 18)] + arc_pts(32, 18, 25, 25, 0, 180, 32) + [(7, 18)]
    d.polygon([P(*p) for p in cup], fill=INK)
    inner = [(9.6, 4.6), (54.4, 4.6), (54.4, 18)] + arc_pts(32, 18, 22.4, 22.4, 0, 180, 32) + [(9.6, 18)]
    d.polygon([P(*p) for p in inner], fill=body)
    shade = [(46, 4.6), (54.4, 4.6), (54.4, 18)] + arc_pts(32, 18, 22.4, 22.4, 0, 60, 12) + [(47, 26)]
    d.polygon([P(*p) for p in shade], fill=dark)
    stroke(d, [(13.5, 8), (13.5, 19)], light, 2.8)

    # haste e base (baixas, para sobrar altura para a taca)
    d.polygon([P(*p) for p in [(27, 42), (37, 42), (36, 52), (28, 52)]], fill=INK)
    d.polygon([P(*p) for p in [(29.2, 43), (34.8, 43), (34, 51), (30, 51)]], fill=dark)
    d.rounded_rectangle((P(16, 51), P(48, 62)), radius=W(3), fill=INK)
    d.rounded_rectangle((P(18.6, 53.6), P(45.4, 59.4)), radius=W(1.6), fill=body)

    # numero dentro da taca, grande
    x0, y0, w, h = 21.5, 7.5, 21, 27
    for seq in DIGITS[place]:
        stroke(d, [(x0 + x * w, y0 + y * h) for (x, y) in seq], INK, 6.0)
    return img


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for place in (1, 2, 3):
        big = trophy(place)
        for size in (24, 48):
            big.resize((size, size), Image.LANCZOS).save(OUT / f"rank_{place}_{size}.png", optimize=True)
            print("ok", OUT.relative_to(ROOT) / f"rank_{place}_{size}.png")


if __name__ == "__main__":
    main()
