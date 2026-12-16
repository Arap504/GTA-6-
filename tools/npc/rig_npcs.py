"""Rig the static T-pose NPC meshes (dumped by extract.py) to the 17-bone CharModel skeleton.

For every character: turn to face -Z, scale to 1.76 m, find the joints (legs from slab centroids,
arms from a line fit through the T-pose arm), give each vertex distance-based bone weights (gated
by body side and region), then pose it into CharModel's rest pose (arms down) with linear blend
skinning. Writes one JSON per character (Godot builds .res meshes from them) and a texture atlas.
Usage: python3 -I rig_npcs.py <dump dir> <out dir>
"""
import json, os, sys
import numpy as np
from PIL import Image, ImageDraw

BONES = [
    ("hips", -1, (0, 0.98, 0)), ("spine", 0, (0, 1.1, 0)), ("chest", 1, (0, 1.27, 0)),
    ("neck", 2, (0, 1.49, 0)), ("head", 3, (0, 1.575, 0)),
    ("upper_arm.R", 2, (0.185, 1.445, 0)), ("lower_arm.R", 5, (0.195, 1.16, 0)), ("hand.R", 6, (0.2, 0.915, 0)),
    ("upper_arm.L", 2, (-0.185, 1.445, 0)), ("lower_arm.L", 8, (-0.195, 1.16, 0)), ("hand.L", 9, (-0.2, 0.915, 0)),
    ("upper_leg.R", 0, (0.095, 0.945, 0)), ("lower_leg.R", 11, (0.095, 0.52, 0)), ("foot.R", 12, (0.095, 0.088, 0)),
    ("upper_leg.L", 0, (-0.095, 0.945, 0)), ("lower_leg.L", 14, (-0.095, 0.52, 0)), ("foot.L", 15, (-0.095, 0.088, 0)),
]
REST = np.array([b[2] for b in BONES], float)
H_TARGET = 1.76
CELL, INNER, COLS, ROWS = 512, 500, 5, 4
SLOT_TEX = 12


def seg_dist(p, a, b):
    ab = b - a
    t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-9), 0.0, 1.0)
    return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)


def rot_between(a, b):
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    v = np.cross(a, b)
    c = float(a @ b)
    if np.linalg.norm(v) < 1e-8:
        return np.eye(3)
    vx = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + vx + vx @ vx * (1.0 / (1.0 + c))


def bone_xf(nh, nt, ch, ct, R=None, stretch=True):
    """Affine map NPC segment (nh->nt) to rest segment (ch->ct): rotate, stretch along the axis."""
    nd = nt - nh
    if R is None:
        R = rot_between(nd, ct - ch)
    S = np.eye(3)
    if stretch:
        u = nd / np.linalg.norm(nd)
        k = np.linalg.norm(ct - ch) / np.linalg.norm(nd)
        S = np.eye(3) + (k - 1.0) * np.outer(u, u)
    A = R @ S
    return A, ch - A @ nh, R


def rig(p, uv):
    g = np.stack([p[:, 0], p[:, 2], -p[:, 1]], 1)          # Blender -> Godot (y up)
    g[:, 0] *= -1.0                                          # face -Z (turn 180 degrees)
    g[:, 2] *= -1.0
    mn, mx = g.min(0), g.max(0)
    H = mx[1] - mn[1]
    g = (g - [(mn[0] + mx[0]) / 2, mn[1], 0]) * (H_TARGET / H)
    torso = g[(np.abs(g[:, 0]) < 0.15) & (g[:, 1] > 0.9) & (g[:, 1] < 1.4)]
    g[:, 2] -= torso[:, 2].mean()
    J = {}
    # legs
    for s, (up, lo, ft) in ((1, (11, 12, 13)), (-1, (14, 15, 16))):
        side = g[g[:, 0] * s > 0.01]
        knee = side[(side[:, 1] > 0.45) & (side[:, 1] < 0.6)]
        shin = side[(side[:, 1] > 0.15) & (side[:, 1] < 0.3)]
        ank = side[(side[:, 1] > 0.06) & (side[:, 1] < 0.12)]
        thigh = side[(side[:, 1] > 0.75) & (side[:, 1] < 0.85)]
        toe = side[side[:, 1] < 0.05]
        J[up] = np.array([thigh[:, 0].mean() * 0.9, 0.945, thigh[:, 2].mean()])
        J[lo] = np.array([knee[:, 0].mean(), 0.52, knee[:, 2].mean()])
        J[ft] = np.array([shin[:, 0].mean(), 0.088, ank[:, 2].mean()])
        J[("toe", s)] = np.array([toe[:, 0].mean(), 0.03, toe[:, 2].min() + 0.03])
    # arms: line through the T-pose arm
    for s, (ua, la, hd) in ((1, (5, 6, 7)), (-1, (8, 9, 10))):
        tip = (g[:, 0] * s).max()
        # decimation leaves long forearm triangles: widen the slabs until they hold vertices
        for wid in (0.0, 0.06, 0.12):
            a1 = g[(g[:, 0] * s > 0.3 - wid) & (g[:, 0] * s < 0.42 + wid) & (g[:, 1] > 1.0)]
            a2 = g[(g[:, 0] * s > tip - 0.32 - wid) & (g[:, 0] * s < tip - 0.2 + wid * 0.6) & (g[:, 1] > 0.9)]
            if len(a1) > 3 and len(a2) > 3:
                break
        c1, c2 = a1.mean(0), a2.mean(0)
        d = (c2 - c1) / np.linalg.norm(c2 - c1)
        sh = c1 + d * ((0.17 * s - c1[0]) / d[0])
        wr = c1 + d * (((tip - 0.17) * s - c1[0]) / d[0])
        J[ua], J[hd] = sh, wr
        J[la] = (sh + wr) / 2 + np.array([0, 0, 0.0])
        J[("tip", s)] = c1 + d * ((tip * s - c1[0]) / d[0])
    for i in range(5):
        J[i] = REST[i].copy()
    J["top"] = np.array([0, g[:, 1].max(), 0])
    # bone segments (NPC space) for weights, and rest-pose maps
    tails = {0: J[1], 1: J[2], 2: J[3], 3: J[4], 4: J["top"],
             5: J[6], 6: J[7], 7: J[("tip", 1)], 8: J[9], 9: J[10], 10: J[("tip", -1)],
             11: J[12], 12: J[13], 13: J[("toe", 1)], 14: J[15], 15: J[16], 16: J[("toe", -1)]}
    heads = {i: J[i] for i in range(17)}
    heads[0] = np.array([0, 0.84, 0])                        # hips bone also covers the pelvis
    n = len(g)
    D = np.full((n, 17), 1e9)
    x, y = g[:, 0], g[:, 1]
    for b in range(17):
        d = seg_dist(g, heads[b], tails[b])
        ok = np.ones(n, bool)
        if b in (5, 6, 7):
            ok = (x > 0.12) & (y > J[5][1] - 0.25)
        elif b in (8, 9, 10):
            ok = (x < -0.12) & (y > J[8][1] - 0.25)
        elif b in (11, 12, 13):
            ok = (x > -0.01) & (y < 1.0)
        elif b in (14, 15, 16):
            ok = (x < 0.01) & (y < 1.0)
        elif b in (0, 1, 2, 3, 4):
            ok = ~(((np.abs(x) > 0.3)) & (y > 1.1))       # far out on the arm: never torso
        D[ok, b] = d[ok]
    dmin = D.min(1, keepdims=True)
    W = np.exp(-(D - dmin) / 0.035)
    W[D > 1e8] = 0
    top = np.argsort(-W, 1)[:, :4]
    tw = np.take_along_axis(W, top, 1)
    tw[tw < 0.02] = 0
    tw /= tw.sum(1, keepdims=True)
    # rest-pose maps
    rest_tail = {0: REST[1], 1: REST[2], 2: REST[3], 3: REST[4], 4: REST[4] + [0, H_TARGET - REST[4][1], 0],
                 5: REST[6], 6: REST[7], 8: REST[9], 9: REST[10],
                 11: REST[12], 12: REST[13], 14: REST[15], 15: REST[16]}
    M = {}
    for b in range(17):
        if b in (0, 1, 2, 3, 4):
            M[b] = (np.eye(3), REST[b] - heads[b] if b else np.zeros(3), np.eye(3))
            continue
        if b in (7, 10):      # hands follow the forearm
            R = M[b - 1][2]
            M[b] = (R, REST[b] - R @ J[b], R)
            continue
        if b in (13, 16):     # feet keep their shape
            R = M[b - 1][2]
            M[b] = (R, REST[b] - R @ J[b], R)
            continue
        M[b] = bone_xf(J[b], tails[b], REST[b], rest_tail[b])
    out = np.zeros_like(g)
    for j in range(4):
        bi = top[:, j]
        for b in range(17):
            m = (bi == b) & (tw[:, j] > 0)
            if m.any():
                A, t, _ = M[b]
                out[m] += tw[m, j:j + 1] * (g[m] @ A.T + t)
    info = {k if isinstance(k, int) else str(k): np.round(v, 3).tolist() for k, v in J.items()}
    return out, top, tw, H, info


def build(out_pos, uv, top, tw, k):
    # weld by position + uv
    key = np.round(np.hstack([out_pos * 2000, uv * 4096])).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    inv = inv.ravel()
    V = out_pos[first]
    UVv = uv[first]
    B = top[first]
    Wt = tw[first]
    tri = inv.reshape(-1, 3)
    # smooth normals over positions (ignore uv seams)
    pk = np.round(V * 2000).astype(np.int64)
    _, pinv = np.unique(pk, axis=0, return_inverse=True)
    pinv = pinv.ravel()
    fn = np.cross(V[tri[:, 1]] - V[tri[:, 0]], V[tri[:, 2]] - V[tri[:, 0]])
    acc = np.zeros((pinv.max() + 1, 3))
    for c in range(3):
        np.add.at(acc, pinv[tri[:, c]], fn)
    N = acc[pinv]
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    # Godot winding: clockwise front faces -> flip if the source was CCW
    tri = tri[:, [0, 2, 1]]
    col, row = k % COLS, k // COLS
    pad = (CELL - INNER) / 2
    au = (col * CELL + pad + UVv[:, 0] * INNER) / (COLS * CELL)
    av = (row * CELL + pad + (1.0 - UVv[:, 1]) * INNER) / (ROWS * CELL)
    return V, N, np.stack([au, av], 1), B, Wt, tri


def bleed(img, uv):
    """Grow every UV island outwards so downscaling and mipmaps never pick up the background."""
    n = INNER
    m = Image.new("L", (n, n), 0)
    dr = ImageDraw.Draw(m)
    t = uv.reshape(-1, 3, 2)
    for tri in t:
        dr.polygon([(float(u * n), float((1.0 - v) * n)) for u, v in tri], fill=255)
    mask = np.asarray(m) > 0
    # shrink by a pixel so island borders (often already background-tinted) are rebuilt too
    core = mask.copy()
    core[1:] &= mask[:-1]; core[:-1] &= mask[1:]; core[:, 1:] &= mask[:, :-1]; core[:, :-1] &= mask[:, 1:]
    a = img.astype(np.float32)
    known = core.copy()
    for _ in range(40):
        if known.all():
            break
        acc = np.zeros_like(a)
        cnt = np.zeros(known.shape, np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            k = np.roll(known, (dy, dx), (0, 1))
            acc += np.roll(a, (dy, dx), (0, 1)) * k[..., None]
            cnt += k
        grow = (~known) & (cnt > 0)
        a[grow] = acc[grow] / cnt[grow][:, None]
        known |= grow
    return a.clip(0, 255).astype(np.uint8)


def main(src, dst):
    os.makedirs(dst, exist_ok=True)
    atlas = np.zeros((ROWS * CELL, COLS * CELL, 3), np.uint8)
    pad = (CELL - INNER) // 2
    report = []
    for k in range(20):
        d = np.load(os.path.join(src, "npc_%02d.npz" % k))
        p, uv = d["p"].astype(float), d["uv"].astype(float)
        pos, top, tw, H, info = rig(p, uv)
        V, N, UV, B, Wt, tri = build(pos, uv, top, tw, k)
        json.dump({"h": round(H / 1.78, 3), "v": np.round(V, 4).ravel().tolist(), "n": np.round(N, 3).ravel().tolist(),
                   "uv": np.round(UV, 5).ravel().tolist(), "b": B.ravel().tolist(), "w": np.round(Wt, 3).ravel().tolist(),
                   "i": tri.ravel().tolist()}, open(os.path.join(dst, "npc_%02d.json" % k), "w"))
        im = Image.open(os.path.join(src, "tex_%02d.png" % k)).convert("RGB").resize((INNER, INNER), Image.LANCZOS)
        a = np.pad(bleed(np.asarray(im), uv), ((pad, pad), (pad, pad), (0, 0)), mode="edge")
        r, c = k // COLS, k % COLS
        atlas[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL] = a
        report.append((k, len(V), len(tri), round(float(V[:, 1].max()), 2), round(float(np.abs(V[:, 0]).max()), 2)))
        print(report[-1], {kk: info[kk] for kk in (5, 7, 11, 13)})
    Image.fromarray(atlas).save(os.path.join(dst, "npc_atlas.png"))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
