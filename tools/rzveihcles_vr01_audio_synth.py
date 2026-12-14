"""Sintese do V8 2.4 F1 (virabrequim plano, 8 explosoes por ciclo de 2 voltas) para o VR-01.

Gera loops periodicos (emenda perfeita) em RPMs de referencia, uma base mecanica sem tom,
partida / desligamento / falha de ignicao, e uma previa que simula a mixagem do Lua.
Uso: python -I f1synth.py <pasta_saida>
"""
import sys, os, json, wave
import numpy as np

SR = 44100
OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(2010)

# Variacao fixa por cilindro (ordem de ignicao plana alterna bancos A/B).
CYL_AMP = np.array([1.00, 0.93, 0.97, 0.90, 1.03, 0.95, 0.99, 0.92])
CYL_JIT = np.array([0.000, 0.012, -0.008, 0.010, -0.004, 0.009, -0.011, 0.006])  # fracao do intervalo


def write(path, x):
    x = np.clip(x, -1, 1)
    w = wave.open(path, "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((x * 32767).astype("<i2").tobytes()); w.close()


def eq_curve(freqs, rpm_n):
    """Ganho espectral: corpo do escape, ressonancias de coletor/airbox, corte suave no topo."""
    f = np.maximum(freqs, 1.0)
    g = 1.0 / (1.0 + (70.0 / f) ** 4)                      # passa-altas 70 Hz
    g *= 1.0 / np.sqrt(1.0 + (f / (7000 + 3500 * rpm_n)) ** 4)  # passa-baixas que abre com o giro

    def peak(fc, db, q):
        bw = fc / q
        return 1.0 + (10 ** (db / 20) - 1.0) * np.exp(-0.5 * ((f - fc) / bw) ** 2)
    g *= peak(950, 3.5, 1.4) * peak(2300, 5.0 + 2.0 * rpm_n, 1.8) * peak(4600, 2.5 + 2.5 * rpm_n, 2.2)
    g *= 1.0 - 0.35 * np.exp(-0.5 * ((f - 6200) / 900) ** 2)  # tira o chiado agressivo
    return g


def circ_filter(x, gain_fn):
    X = np.fft.rfft(x)
    fr = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(X * gain_fn(fr), len(x))


def engine_from_phase(phase_cycles, rpm_of_t, load_of_t, periodic):
    """phase_cycles: fase acumulada em ciclos do motor (1 ciclo = 2 voltas = 8 explosoes).
    Monta o trem de pulsos por explosao, convolui com o pulso de escape e aplica cor/aspereza."""
    n = len(phase_cycles)
    fire_pos = phase_cycles * 8.0
    samples = np.arange(n, dtype=float)
    # trem de impulsos: um por explosao, posicao fracionaria distribuida entre 2 amostras
    imp_a = np.zeros(n); imp_b = np.zeros(n)
    if periodic:
        total = int(round(fire_pos[-1] + (fire_pos[1] - fire_pos[0])))  # explosoes no loop inteiro
        ks = np.arange(total)
        firing_at = ks * (n / total)
    else:
        ks = np.arange(int(np.ceil(fire_pos[0])), int(np.floor(fire_pos[-1])) + 1)
        firing_at = np.interp(ks, fire_pos, samples)
    rate = np.gradient(fire_pos)  # explosoes por amostra
    for k, at in zip(ks, firing_at):
        cyl = int(k % 8)
        interval = 1.0 / max(rate[min(int(at), n - 1)], 1e-9)  # amostras entre explosoes
        pos = at + CYL_JIT[cyl] * interval
        p0 = int(np.floor(pos)); w1 = pos - p0
        amp = CYL_AMP[cyl] * (1.0 + 0.025 * rng.standard_normal())
        target = imp_a if cyl % 2 == 0 else imp_b
        for p, w in ((p0, 1 - w1), (p0 + 1, w1)):
            if periodic:
                target[p % n] += amp * w
            elif 0 <= p < n:
                target[p] += amp * w
    rpm_mean = float(np.mean(rpm_of_t))
    rpm_n = np.clip((rpm_mean - 3500) / 14500, 0, 1)

    # pulso de escape (bancos com tubos de comprimento diferente -> ressonancias diferentes)
    t = np.arange(int(0.012 * SR)) / SR
    def kernel(fres, fres2):
        dec = 0.0016 - 0.0008 * rpm_n
        env = (1 - np.exp(-t / 0.00012)) * np.exp(-t / dec)
        k = env * (np.sin(2 * np.pi * fres * t) + 0.55 * np.sin(2 * np.pi * fres2 * t + 0.7))
        k += 0.9 * (1 - np.exp(-t / 0.0002)) * np.exp(-t / (dec * 2.2))  # componente de pressao
        return k - np.mean(k) * 0.0
    ka = kernel(1350, 3100); kb = kernel(1480, 2850)

    def conv(sig, k):
        if periodic:
            K = np.fft.rfft(k, n); return np.fft.irfft(np.fft.rfft(sig) * K, n)
        m = n + len(k); K = np.fft.rfft(k, m)
        return np.fft.irfft(np.fft.rfft(sig, m) * K, m)[:n]
    tone = conv(imp_a, ka) + conv(imp_b, kb)

    # envelope das explosoes para modular o ruido (aspereza do escape)
    env_k = np.exp(-t / (0.0011 - 0.0004 * rpm_n))
    env = conv(imp_a + imp_b, env_k)
    env /= (np.max(env) + 1e-9)
    noise = rng.standard_normal(n)
    noise = circ_filter(noise, lambda f: np.exp(-0.5 * ((np.log(np.maximum(f, 1) / 3200)) / 0.55) ** 2)) if periodic \
        else np.convolve(noise, np.hanning(9) / 4.5, "same")
    noise *= 0.25 + 0.75 * env
    load = np.asarray(load_of_t) if np.ndim(load_of_t) else np.full(n, load_of_t)
    x = tone / (np.std(tone) + 1e-9) + (0.16 + 0.20 * rpm_n) * (0.6 + 0.4 * load) * noise / (np.std(noise) + 1e-9)

    # cor do escape
    if periodic:
        x = circ_filter(x, lambda f: eq_curve(f, rpm_n))
    else:
        x = circ_filter(np.concatenate([x, np.zeros(2048)]), lambda f: eq_curve(f, rpm_n))[:n]
    # saturacao leve (aspereza com carga), sem esmagar
    drive = 0.55 + 0.45 * load
    x = x / (np.std(x) + 1e-9) * 0.30
    x = np.tanh(drive * x) / drive
    return x


def make_loop(rpm_target, seconds=1.0, load=1.0):
    cycles = max(4, int(round(seconds * rpm_target / 120)))
    L = int(round(cycles * SR * 120 / rpm_target))
    rpm_ref = cycles * 120 * SR / L
    phase = np.arange(L) * (rpm_ref / 120 / SR)
    x = engine_from_phase(phase, np.full(L, rpm_ref), load, periodic=True)
    x = x - np.mean(x)
    x *= 0.20 / np.sqrt(np.mean(x ** 2))
    pk = np.max(np.abs(x))
    if pk > 0.89: x *= 0.89 / pk
    return x, rpm_ref


def make_oneshot(rpm_curve, load_curve, extra=None):
    n = len(rpm_curve)
    phase = np.cumsum(rpm_curve / 120 / SR)
    x = engine_from_phase(phase, rpm_curve, load_curve, periodic=False)
    level = np.clip(rpm_curve / 4000, 0, 1) ** 0.7
    x = x * level
    if extra is not None:
        x = x + extra
    return x


def starter_whine(n, f0, f1, amp=0.12):
    f = np.linspace(f0, f1, n)
    ph = np.cumsum(f / SR) * 2 * np.pi
    s = np.sin(ph) + 0.4 * np.sin(2 * ph) + 0.15 * np.sin(5 * ph)
    s += 0.25 * circ_filter(rng.standard_normal(n), lambda fr: np.exp(-0.5 * ((fr - 2500) / 900) ** 2))
    return amp * s / np.max(np.abs(s))


def fade(x, a=0.01, b=0.03):
    na, nb = int(a * SR), int(b * SR)
    if na: x[:na] *= np.linspace(0, 1, na)
    if nb: x[-nb:] *= np.linspace(1, 0, nb)
    return x


# ---------------- loops principais ----------------
LOOP_RPMS = [4600, 8000, 11800, 16200]
loops = {}
meta = []
for i, r in enumerate(LOOP_RPMS):
    x, ref = make_loop(r, seconds=1.0)
    name = "Rev%d" % i
    write(os.path.join(OUT, name + ".wav"), x)
    loops[name] = (x, ref)
    meta.append({"name": name, "rpm": round(ref, 3), "samples": len(x)})
    print(name, "ref rpm", round(ref, 2), "len", len(x), "rms", round(float(np.sqrt(np.mean(x**2))), 3),
          "pk", round(float(np.max(np.abs(x))), 3), "seam", round(float(abs(x[0] - x[-1])), 4),
          "typ", round(float(np.median(np.abs(np.diff(x)))), 4))

# ---------------- base mecanica (sem tom definido) ----------------
n = 2 * SR
mech = circ_filter(rng.standard_normal(n), lambda f: np.exp(-0.5 * ((np.log(np.maximum(f, 1) / 1800)) / 0.9) ** 2))
tick = np.zeros(n); tick[rng.choice(n, 260, replace=False)] = rng.uniform(0.3, 1.0, 260)
tick = circ_filter(tick, lambda f: np.exp(-0.5 * ((f - 4200) / 1400) ** 2))
mech = mech / np.std(mech) + 0.6 * tick / (np.std(tick) + 1e-9)
mech *= 0.06 / np.sqrt(np.mean(mech ** 2))
write(os.path.join(OUT, "Mechanical.wav"), mech)

# ---------------- partida / desligamento / falha ----------------
# partida: arranque externo 0.45 s, pega, sobe para ~6500 e assenta na marcha lenta (4200)
d = 1.25; n = int(d * SR); t = np.arange(n) / SR
rpm = np.where(t < 0.45, 300 + 500 * t / 0.45,
               np.where(t < 0.70, 800 + 5700 * (t - 0.45) / 0.25, 4200 + 2300 * np.exp(-(t - 0.70) / 0.12)))
load = np.where((t > 0.45) & (t < 0.72), 1.0, 0.25)
wh = starter_whine(n, 380, 620); wh[int(0.5 * SR):] *= np.exp(-np.arange(n - int(0.5 * SR)) / SR / 0.05)
start = make_oneshot(rpm, load, extra=wh)
start[:int(0.45 * SR)] *= 0.25  # antes de pegar, so tosse fraca
start = fade(start, 0.005, 0.12)
start *= 0.62 / np.max(np.abs(start))
write(os.path.join(OUT, "Start.wav"), start)

# desligamento: cai da marcha lenta ate parar
d = 0.9; n = int(d * SR); t = np.arange(n) / SR
rpm = 4200 * np.exp(-t / 0.22) + 1
stop = make_oneshot(rpm, np.full(n, 0.15))
stop = fade(stop, 0.03, 0.2)
stop *= 0.55 / np.max(np.abs(stop))
write(os.path.join(OUT, "Stop.wav"), stop)

# falha de ignicao: so o arranque girando e tossindo
d = 0.7; n = int(d * SR); t = np.arange(n) / SR
rpm = 300 + 400 * np.sin(np.pi * t / d)
crank = 0.18 * make_oneshot(rpm, np.full(n, 0.3)) + starter_whine(n, 360, 420, 0.16)
crank = fade(crank, 0.01, 0.15)
crank *= 0.5 / np.max(np.abs(crank))
write(os.path.join(OUT, "Crank.wav"), crank)

json.dump(meta, open(os.path.join(OUT, "loops.json"), "w"), indent=1)

# ---------------- previa: mesma mixagem do Lua ----------------
def mix_weights(r):
    refs = [m["rpm"] for m in meta]
    w = [0.0] * len(refs)
    if r <= refs[0]: w[0] = 1.0; return w
    if r >= refs[-1]: w[-1] = 1.0; return w
    for i in range(len(refs) - 1):
        if refs[i] <= r <= refs[i + 1]:
            u = np.log(r / refs[i]) / np.log(refs[i + 1] / refs[i])
            w[i] = np.cos(u * np.pi / 2); w[i + 1] = np.sin(u * np.pi / 2); return w

dur = 14.0; n = int(dur * SR); t = np.arange(n) / SR
# marcha lenta -> 1a -> troca -> 2a -> troca -> 3a ate o limite -> tira o pe -> lenta
def rpm_at(s):
    if s < 1.5: return 4200, 0.2
    seg = [(1.5, 3.4, 5200, 17500), (3.4, 5.6, 12500, 17800), (5.6, 8.6, 13500, 18000)]
    for a, b, r0, r1 in seg:
        if s < b:
            u = (s - a) / (b - a); return r0 + (r1 - r0) * (1 - (1 - u) ** 1.6), 1.0
    if s < 11.0: return 4200 + (18000 - 4200) * np.exp(-(s - 8.6) / 0.9), 0.0
    return 4200, 0.2
rpms = np.array([rpm_at(s)[0] for s in t[::64]]); loads = np.array([rpm_at(s)[1] for s in t[::64]])
rpms = np.interp(np.arange(n), np.arange(0, n, 64), rpms); loads = np.interp(np.arange(n), np.arange(0, n, 64), loads)
out = np.zeros(n)
for i, m in enumerate(meta):
    x = loops[m["name"]][0]
    pitch = np.clip(rpms / m["rpm"], 0.5, 2.0)
    pos = np.cumsum(pitch) % len(x)
    p0 = np.floor(pos).astype(int); fr = pos - p0
    y = x[p0] * (1 - fr) + x[(p0 + 1) % len(x)] * fr
    w = np.array([mix_weights(r)[i] for r in rpms[::64]])
    w = np.interp(np.arange(n), np.arange(0, n, 64), w)
    out += y * w
gain = 0.62 + 0.38 * loads
out = out * gain + np.resize(mech, n) * 0.35
pv = np.concatenate([start, out * 0.95, stop])
pv *= 0.9 / np.max(np.abs(pv))
write(os.path.join(OUT, "PREVIEW_VR01_acelerada.wav"), pv)
print("preview", round(len(pv) / SR, 2), "s")
