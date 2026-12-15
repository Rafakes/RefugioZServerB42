#!/usr/bin/env python3
"""Gera os simbolos do comercio do jogador (pinos do mapa). Arte original do projeto.

O pino do mapa e montado em camadas pelo Lua (ZRZ_CommerceMap.lua), como o dos postos:

  Outposts/plate_<estado>.png    moldura (reaproveitada dos postos, gen_outpost_icons.py)
                                 free = lote vago, owned = loja de outro jogador, mine = sua loja
  Commerce/glyph_<tipo>.png      simbolo do tipo de ponto, mascara branca

  tipo      simbolo
  shop      fachada com toldo           (loja)
  service   martelo e chave             (oficina; mesmo desenho de "tools" dos postos)
  trade     duas setas trocando         (posto de troca)
  food      garfo e faca                (restaurante; mesmo desenho de "food" dos postos)

Uso: python gen_commerce_icons.py
Requisitos: pip install pillow. Usa as primitivas de gen_outpost_icons.py / gen_ui_icons.py.
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import gen_outpost_icons as O  # noqa: E402

OUT = O.UI / "Commerce"


def shop(c):       # fachada com toldo listrado e porta
    c.poly([(2.5, 9.5), (5, 3.5), (19, 3.5), (21.5, 9.5)])
    for x in (7.5, 12, 16.5):
        c.line([(x - 0.6, 3.8), (x - 1.4, 9.2)], 1.1, erase=True)
    for x in (4.8, 9.6, 14.4, 19.2):
        c.dot((x, 9.6), 2.4)
    c.rrect(4.5, 11.2, 19.5, 20.5, 0.8)
    c.rrect(10.2, 14.2, 13.8, 20.6, 0.4, erase=True)
    c.rrect(15.2, 13.6, 18, 16.4, 0.3, erase=True)


def trade(c):      # duas setas em sentidos opostos
    c.line([(4, 8.5), (17.5, 8.5)], 2.2)
    c.poly([(16, 4.5), (21, 8.5), (16, 12.5)])
    c.line([(20, 15.5), (6.5, 15.5)], 2.2)
    c.poly([(8, 11.5), (3, 15.5), (8, 19.5)])


GLYPHS = {"shop": shop, "service": O.tools, "trade": trade, "food": O.food}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    size = round(O.SIZE * 0.58)
    for kind, fn in GLYPHS.items():
        mask = O.G.render(fn).resize((size, size), O.Image.LANCZOS)
        O.tinted(mask, O.WHITE).save(OUT / f"glyph_{kind}.png")
    print(f"{len(GLYPHS)} simbolos gerados em {OUT}")


if __name__ == "__main__":
    main()
