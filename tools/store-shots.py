#!/usr/bin/env python3
"""Turns raw simulator screenshots (store/raw/*.png) into App Store screenshots with a colourful
background and a short caption. Writes store/6.9/ (1320x2868), store/6.5/ (1284x2778) and store/6.3/ (1206x2622, the size App Store Connect now asks for).

Usage: python3 tools/store-shots.py [--fonts DIR]
Needs Pillow. Captions and colours are in SHOTS below.
"""
import os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "store", "raw")
FONT_DIR = sys.argv[sys.argv.index("--fonts") + 1] if "--fonts" in sys.argv else os.path.join(ROOT, "tools", "fonts")

# file, headline, subline, gradient top, gradient bottom
SHOTS = [
    ("01-map.png", "50 colourful levels", "From Sunny Meadow to Starry Sky", (122, 196, 255), (126, 214, 120)),
    ("02-tutorial.png", "Pair numbers to 10", "Tap two tiles that touch", (255, 176, 92), (255, 105, 140)),
    ("03-combo.png", "Build big combos", "Quick pairs score more", (167, 120, 255), (255, 120, 200)),
    ("04-win.png", "Win coins and confetti", "Every new level pays", (255, 196, 66), (255, 122, 89)),
    ("05-howto.png", "Easy to learn", "Simple rules for all ages", (90, 200, 220), (110, 120, 255)),
    ("06-map-later.png", "New worlds to explore", "Beach, candy, sunset and space", (255, 150, 200), (130, 110, 240)),
]
SIZES = {"6.9": (1320, 2868), "6.5": (1284, 2778), "6.3": (1206, 2622)}


def gradient(size, top, bottom):
    w, h = size
    g = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / (h - 1)
        g.putpixel((0, y), tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return g.resize(size)


def decorate(img, seed):
    """Soft bubbles and number tiles in the background, all original shapes."""
    import random
    rnd = random.Random(seed)
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    w, h = img.size
    for _ in range(14):
        r = rnd.randint(30, 120)
        x, y = rnd.randint(-40, w + 40), rnd.randint(-40, h + 40)
        d.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, rnd.randint(25, 55)))
    font = ImageFont.truetype(os.path.join(FONT_DIR, "InterDisplay-Black.otf"), 70)
    for _ in range(5):
        s = rnd.randint(90, 130)
        x, y = rnd.randint(0, w - s), rnd.randint(h - 300, h - s)   # bottom only, never behind the caption
        tile = Image.new("RGBA", (s, s), (0, 0, 0, 0))
        td = ImageDraw.Draw(tile)
        td.rounded_rectangle((0, 0, s - 1, s - 1), radius=s // 4, fill=(255, 255, 255, 70))
        n = str(rnd.randint(1, 9))
        bb = td.textbbox((0, 0), n, font=font)
        td.text(((s - (bb[2] - bb[0])) / 2 - bb[0], (s - (bb[3] - bb[1])) / 2 - bb[1]), n, font=font, fill=(255, 255, 255, 120))
        layer.alpha_composite(tile.rotate(rnd.randint(-20, 20), expand=True, resample=Image.BICUBIC), (x, y))
    img.alpha_composite(layer)


def fit_text(draw, text, font_file, max_w, start):
    size = start
    while size > 40:
        f = ImageFont.truetype(font_file, size)
        if draw.textlength(text, font=f) <= max_w:
            return f
        size -= 4
    return ImageFont.truetype(font_file, size)


def compose(raw_path, head, sub, top, bottom, size, seed):
    W, H = size
    canvas = gradient(size, top, bottom).convert("RGBA")
    decorate(canvas, seed)
    d = ImageDraw.Draw(canvas)
    k = W / 1320
    hf = fit_text(d, head, os.path.join(FONT_DIR, "InterDisplay-ExtraBold.otf"), W - 140 * k, int(112 * k))
    sf = fit_text(d, sub, os.path.join(FONT_DIR, "InterDisplay-SemiBold.otf"), W - 160 * k, int(58 * k))
    y = int(150 * k)
    for text, f, fill in ((head, hf, (255, 255, 255)), (sub, sf, (255, 255, 255, 235))):
        tw = d.textlength(text, font=f)
        d.text(((W - tw) / 2 + 3 * k, y + 5 * k), text, font=f, fill=(0, 0, 0, 50))  # soft shadow
        d.text(((W - tw) / 2, y), text, font=f, fill=fill)
        y += int(f.size * 1.25)

    # Screenshot in a rounded "phone" card, slightly smaller than the canvas
    shot = Image.open(raw_path).convert("RGBA")
    card_top = y + int(70 * k)
    card_h = H - card_top - int(90 * k)
    card_w = int(card_h * shot.width / shot.height)
    if card_w > W - int(120 * k):
        card_w = W - int(120 * k)
        card_h = int(card_w * shot.height / shot.width)
    shot = shot.resize((card_w, card_h), Image.LANCZOS)
    radius = int(70 * k)
    mask = Image.new("L", shot.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, card_w - 1, card_h - 1), radius=radius, fill=255)
    x = (W - card_w) // 2
    border = int(14 * k)
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((x - border, card_top - border + 24 * k, x + card_w + border, card_top + card_h + border + 24 * k),
                                             radius=radius + border, fill=(0, 0, 0, 90))
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(30 * k)))
    ImageDraw.Draw(canvas).rounded_rectangle((x - border, card_top - border, x + card_w + border, card_top + card_h + border),
                                             radius=radius + border, fill=(255, 255, 255))
    canvas.paste(shot, (x, card_top), mask)
    return canvas.convert("RGB")


def main():
    done = 0
    for i, (name, head, sub, top, bottom) in enumerate(SHOTS):
        src = os.path.join(RAW, name)
        if not os.path.exists(src):
            print("skip (missing)", name)
            continue
        for label, size in SIZES.items():
            out_dir = os.path.join(ROOT, "store", label)
            os.makedirs(out_dir, exist_ok=True)
            compose(src, head, sub, top, bottom, size, seed=i + 1).save(os.path.join(out_dir, name), optimize=True)
        done += 1
        print("made", name)
    print(done, "screenshots per size")


if __name__ == "__main__":
    main()
