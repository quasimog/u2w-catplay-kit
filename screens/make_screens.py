#!/usr/bin/env python3
"""Kit screens for CatPlay, drawn from CatPlay's own logo and font (read from your CatPlay clone, not shipped here).

  make_screens.py <catplay-clone> <out-dir> [W H]     (env KIT_BT_NAME: the Bluetooth name shown in the instructions)

Writes  kit_wait.jpg  loading screen (also frame 0 of the pulse loop)
        kit_pair.jpg  pairing screen (CatPlay draws the code on top, at 70 % height)
        frames/000.jpg ...  the loading-bar animation, for catplay_c2a --bc-encode-loop ... 26
Default size 988x554 (car Uconnect 8.4"). Only the bar moves, so the loop stays small.
"""
import os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

src, out = sys.argv[1], sys.argv[2]
W, H = (int(sys.argv[3]), int(sys.argv[4])) if len(sys.argv) > 4 else (988, 554)
BT_NAME = os.environ.get("KIT_BT_NAME", "BattleCat")
A = os.path.join(src, "c2a/catplay_c2a/assets")
FONT = os.path.join(A, "Exo2-Light.otf")
BG, GLOW, EDGE = (11, 13, 15), (40, 140, 80), (52, 58, 64)
TRACK, FILL, CREDIT = (38, 42, 46), (66, 190, 110), (95, 100, 106)
HINT, HINT_NAME = (150, 156, 162), (236, 238, 240)
N, SEG = 30, 70           # frames in the loop; length of the moving bar segment (px)
BAR_W = 220

def font(pt): return ImageFont.truetype(FONT, pt)

def base():
    img = Image.new("RGB", (W, H), BG)
    glow = Image.new("RGB", (W, H), BG)
    ImageDraw.Draw(glow).ellipse((W // 2 - 300, H // 2 - 260, W // 2 + 300, H // 2 + 140), fill=GLOW)
    img = Image.blend(img, glow.filter(ImageFilter.GaussianBlur(90)), 0.35)
    # rounded app-style icon from CatPlay's logo
    S, k = 150, 4
    logo = Image.open(os.path.join(A, "logo_hires.png")).convert("RGB").crop((210, 105, 810, 665))
    big = logo.resize((S * k, S * k), Image.LANCZOS)
    mask = Image.new("L", (S * k, S * k), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, S * k - 1, S * k - 1), int(S * k * 0.225), fill=255)
    edge = Image.new("RGB", (S * k, S * k), EDGE)
    em = Image.new("L", (S * k, S * k), 0)
    ImageDraw.Draw(em).rounded_rectangle((0, 0, S * k - 1, S * k - 1), int(S * k * 0.225), fill=255)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, S * k - 1, S * k - 1), int(S * k * 0.225), fill=0)
    ImageDraw.Draw(mask).rounded_rectangle((k * 1, k * 1, S * k - 1 - k, S * k - 1 - k), int(S * k * 0.22), fill=255)
    icon_x, icon_y = (W - S) // 2, H // 2 - 170
    img.paste(edge.resize((S, S), Image.LANCZOS), (icon_x, icon_y), em.resize((S, S), Image.LANCZOS))
    img.paste(big.resize((S, S), Image.LANCZOS), (icon_x, icon_y), mask.resize((S, S), Image.LANCZOS))
    d = ImageDraw.Draw(img)
    d.text((W // 2, H // 2 + 22), "CatPlay", font=font(60), fill=(236, 238, 240), anchor="mm")
    d.text((W // 2, H - 30), "CatPlay by ninja-", font=font(15), fill=CREDIT, anchor="mm")
    return img

def bar(img, pos):
    """pos 0..1: where the moving segment is; it wraps round the track so the loop is seamless."""
    d = ImageDraw.Draw(img)
    y, x0, x1 = H // 2 + 92, W // 2 - BAR_W // 2, W // 2 + BAR_W // 2
    d.rounded_rectangle((x0, y - 2, x1, y + 2), 2, fill=TRACK)
    start = x0 - SEG + pos * (BAR_W + SEG)
    a, b = max(x0, int(start)), min(x1, int(start + SEG))
    if b > a:
        d.rounded_rectangle((a, y - 2, b, y + 2), 2, fill=FILL)
    return img

def hint(img):
    """Pairing help under the bar: first-time users need to know where to look on the iPhone."""
    d = ImageDraw.Draw(img)
    y = H // 2 + 150
    d.text((W // 2, y), "First time? On your iPhone:", font=font(20), fill=HINT, anchor="mm")
    parts = [("Settings  ›  Bluetooth  ›  ", HINT), (BT_NAME, HINT_NAME)]
    f = font(24)
    total = sum(d.textlength(t, font=f) for t, _ in parts)
    x = W / 2 - total / 2
    for t, c in parts:
        d.text((x, y + 34), t, font=f, fill=c, anchor="lm")
        x += d.textlength(t, font=f)
    return img

os.makedirs(os.path.join(out, "frames"), exist_ok=True)
b = hint(base())
for i in range(N):
    f = bar(b.copy(), i / N)
    f.save(os.path.join(out, "frames", f"{i:03d}.jpg"), quality=92)
    if i == 0:
        f.save(os.path.join(out, "kit_wait.jpg"), quality=88, optimize=True)
p = base()
d = ImageDraw.Draw(p)
# CatPlay draws the pairing code at 65 % height (top, 30 pt); the instruction goes under it.
d.text((W // 2, H // 2 + 178), "Check the code matches your iPhone, then tap the screen", font=font(22), fill=(200, 204, 208), anchor="mm")
p.save(os.path.join(out, "kit_pair.jpg"), quality=88, optimize=True)
print(f"{W}x{H}: kit_wait.jpg, kit_pair.jpg, {N} frames in {out}")
