#!/usr/bin/env python3
"""Gera os icones do kit RZ_UIKit (Refugio Z): glifos planos, brancos, tingiveis pelo Lua.

Saida: Contents/mods/RZ_UIKit/42/media/ui/RZUI/icons/<nome>_16.png e <nome>_24.png
Cada icone e desenhado numa grade de 24 unidades (2 de margem), traco de 2 unidades, pontas
redondas, em 16x supersampling, e reduzido para 24 e 16 px. A cor vem do Lua (RZUI.Icons.draw).

Arte original do projeto. Para um icone novo: acrescente uma funcao em ICONS, o nome em
Icons.lua (RZUI.Icons.names) e rode este script. `--sheet arquivo.png` grava uma folha de
contato (fundo escuro, 24 px ampliado) para revisar o conjunto.
"""
import argparse
import math
import pathlib

from PIL import Image, ImageChops, ImageDraw

GRID = 24
S = 16  # supersampling


class Canvas:
    """Mascara L; cada primitiva e desenhada numa camada propria e unida (sem apagar o que ja existe)."""

    def __init__(self):
        self.img = Image.new("L", (GRID * S, GRID * S), 0)

    def _layer(self, fn, erase=False):
        layer = Image.new("L", self.img.size, 0)
        fn(ImageDraw.Draw(layer))
        self.img = ImageChops.subtract(self.img, layer) if erase else ImageChops.lighter(self.img, layer)

    @staticmethod
    def p(pt):
        return (pt[0] * S, pt[1] * S)

    def dot(self, c, r, erase=False):
        def f(d):
            d.ellipse((self.p((c[0] - r, c[1] - r)), self.p((c[0] + r, c[1] + r))), fill=255)
        self._layer(f, erase)

    def line(self, pts, w=2.0, erase=False):
        def f(d):
            d.line([self.p(q) for q in pts], fill=255, width=round(w * S), joint="curve")
            for q in (pts[0], pts[-1]):
                r = w / 2
                d.ellipse((self.p((q[0] - r, q[1] - r)), self.p((q[0] + r, q[1] + r))), fill=255)
        self._layer(f, erase)

    def poly(self, pts, erase=False):
        self._layer(lambda d: d.polygon([self.p(q) for q in pts], fill=255), erase)

    def ring(self, c, r, w=2.0, erase=False):
        def f(d):
            d.ellipse((self.p((c[0] - r - w / 2, c[1] - r - w / 2)), self.p((c[0] + r + w / 2, c[1] + r + w / 2))), fill=255)
            d.ellipse((self.p((c[0] - r + w / 2, c[1] - r + w / 2)), self.p((c[0] + r - w / 2, c[1] + r - w / 2))), fill=0)
        self._layer(f, erase)

    def arc(self, c, r, a0, a1, w=2.0, erase=False):
        def f(d):
            d.arc((self.p((c[0] - r - w / 2, c[1] - r - w / 2)), self.p((c[0] + r + w / 2, c[1] + r + w / 2))),
                  a0, a1, fill=255, width=round(w * S))
            for a in (a0, a1):
                x = c[0] + r * math.cos(math.radians(a))
                y = c[1] + r * math.sin(math.radians(a))
                d.ellipse((self.p((x - w / 2, y - w / 2)), self.p((x + w / 2, y + w / 2))), fill=255)
        self._layer(f, erase)

    def rrect(self, x0, y0, x1, y1, r=2.0, w=None, erase=False):
        """Retangulo arredondado; w=None -> cheio, senao contorno de espessura w."""
        def f(d):
            d.rounded_rectangle((self.p((x0, y0)), self.p((x1, y1))), radius=r * S, fill=255)
            if w:
                d.rounded_rectangle((self.p((x0 + w, y0 + w)), self.p((x1 - w, y1 - w))),
                                    radius=max(0, (r - w)) * S, fill=0)
        self._layer(f, erase)

    def pie(self, c, r, a0, a1, erase=False):
        self._layer(lambda d: d.pieslice((self.p((c[0] - r, c[1] - r)), self.p((c[0] + r, c[1] + r))), a0, a1, fill=255), erase)

    def done(self):
        return self.img


def arrow_head(cv, tip, direction, size=3.2):
    dx, dy = direction
    n = math.hypot(dx, dy)
    dx, dy = dx / n, dy / n
    px, py = -dy, dx
    base = (tip[0] - dx * size, tip[1] - dy * size)
    cv.poly([tip, (base[0] + px * size * 0.8, base[1] + py * size * 0.8),
             (base[0] - px * size * 0.8, base[1] - py * size * 0.8)])


# ---- icones -------------------------------------------------------------------------------------

def close(c): c.line([(6, 6), (18, 18)]); c.line([(18, 6), (6, 18)])
def minus(c): c.line([(5, 12), (19, 12)])
def plus(c): c.line([(12, 5), (12, 19)]); c.line([(5, 12), (19, 12)])
def check(c): c.line([(5, 12.5), (10, 17.5), (19, 7)])
def info(c): c.ring((12, 12), 9); c.dot((12, 7.6), 1.3); c.line([(12, 11), (12, 17)])
def warning(c): c.line([(12, 4), (21, 19.5), (3, 19.5), (12, 4)]); c.line([(12, 10), (12, 14.2)]); c.dot((12, 17), 1.2)
def search(c): c.ring((10.5, 10.5), 6.3); c.line([(15.5, 15.5), (20, 20)], 2.4)
def filt(c): c.poly([(4, 5), (20, 5), (14, 12.5), (14, 19), (10, 17), (10, 12.5)])
def sort(c):
    c.line([(7, 19), (7, 5)]); c.line([(3.5, 8.5), (7, 5), (10.5, 8.5)])
    c.line([(17, 5), (17, 19)]); c.line([(13.5, 15.5), (17, 19), (20.5, 15.5)])
def refresh(c):
    c.arc((12, 12), 7.2, 40, 330)
    a = math.radians(330)
    tip = (12 + 7.2 * math.cos(a), 12 + 7.2 * math.sin(a))
    arrow_head(c, (tip[0] + 2.0, tip[1] + 2.2), (-math.sin(a), math.cos(a)), 4.0)
def edit(c): c.line([(5, 19), (5, 15.5), (16, 4.5), (19.5, 8), (8.5, 19), (5, 19)]); c.line([(13.5, 7), (17, 10.5)])
def trash(c):
    c.line([(4, 7), (20, 7)]); c.line([(9, 7), (9, 4), (15, 4), (15, 7)])
    c.line([(6, 7), (7, 20), (17, 20), (18, 7)]); c.line([(10, 10.5), (10, 16.5)]); c.line([(14, 10.5), (14, 16.5)])
def lock(c):
    c.rrect(5, 11, 19, 21, 2)
    c.arc((12, 9), 4, 180, 360); c.line([(8, 9), (8, 11)]); c.line([(16, 9), (16, 11)])
    c.dot((12, 15), 1.6, erase=True); c.line([(12, 15), (12, 17.5)], 1.6, erase=True)
def pin(c):
    c.poly([(9, 3.5), (15, 3.5), (14, 9.5), (17.5, 13), (6.5, 13), (10, 9.5)]); c.line([(12, 13), (12, 21)])
def chev_up(c): c.line([(7, 15), (12, 9), (17, 15)])
def chev_down(c): c.line([(7, 9), (12, 15), (17, 9)])
def chev_left(c): c.line([(15, 7), (9, 12), (15, 17)])
def chev_right(c): c.line([(9, 7), (15, 12), (9, 17)])
def heart(c):
    pts = []
    for i in range(0, 361, 4):
        t = math.radians(i)
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((12 + x * 0.57, 11.2 - y * 0.57))
    c.poly(pts)
def drop(c): c.dot((12, 14.5), 6.2); c.poly([(12, 3), (5.9, 12.5), (18.1, 12.5)])
def clock(c): c.ring((12, 12), 9); c.line([(12, 7), (12, 12), (15.5, 14)])
def coin(c): c.ring((12, 12), 9); c.ring((12, 12), 4.6, 1.6)
def user(c): c.dot((12, 8), 4.2); c.pie((12, 25), 10.5, 180, 360)
def users(c):
    c.dot((9, 8.5), 3.4); c.pie((9, 21.5), 8, 180, 360)
    c.dot((17, 9.5), 2.8); c.pie((17, 21), 6, 180, 360)
def home(c):
    c.line([(3, 12), (12, 4), (21, 12)]); c.line([(6, 10.5), (6, 20), (18, 20), (18, 10.5)])
    c.line([(10, 20), (10, 14.5), (14, 14.5), (14, 20)])
def map_pin(c):
    c.dot((12, 9.5), 6.6); c.poly([(6.4, 12.8), (17.6, 12.8), (12, 21.5)]); c.dot((12, 9.5), 2.4, erase=True)
def wrench(c):
    c.dot((16.5, 7.5), 4.8); c.poly([(16.5, 7.5), (23, 3.5), (23, 9.5)], erase=True)
    c.line([(13.8, 10.2), (5.6, 18.4)], 3.4)
def gear(c):
    c.dot((12, 12), 6.6)
    for k in range(8):
        a = math.radians(k * 45)
        ux, uy = math.cos(a), math.sin(a)
        px, py = -uy, ux
        r0, r1, hw = 5.5, 9.4, 1.7
        c.poly([(12 + ux * r0 + px * hw, 12 + uy * r0 + py * hw), (12 + ux * r1 + px * hw, 12 + uy * r1 + py * hw),
                (12 + ux * r1 - px * hw, 12 + uy * r1 - py * hw), (12 + ux * r0 - px * hw, 12 + uy * r0 - py * hw)])
    c.dot((12, 12), 2.8, erase=True)
def bell(c):
    c.pie((12, 11), 6.6, 180, 360); c.poly([(5.4, 11), (18.6, 11), (20, 17), (4, 17)])
    c.line([(3.5, 17.5), (20.5, 17.5)]); c.dot((12, 20.4), 1.7); c.dot((12, 4), 1.3)
def mail(c): c.rrect(3, 6, 21, 18.5, 2.2, w=2); c.line([(4, 7.6), (12, 13.6), (20, 7.6)])
def star(c):
    pts = []
    for k in range(10):
        a = math.radians(-90 + k * 36)
        r = 9.4 if k % 2 == 0 else 3.9
        pts.append((12 + r * math.cos(a), 12.8 + r * math.sin(a)))
    c.poly(pts)
def star_points():
    pts = []
    for k in range(10):
        a = math.radians(-90 + k * 36)
        r = 8.6 if k % 2 == 0 else 3.6
        pts.append((12 + r * math.cos(a), 12.8 + r * math.sin(a)))
    return pts
def star_o(c):
    pts = star_points()
    c.line(pts + [pts[0], pts[1]], 1.8)     # estrela vazada (nao favorito)
def grip(c):
    for x in (9, 15):                       # alca de arrastar: 2 x 3 pontos
        for y in (6, 12, 18):
            c.dot((x, y), 1.8)
def trophy(c):
    c.poly([(7, 4), (17, 4), (16.4, 11), (12, 14.6), (7.6, 11)])
    c.line([(7, 5.6), (3.8, 5.6), (3.8, 8), (7.6, 10.6)], 1.8); c.line([(17, 5.6), (20.2, 5.6), (20.2, 8), (16.4, 10.6)], 1.8)
    c.line([(12, 14.6), (12, 18)]); c.rrect(8, 18, 16, 20.8, 1)
def car(c):
    c.rrect(3, 11, 21, 18, 2); c.poly([(6.4, 11.4), (9, 6), (15, 6), (17.6, 11.4)])
    c.poly([(8.6, 10.2), (10.2, 7.6), (11.6, 7.6), (11.6, 10.2)], erase=True)
    c.poly([(12.4, 7.6), (13.8, 7.6), (15.4, 10.2), (12.4, 10.2)], erase=True)
    for x in (7.5, 16.5):
        c.dot((x, 18), 3.7, erase=True); c.dot((x, 18), 2.4)
def chat(c):
    c.rrect(3, 4, 21, 16.5, 3, w=2); c.poly([(7, 15), (7, 20.6), (12.4, 15.4)])
    c.line([(7, 8.2), (17, 8.2)], 1.6); c.line([(7, 11.8), (13, 11.8)], 1.6)
def figure(c):
    c.dot((12, 5.4), 2.7); c.line([(12, 9.2), (12, 15)], 2.6)
    c.line([(6, 11), (12, 9.6), (18, 11)]); c.line([(12, 15), (8.4, 21)]); c.line([(12, 15), (15.6, 21)])
def hanger(c):
    c.arc((12, 6.4), 2.3, 150, 360); c.line([(12, 8.7), (12, 11.2)])
    c.line([(12, 11.2), (3.6, 18.6), (20.4, 18.6), (12, 11.2)])
def shirt(c):
    c.poly([(8, 4), (10.4, 5.6), (13.6, 5.6), (16, 4), (21, 8), (18.4, 11.2), (17, 10), (17, 20), (7, 20), (7, 10),
            (5.6, 11.2), (3, 8)])
    c.pie((12, 3.6), 3, 0, 180, erase=True)
def eye(c):
    pts = []
    for i in range(-10, 11):
        t = i / 10.0
        pts.append((12 + 9.4 * t, 12 - 5.6 * (1 - t * t)))
    c.line(pts); c.line([(p[0], 24 - p[1]) for p in pts]); c.dot((12, 12), 2.8)
def eye_off(c):
    eye(c); c.line([(5, 20), (19, 4)], 4.4, erase=True); c.line([(5, 20), (19, 4)], 2.0)
def link(c):
    c.rrect(2.6, 8.4, 13.4, 15.6, 3.6, w=2); c.rrect(10.6, 8.4, 21.4, 15.6, 3.6, w=2)
def unlink(c):
    c.rrect(1.6, 8.4, 10.6, 15.6, 3.6, w=2); c.rrect(13.4, 8.4, 22.4, 15.6, 3.6, w=2)
def hand(c):
    c.rrect(6, 10.5, 18, 20.5, 3.2)
    for x in (7.6, 10.5, 13.5, 16.4):
        c.line([(x, 11), (x, 5.2)], 2.2)
    c.line([(6.4, 14), (3.4, 11.6)], 2.4)
def backpack(c):
    c.arc((12, 5.4), 2.4, 180, 360, 1.8); c.rrect(4.5, 6.4, 19.5, 21.4, 5.0)
    c.line([(4.5, 12.2), (19.5, 12.2)], 1.4, erase=True)
    c.rrect(8.4, 15, 15.6, 19.4, 1.2, w=1.5, erase=True)
def swap(c):
    c.line([(4, 8), (18, 8)]); arrow_head(c, (21, 8), (1, 0), 3.6)
    c.line([(20, 16), (6, 16)]); arrow_head(c, (3, 16), (-1, 0), 3.6)
# --- mecanica de veiculo ---
def engine(c):
    c.rrect(6, 9, 18, 19, 2, w=2); c.line([(9, 9), (9, 6), (15, 6)]); c.line([(12, 6), (12, 9)])
    c.line([(3, 12), (6, 12)]); c.line([(3, 16.5), (6, 16.5)]); c.line([(18, 14), (21, 14)])
def battery(c):
    c.rrect(3, 8, 21, 19.5, 2, w=2); c.rrect(6, 5, 9.2, 8.4, 0.8); c.rrect(14.8, 5, 18, 8.4, 0.8)
    c.line([(7.5, 13.8), (11.5, 13.8)], 1.6); c.line([(9.5, 11.8), (9.5, 15.8)], 1.6); c.line([(14, 13.8), (17.5, 13.8)], 1.6)
def tire(c):
    c.ring((12, 12), 8.4, 3.6); c.ring((12, 12), 2.6, 1.6)
    for k in range(4):
        a = math.radians(45 + k * 90)
        c.line([(12 + 3.4 * math.cos(a), 12 + 3.4 * math.sin(a)), (12 + 6.2 * math.cos(a), 12 + 6.2 * math.sin(a))], 1.4)
def fuel(c):
    c.rrect(4.5, 3.5, 15, 21, 2, w=2); c.rrect(7.4, 6.6, 12.1, 11.2, 0.8)
    c.line([(15, 9), (18.6, 9), (18.6, 16.4)], 1.8); c.dot((18.6, 17.6), 1.5)
def door(c):
    c.line([(5, 20.5), (5, 9), (9.6, 4.2), (19, 4.2), (19, 20.5), (5, 20.5)]); c.line([(8, 9), (16, 9)])
    c.line([(14, 14), (16.4, 14)], 1.8)
def window(c):
    c.rrect(3.6, 5, 20.4, 19, 2.4, w=2); c.line([(8, 14.8), (12.6, 9.2)], 1.6); c.line([(12, 15.8), (15.4, 11.7)], 1.6)
def bulb(c):
    c.ring((12, 9.6), 5.6, 2); c.line([(9.6, 14.6), (9.6, 17.4), (14.4, 17.4), (14.4, 14.6)])
    c.line([(10.2, 20.4), (13.8, 20.4)]); c.line([(10.6, 9.8), (12, 12.4), (13.4, 9.8)], 1.4)
def seat(c):
    c.rrect(6.6, 3.5, 13, 15, 2.4); c.rrect(6.6, 13.4, 19.6, 18.6, 2); c.line([(9, 18.6), (9, 21.6)]); c.line([(17.4, 18.6), (17.4, 21.6)])
def trunk(c):
    c.rrect(3, 8, 21, 20, 2.2, w=2); c.line([(3, 12.6), (21, 12.6)], 1.6); c.line([(9.6, 16.4), (14.4, 16.4)], 2)
def brake(c):
    c.ring((12, 12), 8.2, 2.4); c.ring((12, 12), 2.4, 1.6); c.arc((12, 12), 5.2, 300, 60, 3.6)
def suspension(c):
    c.line([(12, 3), (12, 5), (6.8, 7.4), (17.2, 10.2), (6.8, 13), (17.2, 15.8), (12, 18.4), (12, 21)])
def exhaust(c):
    c.rrect(5.4, 7.6, 17.4, 16.6, 3.4, w=2); c.line([(2.6, 12), (5.4, 12)]); c.line([(17.4, 12), (21, 12)])
    c.dot((21.6, 7.6), 1.2); c.dot((19.4, 4.6), 1.0)

def gift(c):
    c.rrect(4, 10, 20, 20.5, 1.6, w=2); c.rrect(3, 7, 21, 11, 1.4)
    c.line([(12, 7.5), (12, 20)], 2.4)
    c.line([(12, 7), (8.2, 3.8), (6.6, 5.6), (12, 7)], 1.8); c.line([(12, 7), (15.8, 3.8), (17.4, 5.6), (12, 7)], 1.8)
def calendar(c):
    c.rrect(3.5, 5.5, 20.5, 20.5, 2.2, w=2); c.rrect(3.5, 5.5, 20.5, 10, 2.2)
    c.line([(8, 3.4), (8, 7)], 2.2); c.line([(16, 3.4), (16, 7)], 2.2)
    for (x, y) in ((8, 13.6), (12, 13.6), (16, 13.6), (8, 17.2), (12, 17.2)):
        c.dot((x, y), 1.25)
def megaphone(c):
    c.poly([(4, 9.5), (9, 9.5), (17.5, 4.5), (17.5, 19.5), (9, 14.5), (4, 14.5)])
    c.line([(6.5, 15), (8.4, 20.2)], 2.4)
    c.arc((17.5, 12), 3.4, -60, 60, 1.8)
def ticket(c):
    c.rrect(2.5, 6.5, 21.5, 17.5, 2.0)
    c.dot((2.5, 12), 2.3, erase=True); c.dot((21.5, 12), 2.3, erase=True)
    for y in (8.4, 11.1, 13.8):
        c.rrect(15.3, y, 16.7, y + 1.6, 0.6, erase=True)
    c.line([(6.6, 9.6), (11.4, 9.6), (6.6, 14.4), (11.4, 14.4)], 1.7, erase=True)


# ---- personagem (janela do personagem: abas, informacoes, habilidades, protecao, temperatura) ---

def shield(c):
    c.line([(12, 3.5), (19.5, 6.5), (19, 13), (16, 17.5), (12, 20.5), (8, 17.5), (5, 13), (4.5, 6.5), (12, 3.5)])
    c.line([(8.5, 12), (11, 14.5), (15.5, 9.5)], 1.8)
def thermometer(c):
    c.line([(10, 14.5), (10, 5), (14, 5), (14, 14.5)])
    c.arc((12, 5), 2, 180, 360)
    c.ring((12, 17), 3.6)
    c.dot((12, 17), 1.8); c.line([(12, 9), (12, 16)], 1.6)
    c.line([(16.5, 7), (18.5, 7)], 1.4); c.line([(16.5, 10), (18.5, 10)], 1.4)
def skull(c):
    c.poly([(12, 3.5), (17.5, 5.5), (19.5, 10), (18.5, 14), (16, 15.5), (16, 19.5), (8, 19.5), (8, 15.5), (5.5, 14), (4.5, 10), (6.5, 5.5)])
    c.dot((9, 11), 2.1, erase=True); c.dot((15, 11), 2.1, erase=True)
    c.poly([(12, 13), (13.2, 15.2), (10.8, 15.2)], erase=True)
    c.line([(10.5, 17), (10.5, 19.5)], 1.1, erase=True); c.line([(13.5, 17), (13.5, 19.5)], 1.1, erase=True)
def hourglass(c):
    c.line([(6, 4), (18, 4)]); c.line([(6, 20), (18, 20)])
    c.line([(7.5, 4), (7.5, 7), (12, 12), (7.5, 17), (7.5, 20)])
    c.line([(16.5, 4), (16.5, 7), (12, 12), (16.5, 17), (16.5, 20)])
    c.poly([(9, 19), (15, 19), (12, 15.5)])
def scale(c):
    c.rrect(4, 7, 20, 20, 3, w=2)
    c.arc((12, 7), 3, 180, 360)
    c.line([(12, 15.5), (14.8, 11.5)], 1.8); c.dot((12, 15.5), 1.4)
def dna(c):
    k = 3 * math.pi / 16
    s1 = [(12 + 5 * math.sin(i * k / 2), 3.5 + i * 1.06) for i in range(17)]
    s2 = [(12 - 5 * math.sin(i * k / 2), 3.5 + i * 1.06) for i in range(17)]
    c.line(s1, 1.8); c.line(s2, 1.8)
    for i in (2, 6, 10, 14):
        dx = abs(5 * math.sin(i * k / 2)) - 0.8
        if dx > 1.2:
            y = 3.5 + i * 1.06
            c.line([(12 - dx, y), (12 + dx, y)], 1.3)

def scissors(c):
    c.ring((7, 17), 2.8); c.ring((17, 17), 2.8)
    c.line([(9, 15), (17, 4)]); c.line([(15, 15), (7, 4)])
def razor(c):
    c.rrect(3.5, 5, 20.5, 11, 1.5, w=2)
    c.line([(6, 8), (18, 8)], 1.2)
    c.line([(12, 11), (12, 20.5)], 2.6)
def book(c):
    c.line([(12, 6.5), (12, 20)])
    c.line([(12, 6.5), (8, 5), (3.5, 5.5), (3.5, 18.5), (8, 18), (12, 20)])
    c.line([(12, 6.5), (16, 5), (20.5, 5.5), (20.5, 18.5), (16, 18), (12, 20)])
def axe(c):
    c.line([(6, 20.5), (16, 6)], 2.4)
    c.poly([(12, 5.5), (17, 2.8), (21, 7.5), (19.5, 12.5), (15.5, 10.5)])
def run(c):
    c.dot((15, 4.5), 2.1)
    c.line([(13.5, 8), (10.5, 13.5), (14, 16), (13, 20.5)])
    c.line([(10.5, 13.5), (6.5, 16.5), (4, 15.5)])
    c.line([(13.5, 8), (8.5, 9), (6.5, 12)]); c.line([(13.5, 8), (16, 11.5), (19.5, 12)])
def sword(c):
    c.line([(5, 19), (17.5, 6.5)], 2.2); c.line([(17.5, 6.5), (20, 4)], 1.4)
    c.line([(5.5, 12.5), (11.5, 18.5)], 2.0)
    c.line([(3.5, 20.5), (6, 18)], 2.8)
def hammer(c):
    c.line([(4.5, 20.5), (13, 12)], 2.4)
    cx, cy, ux, uy = 15, 9, 0.7071, 0.7071          # cabeca perpendicular ao cabo
    L, T = 7.5, 2.6
    c.poly([(cx - ux * L - uy * T, cy - uy * L + ux * T), (cx + ux * L - uy * T, cy + uy * L + ux * T),
            (cx + ux * L + uy * T, cy + uy * L - ux * T), (cx - ux * L + uy * T, cy - uy * L - ux * T)])

def crosshair(c):
    c.ring((12, 12), 6.5)
    c.line([(12, 2.5), (12, 7.5)]); c.line([(12, 16.5), (12, 21.5)])
    c.line([(2.5, 12), (7.5, 12)]); c.line([(16.5, 12), (21.5, 12)])
    c.dot((12, 12), 1.5)
def leaf(c):
    c.poly([(4.5, 19.5), (5, 11), (9.5, 5.5), (19.5, 4.5), (18.5, 13), (13, 18.5)])
    c.line([(5, 19), (15.5, 8.5)], 1.6, erase=True)
def dumbbell(c):
    c.line([(7, 12), (17, 12)], 2.2)
    c.rrect(3.5, 6.5, 7.5, 17.5, 1.2); c.rrect(16.5, 6.5, 20.5, 17.5, 1.2)
    c.line([(2, 10), (2, 14)], 1.6); c.line([(22, 10), (22, 14)], 1.6)
def tooth(c):
    c.line([(12, 6), (9, 4.5), (5.5, 5.5), (4.5, 9.5), (6, 13), (7, 19.5), (9, 20.5), (10.5, 15.5), (12, 14.5),
            (13.5, 15.5), (15, 20.5), (17, 19.5), (18, 13), (19.5, 9.5), (18.5, 5.5), (15, 4.5), (12, 6)])
def claw(c):
    for dx in (-5.5, 0, 5.5):
        pts = [(12 + dx + 3.5 * (1 - t / 8) ** 2 - 1.5, 3.5 + t * 2.1) for t in range(9)]
        c.line(pts, 2.0)

def flame(c):
    c.poly([(12, 2.5), (16, 8), (18.5, 13.5), (17, 18.5), (12, 21.5), (7, 18.5), (5.5, 13.5), (8, 9), (10, 12), (11, 7)])
    c.poly([(12, 13), (14.2, 16.5), (13.5, 19), (12, 20), (10.5, 19), (10, 16.5)], erase=True)
def chart(c):
    c.line([(4, 20), (20, 20)])
    c.line([(7, 20), (7, 13)], 2.6); c.line([(12, 20), (12, 8)], 2.6); c.line([(17, 20), (17, 4.5)], 2.6)


# Animais (RZ_AnimalInfo)
def paw(c):
    c.dot((5.8, 10.2), 2.2); c.dot((9.6, 5.8), 2.3); c.dot((14.4, 5.8), 2.3); c.dot((18.2, 10.2), 2.2)
    c.poly([(12, 11.2), (15.6, 13), (18, 16.6), (17.2, 19.6), (14.4, 20.4), (12, 19.4), (9.6, 20.4),
            (6.8, 19.6), (6, 16.6), (8.4, 13)])
def bottle(c):
    c.rrect(7.5, 9.5, 16.5, 21, 2.2, w=2)
    c.line([(6.5, 9.5), (17.5, 9.5)])
    c.poly([(10, 8.6), (10.6, 4.6), (12, 3), (13.4, 4.6), (14, 8.6)])
    c.line([(10, 13.5), (12.5, 13.5)], 1.4); c.line([(10, 16.5), (12.5, 16.5)], 1.4)
def egg(c):
    pts = []
    for i in range(0, 360, 6):
        t = math.radians(i)
        ry = 8.4
        rx = 6.4 * (1 + 0.14 * math.sin(t))   # mais estreito em cima (sin<0 = topo na tela)
        pts.append((12 + rx * math.cos(t), 12.8 + ry * math.sin(t)))
    c.poly(pts)
def milk(c):
    c.line([(7, 9), (7, 20.5), (17, 20.5), (17, 9), (14.5, 5.5), (9.5, 5.5), (7, 9)])
    c.line([(7, 9), (17, 9)])
    c.line([(9.5, 3), (14.5, 3)])
    c.dot((12, 15.4), 2.4); c.poly([(12, 11.2), (9.8, 14.6), (14.2, 14.6)])
def wool(c):
    c.ring((11, 11.5), 8)
    c.arc((11, -2.5), 12.5, 58, 122, 1.5)
    c.arc((11, 25.5), 12.5, 238, 302, 1.5)
    c.arc((-2.5, 11.5), 12.5, -40, 40, 1.5)
    c.line([(16.5, 17.5), (19, 20.5), (22, 21)], 1.6)
def male(c):
    c.ring((10, 14), 5.6)
    c.line([(14, 10), (19.5, 4.5)])
    c.line([(13.5, 4.5), (19.5, 4.5), (19.5, 10.5)])
def female(c):
    c.ring((12, 9.2), 5.6)
    c.line([(12, 14.8), (12, 21.5)])
    c.line([(8.5, 18.2), (15.5, 18.2)])


def brush(c):
    c.line([(20, 4), (13, 11)], 2.2)
    c.line([(12, 9.5), (15, 12.5)], 2.4)
    c.poly([(11, 11), (13, 13), (11, 18), (7.5, 20), (4, 20.5), (4.5, 17), (6.5, 13.5)])
def eraser(c):
    c.line([(9.5, 20), (3.5, 14), (13, 4.5), (19.5, 11), (10.5, 20), (9.5, 20)])
    c.poly([(3.5, 14), (8.25, 9.25), (14.75, 15.75), (10.5, 20), (9.5, 20)])
    c.line([(13, 20), (20.5, 20)])
def bucket(c):
    c.line([(4.5, 9), (15.5, 9), (14, 20.5), (6, 20.5), (4.5, 9)])
    c.arc((10, 9), 5, 180, 360, 1.8)
    c.poly([(5.2, 13), (14.8, 13), (14, 20.5), (6, 20.5)])
    c.dot((19.5, 17.5), 1.9); c.poly([(19.5, 12.5), (17.7, 16.8), (21.3, 16.8)])
def picker(c):
    c.line([(4.5, 19.5), (13, 11)], 2.0)
    c.line([(10, 8), (16, 14)], 2.4)
    c.dot((17, 7), 3.8)
    c.dot((4.5, 19.5), 1.3)
def undo(c):
    c.line([(6, 9), (15, 9)])
    c.arc((15, 14), 5, 270, 450)
    c.line([(15, 19), (8, 19)])
    arrow_head(c, (2.8, 9), (-1, 0), 3.4)
def grid(c):
    c.rrect(3.5, 3.5, 20.5, 20.5, 2.2, w=2)
    for v in (9.2, 14.8):
        c.line([(v, 4.5), (v, 19.5)], 1.6)
        c.line([(4.5, v), (19.5, v)], 1.6)


ICONS = {
    "close": close, "minus": minus, "plus": plus, "check": check, "info": info, "warning": warning,
    "search": search, "filter": filt, "sort": sort, "refresh": refresh, "edit": edit, "trash": trash,
    "lock": lock, "pin": pin, "chevron_up": chev_up, "chevron_down": chev_down,
    "chevron_left": chev_left, "chevron_right": chev_right, "heart": heart, "drop": drop,
    "clock": clock, "coin": coin, "user": user, "users": users, "home": home, "map_pin": map_pin,
    "wrench": wrench, "gear": gear, "bell": bell, "mail": mail, "star": star, "star_o": star_o, "grip": grip, "trophy": trophy,
    "car": car, "chat": chat,
    "figure": figure, "hanger": hanger, "shirt": shirt, "eye": eye, "eye_off": eye_off, "link": link,
    "unlink": unlink, "hand": hand, "backpack": backpack, "swap": swap,
    "engine": engine, "battery": battery, "tire": tire, "fuel": fuel, "door": door, "window": window,
    "bulb": bulb, "seat": seat, "trunk": trunk, "brake": brake, "suspension": suspension, "exhaust": exhaust,
    "gift": gift, "calendar": calendar, "megaphone": megaphone, "ticket": ticket,
    "shield": shield, "thermometer": thermometer, "skull": skull, "hourglass": hourglass, "scale": scale,
    "dna": dna, "scissors": scissors, "razor": razor, "book": book, "axe": axe, "run": run, "sword": sword,
    "hammer": hammer, "crosshair": crosshair, "leaf": leaf, "dumbbell": dumbbell, "tooth": tooth, "claw": claw,
    "flame": flame, "chart": chart,
    "paw": paw, "bottle": bottle, "egg": egg, "milk": milk, "wool": wool, "male": male, "female": female,
    "brush": brush, "eraser": eraser, "bucket": bucket, "picker": picker, "undo": undo, "grid": grid,
}
SIZES = (16, 24)


def render(fn):
    cv = Canvas()
    fn(cv)
    return cv.done()


def to_rgba(mask, size):
    small = mask.resize((size, size), Image.LANCZOS)
    img = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    img.putalpha(small)
    return img


def main():
    repo = pathlib.Path(__file__).resolve().parents[4]
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path,
                    default=repo / "Contents" / "mods" / "RZ_UIKit" / "42" / "media" / "ui" / "RZUI" / "icons")
    ap.add_argument("--sheet", type=pathlib.Path, help="grava folha de contato para revisao")
    args = ap.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    masks = {name: render(fn) for name, fn in ICONS.items()}
    for name, mask in masks.items():
        for size in SIZES:
            to_rgba(mask, size).save(args.out / f"{name}_{size}.png")
    print(f"{len(masks)} icones x {len(SIZES)} tamanhos gravados em {args.out}")
    print("nomes:", ", ".join(ICONS))

    if args.sheet:
        cols, cell, scale = 8, 24 * 4 + 28, 4
        rows = math.ceil(len(masks) / cols)
        sheet = Image.new("RGB", (cols * cell, rows * cell), (26, 27, 31))
        from PIL import ImageFont
        font = ImageFont.load_default()
        d = ImageDraw.Draw(sheet)
        for i, (name, mask) in enumerate(masks.items()):
            ox, oy = (i % cols) * cell + 14, (i // cols) * cell + 6
            big = to_rgba(mask, 24).resize((24 * scale, 24 * scale), Image.NEAREST)
            tint = Image.new("RGBA", big.size, (240, 240, 243, 255))
            tint.putalpha(big.getchannel("A"))
            sheet.paste(tint, (ox, oy), tint)
            small = to_rgba(mask, 16)
            t16 = Image.new("RGBA", small.size, (240, 240, 243, 255))
            t16.putalpha(small.getchannel("A"))
            sheet.paste(t16, (ox + 24 * scale + 2, oy), t16)
            d.text((ox, oy + 24 * scale + 4), name, fill=(150, 150, 158), font=font)
        sheet.save(args.sheet)
        print("folha de contato:", args.sheet)


if __name__ == "__main__":
    main()
