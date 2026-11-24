"""Gera os BANNERS por tipo de evento do calendario do REFZ07_EVE (Eventos do Refugio Z).

Saida: 42/media/ui/REFZ07_EVE/Events/banner_<tipo>.png  (640x300, RGB)

Arte original do projeto (nada copiado do jogo nem de outros mods): cenas noturnas em silhueta,
ceu em degrade, lua, neblina e o vermelho da marca so como luz/brilho de detalhe, para casar com
os banners pintados que ja existem (event_comboio / event_expedicao).

  zumbis    horda de silhuetas na estrada com brilho vermelho     (Desafio Global / kills)
  pesca     lago ao luar, pier e pescador                          (Pesca Global)
  entrega   caixas de suprimento empilhadas e caminhao             (Entrega Global)
  npc       bando armado no acampamento, com fogo vermelho        (Cacada Global / bandidos)
  xp        setas subindo e faiscas                                (XP em dobro)
  aviso     chave e engrenagem com faixa de alerta                 (kind = "aviso", manutencao)
  evento    fogueira com sobreviventes                             (qualquer evento sem tipo)

Uso:  python gen_event_banners.py   (requer: pip install pillow)
Tambem grava banners_preview.png na pasta temporaria do sistema (fora do mod) com todos lado a lado.
"""
import math
import pathlib
import random
import tempfile

from PIL import Image, ImageChops, ImageDraw, ImageFilter

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE / "42" / "media" / "ui" / "REFZ07_EVE" / "Events"
W, H = 640, 300
SS = 3
CW, CH = W * SS, H * SS

SIL = (12, 12, 16)          # silhueta
RED = (210, 36, 46)         # vermelho da marca (so luz/detalhe)
AMBER = (242, 199, 64)


def s(v):
    return int(round(v * SS))


def sky(top, bottom):
    img = Image.new("RGB", (CW, CH))
    d = ImageDraw.Draw(img)
    for y in range(CH):
        t = y / (CH - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        d.line([(0, y), (CW, y)], fill=c)
    return img


def moon(d, x, y, r):
    d.ellipse([s(x - r), s(y - r), s(x + r), s(y + r)], fill=(226, 228, 236))


def stars(d, seed, n=40, maxy=0.5):
    rnd = random.Random(seed)
    for _ in range(n):
        x, y = rnd.uniform(0, W), rnd.uniform(0, H * maxy)
        r = rnd.choice((0.6, 0.8, 1.1))
        v = rnd.randint(120, 210)
        d.ellipse([s(x - r), s(y - r), s(x + r), s(y + r)], fill=(v, v, v + 10))


def hills(d, base, amp, color, seed, step=40):
    rnd = random.Random(seed)
    pts = [(0, CH)]
    x = -step
    while x <= W + step:
        pts.append((s(x), s(base - rnd.uniform(0, amp))))
        x += step
    pts.append((CW, CH))
    d.polygon(pts, fill=color)


def pines(d, ground, seed, count, color, hmin=30, hmax=70):
    rnd = random.Random(seed)
    for _ in range(count):
        x = rnd.uniform(-10, W + 10)
        h = rnd.uniform(hmin, hmax)
        w = h * 0.38
        for k in range(3):
            top = ground - h + k * h * 0.22
            bot = ground - h * 0.25 + k * h * 0.1 - (2 - k) * h * 0.18
            d.polygon([(s(x), s(top)), (s(x - w * (0.5 + k * 0.25)), s(bot)), (s(x + w * (0.5 + k * 0.25)), s(bot))], fill=color)
        d.rectangle([s(x - 1.5), s(ground - h * 0.25), s(x + 1.5), s(ground)], fill=color)


def person(d, x, ground, h, pose="stand", color=SIL, facing=1):
    """Silhueta humana simples. pose: stand | zombie | sit | fish."""
    head = h * 0.13
    neck = ground - h + head * 2
    hip = ground - h * 0.48
    lean = h * 0.08 * facing if pose == "zombie" else 0
    d.ellipse([s(x - head + lean), s(ground - h), s(x + head + lean), s(ground - h + head * 2)], fill=color)
    body = [(x - h * 0.11 + lean, neck), (x + h * 0.11 + lean, neck), (x + h * 0.09, hip), (x - h * 0.09, hip)]
    d.polygon([(s(a), s(b)) for a, b in body], fill=color)
    leg = h * 0.06
    if pose == "sit":
        d.polygon([(s(x - h * 0.09), s(hip)), (s(x + h * 0.25), s(hip - leg)), (s(x + h * 0.28), s(hip + leg)), (s(x - h * 0.09), s(hip + leg * 1.5))], fill=color)
        d.rectangle([s(x + h * 0.22), s(hip), s(x + h * 0.28), s(ground)], fill=color)
    else:
        spread = h * (0.14 if pose == "zombie" else 0.08)
        d.polygon([(s(x - leg * 1.4), s(hip)), (s(x - leg * 0.2), s(hip)), (s(x - spread + leg), s(ground)), (s(x - spread - leg * 0.6), s(ground))], fill=color)
        d.polygon([(s(x + leg * 0.2), s(hip)), (s(x + leg * 1.4), s(hip)), (s(x + spread + leg * 0.6), s(ground)), (s(x + spread - leg), s(ground))], fill=color)
    arm = h * 0.05
    sh = neck + h * 0.03
    if pose == "zombie":
        for dy in (0, h * 0.06):
            d.polygon([(s(x + lean), s(sh + dy)), (s(x + lean + facing * h * 0.42), s(sh + dy + h * 0.02)),
                       (s(x + lean + facing * h * 0.42), s(sh + dy + arm + h * 0.02)), (s(x + lean), s(sh + dy + arm * 1.6))], fill=color)
    elif pose == "fish":
        d.polygon([(s(x), s(sh)), (s(x + h * 0.3), s(sh + h * 0.1)), (s(x + h * 0.3), s(sh + h * 0.1 + arm)), (s(x), s(sh + arm * 1.8))], fill=color)
    else:
        for side in (-1, 1):
            d.polygon([(s(x + side * h * 0.1), s(sh)), (s(x + side * h * 0.16), s(hip)), (s(x + side * h * 0.1), s(hip)), (s(x + side * h * 0.06), s(sh))], fill=color)


def finish(img, name):
    img = img.resize((W, H), Image.LANCZOS)
    # vinheta
    vig = Image.new("L", (W, H), 0)
    ImageDraw.Draw(vig).ellipse([-W * 0.15, -H * 0.35, W * 1.15, H * 1.35], fill=255)
    vig = vig.filter(ImageFilter.GaussianBlur(60))
    dark = Image.new("RGB", (W, H), (4, 4, 6))
    img = Image.composite(img, dark, vig)
    OUT.mkdir(parents=True, exist_ok=True)
    img.save(OUT / f"banner_{name}.png", optimize=True)
    return img


def soft_glow(img, cx, cy, rx, ry, color, blur):
    layer = Image.new("RGB", img.size, (0, 0, 0))
    ImageDraw.Draw(layer).ellipse([s(cx - rx), s(cy - ry), s(cx + rx), s(cy + ry)], fill=color)
    layer = layer.filter(ImageFilter.GaussianBlur(s(blur)))
    return ImageChops.add(img, layer)


# ------------------------------------------------------------------------------------- cenas

def banner_zumbis():
    img = sky((16, 18, 28), (44, 20, 26))
    img = soft_glow(img, 330, 205, 230, 60, (120, 18, 24), 40)
    d = ImageDraw.Draw(img)
    stars(d, 1, 30, 0.35)
    moon(d, 520, 52, 16)
    hills(d, 200, 30, (22, 20, 28), 3)
    pines(d, 212, 5, 26, (16, 15, 20), 30, 64)
    # estrada em perspectiva
    d.polygon([(s(280), s(205)), (s(380), s(205)), (s(560), s(300)), (s(100), s(300))], fill=(20, 18, 22))
    for k in range(6):
        t0, t1 = 0.05 + k * 0.17, 0.12 + k * 0.17
        y0, y1 = 205 + t0 * 95, 205 + t1 * 95
        w0, w1 = 2 + t0 * 9, 2 + t1 * 9
        d.polygon([(s(330 - w0), s(y0)), (s(330 + w0), s(y0)), (s(330 + w1), s(y1)), (s(330 - w1), s(y1))], fill=(44, 40, 44))
    rnd = random.Random(7)
    for i in range(34):
        depth = rnd.random()
        y = 210 + depth * 85
        h = 18 + depth * 70
        x = 330 + (rnd.random() - 0.5) * (120 + depth * 420)
        shade = int(10 + (1 - depth) * 26)
        person(d, x, y, h, "zombie", (shade, shade - 2, shade + 2), facing=1 if x < 330 else -1)
    img = soft_glow(img, 330, 215, 140, 18, (90, 12, 18), 18)
    return finish(img, "zumbis")


def banner_pesca():
    img = sky((14, 20, 34), (30, 44, 62))
    d = ImageDraw.Draw(img)
    stars(d, 2, 50, 0.45)
    moon(d, 470, 60, 20)
    hills(d, 170, 26, (20, 26, 36), 4)
    pines(d, 178, 9, 30, (14, 18, 26), 24, 54)
    # lago
    d.rectangle([0, s(178), CW, CH], fill=(18, 28, 42))
    for k in range(14):
        y = 186 + k * 8
        w = 30 - k * 1.2
        d.line([(s(470 - w), s(y)), (s(470 + w), s(y))], fill=(150, 160, 180), width=s(1.2))
    # pier
    d.polygon([(s(60), s(240)), (s(250), s(232)), (s(250), s(240)), (s(60), s(252))], fill=SIL)
    for px in (80, 130, 180, 230):
        d.rectangle([s(px), s(240), s(px + 5), s(290)], fill=SIL)
    person(d, 205, 233, 62, "sit", SIL)
    # vara e linha
    d.line([(s(232), s(196)), (s(330), s(150))], fill=SIL, width=s(2))
    d.line([(s(330), s(150)), (s(352), s(232))], fill=(170, 175, 190), width=s(0.8))
    d.ellipse([s(349), s(229), s(355), s(235)], fill=RED)
    img = soft_glow(img, 352, 232, 12, 5, (110, 20, 26), 6)
    return finish(img, "pesca")


def crate(d, x, y, w, h, color=(46, 40, 34)):
    d.rectangle([s(x), s(y), s(x + w), s(y + h)], fill=color, outline=SIL, width=s(2))
    d.line([(s(x), s(y)), (s(x + w), s(y + h))], fill=SIL, width=s(2))
    d.line([(s(x + w), s(y)), (s(x), s(y + h))], fill=SIL, width=s(2))


def banner_entrega():
    img = sky((22, 22, 30), (58, 40, 34))
    img = soft_glow(img, 160, 210, 200, 70, (90, 50, 20), 50)
    d = ImageDraw.Draw(img)
    stars(d, 3, 25, 0.3)
    hills(d, 205, 22, (26, 22, 26), 6)
    d.rectangle([0, s(240), CW, CH], fill=(20, 18, 20))
    # caminhao (direita)
    d.rectangle([s(380), s(160), s(560), s(240)], fill=SIL)
    d.polygon([(s(560), s(185)), (s(600), s(185)), (s(620), s(212)), (s(620), s(240)), (s(560), s(240))], fill=SIL)
    d.rectangle([s(570), s(192), s(596), s(210)], fill=(70, 74, 86))
    for wx in (410, 520, 595):
        d.ellipse([s(wx - 16), s(228), s(wx + 16), s(260)], fill=(8, 8, 10))
    d.ellipse([s(612), s(220), s(620), s(228)], fill=(240, 230, 190))
    img = soft_glow(img, 640, 224, 60, 14, (120, 110, 80), 14)
    d = ImageDraw.Draw(img)
    # pilha de caixas (esquerda)
    for (cx, cy, cw, ch) in ((70, 196, 52, 44), (124, 196, 52, 44), (178, 196, 52, 44), (96, 152, 52, 44), (150, 152, 52, 44), (124, 110, 48, 42)):
        crate(d, cx, cy, cw, ch)
    # faixa vermelha (detalhe da marca) na caixa do topo
    d.rectangle([s(124), s(124), s(172), s(132)], fill=RED)
    person(d, 270, 240, 70, "stand", SIL)
    return finish(img, "entrega")


def rifle(d, x, y, length, ang, color=SIL):
    ux, uy = math.cos(ang), math.sin(ang)
    d.line([(s(x), s(y)), (s(x + ux * length), s(y + uy * length))], fill=color, width=s(3))


def banner_npc():
    img = sky((18, 16, 22), (52, 22, 24))
    img = soft_glow(img, 470, 220, 190, 70, (130, 26, 24), 40)
    d = ImageDraw.Draw(img)
    stars(d, 6, 26, 0.35)
    hills(d, 205, 24, (24, 20, 24), 12)
    pines(d, 216, 13, 22, (16, 14, 18), 34, 66)
    d.rectangle([0, s(250), CW, CH], fill=(14, 12, 14))
    # barricada de tambores e tabuas (esquerda)
    for bx in (40, 72, 104):
        d.rectangle([s(bx), s(214), s(bx + 26), s(252)], fill=(24, 20, 20), outline=SIL, width=s(2))
        d.line([(s(bx), s(226)), (s(bx + 26), s(226))], fill=SIL, width=s(2))
    d.polygon([(s(20), s(212)), (s(150), s(196)), (s(152), s(204)), (s(22), s(220))], fill=SIL)
    # fogueira vermelha
    for col, sc in (((200, 40, 34), 1.0), ((240, 110, 60), 0.6)):
        d.polygon([(s(470 - 20 * sc), s(250)), (s(470 - 5 * sc), s(250 - 48 * sc)), (s(470 + 3 * sc), s(250 - 26 * sc)),
                   (s(470 + 10 * sc), s(250 - 56 * sc)), (s(470 + 20 * sc), s(250))], fill=col)
    # bando: silhuetas armadas, uma com capuz (lider)
    for (x, h, facing) in ((300, 78, 1), (370, 70, 1), (560, 74, -1), (612, 66, -1)):
        person(d, x, 252, h, "stand", SIL)
        rifle(d, x - 6 * facing, 252 - h * 0.62, h * 0.55, -0.35 if facing > 0 else math.pi + 0.35)
    person(d, 420, 252, 86, "stand", SIL)
    d.polygon([(s(420 - 12), s(252 - 86 + 4)), (s(420), s(252 - 86 - 10)), (s(420 + 12), s(252 - 86 + 4))], fill=SIL)
    rifle(d, 414, 252 - 86 * 0.6, 50, -0.25)
    img = soft_glow(img, 470, 248, 34, 10, (130, 30, 20), 8)
    return finish(img, "npc")


def banner_xp():
    img = sky((18, 16, 30), (34, 24, 46))
    d = ImageDraw.Draw(img)
    stars(d, 4, 60, 0.9)
    img = soft_glow(img, 320, 170, 160, 90, (60, 40, 110), 50)
    d = ImageDraw.Draw(img)
    for i, (cx, size, col) in enumerate(((230, 40, (190, 170, 255)), (320, 62, (255, 220, 120)), (410, 40, (190, 170, 255)))):
        for k in range(3):
            y = 230 - k * size * 0.75
            d.polygon([(s(cx - size), s(y)), (s(cx), s(y - size * 0.7)), (s(cx + size), s(y)), (s(cx + size * 0.7), s(y)),
                       (s(cx), s(y - size * 0.35)), (s(cx - size * 0.7), s(y))], fill=col)
    rnd = random.Random(9)
    for _ in range(40):
        x, y, r = rnd.uniform(150, 490), rnd.uniform(40, 260), rnd.uniform(1, 2.6)
        d.ellipse([s(x - r), s(y - r), s(x + r), s(y + r)], fill=(255, 230, 160))
    hills(d, 268, 14, SIL, 8)
    person(d, 120, 270, 70, "stand", SIL)
    person(d, 530, 270, 66, "stand", SIL)
    return finish(img, "xp")


def banner_aviso():
    img = sky((20, 20, 24), (36, 34, 30))
    d = ImageDraw.Draw(img)
    # faixa de alerta embaixo
    d.rectangle([0, s(254), CW, CH], fill=(30, 28, 22))
    for k in range(-2, 24):
        x = k * 34
        d.polygon([(s(x), s(300)), (s(x + 17), s(300)), (s(x + 45), s(254)), (s(x + 28), s(254))], fill=AMBER)
    img = soft_glow(img, 320, 140, 150, 90, (70, 56, 20), 50)
    d = ImageDraw.Draw(img)
    # engrenagem
    cx, cy, r = 280, 140, 62
    teeth = 10
    pts = []
    for i in range(teeth * 2):
        a = math.pi * 2 * i / (teeth * 2)
        rr = r if i % 2 == 0 else r * 0.8
        for da in (-0.12, 0.12):
            pts.append((s(cx + math.cos(a + da) * rr), s(cy + math.sin(a + da) * rr)))
    d.polygon(pts, fill=(64, 62, 60))
    d.ellipse([s(cx - 24), s(cy - 24), s(cx + 24), s(cy + 24)], fill=(26, 26, 28))
    # chave inglesa cruzando
    ang = -0.7
    ux, uy = math.cos(ang), math.sin(ang)
    L = 150
    x0, y0 = 360 - ux * L / 2, 150 - uy * L / 2
    x1, y1 = 360 + ux * L / 2, 150 + uy * L / 2
    d.line([(s(x0), s(y0)), (s(x1), s(y1))], fill=(150, 150, 156), width=s(16))
    d.ellipse([s(x1 - 22), s(y1 - 22), s(x1 + 22), s(y1 + 22)], fill=(150, 150, 156))
    d.ellipse([s(x1 - 9 + ux * 6), s(y1 - 9 + uy * 6), s(x1 + 9 + ux * 6), s(y1 + 9 + uy * 6)], fill=(36, 34, 30))
    d.ellipse([s(x0 - 12), s(y0 - 12), s(x0 + 12), s(y0 + 12)], fill=(150, 150, 156))
    return finish(img, "aviso")


def banner_evento():
    img = sky((16, 16, 26), (40, 22, 26))
    d = ImageDraw.Draw(img)
    stars(d, 5, 45, 0.5)
    moon(d, 110, 56, 15)
    hills(d, 210, 26, (22, 20, 26), 10)
    pines(d, 222, 11, 24, (15, 14, 19), 34, 70)
    d.rectangle([0, s(250), CW, CH], fill=(14, 13, 16))
    img = soft_glow(img, 320, 236, 120, 50, (150, 60, 20), 30)
    d = ImageDraw.Draw(img)
    # fogueira
    for k, (col, sc) in enumerate((((230, 80, 30), 1.0), ((250, 170, 60), 0.62), ((255, 235, 170), 0.3))):
        d.polygon([(s(320 - 22 * sc), s(250)), (s(320 - 6 * sc), s(250 - 52 * sc)), (s(320 + 2 * sc), s(250 - 30 * sc)),
                   (s(320 + 10 * sc), s(250 - 60 * sc)), (s(320 + 22 * sc), s(250))], fill=col)
    d.line([(s(296), s(254)), (s(344), s(246))], fill=(40, 26, 18), width=s(5))
    d.line([(s(296), s(246)), (s(344), s(254))], fill=(40, 26, 18), width=s(5))
    person(d, 240, 252, 60, "sit", SIL)
    person(d, 400, 252, 74, "stand", SIL)
    person(d, 452, 252, 66, "stand", SIL)
    img = soft_glow(img, 320, 250, 26, 8, (120, 40, 14), 8)
    return finish(img, "evento")


def main():
    makers = (banner_zumbis, banner_pesca, banner_entrega, banner_npc, banner_xp, banner_aviso, banner_evento)
    imgs = [m() for m in makers]
    sheet = Image.new("RGB", (W * 3 + 40, H * 3 + 40), (26, 26, 31))
    for i, im in enumerate(imgs):
        sheet.paste(im, (10 + (i % 3) * (W + 10), 10 + (i // 3) * (H + 10)))
    preview = pathlib.Path(tempfile.gettempdir()) / "banners_preview.png"
    sheet.save(preview)
    print("banners gerados em", OUT, "| previa:", preview)


if __name__ == "__main__":
    main()
