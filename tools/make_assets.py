"""Generates every texture (textures/*.png) and sound (audio/*.wav) used by the game.
Run from the repo root: python3 tools/make_assets.py"""
import numpy as np, os, wave
from PIL import Image, ImageDraw, ImageFilter
rng = np.random.default_rng(42)
os.makedirs("textures", exist_ok=True); os.makedirs("audio", exist_ok=True)
N = 512

def tnoise(n, scale, octaves=4, seed=0):
    """Tileable fractal noise in [0,1] (FFT filtered white noise, wraps at the edges)."""
    r = np.random.default_rng(seed)
    out = np.zeros((n, n))
    amp = 1.0; tot = 0
    for o in range(octaves):
        w = r.standard_normal((n, n))
        f = np.fft.fft2(w)
        fy = np.fft.fftfreq(n)[:, None]; fx = np.fft.fftfreq(n)[None, :]
        k = np.sqrt(fx ** 2 + fy ** 2)
        s = scale * (2 ** o)
        filt = np.exp(-(k * n / s) ** 2)
        v = np.real(np.fft.ifft2(f * filt))
        v = (v - v.mean()) / (v.std() + 1e-9)
        out += v * amp; tot += amp; amp *= 0.5
    out /= tot
    return np.clip(out * 0.22 + 0.5, 0, 1)

def save(a, name):
    a = np.clip(a, 0, 1)
    mode = "RGBA" if a.shape[2] == 4 else "RGB"
    Image.fromarray((a * 255).astype(np.uint8), mode).save("textures/" + name)

def col(n, c):  # n: (N,N) -> (N,N,3) scaled colour
    return n[..., None] * np.array(c)[None, None]

# ---- grass: lush lawn, blade speckle, slight warm patches
n1 = tnoise(N, 6, 5, 1); n2 = tnoise(N, 40, 3, 2); n3 = tnoise(N, 2, 2, 3)
blade = rng.random((N, N)); blade = np.array(Image.fromarray((blade * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.6))) / 255.0
base = np.array([0.22, 0.46, 0.12])
g = base[None, None] * (0.75 + 0.5 * n1[..., None]) * (0.85 + 0.3 * blade[..., None])
g += (n3[..., None] - 0.5) * np.array([0.10, 0.06, -0.02])[None, None]
g *= (0.9 + 0.2 * n2[..., None])
save(g, "grass.png")

# ---- dirt / path
d = col(0.6 + 0.4 * tnoise(N, 10, 5, 5), [0.45, 0.36, 0.25]) * (0.9 + 0.2 * rng.random((N, N, 1)))
save(d, "dirt.png")

# ---- asphalt with cracks
a = 0.16 + 0.07 * tnoise(N, 30, 4, 7) + 0.05 * rng.random((N, N))
img = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8), "L")
dr = ImageDraw.Draw(img)
for c in range(7):
    x, y = rng.uniform(0, N, 2); ang = rng.uniform(0, 6.28)
    for s in range(rng.integers(30, 90)):
        ang += rng.normal(0, 0.45)
        nx, ny = x + np.cos(ang) * 4, y + np.sin(ang) * 4
        if abs((x % N) - (nx % N)) < 20 and abs((y % N) - (ny % N)) < 20:
            dr.line([(x % N, y % N), (nx % N, ny % N)], fill=12, width=int(rng.integers(1, 3)))
        if rng.random() < 0.05:  # branch
            bx, by, ba = nx, ny, ang + rng.choice([-1, 1]) * 0.9
            for t in range(rng.integers(4, 14)):
                ba += rng.normal(0, 0.4); ex, ey = bx + np.cos(ba) * 3.5, by + np.sin(ba) * 3.5
                if abs((bx % N) - (ex % N)) < 20 and abs((by % N) - (ey % N)) < 20:
                    dr.line([(bx % N, by % N), (ex % N, ey % N)], fill=18, width=1)
                bx, by = ex, ey
        x, y = nx, ny
a = np.array(img) / 255.0
save(np.stack([a * 0.98, a, a * 1.04], -1), "asphalt.png")

# ---- concrete sidewalk slab (one slab per tile, joints at the border)
c = 0.62 + 0.08 * tnoise(N, 12, 4, 9) + 0.04 * rng.random((N, N))
c[:5, :] *= 0.55; c[:, :5] *= 0.55; c[5:8, :] *= 0.85; c[:, 5:8] *= 0.85
save(np.stack([c, c * 0.98, c * 0.94], -1), "concrete.png")

# ---- siding (white, tinted by the material): 8 lap boards
y = np.arange(N)[:, None] / N * 8.0
fr = y - np.floor(y)
s = 0.80 + 0.17 * fr  # lighter toward the bottom edge of each board
s = np.where(fr > 0.94, 0.45, s)
s = s * (0.95 + 0.05 * tnoise(N, 60, 2, 11)[:, :1].T) * np.ones((1, N))
s = s * (0.97 + 0.03 * tnoise(N, 20, 3, 12))
save(np.stack([s, s, s], -1), "siding.png")

# ---- shingles: staggered tabs
sh = np.zeros((N, N))
rows = 10; rh = N // rows; tw = N // 8
for r in range(rows):
    off = (tw // 2) * (r % 2)
    for k in range(9):
        v = 0.30 + 0.12 * rng.random()
        x0 = k * tw + off
        for xx in range(x0, x0 + tw - 3):
            sh[r * rh:(r + 1) * rh - 3, xx % N] = v
    sh[(r + 1) * rh - 3:(r + 1) * rh, :] = 0.12
yy = (np.arange(N) % rh)[:, None] / rh
sh = sh * (0.75 + 0.35 * yy) * (0.85 + 0.3 * rng.random((N, N)))
save(np.stack([sh * 1.0, sh * 0.92, sh * 0.86], -1), "shingles.png")

# ---- brick
br = np.zeros((N, N, 3)); bh = N // 16; bw = N // 4
for r in range(16):
    off = (bw // 2) * (r % 2)
    for k in range(5):
        cc = np.array([0.55, 0.20, 0.13]) * (0.8 + 0.4 * rng.random())
        x0 = k * bw + off
        for xx in range(x0 + 2, x0 + bw - 2):
            br[r * bh + 2:(r + 1) * bh - 2, xx % N] = cc
mort = np.all(br == 0, axis=2)
br[mort] = [0.62, 0.60, 0.55]
br *= (0.85 + 0.3 * tnoise(N, 40, 3, 13))[..., None]
save(br, "brick.png")

# ---- wood planks (fence / deck), vertical boards
x = np.arange(N)[None, :] / N * 5.0
fx = x - np.floor(x)
grain = tnoise(N, 60, 3, 14)
grain = np.array(Image.fromarray((grain * 255).astype(np.uint8)).resize((N, N // 16)).resize((N, N), Image.BICUBIC)) / 255.0
w = (0.55 + 0.35 * grain) * np.where((fx < 0.03) | (fx > 0.97), 0.45, 1.0)
per = np.floor(x) * np.ones((N, 1)); w *= 0.85 + 0.15 * np.sin(per * 7.3) ** 2
save(col(w, [0.56, 0.38, 0.22]), "wood.png")

# ---- bark
bk = tnoise(N, 70, 3, 15)
bk = np.array(Image.fromarray((bk * 255).astype(np.uint8)).resize((N, N // 12)).resize((N, N), Image.BICUBIC)) / 255.0
bk = 0.35 + 0.65 * bk
save(col(bk, [0.30, 0.22, 0.15]), "bark.png")

# ---- leaves: dense tileable clusters of leaf shapes with alpha holes
L = Image.new("RGBA", (N, N), (0, 0, 0, 0))
dl = ImageDraw.Draw(L)
for i in range(2600):
    x, y = rng.uniform(0, N, 2); r = rng.uniform(7, 15); ang = rng.uniform(0, 6.28)
    g0 = rng.uniform(0.6, 1.15)
    cc = (int(70 * g0), int(125 * g0), int(28 * g0), 255)
    pts = []
    for t in np.linspace(0, 6.28, 14):
        rr = r * (0.42 if (t % 3.14) < 1.57 else 0.42) * np.abs(np.sin(t)) ** 0.9
        px = np.cos(t) * r; py = np.sin(t) * r * 0.45
        pts.append((x + px * np.cos(ang) - py * np.sin(ang), y + px * np.sin(ang) + py * np.cos(ang)))
    for ox in (-N, 0, N):
        for oy in (-N, 0, N):
            dl.polygon([(p[0] + ox, p[1] + oy) for p in pts], fill=cc)
la = np.array(L).astype(np.float32) / 255.0
shade = tnoise(N, 8, 3, 16)
la[..., :3] *= (0.75 + 0.5 * shade)[..., None]
save(la, "leaves.png")

# ---- snow
sn = 0.82 + 0.12 * tnoise(N, 10, 5, 17) + 0.04 * rng.random((N, N))
save(np.stack([sn * 0.86, sn * 0.9, sn * 1.0], -1), "snow.png")

# ---- tire rubber / metal are flat colours; gold glow gradient for the portal
yy, xx = np.mgrid[0:256, 0:256] / 255.0
glow = np.exp(-((xx - .5) ** 2 + (yy - .5) ** 2) * 9)
save(np.stack([glow, glow * 0.8, glow * 0.3, glow], -1)[:, :, :4], "glow.png")

# ---- fur: dense short strands in every direction (mapped triplanar on the arms)
F = Image.new("L", (N, N), 0)
df = ImageDraw.Draw(F)
base = tnoise(N, 16, 3, 21)
for i in range(16000):
    x, y = rng.uniform(0, N, 2); ang = rng.normal(1.57, 0.5); ln = rng.uniform(5, 13)
    v = int(rng.uniform(110, 255))
    ex, ey = x + np.cos(ang) * ln, y + np.sin(ang) * ln
    for ox in (-N, 0, N):
        for oy in (-N, 0, N):
            df.line([(x + ox, y + oy), (ex + ox, ey + oy)], fill=v, width=1)
fu = np.array(F.filter(ImageFilter.GaussianBlur(0.5))) / 255.0
fu = 0.55 + 0.45 * fu * (0.8 + 0.4 * base)
save(np.stack([fu, fu, fu], -1), "fur.png")

# ---- bathroom tiles
tl = np.ones((N, N)) * 0.9
step = N // 8
for i in range(0, N, step):
    tl[i:i + 3, :] = 0.55; tl[:, i:i + 3] = 0.55
tl *= 0.96 + 0.04 * tnoise(N, 30, 2, 31)
save(np.stack([tl * 0.95, tl * 0.97, tl], -1), "tile.png")

# ---- leaf puff card: a round, ragged clump of leaves with transparent edges (tree crowns)
M = 512
LC = Image.new("RGBA", (M, M), (0, 0, 0, 0))
dl = ImageDraw.Draw(LC)
cx = cy = M / 2
ph1, ph2 = rng.uniform(0, 6.28, 2)
order = []
for i in range(2600):
    ang0 = rng.uniform(0, 6.28)
    rmax = M * (0.40 + 0.05 * np.sin(3 * ang0 + ph1) + 0.035 * np.sin(5 * ang0 + ph2))
    rr = rmax * np.sqrt(rng.uniform(0, 1))
    order.append((rr, ang0, rmax))
order.sort(key=lambda q: -q[0])      # outer leaves first, inner ones drawn on top
for rr, ang0, rmax in order:
    x, y = cx + np.cos(ang0) * rr, cy + np.sin(ang0) * rr
    r = rng.uniform(9, 20); ang = rng.uniform(0, 6.28)
    depth = 1 - rr / rmax
    g0 = rng.uniform(0.55, 1.1) * (0.75 + 0.35 * depth)
    cc = (int(min(255, 78 * g0)), int(min(255, 128 * g0)), int(min(255, 30 * g0)), 255)
    pts = []
    for t in np.linspace(0, 6.28, 12):
        px = np.cos(t) * r; py = np.sin(t) * r * 0.42
        pts.append((x + px * np.cos(ang) - py * np.sin(ang), y + px * np.sin(ang) + py * np.cos(ang)))
    dl.polygon(pts, fill=cc)
la = np.array(LC).astype(np.float32) / 255.0
yy, xx = np.mgrid[0:M, 0:M] / M
la[..., :3] *= (0.8 + 0.3 * (1 - yy))[..., None]        # lighter on top
save(la, "leafcard.png")

# ---- grass blades card (tufts on the lawns)
G2 = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
dg = ImageDraw.Draw(G2)
for i in range(70):
    x0 = rng.uniform(20, 236); h = rng.uniform(120, 250); lean = rng.uniform(-40, 40); w = rng.uniform(5, 10)
    g0 = rng.uniform(0.7, 1.15)
    col_b = (int(50 * g0), int(105 * g0), int(25 * g0), 255)
    dg.polygon([(x0 - w / 2, 256), (x0 + w / 2, 256), (x0 + lean, 256 - h)], fill=col_b)
ga = np.array(G2).astype(np.float32) / 255.0
yy = np.linspace(0, 1, 256)[:, None]
ga[..., :3] *= (0.55 + 0.6 * (1 - yy))[..., None]
save(ga, "grassblades.png")

# ---- Dreamcore grass: bright spring-green lawn, soft mottled patches (dreamy, slightly washed out)
dg_a = tnoise(N, 5, 4, 81); dg_b = tnoise(N, 22, 3, 82); dg_c = rng.random((N, N))
dg_c = np.array(Image.fromarray((dg_c * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8))) / 255.0
dg = np.array([0.42, 0.74, 0.16])[None, None] * (0.78 + 0.42 * dg_a[..., None]) * (0.9 + 0.2 * dg_c[..., None])
dg += (dg_b[..., None] - 0.5) * np.array([0.16, 0.12, -0.02])[None, None]
save(dg, "dreamgrass.png")

# ---- Dreamcore sky: an equirectangular panorama, saturated blue with puffy cumulus around you
SW, SH = 2048, 1024
def rnoise(h, w, sx, sy, octaves, seed):
    r = np.random.default_rng(seed); out = np.zeros((h, w)); amp = 1.0; tot = 0
    fy = np.fft.fftfreq(h)[:, None] * h; fx = np.fft.fftfreq(w)[None, :] * w
    for o in range(octaves):
        f = np.fft.fft2(r.standard_normal((h, w)))
        k = np.sqrt((fx / (sx * 2 ** o)) ** 2 + (fy / (sy * 2 ** o)) ** 2)
        v = np.real(np.fft.ifft2(f * np.exp(-k ** 2)))
        out += (v - v.mean()) / (v.std() + 1e-9) * amp; tot += amp; amp *= 0.5
    return out / tot
el = (0.5 - (np.arange(SH) + 0.5) / SH)[:, None] * 180.0          # elevation in degrees per row
sky_top = np.array([0.10, 0.45, 0.92]); sky_hor = np.array([0.55, 0.82, 1.0])
tt = np.clip(el / 60.0, 0, 1) ** 0.7
skyp = sky_hor[None, None] * (1 - tt[..., None]) + sky_top[None, None] * tt[..., None]
skyp = np.repeat(skyp, SW, axis=1)
# cumulus: clusters of soft round puffs with flat bellies, lit from above
dens = np.zeros((SH, SW)); shade = np.zeros((SH, SW))
cr = np.random.default_rng(83)
deg = SH / 180.0                                  # pixels per degree
for k in range(46):
    e = cr.uniform(3.0, 34.0) if k < 38 else cr.uniform(36.0, 60.0)
    lon = cr.uniform(0, SW)
    size = (cr.uniform(3.0, 7.5) * (0.55 + e / 40.0)) * deg       # nearer the horizon = further away = smaller
    width = size * cr.uniform(1.6, 3.4)
    base_y = SH * 0.5 - e * deg
    for q in range(int(cr.integers(9, 18))):
        u = cr.uniform(-1, 1)
        px = lon + u * width
        pr = size * cr.uniform(0.45, 1.0) * (1.0 - 0.45 * abs(u))
        py = base_y - pr * cr.uniform(0.25, 1.1) * (1.0 - 0.5 * abs(u))
        x0 = int(px - pr * 1.6); x1 = int(px + pr * 1.6) + 1
        y0 = max(int(py - pr * 1.6), 0); y1 = min(int(py + pr * 1.6) + 1, SH)
        if y1 <= y0: continue
        ys = np.arange(y0, y1)[:, None]; xs = np.arange(x0, x1)[None, :]
        d = np.sqrt((xs - px) ** 2 + (ys - py) ** 2) / pr
        a = np.clip(1.2 - d, 0, 1) ** 0.8
        a = a * np.clip((base_y + pr * 0.08 - ys) / (pr * 0.18), 0, 1)       # flat bottom
        hl = np.clip(0.5 - (ys - py) / (pr * 2.0), 0, 1)                    # lighter toward each puff's top
        xi = np.mod(np.arange(x0, x1), SW)
        cur = dens[y0:y1][:, xi]
        newd = np.maximum(cur, a)
        sh_old = shade[y0:y1][:, xi]
        shade[np.ix_(np.arange(y0, y1), xi)] = np.where(a > cur, hl, sh_old)
        dens[np.ix_(np.arange(y0, y1), xi)] = newd
dens = np.array(Image.fromarray((np.clip(dens, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.0))) / 255.0
shade = np.array(Image.fromarray((np.clip(shade, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.0))) / 255.0
lit = 0.8 + 0.2 * shade
belly = np.array([0.78, 0.84, 0.95])
cloud_col = belly[None, None] * (1 - shade[..., None]) + np.array([1.0, 1.0, 1.0])[None, None] * shade[..., None]
cloud_col *= lit[..., None] * 1.05
dens = np.clip(dens * 1.3, 0, 1)
skyp = skyp * (1 - dens[..., None]) + cloud_col * dens[..., None]
below = el < 0
skyp[below[:, 0]] = sky_hor * 0.95
save(skyp, "dreamsky.png")

# ---- weathered grey boards (Dreamcore shed and fence), vertical planks
wb = np.zeros((N, N)); pw = N // 6
for i in range(6):
    tone_b = 0.62 + 0.12 * rng.random()
    wb[:, i * pw:(i + 1) * pw] = tone_b
    wb[:, i * pw:i * pw + 3] = 0.3
grain = tnoise(N, 4, 3, 84); grain = np.repeat(grain[:, :1], N, 1) * 0.3 + tnoise(N, 30, 3, 85) * 0.7
wb = wb * (0.8 + 0.4 * grain)
save(np.stack([wb * 0.95, wb * 0.97, wb * 1.0], -1), "boards.png")

# =========================================================== audio
SR = 22050
def wav(name, x):
    x = np.clip(x, -1, 1)
    with wave.open("audio/" + name, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype(np.int16).tobytes())

def lowpass(x, a):
    y = np.zeros_like(x); acc = 0.0
    for i in range(len(x)):
        acc += (x[i] - acc) * a; y[i] = acc
    return y

def lp_fast(x, a):  # vectorised one-pole via scipy if present
    try:
        from scipy.signal import lfilter
        return lfilter([a], [1, a - 1], x)
    except Exception:
        return lowpass(x, a)

def loopify(x, fade):
    n = int(fade * SR); y = x[:-n].copy()
    y[:n] = y[:n] * np.linspace(0, 1, n) + x[-n:] * np.linspace(1, 0, n)
    return y

# Birds + soft breeze (30 s loop)
T = 32.0; n = int(T * SR); t = np.arange(n) / SR
breeze = lp_fast(rng.standard_normal(n), 0.02) * 0.9
breeze *= 0.55 + 0.45 * np.sin(t * 0.37) * np.sin(t * 0.11 + 1)
x = breeze * 0.5
for b in range(70):
    t0 = rng.uniform(0, T - 1.5); kind = rng.integers(0, 3)
    f0 = rng.uniform(2600, 4600); notes = rng.integers(2, 7); amp = rng.uniform(0.08, 0.22)
    for k in range(notes):
        dur = rng.uniform(0.05, 0.14); s0 = int((t0 + k * dur * 1.3) * SR); m = int(dur * SR)
        if s0 + m >= n: break
        tt = np.arange(m) / SR
        if kind == 0: f = f0 + 900 * np.sin(np.pi * tt / dur)
        elif kind == 1: f = f0 * (1.3 - 0.5 * tt / dur)
        else: f = f0 * (0.8 + 0.4 * tt / dur) + 200 * np.sin(tt * 90)
        ph = 2 * np.pi * np.cumsum(f) / SR
        env = np.sin(np.pi * tt / dur) ** 2
        x[s0:s0 + m] += np.sin(ph) * env * amp
wav("ambience.wav", loopify(x * 0.8, 1.5))

# Sprinkler: hiss with a rhythmic tick
n = int(8.0 * SR); t = np.arange(n) / SR
hiss = rng.standard_normal(n); hiss = hiss - lp_fast(hiss, 0.25)
tick = np.zeros(n)
for k in range(int(8.0 / 0.11)):
    s0 = int(k * 0.11 * SR); m = 250
    tick[s0:s0 + m] += rng.standard_normal(m) * np.exp(-np.arange(m) / 40.0) * 0.5
x = hiss * 0.25 * (0.8 + 0.2 * np.sin(t * 2 * np.pi * 0.5)) + tick * 0.4
wav("sprinkler.wav", loopify(x, 0.5))

# Creek
n = int(10.0 * SR); t = np.arange(n) / SR
w = rng.standard_normal(n); w = lp_fast(w, 0.3) - lp_fast(w, 0.02)
bub = np.zeros(n)
for k in range(260):
    s0 = rng.integers(0, n - 2000); m = rng.integers(300, 1500); f = rng.uniform(300, 1100)
    tt = np.arange(m) / SR
    bub[s0:s0 + m] += np.sin(2 * np.pi * (f + 1500 * tt) * tt) * np.exp(-tt * 30) * rng.uniform(0.05, 0.2)
wav("creek.wav", loopify(w * 0.5 + bub, 0.6))

# Hand tap: soft thud
m = int(0.18 * SR); tt = np.arange(m) / SR
x = np.sin(2 * np.pi * (120 - 200 * tt) * tt) * np.exp(-tt * 35) + rng.standard_normal(m) * np.exp(-tt * 120) * 0.25
wav("tap.wav", x * 0.9)

# Portal: warm hum loop and a bright whoosh
n = int(6.0 * SR); t = np.arange(n) / SR
x = (np.sin(2 * np.pi * 110 * t) * 0.3 + np.sin(2 * np.pi * 165 * t) * 0.2 + np.sin(2 * np.pi * 220.5 * t) * 0.15) * (0.7 + 0.3 * np.sin(t * 2 * np.pi * 0.5))
x += (lp_fast(rng.standard_normal(n), 0.05)) * 0.3
wav("portal_hum.wav", loopify(x * 0.7, 0.5))
m = int(2.5 * SR); tt = np.arange(m) / SR
nz = rng.standard_normal(m)
sweep = lp_fast(nz, 0.02) * 0 + np.zeros(m)
acc = 0.0; out = np.zeros(m)
for i in range(m):
    a = 0.02 + 0.5 * (i / m) ** 2
    acc += (nz[i] - acc) * a; out[i] = acc
env = np.sin(np.pi * np.minimum(tt / 2.5, 1)) ** 1.5
chime = sum(np.sin(2 * np.pi * f * tt) * np.exp(-(tt - 1.6).clip(0) * 2) * (tt > 1.6) * 0.15 for f in (523.25, 659.25, 783.99, 1046.5))
wav("whoosh.wav", out * env * 1.2 + chime)

# ---- the dark forest
n = int(20.0 * SR); t = np.arange(n) / SR
drone = sum(np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) * a for f, a in ((41.2, .5), (55.0, .3), (61.7, .25), (82.4, .12)))
drone *= 0.6 + 0.4 * np.sin(2 * np.pi * t / 10.0)
rumble = lp_fast(rng.standard_normal(n), 0.004) * 6
wav("forest_drone.wav", loopify(np.tanh((drone * 0.5 + rumble * 0.6)) * 0.7, 2.0))
w = rng.standard_normal(n); howl = np.zeros(n); acc = 0.0
cut = 0.01 + 0.03 * (0.5 + 0.5 * np.sin(2 * np.pi * t / 7.0) * np.sin(2 * np.pi * t / 3.1))
for i in range(n):
    acc += (w[i] - acc) * cut[i]; howl[i] = acc
howl = howl / (np.abs(howl).max() + 1e-9) * (0.5 + 0.5 * np.sin(2 * np.pi * t / 9.0) ** 2)
wav("wind_howl.wav", loopify(howl * 0.8, 2.0))
m = int(0.35 * SR); tt = np.arange(m) / SR
x = np.zeros(m)
for k in range(3):
    s0 = int(rng.uniform(0, 0.08) * SR); mm = int(0.03 * SR)
    x[s0:s0 + mm] += rng.standard_normal(mm) * np.exp(-np.arange(mm) / 90.0)
x = x - lp_fast(x, 0.2)
wav("snap.wav", x / (np.abs(x).max() + 1e-9) * 0.9)
m = int(3.5 * SR); tt = np.arange(m) / SR
f = 380 + 140 * np.sin(np.pi * tt / 3.5) - 90 * tt
ph = 2 * np.pi * np.cumsum(f + 6 * np.sin(2 * np.pi * 5 * tt)) / SR
x = (np.sin(ph) + 0.4 * np.sin(2 * ph) + 0.15 * np.sin(3.01 * ph)) * np.sin(np.pi * tt / 3.5) ** 1.5
wav("howl.wav", x * 0.45)
m = int(2.2 * SR); tt = np.arange(m) / SR
br = lp_fast(rng.standard_normal(m), 0.15) - lp_fast(rng.standard_normal(m), 0.01)
env = (np.sin(np.pi * np.clip(tt / 1.0, 0, 1)) ** 2) * (tt < 1.0) + (np.sin(np.pi * np.clip((tt - 1.1) / 1.0, 0, 1)) ** 2) * (tt >= 1.1) * 0.8
wav("breath.wav", br * env * 1.6)
m = int(1.8 * SR); tt = np.arange(m) / SR
fr = 90 + 50 * np.sin(np.pi * tt / 1.8)
ph = 2 * np.pi * np.cumsum(fr) / SR
saw = (ph / (2 * np.pi)) % 1.0 * 2 - 1
grit = (rng.random(m) < 0.02).astype(float) * rng.standard_normal(m)
wav("creak.wav", (saw * 0.35 + lp_fast(grit, 0.3) * 2) * np.sin(np.pi * tt / 1.8) * 0.8)
m = int(1.2 * SR); tt = np.arange(m) / SR
step_snd = np.zeros(m)
for k in range(2):
    s0 = int(k * 0.55 * SR); mm = int(0.25 * SR); q = np.arange(mm) / SR
    step_snd[s0:s0 + mm] += (lp_fast(rng.standard_normal(mm), 0.08) * 3 + np.sin(2 * np.pi * 70 * q)) * np.exp(-q * 18)
wav("steps.wav", step_snd / (np.abs(step_snd).max() + 1e-9) * 0.9)

# ---- a big old light switch: a sharp snap, a hollow thunk and the hum of the mains dying away
n = int(SR * 0.5); t = np.arange(n) / SR
rs = np.random.default_rng(77)
snap = rs.standard_normal(n) * np.exp(-t * 900.0) * 0.9
thunk = np.sin(2 * np.pi * 95 * t) * np.exp(-t * 22.0) * 0.8 + np.sin(2 * np.pi * 210 * t) * np.exp(-t * 40.0) * 0.4
hum = np.sin(2 * np.pi * 50 * t) * np.exp(-t * 7.0) * 0.25 * (t > 0.01)
wav("switch.wav", np.tanh((snap + thunk + hum) * 1.2) * 0.9)

# ---- the Weaver's breath (original): a long wet rasping draw that climbs and strains, then a low
# clicking rattle in its throat; loops every ~7.5 s
rs = np.random.default_rng(91)
draw_n = int(SR * 6.4); rat_n = int(SR * 1.1)
t = np.arange(draw_n) / SR
noise = rs.standard_normal(draw_n)
F = np.fft.rfft(noise); fr = np.fft.rfftfreq(draw_n, 1 / SR)
def band(c, w):
    return np.fft.irfft(F * np.exp(-((fr - c) / w) ** 2), draw_n)
bands = [band(c, 90.0 + c * 0.12) for c in (420, 600, 780, 960, 1120)]
pos = (t / t[-1]) * (len(bands) - 1)           # the rasp climbs through the bands
draw = np.zeros(draw_n)
for k, b in enumerate(bands):
    draw += b / (np.abs(b).max() + 1e-9) * np.clip(1.0 - np.abs(pos - k), 0, 1)
f0 = 105 + 55 * (t / t[-1]) + 6 * np.sin(2 * np.pi * 0.7 * t) + 3 * rs.standard_normal(draw_n).cumsum() / np.sqrt(draw_n) * 20
ph = 2 * np.pi * np.cumsum(f0) / SR
voice = sum(np.sin(ph * h) / h for h in range(1, 9)) * 0.35
flutter = 0.6 + 0.4 * np.abs(np.sin(2 * np.pi * (38 + 8 * np.sin(t * 1.3)) * t))
env = np.clip(t / 0.5, 0, 1) * (0.55 + 0.45 * (t / t[-1])) * np.clip((t[-1] - t) / 0.25, 0, 1)
hiss = band(2600, 1300) + band(4800, 1600) * 0.8 + band(7000, 1500) * 0.4
hiss = hiss / (np.abs(hiss).max() + 1e-9)
draw = (draw * 0.9 + voice + hiss * 1.3 * (0.6 + 0.4 * (t / t[-1]))) * flutter * env
tr = np.arange(rat_n) / SR
clicks = np.zeros(rat_n)
period = int(SR / 46.0)
for k in range(0, rat_n - 200, period):
    clicks[k:k + 200] += np.exp(-np.arange(200) / 30.0) * (0.7 + 0.3 * rs.random())
rattle = np.convolve(clicks, np.sin(2 * np.pi * 140 * np.arange(300) / SR) * np.exp(-np.arange(300) / 60.0), "same")
rattle *= np.clip(tr / 0.08, 0, 1) * np.clip((tr[-1] - tr) / 0.2, 0, 1) * 0.8
full = np.concatenate([draw, rattle])
full = np.tanh(full / (np.abs(full).max() + 1e-9) * 2.2) * 0.85
wav("weaver_voice.wav", loopify(full, 0.15))

print("assets ok")
