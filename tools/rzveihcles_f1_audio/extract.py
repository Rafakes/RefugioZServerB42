"""Extrai do audio do F2004 os loops (aceleracao / pe fora / marcha lenta) e os sons avulsos do VR-01.

Loops de aceleracao: trechos acelerando com o giro rastreado; o tom e "achatado" para um giro fixo
(mapeando a fase do motor) e o loop fecha com numero inteiro de ciclos + crossfade.
Pe fora: o mesmo material, com o filtro e a dinamica de desaceleracao (abafado, mais grave).
Uso: python -I extract.py <saida>
"""
import sys, os, json
import numpy as np, soundfile as sf
from scipy.signal import resample_poly, savgol_filter, butter, sosfiltfilt, sosfilt
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ltrack import local_track, dp_track, X_ALL, SR

OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
X = X_ALL
UP = 4
XU = None


def up():
    global XU
    if XU is None:
        XU = resample_poly(X, UP, 1)
    return XU


def read_at(times):
    xu = up(); p = times * SR * UP
    p0 = np.floor(p).astype(int); w = p - p0
    p0 = np.clip(p0, 0, len(xu) - 2)
    return xu[p0] * (1 - w) + xu[p0 + 1] * w


DP = {}


def flatten(t0, t1, rpm0, r_ref, tol=0.05):
    tr = None
    for (a, b), d in DP.items():  # varreduras rastreadas por Viterbi: usa o trecho do caminho
        if a <= t0 and t1 <= b:
            m = (d[:, 0] >= t0 - 0.05) & (d[:, 0] <= t1 + 0.05); tr = d[m]
    if tr is None:
        tr = local_track(t0, t1, rpm0, tol=tol)
    tt, rr = tr[:, 0], tr[:, 1]
    win = min(len(rr) // 2 * 2 - 1, 41)
    if win >= 7:
        rr = savgol_filter(rr, win, 2)
    ts = np.arange(int(t0 * SR), int(t1 * SR)) / SR
    r_s = np.interp(ts, tt, rr)
    theta = np.concatenate([[0], np.cumsum(r_s[:-1] / 120 / SR)])
    n_out = int(theta[-1] * 120 / r_ref * SR)
    u = np.arange(n_out) / SR
    tau = np.interp(u * r_ref / 120, theta, ts)
    return read_at(tau), float(np.median(rr))


def xfade_join(parts, r_ref, xf=0.03):
    """Junta pedacos de mesmo tom; corta cada um num ciclo inteiro para alinhar a fase."""
    cyc = 120 / r_ref * SR
    out = None
    nx = int(xf * SR)
    for p in parts:
        L = int(np.floor((len(p) - nx) / cyc) * cyc)
        p = p[:L + nx]
        if out is None:
            out = p; continue
        f = np.sin(np.linspace(0, np.pi / 2, nx)) ** 2
        out = np.concatenate([out[:-nx], out[-nx:] * (1 - f) + p[:nx] * f, p[nx:]])
    return out


def make_loop(y, r_ref, max_s=1.6, xf=0.04):
    cyc = 120 / r_ref * SR
    nx = int(xf * SR)
    avail = min(len(y) - nx, int(max_s * SR))
    C = int(np.floor(avail / cyc))
    L = int(round(C * cyc))
    f = np.sin(np.linspace(0, np.pi / 2, nx)) ** 2
    loop = y[:L].copy()
    loop[:nx] = y[:nx] * f + y[L:L + nx] * (1 - f)
    return loop, C * 120 * SR / L


def norm_rms(y, rms):
    y = y - np.mean(y)
    y = y * (rms / np.sqrt(np.mean(y ** 2)))
    pk = np.max(np.abs(y))
    return y * (0.95 / pk) if pk > 0.95 else y


def offthrottle(y, r_ref):
    """Pe fora: corta agudos (escape sem carga), realca o grave e reduz o nivel."""
    sos = butter(2, 1400 + 0.08 * r_ref, "low", fs=SR, output="sos")
    low = sosfiltfilt(sos, y)
    # loop continuo: filtra 3 copias e fica com a do meio para nao marcar a emenda
    big = np.concatenate([y, y, y]); low = sosfiltfilt(sos, big)[len(y):2 * len(y)]
    return 0.85 * low + 0.15 * y


def save(name, y):
    sf.write(os.path.join(OUT, name + ".wav"), np.clip(y, -1, 1).astype(np.float32), SR, subtype="PCM_16")


meta = {"on": [], "off": []}
DP[(16.02, 18.75)] = dp_track(16.02, 18.75, 6600, 17900, hop=128)
DP[(241.62, 243.85)] = dp_track(241.62, 243.85, 9100, 17300, hop=128)

# ---------------- aceleracao ----------------
ON = [
    # (giro de ref, lista de trechos (t0, t1, giro inicial aprox.))
    (7600, [(16.06, 16.78, 7000)]),
    (10200, [(16.98, 17.42, 10200), (241.92, 242.42, 10200)]),
    (13100, [(253.62, 254.20, 13150), (255.70, 256.25, 12800)]),
    (14600, [(217.05, 217.98, 14000)]),
    (16400, [(207.2, 209.2, 16350)]),
    (17500, [(90.85, 93.0, 16900)]),
]
for i, (ref, segs) in enumerate(ON):
    parts = []
    for t0, t1, r0 in segs:
        y, med = flatten(t0, t1, r0, ref)
        parts.append(y)
    y = xfade_join(parts, ref) if len(parts) > 1 else parts[0]
    loop, exact = make_loop(y, ref)
    rms = 0.15 + 0.03 * i / (len(ON) - 1)
    loop = norm_rms(loop, rms)
    save("On%d" % i, loop)
    off = norm_rms(offthrottle(loop, exact), rms * 0.85)
    save("Off%d" % i, off)
    meta["on"].append({"name": "On%d" % i, "rpm": round(exact, 3), "seconds": round(len(loop) / SR, 3)})
    meta["off"].append({"name": "Off%d" % i, "rpm": round(exact, 3)})
    print("On%d" % i, "ref", round(exact, 1), "dur", round(len(loop) / SR, 2), "pieces", [round(len(p) / SR, 2) for p in parts],
          "seam", round(abs(loop[0] - loop[-1]), 4), "typ", round(float(np.median(np.abs(np.diff(loop)))), 4))

# ---------------- marcha lenta (5040 rpm, sem achatar: ja e estavel) ----------------
idle_rpm = 5040.0  # picos harmonicos em multiplos de 42,0 Hz (ciclo) em 376-380 s; ja estavel, sem achatar
y = X[int(375.3 * SR):int(378.9 * SR)].copy()
idle, idle_exact = make_loop(y, idle_rpm, max_s=2.5, xf=0.08)
idle = norm_rms(idle, 0.11)
save("Idle", idle)
meta["idle"] = {"name": "Idle", "rpm": round(idle_exact, 3)}
print("Idle ref", round(idle_exact, 1), "dur", round(len(idle) / SR, 2))


def clip(t0, t1, fi=0.01, fo=0.05):
    y = X[int(t0 * SR):int(t1 * SR)].copy()
    a, b = int(fi * SR), int(fo * SR)
    y[:a] *= np.linspace(0, 1, a); y[-b:] *= np.linspace(1, 0, b)
    return y


def starter(n, f0=330, f1=520, amp=0.10):
    f = np.linspace(f0, f1, n); ph = np.cumsum(f / SR) * 2 * np.pi
    s = np.sin(ph) + 0.45 * np.sin(2 * ph) + 0.2 * np.sin(4 * ph)
    rng = np.random.default_rng(7)
    nz = sosfilt(butter(2, [1500, 4000], "band", fs=SR, output="sos"), rng.standard_normal(n))
    s = s / np.max(np.abs(s)) + 0.35 * nz / np.max(np.abs(nz))
    env = np.minimum(1, np.arange(n) / (0.04 * SR))
    return amp * s * env

# ---------------- partida: arranque + pega + acelerada leve, termina na lenta ----------------
crank_n = int(0.62 * SR)
engine = clip(1.60, 4.90, fi=0.10, fo=0.40)
start = np.zeros(crank_n + len(engine) - int(0.12 * SR))
w = starter(crank_n)
w[-int(0.12 * SR):] *= np.linspace(1, 0, int(0.12 * SR))
start[:crank_n] += w
off0 = crank_n - int(0.12 * SR)
start[off0:off0 + len(engine)] += engine
start *= 0.70 / np.max(np.abs(start))
save("Start", start)

# ---------------- falha: so o arranque ----------------
cr = starter(int(0.75 * SR), 320, 380, 0.12)
cr[-int(0.2 * SR):] *= np.linspace(1, 0, int(0.2 * SR))
save("Crank", cr * (0.5 / np.max(np.abs(cr))))

# ---------------- desligamento: a lenta perde rotacao ate parar ----------------
dur = 1.1; n = int(dur * SR); tt = np.arange(n) / SR
rate = np.exp(-tt / 0.32)
pos = np.cumsum(rate) % len(idle)
p0 = np.floor(pos).astype(int); fr = pos - p0
stop = idle[p0] * (1 - fr) + idle[(p0 + 1) % len(idle)] * fr
stop = sosfilt(butter(2, 2500, "low", fs=SR, output="sos"), stop)
stop *= np.exp(-tt / 0.45)
stop[:int(0.01 * SR)] *= np.linspace(0, 1, int(0.01 * SR))
stop[-int(0.15 * SR):] *= np.linspace(1, 0, int(0.15 * SR))
save("Stop", stop * (0.6 / np.max(np.abs(stop))))

# ---------------- freio: tirada de pe com duas reducoes (gravacao real) ----------------
brake = clip(215.22, 216.32, fi=0.03, fo=0.10)
save("Brake", brake * (0.75 / np.max(np.abs(brake))))
# reducao isolada (blip) para cada marcha reduzida
blip = clip(215.44, 215.66, fi=0.01, fo=0.06)
save("Blip", blip * (0.7 / np.max(np.abs(blip))))

json.dump(meta, open(os.path.join(OUT, "meta.json"), "w"), indent=1)
print(json.dumps(meta))
