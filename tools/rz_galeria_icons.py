#!/usr/bin/env python3
"""Gera os icones de item do RZ_Galeria (64x64, arte propria em pixels).

  Item_RZGaleriaTela.png     tela em branco (chassi de madeira + tecido cru)
  Item_RZGaleriaQuadro.png   quadro pintado (moldura + paisagem com sol)

Uso: python tools/rz_galeria_icons.py
"""
import pathlib

from PIL import Image, ImageDraw

OUT = pathlib.Path(__file__).resolve().parents[1] / "Contents" / "mods" / "RZ_Galeria" / "42" / "media" / "textures"
S = 4  # cada "pixel" da arte = 4 px (grade de 16x16)

WOOD_D, WOOD, WOOD_L = (74, 46, 26), (122, 80, 44), (160, 112, 64)
CLOTH, CLOTH_S = (236, 228, 206), (206, 196, 170)
OUTLINE = (30, 24, 20)


def px(d, x, y, c, w=1, h=1):
    d.rectangle((x * S, y * S, (x + w) * S - 1, (y + h) * S - 1), fill=c + (255,))


def tela():
    im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    px(d, 1, 1, OUTLINE, 14, 14)
    px(d, 2, 2, WOOD, 12, 12)
    px(d, 3, 3, CLOTH, 10, 10)
    px(d, 3, 12, CLOTH_S, 10, 1)      # sombra do tecido
    px(d, 12, 3, CLOTH_S, 1, 10)
    px(d, 2, 2, WOOD_L, 12, 1)        # luz no chassi
    px(d, 2, 13, WOOD_D, 12, 1)
    return im


def quadro():
    im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    px(d, 1, 1, OUTLINE, 14, 14)
    px(d, 2, 2, (176, 130, 52), 12, 12)       # moldura dourada
    px(d, 2, 2, (214, 170, 80), 12, 1)
    px(d, 2, 13, (120, 84, 32), 12, 1)
    px(d, 3, 3, (52, 96, 170), 10, 6)         # ceu
    px(d, 3, 9, (120, 178, 74), 10, 2)        # campo
    px(d, 3, 11, (46, 98, 58), 10, 2)
    px(d, 9, 4, (236, 196, 64), 2, 2)         # sol
    px(d, 4, 7, (86, 84, 92), 3, 2)           # morro
    px(d, 5, 6, (86, 84, 92), 1, 1)
    return im


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    tela().save(OUT / "Item_RZGaleriaTela.png")
    quadro().save(OUT / "Item_RZGaleriaQuadro.png")
    print("icones gravados em", OUT)


if __name__ == "__main__":
    main()
