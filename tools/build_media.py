#!/usr/bin/env python3
"""Builds all visual assets for HIVE Farm:
1. Crops Christian's chosen logo (docs/art/logo-2c-ohne-text-ecke.png) tightly to its
   rounded obsidian card with silky alpha corners -> docs/art/logo-512.png & HIVEFarm/Media/Brand/icon.tga
2. Renders 64x64 white-on-transparent vector UI icons from one 24-unit grid (uniform 2.25 stroke,
   round caps, tinted in WoW via SetVertexColor, mipmapped down to 12-16 px) into
   HIVEFarm/Media/Icons/*.tga: play, pause, reset, clear, collapse, expand, gear, close, disenchant,
   dungeon, world, bag, chevron-up, chevron-down, coins, open, check, target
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

# --- UI icons -------------------------------------------------------------------------------
# One visual language on a 24-unit grid: uniform 2.25 stroke (= 6 px at 64, 1.5 px at 16),
# round caps/joins, ~2 units inner margin, optically balanced mass. Outer silhouette edges sit
# on multiples of 1.5 units wherever possible, so they land on pixel edges at 16 px (64 -> 16).
# Rule for 12 px legibility: no gap and no detail below ~2 units.
SW = 2.25
W = "#ffffff"


def _stroke(body, width=SW):
    return (
        f'<g fill="none" stroke="{W}" stroke-width="{width}" '
        f'stroke-linecap="round" stroke-linejoin="round">{body}</g>'
    )


def _gear(teeth=8, r_tip=9.0, r_root=6.9, tip_half=8.5, root_half=14.0, hole=3.4):
    """Clean n-tooth gear: trapezoid teeth, softened by a thin round-join stroke, masked hole."""
    import math
    pts = []
    step = 360.0 / teeth
    for i in range(teeth):
        a = i * step - 90.0
        for ang, r in (
            (a - root_half, r_root),
            (a - tip_half, r_tip),
            (a + tip_half, r_tip),
            (a + root_half, r_root),
        ):
            t = math.radians(ang)
            pts.append(f"{12 + r * math.cos(t):.3f} {12 + r * math.sin(t):.3f}")
    d = "M" + " L".join(pts) + " Z"
    return (
        '<defs><mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="24" height="24">'
        '<rect width="24" height="24" fill="#fff"/>'
        f'<circle cx="12" cy="12" r="{hole}" fill="#000"/></mask></defs>'
        f'<path mask="url(#m)" d="{d}" fill="{W}" stroke="{W}" stroke-width="1.2" '
        'stroke-linejoin="round"/>'
    )


ICONS = {
    # Filled, rounded triangle, nudged right so its visual centre sits on the grid centre.
    "play": (
        f'<path d="M8.25 5.25 L18.75 12 L8.25 18.75 Z" fill="{W}" stroke="{W}" '
        'stroke-width="2.25" stroke-linejoin="round"/>'
    ),
    # Two solid bars, 3 px wide / 2 px apart at 16 px, every edge on the 1.5 grid.
    "pause": (
        f'<rect x="6" y="4.5" width="4.5" height="15" rx="1.2" fill="{W}"/>'
        f'<rect x="13.5" y="4.5" width="4.5" height="15" rx="1.2" fill="{W}"/>'
    ),
    # Open circle (gap top-right) with a solid arrow head: "run it again".
    "reset": _stroke(
        '<path d="M19.25 12 A7.25 7.25 0 1 1 12 4.75"/>'
    ) + f'<path d="M11.25 1.5 L16.25 4.75 L11.25 8 Z" fill="{W}" stroke="{W}" '
        'stroke-width="1" stroke-linejoin="round"/>',
    # Bin: lid bar with handle, straight body with rounded bottom.
    "clear": _stroke(
        '<path d="M4.5 6.75 H19.5"/>'
        '<path d="M9 6.75 V4.5 H15 V6.75"/>'
        '<path d="M6.75 6.75 V18 A2.25 2.25 0 0 0 9 20.25 H15 A2.25 2.25 0 0 0 17.25 18 V6.75"/>'
    ),
    # Two chevrons pressing onto a centre line: "squeeze into the one-line bar".
    "collapse": _stroke(
        '<path d="M7.5 3 L12 7.5 L16.5 3"/>'
        '<path d="M7.5 21 L12 16.5 L16.5 21"/>'
        '<path d="M5.25 12 H18.75"/>'
    ),
    # Counterpart: chevrons pushing away from the centre line: "open up to the card".
    "expand": _stroke(
        '<path d="M7.5 7.5 L12 3 L16.5 7.5"/>'
        '<path d="M7.5 16.5 L12 21 L16.5 16.5"/>'
        '<path d="M5.25 12 H18.75"/>'
    ),
    "gear": _gear(),
    "close": _stroke('<path d="M6.375 6.375 L17.625 17.625 M17.625 6.375 L6.375 17.625"/>'),
    # Four-point sparkle with gently concave flanks, tips softened.
    "disenchant": (
        f'<path d="M12 2.75 C12.9 9.2 14.8 11.1 21.25 12 C14.8 12.9 12.9 14.8 12 21.25 '
        f'C11.1 14.8 9.2 12.9 2.75 12 C9.2 11.1 11.1 9.2 12 2.75 Z" fill="{W}" stroke="{W}" '
        'stroke-width="1.2" stroke-linejoin="round"/>'
    ),
    # Stone arch on a ground line, soft glowing doorway inside.
    "dungeon": (
        f'<path d="M9.75 20.25 V13.5 A2.25 2.25 0 0 1 14.25 13.5 V20.25 Z" fill="{W}" fill-opacity="0.45"/>'
        + _stroke(
            '<path d="M5.25 20.25 V11.25 A6.75 6.75 0 0 1 18.75 11.25 V20.25"/>'
            '<path d="M3 20.25 H21"/>'
        )
    ),
    # Globe reduced to rim + one meridian + equator so it survives 12 px.
    "world": _stroke(
        '<circle cx="12" cy="12" r="8.625"/>'
        '<ellipse cx="12" cy="12" rx="3.75" ry="8.625"/>'
        '<path d="M3.75 12 H20.25"/>'
    ),
    # Loot pouch: round belly, tied neck, flared top (a plain rucksack reads as a padlock).
    "bag": _stroke(
        '<path d="M9 7.5 C6 9.75 4.5 12.75 4.5 15.75 C4.5 18.6 6.6 20.25 9.75 20.25 H14.25 '
        'C17.4 20.25 19.5 18.6 19.5 15.75 C19.5 12.75 18 9.75 15 7.5"/>'
        '<path d="M9 7.5 H15"/>'
        '<path d="M9 7.5 L7.5 3.75 H16.5 L15 7.5"/>'
    ),
    "chevron-up": _stroke('<path d="M5.25 15.375 L12 8.625 L18.75 15.375"/>', 2.5),
    "chevron-down": _stroke('<path d="M5.25 8.625 L12 15.375 L18.75 8.625"/>', 2.5),
    # Two overlapping coins; the back one is cut clear of the front one by a mask
    # (a vertical stack would read as a database icon).
    "coins": (
        '<defs><mask id="c" maskUnits="userSpaceOnUse" x="0" y="0" width="24" height="24">'
        '<rect width="24" height="24" fill="#fff"/>'
        '<circle cx="14.25" cy="14.25" r="8.25" fill="#000"/></mask></defs>'
        + _stroke(
            '<circle cx="9.75" cy="9.75" r="6.375" mask="url(#c)"/>'
            '<circle cx="14.25" cy="14.25" r="6"/>'
        )
    ),
    # Chest with its lid flipped back and the latch showing: "open containers".
    "open": _stroke(
        '<rect x="3.75" y="11.25" width="16.5" height="9" rx="1.5"/>'
        '<path d="M3.75 11.25 L8.25 3.75 H20.25 V11.25"/>'
        '<path d="M12 11.25 V15"/>'
    ),
    "check": _stroke('<path d="M4.875 12.75 L9.75 17.25 L19.125 6.75"/>', 2.5),
    # Goal flag on a pole (a bullseye's rings mush together at 12 px).
    "target": _stroke('<path d="M6.75 20.25 V3.75"/>') + (
        f'<path d="M6.75 4.5 H18 L15 8.25 L18 12 H6.75 Z" fill="{W}" stroke="{W}" '
        'stroke-width="2.25" stroke-linejoin="round"/>'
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
