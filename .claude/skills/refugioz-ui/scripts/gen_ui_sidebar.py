#!/usr/bin/env python3
"""Gera os icones da BARRA LATERAL do jogo (ISEquippedItem) no estilo do kit RZ_UIKit.

Saida: Contents/mods/RZ_UIKit/42/media/ui/RZUI/sidebar/<W>/<Nome>.png, para as 5 larguras do jogo
(48, 64, 80, 96, 128; altura = 0,75 x largura, igual ao vanilla). Usados por RZUI/Skin/Sidebar.lua.

Estilo: quadrado escuro arredondado (cores dos tokens `window` / `border`) com o desenho da funcao
por cima. Cada icone mantem a FORMA que o identifica no vanilla (coracao com pulso, martelo e
esquadro, tijolos com colher, armario, lupa, ovelha na plataforma, mapa dobrado, CLIENT / ADMIN,
caixa, espadas), mas em desenho plano do kit:
  - Off (fechado): desenho cinza (`label`), detalhe apagado (`dim`).
  - On (aberto):   quadrado mais claro (`hover`), desenho branco (`text`), UM detalhe vermelho
                   (`accent`) e a linha vermelha de 2 px na base, como a aba ativa.
  - Modos do mobiliario (pegar, colocar, girar, desmontar, reparar): armario + selo verde (`good`,
    cor de estado com o simbolo junto).
Arte original do projeto. As cores repetem RZUI/Tokens.lua (mude la e aqui juntos).

Uso: python gen_ui_sidebar.py [--sheet arquivo.png]
"""
import argparse
import math
import pathlib

from PIL import Image, ImageDraw, ImageFont

REPO = pathlib.Path(__file__).resolve().parents[4]
OUT = REPO / "Contents" / "mods" / "RZ_UIKit" / "42" / "media" / "ui" / "RZUI" / "sidebar"
WIDTHS = (48, 64, 80, 96, 128)
UW, UH = 48, 36     # grade de desenho (unidades); escala = W / 48
SS = 8              # supersampling


def rgba(r, g, b, a=1.0):
    return (round(r * 255), round(g * 255), round(b * 255), round(a * 255))


# tokens (RZUI/Tokens.lua)
C = {
    "window": rgba(0.10, 0.10, 0.12, 0.94),
    "hover": rgba(0.20, 0.20, 0.23, 0.96),
    "border": rgba(0.28, 0.28, 0.31),
    "label": rgba(0.72, 0.72, 0.75),
    "text": rgba(0.94, 0.94, 0.95),
    "dim": rgba(0.50, 0.50, 0.54),
    "accent": rgba(0.82, 0.14, 0.18),
    "good": rgba(0.36, 0.78, 0.42),
}

FONT_FILES = ["C:/Windows/Fonts/segoeuib.ttf", "C:/Windows/Fonts/arialbd.ttf",
              "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"]


class Pen:
    """Desenha em unidades da grade 48x36 numa imagem supersampled."""

    def __init__(self, w):
        self.k = w / UW * SS
        self.img = Image.new("RGBA", (round(UW * self.k), round(UH * self.k)), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)

    def p(self, x, y):
        return (x * self.k, y * self.k)

    def pts(self, pts):
        return [self.p(*q) for q in pts]

    def rrect(self, x0, y0, x1, y1, r, fill=None, outline=None, w=1.0):
        self.d.rounded_rectangle((*self.p(x0, y0), *self.p(x1, y1)), radius=r * self.k, fill=fill,
                                 outline=outline, width=max(1, round(w * self.k)) if outline else 0)

    def rect(self, x0, y0, x1, y1, fill):
        self.d.rectangle((*self.p(x0, y0), *self.p(x1, y1)), fill=fill)

    def poly(self, pts, fill):
        self.d.polygon(self.pts(pts), fill=fill)

    def line(self, pts, w, fill, caps=True):
        self.d.line(self.pts(pts), fill=fill, width=max(1, round(w * self.k)), joint="curve")
        if caps:
            for q in (pts[0], pts[-1]):
                self.dot(q[0], q[1], w / 2, fill)

    def dot(self, x, y, r, fill):
        self.d.ellipse((*self.p(x - r, y - r), *self.p(x + r, y + r)), fill=fill)

    def ellipse(self, x0, y0, x1, y1, fill):
        self.d.ellipse((*self.p(x0, y0), *self.p(x1, y1)), fill=fill)

    def ring(self, x, y, r, w, fill):
        self.d.ellipse((*self.p(x - r, y - r), *self.p(x + r, y + r)), outline=fill, width=max(1, round(w * self.k)))

    def arc(self, x, y, r, a0, a1, w, fill):
        self.d.arc((*self.p(x - r, y - r), *self.p(x + r, y + r)), a0, a1, fill=fill, width=max(1, round(w * self.k)))

    def text(self, s, cx, cy, size, fill):
        font = None
        for f in FONT_FILES:
            if pathlib.Path(f).exists():
                font = ImageFont.truetype(f, round(size * self.k))
                break
        if font is None:
            font = ImageFont.load_default(round(size * self.k))
        self.d.text(self.p(cx, cy), s, font=font, fill=fill, anchor="mm")

    def done(self, w):
        return self.img.resize((w, round(w * 0.75)), Image.LANCZOS)


# Base ------------------------------------------------------------------------------------------

TILE = (7, 1, 41, 35)       # quadrado 34 x 34 centrado na grade


def tile(pen, on):
    x0, y0, x1, y1 = TILE
    pen.rrect(x0, y0, x1, y1, 7, fill=C["hover"] if on else C["window"], outline=C["label"] if on else C["border"], w=1)
    if on:
        pen.rect(15, y1 - 3.2, 33, y1 - 1.6, C["accent"])     # linha vermelha da aba ativa


def colors(on):
    main = C["text"] if on else C["label"]
    detail = C["accent"] if on else C["dim"]
    cut = C["hover"] if on else C["window"]                   # "recorte" na cor do quadrado
    return main, detail, cut


# Desenhos ---------------------------------------------------------------------------------------

def heart(pen, on):
    m, d, cut = colors(on)
    pen.dot(19.3, 12.5, 5.6, m)
    pen.dot(28.7, 12.5, 5.6, m)
    pen.poly([(13.9, 14.2), (34.1, 14.2), (24, 28.5)], m)
    pen.poly([(19, 8), (29, 8), (24, 16)], m)
    pulse = [(11.5, 17.5), (18.5, 17.5), (20.5, 13.5), (23.5, 22), (26.5, 14.5), (28.2, 17.5), (36.5, 17.5)]
    pen.line(pulse, 2.0 if on else 1.8, d if on else cut)


def carpentry(pen, on):
    m, d, cut = colors(on)
    # esquadro (atras)
    pen.line([(24.5, 19), (29.5, 28.5), (36, 15.5)], 2.6, d)
    # martelo: cabo na diagonal e cabeca perpendicular
    pen.line([(29.5, 28.5), (20.5, 11.5)], 2.8, m)
    ang = math.atan2(11.5 - 28.5, 20.5 - 29.5)
    px, py = -math.sin(ang), math.cos(ang)            # perpendicular ao cabo
    cx, cy = 19.6, 9.8
    hw, hl = 3.0, 7.4
    ux, uy = math.cos(ang), math.sin(ang)
    head = [(cx + px * hl + ux * hw, cy + py * hl + uy * hw), (cx - px * hl * 0.55 + ux * hw, cy - py * hl * 0.55 + uy * hw),
            (cx - px * hl * 0.55 - ux * hw, cy - py * hl * 0.55 - uy * hw), (cx + px * hl - ux * hw, cy + py * hl - uy * hw)]
    pen.poly(head, m)
    # unha (orelha) do martelo
    pen.line([(cx - px * hl * 0.55, cy - py * hl * 0.55), (cx - px * hl * 1.05 - ux * 1.6, cy - py * hl * 1.05 - uy * 1.6)], 2.0, m)


def build(pen, on):
    m, d, cut = colors(on)
    bh, gap = 4.4, 1.0
    rows = [  # (y, [(x0, x1), ...]) degraus de tijolos
        (24.5, [(11.5, 18), (19, 25.5), (26.5, 33)]),
        (19.1, [(11.5, 14.5), (15.5, 22), (23, 29.5)]),
        (13.7, [(11.5, 18), (19, 25.5)]),
        (8.3, [(11.5, 14.5), (15.5, 22)]),
    ]
    for y, bricks in rows:
        for x0, x1 in bricks:
            pen.rrect(x0, y, x1, y + bh, 0.8, fill=m)
    # colher de pedreiro: lamina + cabo
    pen.poly([(27.5, 17.5), (33.5, 11.5), (35.5, 16.5)], m)
    pen.line([(34.2, 12.8), (37.2, 8.6)], 1.2, m)
    pen.line([(37.2, 8.6), (39, 5.8)], 2.4, d)
    del gap, cut


def furniture_body(pen, on, m, d, cut):
    pen.rrect(16, 4.5, 32, 30.5, 2.2, fill=m)
    pen.rrect(18.3, 7, 29.7, 13.5, 1.2, fill=cut)            # gaveta
    pen.rect(22.5, 9.6, 25.5, 10.9, d if on else m)           # puxador
    pen.rrect(18.3, 16, 29.7, 25.5, 1.2, fill=cut)            # vao aberto
    pen.rect(18.3, 22.6, 29.7, 23.6, m)                       # prateleira
    pen.rect(17, 30.5, 19, 32, m)
    pen.rect(29, 30.5, 31, 32, m)


def furniture(pen, on):
    furniture_body(pen, on, *colors(on))


def furniture_mode(kind):
    def draw(pen, _on):
        m, d, cut = colors(True)
        furniture_body(pen, True, m, d, cut)
        # selo verde de estado no canto inferior direito
        cx, cy, r = 33.5, 25.5, 6.6
        pen.dot(cx, cy, r + 1.1, C["hover"])
        pen.dot(cx, cy, r, C["good"])
        k = C["window"]
        if kind == "pickup":
            pen.line([(cx, cy + 3.6), (cx, cy - 3.2)], 1.8, k)
            pen.line([(cx - 3, cy - 0.4), (cx, cy - 3.6), (cx + 3, cy - 0.4)], 1.8, k)
        elif kind == "place":
            pen.line([(cx, cy - 3.6), (cx, cy + 3.2)], 1.8, k)
            pen.line([(cx - 3, cy + 0.4), (cx, cy + 3.6), (cx + 3, cy + 0.4)], 1.8, k)
        elif kind == "rotate":
            pen.arc(cx, cy, 3.6, 200, 470, 1.7, k)
            pen.poly([(cx - 4.9, cy - 2.6), (cx - 1.6, cy - 2.2), (cx - 3.6, cy + 0.6)], k)
        elif kind == "scrap":
            pen.line([(cx - 3, cy - 3), (cx + 3, cy + 3)], 1.8, k)
            pen.line([(cx + 3, cy - 3), (cx - 3, cy + 3)], 1.8, k)
        elif kind == "repair":
            pen.line([(cx, cy - 3.6), (cx, cy + 3.6)], 1.9, k)
            pen.line([(cx - 3.6, cy), (cx + 3.6, cy)], 1.9, k)
    return draw


def search(pen, on):
    m, d, cut = colors(on)
    pen.ring(21, 14, 7.4, 2.8, m)
    if on:
        pen.arc(21, 14, 4.4, 200, 260, 1.4, m)               # brilho da lente
    pen.line([(26.6, 19.6), (33.5, 27.5)], 4.0, d if on else m)


def animal_zone(pen, on):
    m, d, cut = colors(on)
    # plataforma (losango) em contorno
    plat = [(24, 19.5), (36.5, 25), (24, 30.5), (11.5, 25), (24, 19.5)]
    pen.line(plat, 1.6, m)
    # setas dos cantos (esquerda e direita)
    for sx in (-1, 1):
        x = 24 + sx * 14.2
        pen.poly([(x, 25), (x - sx * 3, 23), (x - sx * 3, 27)], d)
    # ovelha: la (nuvem de circulos), cabeca escura com orelha, patas
    for x, y, r in ((16.8, 14.2, 3.3), (20.6, 11.6, 3.6), (25, 11.2, 3.6), (28.6, 13.8, 3.3), (19.6, 16.4, 3.0),
                    (24, 16.6, 3.2), (27.6, 16.4, 2.8)):
        pen.dot(x, y, r, m)
    pen.ellipse(29.4, 9.2, 36.2, 16.4, cut)                   # contorno da cabeca
    pen.ellipse(30.4, 10.2, 35.2, 15.6, C["dim"])            # rosto (o vermelho fica nas setas)
    pen.ellipse(29.6, 9.6, 32.2, 11.6, m)                     # orelha
    pen.dot(33.4, 12.2, 0.75, cut)                            # olho
    for x in (18.5, 21.5, 25, 28):
        pen.line([(x, 18.8), (x, 22.4)], 1.3, m)


def map_icon(pen, on):
    m, d, cut = colors(on)
    top = [(11.5, 8.5), (19.5, 5.8), (28.5, 8.5), (36.5, 5.8)]
    bot = [(11.5, 29.5), (19.5, 26.8), (28.5, 29.5), (36.5, 26.8)]
    for i in range(3):
        pen.poly([top[i], top[i + 1], bot[i + 1], bot[i]], m)
    for i in (1, 2):
        pen.line([top[i], bot[i]], 0.9, cut, caps=False)
    pen.line([(14, 25), (18.5, 20), (23, 22.5), (27.5, 14.5), (33.5, 11.5)], 1.6, d if on else cut)
    if on:
        pen.dot(33.5, 11.5, 1.6, d)


def word(label):
    def draw(pen, on):
        m, d, cut = colors(on)
        pen.text(label, 24, 17.2, 8.2, m)
    return draw


def inventory(pen, on):
    m, d, cut = colors(on)
    pen.poly([(13, 14), (35, 14), (33.5, 30), (14.5, 30)], m)             # corpo da caixa
    pen.poly([(13, 14), (10, 8.5), (21.5, 8.5), (24, 14)], m)              # aba esquerda
    pen.poly([(24, 14), (26.5, 8.5), (38, 8.5), (35, 14)], m)              # aba direita
    pen.line([(13, 14), (35, 14)], 0.9, cut, caps=False)
    pen.line([(24, 14), (24, 30)], 1.0, cut, caps=False)
    pen.rect(22.6, 17, 25.4, 22, d if on else cut)                         # fita / etiqueta


def war(pen, on):
    m, d, cut = colors(on)
    for sx in (-1, 1):
        a, b = (24 - sx * 9.5, 6.5), (24 + sx * 7, 25)
        pen.line([a, b], 2.4, m)
        # guarda e punho
        gx, gy = 24 + sx * 5.2, 21.2
        pen.line([(gx - 3, gy + sx * -3 * 0 - 2.6), (gx + 3, gy + 2.6)] if sx > 0 else [(gx + 3, gy - 2.6), (gx - 3, gy + 2.6)], 2.2, d if on else m)
        pen.line([b, (24 + sx * 9.5, 29.5)], 2.8, m)


ICONS = {
    "Heart": heart,
    "Carpentry": carpentry,
    "Build": build,
    "Furniture": furniture,
    "Search": search,
    "AnimalZone": animal_zone,
    "Map": map_icon,
    "Client_Icon": word("CLIENT"),
    "Admin_Icon": word("ADMIN"),
    "Inventory": inventory,
    "War": war,
}
# so On (desenho do modo ativo do mobiliario)
SINGLE = {
    "Furniture_Pickup": furniture_mode("pickup"),
    "Furniture_Place": furniture_mode("place"),
    "Furniture_Rotate": furniture_mode("rotate"),
    "Furniture_Disassemble": furniture_mode("scrap"),
    "Furniture_Repair": furniture_mode("repair"),
}


def render(fn, w, on):
    pen = Pen(w)
    tile(pen, on)
    fn(pen, on)
    return pen.done(w)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sheet", type=pathlib.Path)
    args = ap.parse_args()
    n = 0
    for w in WIDTHS:
        d = OUT / str(w)
        d.mkdir(parents=True, exist_ok=True)
        for name, fn in ICONS.items():
            for state, on in (("Off", False), ("On", True)):
                render(fn, w, on).save(d / f"{name}_{state}.png")
                n += 1
        for name, fn in SINGLE.items():
            render(fn, w, True).save(d / f"{name}.png")
            n += 1
    print(f"{n} icones em {OUT}")
    if args.sheet:
        names = list(ICONS) + list(SINGLE)
        cell = 110
        sheet = Image.new("RGBA", (cell * len(ICONS), cell * 2 + 110 + 80), (58, 78, 48, 255))
        for i, name in enumerate(ICONS):
            for j, on in enumerate((False, True)):
                sheet.alpha_composite(render(ICONS[name], 96, on), (i * cell + 7, j * cell + 10))
        for i, name in enumerate(SINGLE):
            sheet.alpha_composite(render(SINGLE[name], 96, True), (i * cell + 7, 2 * cell + 10))
        # tamanho real (48) na ultima faixa
        for i, name in enumerate(names):
            fn = ICONS.get(name) or SINGLE[name]
            sheet.alpha_composite(render(fn, 48, name in SINGLE), (i * 60 + 7, 2 * cell + 120))
        sheet.save(args.sheet)
        print(f"folha: {args.sheet}")


if __name__ == "__main__":
    main()
