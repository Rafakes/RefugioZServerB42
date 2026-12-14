#!/usr/bin/env python3
"""Gera as texturas do kit de interface RZ_UIKit (Refugio Z).

Saida (em Contents/mods/RZ_UIKit/42/media/ui/RZUI/corners):
  c{R}_f_{tl|tr|bl|br}.png   canto de PREENCHIMENTO de raio R   (mascara branca, alfa = cobertura)
  c{R}_o_{tl|tr|bl|br}.png   canto de CONTORNO de raio R, 1 px  (mascara branca)
Tambem gera icon.png e poster.png do mod (--no-branding para pular).

As texturas sao MASCARAS BRANCAS: a cor e aplicada no desenho pelo Lua (tokens do kit),
entao um unico conjunto de PNGs serve para qualquer tema. As bordas retas e o miolo nao
precisam de textura: o Lua os desenha com drawRect (ver RZUI/Draw.lua).

Arte original do projeto: nada aqui e copiado do NeatUI ou de outro mod.

Uso:
  python gen_ui_textures.py            # grava no mod RZ_UIKit do repo
  python gen_ui_textures.py --out DIR  # grava os cantos em outro lugar (teste)
"""
import argparse
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFont

RADII = (4, 6, 8)   # tem de coincidir com RZUI.T.radii em Tokens.lua
SS = 8              # supersampling por eixo (suaviza a borda)
OUTLINE = 1         # espessura do contorno em px (tem de coincidir com RZUI.T.border)


def corner_tl(radius, kind):
    """Canto superior-esquerdo r x r. O centro do circulo fica no canto inferior-direito do quadrado."""
    img = Image.new("RGBA", (radius, radius), (255, 255, 255, 0))
    px = img.load()
    outer2 = radius * radius
    inner2 = (radius - OUTLINE) ** 2
    for y in range(radius):
        for x in range(radius):
            hit = 0
            for sy in range(SS):
                for sx in range(SS):
                    fx = x + (sx + 0.5) / SS
                    fy = y + (sy + 0.5) / SS
                    d2 = (fx - radius) ** 2 + (fy - radius) ** 2
                    if kind == "f":
                        inside = d2 <= outer2
                    else:
                        inside = inner2 < d2 <= outer2
                    hit += inside
            alpha = round(255 * hit / (SS * SS))
            px[x, y] = (255, 255, 255, alpha)
    return img


def all_corners(radius, kind):
    tl = corner_tl(radius, kind)
    return {
        "tl": tl,
        "tr": tl.transpose(Image.FLIP_LEFT_RIGHT),
        "bl": tl.transpose(Image.FLIP_TOP_BOTTOM),
        "br": tl.transpose(Image.ROTATE_180),
    }


def rounded_square(size, radius, fill):
    ss = 4
    big = Image.new("RGBA", (size * ss, size * ss), (0, 0, 0, 0))
    ImageDraw.Draw(big).rounded_rectangle(
        (0, 0, size * ss - 1, size * ss - 1), radius=radius * ss, fill=fill)
    return big.resize((size, size), Image.LANCZOS)


def branding(size):
    """Icone/poster do mod: quadrado escuro arredondado, linha vermelha so como detalhe."""
    bg = (26, 27, 31, 255)
    accent = (209, 36, 46, 255)
    img = rounded_square(size, max(4, size // 8), bg)
    d = ImageDraw.Draw(img)
    bar_h = max(2, size // 32)
    d.rectangle((size // 8, size // 4, size - size // 8, size // 4 + bar_h), fill=accent)
    try:
        font = ImageFont.truetype("arialbd.ttf", size // 3)
    except OSError:
        font = ImageFont.load_default()
    d.text((size // 2, int(size * 0.62)), "RZ", fill=(240, 240, 243, 255), font=font, anchor="mm")
    return img


def main():
    repo = pathlib.Path(__file__).resolve().parents[4]
    mod = repo / "Contents" / "mods" / "RZ_UIKit"
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=mod / "42" / "media" / "ui" / "RZUI" / "corners")
    ap.add_argument("--no-branding", action="store_true")
    args = ap.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    n = 0
    for r in RADII:
        for kind in ("f", "o"):
            for pos, img in all_corners(r, kind).items():
                img.save(args.out / f"c{r}_{kind}_{pos}.png")
                n += 1
    print(f"{n} cantos gravados em {args.out}")

    if not args.no_branding:
        if not mod.exists():
            print(f"mod nao encontrado em {mod}; branding ignorado", file=sys.stderr)
            return
        (mod / "42").mkdir(parents=True, exist_ok=True)
        icon = branding(64)
        poster = branding(256)
        for d in (mod, mod / "42"):
            icon.save(d / "icon.png")
            poster.save(d / "poster.png")
        print("icon.png e poster.png gravados")


if __name__ == "__main__":
    main()
