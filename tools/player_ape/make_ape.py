"""Grey Ape v6: smooth-union (metaball style) body, so every limb/finger is one connected skin,
plus skinned fur tufts. Writes data/*.bin + data/bones.json for the Godot exporter."""
import numpy as np, json, sys, time, os
GAME = os.environ.get('GAME') == '1'          # in-game first-person variant: no head (the camera is the head)
DD = os.environ.get('DATADIR', '/home/claude/ape/data')
os.makedirs(DD, exist_ok=True)
from skimage import measure
rng = np.random.default_rng(7)
VOX = float(sys.argv[1]) if len(sys.argv) > 1 else 0.01
V = lambda *a: np.array(a, dtype=np.float32)
def nrm(v): return v / np.linalg.norm(v)

# ------------------------------------------------------------------ skeleton
bones = []
def bone(n, p, h, t, up=(0, 0, 1)):
    bones.append(dict(name=n, parent=p, head=list(map(float, h)), tail=list(map(float, t)), up=list(up)))
bone("root", "", V(0, -.40, 0), V(0, -.25, 0))
bone("spine", "root", V(0, -.25, 0), V(0, .02, 0))
bone("chest", "spine", V(0, .02, 0), V(0, .26, .02))
bone("neck", "chest", V(0, .26, .02), V(0, .33, .05))
bone("head", "neck", V(0, .33, .05), V(0, .62, .08))
HAND = {}
for sx, s in ((-1, "L"), (1, "R")):
    d = nrm(V(.55 * sx, -.80, .22))
    sh = V(.14 * sx, .19, 0); sj = V(.31 * sx, .15, 0)
    el = sj + d * .34; wr = el + d * .36
    up = V(0, 0, 1)
    bone("shoulder_" + s, "chest", sh, sj); bone("upper_arm_" + s, "shoulder_" + s, sj, el)
    bone("forearm_" + s, "upper_arm_" + s, el, wr)
    pe = wr + d * .13
    bone("hand_" + s, "forearm_" + s, wr, pe)
    Zd = nrm(up - d * up.dot(d)); Xd = np.cross(d, Zd)
    I = Xd if Xd.dot(V(-sx, 0, 0)) > 0 else -Xd          # points to the body side (thumb side)
    HAND[s] = dict(d=d, Z=Zd, I=I, wr=wr, pe=pe, sj=sj, el=el, sh=sh)
    fl = (.07, .055, .046)
    for f, off in (("index", .054), ("middle", -.054)):
        base = wr + d * .12 + I * off
        p = base; par = "hand_" + s
        for k, L in enumerate(fl):
            bone("%s_%d_%s" % (f, k + 1, s), par, p, p + d * L)
            par = "%s_%d_%s" % (f, k + 1, s); p = p + d * L
        HAND[s][f] = (base, p)
    td = nrm(d * .75 + I * .55 + Zd * .2)
    tb = wr + d * .035 + I * .07
    bone("thumb_1_" + s, "hand_" + s, tb, tb + td * .08)
    bone("thumb_2_" + s, "thumb_1_" + s, tb + td * .08, tb + td * .15)
    HAND[s]["thumb"] = (tb, tb + td * .15)
BI = {b["name"]: i for i, b in enumerate(bones)}

# ------------------------------------------------------------------ SDF helpers
def ell(P, c, r):
    r = np.array(r, np.float32); q = (P - c) / r
    k0 = np.linalg.norm(q, axis=-1); k1 = np.maximum(np.linalg.norm(q / r, axis=-1), 1e-6)
    return k0 * (k0 - 1) / k1
def ell_b(P, c, r, B):
    return ell(((P - c) @ B) + c * 0, (0, 0, 0), r)
def cap(P, a, b, ra, rb):
    ba = b - a; pa = P - a
    t = np.clip((pa @ ba) / ba.dot(ba), 0, 1)
    return np.linalg.norm(pa - t[..., None] * ba, axis=-1) - (ra + (rb - ra) * t)
def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k * .25

def arm_sdf(P, s):
    H = HAND[s]; d, Z, I = H["d"], H["Z"], H["I"]
    B = np.stack([np.cross(Z, d) if False else I, d, Z], axis=1).astype(np.float32)   # local axes as columns
    a = smin(cap(P, H["sh"], H["sj"], .10, .105), cap(P, H["sj"], H["el"], .105, .085), .04)
    a = smin(a, cap(P, H["el"], H["wr"], .085, .068), .04)
    palm_c = H["wr"] + d * .075
    palm = ell(((P - palm_c) @ B), (0, 0, 0), (.088, .082, .048))
    a = smin(a, palm, .035)
    fing = None
    for f in ("index", "middle"):
        b0, b1 = H[f]
        c = cap(P, b0 - d * .04, b1, .041, .033)
        fing = c if fing is None else np.minimum(fing, c)
    t0, t1 = H["thumb"]
    thumb = cap(P, t0 - (t1 - t0) * .25, t1, .047, .037)
    a = smin(a, fing, .03)
    a = smin(a, thumb, .035)
    return a

def body_sdf(P):
    d = ell(P, V(0, .04, 0), (.27, .31, .22))
    d = smin(d, ell(P, V(0, -.18, 0), (.23, .23, .20)), .10)
    d = smin(d, ell(P, V(0, .22, -.07), (.22, .12, .15)), .07)
    d = smin(d, cap(P, V(0, .26, 0), V(0, .40, .06), .13, .12), .08)
    if not GAME:
        d = smin(d, ell(P, V(0, .54, 0), (.23, .245, .23)), .06)
        d = smin(d, ell(P, V(0, .62, -.02), (.15, .14, .15)), .06)
        for sx in (-1, 1):
            d = smin(d, ell(P, V(.215 * sx, .50, 0), (.04, .06, .035)), .02)
        d = smin(d, ell(P, V(0, .47, .205), (.17, .17, .045)), .02)
    for s in ("L", "R"):
        d = smin(d, arm_sdf(P, s), .05)
    return d

def grad(P, e=.003):
    g = np.stack([body_sdf(P + V(*(e if i == j else 0 for j in range(3)))) - body_sdf(P - V(*(e if i == j else 0 for j in range(3)))) for i in range(3)], -1)
    return g / np.maximum(np.linalg.norm(g, axis=-1, keepdims=True), 1e-9)

# ------------------------------------------------------------------ mesh it
lo = V(-1.15, -1.0, -.34); hi = V(1.15, .82, .44)
n = np.ceil((hi - lo) / VOX).astype(int) + 1
t0 = time.time()
xs = [lo[i] + np.arange(n[i], dtype=np.float32) * VOX for i in range(3)]
vol = np.empty(n, np.float32)
for ix in range(n[0]):            # slab by slab keeps memory small
    Y, Zc = np.meshgrid(xs[1], xs[2], indexing="ij")
    P = np.stack([np.full_like(Y, xs[0][ix]), Y, Zc], -1)
    vol[ix] = body_sdf(P)
print("sdf", time.time() - t0, vol.shape)
verts, faces, _, _ = measure.marching_cubes(vol, 0.0, spacing=(VOX, VOX, VOX))
verts = (verts + lo).astype(np.float32)
# light Taubin smoothing to hide any grid stair-stepping
import scipy.sparse as sp
E = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]); E = np.concatenate([E, E[:, ::-1]])
A = sp.coo_matrix((np.ones(len(E)), (E[:, 0], E[:, 1])), shape=(len(verts),) * 2).tocsr(); A.data[:] = 1
deg = np.asarray(A.sum(1)).ravel()[:, None]
for it in range(3):
    verts = verts + .5 * ((A @ verts) / deg - verts)
    verts = verts - .53 * ((A @ verts) / deg - verts)
# project back onto the true surface (one Newton step) so smoothing never shrinks the shape
for _ in range(2):
    dv = body_sdf(verts); verts = verts - dv[:, None] * grad(verts)
nrms = grad(verts)
# orientation for Godot: cross(b-a,c-a) must point inward
tri = verts[faces]; cr = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
if (cr * nrms[faces].mean(1)).sum() > 0: faces = faces[:, ::-1]
print("body verts", len(verts), "tris", len(faces))

# ------------------------------------------------------------------ colours
DARK = V(.150, .140, .175); GREY = V(.58, .57, .63)
def grey_mask(P):
    m = np.zeros(len(P), np.float32); face = np.zeros(len(P), np.float32)
    for c, r, isface in (((0, -.01, .17), (.20, .25, .12), 0), ((0, -.19, .15), (.16, .14, .10), 0),
                         ((0, .47, .205), (.182, .182, .057), 1)):
        if GAME and isface: continue
        mm = np.clip(.5 - ell(P, V(*c), r) / .012, 0, 1)
        m = np.maximum(m, mm)
        if isface: face = np.maximum(face, mm)
    return m, face
def noise(P):
    return .5 + .5 * np.sin(P[:, 0] * 47 + 1.3) * np.sin(P[:, 1] * 53 + .4) * np.sin(P[:, 2] * 41 + 2.1)
def colour(P):
    g, face = grey_mask(P)
    c = DARK[None] * (1 - g[:, None]) + GREY[None] * g[:, None]
    c = c * (0.93 + 0.14 * noise(P))[:, None]
    return c.astype(np.float32), face

# ------------------------------------------------------------------ skin weights
Hh = np.array([b["head"] for b in bones], np.float32); Tt = np.array([b["tail"] for b in bones], np.float32)
BR = {"root": .2, "spine": .23, "chest": .27, "neck": .12, "head": .24}
rad = np.array([BR.get(b["name"], .1 if b["name"].startswith("shoulder") else .095 if b["name"].startswith("upper") else .078 if b["name"].startswith("fore") else .075 if b["name"].startswith("hand") else .04) for b in bones], np.float32)
SB = np.array([.016 if b["name"].split("_")[0] in ("index", "middle", "thumb") else .035 for b in bones], np.float32)
Adj = np.zeros((len(bones), len(bones)), bool)
for i, b in enumerate(bones):
    Adj[i, i] = True
    if b["parent"]: Adj[i, BI[b["parent"]]] = Adj[BI[b["parent"]], i] = True
def skin(P):
    ba = Tt - Hh; pa = P[:, None, :] - Hh[None]
    t = np.clip((pa * ba[None]).sum(-1) / (ba * ba).sum(-1)[None], 0, 1)
    dd = np.linalg.norm(pa - ba[None] * t[..., None], axis=-1) - rad[None]
    b0 = dd.argmin(1); dmin = dd[np.arange(len(P)), b0]
    w = np.exp(-(dd - dmin[:, None]) / SB[b0][:, None]) * Adj[b0]
    top = np.argsort(-w, 1)[:, :4]
    ww = np.take_along_axis(w, top, 1); ww[ww < .03] = 0
    ww = ww / ww.sum(1, keepdims=True)
    return top.astype(np.int32), ww.astype(np.float32), b0
bi, bw, b0 = skin(verts)
col, face = colour(verts)

# ------------------------------------------------------------------ fur tufts
a_, b_, c_ = verts[faces[:, 0]], verts[faces[:, 1]], verts[faces[:, 2]]
area = .5 * np.linalg.norm(np.cross(b_ - a_, c_ - a_), axis=1)
NT = int(sys.argv[2]) if len(sys.argv) > 2 else 4200
pick = rng.choice(len(faces), NT * 2, p=area / area.sum())
u = rng.random((len(pick), 1)).astype(np.float32); v = rng.random((len(pick), 1)).astype(np.float32)
fl = u + v > 1; u[fl] = 1 - u[fl]; v[fl] = 1 - v[fl]
TP = a_[pick] + u * (b_[pick] - a_[pick]) + v * (c_[pick] - a_[pick])
Tn = grad(TP)
tbi, tbw, tb0 = skin(TP)
_, tface = colour(TP)
bname = np.array([b["name"] for b in bones])[tb0]
keep = tface < .35
isfing = np.array([n.split("_")[0] in ("index", "middle", "thumb") for n in bname])
keep &= ~(isfing & (rng.random(len(TP)) > .45))
# no fur on the palms' ends / fingertips
tipbone = np.array([n.endswith(("_3_L", "_3_R", "thumb_2_L", "thumb_2_R")) for n in bname])
keep &= ~(tipbone & (rng.random(len(TP)) > .15))
idx = np.where(keep)[0][:NT]
TP, Tn, tbi, tbw, tb0, bname, isfing = TP[idx], Tn[idx], tbi[idx], tbw[idx], tb0[idx], bname[idx], isfing[idx]
print("tufts", len(TP))
# flow direction of the hair
flow = np.zeros_like(TP); flow[:] = V(0, -1, -.15)
for i, b in enumerate(bones):
    if b["name"].split("_")[0] in ("shoulder", "upper", "forearm", "hand", "index", "middle", "thumb"):
        m = tb0 == i; flow[m] = nrm(Tt[i] - Hh[i])
m = bname == "head"; flow[m] = V(0, -.55, -.85)
dirs = nrm_ = None
dirs = Tn * .42 + flow * .58 + (rng.random(TP.shape).astype(np.float32) - .5) * .30
dirs /= np.linalg.norm(dirs, axis=1, keepdims=True)
bad = (dirs * Tn).sum(1) < .25
dirs[bad] = dirs[bad] + Tn[bad] * .6; dirs /= np.linalg.norm(dirs, axis=1, keepdims=True)
L = (.038 + .026 * rng.random(len(TP))).astype(np.float32)
L[np.isin(bname, ["forearm_L", "forearm_R", "upper_arm_L", "upper_arm_R"])] *= 1.25
crown = (TP[:, 1] > .60) & (TP[:, 2] < .12); L[crown] *= 1.5
L[isfing] = .020 + .008 * rng.random(isfing.sum())
R = np.where(isfing, .0055, .0085).astype(np.float32) * (.85 + .3 * rng.random(len(TP))).astype(np.float32)
tcol, _ = colour(TP)
lightc = V(.45, .43, .50)
tv, tn, tc, tbI, tbW, tf = [], [], [], [], [], []
ref = np.where(np.abs(dirs[:, [2]]) < .9, V(0, 0, 1)[None], V(1, 0, 0)[None])
uu = np.cross(dirs, ref); uu /= np.linalg.norm(uu, axis=1, keepdims=True); ww_ = np.cross(dirs, uu)
ang = np.array([0, 2.0944, 4.1888], np.float32) + rng.random((len(TP), 1)).astype(np.float32) * 6.28
nT = len(TP)
rings = []
for ri, (f, rr, bend) in enumerate(((0.0, 1.0, 0.0), (0.5, .62, .07), (1.0, 0.0, .26))):
    cen = TP - Tn * .004 + dirs * (L * f)[:, None] + flow * (L * bend)[:, None] * 0 + (flow - dirs * (flow * dirs).sum(1, keepdims=True)) * (L * bend)[:, None]
    if ri < 2:
        for k in range(3):
            rad_vec = uu * np.cos(ang[:, k])[:, None] + ww_ * np.sin(ang[:, k])[:, None]
            rings.append((cen + rad_vec * (R * rr)[:, None], rad_vec))
    else:
        rings.append((cen, dirs))
P7 = np.stack([r[0] for r in rings], 1)                  # nT,7,3
N7 = np.stack([r[1] for r in rings], 1)
N7[:, :6] = N7[:, :6] * .3 + Tn[:, None] * .7
N7 /= np.linalg.norm(N7, axis=2, keepdims=True)
shade = np.array([.78, .78, .78, 1.0, 1.0, 1.0, 1.0], np.float32)
tipmix = np.array([0, 0, 0, .12, .12, .12, .38], np.float32)
var = (.88 + .24 * rng.random((nT, 1))).astype(np.float32)
C7 = np.zeros((nT, 7, 4), np.float32)
for j in range(7):
    cc = tcol * var * shade[j]
    C7[:, j, :3] = cc * (1 - tipmix[j]) + lightc[None] * tipmix[j]
    C7[:, j, 3] = 1
tris = []
for j in range(3):
    j2 = (j + 1) % 3
    tris += [(j, 3 + j, j2), (j2, 3 + j, 3 + j2), (3 + j, 6, 3 + j2)]
tris = np.array(tris, np.int32)
Ti = (np.arange(nT, dtype=np.int32)[:, None, None] * 7 + tris[None]).reshape(-1, 3)
# winding: make cross point inward like the body
Pf = P7.reshape(-1, 3)
tr = Pf[Ti]; cr = np.cross(tr[:, 1] - tr[:, 0], tr[:, 2] - tr[:, 0])
cen_t = np.repeat(TP, 9, axis=0)
outward = tr.mean(1) - cen_t + np.repeat(Tn, 9, axis=0) * .01
sign = np.sign(((cr * (tr.mean(1) - np.repeat(TP, 9, axis=0) - np.repeat(dirs * (L[:, None] * .5), 9, axis=0) * 0)).sum(1)))
# per-triangle: radial outwards from the tuft axis is what matters
axis_pt = np.repeat(TP, 9, axis=0) + np.repeat(dirs, 9, axis=0) * ((tr.mean(1) - np.repeat(TP, 9, axis=0)) * np.repeat(dirs, 9, axis=0)).sum(1, keepdims=True)
rad_out = tr.mean(1) - axis_pt
flip = ((cr * rad_out).sum(1) > 0)
Ti[flip] = Ti[flip][:, ::-1]
TbI = np.repeat(tbi, 7, axis=0); TbW = np.repeat(tbw, 7, axis=0)

# ------------------------------------------------------------------ merge + decals
off = len(verts)
AP = np.concatenate([verts, Pf]); AN = np.concatenate([nrms, N7.reshape(-1, 3)])
AC = np.concatenate([np.concatenate([col, np.ones((len(col), 1), np.float32)], 1), C7.reshape(-1, 4)])
AB = np.concatenate([bi, TbI]); AW = np.concatenate([bw, TbW])
AF = np.concatenate([faces, Ti + off]).astype(np.int32)

def surf_z(x, y):
    z = np.full_like(x, .5)
    for _ in range(40):
        P = np.stack([x, y, z], -1); d = body_sdf(P); z = z - d * .8
    return z
def decal(cx, cy, rx, ry, ang_):
    segs = 22; rings_ = 3
    pts = [(cx, cy)]; tri = []
    ca, sa = np.cos(ang_), np.sin(ang_)
    for r in range(1, rings_ + 1):
        for j in range(segs):
            a = 2 * np.pi * j / segs; px, py = np.cos(a) * rx * r / rings_, np.sin(a) * ry * r / rings_
            pts.append((cx + px * ca - py * sa, cy + px * sa + py * ca))
    for j in range(segs):
        tri.append((0, 1 + j, 1 + (j + 1) % segs))
    for r in range(1, rings_):
        for j in range(segs):
            a0 = 1 + (r - 1) * segs + j; a1 = 1 + (r - 1) * segs + (j + 1) % segs
            b0_ = 1 + r * segs + j; b1 = 1 + r * segs + (j + 1) % segs
            tri += [(a0, b0_, a1), (a1, b0_, b1)]
    p = np.array(pts, np.float32); z = surf_z(p[:, 0].copy(), p[:, 1].copy()) + .0012
    return np.concatenate([p, z[:, None]], 1), np.array(tri, np.int32)
def strip(pts, widths):
    pts = np.array(pts, np.float32); n_ = len(pts)
    tg = np.gradient(pts, axis=0); tg /= np.linalg.norm(tg, axis=1, keepdims=True)
    nr = np.stack([-tg[:, 1], tg[:, 0]], 1)
    A_ = pts + nr * np.array(widths)[:, None]; B_ = pts - nr * np.array(widths)[:, None]
    p = np.concatenate([A_, B_]); tri = []
    for k in range(n_ - 1):
        tri += [(k, k + 1, n_ + k), (k + 1, n_ + k + 1, n_ + k)]
    z = surf_z(p[:, 0].copy(), p[:, 1].copy()) + .0012
    return np.concatenate([p, z[:, None]], 1).astype(np.float32), np.array(tri, np.int32)
DV, DT = [], []
for cx, cy, rx, ry, a in ((-.068, .515, .030, .040, 0), (.068, .515, .030, .040, 0)):      # two plain round eyes
    p, t = decal(cx, cy, rx, ry, a); DT.append(t + sum(len(x) for x in DV)); DV.append(p)
u_ = np.linspace(-1, 1, 25)                                                                 # simple smile
sm_pts = [(.075 * x, .405 + .042 * x * x) for x in u_]
sm_w = [.0075 * (.3 + .7 * np.sqrt(max(1 - x * x, 0))) for x in u_]
p, t = strip(sm_pts, sm_w); DT.append(t + sum(len(x) for x in DV)); DV.append(p)
DV = np.concatenate(DV).astype(np.float32); DT = np.concatenate(DT).astype(np.int32)
if GAME: DV = np.zeros((0, 3), np.float32); DT = np.zeros((0,), np.int32)
print("TOTAL verts", len(AP), "tris", len(AF), "+decal", len(DT))

def w(name, arr): np.asarray(arr).tofile(DD + "/" + name)
w("pos.bin", AP.astype(np.float32)); w("nrm.bin", AN.astype(np.float32)); w("col.bin", AC.astype(np.float32))
w("bi.bin", AB.astype(np.int32)); w("bw.bin", AW.astype(np.float32)); w("idx.bin", AF.astype(np.int32))
w("dpos.bin", DV); w("didx.bin", DT)
json.dump(dict(bones=bones, head=BI["head"]), open(DD + "/bones.json", "w"))
