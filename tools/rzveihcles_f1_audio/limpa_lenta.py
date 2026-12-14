"""Refaz a marcha lenta do VR-01 e limpa os loops mais baixos (On0/On1, Off0/Off1) e o desligamento.

A lenta antiga (375,3-378,9 s) supunha 5040 rpm. Na gravacao, o motor fica em ~4020 rpm na lenta,
e o trecho pegava uma acelerada: o loop nao fechava no ciclo do motor e era quase so chiado de fundo.

 * Idle: trecho estavel de 387,5 a 392,2 s. O giro e rastreado pelo 10o harmonico do ciclo (ordem 5, ~336 Hz),
   o tom e achatado, o loop fecha num numero inteiro de ciclos e passa por um pente harmonico.
 * On0/On1: o mesmo pente nos loops ja achatados pelo extract.py. Ronco de largada/pneu e chiado ficam de fora.
   Off0/Off1 sao refeitos dos On limpos com o filtro de pe fora do extract.py.
 * Stop: refeito da lenta nova, como no extract.py.
 * Start: o mesmo motor de arranque sintetico do extract.py, mas a pegada agora sai da lenta e do On0 limpos.
   O trecho cru da gravacao (1,6-4,9 s) era chiado e ficava a ~5000 rpm, em outro tom que a lenta que entra junto.
   Agora o giro sobe ate ~6000 rpm e assenta em 4033. O som some no tom e no volume da lenta, que assume.

Pente harmonico: o loop tem C ciclos exatos, entao o motor cai nos bins multiplos de C da FFT do loop.
Em volta de cada harmonico (+-6% do espacamento), o ganho de Wiener usa o ruido medido entre os harmonicos.
Os bins entre os harmonicos sao zerados. Rodar de novo sobre arquivos ja limpos quase nao muda nada.

Uso: python -I limpa_lenta.py <gravacao .mp3/.wav> <pasta VR01>
Le On0.wav/On1.wav da pasta, grava Idle, On0, On1, Off0, Off1, Stop e Start nela e imprime o giro exato da lenta.
"""
import sys, os
import numpy as np, soundfile as sf
from scipy.signal import butter, sosfiltfilt, sosfilt, hilbert, resample_poly

SR = 44100
IDLE_SEG = (387.5, 392.2)
IDLE_MAX_S = 4.0
LOOP_RPM = {"On0": 7599.963, "On1": 10200.015}  # giro exato dos loops (meta do extract.py)
LOOP_RMS = {"On0": 0.15, "On1": 0.156}           # rms do extract.py: 0.15 + 0.03 * i / 5


def mono(path):
    x, sr = sf.read(path, always_2d=True)
    assert sr == SR, sr
    return x.mean(axis=1)


def track_cycle(x, t0, t1, h=10, fc0=33.5, bw=14.0):
    """Frequencia do ciclo (Hz) amostra a amostra, pela fase do h-esimo harmonico."""
    a, b, pad = int(t0 * SR), int(t1 * SR), int(0.5 * SR)
    seg = x[a - pad:b + pad]
    y = sosfiltfilt(butter(4, [h * fc0 - bw, h * fc0 + bw], "band", fs=SR, output="sos"), seg)
    inst = np.diff(np.unwrap(np.angle(hilbert(y)))) * SR / (2 * np.pi)
    inst = sosfiltfilt(butter(2, 6.0, "low", fs=SR, output="sos"), inst)
    return x[a:b].copy(), inst[pad:pad + (b - a)] / h


def flatten(seg, fc, fc_ref):
    """Reamostra o trecho para o ciclo avancar sempre a fc_ref."""
    phase = np.concatenate([[0.0], np.cumsum(fc[:-1]) / SR])  # em ciclos
    n = int(phase[-1] / fc_ref * SR)
    pos = np.interp(np.arange(n) * fc_ref / SR, phase, np.arange(len(phase)))
    xu = resample_poly(seg, 4, 1)
    p = pos * 4
    p0 = np.clip(np.floor(p).astype(int), 0, len(xu) - 2)
    w = p - p0
    return xu[p0] * (1 - w) + xu[p0 + 1] * w


def cut_loop(y, C, L, xf=0.08):
    nx = int(xf * SR)
    assert len(y) >= L + nx, (len(y), L + nx)
    f = np.sin(np.linspace(0, np.pi / 2, nx)) ** 2
    loop = y[:L].copy()
    loop[:nx] = y[:nx] * f + y[L:L + nx] * (1 - f)
    return loop


def comb(loop, C, width=0.06, over=2.0):
    """Mantem so o que se repete a cada ciclo (bins multiplos de C), com ganho de Wiener."""
    X = np.fft.rfft(loop)
    P = np.abs(X) ** 2
    G = np.zeros(len(X))
    W = max(1, int(round(C * width)))
    for k in range(C, len(X), C):
        lo, hi = max(1, k - C // 2), min(len(X), k + C // 2)
        between = np.r_[lo:max(lo, k - W - 2), min(hi, k + W + 3):hi]
        if len(between) < 4:
            continue
        noise = np.median(P[between]) / np.log(2)  # mediana de exponencial -> media
        band = np.arange(max(1, k - W), min(len(X), k + W + 1))
        G[band] = np.clip(1 - over * noise / (P[band] + 1e-30), 0, 1)
    return np.fft.irfft(X * G, len(loop))


def norm_rms(y, rms):
    y = y - np.mean(y)
    y = y * (rms / np.sqrt(np.mean(y ** 2)))
    pk = np.max(np.abs(y))
    return y * (0.95 / pk) if pk > 0.95 else y


def offthrottle(y, r_ref):
    """Igual ao extract.py: corta agudos, realca o grave; filtra 3 copias para nao marcar a emenda."""
    sos = butter(2, 1400 + 0.08 * r_ref, "low", fs=SR, output="sos")
    big = np.concatenate([y, y, y])
    low = sosfiltfilt(sos, big)[len(y):2 * len(y)]
    return 0.85 * low + 0.15 * y


def stop_from(idle):
    """Igual ao extract.py: a lenta perde rotacao ate parar."""
    dur = 1.1; n = int(dur * SR); tt = np.arange(n) / SR
    pos = np.cumsum(np.exp(-tt / 0.32)) % len(idle)
    p0 = np.floor(pos).astype(int); fr = pos - p0
    s = idle[p0] * (1 - fr) + idle[(p0 + 1) % len(idle)] * fr
    s = sosfilt(butter(2, 2500, "low", fs=SR, output="sos"), s)
    s *= np.exp(-tt / 0.45)
    s[:int(0.01 * SR)] *= np.linspace(0, 1, int(0.01 * SR))
    s[-int(0.15 * SR):] *= np.linspace(1, 0, int(0.15 * SR))
    return s * (0.6 / np.max(np.abs(s)))


def starter(n, f0=330, f1=520, amp=0.10):
    """Igual ao extract.py: motor de arranque sintetico (mesma semente)."""
    f = np.linspace(f0, f1, n); ph = np.cumsum(f / SR) * 2 * np.pi
    s = np.sin(ph) + 0.45 * np.sin(2 * ph) + 0.2 * np.sin(4 * ph)
    rng = np.random.default_rng(7)
    nz = sosfilt(butter(2, [1500, 4000], "band", fs=SR, output="sos"), rng.standard_normal(n))
    s = s / np.max(np.abs(s)) + 0.35 * nz / np.max(np.abs(nz))
    env = np.minimum(1, np.arange(n) / (0.04 * SR))
    return amp * s * env


def loop_at(loop, rate):
    """Toca um loop com velocidade variavel (rate por amostra; 1 = tom original), dando a volta."""
    n = len(loop)
    xu = resample_poly(np.tile(loop, 3), 4, 1)[4 * n:8 * n]
    p = (np.cumsum(rate) - rate[0]) % n * 4
    p0 = np.floor(p).astype(int); w = p - p0
    return xu[p0] * (1 - w) + xu[(p0 + 1) % (4 * n)] * w


STARTER_RMS = 0.208  # nivel do arranque no Start.wav anterior (0,05-0,45 s)


def partida(idle, idle_rpm, on0, on0_rpm):
    crank_n = int(0.62 * SR)
    w = starter(crank_n)
    w[-int(0.12 * SR):] *= np.linspace(1, 0, int(0.12 * SR))
    w *= STARTER_RMS / np.sqrt(np.mean(w[int(0.05 * SR):int(0.45 * SR)] ** 2))
    tc = crank_n - int(0.12 * SR)  # a pegada entra enquanto o arranque some, como no extract.py
    n = int(2.6 * SR); t = np.arange(n) / SR
    bump = (t / 0.22) * np.exp(1 - t / 0.22)                    # 0 -> 1 em 0,22 s -> 0
    r = 1 + 0.5 * bump - 0.45 * np.exp(-t / 0.06)               # giro/lenta: 0,55 -> ~1,49 -> 1,0
    m = 0.75 * bump                                             # carga na subida: mistura o On0
    eng = (np.sqrt(1 - m) * loop_at(idle, r)
           + np.sqrt(m) * loop_at(on0, r * idle_rpm / on0_rpm) * (np.std(idle) / np.std(on0)))
    g = np.minimum(1, t / 0.04) * (1 + 0.5 * bump)
    a, b = int(1.4 * SR), n                                     # some devagar no nivel da lenta
    g[a:b] *= np.cos(np.linspace(0, np.pi / 2, b - a)) ** 2
    out = np.zeros(tc + n)
    out[:crank_n] += w
    out[tc:] += eng * g
    return out


def save(d, name, y):
    sf.write(os.path.join(d, name + ".wav"), np.clip(y, -1, 1).astype(np.float32), SR, subtype="PCM_16")


def main(src, d):
    x = mono(src)

    seg, fc = track_cycle(x, *IDLE_SEG)
    fmean = float(np.mean(fc))
    print(f"lenta: ciclo {fc.min():.3f}..{fc.max():.3f} Hz (media {fmean:.3f} = {fmean * 120:.1f} rpm)")
    C = int(IDLE_MAX_S * fmean)
    L = int(round(C * SR / fmean))
    fc_ref = C * SR / L
    flat = flatten(seg, fc, fc_ref)
    if len(flat) < L + int(0.08 * SR):  # trecho curto demais para IDLE_MAX_S: usa menos ciclos
        C = int((len(flat) - int(0.08 * SR)) * fc_ref / SR)
        L = int(round(C * SR / fmean)); fc_ref = C * SR / L
        flat = flatten(seg, fc, fc_ref)
    idle = norm_rms(comb(cut_loop(flat, C, L), C), 0.11)
    idle_rpm = fc_ref * 120
    save(d, "Idle", idle)
    print(f"Idle: {C} ciclos em {L} amostras ({L / SR:.3f} s) = {idle_rpm:.3f} rpm")

    clean = {}
    for i, name in enumerate(("On0", "On1")):
        y, _ = sf.read(os.path.join(d, name + ".wav"))
        rpm = LOOP_RPM[name]
        C = int(round(len(y) / SR * rpm / 120))
        on = norm_rms(comb(y, C), LOOP_RMS[name])
        clean[name] = on
        save(d, name, on)
        save(d, "Off%d" % i, norm_rms(offthrottle(on, rpm), LOOP_RMS[name] * 0.85))
        print(f"{name}/Off{i}: {C} ciclos em {len(y)} amostras")

    save(d, "Stop", stop_from(idle))
    start = partida(idle, idle_rpm, clean["On0"], LOOP_RPM["On0"])
    save(d, "Start", start)
    print(f"Start: {len(start) / SR:.2f} s, pico {np.max(np.abs(start)):.3f}")
    print(f"IDLE_RPM={idle_rpm:.3f}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
