#!/usr/bin/env python3
"""Builds visual assets for HIVE Farm:
1. Crops the master logo (docs/art/logo-2c-ohne-text-ecke.png) tightly to its rounded obsidian card
   and extracts the transparent motif -> docs/art/logo-512.png & HIVEFarm/Media/Brand/ variants:
   icon.tga (128x128), icon-64.tga (64x64), icon-round.tga (128x128 minimap medallion), and
   icon-frameless.tga (128x128). (HIVEFarm/Media/Brand/wordmark.tga is maintained as a static asset.)
2. Renders 20 64x64 white-on-transparent vector UI icons from one 24-unit grid (uniform 2.25 stroke,
   round caps, tinted in WoW via SetVertexColor, mipmapped down to 12-16 px) into
   HIVEFarm/Media/Icons/*.tga: play, pause, reset, clear, collapse, expand, gear, close, disenchant,
   dungeon, world, bag, chevron-up, chevron-down, coins, open, target, trophy, lock, chart
3. Generates HIVEFarm/Media/Shapes/ assets: 64x32 obsidian top-sheen gradient (sheen.tga) and
   128x128 minimap button shapes (circle.tga, ring.tga)
4. Crops and resizes 27 dungeon/raid zone portraits from docs/art/zones/*.png -> 64x64
   HIVEFarm/Media/Zones/*.tga

usage: python3 -I tools/build_media.py
"""
from collections import deque
import io
import math
import os
import shutil
import subprocess
import sys
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOGO_SRC = os.path.join(ROOT, "docs", "art", "logo-2c-ohne-text-ecke.png")
OUT_PNG = os.path.join(ROOT, "docs", "art", "logo-512.png")
OUT_TGA = os.path.join(ROOT, "HIVEFarm", "Media", "Brand", "icon.tga")
OUT_TGA_CHAT = os.path.join(ROOT, "HIVEFarm", "Media", "Brand", "icon-64.tga")
OUT_TGA_ROUND = os.path.join(ROOT, "HIVEFarm", "Media", "Brand", "icon-round.tga")
OUT_TGA_FRAMELESS = os.path.join(ROOT, "HIVEFarm", "Media", "Brand", "icon-frameless.tga")
ICON_DIR = os.path.join(ROOT, "HIVEFarm", "Media", "Icons")
SHAPE_DIR = os.path.join(ROOT, "HIVEFarm", "Media", "Shapes")
ZONE_SRC_DIR = os.path.join(ROOT, "docs", "art", "zones")
ZONE_DIR = os.path.join(ROOT, "HIVEFarm", "Media", "Zones")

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


def _gear(teeth=8, r_tip=9.0, r_root=6.9, tip_half=8.5, root_half=14.0, hole=4.2):
    """Clean n-tooth gear: trapezoid teeth, softened by a thin round-join stroke, masked hole."""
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
    "close": _stroke('<path d="M5.5 5.5 L18.5 18.5 M18.5 5.5 L5.5 18.5"/>', 2.4),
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
    # Goal flag on a pole (a bullseye's rings mush together at 12 px).
    "target": _stroke('<path d="M6.75 20.25 V3.75"/>') + (
        f'<path d="M6.75 4.5 H18 L15 8.25 L18 12 H6.75 Z" fill="{W}" stroke="{W}" '
        'stroke-width="2.25" stroke-linejoin="round"/>'
    ),
    # Personal best trophy cup (clean silhouette readable at 12 px).
    "trophy": _stroke(
        '<path d="M7.5 4.5 H16.5 V10.5 A4.5 4.5 0 0 1 12 15 A4.5 4.5 0 0 1 7.5 10.5 Z"/>'
        '<path d="M7.5 6.75 H4.5 V9 A3 3 0 0 0 7.5 12"/>'
        '<path d="M16.5 6.75 H19.5 V9 A3 3 0 0 1 16.5 12"/>'
        '<path d="M12 15 V19.5"/>'
        '<path d="M8.25 19.5 H15.75"/>'
    ),
    # Padlock for locked HUD cue and disabled Reset state.
    "lock": _stroke(
        '<rect x="5.25" y="10.5" width="13.5" height="9.75" rx="1.5"/>'
        '<path d="M8.25 10.5 V7.5 A3.75 3.75 0 0 1 15.75 7.5 V10.5"/>'
    ) + f'<circle cx="12" cy="15.25" r="1.4" fill="{W}"/>',
    # Three ascending comparison bars for Spot Comparison header.
    "chart": _stroke(
        '<path d="M4.5 19.5 V13.5"/>'
        '<path d="M12 19.5 V6"/>'
        '<path d="M19.5 19.5 V10.5"/>',
        2.6,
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


def circle_mask(size, radius):
    ss = size * 4
    mask = Image.new("L", (ss, ss), 0)
    draw = ImageDraw.Draw(mask)
    c = ss / 2.0
    r = radius * 4.0
    draw.ellipse([c - r, c - r, c + r, c + r], fill=255)
    return mask.resize((size, size), Image.Resampling.BOX)


def extract_motif_transparent(png512):
    """Extracts the HIVE knight + golden coins without the obsidian card or left yellow bar."""
    w, h = png512.size
    # Strip the left vertical card stripe (x < 42) and outer card bezel (14px)
    sub = png512.crop((42, 14, w - 14, h - 14)).convert("RGBA")
    sw, sh = sub.size
    px = sub.load()
    visited = [[False] * sw for _ in range(sh)]
    q = deque()
    for x in range(sw):
        for y in (0, sh - 1):
            r, g, b, _ = px[x, y]
            if max(r, g, b) < 48:
                visited[y][x] = True
                q.append((x, y))
    for y in range(sh):
        for x in (0, sw - 1):
            if not visited[y][x]:
                r, g, b, _ = px[x, y]
                if max(r, g, b) < 48:
                    visited[y][x] = True
                    q.append((x, y))
    while q:
        cx, cy = q.popleft()
        px[cx, cy] = (0, 0, 0, 0)
        for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
            if 0 <= nx < sw and 0 <= ny < sh and not visited[ny][nx]:
                r, g, b, _ = px[nx, ny]
                if max(r, g, b) < 48:
                    visited[ny][nx] = True
                    q.append((nx, ny))
    # Softly de-halo 1px border pixels touching transparent background
    for y in range(1, sh - 1):
        for x in range(1, sw - 1):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            lum = max(r, g, b)
            if lum < 90 and (
                px[x - 1, y][3] == 0 or px[x + 1, y][3] == 0
                or px[x, y - 1][3] == 0 or px[x, y + 1][3] == 0
            ):
                na = int(round(255 * max(0.0, (lum - 28) / 62.0)))
                px[x, y] = (r, g, b, na)
    bbox = sub.getbbox()
    if bbox:
        sub = sub.crop(bbox)
    return sub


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

    tga64 = cropped.resize((64, 64), Image.Resampling.LANCZOS)
    tga64.putalpha(round_mask(64, 5))
    tga64.save(OUT_TGA_CHAT, format="TGA")

    motif = extract_motif_transparent(png512)
    mw, mh = motif.size
    # Frameless transparent mark (128x128, centered with subtle 6% pad, zero dark square card)
    fl_canvas = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    fl_scale = min(464 / mw, 464 / mh)
    fl_sz = (int(round(mw * fl_scale)), int(round(mh * fl_scale)))
    fl_motif = motif.resize(fl_sz, Image.Resampling.LANCZOS)
    fl_canvas.alpha_composite(fl_motif, ((512 - fl_sz[0]) // 2, (512 - fl_sz[1]) // 2))
    fl_canvas.resize((128, 128), Image.Resampling.LANCZOS).save(OUT_TGA_FRAMELESS, format="TGA")

    # Round standalone minimap medallion (128x128, strictly clipped inside r=56 < ring inner r=57.7)
    rd_canvas = Image.new("RGBA", (512, 512), (11, 13, 17, 255))
    rd_scale = min(344 / mw, 344 / mh)
    rd_sz = (int(round(mw * rd_scale)), int(round(mh * rd_scale)))
    rd_motif = motif.resize(rd_sz, Image.Resampling.LANCZOS)
    rd_canvas.alpha_composite(rd_motif, ((512 - rd_sz[0]) // 2, (512 - rd_sz[1]) // 2))
    rd128 = rd_canvas.resize((128, 128), Image.Resampling.LANCZOS)
    rd128.putalpha(circle_mask(128, 55.5))
    rd128.save(OUT_TGA_ROUND, format="TGA")
    return box


def _require_rsvg():
    if not shutil.which("rsvg-convert"):
        sys.exit("build_media: rsvg-convert nicht gefunden (librsvg installieren)")


def build_icons():
    _require_rsvg()
    os.makedirs(ICON_DIR, exist_ok=True)
    white = Image.new("L", (64, 64), 255)
    for name, body in ICONS.items():
        svg = (
            '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24">'
            f"{body}</svg>"
        )
        png = subprocess.run(
            ["rsvg-convert", "-w", "64", "-h", "64"],
            input=svg.encode(), check=True, capture_output=True,
        ).stdout
        # Keep RGB pure white everywhere (even where alpha == 0) so WoW's GPU TRILINEAR
        # mipmaps never bleed black fringes into thin diagonal strokes when minified.
        alpha = Image.open(io.BytesIO(png)).convert("RGBA").getchannel("A")
        im = Image.merge("RGBA", (white, white, white, alpha))
        im.save(os.path.join(ICON_DIR, f"{name}.tga"), format="TGA")


def build_sheen():
    _require_rsvg()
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

    # Smooth 128x128 circle & ring for standalone minimap button (matches HIVE Guild Tools / Combat)
    shapes = {
        "circle": '<circle cx="64" cy="64" r="61" fill="#ffffff"/>',
        "ring": '<circle cx="64" cy="64" r="59.5" fill="none" stroke="#ffffff" stroke-width="3.6"/>',
    }
    white128 = Image.new("L", (128, 128), 255)
    for name, body in shapes.items():
        svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">{body}</svg>'
        png = subprocess.run(
            ["rsvg-convert", "-w", "128", "-h", "128"],
            input=svg.encode(), check=True, capture_output=True,
        ).stdout
        alpha = Image.open(io.BytesIO(png)).convert("RGBA").getchannel("A")
        Image.merge("RGBA", (white128, white128, white128, alpha)).save(
            os.path.join(SHAPE_DIR, f"{name}.tga"), format="TGA"
        )


def build_zones():
    os.makedirs(ZONE_DIR, exist_ok=True)
    if not os.path.isdir(ZONE_SRC_DIR):
        return 0
    built = 0
    for fn in sorted(os.listdir(ZONE_SRC_DIR)):
        if not fn.lower().endswith(".png"):
            continue
        slug = os.path.splitext(fn)[0]
        src = os.path.join(ZONE_SRC_DIR, fn)
        im = Image.open(src).convert("RGBA")
        w, h = im.size
        # Tight center-square crop (94%) so the boss face fills WoW's 0.08..0.92 icon viewport cleanly
        side = int(round(min(w, h) * 0.94))
        x0 = max(0, (w - side) // 2)
        y0 = max(0, int(round((h - side) * 0.42)))
        cropped = im.crop((x0, y0, min(w, x0 + side), min(h, y0 + side)))
        tga64 = cropped.resize((64, 64), Image.Resampling.LANCZOS)
        tga64.save(os.path.join(ZONE_DIR, f"{slug}.tga"), format="TGA")
        built += 1
    return built


def main():
    _require_rsvg()
    box = build_logo()
    build_icons()
    build_sheen()
    zones = build_zones()
    print(f"build_media ok: logo crop={box}, {len(ICONS)} icons + {zones} zone icon(s) + sheen built")


if __name__ == "__main__":
    main()
