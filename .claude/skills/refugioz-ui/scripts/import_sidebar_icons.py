#!/usr/bin/env python3
"""Importa os icones redesenhados da BARRA LATERAL para o RZ_UIKit (usados por RZUI/Skin/Sidebar.lua).

Entrada: uma pasta com os 27 PNGs de 128 x 96 px, fundo transparente, com os nomes de NAMES
(Heart_Off.png, Heart_On.png, ..., Furniture_Pickup.png ...). Arte em tons de cinza com detalhes
vermelhos, no estilo dos icones do jogo, mas desenho novo (nao recolorir/decalcar os PNGs do jogo).

Saida: Contents/mods/RZ_UIKit/42/media/ui/RZUI/sidebar/<W>/RZSB_<Nome>.png (prefixo evita colisao com texturas do jogo) nas 5 larguras do jogo
(48, 64, 80, 96, 128; altura = 0,75 x largura). Recusa a importacao inteira se faltar arquivo,
o tamanho estiver errado ou o fundo nao for transparente.

Uso: python import_sidebar_icons.py <pasta> [--sheet previa.png]
"""
import argparse
import pathlib
import sys

from PIL import Image

REPO = pathlib.Path(__file__).resolve().parents[4]
OUT = REPO / "Contents" / "mods" / "RZ_UIKit" / "42" / "media" / "ui" / "RZUI" / "sidebar"
WIDTHS = (48, 64, 80, 96, 128)
PAIRS = ["Heart", "Carpentry", "Build", "Furniture", "Search", "AnimalZone", "Map", "Client_Icon",
         "Admin_Icon", "Inventory", "War"]
SINGLE = ["Furniture_Pickup", "Furniture_Place", "Furniture_Rotate", "Furniture_Disassemble", "Furniture_Repair"]
NAMES = [f"{n}_{s}" for n in PAIRS for s in ("Off", "On")] + SINGLE


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src", type=pathlib.Path)
    ap.add_argument("--sheet", type=pathlib.Path)
    args = ap.parse_args()

    imgs, bad = {}, []
    for n in NAMES:
        p = args.src / f"{n}.png"
        if not p.exists():
            bad.append(f"falta {p.name}")
            continue
        im = Image.open(p).convert("RGBA")
        if im.size != (128, 96):
            bad.append(f"{p.name}: tamanho {im.size}, esperado (128, 96)")
        elif im.getpixel((0, 0))[3] != 0 or im.getchannel("A").getextrema()[0] != 0:
            bad.append(f"{p.name}: fundo nao e transparente")
        imgs[n] = im
    extra = sorted(p.name for p in args.src.glob("*.png") if p.stem not in NAMES)
    if bad:
        print("importacao recusada:\n  " + "\n  ".join(bad))
        sys.exit(1)

    for w in WIDTHS:
        d = OUT / str(w)
        d.mkdir(parents=True, exist_ok=True)
        size = (w, round(w * 0.75))
        for n, im in imgs.items():
            (im if size == im.size else im.resize(size, Image.LANCZOS)).save(d / f"RZSB_{n}.png", optimize=True)
    print(f"{len(imgs)} icones x {len(WIDTHS)} larguras em {OUT}")
    if extra:
        print("ignorados (nome desconhecido): " + ", ".join(extra))

    if args.sheet:
        cell = 60
        sheet = Image.new("RGBA", (cell * len(PAIRS), 36 * 3 + 40), (58, 78, 48, 255))
        for i, n in enumerate(PAIRS):
            for j, s in enumerate(("Off", "On")):
                sheet.alpha_composite(Image.open(OUT / "48" / f"RZSB_{n}_{s}.png"), (i * cell + 6, 6 + j * 44))
        for i, n in enumerate(SINGLE):
            sheet.alpha_composite(Image.open(OUT / "48" / f"RZSB_{n}.png"), (i * cell + 6, 6 + 2 * 44))
        sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST).save(args.sheet)
        print(f"folha (48 px, ampliada 2x): {args.sheet}")


if __name__ == "__main__":
    main()
