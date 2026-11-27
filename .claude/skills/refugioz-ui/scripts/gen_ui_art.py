"""Gera as ILUSTRACOES coloridas do RZ_UIKit (arte grande, diferente dos glifos de gen_ui_icons.py).

Saida em Contents/mods/RZ_UIKit/42/media/ui/RZUI/art/:
  rewards/<nome>.png    128x128  recompensas (itens, kits, vouchers, bau do grande premio)
  benefits/<nome>.png   128x128  beneficios / vantagens (apoiador, zpoints, safehouse, veiculo)
  vehicles/<nome>.png   128x128  veiculo protegido, garagem, chave, titulo, vaga vazia
  emblems/<nome>.png    128x128  brasoes
  backgrounds/<nome>.png 128x256 fundos (retrato do personagem)
  banners/<nome>.png   1024x256  paisagens para cabecalho (somem para a esquerda via alfa)

No Lua: RZUI.Art.draw(ui, "rewards/dinheiro", x, y, 56)  (ver RZUI/Art.lua; o nome do arquivo
sem .png e o que vai no codigo). Ilustracao nova: funcao aqui + entrada em ART abaixo + nome em
`RZUI.Art.names` + rodar o script (o teste offline confere que os PNGs existem).

Arte original do projeto (nada copiado do jogo nem de outros mods): formas simples com contorno
escuro, uma luz e uma sombra por superficie e uma sombra eliptica no chao, para ler bem tanto em
~40 px quanto em ~96 px. (As recompensas vieram do antigo gen_reward_icons.py do Eventos, que
hoje usa estas.)

Uso:  python gen_ui_art.py        (requer: pip install pillow)
Tambem grava <temp>/rzui_preview/art_preview.png com tudo junto (fora do repo).
"""
import math
import pathlib
import random
import tempfile

from PIL import Image, ImageDraw, ImageFilter

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parents[3]
OUT = REPO / "Contents" / "mods" / "RZ_UIKit" / "42" / "media" / "ui" / "RZUI" / "art"
SIZE = 128
SS = 4
C = SIZE * SS

INK = (24, 22, 26, 255)      # contorno
OL = 3.2                     # espessura do contorno (unidades de 128)


def P(x, y):
    return (x * SS, y * SS)


def pts(seq):
    return [P(x, y) for x, y in seq]


def W(w):
    return max(1, round(w * SS))


class Art:
    def __init__(self):
        self.img = Image.new("RGBA", (C, C), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)

    # primitivas: tudo com contorno escuro por padrao
    def poly(self, seq, fill, ol=OL):
        if ol:
            self.d.polygon(pts(seq), fill=INK)
            self.d.line(pts(seq) + [P(*seq[0])], fill=INK, width=W(ol * 2), joint="curve")
        self.d.polygon(pts(seq), fill=fill)

    def rrect(self, x0, y0, x1, y1, r, fill, ol=OL):
        if ol:
            self.d.rounded_rectangle((P(x0 - ol, y0 - ol), P(x1 + ol, y1 + ol)), radius=W(r + ol), fill=INK)
        self.d.rounded_rectangle((P(x0, y0), P(x1, y1)), radius=W(r), fill=fill)

    def ellipse(self, x0, y0, x1, y1, fill, ol=OL):
        if ol:
            self.d.ellipse((P(x0 - ol, y0 - ol), P(x1 + ol, y1 + ol)), fill=INK)
        self.d.ellipse((P(x0, y0), P(x1, y1)), fill=fill)

    def line(self, seq, fill, w, ol=OL):
        if ol:
            self.d.line(pts(seq), fill=INK, width=W(w + ol * 2), joint="curve")
            for q in (seq[0], seq[-1]):
                r = (w + ol * 2) / 2
                self.d.ellipse((P(q[0] - r, q[1] - r), P(q[0] + r, q[1] + r)), fill=INK)
        self.d.line(pts(seq), fill=fill, width=W(w), joint="curve")
        for q in (seq[0], seq[-1]):
            r = w / 2
            self.d.ellipse((P(q[0] - r, q[1] - r), P(q[0] + r, q[1] + r)), fill=fill)

    def arc(self, box, a0, a1, fill, w, ol=OL):
        x0, y0, x1, y1 = box
        if ol:
            self.d.arc((P(x0, y0), P(x1, y1)), a0, a1, fill=INK, width=W(w + ol * 2))
        self.d.arc((P(x0 + ol, y0 + ol), P(x1 - ol, y1 - ol)), a0, a1, fill=fill, width=W(w))

    def shadow(self, cx, cy, rx, ry):
        layer = Image.new("RGBA", (C, C), (0, 0, 0, 0))
        ImageDraw.Draw(layer).ellipse((P(cx - rx, cy - ry), P(cx + rx, cy + ry)), fill=(0, 0, 0, 110))
        layer = layer.filter(ImageFilter.GaussianBlur(3 * SS))
        self.img = Image.alpha_composite(self.img, layer)
        self.d = ImageDraw.Draw(self.img)

    def done(self):
        return self.img.resize((SIZE, SIZE), Image.LANCZOS)


def rot(cx, cy, seq, deg):
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)
    return [(cx + (x - cx) * ca - (y - cy) * sa, cy + (x - cx) * sa + (y - cy) * ca) for x, y in seq]


def z_glyph(cx, cy, s):
    """O Z do servidor (poligono), centro cx,cy, altura s."""
    h, w, t = s, s * 0.82, s * 0.24
    x0, y0 = cx - w / 2, cy - h / 2
    return [(x0, y0), (x0 + w, y0), (x0 + w, y0 + t), (x0 + t * 1.25, y0 + h - t), (x0 + w, y0 + h - t),
            (x0 + w, y0 + h), (x0, y0 + h), (x0, y0 + h - t), (x0 + w - t * 1.25, y0 + t), (x0, y0 + t)]


# ---- recompensas --------------------------------------------------------------------------------

def kit_piloto():
    a = Art()
    a.shadow(64, 112, 50, 8)
    # lanterna atras, a esquerda
    a.rrect(10, 52, 26, 104, 4, (70, 74, 82, 255))
    a.rrect(6, 44, 30, 58, 4, (96, 100, 110, 255))
    a.ellipse(10, 46, 26, 54, (250, 232, 150, 255), ol=1.5)
    # garrafa de agua atras, a direita
    a.rrect(94, 34, 116, 104, 7, (110, 170, 215, 235))
    a.rrect(99, 24, 111, 36, 2, (60, 120, 190, 255))
    a.rrect(97, 52, 113, 74, 2, (230, 240, 248, 255), ol=1.5)
    a.d.rectangle((P(98, 40), P(101, 98)), fill=(200, 230, 250, 200))
    # bolsa de lona
    a.rrect(18, 48, 108, 106, 12, (96, 108, 64, 255))
    a.d.rounded_rectangle((P(18, 86), P(108, 106)), radius=W(12), fill=(74, 84, 48, 255))
    a.d.rectangle((P(18, 86), P(108, 92)), fill=(74, 84, 48, 255))
    a.rrect(24, 40, 102, 62, 9, (116, 128, 78, 255))        # aba
    a.d.rectangle((P(28, 44), P(98, 47)), fill=(140, 152, 98, 255))
    a.arc((40, 18, 86, 58), 200, 340, (60, 66, 40, 255), 5)  # alca
    a.rrect(36, 58, 42, 100, 1.5, (58, 64, 38, 255), ol=1.5)  # tiras
    a.rrect(84, 58, 90, 100, 1.5, (58, 64, 38, 255), ol=1.5)
    # emblema medico
    a.ellipse(51, 64, 75, 88, (236, 234, 226, 255), ol=2)
    a.d.rectangle((P(60.5, 68), P(65.5, 84)), fill=(196, 40, 44, 255))
    a.d.rectangle((P(55, 73.5), P(71, 78.5)), fill=(196, 40, 44, 255))
    return a.done()


def dinheiro():
    a = Art()
    a.shadow(64, 108, 50, 9)
    green, dark, light = (96, 148, 88, 255), (64, 108, 62, 255), (164, 204, 150, 255)
    for i, (dy, ang) in enumerate(((0, -8), (-10, 4), (-20, -3))):
        cx, cy = 64, 82 + dy
        body = rot(cx, cy, [(18, cy - 18), (110, cy - 18), (110, cy + 18), (18, cy + 18)], ang)
        a.poly(body, green)
        inner = rot(cx, cy, [(24, cy - 12), (104, cy - 12), (104, cy + 12), (24, cy + 12)], ang)
        a.d.polygon(pts(inner), fill=dark)
        inner2 = rot(cx, cy, [(27, cy - 9), (101, cy - 9), (101, cy + 9), (27, cy + 9)], ang)
        a.d.polygon(pts(inner2), fill=green)
        # medalhao central
        a.ellipse(cx - 10, cy - 10, cx + 10, cy + 10, light, ol=1.6)
        a.poly(z_glyph(cx, cy, 11), dark, ol=0)
    # cinta de papel
    band = rot(64, 62, [(54, 40), (74, 40), (74, 84), (54, 84)], -3)
    a.poly(band, (226, 206, 150, 255), ol=2.2)
    a.d.line(pts(rot(64, 62, [(57, 44), (57, 80)], -3)), fill=(196, 172, 112, 255), width=W(2))
    # moedas
    a.ellipse(88, 92, 112, 104, (200, 160, 60, 255), ol=2)
    a.ellipse(88, 86, 112, 98, (236, 196, 84, 255), ol=2)
    a.ellipse(94, 89, 106, 95, (250, 222, 130, 255), ol=0)
    return a.done()


def _voucher(base, light, dark):
    a = Art()
    a.shadow(64, 106, 52, 8)
    cx, cy = 64, 64
    body = rot(cx, cy, [(12, 36), (116, 36), (116, 92), (12, 92)], -10)
    a.poly(body, base)
    top = rot(cx, cy, [(16, 40), (112, 40), (112, 52), (16, 52)], -10)
    a.d.polygon(pts(top), fill=light)
    # entalhes laterais (recorte com a cor de fundo transparente)
    for ex in (12, 116):
        c2 = rot(cx, cy, [(ex, 64)], -10)[0]
        a.ellipse(c2[0] - 7, c2[1] - 7, c2[0] + 7, c2[1] + 7, (0, 0, 0, 0), ol=0)
        a.d.arc((P(c2[0] - 7 - OL / 2, c2[1] - 7 - OL / 2), P(c2[0] + 7 + OL / 2, c2[1] + 7 + OL / 2)),
                0, 360, fill=INK, width=W(OL))
    # picote
    for k in range(7):
        y = 42 + k * 7.4
        seg = rot(cx, cy, [(88, y), (88, y + 3.6)], -10)
        a.d.line(pts(seg), fill=dark, width=W(2.6))
    # Z do servidor e estrela
    a.poly(rot(cx, cy, z_glyph(50, 66, 34), -10), (34, 30, 36, 255), ol=0)
    a.poly(rot(cx, cy, z_glyph(48.5, 64.5, 34), -10), (250, 250, 246, 255), ol=2.2)
    star = []
    for k in range(10):
        ang = math.radians(-90 + k * 36)
        r = 8 if k % 2 == 0 else 3.4
        star.append((102 + r * math.cos(ang), 66 + r * math.sin(ang)))
    a.poly(rot(cx, cy, star, -10), light, ol=1.8)
    return a.done()


def voucher_100():
    return _voucher((176, 182, 194, 255), (216, 222, 232, 255), (120, 126, 140, 255))


def voucher_200():
    return _voucher((222, 168, 52, 255), (250, 214, 110, 255), (160, 112, 28, 255))


def pe_de_cabra():
    a = Art()
    a.shadow(64, 112, 46, 7)
    steel, hi = (92, 98, 110, 255), (168, 176, 190, 255)
    cx, cy, r, w = 94, 32, 15, 12
    # gancho: contorno inteiro primeiro (haste + arco + garra), depois o aco por cima
    hook = [(cx + r * math.cos(math.radians(a0)), cy + r * math.sin(math.radians(a0))) for a0 in range(180, 385, 8)]
    shaft = [(24, 110), (cx - r, cy)]
    claw = [hook[-1], (hook[-1][0] - 4, hook[-1][1] + 9)]
    for seq in (shaft, hook, claw):
        a.line(seq, INK, w + OL * 2, ol=0)
    for seq in (shaft, hook, claw):
        a.line(seq, steel, w, ol=0)
    a.d.line(pts([(27, 104), (cx - r - 1, cy + 2)]), fill=hi, width=W(2.6))
    a.d.line(pts(hook[2:12]), fill=hi, width=W(2.6), joint="curve")
    # ponta chata (bico) embaixo
    a.poly([(14, 110), (26, 100), (32, 108), (20, 118)], (120, 128, 142, 255), ol=2.6)
    # fita vermelha no cabo
    for k in range(4):
        t = 0.30 + k * 0.075
        x, y = 24 + (cx - r - 24) * t, 110 + (cy - 110) * t
        seg = rot(x, y, [(x - 8, y), (x + 8, y)], 38)
        a.d.line(pts(seg), fill=(190, 44, 48, 255), width=W(4.6))
    return a.done()


def feijao():
    a = Art()
    a.shadow(64, 112, 40, 7)
    x0, x1, y0, y1 = 30, 98, 30, 102
    a.rrect(x0, y0, x1, y1, 4, (176, 182, 192, 255))
    # rotulo
    a.d.rectangle((P(x0, 44), P(x1, 90)), fill=(214, 120, 52, 255))
    a.d.rectangle((P(x0, 44), P(x1, 50)), fill=(240, 168, 84, 255))
    a.d.rectangle((P(x0, 86), P(x1, 90)), fill=(170, 84, 34, 255))
    a.d.line(pts([(x0, 44), (x1, 44)]), fill=INK, width=W(2))
    a.d.line(pts([(x0, 90), (x1, 90)]), fill=INK, width=W(2))
    # tigela de feijoes no rotulo
    a.ellipse(46, 56, 82, 82, (250, 236, 210, 255), ol=2)
    for (bx, by) in ((54, 65), (62, 61), (70, 64), (58, 71), (66, 70), (74, 71), (62, 77)):
        a.ellipse(bx - 4.4, by - 3, bx + 4.4, by + 3, (150, 74, 44, 255), ol=1.2)
        a.d.ellipse((P(bx - 2.4, by - 1.8), P(bx, by - 0.6)), fill=(206, 130, 92, 255))
    # tampa (elipse) e frisos
    a.ellipse(x0, 22, x1, 38, (204, 210, 220, 255))
    a.ellipse(x0 + 6, 25, x1 - 6, 35, (150, 156, 168, 255), ol=1.4)
    for y in (96, 99):
        a.d.line(pts([(x0 + 2, y), (x1 - 2, y)]), fill=(128, 134, 146, 255), width=W(1.4))
    a.d.rectangle((P(x0 + 6, 52), P(x0 + 10, 84)), fill=(255, 220, 160, 110))
    return a.done()


def machado():
    a = Art()
    a.shadow(64, 112, 50, 8)
    # pedra de afiar (atras, a direita)
    a.rrect(70, 88, 118, 106, 4, (112, 116, 124, 255))
    a.d.rectangle((P(72, 90), P(116, 94)), fill=(150, 154, 162, 255))
    # cabo
    wood, wood_hi = (150, 98, 52, 255), (196, 140, 82, 255)
    a.line([(24, 110), (82, 22)], wood, 9)
    a.d.line(pts([(26, 104), (80, 24)]), fill=wood_hi, width=W(2.2))
    # cabeca
    head = [(68, 22), (92, 16), (112, 26), (114, 54), (100, 60), (86, 44), (74, 44)]
    a.poly(head, (110, 116, 128, 255))
    edge = [(108, 26), (112, 27), (114, 54), (110, 56)]
    a.d.polygon(pts(edge), fill=(214, 220, 230, 255))
    a.d.polygon(pts([(74, 26), (90, 21), (94, 26), (78, 30)]), fill=(150, 156, 170, 255))
    a.rrect(70, 20, 84, 46, 2, (78, 82, 92, 255), ol=2)
    return a.done()


def presente():
    a = Art()
    a.shadow(64, 110, 46, 8)
    a.rrect(24, 54, 104, 104, 4, (52, 54, 62, 255))
    a.rrect(18, 40, 110, 58, 4, (66, 68, 78, 255))
    gold = (222, 176, 64, 255)
    a.d.rectangle((P(57, 40), P(71, 104)), fill=gold)
    a.d.rectangle((P(57, 40), P(60, 104)), fill=(250, 214, 110, 255))
    a.ellipse(36, 20, 62, 42, gold, ol=2.4)
    a.ellipse(66, 20, 92, 42, gold, ol=2.4)
    a.ellipse(42, 26, 56, 36, (52, 54, 62, 255), ol=0)
    a.ellipse(72, 26, 86, 36, (52, 54, 62, 255), ol=0)
    a.ellipse(56, 30, 72, 44, (236, 196, 84, 255), ol=2.4)
    return a.done()


def veiculo():
    a = Art()
    a.shadow(64, 106, 54, 7)
    body = [(10, 80), (14, 62), (36, 58), (50, 40), (86, 40), (102, 58), (116, 64), (118, 82), (10, 82)]
    a.poly(body, (70, 74, 84, 255))
    a.d.polygon(pts([(14, 66), (116, 68), (116, 72), (12, 70)]), fill=(196, 42, 46, 255))
    a.poly([(42, 58), (54, 45), (66, 45), (66, 58)], (150, 196, 224, 255), ol=2)
    a.poly([(70, 58), (70, 45), (84, 45), (96, 58)], (150, 196, 224, 255), ol=2)
    for cx in (34, 94):
        a.ellipse(cx - 14, 72, cx + 14, 100, (34, 34, 38, 255))
        a.ellipse(cx - 6, 80, cx + 6, 92, (160, 166, 176, 255), ol=1.6)
    a.ellipse(110, 64, 117, 70, (250, 232, 150, 255), ol=1.4)
    return a.done()


def bau():
    a = Art()
    # brilho atras do bau (premio final)
    glow = Image.new("RGBA", (C, C), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse((P(16, 14), P(112, 98)), fill=(250, 214, 110, 90))
    glow = glow.filter(ImageFilter.GaussianBlur(10 * SS))
    a.img = Image.alpha_composite(a.img, glow)
    a.d = ImageDraw.Draw(a.img)
    a.shadow(64, 108, 50, 8)
    wood, wood_l, wood_d = (132, 78, 42, 255), (166, 104, 58, 255), (96, 56, 30, 255)
    gold, gold_l = (222, 176, 64, 255), (250, 214, 110, 255)
    # tampa aberta (fundo) e moedas saindo
    a.poly([(20, 52), (26, 26), (102, 26), (108, 52)], wood_d)
    a.d.polygon(pts([(28, 30), (100, 30), (102, 38), (26, 38)]), fill=wood)
    for cx, cy in ((40, 50), (54, 46), (68, 48), (82, 45), (90, 51), (48, 54), (76, 54)):
        a.ellipse(cx - 7, cy - 7, cx + 7, cy + 7, gold, ol=2.2)
        a.ellipse(cx - 3.5, cy - 4.5, cx + 1, cy - 1, gold_l, ol=0)
    # corpo
    a.rrect(16, 56, 112, 102, 4, wood)
    a.d.rectangle((P(16, 56), P(112, 62)), fill=wood_l)
    for y in (74, 88):
        a.d.line(pts([(18, y), (110, y)]), fill=wood_d, width=W(2))
    # ferragens douradas
    for x0 in (16, 100):
        a.rrect(x0, 56, x0 + 12, 102, 2, gold, ol=2.2)
        a.d.rectangle((P(x0 + 2, 58), P(x0 + 4, 100)), fill=gold_l)
    a.rrect(52, 64, 76, 92, 4, gold, ol=2.4)
    a.poly(z_glyph(64, 78, 18), (34, 30, 36, 255), ol=0)
    # brilhos
    for (sx, sy, r) in ((22, 22, 6), (106, 18, 5), (112, 44, 4)):
        star = []
        for k in range(8):
            ang = math.radians(-90 + k * 45)
            rr = r if k % 2 == 0 else r * 0.35
            star.append((sx + rr * math.cos(ang), sy + rr * math.sin(ang)))
        a.poly(star, (255, 246, 214, 255), ol=0)
    return a.done()



# ---- ilustracoes do passe / apoiador ------------------------------------------------------------

def star_pts(cx, cy, r_out, r_in, n=5, start=-90):
    out = []
    for k in range(n * 2):
        ang = math.radians(start + k * 180 / n)
        r = r_out if k % 2 == 0 else r_in
        out.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    return out


def glow(a, box, color, blur):
    layer = Image.new("RGBA", (C, C), (0, 0, 0, 0))
    ImageDraw.Draw(layer).ellipse((P(box[0], box[1]), P(box[2], box[3])), fill=color)
    layer = layer.filter(ImageFilter.GaussianBlur(blur * SS))
    a.img = Image.alpha_composite(a.img, layer)
    a.d = ImageDraw.Draw(a.img)


# ---- recompensas novas ---------------------------------------------------------------------------

def atadura():
    a = Art()
    a.shadow(64, 110, 48, 8)
    cream, shade, edge = (244, 238, 224, 255), (214, 204, 184, 255), (188, 176, 154, 255)
    # faixa solta saindo do rolo da frente
    a.poly([(70, 92), (118, 98), (116, 108), (68, 102)], cream, ol=2.4)
    a.d.line(pts([(80, 98), (112, 102)]), fill=edge, width=W(1.4))
    # rolo de tras
    a.ellipse(20, 30, 66, 52, cream)
    a.rrect(20, 41, 66, 80, 2, cream, ol=0)
    a.d.line(pts([(20, 41), (20, 80)]), fill=INK, width=W(OL * 2))
    a.d.line(pts([(66, 41), (66, 80)]), fill=INK, width=W(OL * 2))
    a.ellipse(20, 69, 66, 91, shade)
    a.ellipse(20, 30, 66, 52, cream)
    a.ellipse(36, 36, 50, 46, edge, ol=1.6)
    # rolo da frente
    a.ellipse(50, 50, 104, 76, cream)
    a.d.rectangle((P(50, 63), P(104, 96)), fill=cream)
    a.d.line(pts([(50, 63), (50, 96)]), fill=INK, width=W(OL * 2))
    a.d.line(pts([(104, 63), (104, 96)]), fill=INK, width=W(OL * 2))
    a.ellipse(50, 83, 104, 109, shade)
    a.d.rectangle((P(52, 63), P(102, 95)), fill=cream)
    a.ellipse(50, 50, 104, 76, cream)
    a.ellipse(68, 57, 86, 69, edge, ol=1.6)
    for y in (72, 80, 88):
        a.d.arc((P(52, y - 10), P(102, y + 10)), 20, 160, fill=edge, width=W(1.2))
    # cruz vermelha pequena
    a.d.rectangle((P(30.5, 58), P(35.5, 70)), fill=(196, 40, 44, 255))
    a.d.rectangle((P(27, 61.5), P(39, 66.5)), fill=(196, 40, 44, 255))
    return a.done()


def agua():
    a = Art()
    a.shadow(64, 112, 30, 7)
    blue, deep, hi = (120, 182, 226, 225), (70, 138, 200, 240), (214, 238, 252, 220)
    body = [(42, 44), (50, 32), (78, 32), (86, 44), (88, 104), (84, 110), (44, 110), (40, 104)]
    a.poly(body, blue)
    a.d.polygon(pts([(44, 86), (84, 86), (86, 104), (82, 107), (46, 107), (42, 104)]), fill=deep)
    a.rrect(52, 20, 76, 33, 2, (40, 100, 176, 255))
    for x in (56, 61, 66, 71):
        a.d.line(pts([(x, 22), (x, 31)]), fill=(28, 74, 140, 255), width=W(1.2))
    a.rrect(42, 56, 86, 78, 2, (236, 244, 250, 255), ol=1.8)
    a.poly([(52, 70), (58, 60), (64, 70), (58, 74)], (70, 138, 200, 255), ol=0)   # gota
    a.d.ellipse((P(52.5, 64), P(63.5, 75)), fill=(70, 138, 200, 255))
    a.d.rectangle((P(46, 40), P(50, 102)), fill=hi)
    return a.done()


def pregos():
    a = Art()
    a.shadow(64, 112, 48, 8)
    card, card_d, card_l = (184, 138, 86, 255), (148, 104, 60, 255), (210, 168, 112, 255)
    # pregos saindo da caixa
    steel, head = (150, 156, 170, 255), (110, 116, 128, 255)
    for (x, top, ang) in ((40, 22, -14), (52, 16, -5), (64, 20, 6), (76, 14, 12), (88, 24, 20), (58, 30, -20)):
        seq = rot(x, 60, [(x, top), (x, 62)], ang)
        a.line(seq, steel, 3.2, ol=1.6)
        hx, hy = seq[0]
        a.ellipse(hx - 5, hy - 2.4, hx + 5, hy + 2.4, head, ol=1.6)
    # caixa aberta
    a.poly([(22, 56), (106, 56), (100, 106), (28, 106)], card)
    a.d.polygon(pts([(26, 60), (102, 60), (101, 66), (27, 66)]), fill=card_l)
    a.poly([(22, 56), (12, 44), (40, 44), (46, 56)], card_d, ol=2.4)        # abas
    a.poly([(106, 56), (116, 44), (88, 44), (82, 56)], card_d, ol=2.4)
    a.rrect(42, 74, 86, 96, 2, (240, 230, 206, 255), ol=1.8)
    for k in range(3):
        y = 79 + k * 6
        a.d.line(pts([(48, y), (80, y)]), fill=(120, 110, 96, 255), width=W(1.6))
    return a.done()


def kit_curativos():
    a = Art()
    a.shadow(64, 112, 52, 8)
    white, shade, red = (240, 238, 232, 255), (206, 204, 198, 255), (200, 42, 46, 255)
    a.arc((44, 18, 84, 50), 190, 350, (90, 94, 104, 255), 6)                # alca
    a.rrect(14, 38, 114, 104, 8, white)
    a.d.rounded_rectangle((P(14, 88), P(114, 104)), radius=W(8), fill=shade)
    a.d.rectangle((P(14, 88), P(114, 92)), fill=shade)
    a.d.line(pts([(14, 52), (114, 52)]), fill=(150, 148, 142, 255), width=W(2))
    a.rrect(56, 48, 72, 56, 1.5, (110, 114, 124, 255), ol=1.6)              # trava
    a.d.rectangle((P(57, 60), P(71, 92)), fill=red)
    a.d.rectangle((P(48, 69), P(80, 83)), fill=red)
    a.d.rectangle((P(18, 42), P(22, 86)), fill=(255, 255, 255, 200))
    # rolo de atadura na frente, a direita
    cream, edge = (244, 238, 224, 255), (188, 176, 154, 255)
    a.ellipse(88, 82, 118, 112, cream, ol=2.4)
    a.ellipse(97, 91, 109, 103, edge, ol=1.4)
    return a.done()


def voucher_300():
    """Vale dourado com brilho: para o grande premio em zPoints."""
    a = Art()
    glow(a, (10, 18, 118, 108), (255, 214, 110, 110), 12)
    base = _voucher((222, 168, 52, 255), (250, 214, 110, 255), (160, 112, 28, 255))
    big = base.resize((C, C), Image.LANCZOS)
    a.img = Image.alpha_composite(a.img, big)
    a.d = ImageDraw.Draw(a.img)
    for (sx, sy, r) in ((18, 24, 7), (108, 20, 6), (114, 96, 5), (14, 92, 4)):
        a.poly(star_pts(sx, sy, r, r * 0.35, 4, -90), (255, 246, 214, 255), ol=0)
    return a.done()


# ---- beneficios ----------------------------------------------------------------------------------

def ben_apoiador():
    a = Art()
    glow(a, (16, 30, 112, 118), (255, 214, 110, 70), 10)
    a.shadow(64, 116, 30, 5)
    # fitas
    a.poly([(40, 8), (60, 8), (70, 58), (52, 62)], (196, 42, 46, 255))
    a.poly([(88, 8), (68, 8), (58, 58), (76, 62)], (160, 30, 36, 255))
    a.d.polygon(pts([(46, 10), (52, 10), (60, 56), (56, 57)]), fill=(232, 210, 140, 255))
    a.d.polygon(pts([(82, 10), (76, 10), (68, 56), (72, 57)]), fill=(232, 210, 140, 255))
    # medalha
    a.ellipse(26, 46, 102, 122, (214, 160, 44, 255))
    a.ellipse(34, 54, 94, 114, (250, 210, 100, 255), ol=2)
    a.poly(star_pts(64, 85, 22, 9), (196, 140, 30, 255), ol=0)
    a.poly(star_pts(63, 83, 22, 9), (255, 240, 190, 255), ol=2.2)
    a.d.arc((P(36, 56), P(92, 112)), 200, 260, fill=(255, 244, 210, 255), width=W(3))
    return a.done()


def ben_zpoints():
    a = Art()
    a.shadow(64, 112, 50, 8)
    gold, gold_d, gold_l = (222, 172, 56, 255), (170, 122, 30, 255), (252, 220, 120, 255)
    # pilha de moedas a esquerda
    for k in range(5):
        y = 98 - k * 9
        a.ellipse(14, y - 8, 60, y + 8, gold_d)
        a.ellipse(14, y - 11, 60, y + 5, gold)
    a.ellipse(22, 51, 52, 61, gold_l, ol=0)
    # moeda grande em pe com o Z
    a.ellipse(46, 30, 116, 100, gold_d)
    a.ellipse(50, 30, 114, 96, gold)
    a.ellipse(58, 38, 106, 88, gold_l, ol=2)
    a.poly(z_glyph(83, 64, 28), (120, 80, 16, 255), ol=0)
    a.poly(z_glyph(82, 63, 28), (255, 248, 226, 255), ol=2)
    for (sx, sy, r) in ((108, 22, 6), (40, 26, 4)):
        a.poly(star_pts(sx, sy, r, r * 0.35, 4, -90), (255, 246, 214, 255), ol=0)
    return a.done()


def ben_safehouse():
    a = Art()
    a.shadow(60, 112, 50, 8)
    wall, wall_d = (196, 176, 140, 255), (160, 140, 106, 255)
    roof, roof_d = (150, 64, 50, 255), (112, 46, 36, 255)
    a.rrect(20, 58, 96, 106, 2, wall)
    a.d.rectangle((P(20, 94), P(96, 106)), fill=wall_d)
    a.poly([(10, 62), (58, 22), (106, 62)], roof)
    a.d.polygon(pts([(18, 60), (58, 28), (62, 32), (24, 62)]), fill=(186, 90, 70, 255))
    a.rrect(46, 76, 66, 106, 2, (96, 62, 40, 255), ol=2.2)                  # porta
    a.rrect(26, 68, 40, 82, 1, (250, 214, 120, 255), ol=2)                  # janela acesa
    a.rrect(74, 68, 88, 82, 1, (250, 214, 120, 255), ol=2)
    a.d.line(pts([(33, 68), (33, 82)]), fill=INK, width=W(1.4))
    a.d.line(pts([(81, 68), (81, 82)]), fill=INK, width=W(1.4))
    # selo "+" dourado: expansao
    a.ellipse(84, 76, 120, 112, (222, 172, 56, 255))
    a.ellipse(88, 80, 116, 108, (252, 214, 110, 255), ol=0)
    a.d.rectangle((P(99, 85), P(105, 103)), fill=(110, 72, 14, 255))
    a.d.rectangle((P(93, 91), P(111, 97)), fill=(110, 72, 14, 255))
    return a.done()


def ben_veiculo():
    a = Art()
    a.img = Image.alpha_composite(a.img, veiculo().resize((C, C), Image.LANCZOS))
    a.d = ImageDraw.Draw(a.img)
    # escudo dourado com cadeado
    sh = [(80, 8), (116, 18), (114, 48), (98, 66), (80, 72), (62, 66), (46, 48), (44, 18)]
    sh = [(x + 2, y) for x, y in sh]
    a.poly(sh, (222, 172, 56, 255))
    inner = [(82, 15), (110, 23), (108, 47), (96, 60), (82, 65), (68, 60), (56, 47), (54, 23)]
    a.d.polygon(pts(inner), fill=(252, 214, 110, 255))
    a.arc((72, 22, 92, 44), 180, 360, (110, 72, 14, 255), 4, ol=0)
    a.rrect(68, 34, 96, 54, 3, (110, 72, 14, 255), ol=0)
    a.ellipse(79, 39, 85, 45, (252, 214, 110, 255), ol=0)
    return a.done()


# ---- emblema da temporada ------------------------------------------------------------------------

def emblema():
    a = Art()
    glow(a, (8, 8, 120, 120), (255, 200, 90, 70), 12)
    leaf, leaf_d = (196, 150, 50, 255), (150, 108, 30, 255)
    # louros dos dois lados: folhas pontudas ao longo de um arco
    def leaf_poly(cx, cy, ang, ln, wd):
        seq = []
        for k in range(16):
            t = k / 15 * math.pi * 2
            seq.append((cx + math.cos(t) * ln, cy + math.sin(t) * wd * (1 - 0.35 * math.cos(t))))
        return rot(cx, cy, seq, ang)
    for side in (-1, 1):
        for k in range(6):
            t = k / 5
            th = math.radians(100 + t * 95)          # da base ate o alto do arco
            r = 50
            cx = 64 + side * (-math.cos(th)) * r
            cy = 100 - math.sin(th) * r * 0.95
            tang = math.degrees(math.atan2(math.cos(th) * 0.95, side * math.sin(th))) + side * 35
            a.poly(leaf_poly(cx, cy, tang, 9, 4.2), leaf if k % 2 == 0 else leaf_d, ol=1.6)
    # escudo
    shield = [(64, 16), (100, 26), (98, 66), (86, 90), (64, 106), (42, 90), (30, 66), (28, 26)]
    a.poly(shield, (214, 160, 44, 255))
    inner = [(64, 24), (92, 32), (90, 64), (80, 84), (64, 97), (48, 84), (38, 64), (36, 32)]
    a.d.polygon(pts(inner), fill=(40, 34, 38, 255))
    a.d.polygon(pts([(64, 24), (92, 32), (91, 44), (37, 44), (36, 32)]), fill=(60, 50, 52, 255))
    a.poly(z_glyph(64, 64, 34), (120, 84, 18, 255), ol=0)
    a.poly(z_glyph(63, 62, 34), (252, 214, 110, 255), ol=2)
    a.poly(star_pts(64, 12, 10, 4), (255, 236, 170, 255), ol=2)
    # fita vermelha embaixo
    a.poly([(30, 100), (98, 100), (104, 116), (24, 116)], (176, 36, 40, 255), ol=2.4)
    a.d.polygon(pts([(32, 102), (96, 102), (98, 106), (30, 106)]), fill=(214, 70, 70, 255))
    return a.done()


# ---- trofeus (podio, premiacao de temporada) ------------------------------------------------------

METALS = {
    # base, sombra, luz, brilho
    "ouro": ((222, 172, 56, 255), (166, 118, 28, 255), (252, 214, 110, 255), (255, 244, 206, 255)),
    "prata": ((176, 184, 196, 255), (122, 130, 144, 255), (220, 226, 234, 255), (250, 252, 255, 255)),
    "bronze": ((196, 122, 70, 255), (140, 82, 44, 255), (232, 164, 110, 255), (255, 222, 190, 255)),
}


def _trofeu(metal, place):
    base, dark, light, shine = METALS[metal]
    a = Art()
    if metal == "ouro":
        glow(a, (10, 6, 118, 110), (255, 210, 100, 80), 12)
    a.shadow(64, 116, 36, 6)
    # alcas
    a.arc((14, 26, 50, 66), 90, 270, dark, 6)
    a.arc((78, 26, 114, 66), 270, 450, dark, 6)
    # taca
    cup = [(28, 18), (100, 18), (98, 40), (90, 60), (76, 72), (52, 72), (38, 60), (30, 40)]
    a.poly(cup, base)
    a.d.polygon(pts([(84, 22), (96, 22), (94, 40), (86, 58), (78, 66), (84, 40)]), fill=dark)
    a.d.polygon(pts([(36, 22), (46, 22), (46, 46), (50, 64), (42, 58), (36, 42)]), fill=light)
    a.rrect(24, 12, 104, 22, 3, light)                                     # borda
    a.d.rectangle((P(30, 15), P(70, 17)), fill=shine)
    # haste e no
    a.poly([(56, 72), (72, 72), (70, 86), (58, 86)], dark)
    a.ellipse(52, 82, 76, 92, base, ol=2.4)
    # base em degraus
    a.rrect(40, 92, 88, 102, 2, base)
    a.rrect(32, 102, 96, 114, 3, (52, 44, 48, 255))
    a.d.rectangle((P(36, 105), P(92, 107)), fill=(84, 72, 76, 255))
    # numero do lugar na placa e estrela na taca
    a.poly(star_pts(64, 42, 13, 5.5), dark, ol=0)
    a.poly(star_pts(63, 40, 13, 5.5), shine, ol=2)
    plate = {"1": light, "2": light, "3": light}[place]
    a.rrect(56, 104, 72, 113, 1.5, plate, ol=1.4)
    if metal == "ouro":
        for (sx, sy, r) in ((110, 14, 6), (18, 20, 4), (106, 70, 3.5)):
            a.poly(star_pts(sx, sy, r, r * 0.35, 4, -90), shine, ol=0)
    return a.done()


def trofeu_ouro():
    return _trofeu("ouro", "1")


def trofeu_prata():
    return _trofeu("prata", "2")


def trofeu_bronze():
    return _trofeu("bronze", "3")


# ---- emblemas das faccoes --------------------------------------------------------------------------

def emblema_faccoes():
    """Escudo com duas bandeiras cruzadas atras: faccoes / grupo."""
    a = Art()
    a.shadow(64, 116, 40, 6)
    pole = (110, 84, 60, 255)
    # bandeiras cruzadas (mastros + pano)
    a.line([(22, 112), (88, 10)], pole, 4)
    a.line([(106, 112), (40, 10)], pole, 4)
    a.poly([(86, 12), (116, 18), (108, 30), (118, 42), (80, 40)], (196, 42, 46, 255), ol=2.4)
    a.d.polygon(pts([(88, 16), (110, 21), (104, 28), (86, 26)]), fill=(226, 84, 84, 255))
    a.poly([(42, 12), (12, 18), (20, 30), (10, 42), (48, 40)], (70, 120, 190, 255), ol=2.4)
    a.d.polygon(pts([(40, 16), (18, 21), (24, 28), (42, 26)]), fill=(120, 164, 222, 255))
    # escudo
    sh = [(64, 34), (96, 42), (94, 74), (84, 94), (64, 108), (44, 94), (34, 74), (32, 42)]
    a.poly(sh, (78, 82, 92, 255))
    inner = [(64, 41), (89, 47), (87, 73), (79, 89), (64, 100), (49, 89), (41, 73), (39, 47)]
    a.d.polygon(pts(inner), fill=(52, 54, 62, 255))
    a.d.polygon(pts([(64, 41), (89, 47), (88, 58), (40, 58), (39, 47)]), fill=(68, 70, 80, 255))
    # tres figuras (grupo)
    for cx, s, col in ((52, 0.8, (170, 176, 188, 255)), (76, 0.8, (170, 176, 188, 255)), (64, 1.0, (236, 238, 242, 255))):
        a.ellipse(cx - 6 * s, 60 - 4 * s, cx + 6 * s, 72 - 4 * s, col, ol=1.6)
        a.poly([(cx - 10 * s, 92), (cx - 9 * s, 80 - 2 * s), (cx, 74 - 2 * s), (cx + 9 * s, 80 - 2 * s), (cx + 10 * s, 92)], col, ol=1.6)
    return a.done()


def emblema_megafone():
    """Megafone com ondas: anuncio / recrutamento (quadro Procuro faccao vazio)."""
    a = Art()
    a.shadow(60, 112, 40, 6)
    body, dark, light = (226, 228, 232, 255), (160, 164, 172, 255), (252, 252, 254, 255)
    # cone
    a.poly([(30, 50), (84, 22), (92, 26), (92, 94), (84, 98), (30, 72)], body)
    a.d.polygon(pts([(36, 66), (86, 90), (86, 96), (32, 72)]), fill=dark)
    a.d.polygon(pts([(36, 52), (82, 28), (84, 34), (38, 56)]), fill=light)
    a.ellipse(82, 22, 100, 98, (196, 42, 46, 255))                         # boca
    a.ellipse(87, 30, 97, 90, (130, 26, 30, 255), ol=0)
    # traseira e cabo
    a.rrect(16, 46, 34, 76, 4, (70, 74, 84, 255))
    a.poly([(40, 72), (52, 76), (48, 104), (36, 102)], (70, 74, 84, 255))
    # ondas
    for k, r in enumerate((10, 18)):
        a.arc((100 - r, 60 - r * 1.6, 100 + r * 1.2, 60 + r * 1.6), 300, 420, (252, 214, 110, 255), 3.4, ol=1.6)
    return a.done()


def emblema_carta():
    """Envelope com selo de cera: caixa de entrada vazia."""
    a = Art()
    a.shadow(64, 108, 48, 7)
    paper, paper_d, paper_l = (236, 228, 208, 255), (200, 188, 160, 255), (250, 246, 234, 255)
    a.rrect(14, 34, 114, 100, 4, paper)
    a.d.polygon(pts([(14, 100), (64, 62), (114, 100)]), fill=paper_d)
    a.d.line(pts([(14, 100), (64, 62), (114, 100)]), fill=INK, width=W(2))
    a.poly([(14, 36), (114, 36), (64, 74)], paper_l, ol=2.4)                # aba
    # selo de cera com Z
    a.ellipse(50, 56, 78, 84, (176, 36, 40, 255))
    a.ellipse(54, 60, 74, 80, (206, 60, 60, 255), ol=0)
    a.poly(z_glyph(64, 70, 12), (120, 20, 24, 255), ol=0)
    return a.done()


# ---- banner --------------------------------------------------------------------------------------

BW, BH, BS = 1024, 256, 2


def banner():
    w, h = BW * BS, BH * BS
    rnd = random.Random(42)
    img = Image.new("RGBA", (w, h), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)
    horizon = int(h * 0.80)

    # ceu: escuro em cima -> ambar no horizonte
    stops = [(0.0, (18, 16, 22)), (0.45, (52, 30, 32)), (0.70, (150, 74, 40)), (0.80, (224, 132, 58)), (1.0, (224, 132, 58))]
    for y in range(h):
        t = y / h
        for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
            if t0 <= t <= t1:
                k = (t - t0) / (t1 - t0) if t1 > t0 else 0
                c = tuple(round(c0[i] + (c1[i] - c0[i]) * k) for i in range(3))
                break
        d.line([(0, y), (w, y)], fill=c + (255,))

    # sol com brilho
    sx, sy, sr = int(w * 0.72), int(horizon - 20 * BS), 62 * BS
    g = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(g).ellipse((sx - sr * 2.6, sy - sr * 2.6, sx + sr * 2.6, sy + sr * 2.6), fill=(255, 170, 70, 90))
    g = g.filter(ImageFilter.GaussianBlur(50 * BS))
    img = Image.alpha_composite(img, g)
    d = ImageDraw.Draw(img)
    d.ellipse((sx - sr, sy - sr, sx + sr, sy + sr), fill=(255, 200, 110, 255))
    d.ellipse((sx - sr * 0.8, sy - sr * 0.8, sx + sr * 0.8, sy + sr * 0.8), fill=(255, 222, 150, 255))

    # nuvens finas na frente do sol
    for (cy, x0, x1, a) in ((0.52, 0.55, 0.95, 120), (0.60, 0.40, 0.80, 90), (0.38, 0.62, 1.0, 70)):
        cl = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        ImageDraw.Draw(cl).rounded_rectangle((w * x0, h * cy, w * x1, h * cy + 7 * BS), radius=4 * BS, fill=(70, 34, 34, a))
        cl = cl.filter(ImageFilter.GaussianBlur(3 * BS))
        img = Image.alpha_composite(img, cl)
    d = ImageDraw.Draw(img)

    # cidade distante (silhueta clara)
    far = (82, 44, 40, 255)
    x = int(w * 0.20)
    while x < w:
        bw = rnd.randint(18, 46) * BS
        bh = rnd.randint(24, 64) * BS
        d.rectangle((x, horizon - bh, x + bw, horizon), fill=far)
        if rnd.random() < 0.3:
            d.rectangle((x + bw // 2 - BS, horizon - bh - 14 * BS, x + bw // 2 + BS, horizon - bh), fill=far)
        x += bw + rnd.randint(0, 6) * BS

    # neblina baixa
    fog = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(fog).rectangle((0, horizon - 30 * BS, w, horizon + 6 * BS), fill=(230, 140, 70, 70))
    fog = fog.filter(ImageFilter.GaussianBlur(12 * BS))
    img = Image.alpha_composite(img, fog)
    d = ImageDraw.Draw(img)

    # cidade perto em ruinas (silhueta escura) com janelas acesas
    near = (16, 12, 16, 255)
    x = int(w * 0.30)
    while x < w:
        if abs(x - sx) < 70 * BS:          # vao na frente do sol
            x += 110 * BS
            continue
        bw = rnd.randint(34, 70) * BS
        bh = rnd.randint(50, 120) * BS
        top = horizon - bh
        # telhado quebrado: serrilha
        poly = [(x, horizon), (x, top)]
        steps = rnd.randint(2, 4)
        for s in range(1, steps + 1):
            px = x + bw * s / steps
            py = top + (rnd.randint(0, 22) * BS if rnd.random() < 0.6 else 0)
            poly.append((px - bw / steps / 2, py))
            poly.append((px, top + rnd.randint(-4, 8) * BS))
        poly.append((x + bw, horizon))
        d.polygon(poly, fill=near)
        for wy in range(top + 14 * BS, horizon - 12 * BS, 14 * BS):
            for wx in range(x + 6 * BS, x + bw - 8 * BS, 12 * BS):
                if rnd.random() < 0.07:
                    d.rectangle((wx, wy, wx + 4 * BS, wy + 6 * BS), fill=(250, 190, 90, 255))
        if rnd.random() < 0.25:   # caixa d'agua
            cx = x + bw // 2
            d.rectangle((cx - 2 * BS, top - 18 * BS, cx + 2 * BS, top), fill=near)
            d.ellipse((cx - 12 * BS, top - 34 * BS, cx + 12 * BS, top - 16 * BS), fill=near)
        x += bw + rnd.randint(4, 24) * BS

    # chao e estrada
    for y in range(horizon, h):
        t = (y - horizon) / (h - horizon)
        c = (round(92 - 70 * t), round(52 - 40 * t), round(34 - 22 * t), 255)
        d.line([(0, y), (w, y)], fill=c)
    d.line([(int(w * 0.25), horizon + 22 * BS), (w, horizon + 22 * BS)], fill=(40, 32, 30, 255), width=2 * BS)
    for k in range(int(w * 0.3), w, 60 * BS):
        d.rectangle((k, horizon + 34 * BS, k + 28 * BS, horizon + 36 * BS), fill=(90, 70, 50, 255))

    # postes com fios
    poles = [int(w * f) for f in (0.36, 0.56, 0.76, 0.96)]
    for px in poles:
        d.rectangle((px - 2 * BS, horizon - 120 * BS, px + 2 * BS, horizon + 4 * BS), fill=near)
        d.rectangle((px - 16 * BS, horizon - 114 * BS, px + 16 * BS, horizon - 110 * BS), fill=near)
    for p0, p1 in zip(poles, poles[1:]):
        for off in (-14, 14):
            seq = []
            for k in range(41):
                t = k / 40
                seq.append((p0 + off * BS + (p1 - p0) * t, horizon - 112 * BS + math.sin(math.pi * t) * 18 * BS))
            d.line(seq, fill=near, width=BS)

    # zumbis caminhando (silhuetas)
    def zombie(zx, s, flip=1):
        zx, gy = int(zx), horizon + 40 * BS
        sc = s * BS
        head = (zx + 2 * sc * flip, gy - 46 * sc)
        d.ellipse((head[0] - 5 * sc, head[1] - 5 * sc, head[0] + 5 * sc, head[1] + 5 * sc), fill=near)
        torso = [(zx - 6 * sc, gy - 40 * sc), (zx + 6 * sc, gy - 40 * sc), (zx + 5 * sc, gy - 18 * sc), (zx - 5 * sc, gy - 18 * sc)]
        torso = [(zx + (px - zx) * flip + 3 * sc * flip, py) for px, py in torso]
        d.polygon(torso, fill=near)
        for dy in (36, 32):   # bracos esticados
            d.line([(zx + 4 * sc * flip, gy - dy * sc), (zx + 20 * sc * flip, gy - (dy - 2) * sc)], fill=near, width=int(3.4 * sc))
        d.line([(zx, gy - 20 * sc), (zx - 6 * sc * flip, gy)], fill=near, width=int(4 * sc))
        d.line([(zx + 2 * sc * flip, gy - 20 * sc), (zx + 9 * sc * flip, gy)], fill=near, width=int(4 * sc))

    zombie(w * 0.47, 1.7, 1)
    zombie(w * 0.545, 1.45, 1)
    zombie(w * 0.80, 1.9, -1)
    zombie(w * 0.90, 1.55, 1)

    # passaros
    for (bx, by, s) in ((0.60, 0.20, 1.0), (0.64, 0.16, 0.8), (0.86, 0.26, 0.9), (0.90, 0.22, 0.7)):
        cx, cy, r = w * bx, h * by, 8 * BS * s
        d.line([(cx - r, cy - r * 0.4), (cx, cy), (cx + r, cy - r * 0.4)], fill=(30, 20, 22, 255), width=int(2 * BS))

    # alfa: some para a esquerda (suave) e um pouco em cima
    alpha = Image.new("L", (w, h), 0)
    ad = ImageDraw.Draw(alpha)
    x0, x1 = w * 0.18, w * 0.62
    for x in range(w):
        t = 0 if x < x0 else 1 if x > x1 else (x - x0) / (x1 - x0)
        t = t * t * (3 - 2 * t)
        ad.line([(x, 0), (x, h)], fill=round(255 * t))
    img.putalpha(alpha)
    return img.resize((BW, BH), Image.LANCZOS)



# ---- veiculos (ProtectVehicle e afins) ----------------------------------------------------------

def _car_side(a, dx=0, dy=0, sc=1.0, body=(70, 74, 84, 255), stripe=(196, 42, 46, 255)):
    """Carro de lado (mesmo desenho de veiculo()), deslocado/escalado."""
    def T(seq):
        return [(dx + x * sc, dy + y * sc) for x, y in seq]
    a.poly(T([(10, 80), (14, 62), (36, 58), (50, 40), (86, 40), (102, 58), (116, 64), (118, 82), (10, 82)]), body)
    a.d.polygon(pts(T([(14, 66), (116, 68), (116, 72), (12, 70)])), fill=stripe)
    a.poly(T([(42, 58), (54, 45), (66, 45), (66, 58)]), (150, 196, 224, 255), ol=2)
    a.poly(T([(70, 58), (70, 45), (84, 45), (96, 58)]), (150, 196, 224, 255), ol=2)
    for cx in (34, 94):
        x0, y0 = dx + (cx - 14) * sc, dy + 72 * sc
        a.ellipse(x0, y0, x0 + 28 * sc, y0 + 28 * sc, (34, 34, 38, 255))
        a.ellipse(dx + (cx - 6) * sc, dy + 80 * sc, dx + (cx + 6) * sc, dy + 92 * sc, (160, 166, 176, 255), ol=1.6)
    a.ellipse(dx + 110 * sc, dy + 64 * sc, dx + 117 * sc, dy + 70 * sc, (250, 232, 150, 255), ol=1.4)


def veh_protegido():
    """Carro na frente de um escudo grande com cadeado: veiculo protegido."""
    a = Art()
    glow(a, (14, 4, 114, 96), (255, 210, 110, 70), 10)
    a.shadow(64, 116, 54, 6)
    sh = [(64, 6), (106, 18), (104, 56), (90, 80), (64, 96), (38, 80), (24, 56), (22, 18)]
    a.poly(sh, (214, 160, 44, 255))
    inner = [(64, 14), (98, 24), (96, 54), (84, 74), (64, 87), (44, 74), (32, 54), (30, 24)]
    a.d.polygon(pts(inner), fill=(46, 40, 44, 255))
    a.d.polygon(pts([(64, 14), (98, 24), (97, 36), (31, 36), (30, 24)]), fill=(66, 56, 58, 255))
    # cadeado
    a.arc((52, 22, 76, 50), 180, 360, (252, 214, 110, 255), 5, ol=2)
    a.rrect(48, 36, 80, 60, 3, (252, 214, 110, 255), ol=2)
    a.ellipse(61, 43, 67, 49, (110, 72, 14, 255), ol=0)
    a.d.rectangle((P(62.5, 47), P(65.5, 54)), fill=(110, 72, 14, 255))
    _car_side(a, dx=13, dy=42, sc=0.8)
    return a.done()


def veh_garagem():
    """Garagem com vagas numeradas (1, 2, 3): limite de slots."""
    a = Art()
    a.shadow(64, 116, 58, 6)
    wall, roof = (150, 140, 128, 255), (92, 88, 92, 255)
    a.rrect(8, 34, 120, 108, 2, wall)
    a.poly([(2, 38), (64, 10), (126, 38)], roof)
    a.d.polygon(pts([(12, 36), (64, 14), (68, 18), (18, 38)]), fill=(120, 116, 120, 255))
    # tres portas: a da esquerda fechada, a do meio aberta com o carro, a da direita meio aberta
    doors = ((14, 46), (50, 82), (86, 118))
    for i, (x0, x1) in enumerate(doors):
        a.rrect(x0, 56, x1 - 4, 108, 1, (36, 34, 38, 255), ol=2)
        if i == 0:
            for y in range(58, 108, 6):
                a.d.rectangle((P(x0 + 1, y), P(x1 - 5, y + 3)), fill=(176, 170, 162, 255))
        if i == 2:
            for y in range(58, 78, 6):
                a.d.rectangle((P(x0 + 1, y), P(x1 - 5, y + 3)), fill=(176, 170, 162, 255))
    # carro dentro da vaga do meio (de frente)
    a.rrect(54, 82, 74, 104, 4, (196, 42, 46, 255), ol=2)
    a.rrect(57, 76, 71, 88, 3, (150, 196, 224, 255), ol=1.6)
    a.ellipse(55, 92, 60, 97, (250, 232, 150, 255), ol=1)
    a.ellipse(68, 92, 73, 97, (250, 232, 150, 255), ol=1)
    # numeros das vagas (1, 2, 3 tracos) em placas douradas
    for i, (x0, x1) in enumerate(doors):
        cx = (x0 + x1 - 4) / 2
        a.ellipse(cx - 8, 39, cx + 8, 53, (252, 214, 110, 255), ol=1.8)
        bars = i + 1
        for k in range(bars):
            bx = cx - (bars - 1) * 2.4 + k * 4.8
            a.d.rectangle((P(bx - 1, 42.5), P(bx + 1, 49.5)), fill=(110, 72, 14, 255))
    return a.done()


def veh_chave():
    """Chave de carro com etiqueta dourada (Z): vaga alugada."""
    a = Art()
    a.shadow(64, 112, 46, 7)
    a.arc((14, 14, 54, 54), 0, 360, (176, 182, 194, 255), 5)                # argola
    tag = rot(36, 70, [(16, 54), (52, 54), (58, 66), (52, 106), (16, 106)], -12)
    a.poly(tag, (222, 172, 56, 255))
    a.poly(rot(36, 70, z_glyph(34, 82, 22), -12), (110, 72, 14, 255), ol=0)
    hole = rot(36, 70, [(48, 62)], -12)[0]
    a.ellipse(hole[0] - 3, hole[1] - 3, hole[0] + 3, hole[1] + 3, (60, 44, 20, 255), ol=0)
    a.rrect(56, 20, 92, 52, 10, (40, 40, 46, 255))                          # cabeca da chave
    a.ellipse(64, 28, 72, 36, (196, 42, 46, 255), ol=1.4)
    a.d.rounded_rectangle((P(60, 24), P(88, 30)), radius=W(3), fill=(70, 70, 78, 255))
    blade = [(90, 32), (116, 58), (112, 64), (106, 60), (102, 66), (96, 62), (84, 46)]
    a.poly(blade, (196, 200, 210, 255))
    a.d.line(pts([(90, 36), (110, 58)]), fill=(150, 156, 168, 255), width=W(1.6))
    return a.done()


def veh_titulo():
    """Documento (titulo) do veiculo com carimbo vermelho."""
    a = Art()
    a.shadow(64, 114, 46, 6)
    paper = rot(64, 64, [(24, 12), (96, 12), (106, 22), (106, 112), (24, 112)], 4)
    a.poly(paper, (240, 234, 216, 255))
    a.d.polygon(pts(rot(64, 64, [(96, 12), (106, 22), (96, 22)], 4)), fill=(206, 198, 176, 255))
    for k, (x0, x1) in enumerate(((34, 84), (34, 96), (34, 90), (34, 70))):
        y = 26 + k * 9
        a.d.line(pts(rot(64, 64, [(x0, y), (x1, y)], 4)), fill=(150, 142, 126, 255), width=W(2.4))
    car = [(36, 84), (38, 76), (50, 74), (56, 66), (74, 66), (82, 74), (92, 77), (92, 85), (36, 85)]
    a.d.polygon(pts(rot(64, 64, car, 4)), fill=(120, 126, 140, 255))
    st = rot(64, 64, [(76, 94)], 4)[0]                                      # carimbo
    a.d.ellipse((P(st[0] - 18, st[1] - 18), P(st[0] + 18, st[1] + 18)), outline=(196, 42, 46, 230), width=W(3))
    a.d.ellipse((P(st[0] - 12, st[1] - 12), P(st[0] + 12, st[1] + 12)), outline=(196, 42, 46, 200), width=W(1.6))
    a.d.polygon(pts(rot(st[0], st[1], z_glyph(st[0], st[1], 13), -18)), fill=(196, 42, 46, 230))
    return a.done()


def veh_vaga_vazia():
    """Vaga de estacionamento vazia com cone: nenhum veiculo."""
    a = Art()
    a.poly([(20, 60), (108, 60), (124, 110), (4, 110)], (58, 58, 64, 255))  # asfalto
    a.d.polygon(pts([(20, 60), (108, 60), (110, 66), (18, 66)]), fill=(74, 74, 80, 255))
    for top, bot in (((30, 62), (18, 108)), ((98, 62), (110, 108))):        # faixas da vaga
        a.line([top, bot], (232, 232, 226, 255), 3.4, ol=0)
    a.line([(30, 62), (98, 62)], (232, 232, 226, 255), 3.4, ol=0)
    a.d.rectangle((P(52, 76), P(57, 102)), fill=(200, 200, 196, 210))       # P pintado
    a.d.arc((P(48, 76), P(70, 92)), 270, 90, fill=(200, 200, 196, 210), width=W(5))
    a.shadow(88, 104, 16, 4)                                                # cone
    a.poly([(80, 102), (86, 58), (92, 58), (98, 102)], (236, 120, 40, 255))
    a.d.polygon(pts([(83, 84), (95, 84), (96, 90), (82, 90)]), fill=(244, 244, 238, 255))
    a.d.polygon(pts([(85, 68), (93, 68), (94, 73), (84, 73)]), fill=(244, 244, 238, 255))
    a.rrect(74, 100, 104, 106, 1.5, (210, 96, 30, 255), ol=2)
    return a.done()


# ---- fundos ---------------------------------------------------------------------------------------

def retrato():
    """Fundo do retrato do personagem (128x256): holofote escuro, chao dourado e vinheta."""
    w, h, ss = 128, 256, 4
    W_, H_ = w * ss, h * ss
    img = Image.new("RGBA", (W_, H_), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)
    for y in range(H_):                                   # gradiente vertical
        t = y / H_
        c = (round(16 + 18 * (1 - abs(t - 0.45) * 1.6)), round(15 + 14 * (1 - abs(t - 0.45) * 1.6)), round(19 + 14 * (1 - abs(t - 0.45) * 1.6)))
        d.line([(0, y), (W_, y)], fill=c + (255,))
    spot = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))     # holofote de cima
    ImageDraw.Draw(spot).polygon([(W_ * 0.38, 0), (W_ * 0.62, 0), (W_ * 0.95, H_ * 0.9), (W_ * 0.05, H_ * 0.9)],
                                 fill=(255, 220, 160, 26))
    spot = spot.filter(ImageFilter.GaussianBlur(14 * ss))
    img = Image.alpha_composite(img, spot)
    floor = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))    # chao iluminado
    fd = ImageDraw.Draw(floor)
    fd.ellipse((W_ * 0.08, H_ * 0.86, W_ * 0.92, H_ * 0.97), fill=(255, 200, 100, 70))
    floor = floor.filter(ImageFilter.GaussianBlur(6 * ss))
    img = Image.alpha_composite(img, floor)
    ring = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    ImageDraw.Draw(ring).ellipse((W_ * 0.14, H_ * 0.885, W_ * 0.86, H_ * 0.955), outline=(252, 214, 110, 150), width=2 * ss)
    img = Image.alpha_composite(img, ring.filter(ImageFilter.GaussianBlur(0.6 * ss)))
    wm = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))       # Z do servidor bem apagado
    zd = ImageDraw.Draw(wm)
    zd.polygon([(x * ss, y * ss) for x, y in z_glyph(64, 112, 70)], fill=(255, 255, 255, 10))
    img = Image.alpha_composite(img, wm)
    vig = Image.new("L", (W_, H_), 0)                     # vinheta
    ImageDraw.Draw(vig).rectangle((0, 0, W_, H_), outline=255, width=10 * ss)
    vig = vig.filter(ImageFilter.GaussianBlur(14 * ss))
    dark = Image.new("RGBA", (W_, H_), (0, 0, 0, 255))
    dark.putalpha(vig.point(lambda v: round(v * 0.75)))
    img = Image.alpha_composite(img, dark)
    return img.resize((w, h), Image.LANCZOS)


ART = {
    "rewards": {
        "dinheiro": dinheiro, "feijao": feijao, "pe_de_cabra": pe_de_cabra, "machado": machado,
        "atadura": atadura, "agua": agua, "pregos": pregos, "kit_curativos": kit_curativos,
        "kit_piloto": kit_piloto, "presente": presente, "veiculo": veiculo, "bau": bau,
        "voucher_100": voucher_100, "voucher_200": voucher_200, "voucher_300": voucher_300,
    },
    "benefits": {
        "apoiador": ben_apoiador, "zpoints": ben_zpoints, "safehouse": ben_safehouse, "veiculo": ben_veiculo,
    },
    "vehicles": {
        "protegido": veh_protegido, "garagem": veh_garagem, "chave": veh_chave,
        "titulo": veh_titulo, "vaga_vazia": veh_vaga_vazia,
    },
    "backgrounds": {"retrato": retrato},
    "trophies": {"ouro": trofeu_ouro, "prata": trofeu_prata, "bronze": trofeu_bronze},
    "emblems": {"temporada": emblema, "faccoes": emblema_faccoes, "megafone": emblema_megafone,
                "carta": emblema_carta},
    "banners": {"ruinas_entardecer": banner},
}


def main():
    tiles, banners = [], []
    for folder, table in ART.items():
        (OUT / folder).mkdir(parents=True, exist_ok=True)
        for name, fn in table.items():
            img = fn()
            img.save(OUT / folder / f"{name}.png", optimize=True)
            (banners if folder in ("banners", "backgrounds") else tiles).append(img)
    print(f"{len(tiles)} ilustracoes + {len(banners)} banner(s) gravados em {OUT}")

    cell, cols = 140, 10
    rows = math.ceil(len(tiles) / cols)
    sheet = Image.new("RGB", (cell * cols, BH + 16 + rows * cell), (33, 33, 38))
    y = 8
    bx = 0
    for b in banners:
        sheet.paste(b, (bx, y), b)
        bx += b.width + 8
    y += BH + 8
    for i, img in enumerate(tiles):
        sheet.paste(img, ((i % cols) * cell + 6, y + (i // cols) * cell + 6), img)
    prev = pathlib.Path(tempfile.gettempdir()) / "rzui_preview"
    prev.mkdir(parents=True, exist_ok=True)
    sheet.save(prev / "art_preview.png")
    print("previa:", prev / "art_preview.png")


if __name__ == "__main__":
    main()
