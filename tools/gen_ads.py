#!/usr/bin/env python3
"""Billboard atlas (fictional brands only): 2 x 4 cells of 512 x 256 -> assets/textures/ads.png.
usage: python3 tools/gen_ads.py"""
import math
from PIL import Image, ImageDraw, ImageFont, ImageFilter

W, H = 512, 256
F = "assets/fonts/"
def font(name, size): return ImageFont.truetype(F + name, size)

def grad(c0, c1, vertical=True):
    im = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(im)
    n = H if vertical else W
    for i in range(n):
        t = i / (n - 1)
        c = tuple(int(c0[k] + (c1[k] - c0[k]) * t) for k in range(3))
        d.line([(0, i), (W, i)] if vertical else [(i, 0), (i, H)], fill=c)
    return im

def glow_text(im, xy, txt, fnt, col, glow, anchor="mm", r=8):
    g = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(g).text(xy, txt, font=fnt, fill=glow + (255,), anchor=anchor)
    g = g.filter(ImageFilter.GaussianBlur(r))
    im.paste(g, (0, 0), g)
    im.paste(g, (0, 0), g)
    ImageDraw.Draw(im).text(xy, txt, font=fnt, fill=col, anchor=anchor)

def sun(d, cx, cy, r, cols):
    for i, c in enumerate(cols):
        rr = r * (1 - i / len(cols))
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=c)

ads = []
# 1 soda
im = grad((200, 16, 30), (120, 0, 20))
d = ImageDraw.Draw(im)
for i in range(9):
    d.arc((-200 + i * 30, 120, 700 - i * 30, 600), 180, 360, fill=(255, 255, 255), width=3)
d.rounded_rectangle((390, 40, 470, 220), 30, fill=(240, 240, 240))
d.rectangle((390, 95, 470, 160), fill=(210, 20, 35))
glow_text(im, (200, 100), "SOLMARE", font("RussoOne-Regular.ttf", 62), (255, 255, 255), (255, 120, 120))
d.text((200, 170), "COLA  ·  ICE COLD", font=font("Rajdhani-Bold.ttf", 34), fill=(255, 230, 200), anchor="mm")
ads.append(im)
# 2 car
im = grad((8, 14, 40), (30, 60, 120))
d = ImageDraw.Draw(im)
d.polygon([(250, 200), (290, 150), (360, 135), (440, 140), (490, 175), (495, 200)], fill=(230, 235, 245))
d.ellipse((285, 180, 325, 220), fill=(20, 20, 25)); d.ellipse((430, 180, 470, 220), fill=(20, 20, 25))
d.line([(0, 222), (W, 222)], fill=(90, 180, 255), width=3)
glow_text(im, (130, 90), "VANTOR", font("RussoOne-Regular.ttf", 54), (255, 255, 255), (80, 160, 255))
d.text((130, 145), "THE NEW GT", font=font("Rajdhani-Bold.ttf", 30), fill=(170, 210, 255), anchor="mm")
ads.append(im)
# 3 club
im = grad((40, 0, 60), (10, 0, 30))
d = ImageDraw.Draw(im)
for i in range(14):
    x = i * 40
    d.line([(x, 256), (256, 0)], fill=(120, 30, 160), width=1)
glow_text(im, (256, 100), "CLUB NEON", font("RussoOne-Regular.ttf", 64), (255, 210, 250), (255, 40, 200), r=10)
glow_text(im, (256, 182), "TONIGHT · OCEAN DRIVE", font("Rajdhani-Bold.ttf", 34), (180, 255, 255), (0, 220, 255), r=6)
ads.append(im)
# 4 airline
im = grad((255, 150, 60), (40, 120, 200))
d = ImageDraw.Draw(im)
sun(d, 400, 150, 70, [(255, 230, 120), (255, 200, 90), (255, 170, 70)])
d.polygon([(300, 70), (470, 55), (480, 62), (350, 85)], fill=(255, 255, 255))
d.polygon([(380, 66), (330, 30), (350, 30), (420, 62)], fill=(255, 255, 255))
glow_text(im, (160, 100), "PALMA AIR", font("RussoOne-Regular.ttf", 52), (255, 255, 255), (255, 120, 40))
d.text((160, 160), "FLY SOLMARE BAY", font=font("Rajdhani-Bold.ttf", 34), fill=(255, 250, 230), anchor="mm")
ads.append(im)
# 5 the game
im = Image.new("RGB", (W, H), (8, 4, 6))
lg = Image.open("assets/branding/game_logo.png").convert("RGBA").resize((220, 220), Image.LANCZOS)
im.paste(lg, (18, 18), lg)
d = ImageDraw.Draw(im)
glow_text(im, (370, 100), "REDLINE", font("RussoOne-Regular.ttf", 56), (255, 255, 255), (255, 40, 20))
glow_text(im, (370, 160), "I", font("RussoOne-Regular.ttf", 56), (255, 40, 30), (255, 60, 20))
d.text((370, 215), "IRON GAMES STUDIOS", font=font("Rajdhani-Bold.ttf", 22), fill=(255, 180, 160), anchor="mm")
ads.append(im)
# 6 radio
im = grad((255, 120, 20), (200, 40, 80))
d = ImageDraw.Draw(im)
for r in range(30, 260, 28):
    d.arc((60 - r, 128 - r, 60 + r, 128 + r), -50, 50, fill=(255, 230, 190), width=4)
glow_text(im, (300, 95), "CYPRESS FM", font("RussoOne-Regular.ttf", 54), (255, 255, 255), (255, 200, 60))
glow_text(im, (300, 170), "98.1", font("RussoOne-Regular.ttf", 64), (40, 10, 40), (255, 240, 200), r=4)
ads.append(im)
# 7 casino
im = grad((20, 10, 0), (60, 30, 0))
d = ImageDraw.Draw(im)
for x in range(16, W, 32):
    d.ellipse((x - 5, 10, x + 5, 20), fill=(255, 210, 80)); d.ellipse((x - 5, 236, x + 5, 246), fill=(255, 210, 80))
glow_text(im, (256, 98), "GOLDEN DUNES", font("RussoOne-Regular.ttf", 56), (255, 225, 120), (255, 170, 20))
d.text((256, 168), "CASINO  &  RESORT", font=font("Rajdhani-Bold.ttf", 38), fill=(255, 240, 200), anchor="mm")
ads.append(im)
# 8 juice
im = grad((255, 220, 40), (90, 200, 60))
d = ImageDraw.Draw(im)
sun(d, 90, 128, 80, [(255, 140, 30), (255, 180, 40), (255, 220, 90)])
for a in range(0, 360, 30):
    x = 90 + math.cos(math.radians(a)) * 80; y = 128 + math.sin(math.radians(a)) * 80
    d.line([(90, 128), (x, y)], fill=(255, 250, 200), width=3)
glow_text(im, (330, 100), "SUNRAY", font("RussoOne-Regular.ttf", 64), (255, 255, 255), (255, 120, 0))
d.text((330, 170), "100% FRESH JUICE", font=font("Rajdhani-Bold.ttf", 36), fill=(40, 80, 20), anchor="mm")
ads.append(im)

atlas = Image.new("RGB", (W * 2, H * 4))
for i, a in enumerate(ads):
    ImageDraw.Draw(a).rectangle((0, 0, W - 1, H - 1), outline=(20, 20, 20), width=6)
    atlas.paste(a, ((i % 2) * W, (i // 2) * H))
atlas.save("assets/textures/ads.png")
print("ok")
