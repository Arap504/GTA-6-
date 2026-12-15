#!/usr/bin/env python3
"""Procedural texture generator for Solmare Bay.

Generates every texture the game uses (facades, ground, asphalt, foliage,
faces, signage, vehicle details, effects, water normals, noise) plus Godot
.import files so they are VRAM-compressed (ETC2/ASTC on Android).

Run from the repository root:  python3 tools/gen_textures.py
Deterministic: same seed -> same textures.
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures")
FONT_BOLD = os.path.join(ROOT, "assets", "fonts", "Rajdhani-Bold.ttf")
FONT_SEMI = os.path.join(ROOT, "assets", "fonts", "Inter-Bold.ttf")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(20261214)


# ---------------------------------------------------------------- noise utils
def tnoise(h, w, sigma):
    """Tileable gaussian-filtered white noise, normalized to 0..1."""
    wn = rng.standard_normal((h, w))
    ky = np.fft.fftfreq(h)[:, None]
    kx = np.fft.fftfreq(w)[None, :]
    g = np.exp(-2.0 * np.pi ** 2 * sigma ** 2 * (kx ** 2 + ky ** 2))
    n = np.real(np.fft.ifft2(np.fft.fft2(wn) * g))
    n -= n.min()
    n /= max(n.max(), 1e-9)
    return n


def fbm(h, w, sigma0=64.0, octaves=5, pers=0.5):
    acc = np.zeros((h, w))
    amp, tot, s = 1.0, 0.0, sigma0
    for _ in range(octaves):
        acc += amp * tnoise(h, w, max(s, 0.6))
        tot += amp
        amp *= pers
        s /= 2.0
    acc /= tot
    # stretch contrast to roughly 0..1
    m, sd = acc.mean(), acc.std() + 1e-9
    return np.clip(0.5 + (acc - m) / (4.0 * sd), 0.0, 1.0)


def stretch_noise(h, w, sx, sy):
    """Anisotropic tileable noise (streaks)."""
    wn = rng.standard_normal((h, w))
    ky = np.fft.fftfreq(h)[:, None]
    kx = np.fft.fftfreq(w)[None, :]
    g = np.exp(-2.0 * np.pi ** 2 * ((sx * kx) ** 2 + (sy * ky) ** 2))
    n = np.real(np.fft.ifft2(np.fft.fft2(wn) * g))
    n -= n.min()
    n /= max(n.max(), 1e-9)
    return n


def to_u8(a):
    return np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8)


def save_rgba(path, rgb, alpha=None):
    h, w = rgb.shape[:2]
    if alpha is None:
        alpha = np.ones((h, w))
    arr = np.dstack([to_u8(rgb), to_u8(alpha)])
    Image.fromarray(arr, "RGBA").save(path, optimize=True)


def col(hexstr):
    hexstr = hexstr.lstrip("#")
    return np.array([int(hexstr[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def fill(img, x0, y0, x1, y1, c, S):
    """Fill rect given in 0..1 module coordinates."""
    xa, xb = int(round(x0 * S)), int(round(x1 * S))
    ya, yb = int(round(y0 * S)), int(round(y1 * S))
    img[max(ya, 0):min(yb, S), max(xa, 0):min(xb, S)] = c


def vgrad(S, y0, y1, c0, c1):
    t = np.clip((np.arange(S) / S - y0) / max(y1 - y0, 1e-6), 0, 1)[:, None, None]
    return c0 * (1 - t) + c1 * t


def write_import_texture(name, mode=2, normal=False, repeat=True, srgb_friendly=True, mip=True):
    p = os.path.join(OUT, name + ".import")
    with open(p, "w") as f:
        f.write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n')
        f.write("compress/mode=%d\n" % mode)
        f.write("compress/high_quality=false\ncompress/lossy_quality=0.8\n")
        f.write("compress/normal_map=%d\n" % (1 if normal else 0))
        f.write("mipmaps/generate=%s\n" % ("true" if mip else "false"))
        f.write("mipmaps/limit=-1\nprocess/fix_alpha_border=true\n")
        f.write("detect_3d/compress_to=0\n")


def write_import_array(name, slices, mode=2):
    p = os.path.join(OUT, name + ".import")
    with open(p, "w") as f:
        f.write('[remap]\n\nimporter="2d_array_texture"\ntype="CompressedTexture2DArray"\n\n[params]\n\n')
        f.write("compress/mode=%d\n" % mode)
        f.write("compress/high_quality=false\ncompress/lossy_quality=0.8\n")
        f.write("compress/hdr_compression=1\ncompress/channel_pack=0\n")
        f.write("mipmaps/generate=true\nmipmaps/limit=-1\n")
        f.write("slices/horizontal=1\nslices/vertical=%d\n" % slices)


# ------------------------------------------------------------------ facades
S = 512
FACADE_STYLES = [
    # name, bay_w (m), floor_h (m)  -- mirrored in src/world/city_style.gd
    ("glass_teal", 3.0, 3.8),
    ("glass_dark", 3.0, 3.8),
    ("office_ribbon", 3.6, 3.8),
    ("office_stone", 3.0, 3.6),
    ("apt_brick", 3.2, 3.0),
    ("apt_stucco_balcony", 3.6, 3.0),
    ("apt_modern", 3.6, 3.0),
    ("villa_shutters", 3.0, 3.2),
    ("villa_glass", 4.0, 3.4),
    ("industrial_metal", 4.0, 4.0),
    ("warehouse_brick", 4.0, 4.5),
    ("hotel_pastel", 3.4, 3.2),
    ("hospital_panel", 3.6, 3.6),
    ("shop_glass", 5.0, 4.5),
    ("shop_brick", 5.0, 4.5),
    ("garage_door", 5.0, 4.5),
]


def weathered(base, amount=0.12, streak=0.10):
    n = fbm(S, S, 40, 5)
    st = stretch_noise(S, S, 2.0, 60.0)
    shade = 1.0 + (n - 0.5) * 2 * amount - np.clip(st - 0.55, 0, 1) * streak * 2.2
    return np.clip(base[None, None, :] * shade[:, :, None], 0, 1)


def glass_fill(img, mask, x0, y0, x1, y1, top, bottom, blinds=False, curtain=None):
    xa, xb, ya, yb = int(x0 * S), int(x1 * S), int(y0 * S), int(y1 * S)
    h = max(yb - ya, 1)
    t = (np.arange(h) / h)[:, None, None]
    g = top * (1 - t) + bottom * t
    region = np.repeat(g, xb - xa, axis=1)
    # subtle reflection streak (diagonal) and interior hint
    yy, xx = np.mgrid[0:h, 0:xb - xa]
    diag = np.clip(1.0 - np.abs(((xx + yy * 0.6) % 180) - 90) / 90.0, 0, 1) ** 6
    region = region + diag[:, :, None] * 0.05
    if blinds:
        lines = ((yy // 6) % 2 == 0)[:, :, None]
        region = np.where(lines & (yy[:, :, None] < h * 0.35), region * 0.75 + 0.12, region)
    if curtain is not None:
        cw = int((xb - xa) * 0.22)
        region[:, :cw] = region[:, :cw] * 0.4 + curtain * 0.6
        region[:, -cw:] = region[:, -cw:] * 0.4 + curtain * 0.6
    img[ya:yb, xa:xb] = np.clip(region, 0, 1)
    mask[ya:yb, xa:xb] = 1.0


def facade(style):
    img = np.zeros((S, S, 3))
    mask = np.zeros((S, S))
    sky_top, sky_bot = col("#8fb3cf"), col("#2d4a63")
    if style in ("glass_teal", "glass_dark"):
        if style == "glass_teal":
            top, bot, frame = col("#7fb4c0"), col("#1f4c58"), col("#3c4448")
        else:
            top, bot, frame = col("#5d6c7c"), col("#141b24"), col("#22272c")
        img[:] = frame
        glass_fill(img, mask, 0.012, 0.0, 0.988, 0.80, top, bot)
        # spandrel panel (opaque) at slab
        fill(img, 0.0, 0.80, 1.0, 1.0, bot * 0.55 + frame * 0.45, S)
        fill(img, 0.0, 0.80, 1.0, 0.815, frame * 1.2, S)
        # vertical mullion centre
        fill(img, 0.494, 0.0, 0.506, 0.80, frame, S)
        mask[:, int(0.494 * S):int(0.506 * S)] = 0
        img = img * (0.96 + 0.08 * fbm(S, S, 80, 3)[:, :, None])
    elif style == "office_ribbon":
        img[:] = weathered(col("#c9c4b8"), 0.08, 0.08)
        glass_fill(img, mask, 0.0, 0.10, 1.0, 0.66, col("#86a5b8"), col("#23394a"), blinds=True)
        for x in (0.0, 0.5):
            fill(img, x - 0.006, 0.10, x + 0.006, 0.66, col("#5a5e60"), S)
            mask[int(0.10 * S):int(0.66 * S), max(int((x - 0.006) * S), 0):int((x + 0.006) * S)] = 0
        fill(img, 0.0, 0.66, 1.0, 0.68, col("#8d8a84"), S)
    elif style == "office_stone":
        img[:] = weathered(col("#d8cdb6"), 0.10, 0.12)
        fill(img, 0.20, 0.16, 0.80, 0.74, col("#4e4a44"), S)
        glass_fill(img, mask, 0.225, 0.18, 0.775, 0.72, sky_top, sky_bot, blinds=True)
        fill(img, 0.494, 0.18, 0.506, 0.72, col("#4e4a44"), S)
        mask[int(0.18 * S):int(0.72 * S), int(0.494 * S):int(0.506 * S)] = 0
        fill(img, 0.17, 0.74, 0.83, 0.775, col("#efe6d2"), S)  # sill
        fill(img, 0.0, 0.94, 1.0, 1.0, col("#c4b89f"), S)      # cornice band
    elif style == "apt_brick":
        base = np.zeros((S, S, 3))
        bh, bw = 11, 34
        yy, xx = np.mgrid[0:S, 0:S]
        row = yy // bh
        off = (row % 2) * (bw // 2)
        bid = ((xx + off) // bw) + row * 97
        hv = (np.sin(bid * 12.9898) * 43758.5453) % 1.0
        brick = col("#8e4a36")[None, None, :] * (0.78 + 0.35 * hv[:, :, None])
        mortar = ((yy % bh) < 2) | (((xx + off) % bw) < 2)
        base = np.where(mortar[:, :, None], col("#b9ad9c")[None, None, :], brick)
        img[:] = np.clip(base * (0.9 + 0.2 * fbm(S, S, 50, 4)[:, :, None]), 0, 1)
        fill(img, 0.24, 0.14, 0.76, 0.76, col("#ece8e0"), S)
        glass_fill(img, mask, 0.27, 0.17, 0.73, 0.73, sky_top, sky_bot, curtain=col("#d8c9a8"))
        fill(img, 0.27, 0.43, 0.73, 0.455, col("#ece8e0"), S)
        mask[int(0.43 * S):int(0.455 * S), int(0.27 * S):int(0.73 * S)] = 0
        fill(img, 0.22, 0.76, 0.78, 0.80, col("#cfc8bb"), S)
        fill(img, 0.22, 0.10, 0.78, 0.14, col("#a89c8a"), S)
    elif style == "apt_stucco_balcony":
        img[:] = weathered(col("#e3d2b4"), 0.07, 0.10)
        fill(img, 0.14, 0.08, 0.86, 0.94, col("#6d6559"), S)
        glass_fill(img, mask, 0.16, 0.10, 0.84, 0.94, col("#9cb6c6"), col("#2b3e4d"), curtain=col("#efe7d6"))
        fill(img, 0.494, 0.10, 0.506, 0.94, col("#6d6559"), S)
        # railing
        for i in range(0, 15):
            x = 0.05 + i * 0.065
            fill(img, x, 0.62, x + 0.012, 0.94, col("#2d2d2d"), S)
            mask[int(0.62 * S):int(0.94 * S), int(x * S):int((x + 0.012) * S)] = 0
        fill(img, 0.03, 0.60, 0.97, 0.625, col("#2d2d2d"), S)
        mask[int(0.60 * S):int(0.625 * S), :] = 0
        fill(img, 0.0, 0.94, 1.0, 1.0, col("#f2eadb"), S)
        mask[int(0.94 * S):, :] = 0
    elif style == "apt_modern":
        img[:] = weathered(col("#f1f1ee"), 0.05, 0.06)
        fill(img, 0.06, 0.12, 0.94, 0.86, col("#2a2c2e"), S)
        glass_fill(img, mask, 0.075, 0.135, 0.925, 0.845, col("#a7bfcf"), col("#30475a"))
        fill(img, 0.62, 0.135, 0.635, 0.845, col("#2a2c2e"), S)
        mask[int(0.135 * S):int(0.845 * S), int(0.62 * S):int(0.635 * S)] = 0
        fill(img, 0.0, 0.88, 1.0, 1.0, col("#d9d6cf"), S)
        mask[int(0.88 * S):, :] = 0
    elif style == "villa_shutters":
        img[:] = weathered(col("#efe3c8"), 0.07, 0.05)
        fill(img, 0.30, 0.18, 0.70, 0.78, col("#ffffff"), S)
        glass_fill(img, mask, 0.32, 0.20, 0.68, 0.76, sky_top, sky_bot, curtain=col("#f4efe4"))
        fill(img, 0.494, 0.20, 0.506, 0.76, col("#ffffff"), S)
        mask[int(0.20 * S):int(0.76 * S), int(0.494 * S):int(0.506 * S)] = 0
        sh = col("#3f6f6a")
        for x0 in (0.14, 0.70):
            fill(img, x0, 0.18, x0 + 0.16, 0.78, sh, S)
            for k in range(14):
                y = 0.20 + k * 0.04
                fill(img, x0 + 0.01, y, x0 + 0.15, y + 0.012, sh * 0.7, S)
        fill(img, 0.28, 0.78, 0.72, 0.81, col("#d8c7a5"), S)
    elif style == "villa_glass":
        img[:] = weathered(col("#f6f4ef"), 0.04, 0.03)
        fill(img, 0.03, 0.06, 0.97, 0.92, col("#1d1f22"), S)
        glass_fill(img, mask, 0.04, 0.07, 0.96, 0.91, col("#b8d0de"), col("#3a5568"))
        for x in (0.33, 0.66):
            fill(img, x - 0.006, 0.07, x + 0.006, 0.91, col("#1d1f22"), S)
            mask[int(0.07 * S):int(0.91 * S), int((x - 0.006) * S):int((x + 0.006) * S)] = 0
        fill(img, 0.0, 0.92, 1.0, 1.0, col("#e8e4dc"), S)
        mask[int(0.92 * S):, :] = 0
    elif style == "industrial_metal":
        xx = np.arange(S)[None, :]
        corr = 0.85 + 0.15 * np.sin(xx / S * 2 * np.pi * 24)
        base = col("#8b949a")[None, None, :] * corr[:, :, None]
        rust = np.clip(stretch_noise(S, S, 3, 40) - 0.6, 0, 1)[:, :, None] * 2.0
        img[:] = np.clip(base * (0.92 + 0.15 * fbm(S, S, 60, 4)[:, :, None]) * (1 - rust * 0.35)
                         + rust * col("#7a4a2a") * 0.35, 0, 1)
        fill(img, 0.0, 0.05, 1.0, 0.20, col("#3a4248"), S)
        glass_fill(img, mask, 0.02, 0.06, 0.98, 0.19, col("#c7d3d8"), col("#7c8c94"))
    elif style == "warehouse_brick":
        yy, xx = np.mgrid[0:S, 0:S]
        bh, bw = 9, 28
        row = yy // bh
        off = (row % 2) * (bw // 2)
        bid = ((xx + off) // bw) + row * 131
        hv = (np.sin(bid * 7.233) * 9631.77) % 1.0
        brick = col("#6f4334")[None, None, :] * (0.75 + 0.4 * hv[:, :, None])
        mortar = ((yy % bh) < 2) | (((xx + off) % bw) < 2)
        img[:] = np.where(mortar[:, :, None], col("#8e8478")[None, None, :], brick)
        img *= (0.85 + 0.25 * fbm(S, S, 50, 4))[:, :, None]
        fill(img, 0.22, 0.12, 0.78, 0.52, col("#3b3631"), S)
        glass_fill(img, mask, 0.24, 0.14, 0.76, 0.50, col("#9aa9ae"), col("#3e4b50"))
        for x in (0.37, 0.5, 0.63):
            fill(img, x - 0.005, 0.14, x + 0.005, 0.50, col("#3b3631"), S)
            mask[int(0.14 * S):int(0.50 * S), int((x - 0.005) * S):int((x + 0.005) * S)] = 0
        fill(img, 0.24, 0.31, 0.76, 0.32, col("#3b3631"), S)
        mask[int(0.31 * S):int(0.32 * S), :] = 0
    elif style == "hotel_pastel":
        img[:] = weathered(col("#f0c9b0"), 0.06, 0.06)
        fill(img, 0.20, 0.08, 0.80, 0.94, col("#ffffff"), S)
        glass_fill(img, mask, 0.22, 0.10, 0.78, 0.94, col("#a6c8d6"), col("#2f4c5c"), curtain=col("#f7f0e2"))
        fill(img, 0.0, 0.66, 1.0, 0.69, col("#ffffff"), S)
        for i in range(12):
            x = 0.03 + i * 0.085
            fill(img, x, 0.69, x + 0.012, 0.94, col("#ffffff"), S)
            mask[int(0.69 * S):int(0.94 * S), int(x * S):int((x + 0.012) * S)] = 0
        mask[int(0.66 * S):int(0.69 * S), :] = 0
        fill(img, 0.0, 0.94, 1.0, 1.0, col("#e6b89c"), S)
        mask[int(0.94 * S):, :] = 0
    elif style == "hospital_panel":
        img[:] = weathered(col("#eef0f1"), 0.04, 0.05)
        for y in (0.0, 0.5):
            fill(img, 0.0, y + 0.495, 1.0, y + 0.505, col("#c5c9cc"), S)
        fill(img, 0.0, 0.22, 1.0, 0.62, col("#3a4650"), S)
        glass_fill(img, mask, 0.0, 0.23, 1.0, 0.61, col("#9ec2d8"), col("#26506b"), blinds=True)
        for x in (0.25, 0.5, 0.75, 1.0):
            fill(img, x - 0.006, 0.23, x + 0.006, 0.61, col("#3a4650"), S)
            mask[int(0.23 * S):int(0.61 * S), max(int((x - 0.006) * S), 0):min(int((x + 0.006) * S), S)] = 0
    elif style == "shop_glass":
        img[:] = weathered(col("#2c2f33"), 0.05, 0.04)
        fill(img, 0.0, 0.0, 1.0, 0.22, col("#1b1d20"), S)  # sign fascia
        glass_fill(img, mask, 0.03, 0.26, 0.97, 0.96, col("#b3c6d2"), col("#43505a"))
        fill(img, 0.68, 0.26, 0.70, 0.96, col("#2c2f33"), S)
        mask[int(0.26 * S):int(0.96 * S), int(0.68 * S):int(0.70 * S)] = 0
        fill(img, 0.0, 0.96, 1.0, 1.0, col("#55595e"), S)
        mask[int(0.96 * S):, :] = 0
        # door handle
        fill(img, 0.715, 0.58, 0.725, 0.70, col("#c0c4c8"), S)
    elif style == "shop_brick":
        yy, xx = np.mgrid[0:S, 0:S]
        bh, bw = 9, 30
        row = yy // bh
        off = (row % 2) * (bw // 2)
        bid = ((xx + off) // bw) + row * 71
        hv = (np.sin(bid * 3.719) * 1231.77) % 1.0
        brick = col("#7c3f2f")[None, None, :] * (0.8 + 0.35 * hv[:, :, None])
        mortar = ((yy % bh) < 2) | (((xx + off) % bw) < 2)
        img[:] = np.where(mortar[:, :, None], col("#a99d8c")[None, None, :], brick)
        fill(img, 0.0, 0.0, 1.0, 0.22, col("#173d36"), S)
        fill(img, 0.06, 0.28, 0.60, 0.80, col("#173d36"), S)
        glass_fill(img, mask, 0.08, 0.30, 0.58, 0.78, col("#c4d2d8"), col("#4f5d63"))
        fill(img, 0.68, 0.28, 0.94, 1.0, col("#173d36"), S)
        glass_fill(img, mask, 0.70, 0.30, 0.92, 0.62, col("#c4d2d8"), col("#4f5d63"))
        fill(img, 0.70, 0.64, 0.92, 1.0, col("#5b3a26"), S)
    elif style == "garage_door":
        img[:] = weathered(col("#b7b2a8"), 0.06, 0.1)
        fill(img, 0.0, 0.0, 1.0, 0.20, col("#2b2e31"), S)
        fill(img, 0.08, 0.26, 0.92, 1.0, col("#5f6468"), S)
        for k in range(26):
            y = 0.27 + k * 0.028
            fill(img, 0.09, y, 0.91, y + 0.006, col("#44484c"), S)
        fill(img, 0.09, 0.28, 0.91, 0.36, col("#8e9a9f"), S)
        glass_fill(img, mask, 0.12, 0.29, 0.88, 0.35, col("#c9d6dc"), col("#8b9aa1"))
    return np.clip(img, 0, 1), mask


def gen_facades():
    layers = []
    for name, _, _ in FACADE_STYLES:
        rgb, mask = facade(name)
        layers.append(np.dstack([rgb, mask]))
    strip = np.concatenate(layers, axis=0)
    Image.fromarray(to_u8(strip), "RGBA").save(os.path.join(OUT, "facades.png"), optimize=True)
    write_import_array("facades.png", len(layers))
    print("facades.png", strip.shape)


# ------------------------------------------------------------------- ground
G = 512


def gen_ground():
    L = []
    # 0 grass
    n1, n2, n3 = fbm(G, G, 60, 5), fbm(G, G, 8, 3), tnoise(G, G, 0.8)
    grass = col("#4f7a2e") * 0.6 + col("#7a9a3c") * 0.4
    g = grass[None, None, :] * (0.75 + 0.45 * n1[:, :, None]) * (0.85 + 0.3 * n3[:, :, None])
    dry = np.clip(n2 - 0.62, 0, 1)[:, :, None] * 2.5
    g = g * (1 - dry * 0.5) + col("#a39256") * dry * 0.5
    L.append((g, 0.92 + 0.0 * n1))
    # 1 sand
    n1, n2 = fbm(G, G, 40, 5), tnoise(G, G, 0.7)
    yy = np.arange(G)[:, None]
    ripple = 0.5 + 0.5 * np.sin(yy / G * 2 * np.pi * 18 + fbm(G, G, 30, 3) * 6)
    s = col("#dcc79a")[None, None, :] * (0.88 + 0.16 * n1[:, :, None] + 0.06 * ripple[:, :, None]) * (0.92 + 0.12 * n2[:, :, None])
    L.append((s, np.full((G, G), 0.95)))
    # 2 rock: voronoi fractured stone with per-plate tone, fine grain and dark cracks
    rr = np.random.default_rng(23)
    pts = rr.uniform(0, G, (46, 2))
    tone = rr.uniform(0.78, 1.16, 46)
    yy2, xx2 = np.mgrid[0:G, 0:G].astype(np.float32)
    xx2 = xx2 + (fbm(G, G, 40, 4) - 0.5) * 70.0
    yy2 = yy2 + (fbm(G, G, 40, 4) - 0.5) * 70.0
    f1 = np.full((G, G), 1e9, np.float32)
    f2 = np.full((G, G), 1e9, np.float32)
    cid = np.zeros((G, G), np.int32)
    for i, (px, py) in enumerate(pts):
        for ox in (-G, 0, G):
            for oy in (-G, 0, G):
                dd = np.hypot(xx2 - (px + ox), yy2 - (py + oy))
                closer = dd < f1
                f2 = np.where(closer, f1, np.minimum(f2, dd))
                cid = np.where(closer, i, cid)
                f1 = np.where(closer, dd, f1)
    edge = f2 - f1
    n1, n2 = fbm(G, G, 50, 6), fbm(G, G, 12, 4)
    warp = fbm(G, G, 20, 3)
    r = col("#7f776b")[None, None, :] * tone[cid][:, :, None] * (0.72 + 0.4 * n1[:, :, None]) * (0.86 + 0.22 * n2[:, :, None])
    crack = np.clip(1.0 - (edge + warp * 6.0 - 3.0) / 6.0, 0, 1) ** 3
    crack *= np.clip(fbm(G, G, 35, 3) * 1.8 - 0.35, 0, 1)
    lip = np.clip(1.0 - np.abs(edge - 9.0) / 5.0, 0, 1) * 0.08
    strata = 0.93 + 0.07 * np.sin(yy2 / G * 2 * np.pi * 9 + warp * 4.0)
    r = r * (1 - crack[:, :, None] * 0.6) * (1 + lip[:, :, None]) * strata[:, :, None]
    L.append((np.clip(r, 0, 1), np.full((G, G), 0.86)))
    # 3 dirt
    n1, n2 = fbm(G, G, 40, 5), tnoise(G, G, 1.2)
    d = col("#6e5238")[None, None, :] * (0.75 + 0.4 * n1[:, :, None])
    peb = (n2 > 0.78)[:, :, None]
    d = np.where(peb, d * 1.35 + 0.05, d)
    L.append((d, np.full((G, G), 0.93)))
    # 4 sidewalk slabs (512px = 3m -> 2x2 slabs)
    n1, n2 = fbm(G, G, 30, 5), tnoise(G, G, 0.8)
    sw = col("#b8b3aa")[None, None, :] * (0.88 + 0.14 * n1[:, :, None] + 0.05 * n2[:, :, None])
    yy, xx = np.mgrid[0:G, 0:G]
    joint = ((xx % 256) < 3) | ((yy % 256) < 3)
    sw = np.where(joint[:, :, None], sw * 0.62, sw)
    slab = (xx // 256) + (yy // 256) * 2
    sw = sw * (0.96 + 0.06 * ((np.sin(slab * 12.3) * 77.7) % 1.0))[:, :, None]
    stains = np.clip(fbm(G, G, 25, 4) - 0.68, 0, 1)[:, :, None] * 1.6
    sw = sw * (1 - stains * 0.45)
    L.append((sw, 0.86 - stains[:, :, 0] * 0.2))
    # 5 plaza pavers
    n1 = fbm(G, G, 30, 4)
    bw_, bh_ = 64, 32
    row = yy // bh_
    off = (row % 2) * (bw_ // 2)
    bid = ((xx + off) // bw_) + row * 37
    hv = (np.sin(bid * 4.123) * 3123.1) % 1.0
    pav = (col("#c9b79c") * 0.7 + col("#a59584") * 0.3)[None, None, :] * (0.82 + 0.3 * hv[:, :, None]) * (0.9 + 0.15 * n1[:, :, None])
    jj = ((yy % bh_) < 2) | (((xx + off) % bw_) < 2)
    pav = np.where(jj[:, :, None], pav * 0.55, pav)
    L.append((pav, np.full((G, G), 0.8)))
    # 6 concrete (lots, industrial yards, parking)
    n1, n2 = fbm(G, G, 50, 6), tnoise(G, G, 0.6)
    c = col("#9d9a94")[None, None, :] * (0.82 + 0.25 * n1[:, :, None] + 0.04 * n2[:, :, None])
    seam = ((xx % 512) < 2) | ((yy % 512) < 2)
    c = np.where(seam[:, :, None], c * 0.7, c)
    oil = np.clip(fbm(G, G, 18, 3) - 0.7, 0, 1)[:, :, None] * 2
    c = c * (1 - oil * 0.5)
    L.append((c, 0.85 - oil[:, :, 0] * 0.4))
    # 7 roof gravel / membrane
    n1, n2 = fbm(G, G, 40, 4), tnoise(G, G, 0.9)
    rf = col("#7e7b76")[None, None, :] * (0.8 + 0.25 * n1[:, :, None]) * (0.8 + 0.4 * n2[:, :, None])
    L.append((rf, np.full((G, G), 0.95)))
    # 8 terracotta roof tiles
    n1 = fbm(G, G, 40, 4)
    rowh = 48
    row = yy // rowh
    off = (row % 2) * 32
    wave = 0.5 + 0.5 * np.cos(((xx + off) % 64) / 64.0 * 2 * np.pi)
    edge = ((yy % rowh) / rowh)
    tile = col("#b5552f")[None, None, :] * (0.55 + 0.45 * wave[:, :, None]) * (0.75 + 0.35 * edge[:, :, None])
    tile = tile * (0.85 + 0.3 * n1[:, :, None])
    L.append((tile, np.full((G, G), 0.8)))
    # 9 wood deck (boardwalk / piers)
    n1 = stretch_noise(G, G, 60, 2)
    plank = xx // 64
    hv = (np.sin(plank * 9.17) * 413.3) % 1.0
    wd = col("#8a6a48")[None, None, :] * (0.7 + 0.3 * hv[:, :, None]) * (0.8 + 0.35 * n1[:, :, None])
    gap = (xx % 64) < 3
    wd = np.where(gap[:, :, None], wd * 0.3, wd)
    L.append((wd, np.full((G, G), 0.85)))

    layers = [np.dstack([np.clip(rgb, 0, 1), np.clip(rough, 0, 1)]) for rgb, rough in L]
    strip = np.concatenate(layers, axis=0)
    Image.fromarray(to_u8(strip), "RGBA").save(os.path.join(OUT, "ground.png"), optimize=True)
    write_import_array("ground.png", len(layers))
    print("ground.png", strip.shape)


def gen_asphalt():
    A = 512
    n1, n2, n3 = fbm(A, A, 70, 6), tnoise(A, A, 0.7), tnoise(A, A, 1.6)
    base = col("#3a3b3d")[None, None, :] * (0.78 + 0.32 * n1[:, :, None])
    agg = (n2 - 0.5)[:, :, None] * 0.35 + (n3 > 0.7)[:, :, None] * 0.12
    a = base * (1.0 + agg)
    patch = (fbm(A, A, 90, 3) > 0.72)[:, :, None]
    a = np.where(patch, a * 0.78, a)
    cr = stretch_noise(A, A, 2, 40)
    cracks = np.clip(0.02 - np.abs(cr - 0.5), 0, 1)[:, :, None] * 30
    cr2 = stretch_noise(A, A, 40, 2)
    cracks += np.clip(0.015 - np.abs(cr2 - 0.5), 0, 1)[:, :, None] * 30
    a = a * (1 - np.clip(cracks, 0, 0.8))
    oil = np.clip(fbm(A, A, 30, 4) - 0.72, 0, 1) * 2.5
    a = a * (1 - oil[:, :, None] * 0.4)
    rough = np.clip(0.88 - oil * 0.35 + (n2 - 0.5) * 0.06, 0, 1)
    save_rgba(os.path.join(OUT, "asphalt.png"), np.clip(a, 0, 1), rough)
    write_import_texture("asphalt.png")
    print("asphalt.png")


# ------------------------------------------------------------------ foliage
def supersample_canvas(w, h, k=2):
    im = Image.new("RGBA", (w * k, h * k), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im), k


def leaf(draw, cx, cy, length, width, ang, color, k):
    pts = []
    for i in range(16):
        t = i / 15.0
        x = t * length
        y = math.sin(t * math.pi) * width * 0.5
        pts.append((x, y))
    for i in range(15, -1, -1):
        t = i / 15.0
        pts.append((t * length, -math.sin(t * math.pi) * width * 0.5))
    ca, sa = math.cos(ang), math.sin(ang)
    poly = [((cx + p[0] * ca - p[1] * sa) * k, (cy + p[0] * sa + p[1] * ca) * k) for p in pts]
    draw.polygon(poly, fill=color)


def gen_foliage():
    W = 1024
    out = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    r = np.random.default_rng(77)

    # broadleaf cluster 512x512 at (0,0)
    im, dr, k = supersample_canvas(512, 512)
    for i in range(1700):
        a = r.uniform(0, 2 * math.pi)
        rad = 230 * math.sqrt(r.uniform(0, 1)) * (0.85 + 0.15 * math.sin(a * 5))
        cx, cy = 256 + math.cos(a) * rad, 256 + math.sin(a) * rad * 0.92
        shade = 0.45 + 0.55 * (1 - (cy / 512)) * 0.6 + r.uniform(-0.12, 0.18)
        base = np.array([0.20, 0.38, 0.12]) * shade + np.array([0.06, 0.05, 0.0]) * r.uniform(0, 1)
        c = tuple(int(255 * min(max(v, 0), 1)) for v in base) + (255,)
        leaf(dr, cx, cy, r.uniform(16, 28), r.uniform(8, 13), r.uniform(0, 2 * math.pi), c, k)
    out.paste(im.resize((512, 512), Image.LANCZOS), (0, 0))

    # palm frond 512x256 at (512,0): stem left->right
    im, dr, k = supersample_canvas(512, 256)
    stem_c = (96, 110, 52, 255)
    pts = [(10 + t * 490, 128 + math.sin(t * 2.2) * 18 * t) for t in np.linspace(0, 1, 40)]
    dr.line([(p[0] * k, p[1] * k) for p in pts], fill=stem_c, width=5 * k)
    for i, p in enumerate(pts[2:]):
        t = (i + 2) / 40.0
        ln = 110 * math.sin(min(t, 0.97) * math.pi) ** 0.6 + 8
        for side in (-1, 1):
            ang = side * (1.05 - 0.25 * t) + 0.15
            g = 0.75 + r.uniform(-0.1, 0.1)
            c = (int(70 * g), int(125 * g), int(45 * g), 255)
            leaf(dr, p[0], p[1], ln, 9, ang + 0.1 * side, c, k)
    out.paste(im.resize((512, 256), Image.LANCZOS), (512, 0))

    # fir/pine branch spray 512x256 at (512,256): twig base at the left, tip at the right
    im, dr, k = supersample_canvas(512, 256)
    def needles(px, py, ang, n_len, g):
        for side in (-1, 1):
            na = ang + side * r.uniform(0.45, 1.1)
            ln = n_len * r.uniform(0.75, 1.15)
            c = (int(26 * g), int(58 * g), int(36 * g), 255)
            dr.line([(px * k, py * k), ((px + math.cos(na) * ln) * k, (py + math.sin(na) * ln) * k)], fill=c, width=2 * k)
    for t in np.linspace(0, 1, 120):
        px, py = 8 + t * 490, 128 + math.sin(t * 3.0) * 4
        needles(px, py, 0.0, 13 * (1 - t * 0.5), r.uniform(0.7, 1.05))
    for i in range(64):
        t = r.uniform(0.0, 0.92)
        x0, y0 = 8 + t * 490, 128
        half = 108 * (1 - t) ** 0.85 + 10
        side = -1 if i % 2 == 0 else 1
        ang = side * r.uniform(0.55, 1.05)
        ln = min(half / max(abs(math.sin(ang)), 0.35), 160) * r.uniform(0.75, 1.0)
        x1, y1 = x0 + math.cos(ang) * ln, y0 + math.sin(ang) * ln
        dr.line([(x0 * k, y0 * k), (x1 * k, y1 * k)], fill=(52, 46, 30, 255), width=2 * k)
        steps = max(6, int(ln / 5))
        for s2 in np.linspace(0.05, 1, steps):
            g = r.uniform(0.62, 1.0) * (0.85 + 0.3 * s2)
            needles(x0 + (x1 - x0) * s2, y0 + (y1 - y0) * s2, ang, 11 * (1.1 - 0.4 * s2), g)
    out.paste(im.resize((512, 256), Image.LANCZOS), (512, 256))

    # dense bush 512x256 at (0,512)
    im, dr, k = supersample_canvas(512, 256)
    for i in range(2200):
        cx, cy = r.uniform(0, 512), r.uniform(10, 256)
        sh = 0.5 + 0.5 * (1 - cy / 256) + r.uniform(-0.15, 0.15)
        c = (int(45 * sh), int(88 * sh), int(36 * sh), 255)
        leaf(dr, cx, cy, r.uniform(10, 18), r.uniform(6, 9), r.uniform(0, 6.28), c, k)
    out.paste(im.resize((512, 256), Image.LANCZOS), (0, 512))

    # grass tuft 256x256 at (512,512)
    im, dr, k = supersample_canvas(256, 256)
    for i in range(140):
        x0 = 128 + r.normal(0, 40)
        h = r.uniform(120, 240)
        bend = r.uniform(-40, 40)
        g = r.uniform(0.6, 1.1)
        c = (int(80 * g), int(120 * g), int(50 * g), 255)
        pts = [((x0 + bend * (t ** 2)) * k, (256 - h * t) * k) for t in np.linspace(0, 1, 8)]
        dr.line(pts, fill=c, width=3 * k)
    out.paste(im.resize((256, 256), Image.LANCZOS), (512, 512))

    # flowering bush (bougainvillea) 256x256 at (768,512)
    im, dr, k = supersample_canvas(256, 256)
    for i in range(700):
        cx, cy = r.uniform(10, 246), r.uniform(10, 246)
        if r.uniform() < 0.45:
            c = (int(r.uniform(190, 240)), int(r.uniform(40, 80)), int(r.uniform(120, 170)), 255)
            dr.ellipse([(cx - 5) * k, (cy - 5) * k, (cx + 5) * k, (cy + 5) * k], fill=c)
        else:
            sh = r.uniform(0.6, 1.0)
            leaf(dr, cx, cy, 14, 8, r.uniform(0, 6.28), (int(50 * sh), int(95 * sh), int(40 * sh), 255), k)
    out.paste(im.resize((256, 256), Image.LANCZOS), (768, 512))

    # dry weeds 512x256 at (0,768)
    im, dr, k = supersample_canvas(512, 256)
    for i in range(260):
        x0 = r.uniform(0, 512)
        h = r.uniform(60, 220)
        bend = r.uniform(-30, 30)
        g = r.uniform(0.7, 1.1)
        c = (int(150 * g), int(140 * g), int(80 * g), 255)
        pts = [((x0 + bend * (t ** 2)) * k, (256 - h * t) * k) for t in np.linspace(0, 1, 6)]
        dr.line(pts, fill=c, width=2 * k)
    out.paste(im.resize((512, 256), Image.LANCZOS), (0, 768))

    # broadleaf tree impostor 256x256 at (512,768)
    im, dr, k = supersample_canvas(256, 256)
    dr.polygon([(122 * k, 256 * k), (134 * k, 256 * k), (131 * k, 120 * k), (125 * k, 120 * k)], fill=(70, 52, 38, 255))
    for i in range(900):
        a = r.uniform(0, 6.28)
        rad = 100 * math.sqrt(r.uniform())
        cx, cy = 128 + math.cos(a) * rad, 100 + math.sin(a) * rad * 0.8
        sh = 0.45 + 0.6 * (1 - cy / 200) + r.uniform(-0.1, 0.1)
        leaf(dr, cx, cy, 10, 6, r.uniform(0, 6.28), (int(48 * sh), int(90 * sh), int(32 * sh), 255), k)
    out.paste(im.resize((256, 256), Image.LANCZOS), (512, 768))

    # palm impostor 256x256 at (768,768)
    im, dr, k = supersample_canvas(256, 256)
    trunk = [((128 + 18 * math.sin(t * 1.4)) * k, (256 - 190 * t) * k) for t in np.linspace(0, 1, 20)]
    dr.line(trunk, fill=(122, 100, 74, 255), width=9 * k)
    top = (128 + 18 * math.sin(1.4), 66)
    for j in range(11):
        ang = -math.pi + j * (math.pi / 10) + r.uniform(-0.1, 0.1)
        for t in np.linspace(0, 1, 14):
            px = top[0] + math.cos(ang) * 95 * t
            py = top[1] + math.sin(ang) * 40 * t + 55 * t * t
            leaf(dr, px, py, 16, 6, ang + 1.2, (66, 118, 44, 255), k)
            leaf(dr, px, py, 16, 6, ang - 1.2, (60, 108, 40, 255), k)
    out.paste(im.resize((256, 256), Image.LANCZOS), (768, 768))

    # fix transparent texel colours (avoid dark fringes in mipmaps)
    arr = np.array(out).astype(np.float32)
    a = arr[:, :, 3:4] / 255.0
    blurred = np.array(Image.fromarray(arr[:, :, :3].astype(np.uint8)).filter(ImageFilter.GaussianBlur(6))).astype(np.float32)
    arr[:, :, :3] = np.where(a > 0.02, arr[:, :, :3], blurred * 1.0 + 0 * a)
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA").save(os.path.join(OUT, "foliage.png"), optimize=True)
    write_import_texture("foliage.png")
    print("foliage.png")


def gen_bark():
    B = 256
    yy, xx = np.mgrid[0:B, 0:B]
    out = np.zeros((B, B, 3))
    # left half: palm trunk rings
    ring = 0.55 + 0.45 * np.abs(np.sin(yy / B * np.pi * 10))
    fib = stretch_noise(B, B, 1.5, 12)
    palm = col("#8b7458")[None, None, :] * ring[:, :, None] * (0.8 + 0.35 * fib[:, :, None])
    # right half: bark with fissures
    fis = stretch_noise(B, B, 4, 50)
    bark = col("#5e4a3a")[None, None, :] * (0.6 + 0.6 * fis[:, :, None])
    bark *= (0.8 + 0.3 * fbm(B, B, 20, 4))[:, :, None]
    out = np.where((xx < B // 2)[:, :, None], palm, bark)
    save_rgba(os.path.join(OUT, "bark.png"), np.clip(out, 0, 1))
    write_import_texture("bark.png")
    print("bark.png")


# ------------------------------------------------------------------- faces
def gen_faces():
    W = 512
    cell = 128
    k = 4
    big = Image.new("RGBA", (W * k, W * k), (0, 0, 0, 0))
    dr = ImageDraw.Draw(big)
    r = np.random.default_rng(5)
    iris_cols = [(70, 45, 25), (40, 28, 18), (60, 100, 150), (70, 110, 70), (110, 80, 40)]
    brow_cols = [(25, 20, 18), (60, 40, 25), (120, 90, 55), (40, 30, 24), (140, 135, 130)]
    for idx in range(16):
        ox, oy = (idx % 4) * cell, (idx // 4) * cell
        fem = idx % 2 == 1
        iris = iris_cols[idx % len(iris_cols)]
        brow = brow_cols[(idx * 3) % len(brow_cols)]

        def E(x0, y0, x1, y1, fillc):
            dr.ellipse([(ox + x0) * k, (oy + y0) * k, (ox + x1) * k, (oy + y1) * k], fill=fillc)

        # face features in a 128px cell; face spans the cell
        ey = 54 + r.uniform(-2, 2)
        sep = 22 + r.uniform(-2, 2)
        ew = 9.5 if fem else 9.0
        for s in (-1, 1):
            cx = 64 + s * sep
            E(cx - ew - 1.5, ey - 6.5, cx + ew + 1.5, ey + 6.0, (40, 25, 20, 70))  # socket shade
            E(cx - ew, ey - 4.2, cx + ew, ey + 4.2, (236, 230, 222, 255))
            E(cx - 4.3, ey - 4.3, cx + 4.3, ey + 4.3, iris + (255,))
            E(cx - 1.9, ey - 1.9, cx + 1.9, ey + 1.9, (12, 10, 10, 255))
            E(cx + 1.0, ey - 2.6, cx + 2.4, ey - 1.2, (255, 255, 255, 220))
            # upper lid line
            lid = [((cx - ew - 1) * k + ox * k, (ey - 2.5) * k + oy * k), ((cx) * k + ox * k, (ey - 5.2) * k + oy * k),
                   ((cx + ew + 1) * k + ox * k, (ey - 2.5) * k + oy * k)]
            dr.line(lid, fill=(30, 20, 18, 255), width=int((2.2 if fem else 1.6) * k))
            # brows
            bt = 3.2 if not fem else 2.2
            by = ey - 12 - r.uniform(0, 2)
            brow_pts = [((cx - 11 * s * -1 if False else cx - 11) * k + ox * k, (by + 2) * k + oy * k),
                        (cx * k + ox * k, (by - 1.5) * k + oy * k), ((cx + 11) * k + ox * k, (by + 1.5) * k + oy * k)]
            dr.line(brow_pts, fill=brow + (235,), width=int(bt * k))
        # nose shading
        E(58, 76, 63, 80, (60, 35, 30, 110))
        E(65, 76, 70, 80, (60, 35, 30, 110))
        E(60, 60, 68, 78, (255, 240, 230, 28))
        # mouth
        my = 94 + r.uniform(-2, 2)
        mw = 13 if fem else 14
        lip = (150, 60, 62) if fem else (120, 66, 60)
        E(64 - mw, my - 3.6, 64 + mw, my + 1.0, lip + (170 if fem else 120,))
        E(64 - mw + 2, my - 0.5, 64 + mw - 2, my + 5.0, (lip[0] + 20, lip[1] + 10, lip[2] + 10, 150 if fem else 100))
        dr.line([((64 - mw) * k + ox * k, my * k + oy * k), ((64 + mw) * k + ox * k, my * k + oy * k)],
                fill=(70, 30, 30, 200), width=int(1.3 * k))
        # facial hair for some masculine faces
        if not fem and idx % 4 in (0, 2) and idx > 3:
            for i in range(900):
                a = r.uniform(0, math.pi)
                rr = r.uniform(18, 46)
                x = 64 + math.cos(a) * rr * 1.05
                y = 86 + math.sin(a) * rr * 0.8
                if y > 80:
                    E(x - 0.7, y - 0.7, x + 0.7, y + 0.7, brow + (120,))
        if fem:
            for s in (-1, 1):  # blush
                E(64 + s * 30 - 9, 70, 64 + s * 30 + 9, 82, (220, 110, 110, 35))
    img = big.resize((W, W), Image.LANCZOS)
    img.save(os.path.join(OUT, "faces.png"), optimize=True)
    write_import_texture("faces.png", mode=0)
    print("faces.png")


# ------------------------------------------------------------------- signs
SIGNS = [
    ("CAFÉ SOLE", "#2b1d14", "#ffcf8a", "plain"), ("MARISOL MARKET", "#0e5c3a", "#ffffff", "plain"),
    ("FARMACIA +", "#ffffff", "#0f8a4a", "plain"), ("BANCO SOLMARE", "#0d2f57", "#e8c46b", "plain"),
    ("HOTEL ESTRELLA", "#141414", "#f6d48b", "neon"), ("POLICE", "#13306b", "#ffffff", "plain"),
    ("HOSPITAL", "#ffffff", "#d0202a", "plain"), ("FIRE STATION 7", "#9e1b1b", "#ffffff", "plain"),
    ("FUEL", "#0f3d7a", "#ffd23f", "plain"), ("BURGER BAY", "#c0391b", "#ffe9a8", "plain"),
    ("TACOS LUNA", "#5a1a6a", "#ffd56b", "neon"), ("AURA BOUTIQUE", "#f3ece4", "#1b1b1b", "plain"),
    ("AUTO MODS", "#111111", "#ff5a1f", "neon"), ("SOLMARE MOTORS", "#1a1a1a", "#cfd8dc", "plain"),
    ("NAVARRO MOTORS", "#7a2e12", "#fff2d6", "plain"), ("CLUB NEON", "#0a0a14", "#ff3ec9", "neon"),
    ("ATM", "#0d2f57", "#ffffff", "plain"), ("PIZZA NAPOLI", "#145a2a", "#ffffff", "plain"),
    ("VOLT ELECTRONICS", "#101820", "#4fd1ff", "neon"), ("IRON GYM", "#1b1b1b", "#f2f2f2", "plain"),
    ("BARBER", "#f7f3ea", "#a01c1c", "plain"), ("PALM BOOKS", "#25403a", "#f3e7c9", "plain"),
    ("SUSHI KAI", "#1a1a1a", "#ff4d4d", "neon"), ("BAKERY", "#f3d9b1", "#6b3b1c", "plain"),
    ("MARINA CAFÉ", "#0e4b6b", "#ffffff", "plain"), ("KESSLER GROUP", "#0b0b0d", "#d4af37", "plain"),
    ("SOLMARE INTL AIRPORT", "#0d2238", "#ffffff", "plain"), ("TERMINAL 1", "#0d2238", "#ffd23f", "plain"),
    ("HARBOR AUTHORITY", "#33414a", "#ffffff", "plain"), ("FLOWERS", "#f6e3ec", "#b0305f", "plain"),
    ("OPEN 24/7", "#0a0a0a", "#57ff8a", "neon"), ("PARKING  P", "#0f4fa8", "#ffffff", "plain"),
]


def gen_signs():
    W, cw, ch = 1024, 256, 128
    k = 2
    img = Image.new("RGBA", (W * k, W * k), (0, 0, 0, 255))
    dr = ImageDraw.Draw(img)
    for i, (txt, bg, fg, style) in enumerate(SIGNS):
        ox, oy = (i % 4) * cw * k, (i // 4) * ch * k
        bgc = tuple(int(c * 255) for c in col(bg))
        fgc = tuple(int(c * 255) for c in col(fg))
        dr.rectangle([ox, oy, ox + cw * k - 1, oy + ch * k - 1], fill=bgc)
        dr.rectangle([ox + 6 * k, oy + 6 * k, ox + cw * k - 7 * k, oy + ch * k - 7 * k], outline=fgc if style == "neon" else tuple(min(255, int(c * 0.8 + 40)) for c in bgc), width=3 * k)
        size = 74 * k
        while size > 10:
            font = ImageFont.truetype(FONT_BOLD, size)
            bb = dr.textbbox((0, 0), txt, font=font)
            if bb[2] - bb[0] < (cw - 34) * k and bb[3] - bb[1] < (ch - 40) * k:
                break
            size -= 2 * k
        bb = dr.textbbox((0, 0), txt, font=font)
        tx = ox + (cw * k - (bb[2] - bb[0])) // 2 - bb[0]
        ty = oy + (ch * k - (bb[3] - bb[1])) // 2 - bb[1]
        if style == "neon":
            glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
            gd = ImageDraw.Draw(glow)
            gd.text((tx, ty), txt, font=font, fill=fgc + (255,))
            glow = glow.filter(ImageFilter.GaussianBlur(7 * k))
            img.alpha_composite(glow)
            dr = ImageDraw.Draw(img)
        dr.text((tx, ty), txt, font=font, fill=fgc)
    img = img.resize((W, W), Image.LANCZOS)
    img.save(os.path.join(OUT, "signs.png"), optimize=True)
    write_import_texture("signs.png")
    print("signs.png")


# -------------------------------------------------------------------- misc
def radial(n, power=1.0):
    yy, xx = np.mgrid[0:n, 0:n]
    d = np.sqrt(((xx + 0.5) / n - 0.5) ** 2 + ((yy + 0.5) / n - 0.5) ** 2) * 2
    return np.clip(1 - d, 0, 1) ** power


def gen_misc():
    W, c = 512, 128
    out = np.zeros((W, W, 4))

    def put(i, rgb, a):
        ox, oy = (i % 4) * c, (i // 4) * c
        out[oy:oy + c, ox:ox + c, :3] = rgb
        out[oy:oy + c, ox:ox + c, 3] = a

    white = np.ones((c, c, 3))
    put(0, white, radial(c, 1.8))                          # light pool
    put(1, np.zeros((c, c, 3)), radial(c, 1.2) * 0.85)     # blob shadow
    put(2, white, radial(c, 3.0) + radial(c, 0.6) * 0.15)  # glow
    n = tnoise(c, c, 6)
    put(3, white * 0.85, np.clip(radial(c, 1.0) * (0.4 + n) - 0.2, 0, 1))  # smoke
    yy, xx = np.mgrid[0:c, 0:c]
    flame = np.clip(1 - np.abs((xx - c / 2) / (c * 0.28 * (yy / c + 0.15))) - (1 - yy / c) * 0.3, 0, 1)
    fire_rgb = np.dstack([np.ones((c, c)), 0.35 + 0.6 * (yy / c), 0.1 * (yy / c)])
    put(4, fire_rgb, np.clip(flame * (0.6 + 0.6 * tnoise(c, c, 4)), 0, 1))
    drops = (tnoise(c, c, 1.2) > 0.82).astype(float) * radial(c, 0.5)
    put(5, white, drops)                                      # splash
    streak = np.clip(stretch_noise(c, c, 0.6, 30) - 0.68, 0, 1) * 4
    put(6, white, np.clip(streak, 0, 1))                      # rain streaks
    mark = np.clip(1 - np.abs(xx - c / 2) / (c * 0.18), 0, 1) ** 0.5 * (0.6 + 0.4 * tnoise(c, c, 2))
    put(7, np.zeros((c, c, 3)), mark * 0.8)                   # skid mark
    ang = np.arctan2(yy - c / 2, xx - c / 2)
    rr = np.sqrt((yy - c / 2) ** 2 + (xx - c / 2) ** 2)
    crack = np.zeros((c, c))
    for a0 in np.linspace(0, 2 * np.pi, 11)[:-1]:
        crack += np.clip(1 - np.abs(np.sin(ang - a0)) * rr / 1.6, 0, 1) * (rr < c / 2)
    crack += np.clip(1 - np.abs(rr - 22) / 1.2, 0, 1) + np.clip(1 - np.abs(rr - 44) / 1.2, 0, 1) * 0.7
    put(8, white, np.clip(crack, 0, 1))                       # glass crack
    put(9, np.dstack([np.full((c, c), 0.35), np.full((c, c), 0.3), np.full((c, c), 0.22)]),
        np.clip(fbm(c, c, 10, 4) - 0.35, 0, 1))              # grime
    cone = np.clip(1 - np.abs(xx - c / 2) / (c / 2 * (1 - yy / c + 0.05)), 0, 1) * (1 - yy / c)
    put(10, white, cone)                                      # headlight cone
    star = np.clip(1 - np.abs(xx - c / 2) / 3, 0, 1) * radial(c, 1) + np.clip(1 - np.abs(yy - c / 2) / 3, 0, 1) * radial(c, 1)
    put(11, white, np.clip(star + radial(c, 4), 0, 1))       # sparkle
    pud = np.clip((fbm(c, c, 12, 4) * radial(c, 0.6)) * 2.2 - 0.6, 0, 1)
    put(12, white, pud)                                       # puddle
    chev = np.clip(1 - np.abs(np.abs(xx - c / 2) - (yy - c * 0.25) * 0.9) / 10, 0, 1) * (yy > c * 0.2) * (yy < c * 0.8)
    put(13, white, chev)                                      # chevron
    ring = np.clip(1 - np.abs(rr - c * 0.42) / 4, 0, 1)
    put(14, white, ring)                                      # ring
    put(15, white, radial(c, 0.8))                            # soft disc
    save_rgba(os.path.join(OUT, "misc.png"), np.clip(out[:, :, :3], 0, 1), np.clip(out[:, :, 3], 0, 1))
    write_import_texture("misc.png")
    print("misc.png")


def gen_rain():
    w, h = 256, 512
    s = stretch_noise(h, w, 0.5, 40)
    a = np.clip(s - 0.72, 0, 1) * 5
    save_rgba(os.path.join(OUT, "rain.png"), np.ones((h, w, 3)) * 0.9, np.clip(a, 0, 1))
    write_import_texture("rain.png")
    print("rain.png")


def gen_water_normal():
    N = 512
    h = fbm(N, N, 22, 5) * 0.7 + tnoise(N, N, 6) * 0.3
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 6.0
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 6.0
    nz = np.ones_like(h)
    l = np.sqrt(dx * dx + dy * dy + nz * nz)
    nrm = np.dstack([-dx / l, -dy / l, nz / l]) * 0.5 + 0.5
    Image.fromarray(to_u8(nrm), "RGB").save(os.path.join(OUT, "water_normal.png"), optimize=True)
    write_import_texture("water_normal.png", normal=True)
    print("water_normal.png")


def gen_noise():
    N = 512
    r = fbm(N, N, 48, 6)
    g = fbm(N, N, 20, 5)
    b = tnoise(N, N, 1.5)
    a = fbm(N, N, 90, 4)
    arr = np.dstack([r, g, b, a])
    Image.fromarray(to_u8(arr), "RGBA").save(os.path.join(OUT, "noise.png"), optimize=True)
    write_import_texture("noise.png", mode=0)
    print("noise.png")


# --------------------------------------------------------------- vehicles
def gen_vehicle_atlas():
    W, c, k = 512, 128, 2
    img = Image.new("RGBA", (W * k, W * k), (40, 40, 42, 255))
    dr = ImageDraw.Draw(img)

    def cellbox(i):
        return (i % 4) * c * k, (i // 4) * c * k

    # 0 grille honeycomb
    ox, oy = cellbox(0)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(18, 18, 20, 255))
    for y in range(0, c * k, 10 * k):
        for x in range(0, c * k, 14 * k):
            xx = ox + x + (7 * k if (y // (10 * k)) % 2 else 0)
            dr.polygon([(xx, oy + y + 5 * k), (xx + 4 * k, oy + y), (xx + 10 * k, oy + y), (xx + 14 * k, oy + y + 5 * k),
                        (xx + 10 * k, oy + y + 10 * k), (xx + 4 * k, oy + y + 10 * k)], outline=(70, 72, 76, 255), width=2 * k)
    # 1 tire sidewall/tread (u = around circumference)
    ox, oy = cellbox(1)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(24, 24, 25, 255))
    for x in range(0, c * k, 8 * k):
        dr.rectangle([ox + x, oy + 30 * k, ox + x + 4 * k, oy + 98 * k], fill=(14, 14, 15, 255))
    # 2 license plate
    ox, oy = cellbox(2)
    dr.rectangle([ox, oy + 34 * k, ox + c * k - 1, oy + 94 * k], fill=(240, 240, 236, 255), outline=(30, 60, 140, 255), width=3 * k)
    f = ImageFont.truetype(FONT_BOLD, 40 * k)
    dr.text((ox + 12 * k, oy + 40 * k), "SOL 2026", font=f, fill=(25, 50, 130, 255))
    # 3 gauges
    ox, oy = cellbox(3)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(8, 8, 10, 255))
    for cx in (34, 94):
        dr.ellipse([ox + (cx - 28) * k, oy + 36 * k, ox + (cx + 28) * k, oy + 92 * k], outline=(230, 240, 255, 255), width=2 * k)
        for a in np.linspace(math.pi * 0.8, math.pi * 2.2, 11):
            x0, y0 = ox + (cx + math.cos(a) * 22) * k, oy + (64 + math.sin(a) * 22) * k
            x1, y1 = ox + (cx + math.cos(a) * 27) * k, oy + (64 + math.sin(a) * 27) * k
            dr.line([(x0, y0), (x1, y1)], fill=(255, 120, 60, 255), width=2 * k)
    # 4 headlight reflector
    ox, oy = cellbox(4)
    for rad in range(60, 0, -4):
        v = int(120 + (60 - rad) * 2.2)
        dr.ellipse([ox + (64 - rad) * k, oy + (64 - rad) * k, ox + (64 + rad) * k, oy + (64 + rad) * k], fill=(v, v, min(255, v + 8), 255))
    # 5 taillight
    ox, oy = cellbox(5)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(120, 10, 12, 255))
    for y in range(0, c * k, 12 * k):
        dr.rectangle([ox, oy + y, ox + c * k, oy + y + 5 * k], fill=(170, 20, 22, 255))
    # 6 seat leather
    ox, oy = cellbox(6)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(46, 40, 36, 255))
    for x in range(0, c * k, 22 * k):
        dr.line([(ox + x, oy), (ox + x, oy + c * k)], fill=(30, 26, 24, 255), width=3 * k)
    # 7 dash plastic
    ox, oy = cellbox(7)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(32, 33, 35, 255))
    # 9 police badge
    ox, oy = cellbox(9)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(245, 245, 245, 255))
    dr.polygon([(ox + 64 * k, oy + 14 * k), (ox + 104 * k, oy + 34 * k), (ox + 96 * k, oy + 92 * k), (ox + 64 * k, oy + 116 * k),
                (ox + 32 * k, oy + 92 * k), (ox + 24 * k, oy + 34 * k)], fill=(20, 45, 110, 255))
    dr.text((ox + 40 * k, oy + 50 * k), "SBPD", font=ImageFont.truetype(FONT_BOLD, 22 * k), fill=(230, 200, 90, 255))
    # 10 taxi sign
    ox, oy = cellbox(10)
    dr.rectangle([ox, oy + 30 * k, ox + c * k, oy + 98 * k], fill=(250, 200, 30, 255))
    dr.text((ox + 22 * k, oy + 38 * k), "TAXI", font=ImageFont.truetype(FONT_BOLD, 46 * k), fill=(20, 20, 20, 255))
    # 11 ambulance cross
    ox, oy = cellbox(11)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(250, 250, 250, 255))
    dr.rectangle([ox + 50 * k, oy + 20 * k, ox + 78 * k, oy + 108 * k], fill=(215, 30, 40, 255))
    dr.rectangle([ox + 20 * k, oy + 50 * k, ox + 108 * k, oy + 78 * k], fill=(215, 30, 40, 255))
    # 12 fire emblem
    ox, oy = cellbox(12)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(160, 20, 20, 255))
    dr.ellipse([ox + 20 * k, oy + 20 * k, ox + 108 * k, oy + 108 * k], outline=(240, 200, 80, 255), width=6 * k)
    dr.text((ox + 48 * k, oy + 36 * k), "7", font=ImageFont.truetype(FONT_BOLD, 50 * k), fill=(240, 200, 80, 255))
    # 13 POLICE strip
    ox, oy = cellbox(13)
    dr.rectangle([ox, oy, ox + c * k, oy + c * k], fill=(250, 250, 250, 255))
    dr.text((ox + 8 * k, oy + 38 * k), "POLICE", font=ImageFont.truetype(FONT_BOLD, 38 * k), fill=(20, 45, 110, 255))
    img = img.resize((W, W), Image.LANCZOS)
    img.save(os.path.join(OUT, "vehicle.png"), optimize=True)
    write_import_texture("vehicle.png")
    print("vehicle.png")


# ---------------------------------------------------------------- interior
def gen_interior():
    I = 256
    yy, xx = np.mgrid[0:I, 0:I]
    L = []
    plank = xx // 32
    hv = (np.sin(plank * 3.7) * 911.1) % 1.0
    wood = col("#9c6b43")[None, None, :] * (0.75 + 0.3 * hv[:, :, None]) * (0.8 + 0.3 * stretch_noise(I, I, 1, 30)[:, :, None])
    wood = np.where(((xx % 32) < 1)[:, :, None], wood * 0.5, wood)
    L.append(wood)
    L.append(col("#5b6470")[None, None, :] * (0.85 + 0.25 * tnoise(I, I, 0.7)[:, :, None]))
    marble = col("#e9e6e0")[None, None, :] * (0.88 + 0.12 * fbm(I, I, 30, 5)[:, :, None])
    veins = np.clip(0.03 - np.abs(stretch_noise(I, I, 20, 4) - 0.5), 0, 1)[:, :, None] * 15
    marble = marble * (1 - veins * 0.4)
    marble = np.where((((xx % 128) < 1) | ((yy % 128) < 1))[:, :, None], marble * 0.75, marble)
    L.append(marble)
    tiles = np.where((((xx % 32) < 2) | ((yy % 32) < 2))[:, :, None], col("#b9bcbf")[None, None, :], col("#f4f6f7")[None, None, :])
    L.append(tiles * np.ones((I, I, 3)))
    stripes = np.where(((xx // 16) % 2 == 0)[:, :, None], col("#d9cdb7")[None, None, :], col("#cbbd a3".replace(" ", ""))[None, None, :])
    L.append(stripes * np.ones((I, I, 3)))
    pat = col("#8fa3a0")[None, None, :] * (0.85 + 0.15 * (np.sin(xx / 8.0) * np.sin(yy / 8.0) > 0.3)[:, :, None])
    L.append(pat * np.ones((I, I, 3)))
    L.append(col("#ece6dc")[None, None, :] * (0.95 + 0.06 * fbm(I, I, 40, 3)[:, :, None]))
    ceil = col("#f1f1ef")[None, None, :] * np.ones((I, I, 3))
    ceil = np.where((((xx % 128) < 2) | ((yy % 128) < 2))[:, :, None], ceil * 0.8, ceil * (0.95 + 0.08 * tnoise(I, I, 0.6)[:, :, None]))
    L.append(ceil)
    bh, bw = 12, 36
    row = yy // bh
    off = (row % 2) * (bw // 2)
    bid = ((xx + off) // bw) + row * 37
    hv = (np.sin(bid * 4.11) * 333.3) % 1.0
    br = np.where((((yy % bh) < 2) | (((xx + off) % bw) < 2))[:, :, None], col("#c8bcab")[None, None, :],
                  col("#9a5a43")[None, None, :] * (0.8 + 0.3 * hv[:, :, None]))
    L.append(br)
    L.append(col("#a7a39c")[None, None, :] * (0.85 + 0.2 * fbm(I, I, 50, 5)[:, :, None]))
    strip = np.concatenate([np.clip(l, 0, 1) for l in L], axis=0)
    save_rgba(os.path.join(OUT, "interior.png"), strip)
    write_import_array("interior.png", len(L))
    print("interior.png", strip.shape)


# ------------------------------------------------------------------ decor
DECOR_CELLS = ["painting_a", "painting_b", "photo_sea", "photo_city", "menu_cafe", "menu_food", "shelf_boxes",
               "shelf_bottles", "books", "poster_sale", "steel_panel", "tv_screen", "rug", "mirror", "exit_clock",
               "dealer_banner"]


def gen_decor():
    """4x4 atlas of interior decor: art, photos, menu boards, shelf goods, books, posters, panels."""
    import random
    R = random.Random(4242)
    C, k = 256, 2
    S = C * k
    atlas = Image.new("RGB", (C * 4, C * 4), (0, 0, 0))
    fb = lambda sz: ImageFont.truetype(FONT_BOLD, sz)
    fs = lambda sz: ImageFont.truetype(FONT_SEMI, sz)

    def canvas(c=(0, 0, 0)):
        im = Image.new("RGB", (S, S), c)
        return im, ImageDraw.Draw(im)

    def grain(im, amt=10):
        a = np.asarray(im).astype(np.float32)
        a += (np.random.default_rng(R.randint(0, 99999)).standard_normal(a.shape[:2])[:, :, None] * amt)
        return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))

    cells = []
    # 0 abstract colour fields
    im, d = canvas((206, 120, 64))
    d.rectangle([30, 40, S - 30, S * 0.48], fill=(178, 52, 40))
    d.rectangle([30, S * 0.52, S - 30, S - 40], fill=(236, 170, 86))
    im = im.filter(ImageFilter.GaussianBlur(9))
    cells.append(grain(im, 9))
    # 1 mid-century geometry
    im, d = canvas((232, 226, 210))
    for i in range(7):
        x, y, r = R.randint(40, S - 40), R.randint(40, S - 40), R.randint(40, 150)
        c = R.choice([(30, 92, 110), (220, 140, 40), (190, 60, 50), (40, 40, 48), (120, 160, 150)])
        if i % 2:
            d.ellipse([x - r, y - r, x + r, y + r], fill=c)
        else:
            d.rectangle([x - r, y - r // 3, x + r, y + r // 3], fill=c)
    d.line([0, S * 0.7, S, S * 0.3], fill=(30, 30, 34), width=10)
    cells.append(grain(im, 6))
    # 2 sunset sea with palms
    sky = vgrad(S, 0.0, 0.62, col("#2c3e74") * 255, col("#ffb36b") * 255)[:, :1, :].repeat(S, 1)
    sea = vgrad(S, 0.6, 1.0, col("#e98f5a") * 255, col("#163a5c") * 255)[:, :1, :].repeat(S, 1)
    yy = np.arange(S)[:, None, None]
    arr = np.where(yy < S * 0.62, sky, sea)
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    d.ellipse([S * 0.42, S * 0.5, S * 0.58, S * 0.66], fill=(255, 214, 140))
    d.rectangle([0, S * 0.62, S, S * 0.64], fill=(250, 170, 110))
    for px in (0.12, 0.84):
        bx = S * px
        d.line([bx, S, bx + 30, S * 0.35], fill=(20, 16, 22), width=16)
        for a in range(7):
            ang = math.radians(200 + a * 25)
            d.line([bx + 30, S * 0.35, bx + 30 + math.cos(ang) * 120, S * 0.35 + math.sin(ang) * -60 + 40], fill=(20, 16, 22), width=12)
    cells.append(grain(im.filter(ImageFilter.GaussianBlur(1.2)), 5))
    # 3 skyline at dusk
    arr = vgrad(S, 0.0, 1.0, col("#1d2b4f") * 255, col("#f08a5d") * 255)[:, :1, :].repeat(S, 1)
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    x = 0
    while x < S:
        w = R.randint(40, 90)
        h = R.randint(int(S * 0.25), int(S * 0.8))
        d.rectangle([x, S - h, x + w, S], fill=(22, 24, 34))
        for wy in range(S - h + 12, S - 8, 18):
            for wx in range(x + 6, x + w - 6, 12):
                if R.random() < 0.35:
                    d.rectangle([wx, wy, wx + 5, wy + 8], fill=(255, 205, 120))
        x += w + R.randint(2, 10)
    cells.append(grain(im, 4))
    # 4 cafe menu board
    im, d = canvas((28, 30, 30))
    d.rectangle([12, 12, S - 13, S - 13], outline=(150, 120, 80), width=10)
    d.text((S // 2, 70), "CAFÉ SOLE", font=fb(78), fill=(255, 214, 150), anchor="mm")
    items = [("Espresso", "2.50"), ("Cappuccino", "3.80"), ("Flat White", "4.20"), ("Iced Latte", "4.60"),
             ("Croissant", "3.10"), ("Tostada", "4.90"), ("Fruit Bowl", "5.40")]
    for i, (n, pr) in enumerate(items):
        y = 150 + i * 50
        d.text((60, y), n, font=fs(34), fill=(236, 232, 222))
        d.text((S - 60, y), pr, font=fs(34), fill=(255, 214, 150), anchor="ra")
    cells.append(im)
    # 5 fast-food menu
    im, d = canvas((24, 22, 22))
    d.rectangle([0, 0, S, 96], fill=(196, 52, 30))
    d.text((S // 2, 50), "MENU", font=fb(84), fill=(255, 236, 170), anchor="mm")
    items = [("Bay Burger", "6.90"), ("Double Stack", "8.90"), ("Chicken Wrap", "7.40"), ("Fries", "2.90"),
             ("Shake", "3.90"), ("Combo", "11.50")]
    for i, (n, pr) in enumerate(items):
        y = 130 + i * 62
        d.rounded_rectangle([40, y, 120, y + 46], 10, fill=(240, 180, 60))
        d.text((146, y + 6), n, font=fs(34), fill=(245, 245, 240))
        d.text((S - 40, y + 6), pr, font=fb(40), fill=(255, 210, 90), anchor="ra")
    cells.append(im)
    # 6 shelf of boxes (4 shelves)
    im, d = canvas((70, 70, 74))
    for row in range(4):
        y0 = row * S // 4
        d.rectangle([0, y0 + S // 4 - 16, S, y0 + S // 4], fill=(205, 205, 210))
        x = 4
        while x < S - 10:
            w = R.randint(30, 62)
            h = R.randint(S // 4 - 76, S // 4 - 26)
            c = R.choice([(200, 40, 40), (240, 190, 40), (40, 110, 190), (250, 250, 245), (40, 150, 80),
                          (230, 110, 40), (120, 60, 140), (30, 30, 30), (240, 120, 150)])
            d.rectangle([x, y0 + S // 4 - 16 - h, x + w - 3, y0 + S // 4 - 16], fill=c)
            d.rectangle([x + 4, y0 + S // 4 - 16 - h + 10, x + w - 7, y0 + S // 4 - 16 - h + 22], fill=(250, 250, 250))
            x += w
    cells.append(grain(im, 5))
    # 7 shelf of bottles / cans
    im, d = canvas((40, 44, 50))
    for row in range(4):
        y0 = row * S // 4
        base = y0 + S // 4 - 12
        d.rectangle([0, base, S, base + 12], fill=(190, 192, 196))
        x = 6
        while x < S - 20:
            w = R.randint(18, 30)
            h = R.randint(60, S // 4 - 24)
            c = R.choice([(40, 120, 60), (160, 40, 40), (230, 140, 30), (60, 90, 170), (220, 220, 225),
                          (110, 60, 30), (30, 30, 30), (200, 60, 120)])
            d.rounded_rectangle([x, base - h, x + w, base], 7, fill=c)
            d.rectangle([x + 3, base - h * 0.6, x + w - 3, base - h * 0.35], fill=(245, 240, 230))
            x += w + 4
    cells.append(grain(im, 5))
    # 8 book spines
    im, d = canvas((60, 44, 32))
    for row in range(4):
        y0 = row * S // 4
        base = y0 + S // 4 - 10
        d.rectangle([0, base, S, base + 10], fill=(90, 62, 40))
        x = 4
        while x < S - 8:
            w = R.randint(12, 26)
            h = R.randint(70, S // 4 - 18)
            c = R.choice([(120, 30, 30), (30, 60, 100), (40, 80, 50), (190, 160, 90), (60, 40, 70), (200, 200, 190),
                          (20, 20, 24), (170, 90, 40)])
            d.rectangle([x, base - h, x + w - 2, base], fill=c)
            d.rectangle([x + 2, base - h + 12, x + w - 4, base - h + 16], fill=(230, 200, 120))
            x += w
    cells.append(grain(im, 5))
    # 9 boutique poster
    im, d = canvas((238, 232, 226))
    d.ellipse([S * 0.25, S * 0.08, S * 0.75, S * 0.58], fill=(214, 170, 150))
    d.polygon([(S * 0.3, S), (S * 0.38, S * 0.5), (S * 0.62, S * 0.5), (S * 0.7, S)], fill=(40, 40, 44))
    d.ellipse([S * 0.42, S * 0.2, S * 0.58, S * 0.42], fill=(120, 80, 60))
    d.rectangle([0, S * 0.74, S, S], fill=(24, 24, 28))
    d.text((S // 2, S * 0.83), "SUMMER", font=fb(90), fill=(244, 240, 232), anchor="mm")
    d.text((S // 2, S * 0.93), "NEW COLLECTION", font=fs(30), fill=(236, 120, 110), anchor="mm")
    cells.append(im)
    # 10 brushed steel panel with buttons
    a = 150 + 40 * stretch_noise(S, S, 0.5, 40)
    arr = np.dstack([a, a * 1.01, a * 1.04])
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    d.rectangle([S * 0.3, 40, S * 0.7, 120], fill=(10, 12, 14))
    d.text((S // 2, 80), "12", font=fb(64), fill=(255, 120, 40), anchor="mm")
    for i in range(6):
        cx, cy = S * (0.38 if i % 2 == 0 else 0.62), 190 + (i // 2) * 90
        d.ellipse([cx - 32, cy - 32, cx + 32, cy + 32], fill=(90, 92, 96), outline=(220, 220, 225), width=4)
        d.text((cx, cy), ["L", "R", "1", "2", "3", "4"][i], font=fb(36), fill=(240, 240, 240), anchor="mm")
    cells.append(im)
    # 11 TV picture: football on a green pitch
    im, d = canvas((40, 120, 50))
    for i in range(8):
        d.rectangle([i * S // 8, 0, i * S // 8 + S // 16, S], fill=(46, 132, 56))
    d.rectangle([0, 0, S, S * 0.22], fill=(30, 30, 40))
    for i in range(160):
        d.point((R.randint(0, S), R.randint(0, int(S * 0.2))), fill=R.choice([(220, 60, 60), (240, 240, 240), (60, 90, 220)]))
    d.line([S // 2, S * 0.22, S // 2, S], fill=(235, 235, 235), width=5)
    d.ellipse([S * 0.38, S * 0.5, S * 0.62, S * 0.74], outline=(235, 235, 235), width=5)
    for i in range(6):
        x, y = R.randint(40, S - 40), R.randint(int(S * 0.3), S - 60)
        d.ellipse([x - 9, y - 9, x + 9, y + 9], fill=R.choice([(220, 40, 40), (240, 240, 240)]))
    d.rectangle([20, S - 64, S * 0.62, S - 24], fill=(14, 20, 60))
    d.text((34, S - 58), "SBC  2 - 1  MAR", font=fb(36), fill=(255, 255, 255))
    cells.append(im.filter(ImageFilter.GaussianBlur(1.0)))
    # 12 rug
    im, d = canvas((130, 40, 40))
    d.rectangle([20, 20, S - 21, S - 21], outline=(220, 190, 120), width=18)
    d.rectangle([60, 60, S - 61, S - 61], outline=(40, 40, 70), width=10)
    d.ellipse([S * 0.3, S * 0.3, S * 0.7, S * 0.7], fill=(40, 40, 70))
    d.ellipse([S * 0.38, S * 0.38, S * 0.62, S * 0.62], fill=(220, 190, 120))
    for i in range(24):
        ang = i / 24 * math.tau
        d.ellipse([S / 2 + math.cos(ang) * 170 - 8, S / 2 + math.sin(ang) * 170 - 8, S / 2 + math.cos(ang) * 170 + 8, S / 2 + math.sin(ang) * 170 + 8], fill=(220, 190, 120))
    cells.append(grain(im, 14))
    # 13 mirror
    t = np.linspace(0, 1, S)
    a = (180 + 50 * np.add.outer(t, t[::-1]) * 0.5)
    arr = np.dstack([a * 0.92, a * 0.97, a * 1.02])
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    for i in range(3):
        d.line([S * (0.2 + i * 0.08), S * 0.9, S * (0.5 + i * 0.08), S * 0.1], fill=(240, 245, 250), width=6 - i * 2)
    cells.append(im.filter(ImageFilter.GaussianBlur(3)))
    # 14 exit sign (top) + wall clock (bottom)
    im, d = canvas((240, 240, 236))
    d.rectangle([0, 0, S, S // 2], fill=(10, 120, 60))
    d.text((S // 2, S // 4), "EXIT", font=fb(150), fill=(240, 255, 240), anchor="mm")
    cx, cy, r = S // 2, S * 3 // 4, S // 4 - 16
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(250, 250, 248), outline=(30, 30, 30), width=12)
    for i in range(12):
        ang = i / 12 * math.tau
        d.line([cx + math.cos(ang) * r * 0.78, cy + math.sin(ang) * r * 0.78, cx + math.cos(ang) * r * 0.9, cy + math.sin(ang) * r * 0.9], fill=(30, 30, 30), width=6)
    d.line([cx, cy, cx + r * 0.5, cy - r * 0.3], fill=(20, 20, 20), width=8)
    d.line([cx, cy, cx - r * 0.1, cy - r * 0.75], fill=(20, 20, 20), width=6)
    cells.append(im)
    # 15 dealer banner
    arr = vgrad(S, 0.0, 1.0, col("#101418") * 255, col("#2b3a48") * 255)[:, :1, :].repeat(S, 1)
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    d.polygon([(S * 0.08, S * 0.66), (S * 0.22, S * 0.52), (S * 0.5, S * 0.47), (S * 0.75, S * 0.52), (S * 0.93, S * 0.6), (S * 0.93, S * 0.7), (S * 0.08, S * 0.72)], fill=(200, 205, 212))
    d.ellipse([S * 0.18, S * 0.64, S * 0.32, S * 0.78], fill=(20, 20, 22))
    d.ellipse([S * 0.68, S * 0.64, S * 0.82, S * 0.78], fill=(20, 20, 22))
    d.text((S // 2, S * 0.18), "SOLMARE", font=fb(110), fill=(220, 228, 236), anchor="mm")
    d.text((S // 2, S * 0.32), "MOTORS", font=fs(44), fill=(150, 200, 255), anchor="mm")
    d.text((S // 2, S * 0.88), "DRIVE THE COAST", font=fs(34), fill=(200, 200, 200), anchor="mm")
    cells.append(im)
    for i, c in enumerate(cells):
        atlas.paste(c.resize((C, C), Image.LANCZOS), ((i % 4) * C, (i // 4) * C))
    atlas.save(os.path.join(OUT, "decor.png"), optimize=True)
    write_import_texture("decor.png", repeat=False)
    print("decor.png", len(cells))


def gen_ui_images():
    # soft vignette used by UI overlays
    N = 256
    yy, xx = np.mgrid[0:N, 0:N]
    d = np.sqrt(((xx + 0.5) / N - 0.5) ** 2 + ((yy + 0.5) / N - 0.5) ** 2) * 1.6
    a = np.clip(d, 0, 1) ** 2.2
    save_rgba(os.path.join(OUT, "vignette.png"), np.zeros((N, N, 3)), a)
    write_import_texture("vignette.png", mode=0, mip=False)
    print("vignette.png")


if __name__ == "__main__":
    only = sys.argv[1:]
    jobs = [gen_facades, gen_ground, gen_asphalt, gen_foliage, gen_bark, gen_faces, gen_signs, gen_misc,
            gen_rain, gen_water_normal, gen_noise, gen_vehicle_atlas, gen_interior, gen_ui_images, gen_decor]
    for j in jobs:
        if not only or j.__name__ in only:
            j()
