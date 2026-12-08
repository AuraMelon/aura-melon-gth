"""Player arms: slender teal arms with long two-fingered hands (two fingers and a thumb) and a dark wrist band.
One smooth skin per arm (signed-distance smooth union, marching cubes), skinned to a skeleton with
three bones per finger. Writes build/arms/*.bin + bones.json; tools/export_glb.gd turns that into
models/player_arms.glb. Run: python3 tools/make_arms.py && godot --headless --path tools/glb_export"""
import numpy as np, json, os, sys
from skimage import measure
import scipy.sparse as sp
OUT = sys.argv[1] if len(sys.argv) > 1 else "build/arms"
os.makedirs(OUT, exist_ok=True)
VOX = float(os.environ.get("VOX", "0.006"))
V = lambda *a: np.array(a, dtype=np.float32)
def nrm(v): return (v / np.linalg.norm(v)).astype(np.float32)

bones = []
def bone(n, p, h, t, up=(0, 0, 1)):
    bones.append(dict(name=n, parent=p, head=list(map(float, h)), tail=list(map(float, t)), up=list(map(float, up))))
bone("root", "", V(0, -.05, 0), V(0, .05, 0))
ARM = {}
FINGERS = ["index", "middle"]
for sx, s in ((-1, "L"), (1, "R")):
    d = nrm(V(.22 * sx, -.92, .30))
    sh = V(.19 * sx, 0, 0)
    el = sh + d * .29; wr = el + d * .28
    up = V(0, 0, 1)
    Z = nrm(up - d * up.dot(d)); X = np.cross(d, Z).astype(np.float32)
    I = X if X.dot(V(-sx, 0, 0)) > 0 else -X           # thumb side (toward the body)
    bone("shoulder_" + s, "root", V(.05 * sx, 0, 0), sh)
    bone("upper_arm_" + s, "shoulder_" + s, sh, el)
    bone("forearm_" + s, "upper_arm_" + s, el, wr)
    bone("hand_" + s, "forearm_" + s, wr, wr + d * .072)
    A = dict(d=d, Z=Z, I=I, sh=sh, el=el, wr=wr, f={})
    lens = (.036, .029, .024)
    for k, f in enumerate(FINGERS):
        off = (0.5 - k) * .05                     # index nearest the thumb
        ang = (0.5 - k) * .16
        fd = nrm(d * np.cos(ang) + I * np.sin(ang))
        base = wr + d * .07 + I * off
        p = base; par = "hand_" + s
        L = list(lens)
        for j, l in enumerate(L):
            bone("%s_%d_%s" % (f, j + 1, s), par, p, p + fd * l)
            par = "%s_%d_%s" % (f, j + 1, s); p = p + fd * l
        A["f"][f] = (base, p)
    td = nrm(d * .55 + I * .72 + Z * .30)
    tb = wr + d * .02 + I * .032
    p = tb; par = "hand_" + s
    for j, l in enumerate((.030, .026, .022)):
        bone("thumb_%d_%s" % (j + 1, s), par, p, p + td * l)
        par = "thumb_%d_%s" % (j + 1, s); p = p + td * l
    A["thumb"] = (tb, p)
    ARM[s] = A
BI = {b["name"]: i for i, b in enumerate(bones)}

def ell(P, c, r):
    r = np.array(r, np.float32); q = (P - c) / r
    k0 = np.linalg.norm(q, axis=-1); k1 = np.maximum(np.linalg.norm(q / r, axis=-1), 1e-6)
    return k0 * (k0 - 1) / k1
def cap(P, a, b, ra, rb):
    ba = b - a; pa = P - a
    t = np.clip((pa @ ba) / ba.dot(ba), 0, 1)
    return np.linalg.norm(pa - t[..., None] * ba, axis=-1) - (ra + (rb - ra) * t)
def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k * .25

def arm_sdf(P, s):
    A = ARM[s]; d, Z, I = A["d"], A["Z"], A["I"]
    B = np.stack([I, d, Z], axis=1).astype(np.float32)
    a = smin(ell(P, A["sh"], (.052, .052, .052)), cap(P, A["sh"], A["el"], .046, .040), .02)
    a = smin(a, cap(P, A["el"], A["wr"], .039, .029), .012)
    band_c = A["wr"] - d * .032
    a = smin(a, cap(P, band_c - d * .016, band_c + d * .016, .036, .034), .008)      # wrist band
    palm = ell((P - (A["wr"] + d * .038)) @ B, (0, 0, 0), (.044, .046, .023))
    a = smin(a, palm, .02)
    fing = None
    for f in FINGERS:
        b0, b1 = A["f"][f]
        r0 = .026
        c = cap(P, b0 - (b1 - b0) * .15, b1, r0, r0 * .78)
        fing = c if fing is None else np.minimum(fing, c)
    t0, t1 = A["thumb"]
    a = smin(a, fing, .012)
    a = smin(a, cap(P, t0 - (t1 - t0) * .2, t1, .028, .021), .018)
    return a

def body_sdf(P):
    return np.minimum(arm_sdf(P, "L"), arm_sdf(P, "R"))

def grad(P, e=.0015):
    g = np.stack([body_sdf(P + V(*(e if i == j else 0 for j in range(3)))) - body_sdf(P - V(*(e if i == j else 0 for j in range(3)))) for i in range(3)], -1)
    return g / np.maximum(np.linalg.norm(g, axis=-1, keepdims=True), 1e-9)

lo = V(-.62, -.80, -.12); hi = V(.62, .08, .42)
n = np.ceil((hi - lo) / VOX).astype(int) + 1
xs = [lo[i] + np.arange(n[i], dtype=np.float32) * VOX for i in range(3)]
vol = np.empty(n, np.float32)
Y, Zc = np.meshgrid(xs[1], xs[2], indexing="ij")
for ix in range(n[0]):
    vol[ix] = body_sdf(np.stack([np.full_like(Y, xs[0][ix]), Y, Zc], -1))
verts, faces, _, _ = measure.marching_cubes(vol, 0.0, spacing=(VOX, VOX, VOX))
verts = (verts + lo).astype(np.float32)
E = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]); E = np.concatenate([E, E[:, ::-1]])
Aj = sp.coo_matrix((np.ones(len(E)), (E[:, 0], E[:, 1])), shape=(len(verts),) * 2).tocsr(); Aj.data[:] = 1
deg = np.asarray(Aj.sum(1)).ravel()[:, None]
for it in range(3):
    verts = verts + .5 * ((Aj @ verts) / deg - verts)
    verts = verts - .53 * ((Aj @ verts) / deg - verts)
for _ in range(2):
    verts = (verts - body_sdf(verts)[:, None] * grad(verts)).astype(np.float32)
nrms = grad(verts)
tri = verts[faces]; cr = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
if (cr * nrms[faces].mean(1)).sum() > 0: faces = faces[:, ::-1]

# colours: teal skin, darker toward the fingertips, dark navy wrist band
TEAL = V(.10, .60, .58); BAND = V(.04, .06, .09)
col = np.tile(TEAL, (len(verts), 1))
for s in ("L", "R"):
    side = (verts[:, 0] * (1 if s == "R" else -1)) > 0
    A = ARM[s]; c = A["wr"] - A["d"] * .032
    along = (verts - c) @ A["d"]; rad = np.linalg.norm((verts - c) - along[:, None] * A["d"][None], axis=1)
    m = np.clip(1 - (np.abs(along) - .016) / .003, 0, 1) * (rad > .028) * side
    col = col * (1 - m[:, None]) + BAND[None] * m[:, None]
    tipd = (verts - A["wr"]) @ A["d"]
    k = np.clip((tipd - .13) / .12, 0, 1) * (1 - m) * side
    col = col * (1 - .25 * k[:, None])
col *= (0.96 + 0.08 * (nrms[:, 1:2] * .5 + .5))

Hh = np.array([b["head"] for b in bones], np.float32); Tt = np.array([b["tail"] for b in bones], np.float32)
def rad_of(nm):
    if nm.startswith("upper"): return .043
    if nm.startswith("fore"): return .035
    if nm.startswith("hand"): return .03
    if nm.startswith("shoulder"): return .045
    if nm == "root": return .0
    return .024
rad = np.array([rad_of(b["name"]) for b in bones], np.float32)
SB = np.array([.009 if b["name"].split("_")[0] in FINGERS + ["thumb"] else .02 for b in bones], np.float32)
Adj = np.zeros((len(bones), len(bones)), bool)
for i, b in enumerate(bones):
    Adj[i, i] = True
    if b["parent"]: Adj[i, BI[b["parent"]]] = Adj[BI[b["parent"]], i] = True
Adj[BI["root"], :] = False; Adj[:, BI["root"]] = False
for i in range(len(bones)): Adj[i, i] = True
ba = Tt - Hh; pa = verts[:, None, :] - Hh[None]
t = np.clip((pa * ba[None]).sum(-1) / np.maximum((ba * ba).sum(-1)[None], 1e-9), 0, 1)
dd = np.linalg.norm(pa - ba[None] * t[..., None], axis=-1) - rad[None]
dd[:, BI["root"]] = 1e9
b0 = dd.argmin(1); dmin = dd[np.arange(len(verts)), b0]
w = np.exp(-(dd - dmin[:, None]) / SB[b0][:, None]) * Adj[b0]
top = np.argsort(-w, 1)[:, :4]
ww = np.take_along_axis(w, top, 1); ww[ww < .03] = 0; ww /= ww.sum(1, keepdims=True)
print("arms verts", len(verts), "tris", len(faces))
def wr_(nm, a): np.asarray(a).tofile(OUT + "/" + nm)
wr_("pos.bin", verts); wr_("nrm.bin", nrms.astype(np.float32))
wr_("col.bin", np.concatenate([col, np.ones((len(col), 1), np.float32)], 1).astype(np.float32))
wr_("bi.bin", top.astype(np.int32)); wr_("bw.bin", ww.astype(np.float32)); wr_("idx.bin", faces.astype(np.int32))
wr_("rest.bin", verts.astype(np.float32))      # bind-pose positions: the fur is mapped in this space
json.dump(dict(bones=bones), open(OUT + "/bones.json", "w"))
