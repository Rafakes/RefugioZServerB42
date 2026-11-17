"""Gera as ilustracoes EXCLUSIVAS das recompensas do REFZ07_EVE (Eventos do Refugio Z).

Saida: 42/media/ui/REFZ07_EVE/Rewards/<nome>.png  (128x128, RGBA, arte colorida propria)

Arte original do projeto (nada copiado do jogo nem de outros mods): formas simples com contorno
escuro, uma luz e uma sombra por superficie e uma sombra eliptica no chao, para ler bem tanto
no cartao pequeno (~40 px) quanto na previa grande (~96 px).

  kit_piloto   bolsa de lona com cruz medica, garrafa e lanterna  (kit do dia 1)
  dinheiro     maco de notas com cinta                             (Base.Money)
  voucher_100  vale-troca prata com o Z do servidor                (zPointsVoucher < 200)
  voucher_200  vale-troca dourado com o Z do servidor              (zPointsVoucher >= 200)
  pe_de_cabra  pe de cabra de aco com fita vermelha no cabo        (Base.Crowbar)
  feijao       lata de feijao                                      (Base.TinnedBeans)
  machado      machado com pedra de afiar                          (Base.Axe / kit do dia 6)
  presente     caixa de presente (recompensa sem arte propria)
  veiculo      carro (recompensa kind = "vehicle")
  bau          bau do tesouro com o Z do servidor                  (grande premio do dia 30 do resgate de 30 dias)

Uso:  python gen_reward_icons.py        (requer: pip install pillow)
Tambem grava rewards_preview.png (fora de media/) com todas lado a lado, sobre o fundo da janela.
O nome do arquivo e o que vai no campo `icon` da recompensa (Shared.lua / REFZ07_EVE.ini); o
cliente tambem escolhe sozinho pela tabela REWARD_ART de Client.lua quando o .ini nao diz.
"""
import math
import pathlib

from PIL import Image, ImageDraw, ImageFilter

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE / "42" / "media" / "ui" / "REFZ07_EVE" / "Rewards"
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


ART = {
    "kit_piloto": kit_piloto, "dinheiro": dinheiro, "voucher_100": voucher_100, "voucher_200": voucher_200,
    "pe_de_cabra": pe_de_cabra, "feijao": feijao, "machado": machado, "presente": presente, "veiculo": veiculo,
    "bau": bau,
}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    imgs = {}
    for name, fn in ART.items():
        img = fn()
        img.save(OUT / f"{name}.png", optimize=True)
        imgs[name] = img
    print(f"{len(imgs)} ilustracoes gravadas em {OUT}")
    # previa: fundo do cartao da janela (token card), 128 e 40 px
    cell = 150
    sheet = Image.new("RGB", (cell * len(imgs), cell + 60), (33, 33, 38))
    for i, img in enumerate(imgs.values()):
        sheet.paste(img, (i * cell + 11, 6), img)
        small = img.resize((40, 40), Image.LANCZOS)
        sheet.paste(small, (i * cell + 55, cell + 6), small)
    sheet.save(HERE / "rewards_preview.png")
    print("previa:", HERE / "rewards_preview.png")


if __name__ == "__main__":
    main()
