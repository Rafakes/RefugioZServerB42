"""Gera os brasoes (identidade visual) do Factions Z.

Saida: 42/media/ui/FactionsZ/crest_<n>_<16|24|48>.png  (n = 1..FactionsZ.Style.emblems)

Cada brasao e uma SILHUETA BRANCA com transparencia: a janela tinge com a cor escolhida pelo lider da
faccao na hora de desenhar (drawTextureScaled com r,g,b). Detalhes internos sao recortes (alfa 0), assim a
forma continua legivel mesmo em 16 px e em qualquer cor.

  1 escudo   2 caveira   3 estrela   4 coroa   5 raio   6 chama   7 espadas cruzadas   8 castelo
  9 lobo   10 asas   11 radiacao   12 ancora   13 machado duplo   14 mira   15 gema   16 cruz medica
  17 sol   18 lua   19 pinheiro   20 pata   21 aranha   22 engrenagem   23 elmo viking   24 tridente
  25 coracao   26 chave   27 martelo   28 olho   29 ferradura   30 trevo   31 caveira e ossos   32 bussola
  33 patente (divisas)   34 base (casa)   35 fogueira   36 flecha   37 serpente   38 touro   39 coruja   40 dado

Uso:  python gen_crest_icons.py        (requer: pip install pillow)
Tambem grava crest_preview.png (fora de media/) com todos os brasoes tingidos, para conferir.
"""
import math
import pathlib

from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE / "42" / "media" / "ui" / "FactionsZ"
SS = 8
BASE = 48
CANVAS = BASE * SS

# Mesmas cores de FactionsZ.Style.colors (so para a previa).
COLORS = [(230, 77, 77), (242, 153, 64), (242, 212, 77), (102, 204, 115),
          (77, 199, 199), (102, 153, 242), (173, 128, 235), (224, 224, 230)]


def P(x, y):
    return (x * SS, y * SS)


def poly(d, pts, fill):
    d.polygon([P(x, y) for x, y in pts], fill=fill)


def ellipse(d, cx, cy, rx, ry, fill):
    d.ellipse([P(cx - rx, cy - ry), P(cx + rx, cy + ry)], fill=fill)


def rect(d, x0, y0, x1, y1, fill):
    d.rectangle([P(x0, y0), P(x1, y1)], fill=fill)


def shield(d):
    pts = [(9, 7), (24, 3), (39, 7), (39, 24)]
    for i in range(1, 9):
        t = i / 8
        pts.append((39 - 15 * t, 24 + 19 * t * t + 2 * t))
    pts.append((24, 45))
    for i in range(8, 0, -1):
        t = i / 8
        pts.append((9 + 15 * t, 24 + 19 * t * t + 2 * t))
    pts.append((9, 24))
    poly(d, pts, 255)
    rect(d, 22, 10, 26, 36, 0)      # barra vertical recortada
    rect(d, 14, 17, 34, 21, 0)      # barra horizontal recortada (cruz)


def skull(d):
    ellipse(d, 24, 20, 15, 15, 255)
    rect(d, 15, 26, 33, 41, 255)
    ellipse(d, 17.5, 21, 4.2, 4.8, 0)
    ellipse(d, 30.5, 21, 4.2, 4.8, 0)
    poly(d, [(24, 25), (21.5, 30), (26.5, 30)], 0)
    for x in (19.5, 24, 28.5):      # dentes (fendas)
        rect(d, x - 0.6, 34, x + 0.6, 41, 0)


def star(d):
    pts = []
    for i in range(10):
        r = 22 if i % 2 == 0 else 9.5
        a = -math.pi / 2 + i * math.pi / 5
        pts.append((24 + r * math.cos(a), 25 + r * math.sin(a)))
    poly(d, pts, 255)


def crown(d):
    poly(d, [(5, 36), (5, 14), (14, 24), (24, 8), (34, 24), (43, 14), (43, 36)], 255)
    rect(d, 5, 37, 43, 42, 255)
    for cx in (5, 24, 43):
        ellipse(d, cx, 11 if cx == 24 else 12, 3, 3, 255)
    for cx in (14, 24, 34):         # joias recortadas
        ellipse(d, cx, 31, 2.1, 2.1, 0)


def bolt(d):
    poly(d, [(28, 2), (10, 27), (21, 27), (16, 46), (38, 20), (26, 20)], 255)


def flame(d):
    outer = [(24, 2), (31, 12), (38, 22), (39, 31), (35, 40), (28, 45), (20, 45), (13, 40), (9, 31), (11, 22),
             (16, 26), (18, 14)]
    poly(d, outer, 255)
    poly(d, [(24, 22), (29, 30), (29, 37), (24, 41), (19, 37), (19, 30)], 0)
    poly(d, [(24, 29), (26.5, 34), (24, 38), (21.5, 34)], 255)


def swords(d):
    for sign in (1, -1):
        cx, cy = 24, 24
        ang = math.radians(45 * sign)
        ux, uy = math.sin(ang), -math.cos(ang)       # direcao da lamina (para cima)
        nx, ny = -uy, ux
        # lamina: de -6 a 22 do centro, afunilando
        tip = (cx + ux * 30, cy + uy * 30)
        b0 = (cx + ux * -2 + nx * 3.6, cy + uy * -2 + ny * 3.6)
        b1 = (cx + ux * -2 - nx * 3.6, cy + uy * -2 - ny * 3.6)
        poly(d, [tip, b0, b1], 255)
        # guarda
        g0 = (cx + ux * -3 + nx * 10, cy + uy * -3 + ny * 10)
        g1 = (cx + ux * -3 - nx * 10, cy + uy * -3 - ny * 10)
        g2 = (cx + ux * -6 - nx * 10, cy + uy * -6 - ny * 10)
        g3 = (cx + ux * -6 + nx * 10, cy + uy * -6 + ny * 10)
        poly(d, [g0, g1, g2, g3], 255)
        # punho e pomo
        h0 = (cx + ux * -6 + nx * 2, cy + uy * -6 + ny * 2)
        h1 = (cx + ux * -6 - nx * 2, cy + uy * -6 - ny * 2)
        h2 = (cx + ux * -19 - nx * 2, cy + uy * -19 - ny * 2)
        h3 = (cx + ux * -19 + nx * 2, cy + uy * -19 + ny * 2)
        poly(d, [h0, h1, h2, h3], 255)
        ellipse(d, cx + ux * -21, cy + uy * -21, 3.8, 3.8, 255)


def castle(d):
    rect(d, 7, 18, 41, 43, 255)
    for x0 in (7, 17.5, 28, 36.5):  # ameias
        rect(d, x0, 11, x0 + 5, 19, 255)
    rect(d, 7, 8, 14, 20, 255)
    rect(d, 34, 8, 41, 20, 255)
    for x0 in (7, 11.5):
        rect(d, x0, 4, x0 + 2.5, 9, 255)
    for x0 in (34, 38.5):
        rect(d, x0, 4, x0 + 2.5, 9, 255)
    # portao e frestas
    ellipse(d, 24, 33, 5, 5, 0)
    rect(d, 19, 33, 29, 44, 0)
    rect(d, 10, 24, 12, 30, 0)
    rect(d, 36, 24, 38, 30, 0)


def line(d, pts, width, fill):
    d.line([P(x, y) for x, y in pts], fill=fill, width=int(width * SS), joint="curve")


def sym(d, left_pts, fill=255):
    """Poligono simetrico: recebe a metade esquerda (de cima para baixo) e espelha em x -> 48 - x."""
    pts = list(left_pts) + [(48 - x, y) for x, y in reversed(left_pts)]
    poly(d, pts, fill)


def wolf(d):
    sym(d, [(24, 13), (18, 13), (10, 2), (6, 18), (7, 29), (14, 38), (20, 43), (24, 46)])
    sym(d, [(12, 23), (20, 26), (18, 29.5), (12, 27)], 0)
    poly(d, [(21, 38.5), (27, 38.5), (24, 43)], 0)


def wings(d):
    sym(d, [(22, 26), (14, 16), (2, 8), (6, 18), (3, 22), (9, 28), (7, 33), (16, 36), (22, 37)])
    ellipse(d, 24, 28, 3, 11, 255)


def radiation(d):
    ellipse(d, 24, 24, 23, 23, 255)
    ellipse(d, 24, 24, 20.5, 20.5, 0)
    for a0 in (-120, 0, 120):
        d.pieslice([P(6, 6), P(42, 42)], a0, a0 + 60, fill=255)
    ellipse(d, 24, 24, 5.8, 5.8, 0)
    ellipse(d, 24, 24, 3.6, 3.6, 255)


def anchor(d):
    ellipse(d, 24, 26, 17.5, 17.5, 255)
    ellipse(d, 24, 26, 14, 14, 0)
    rect(d, 0, 0, 48, 26, 0)
    poly(d, [(2.5, 18), (11, 27), (1, 30)], 255)
    poly(d, [(45.5, 18), (37, 27), (47, 30)], 255)
    rect(d, 22.3, 12, 25.7, 42, 255)
    rect(d, 16, 16, 32, 19.4, 255)
    ellipse(d, 24, 8, 5.4, 5.4, 255)
    ellipse(d, 24, 8, 2.6, 2.6, 0)


def labrys(d):
    rect(d, 22.2, 4, 25.8, 46, 255)
    sym(d, [(22, 7), (11, 3), (4, 11), (4, 21), (11, 28), (22, 24)])
    ellipse(d, 14, 15.5, 2.6, 2.6, 0)
    ellipse(d, 34, 15.5, 2.6, 2.6, 0)


def crosshair(d):
    ellipse(d, 24, 24, 17.5, 17.5, 255)
    ellipse(d, 24, 24, 14, 14, 0)
    rect(d, 22.3, 1, 25.7, 17, 255)
    rect(d, 22.3, 31, 25.7, 47, 255)
    rect(d, 1, 22.3, 17, 25.7, 255)
    rect(d, 31, 22.3, 47, 25.7, 255)
    ellipse(d, 24, 24, 2.8, 2.8, 255)


def gem(d):
    poly(d, [(12, 6), (36, 6), (46, 18), (24, 44), (2, 18)], 255)
    line(d, [(2, 18), (46, 18)], 1.4, 0)
    line(d, [(12, 6), (18, 18), (24, 44)], 1.4, 0)
    line(d, [(36, 6), (30, 18), (24, 44)], 1.4, 0)


def medic(d):
    ellipse(d, 24, 24, 22, 22, 255)
    rect(d, 19.5, 9, 28.5, 39, 0)
    rect(d, 9, 19.5, 39, 28.5, 0)


def sun(d):
    ellipse(d, 24, 24, 11, 11, 255)
    for i in range(12):
        a = i * math.pi / 6
        ux, uy = math.cos(a), math.sin(a)
        nx, ny = -uy, ux
        poly(d, [(24 + ux * 15 + nx * 3.2, 24 + uy * 15 + ny * 3.2),
                 (24 + ux * 15 - nx * 3.2, 24 + uy * 15 - ny * 3.2),
                 (24 + ux * 23, 24 + uy * 23)], 255)


def moon(d):
    ellipse(d, 22, 24, 20, 20, 255)
    ellipse(d, 31, 19, 16.5, 16.5, 0)
    # estrelinha
    pts = []
    for i in range(8):
        r = 5 if i % 2 == 0 else 1.6
        a = -math.pi / 2 + i * math.pi / 4
        pts.append((37 + r * math.cos(a), 33 + r * math.sin(a)))
    poly(d, pts, 255)


def pine(d):
    poly(d, [(24, 2), (35, 16), (13, 16)], 255)
    poly(d, [(24, 9), (40, 28), (8, 28)], 255)
    poly(d, [(24, 19), (44, 40), (4, 40)], 255)
    rect(d, 21, 39, 27, 46, 255)


def paw(d):
    ellipse(d, 24, 33, 10, 8, 255)
    ellipse(d, 16.5, 35.5, 6, 6, 255)
    ellipse(d, 31.5, 35.5, 6, 6, 255)
    ellipse(d, 24, 40, 7.5, 5, 255)
    ellipse(d, 9, 23, 4.6, 6.2, 255)
    ellipse(d, 17.5, 12.5, 4.6, 6.6, 255)
    ellipse(d, 30.5, 12.5, 4.6, 6.6, 255)
    ellipse(d, 39, 23, 4.6, 6.2, 255)


def spider(d):
    for s in (1, -1):
        def X(x):
            return x if s == 1 else 48 - x
        for leg in ([(19, 22), (12, 12), (5, 9)], [(18, 26), (8, 22), (2, 28)],
                    [(18, 31), (8, 34), (3, 44)], [(20, 35), (14, 42), (12, 47)]):
            line(d, [(X(x), y) for x, y in leg], 2.3, 255)
    ellipse(d, 24, 30, 7.5, 10, 255)
    ellipse(d, 24, 17, 5, 5, 255)
    poly(d, [(21, 26), (27, 26), (24, 31)], 0)
    poly(d, [(21, 36), (27, 36), (24, 31)], 0)


def gear(d):
    ellipse(d, 24, 24, 16, 16, 255)
    for i in range(8):
        a = i * math.pi / 4
        ux, uy = math.cos(a), math.sin(a)
        nx, ny = -uy, ux
        poly(d, [(24 + ux * 12 + nx * 5, 24 + uy * 12 + ny * 5),
                 (24 + ux * 12 - nx * 5, 24 + uy * 12 - ny * 5),
                 (24 + ux * 22 - nx * 3.4, 24 + uy * 22 - ny * 3.4),
                 (24 + ux * 22 + nx * 3.4, 24 + uy * 22 + ny * 3.4)], 255)
    ellipse(d, 24, 24, 6.5, 6.5, 0)


def viking(d):
    sym(d, [(10, 25), (4, 22), (2, 12), (1, 5), (7, 13), (13, 19)])
    ellipse(d, 24, 24, 15, 16, 255)
    rect(d, 9, 24, 39, 43, 255)
    rect(d, 13.5, 32, 21.5, 38.5, 0)
    rect(d, 26.5, 32, 34.5, 38.5, 0)
    rect(d, 9, 17.5, 39, 20.5, 0)      # friso da testeira (recorte)


def trident(d):
    rect(d, 22.3, 14, 25.7, 46, 255)
    poly(d, [(24, 1), (20.5, 9), (27.5, 9)], 255)
    ellipse(d, 24, 14, 12.5, 12.5, 255)
    ellipse(d, 24, 14, 9, 9, 0)
    rect(d, 0, 0, 48, 14, 0)
    for x0 in (11.5, 33.5):
        rect(d, x0, 6, x0 + 3, 15, 255)
        poly(d, [(x0 + 1.5, 1), (x0 - 1.2, 8), (x0 + 4.2, 8)], 255)
    rect(d, 22.3, 9, 25.7, 15, 255)


def heart(d):
    ellipse(d, 15.5, 17, 10.5, 10.5, 255)
    ellipse(d, 32.5, 17, 10.5, 10.5, 255)
    poly(d, [(5.6, 21.5), (42.4, 21.5), (24, 44)], 255)
    poly(d, [(13, 11), (17, 9.5), (15, 15)], 0)      # brilho recortado


def key(d):
    ellipse(d, 24, 12, 10.5, 10.5, 255)
    ellipse(d, 24, 12, 4.6, 4.6, 0)
    rect(d, 22, 20, 26, 46, 255)
    rect(d, 26, 33, 33, 37.5, 255)
    rect(d, 26, 40, 31, 44.5, 255)


def hammer(d):
    poly(d, [(9, 4), (39, 4), (43, 8), (43, 17), (39, 21), (9, 21), (5, 17), (5, 8)], 255)
    rect(d, 20, 21, 28, 41, 255)
    ellipse(d, 24, 42, 4, 4, 255)
    rect(d, 12.5, 4, 14, 21, 0)
    rect(d, 34, 4, 35.5, 21, 0)
    rect(d, 20, 24, 28, 25.4, 0)


def eye(d):
    pts = []
    for i in range(0, 21):
        t = i / 20
        pts.append((2 + 44 * t, 24 - 15 * math.sin(math.pi * t) ** 1.2))
    for i in range(20, -1, -1):
        t = i / 20
        pts.append((2 + 44 * t, 24 + 15 * math.sin(math.pi * t) ** 1.2))
    poly(d, pts, 255)
    ellipse(d, 24, 24, 10, 10, 0)
    ellipse(d, 24, 24, 5.6, 5.6, 255)
    ellipse(d, 21.6, 21.4, 1.8, 1.8, 0)


def horseshoe(d):
    ellipse(d, 24, 24, 20, 20, 255)
    ellipse(d, 24, 24, 11.5, 11.5, 0)
    rect(d, 13, 25, 35, 48, 0)
    for th in (150, 190, 230, 270, 310, 350, 30):
        a = math.radians(th)
        ellipse(d, 24 + 15.8 * math.cos(a), 24 + 15.8 * math.sin(a), 1.7, 1.7, 0)


def clover(d):
    for cx, cy in ((16.5, 16.5), (31.5, 16.5), (16.5, 30.5), (31.5, 30.5)):
        ellipse(d, cx, cy, 8.8, 8.8, 255)
    line(d, [(24, 30), (26, 39), (33, 46)], 3.4, 255)
    line(d, [(24, 8), (24, 38)], 1.1, 0)
    line(d, [(9, 23.5), (39, 23.5)], 1.1, 0)


def bones(d):
    for (x0, y0, x1, y1) in ((7, 29, 41, 45), (41, 29, 7, 45)):
        line(d, [(x0, y0), (x1, y1)], 4.4, 255)
        for (x, y) in ((x0, y0), (x1, y1)):
            ellipse(d, x - 1.3, y - 2.2, 3.3, 3.3, 255)
            ellipse(d, x + 1.3, y + 2.2, 3.3, 3.3, 255)
    ellipse(d, 24, 16, 15, 15, 0)
    rect(d, 14, 22, 34, 34, 0)
    ellipse(d, 24, 16, 12, 12, 255)
    rect(d, 16.5, 21, 31.5, 31, 255)
    ellipse(d, 19, 16.5, 3.4, 3.8, 0)
    ellipse(d, 29, 16.5, 3.4, 3.8, 0)
    poly(d, [(24, 20), (22.2, 24), (25.8, 24)], 0)
    for x in (21, 24, 27):
        rect(d, x - 0.5, 27, x + 0.5, 31, 0)


def compass(d):
    ellipse(d, 24, 24, 22, 22, 255)
    ellipse(d, 24, 24, 19, 19, 0)
    poly(d, [(24, 3), (28.2, 19.8), (45, 24), (28.2, 28.2), (24, 45), (19.8, 28.2), (3, 24), (19.8, 19.8)], 255)
    ellipse(d, 24, 24, 3, 3, 0)
    for a in (45, 135, 225, 315):
        r = math.radians(a)
        ellipse(d, 24 + 14.5 * math.cos(r), 24 + 14.5 * math.sin(r), 1.5, 1.5, 255)


def chevrons(d):
    for oy in (0, 11, 22):
        poly(d, [(4, 15 + oy), (24, 4 + oy), (44, 15 + oy), (44, 22 + oy), (24, 11 + oy), (4, 22 + oy)], 255)


def house(d):
    poly(d, [(24, 3), (47, 25), (1, 25)], 255)
    rect(d, 0, 25, 48, 26.6, 0)
    rect(d, 8, 26.6, 40, 44, 255)
    rect(d, 34, 6, 39, 17, 255)
    rect(d, 20, 32, 28, 44, 0)
    rect(d, 11.5, 30, 17, 36, 0)
    rect(d, 31, 30, 36.5, 36, 0)


def campfire(d):
    line(d, [(5, 44), (43, 36)], 5, 255)
    line(d, [(5, 36), (43, 44)], 5, 255)
    poly(d, [(24, 2), (30, 11), (35, 19), (35, 27), (30, 33), (24, 34), (18, 33), (13, 27), (13, 19), (18, 23), (20, 11)], 255)
    poly(d, [(24, 18), (28.6, 25), (28.6, 29.5), (24, 31.5), (19.4, 29.5), (19.4, 25)], 0)
    poly(d, [(24, 25), (26, 28.6), (24, 30.6), (22, 28.6)], 255)


def arrow(d):
    ux, uy = math.sqrt(0.5), -math.sqrt(0.5)
    nx, ny = -uy, ux
    line(d, [(8, 40), (36, 12)], 3.2, 255)
    tip = (45, 3)
    poly(d, [tip, (tip[0] - ux * 14 + nx * 6.5, tip[1] - uy * 14 + ny * 6.5),
             (tip[0] - ux * 14 - nx * 6.5, tip[1] - uy * 14 - ny * 6.5)], 255)
    for k in (0, 1, 2):
        bx, by = 8 + ux * 4.2 * k, 40 + uy * 4.2 * k
        poly(d, [(bx, by), (bx + nx * 7 - ux * 5, by + ny * 7 - uy * 5), (bx + nx * 7 + ux * 1, by + ny * 7 + uy * 1),
                 (bx + ux * 3, by + uy * 3)], 255)
        poly(d, [(bx, by), (bx - nx * 7 - ux * 5, by - ny * 7 - uy * 5), (bx - nx * 7 + ux * 1, by - ny * 7 + uy * 1),
                 (bx + ux * 3, by + uy * 3)], 255)


def serpent(d):
    n = 60
    pts = []
    for i in range(n + 1):
        t = i / n
        pts.append((24 + 12.5 * math.sin(2 * math.pi * t * 1.5 + 0.4), 12 + 33 * t))
    for i, (x, y) in enumerate(pts):
        t = i / n
        r = 4.6 - 3.0 * t
        ellipse(d, x, y, r, r, 255)
    hx, hy = pts[0]
    ellipse(d, hx, hy - 2, 7.4, 8, 255)
    ellipse(d, hx - 3, hy - 4, 1.6, 1.9, 0)
    ellipse(d, hx + 3, hy - 4, 1.6, 1.9, 0)
    poly(d, [(hx, hy - 9), (hx - 2.4, hy - 13), (hx - 0.4, hy - 11.5)], 255)
    poly(d, [(hx, hy - 9), (hx + 2.4, hy - 13), (hx + 0.4, hy - 11.5)], 255)


def bull(d):
    sym(d, [(15, 21), (7, 21), (2, 13), (3, 3), (9, 10), (14, 14)])
    sym(d, [(24, 14), (16, 14), (12, 24), (15, 37), (20, 45), (24, 46)])
    ellipse(d, 17, 24, 2.4, 2, 0)
    ellipse(d, 31, 24, 2.4, 2, 0)
    ellipse(d, 20.2, 41, 1.7, 2.2, 0)
    ellipse(d, 27.8, 41, 1.7, 2.2, 0)
    rect(d, 21, 8, 27, 9.4, 0)


def owl(d):
    ellipse(d, 24, 27, 17.5, 19.5, 255)
    poly(d, [(8, 17), (6, 3), (19, 11)], 255)
    poly(d, [(40, 17), (42, 3), (29, 11)], 255)
    ellipse(d, 16.5, 23, 6.8, 6.8, 0)
    ellipse(d, 31.5, 23, 6.8, 6.8, 0)
    ellipse(d, 16.5, 23, 2.9, 2.9, 255)
    ellipse(d, 31.5, 23, 2.9, 2.9, 255)
    poly(d, [(24, 27), (21, 32), (24, 37), (27, 32)], 0)
    for oy in (0, 5):
        poly(d, [(17, 38 + oy), (24, 43 + oy), (31, 38 + oy), (31, 39.4 + oy), (24, 44.4 + oy), (17, 39.4 + oy)], 0)


def dice(d):
    d.rounded_rectangle([P(4, 4), P(44, 44)], radius=7 * SS, fill=255)
    for cx, cy in ((14, 14), (34, 14), (24, 24), (14, 34), (34, 34)):
        ellipse(d, cx, cy, 3.6, 3.6, 0)


CRESTS = [shield, skull, star, crown, bolt, flame, swords, castle,
          wolf, wings, radiation, anchor, labrys, crosshair, gem, medic,
          sun, moon, pine, paw, spider, gear, viking, trident,
          heart, key, hammer, eye, horseshoe, clover, bones, compass,
          chevrons, house, campfire, arrow, serpent, bull, owl, dice]


def render(fn):
    mask = Image.new("L", (CANVAS, CANVAS), 0)
    fn(ImageDraw.Draw(mask))
    return mask


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    masks = []
    for n, fn in enumerate(CRESTS, 1):
        mask = render(fn)
        masks.append(mask)
        for px in (16, 24, 48):
            small = mask.resize((px, px), Image.LANCZOS)
            img = Image.new("RGBA", (px, px), (255, 255, 255, 0))
            img.putalpha(small)
            img.save(OUT / f"crest_{n}_{px}.png")

    # previa tingida (fora de media/)
    per_row = 12
    rows = (len(CRESTS) + per_row - 1) // per_row
    row_h = 60 + 34
    sheet = Image.new("RGBA", (per_row * 60 + 12, rows * row_h + 12), (28, 28, 32, 255))
    for i, mask in enumerate(masks):
        ox = 12 + (i % per_row) * 60
        oy = 12 + (i // per_row) * row_h
        big = mask.resize((48, 48), Image.LANCZOS)
        tint = Image.new("RGBA", (48, 48), COLORS[i % len(COLORS)] + (255,))
        tint.putalpha(big)
        sheet.alpha_composite(tint, (ox, oy))
        small = mask.resize((16, 16), Image.LANCZOS)
        t16 = Image.new("RGBA", (16, 16), COLORS[(i + 3) % len(COLORS)] + (255,))
        t16.putalpha(small)
        sheet.alpha_composite(t16, (ox + 16, oy + 54))
    sheet.save(HERE / "crest_preview.png")
    print("brasoes gerados em", OUT)


if __name__ == "__main__":
    main()
