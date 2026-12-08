#!/usr/bin/env python3
"""Builds all visual assets for HIVE Farm:
1. Crops Christian's chosen logo (docs/art/logo-2c-ohne-text-ecke.png) tightly to its
   rounded obsidian card with silky alpha corners -> docs/art/logo-512.png & HIVEFarm/Media/Brand/icon.tga
2. Renders crisp 32x32 white-alpha vector UI icons (tinted in WoW via SetVertexColor) into
   HIVEFarm/Media/Icons/*.tga: play, pause, reset, clear, collapse, expand, gear, close, disenchant, dungeon, world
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
        '<rect x="4.5" y="9.2" width="15" height="5.6" rx="1.6" fill="none" stroke="#ffffff" stroke-width="1.9"/>'
        '<line x1="7.5" y1="12" x2="12.5" y2="12" stroke="#ffffff" stroke-width="1.9" stroke-linecap="round"/>'
    ),
    "expand": (
        '<rect x="4.5" y="5" width="15" height="14" rx="1.8" fill="none" stroke="#ffffff" stroke-width="1.8"/>'
        '<line x1="4.5" y1="9.5" x2="19.5" y2="9.5" stroke="#ffffff" stroke-width="1.6"/>'
        '<line x1="8" y1="13.8" x2="14" y2="13.8" stroke="#ffffff" stroke-width="1.8" stroke-linecap="round"/>'
    ),
    "gear": (
        '<path fill="#ffffff" fill-rule="evenodd" d="'
        'M10.2 2.4 H13.8 L14.4 5.2 C15.2 5.4 16 5.8 16.7 6.2 L19.2 4.7 L21.7 7.2 L20.2 9.7 '
        'C20.6 10.4 21 11.2 21.2 12 L24 12.6 V16.2 L21.2 16.8 '
        'C21 17.6 20.6 18.4 20.2 19.1 L21.7 21.6 L19.2 24.1 L16.7 22.6 '
        'C16 23 15.2 23.4 14.4 23.6 L13.8 26.4 H10.2 L9.6 23.6 '
        'C8.8 23.4 8 23 7.3 22.6 L4.8 24.1 L2.3 21.6 L3.8 19.1 '
        'C3.4 18.4 3 17.6 2.8 16.8 L0 16.2 V12.6 L2.8 12 '
        'C3 11.2 3.4 10.4 3.8 9.7 L2.3 7.2 L4.8 4.7 L7.3 6.2 '
        'C8 5.8 8.8 5.4 9.6 5.2 Z '
        'M12 10.4 A4 4 0 1 0 12 18.4 A4 4 0 1 0 12 10.4 Z'
        '" transform="translate(1.2, -1.2) scale(0.9)"/>'
    ),
    "close": (
        '<path d="M7 7 L17 17 M17 7 L7 17" stroke="#ffffff" stroke-width="2" stroke-linecap="round"/>'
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

    tga128 = cropped.resize((128, 128), Image.Resampling.LANCZOS)
    tga128.putalpha(round_mask(128, 9))
    tga128.save(OUT_TGA, format="TGA")
    return box


def build_icons():
    os.makedirs(ICON_DIR, exist_ok=True)
    for name, body in ICONS.items():
        svg = (
            '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24">'
            f"{body}</svg>"
        )
        png = subprocess.run(
            ["rsvg-convert", "-w", "64", "-h", "64"],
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
