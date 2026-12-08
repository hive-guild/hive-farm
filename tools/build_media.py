#!/usr/bin/env python3
"""Builds all visual assets for HIVE Farm:
1. Crops Christian's chosen logo (docs/art/logo-2c-ohne-text-ecke.png) tightly to its
   rounded obsidian card with silky alpha corners -> docs/art/logo-512.png & HIVEFarm/Media/Brand/icon.tga
2. Renders crisp 32x32 white-alpha vector UI icons (tinted in WoW via SetVertexColor) into
   HIVEFarm/Media/Icons/*.tga: play, pause, reset, clear, collapse, expand, menu, close, disenchant, dungeon, world
3. Generates a subtle 64x32 obsidian top-sheen gradient -> HIVEFarm/Media/Shapes/sheen.tga

usage: python3 -I tools/build_media.py
"""
import io
import os
import subprocess
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOGO_SRC = os.path.join(ROOT, "docs", "art", "logo-2c-ohne-text-ecke.png")
OUT_PNG = os.path.join(ROOT, "docs", "art", "logo-512.png")
OUT_TGA = os.path.join(ROOT, "HIVEFarm", "Media", "Brand", "icon.tga")
ICON_DIR = os.path.join(ROOT, "HIVEFarm", "Media", "Icons")
SHAPE_DIR = os.path.join(ROOT, "HIVEFarm", "Media", "Shapes")

# Crisp 24x24 geometric vector icons (rendered at 32x32 white-on-transparent for crisp tinting)
ICONS = {
    "play": (
        '<path d="M8 5.2 L19.2 12 L8 18.8 Z" fill="#ffffff" stroke="#ffffff" '
        'stroke-width="1.2" stroke-linejoin="round"/>'
    ),
    "pause": (
        '<rect x="6.5" y="5" width="4" height="14" rx="1" fill="#ffffff"/>'
        '<rect x="13.5" y="5" width="4" height="14" rx="1" fill="#ffffff"/>'
    ),
    "reset": (
        '<path d="M19.2 12a7.2 7.2 0 1 1-2.1-5.1" fill="none" stroke="#ffffff" '
        'stroke-width="2.2" stroke-linecap="round"/>'
        '<path d="M17.5 3.6 L20.2 8.2 L14.9 8.2 Z" fill="#ffffff"/>'
    ),
    "clear": (
        '<path d="M5.5 7.5 H18.5 M9.5 7.5 V5.2 C9.5 4.6 10 4.2 10.6 4.2 H13.4 '
        'C14 4.2 14.5 4.6 14.5 5.2 V7.5" fill="none" stroke="#ffffff" '
        'stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/>'
        '<path d="M7.5 7.5 L8.3 18.4 C8.4 19.2 9 19.8 9.8 19.8 H14.2 '
        'C15 19.8 15.6 19.2 15.7 18.4 L16.5 7.5" fill="none" stroke="#ffffff" '
        'stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "collapse": (
        '<path d="M6 12 H18" stroke="#ffffff" stroke-width="2.4" stroke-linecap="round"/>'
    ),
    "expand": (
        '<path d="M14.5 5.5 H18.5 V9.5 M9.5 18.5 H5.5 V14.5 M18.3 5.7 L13.5 10.5 M5.7 18.3 L10.5 13.5" '
        'fill="none" stroke="#ffffff" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>'
    ),
    "menu": (
        '<path d="M5 7 H19 M5 12 H19 M5 17 H19" stroke="#ffffff" stroke-width="2.2" stroke-linecap="round"/>'
    ),
    "close": (
        '<path d="M6.5 6.5 L17.5 17.5 M17.5 6.5 L6.5 17.5" stroke="#ffffff" stroke-width="2.2" stroke-linecap="round"/>'
    ),
    "disenchant": (
        '<path d="M12 3 L14.4 9.6 L21 12 L14.4 14.4 L12 21 L9.6 14.4 L3 12 L9.6 9.6 Z" '
        'fill="#ffffff" stroke="#ffffff" stroke-width="0.6" stroke-linejoin="round"/>'
    ),
    "dungeon": (
        '<path d="M5.5 20 V11.5 C5.5 7.4 8.4 4.5 12 4.5 C15.6 4.5 18.5 7.4 18.5 11.5 V20" '
        'fill="none" stroke="#ffffff" stroke-width="2.1" stroke-linecap="round"/>'
        '<path d="M9.2 20 V12.2 C9.2 10.4 10.4 9.2 12 9.2 C13.6 9.2 14.8 10.4 14.8 12.2 V20" '
        'fill="#ffffff" fill-opacity="0.32"/>'
        '<path d="M3.5 20 H20.5" stroke="#ffffff" stroke-width="2.1" stroke-linecap="round"/>'
    ),
    "world": (
        '<circle cx="12" cy="12" r="8" fill="none" stroke="#ffffff" stroke-width="1.9"/>'
        '<path d="M12 4 V20 M4.5 12 H19.5" stroke="#ffffff" stroke-width="1.5" stroke-opacity="0.7"/>'
        '<ellipse cx="12" cy="12" rx="3.8" ry="8" fill="none" stroke="#ffffff" stroke-width="1.6"/>'
    ),
}


def detect_card_bounds(img):
    rgb = img.convert("RGB")
    w, h = rgb.size
    px = rgb.load()
    min_x, max_x, min_y, max_y = w, 0, h, 0
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            if r > 28 or g > 30 or b > 36:
                if x < min_x: min_x = x
                if x > max_x: max_x = x
                if y < min_y: min_y = y
                if y > max_y: max_y = y
    pad = 2
    x0 = max(0, min_x - pad)
    y0 = max(0, min_y - pad)
    x1 = min(w, max_x + pad + 1)
    y1 = min(h, max_y + pad + 1)
    side = max(x1 - x0, y1 - y0)
    cx = (x0 + x1) // 2
    cy = (y0 + y1) // 2
    x0 = max(0, cx - side // 2)
    y0 = max(0, cy - side // 2)
    return (x0, y0, min(w, x0 + side), min(h, y0 + side))


def round_mask(size, radius):
    ss = size * 4
    mask = Image.new("L", (ss, ss), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle([0, 0, ss - 1, ss - 1], radius=radius * 4, fill=255)
    return mask.resize((size, size), Image.Resampling.LANCZOS)


def build_logo():
    img = Image.open(LOGO_SRC).convert("RGBA")
    box = detect_card_bounds(img)
    cropped = img.crop(box)

    png512 = cropped.resize((512, 512), Image.Resampling.LANCZOS)
    png512.putalpha(round_mask(512, 28))
    png512.save(OUT_PNG, format="PNG", optimize=False)

    tga64 = cropped.resize((64, 64), Image.Resampling.LANCZOS)
    tga64.putalpha(round_mask(64, 5))
    tga64.save(OUT_TGA, format="TGA")
    return box


def build_icons():
    os.makedirs(ICON_DIR, exist_ok=True)
    for name, body in ICONS.items():
        svg = (
            '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 24 24">'
            f"{body}</svg>"
        )
        png = subprocess.run(
            ["rsvg-convert", "-w", "32", "-h", "32"],
            input=svg.encode(), check=True, capture_output=True,
        ).stdout
        im = Image.open(io.BytesIO(png)).convert("RGBA")
        im.save(os.path.join(ICON_DIR, f"{name}.tga"), format="TGA")


def build_sheen():
    os.makedirs(SHAPE_DIR, exist_ok=True)
    w, h = 64, 32
    im = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    px = im.load()
    for y in range(h):
        # Smooth cosine top-edge sheen fading cleanly to 0 (no banding)
        t = y / (h - 1)
        alpha = int(round(16 * (1.0 - t) ** 2.2))
        for x in range(w):
            px[x, y] = (238, 240, 245, alpha)
    im.save(os.path.join(SHAPE_DIR, "sheen.tga"), format="TGA")


def main():
    box = build_logo()
    build_icons()
    build_sheen()
    print(f"build_media ok: logo crop={box}, {len(ICONS)} icons + sheen built")


if __name__ == "__main__":
    main()
