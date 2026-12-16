#!/usr/bin/env python3
"""Retargets CMU motion-capture clips (BVH, Bruce Hahne's 2010 conversion) onto the game's
17-bone CharModel skeleton and writes assets/anim/mocap.json for AnimLib.

Each target bone's global rotation is the swing that takes its rest direction (relative to the
parent's current orientation) onto the source segment's direction; hips and chest use full
orientation frames (hip line / shoulder line + spine) so the pelvis and shoulder twist of a real
walk survive. Loop clips are cut to one gait cycle by pose matching; root motion is removed
(forward travel) and the walking direction is turned to -Z (the model faces -Z).

usage: bvh_retarget.py BVH_DIR OUT_JSON
"""
import json, math, sys
import numpy as np

BONES = [  # name, parent, rest position (model space, metres) - keep in step with CharModel.BONES
    ("hips", -1, (0, 0.98, 0)), ("spine", 0, (0, 1.1, 0)), ("chest", 1, (0, 1.27, 0)), ("neck", 2, (0, 1.49, 0)),
    ("head", 3, (0, 1.575, 0)), ("upper_arm.R", 2, (0.185, 1.445, 0)), ("lower_arm.R", 5, (0.195, 1.16, 0)),
    ("hand.R", 6, (0.2, 0.915, 0)), ("upper_arm.L", 2, (-0.185, 1.445, 0)), ("lower_arm.L", 8, (-0.195, 1.16, 0)),
    ("hand.L", 9, (-0.2, 0.915, 0)), ("upper_leg.R", 0, (0.095, 0.945, 0)), ("lower_leg.R", 11, (0.095, 0.52, 0)),
    ("foot.R", 12, (0.095, 0.088, 0)), ("upper_leg.L", 0, (-0.095, 0.945, 0)), ("lower_leg.L", 14, (-0.095, 0.52, 0)),
    ("foot.L", 15, (-0.095, 0.088, 0))]
IDX = {b[0]: i for i, b in enumerate(BONES)}
REST = {b[0]: np.array(b[2], float) for b in BONES}
# swing bones: target rest direction, source segment (from, to)
SWING = {
    "neck": ((0, 1, 0), ("Neck1", "Head")),
    "head": ((0, 1, 0), ("Head", "Head_end")),
    "upper_arm.R": (REST["lower_arm.R"] - REST["upper_arm.R"], ("RightArm", "RightForeArm")),
    "lower_arm.R": (REST["hand.R"] - REST["lower_arm.R"], ("RightForeArm", "RightHand")),
    "hand.R": ((0.02, -1, 0), ("RightHand", "RightFingerBase")),
    "upper_arm.L": (REST["lower_arm.L"] - REST["upper_arm.L"], ("LeftArm", "LeftForeArm")),
    "lower_arm.L": (REST["hand.L"] - REST["lower_arm.L"], ("LeftForeArm", "LeftHand")),
    "hand.L": ((-0.02, -1, 0), ("LeftHand", "LeftFingerBase")),
    "upper_leg.R": (REST["lower_leg.R"] - REST["upper_leg.R"], ("RightUpLeg", "RightLeg")),
    "lower_leg.R": (REST["foot.R"] - REST["lower_leg.R"], ("RightLeg", "RightFoot")),
    "foot.R": (None, ("RightFoot", "RightToeBase")),
    "upper_leg.L": (REST["lower_leg.L"] - REST["upper_leg.L"], ("LeftUpLeg", "LeftLeg")),
    "lower_leg.L": (REST["foot.L"] - REST["lower_leg.L"], ("LeftLeg", "LeftFoot")),
    "foot.L": (None, ("LeftFoot", "LeftToeBase")),
}


# ------------------------------------------------------------------ BVH
def rot(axis, deg):
    a = math.radians(deg); c, s = math.cos(a), math.sin(a)
    if axis == "X": return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
    if axis == "Y": return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def load_bvh(path):
    tok = open(path).read().split()
    joints = []  # name, parent, offset, channels
    stack = []; i = 0
    while tok[i] != "MOTION":
        t = tok[i]
        if t in ("ROOT", "JOINT"):
            joints.append([tok[i + 1], stack[-1] if stack else -1, None, []]); i += 2
        elif t == "End":
            joints.append([joints[stack[-1]][0] + "_end", stack[-1], None, []]); i += 2
        elif t == "{":
            stack.append(len(joints) - 1); i += 1
        elif t == "}":
            stack.pop(); i += 1
        elif t == "OFFSET":
            joints[stack[-1]][2] = np.array(list(map(float, tok[i + 1:i + 4]))); i += 4
        elif t == "CHANNELS":
            n = int(tok[i + 1]); joints[stack[-1]][3] = tok[i + 2:i + 2 + n]; i += 2 + n
        else:
            i += 1
    nf = int(tok[i + 2]); ft = float(tok[i + 5]); vals = np.array(list(map(float, tok[i + 6:])), float).reshape(nf, -1)
    names = [j[0] for j in joints]
    P = np.zeros((nf, len(joints), 3))
    for f in range(nf):
        c = 0; R = [None] * len(joints); pos = [None] * len(joints)
        for k, (nm, par, off, ch) in enumerate(joints):
            lr = np.eye(3); lp = off.copy()
            for cn in ch:
                v = vals[f, c]; c += 1
                if cn.endswith("position"):
                    lp["XYZ".index(cn[0])] = v if par < 0 else lp["XYZ".index(cn[0])]
                else:
                    lr = lr @ rot(cn[0], v)
            if par < 0:
                R[k] = lr; pos[k] = lp
            else:
                R[k] = R[par] @ lr; pos[k] = pos[par] + R[par] @ off
            P[f, k] = pos[k]
    # BVH faces +Z, ours -Z: turn half a turn about Y
    P[:, :, 0] *= -1; P[:, :, 2] *= -1
    return names, P, ft


# ------------------------------------------------------------------ maths
def norm(v):
    n = np.linalg.norm(v); return v / n if n > 1e-9 else v


def mat_between(a, b):
    a = norm(np.asarray(a, float)); b = norm(np.asarray(b, float))
    v = np.cross(a, b); c = float(np.dot(a, b))
    if c < -0.9999:
        ax = norm(np.cross(a, [1, 0, 0] if abs(a[0]) < 0.9 else [0, 1, 0]))
        return 2 * np.outer(ax, ax) - np.eye(3)
    vx = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + vx + vx @ vx / (1 + c)


def frame(right, up):
    x = norm(right); y = norm(up - x * np.dot(up, x)); z = np.cross(x, y)
    return np.stack([x, y, z], axis=1)


def quat(m):
    t = np.trace(m)
    if t > 0:
        s = math.sqrt(t + 1) * 2; w = 0.25 * s; x = (m[2, 1] - m[1, 2]) / s; y = (m[0, 2] - m[2, 0]) / s; z = (m[1, 0] - m[0, 1]) / s
    elif m[0, 0] > m[1, 1] and m[0, 0] > m[2, 2]:
        s = math.sqrt(1 + m[0, 0] - m[1, 1] - m[2, 2]) * 2; w = (m[2, 1] - m[1, 2]) / s; x = 0.25 * s; y = (m[0, 1] + m[1, 0]) / s; z = (m[0, 2] + m[2, 0]) / s
    elif m[1, 1] > m[2, 2]:
        s = math.sqrt(1 + m[1, 1] - m[0, 0] - m[2, 2]) * 2; w = (m[0, 2] - m[2, 0]) / s; x = (m[0, 1] + m[1, 0]) / s; y = 0.25 * s; z = (m[1, 2] + m[2, 1]) / s
    else:
        s = math.sqrt(1 + m[2, 2] - m[0, 0] - m[1, 1]) * 2; w = (m[1, 0] - m[0, 1]) / s; x = (m[0, 2] + m[2, 0]) / s; y = (m[1, 2] + m[2, 1]) / s; z = 0.25 * s
    q = np.array([x, y, z, w]); return q / np.linalg.norm(q)


# ------------------------------------------------------------------ retarget one frame
def pose(names, Pf, foot_rest):
    J = lambda n: Pf[names.index(n)]
    G = {}
    G["hips"] = frame(J("RightUpLeg") - J("LeftUpLeg"), J("Spine1") - J("Hips"))
    G["chest"] = frame(J("RightArm") - J("LeftArm"), J("Neck1") - J("Spine"))   # Neck sits on Spine1
    # spine halfway between (average of the two frames, re-orthonormalised)
    G["spine"] = frame(G["hips"][:, 0] + G["chest"][:, 0], G["hips"][:, 1] + G["chest"][:, 1])
    for b, _p, _r in BONES:
        if b in G:
            continue
        rest_dir, (f, t) = SWING[b]
        if rest_dir is None:
            rest_dir = foot_rest
        Gp = G[BONES[BONES[IDX[b]][1]][0]]
        G[b] = mat_between(Gp @ np.asarray(rest_dir, float), J(t) - J(f)) @ Gp
    out = {}
    for b, p, _r in BONES:
        L = G[b] if p < 0 else G[BONES[p][0]].T @ G[b]
        out[b] = quat(L)
    return out


def features(names, P):
    ids = [names.index(n) for n in ("LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot", "LeftHand", "RightHand")]
    F = P[:, ids, :] - P[:, [names.index("Hips")], :]
    return F.reshape(len(P), -1)


def cycle(names, P, ft, pmin, pmax):
    F = features(names, P)
    n = len(P); best = (1e18, 1, 2)
    for a in range(1, int(n * 0.45)):
        for b in range(a + int(pmin / ft), min(n - 1, a + int(pmax / ft))):
            d = np.sum((F[a] - F[b]) ** 2)
            if d < best[0]:
                best = (d, a, b)
    return best[1], best[2]


def clip(names, P, ft, a, b, loop, fps=30.0, root="cycle"):
    hip = names.index("Hips")
    scale = 0.98 / P[0, hip, 1]           # frame 0 is the T-pose
    Q = P.copy() * scale
    # walking direction -> -Z
    v = Q[b, hip] - Q[a, hip]; v[1] = 0
    if np.linalg.norm(v) > 0.2:
        yaw = math.atan2(v[0], -v[2])     # angle from -Z
        c, s = math.cos(yaw), math.sin(yaw)
        Ry = np.array([[c, 0, -s], [0, 1, 0], [s, 0, c]])
        Ry = mat_between(v, [0, 0, -1])
        Q = Q @ Ry.T
    T0 = Q[0]
    foot_rest = norm((T0[names.index("RightToeBase")] - T0[names.index("RightFoot")]))
    dur = (b - a) * ft
    speed = np.linalg.norm((Q[b, hip] - Q[a, hip])[[0, 2]]) / dur
    nk = max(2, int(round(dur * fps)))
    keys = []; hp = []
    for k in range(nk + (0 if loop else 1)):
        f = a + (b - a) * k / nk
        f0 = int(math.floor(f)); w = f - f0; f1 = min(f0 + 1, len(Q) - 1)
        Pf = Q[f0] * (1 - w) + Q[f1] * w
        keys.append(pose(names, Pf, foot_rest))
        h = Pf[hip].copy()
        # remove the travel: straight line from start to end of the cut (loops) / horizontal start (one-shots)
        trav = (Q[b, hip] - Q[a, hip]) * (k / nk)
        h[0] -= Q[a, hip][0] + trav[0]
        h[2] -= Q[a, hip][2] + trav[2]
        hp.append(h)
    return {"length": dur, "loop": loop, "speed": speed,
            "tracks": {bn: [list(map(float, kk[bn])) for kk in keys] for bn, _p, _r in BONES},
            "hips_pos": [list(map(float, h)) for h in hp]}


def main():
    d = sys.argv[1]; out = {}
    def L(n):
        return load_bvh(f"{d}/{n}.bvh")
    for name, src, pmin, pmax in [("walk", "35_01", 0.8, 1.4), ("jog", "16_35", 0.45, 0.85), ("run", "35_22", 0.5, 0.9)]:
        names, P, ft = L(src)
        a, b = cycle(names, P, ft, pmin, pmax)
        out[name] = clip(names, P, ft, a, b, True)
        print(name, src, "frames", a, b, "len %.2f speed %.2f" % (out[name]["length"], out[name]["speed"]))
    # jump: crouch -> apex, fall: around the apex, land: touch-down -> standing
    names, P, ft = L("16_01")
    y = P[:, names.index("Hips"), 1]
    apex = int(np.argmax(y[1:])) + 1
    crouch = int(np.argmin(y[1:apex])) + 1
    stand = np.median(y[1:40])
    land0 = apex + int(np.argmax(y[apex:] < stand))
    land_low = land0 + int(np.argmin(y[land0:land0 + int(0.5 / ft)]))
    end = land_low + int(0.22 / ft)
    out["jump"] = clip(names, P, ft, crouch, apex, False)
    out["fall"] = clip(names, P, ft, apex, apex + int(0.25 / ft), False)
    out["land"] = clip(names, P, ft, land0, min(end, len(P) - 1), False)
    for k in ("jump", "fall", "land"):
        print(k, "len %.2f" % out[k]["length"])
    json.dump(out, open(sys.argv[2], "w"), separators=(",", ":"))


if __name__ == "__main__":
    main()
