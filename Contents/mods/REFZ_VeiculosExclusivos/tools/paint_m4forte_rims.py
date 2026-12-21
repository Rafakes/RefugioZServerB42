"""Repinta os aros do BMW M4 GT3 Forte pela geometria da roda (nao por raio).

Uso: python tools/paint_m4forte_rims.py geo.npz [Variante ...]
Variante: sufixo de RZ_BMWM4GT3Forte<Variante>_Shell.png (padrao: todas). A cor vem do
final do nome: ...Azul ou ...Vermelho.
geo.npz: triangulos exportados dos FBX, <Peca>_p (n,3,3) em metros e <Peca>_u (n,3,2).
As texturas do mod agora sao 1024 (LANCZOS): para repintar, recupere as de 4096 (Azul/Vermelho: git show 76b26c8:...;
InvAzul/InvVermelho: RZVehicles/notas/Forte/Invertida) e reduza no fim.
"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

N = 4096
TEX = Path(__file__).resolve().parents[1] / "42/media/textures/Vehicles"
BASE = (Path(__file__).resolve().parents[5] / "RZVehicles/Contents/mods/RZVehicles"
        / "common/media/textures/Vehicles/RZ_BMWM4GT3_Shell.png")
geo = np.load(sys.argv[1])
CORES = {"Azul": (0, 104, 255), "Vermelho": (241, 13, 26)}
VARIANTES = sys.argv[2:] or ["Azul", "Vermelho", "InvAzul", "InvVermelho"]


def components(p):
    _, inv = np.unique(np.round(p.reshape(-1, 3), 4), axis=0, return_inverse=True)
    inv = inv.reshape(-1, 3)
    par = list(range(inv.max() + 1))

    def find(x):
        while par[x] != x:
            par[x] = par[par[x]]
            x = par[x]
        return x
    for a, b, c in inv:
        r = find(a)
        par[find(b)] = r
        par[find(c)] = r
    return np.array([find(t[0]) for t in inv])


def raster(uvs):
    im = Image.new("L", (N, N))
    d = ImageDraw.Draw(im)
    for t in uvs:
        d.polygon([(u * N - .5, (1 - v) * N - .5) for u, v in t], fill=255, outline=255)
    return im


rim, wheel, body = [], [], []
for k in geo.files:
    if not k.endswith("_u"):
        continue
    u = geo[k]
    if not k.startswith("Wheel"):
        body.append(u)
        continue
    p = geo[k[:-1] + "p"]
    r = np.hypot(p[..., 1], p[..., 2])
    c = components(p)
    keep = u[..., 0].max(1) < 8          # U >= 8: pinca, colorida pelo shader
    isrim = np.zeros(len(u), bool)
    for i in np.unique(c[keep]):
        m = c == i
        if m.sum() > 1000 and r[m].max() < .26:
            isrim |= m
    assert isrim.sum() == 2170, (k, isrim.sum())
    rim.append(u[isrim])
    wheel.append(u[keep & ~isrim])

R = raster(np.concatenate(rim))
W = raster(np.concatenate(wheel))
WG = np.array(W.filter(ImageFilter.MaxFilter(3))) > 0
W = np.array(W) > 0
B = np.array(raster(np.concatenate(body))) > 0
grow = np.array(R.filter(ImageFilter.MaxFilter(5))) > 0   # sangria de 2 px
R = np.array(R) > 0
print("aro", R.sum(), "conflito pneu/disco", (R & W).sum(), "carroceria", (R & B).sum())
# no texel disputado o pneu/disco vence: um ponto de cor no pneu aparece mais
paint = (R & ~W & ~B) | (grow & ~WG & ~B)
base = np.array(Image.open(BASE).convert("RGB").resize((N, N), Image.NEAREST))
tone = np.clip(.7 + base[..., :1] / 255 * 2, .74, 1)
for name in VARIANTES:
    col = next(v for k, v in CORES.items() if name.endswith(k))
    f = TEX / f"RZ_BMWM4GT3Forte{name}_Shell.png"
    a = np.array(Image.open(f))
    old = a.copy()
    s = a[..., :3].astype(int)
    tinted = (s.max(2) - s.min(2) > 60) & (s.argmax(2) == int(np.argmax(col)))
    back = WG & ~paint & ~B & tinted
    a[back, :3] = base[back]
    a[paint, :3] = (np.array(col) * tone[paint]).round()
    print(name, "restaurados", back.sum(), "alterados", (a != old).any(2).sum(),
          "na carroceria", ((a != old).any(2) & B).sum())
    Image.fromarray(a).save(f, optimize=True)
