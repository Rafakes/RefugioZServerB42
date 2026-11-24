import sys, os, json, numpy as np, soundfile as sf
D = sys.argv[1]; SR = 44100
meta = json.load(open(os.path.join(D, "meta.json")))
L = lambda n: sf.read(os.path.join(D, n + ".wav"))[0]
idle = (L("Idle"), meta["idle"]["rpm"])
on = [(L(m["name"]), m["rpm"]) for m in meta["on"]]
off = [(L(m["name"]), m["rpm"]) for m in meta["off"]]
chain = [idle[1]] + [r for _, r in on]

# roteiro (t, giro F1 alvo, acelerador, freio)
dt = 0.025
script = []
def seg(dur, f):
    t0 = len(script) * dt
    for k in range(int(dur / dt)):
        script.append(f(k * dt / dur))
seg(1.5, lambda u: (5040, 0, 0))                                   # lenta
gears = [(6000, 17800, 1.6), (14500, 18000, 1.4), (15200, 18100, 1.6), (15800, 18200, 2.0)]
for a, b, d in gears:
    seg(d, lambda u, a=a, b=b: (a + (b - a) * (1 - (1 - u) ** 1.7), 1, 0))
seg(1.2, lambda u: (16400, 1, 0))                                  # reta
seg(1.2, lambda u: (16400 - 7000 * u, 0, 1))                       # freada com reducoes
seg(1.8, lambda u: (9400 + 7600 * (1 - (1 - u) ** 1.6), 1, 0))     # retomada
seg(2.2, lambda u: (17000 - 10500 * u, 0, 0))                      # tira o pe (pe fora)
seg(1.6, lambda u: (6500 - 1460 * u, 0, 0))
seg(1.0, lambda u: (5040, 0, 0))
n = len(script)

def weights(r):
    w = np.zeros(len(chain))
    if r <= chain[0]: w[0] = 1; return w
    if r >= chain[-1]: w[-1] = 1; return w
    for i in range(len(chain) - 1):
        if r <= chain[i + 1]:
            u = np.log(r / chain[i]) / np.log(chain[i + 1] / chain[i]); w[i] = np.cos(u * np.pi / 2); w[i + 1] = np.sin(u * np.pi / 2); return w

N = int(n * dt * SR)
rpm = np.zeros(n); load = np.zeros(n); duck = np.zeros(n); gains = np.zeros((n, 13))
r = 5040; ld = 0; dk = 1; brake_at = -9; prev_target = 5040; events = []
for k, (target, thr, brk) in enumerate(script):
    t = k * dt
    tau = 0.110 if target < r else 0.055
    r += (target - r) * (1 - np.exp(-dt / tau))
    rising = np.clip((target - prev_target) / dt / 2500, 0, 1)
    lt = 0 if brk else max(thr, rising)
    ld += (lt - ld) * (1 - np.exp(-dt / 0.07))
    if k > 0 and script[k - 1][0] - target > 1500 and thr:     # troca para cima
        events.append(("cut", t))
    if brk and r > 12500 and t - brake_at > 2.5:
        events.append(("Brake", t)); brake_at = t
    dtar = 0.35 if t - brake_at < 1.1 else 1
    if any(e == "cut" and 0 <= t - et < 0.07 for e, et in events): dtar = min(dtar, 0.3)
    dk += (dtar - dk) * (1 - np.exp(-dt / 0.03))
    w = weights(r)
    gains[k, 0] = w[0]
    for i in range(6):
        gains[k, 1 + i] = w[i + 1] * np.sqrt(ld); gains[k, 7 + i] = w[i + 1] * np.sqrt(1 - ld)
    rpm[k] = r; load[k] = ld; duck[k] = dk; prev_target = target

ts = np.arange(N) / SR; kk = np.minimum((ts / dt).astype(int), n - 1)
R = np.interp(ts, np.arange(n) * dt, rpm); DK = np.interp(ts, np.arange(n) * dt, duck)
out = np.zeros(N)
layers = [idle] + on + off
for j, (y, ref) in enumerate(layers):
    g = np.interp(ts, np.arange(n) * dt, gains[:, j])
    if g.max() < 1e-3: continue
    pitch = np.clip(R / ref, 0.5, 2.0); pos = np.cumsum(pitch) % len(y)
    p0 = np.floor(pos).astype(int); fr = pos - p0
    out += (y[p0] * (1 - fr) + y[(p0 + 1) % len(y)] * fr) * g
out *= 0.95 * DK
brake = L("Brake")
for e, t in events:
    if e == "Brake":
        a = int(t * SR); b = min(N, a + len(brake)); out[a:b] += brake[:b - a]
blip = L("Blip")
for t in (9.75, 10.15, 10.5):  # reducoes durante a freada
    a = int(t * SR); out[a:a + len(blip)] += 0.6 * blip[:max(0, min(len(blip), N - a))]
start, stop = L("Start"), L("Stop")
pv = np.concatenate([start, out, stop])
pv *= 0.9 / np.max(np.abs(pv))
sf.write(os.path.join(D, "PREVIEW_VR01_F1.wav"), pv.astype(np.float32), SR, subtype="PCM_16")
print("preview", round(len(pv) / SR, 1), "s; eventos", [(e, round(t, 2)) for e, t in events])
