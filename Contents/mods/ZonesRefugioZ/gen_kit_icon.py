#!/usr/bin/env python3
"""Gera o icone do item Kit de Banca (media/textures/Item_ZRZStallKit.png). Arte original.

Uma trouxa de lona com toldo listrado dobrado por cima, amarrada com corda.
Desenhado em 4x e reduzido (antialias). Uso: python gen_kit_icon.py (precisa de pillow).
"""
import pathlib

from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE / "42" / "media" / "textures" / "Item_ZRZStallKit.png"
S = 4
W = 32 * S


def p(*pts):
    return [(x * S, y * S) for x, y in pts]


def main():
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    outline = (34, 30, 26, 255)
    # lona (trouxa)
    d.rounded_rectangle([3 * S, 13 * S, 29 * S, 28 * S], radius=4 * S, fill=(126, 112, 82, 255), outline=outline, width=S)
    d.line(p((5, 20), (27, 20)), fill=(98, 86, 62, 255), width=S)
    # toldo listrado dobrado por cima
    top = p((4, 13), (8, 5), (24, 5), (28, 13))
    d.polygon(top, fill=(236, 230, 214, 255), outline=outline)
    for i, x in enumerate(range(8, 24, 4)):
        if i % 2 == 0:
            d.polygon(p((x, 5), (x + 4, 5), (x + 4 + (x - 6) * 0.25 + 1, 13), (x + (x - 8) * 0.25 + 0.5, 13)),
                      fill=(196, 58, 52, 255))
    d.line(p((4, 13), (28, 13)), fill=outline, width=S)
    d.polygon(top, outline=outline)
    # corda
    d.line(p((11, 12), (11, 28)), fill=(200, 170, 110, 255), width=2 * S)
    d.line(p((21, 12), (21, 28)), fill=(200, 170, 110, 255), width=2 * S)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.resize((32, 32), Image.LANCZOS).save(OUT)
    print("ok", OUT)


if __name__ == "__main__":
    main()
