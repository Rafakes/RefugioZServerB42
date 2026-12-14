#!/usr/bin/env python3
"""Gera os icones dos postos (outposts) do Zones Refugio Z. Arte original do projeto.

O icone do MAPA e montado em camadas pelo Lua (ZRZ_OutpostMap.lua), para que tipo e estado
combinem livremente:

  Outposts/plate_<estado>.png   moldura redonda, ja colorida        (free, owned, mine, contest)
  Outposts/glyph_<tipo>.png     simbolo do tipo, mascara branca      (9 tipos)
  Outposts/badge_<selo>.png     selo de canto                        (danger, contest, mine)

  estado    moldura                              quer dizer
  free      cinza, tracejada                     sem dono, pode ser reivindicado
  owned     azul, continua                       de outra faccao
  mine      verde, dupla + selo de bandeira      da sua faccao
  contest   amarela, em segmentos + selo         integridade baixa, aceita lances
  (selo vermelho "!" por cima de qualquer um = zumbis por perto)

Cada estado difere tambem na FORMA da moldura, nao so na cor (daltonismo).

Os paineis (Gerenciador, Loja, Painel do jogador) usam icones prontos de 48 px:
  Manager/<tipo>_free.png | _active.png | _danger.png

Uso: python gen_outpost_icons.py [--sheet folha.png]
Requisitos: pip install pillow. Reaproveita as primitivas de .claude/skills/refugioz-ui/scripts/gen_ui_icons.py.
"""
import argparse
import math
import pathlib
import sys

from PIL import Image, ImageChops, ImageDraw

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parents[2]
sys.path.insert(0, str(REPO / ".claude" / "skills" / "refugioz-ui" / "scripts"))
import gen_ui_icons as G  # noqa: E402  (Canvas: grade de 24 unidades, mascara branca)

UI = HERE / "42" / "media" / "ui" / "ZonesRefugioZ"
MAP_DIR = UI / "Outposts"
PANEL_DIR = UI / "Manager"

SIZE = 96          # textura do mapa (desenhada a 28-40 px na tela)
BADGE = 48         # selo de canto
PANEL = 48         # icone pronto dos paineis
SS = 4             # supersampling das molduras

DARK = (26, 26, 31)
GRAY = (184, 184, 189)
BLUE = (92, 158, 242)
GREEN = (92, 199, 107)
YELLOW = (242, 199, 64)
RED = (242, 71, 66)
WHITE = (255, 255, 255)

TYPES = ["fuel", "food", "medical", "ammo", "workshop", "agriculture", "materials", "tools", "fishing"]


# ---- simbolos por tipo (grade de 24) ------------------------------------------------------------

def food(c):       # garfo e faca
    for x in (5.5, 8, 10.5):
        c.line([(x, 4), (x, 9.5)], 1.5)
    c.line([(5.5, 9.5), (8, 12), (10.5, 9.5)], 1.8)
    c.line([(8, 12), (8, 20)], 2.2)
    c.poly([(14.6, 3.6), (18.6, 6.2), (18.6, 13.4), (14.6, 13.4)])
    c.line([(15.7, 13), (15.7, 20)], 2.2)


def medical(c):    # cruz
    c.rrect(9.2, 3.5, 14.8, 20.5, 1.2)
    c.rrect(3.5, 9.2, 20.5, 14.8, 1.2)


def ammo(c):       # tres cartuchos
    for x in (6, 12, 18):
        c.poly([(x - 2.3, 9.6), (x - 1.4, 5.6), (x, 3.6), (x + 1.4, 5.6), (x + 2.3, 9.6)])
        c.rrect(x - 2.3, 10.6, x + 2.3, 20.4, 0.5)
        c.line([(x - 2.6, 17.4), (x + 2.6, 17.4)], 0.9, erase=True)


def agriculture(c):  # broto
    c.line([(12, 20), (12, 10.5)], 2.2)
    c.poly([(12, 13.6), (6.2, 13.2), (3.8, 7.2), (9.6, 7.6)])
    c.poly([(12, 11), (13.6, 5), (19.8, 3.8), (19, 10)])
    c.line([(5.5, 20.4), (18.5, 20.4)], 2)


def materials(c):  # pilha de blocos
    c.rrect(2.8, 14, 11.4, 20.4, 1)
    c.rrect(12.6, 14, 21.2, 20.4, 1)
    c.rrect(7.7, 6.4, 16.3, 12.8, 1)


def tools(c):      # martelo e chave cruzados
    G.wrench(c)
    c.line([(18.6, 18.6), (9.4, 9.4)], 5.0, erase=True)
    c.line([(18.6, 18.6), (9.4, 9.4)], 2.8)
    c.poly([(3.6, 8.6), (8.6, 3.6), (11.6, 6.6), (6.6, 11.6)])


def fishing(c):    # peixe
    body = []
    for i in range(0, 360, 6):
        t = math.radians(i)
        body.append((10.2 + 7.2 * math.cos(t), 12 + 4.6 * math.sin(t)))
    c.poly(body)
    c.poly([(15.6, 12), (21.4, 7.2), (21.4, 16.8)])
    c.dot((6.6, 10.8), 1.15, erase=True)


GLYPHS = {
    "fuel": G.fuel, "food": food, "medical": medical, "ammo": ammo, "workshop": G.car,
    "agriculture": agriculture, "materials": materials, "tools": tools, "fishing": fishing,
}


def glyph_mask(kind, size):
    return G.render(GLYPHS[kind]).resize((size, size), Image.LANCZOS)


def tinted(mask, rgb):
    out = Image.new("RGBA", mask.size, rgb + (0,))
    out.putalpha(mask)
    return out


# ---- molduras -------------------------------------------------------------------------------------

def plate(state, size=SIZE):
    n = size * SS
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = n / 2
    color = {"free": GRAY, "owned": BLUE, "mine": GREEN, "contest": YELLOW, "danger": RED}[state]

    def disc(r, fill):
        d.ellipse((c - r, c - r, c + r, c + r), fill=fill)

    outer = n * 0.490
    disc(outer, (0, 0, 0, 150))                 # contorno escuro: destaca do mapa claro
    ring_out, ring_in = n * 0.465, n * 0.385
    disc(ring_out, color + (255,))
    disc(ring_in, DARK + (242,))

    def cut(a0, a1):                            # abre um vao na moldura (volta a ser fundo escuro)
        d.pieslice((c - ring_out - 2, c - ring_out - 2, c + ring_out + 2, c + ring_out + 2), a0, a1, fill=(0, 0, 0, 150))
        d.ellipse((c - ring_in, c - ring_in, c + ring_in, c + ring_in), fill=DARK + (242,))

    if state == "free":                          # tracejada: 8 vaos
        for k in range(8):
            cut(k * 45 + 14, k * 45 + 31)
    elif state == "contest":                     # 4 segmentos
        for k in range(4):
            cut(k * 90 + 37, k * 90 + 53)
    elif state == "mine":                        # dupla: fio interno
        r = n * 0.345
        d.ellipse((c - r, c - r, c + r, c + r), outline=color + (255,), width=round(n * 0.014))
    return img.resize((size, size), Image.LANCZOS)


def badge(kind, size=BADGE):
    n = size * SS
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = n / 2
    fill = {"danger": RED, "contest": YELLOW, "mine": GREEN}[kind]
    d.ellipse((c - n * 0.49, c - n * 0.49, c + n * 0.49, c + n * 0.49), fill=DARK + (255,))
    d.ellipse((c - n * 0.42, c - n * 0.42, c + n * 0.42, c + n * 0.42), fill=fill + (255,))
    img = img.resize((size, size), Image.LANCZOS)

    cv = G.Canvas()
    if kind == "danger":                         # exclamacao
        cv.line([(12, 5.5), (12, 13.5)], 3.2)
        cv.dot((12, 18.4), 2.0)
        ink = WHITE
    elif kind == "contest":                      # espadas cruzadas
        cv.line([(6, 6), (17, 17)], 2.4)
        cv.line([(18, 6), (7, 17)], 2.4)
        cv.line([(13.4, 18.6), (18.6, 13.4)], 2.2)
        cv.line([(10.6, 18.6), (5.4, 13.4)], 2.2)
        ink = DARK
    else:                                        # bandeira
        cv.line([(7.5, 5), (7.5, 19.5)], 2.4)
        cv.poly([(8.4, 5.2), (18.2, 8.4), (8.4, 12.2)])
        ink = WHITE
    inner = round(size * 0.74)
    g = tinted(cv.done().resize((inner, inner), Image.LANCZOS), ink)
    off = (size - inner) // 2
    img.alpha_composite(g, (off, off))
    return img


def compose(kind, state, size, glyph_rgb=WHITE, corner=None):
    """Icone pronto (paineis e folha de revisao): moldura + simbolo + selo opcional."""
    base = plate(state, SIZE)
    inner = round(SIZE * 0.58)
    g = tinted(glyph_mask(kind, inner), glyph_rgb)
    off = (SIZE - inner) // 2
    base.alpha_composite(g, (off, off))
    if corner:
        b = badge(corner, round(SIZE * 0.42))
        base.alpha_composite(b, (SIZE - b.width, 0))
    return base.resize((size, size), Image.LANCZOS)


def sheet(path):
    """Folha de revisao: cada tipo x cada estado do mapa, em 40 px (tamanho real) e 2x."""
    combos = [("free", None, GRAY), ("owned", None, WHITE), ("mine", "mine", WHITE),
              ("contest", "contest", WHITE), ("free", "danger", GRAY), ("mine", "danger", WHITE)]
    cell = 96
    out = Image.new("RGBA", (cell * len(TYPES), cell * len(combos) + 60), (96, 104, 88, 255))
    for col, kind in enumerate(TYPES):
        for row, (state, corner, rgb) in enumerate(combos):
            icon = compose(kind, state, 80, rgb, corner)
            out.alpha_composite(icon, (col * cell + 8, row * cell + 8))
        small = compose(kind, "mine", 40, WHITE, "danger")
        out.alpha_composite(small, (col * cell + 28, cell * len(combos) + 10))
    out.convert("RGB").save(path)
    print("folha:", path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sheet", type=pathlib.Path, default=None)
    args = ap.parse_args()
    MAP_DIR.mkdir(parents=True, exist_ok=True)
    PANEL_DIR.mkdir(parents=True, exist_ok=True)

    count = 0
    for state in ("free", "owned", "mine", "contest"):
        plate(state).save(MAP_DIR / f"plate_{state}.png"); count += 1
    for kind in TYPES:
        size = round(SIZE * 0.58)
        tinted(glyph_mask(kind, size), WHITE).save(MAP_DIR / f"glyph_{kind}.png"); count += 1
    for kind in ("danger", "contest", "mine"):
        badge(kind).save(MAP_DIR / f"badge_{kind}.png"); count += 1

    for kind in TYPES:
        compose(kind, "free", PANEL, GRAY).save(PANEL_DIR / f"{kind}_free.png")
        compose(kind, "mine", PANEL, WHITE).save(PANEL_DIR / f"{kind}_active.png")
        compose(kind, "danger", PANEL, WHITE, "danger").save(PANEL_DIR / f"{kind}_danger.png")
        count += 3
    print(f"{count} icones gerados em {UI}")
    if args.sheet:
        sheet(args.sheet)


if __name__ == "__main__":
    main()
