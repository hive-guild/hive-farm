#!/usr/bin/env python3
"""Builds visual assets for HIVE Farm:
1. The mark, one family with HIVE Guild Tools and HIVE Combat: the same horse in the same size and place,
   HIVE Farm's carries a money sack. Never move or scale the horse here alone. Sources in docs/art/:
   logo.svg (40 px and more), logo-small.svg (below), minimap.svg (round button, no plate), avatar.svg (CurseForge).
   Built from them: docs/art/logo-512.png, docs/art/icon-256.png, docs/curseforge/art/avatar.png and
   HIVEFarm/Media/Brand/: icon.tga (128), icon-64.tga (chat), icon-round.tga (minimap), icon-frameless.tga
   (no plate), signet.tga (the horse alone, beside the written name) and header.tga (native-size marks and
   wordmarks for the window, HUD and tour, see Media.SetHeader). wordmark.tga is static.
2. Renders 22 64x64 white-on-transparent vector UI icons from one 24-unit grid (uniform 2.25 stroke,
   round caps, tinted in WoW via SetVertexColor, mipmapped down to 12-16 px) into
   HIVEFarm/Media/Icons/*.tga: play, pause, reset, clear, plus, collapse, expand, gear, close, disenchant,
   dungeon, world, bag, chevron-up, chevron-down, coins, open, target, trophy, lock
3. Generates HIVEFarm/Media/Shapes/ assets: 64x32 obsidian top-sheen gradient (sheen.tga) and
   128x128 minimap button shapes (circle.tga, ring.tga)
4. Crops and resizes the dungeon/raid zone portraits from docs/art/zones/*.png -> 64x64
   HIVEFarm/Media/Zones/*.tga

usage: python3 -I tools/build_media.py
"""
import io
import math
import os
import re
import shutil
import subprocess
import sys
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART_DIR = os.path.join(ROOT, "docs", "art")
AVATAR = os.path.join(ROOT, "docs", "curseforge", "art", "avatar.png")
BRAND_DIR = os.path.join(ROOT, "HIVEFarm", "Media", "Brand")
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
    "plus": _stroke('<path d="M12 5.25 V18.75 M5.25 12 H18.75"/>', 2.5),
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
    # The order of the loot list: long to short is the most valuable first, a clock the newest.
    "sort-value": _stroke('<path d="M4.5 6 H19.5 M4.5 12 H15 M4.5 18 H10.5"/>'),
    "sort-latest": _stroke('<circle cx="12" cy="12" r="8.25"/><path d="M12 7.5 V12 L15 14.25"/>'),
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
}


def circle_mask(size, radius):
    ss = size * 4
    mask = Image.new("L", (ss, ss), 0)
    draw = ImageDraw.Draw(mask)
    c = ss / 2.0
    r = radius * 4.0
    draw.ellipse([c - r, c - r, c + r, c + r], fill=255)
    return mask.resize((size, size), Image.Resampling.BOX)


def read_svg(name):
    with open(os.path.join(ART_DIR, name), encoding="utf-8") as src:
        return src.read()


def render_svg(svg, size):
    png = subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size)],
                         input=svg.encode(), check=True, capture_output=True).stdout
    return Image.open(io.BytesIO(png)).convert("RGBA")


def bare(svg):
    """The mark without its dark plate."""
    out, n = re.subn(r'<rect width="400" height="400"[^>]*/>', "", svg, count=1)
    if n != 1:
        raise ValueError("the mark's plate was not found")
    return out


def horse_alone(svg):
    """Only the horse, cut close: 330 of the 400 units around its middle."""
    horse = re.search(r'<svg x=.*?</svg>', svg, re.S).group(0)
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="35 5 330 330">{horse}</svg>'


def bleed(im, colour=(255, 255, 255)):
    """No dark fringe when the game filters the texture: transparent pixels carry the horse's white."""
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            if px[x, y][3] == 0:
                px[x, y] = (*colour, 0)
    return im


def build_logo():
    big, small = read_svg("logo.svg"), read_svg("logo-small.svg")
    render_svg(big, 512).save(os.path.join(ART_DIR, "logo-512.png"))
    render_svg(small, 256).save(os.path.join(ART_DIR, "icon-256.png"))
    render_svg(read_svg("avatar.svg"), 400).convert("RGB").save(AVATAR)

    def tga(im, name):
        im.save(os.path.join(BRAND_DIR, name + ".tga"), format="TGA")

    tga(render_svg(small, 128), "icon")
    tga(render_svg(small, 64), "icon-64")
    tga(bleed(render_svg(bare(small), 128)), "icon-frameless")
    tga(bleed(render_svg(horse_alone(big), 128)), "signet")
    # The 36-unit button as in HIVE Combat: the mark stands 2 units clear of its edge, so the horse has the same
    # size there and the sack ends inside the ring (inner edge r=57.7).
    disc = Image.new("RGBA", (128, 128), (11, 13, 17, 255))
    disc.putalpha(circle_mask(128, 55.5))
    disc.alpha_composite(render_svg(read_svg("minimap.svg"), 114), (7, 7))
    tga(disc, "icon-round")
    build_header(horse_alone(big), bare(small))


def small_wordmark(master, w, h):
    """Grid-fit the straight strokes in the 153x36 original. Resample its diagonal V."""
    im = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    draw = ImageDraw.Draw(im)
    white = (255, 255, 255, 255)
    red = master.getpixel((55, 4))
    def x(v):
        return round(v * w / 153)

    def stroke(l, t, r, b, color=white):
        draw.rectangle((l, t, r - 1, b - 1), fill=color)

    stem = 4 if h > 16 else 3
    bar = 2 if h == 14 else 3
    mid = (h - bar) // 2
    stroke(0, 0, stem, h)
    stroke(x(36) - stem, 0, x(36), h)
    stroke(stem, mid, x(36) - stem, mid + bar)
    stroke(x(52), 0, x(52) + stem, stem, red)
    stroke(x(52), stem + 1, x(52) + stem, h)
    v = master.crop((68, 1, 110, 35)).getchannel("A")
    v = v.resize((x(110) - x(68), h), Image.Resampling.LANCZOS)
    im.paste(white, (x(68), 0, x(110), h), v.filter(ImageFilter.UnsharpMask(0.6, 55, 4)))
    stroke(x(121), 0, x(121) + stem, h)
    stroke(x(121), 0, w, bar)
    stroke(x(121), mid, x(146), mid + bar)
    stroke(x(121), h - bar, w, h)
    return im


def build_header(horse, mark):
    # Same rects as Media.SetHeader. Leave gutters for fractional UI scales.
    atlas = Image.new("RGBA", (128, 128), (255, 255, 255, 0))
    for svg, rects in ((horse, ((2, 1, 20), (24, 1, 26), (52, 1, 30), (84, 1, 34), (84, 37, 39))),
                       (mark, ((2, 37, 20), (24, 37, 26), (52, 37, 30)))):
        for x, y, size in rects:
            atlas.paste(bleed(render_svg(svg, size)), (x, y))
    master = Image.open(os.path.join(BRAND_DIR, "wordmark.tga")).convert("RGBA")
    atlas.paste(small_wordmark(master, 60, 14), (2, 75))
    atlas.paste(small_wordmark(master, 68, 16), (2, 90))
    atlas.paste(small_wordmark(master, 90, 21), (2, 107))
    atlas.save(os.path.join(BRAND_DIR, "header.tga"), format="TGA")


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


# Eyes, tusks and crown must survive both the 8% in-client crop and the
# 14px Micro bar. Coordinates refer to the original model renders.
PORTRAIT_CROP = {
    "barrow-deeps": (8, 39, 166),
    "hyjal-summit": (36, 27, 166),
    "onyxia": (38, 65, 182),
    "blackmaw-hold": (105, 30, 106),
    "stratholme": (96, 0, 52),
}

# Fill the transparent parts of the two dark dungeon renders. Preserve the
# model's contours and lift its shadow detail before the small-size resample.
DUNGEON_GROUND = {"blackmaw-hold": "#382524", "stratholme": "#273c50"}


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
        if slug in PORTRAIT_CROP:
            expected = 250 if slug in DUNGEON_GROUND else 256
            if (w, h) != (expected, expected):
                raise ValueError(f"{slug} crop expects the original {expected}px render")
            x0, y0, side = PORTRAIT_CROP[slug]
        else:
            side = int(round(min(w, h) * 0.94))
            x0 = max(0, (w - side) // 2)
            y0 = max(0, int(round((h - side) * 0.42)))
        cropped = im.crop((x0, y0, x0 + side, y0 + side))
        if slug in DUNGEON_GROUND:
            rgb = ImageEnhance.Brightness(cropped.convert("RGB")).enhance(1.2)
            rgb = rgb.point(lambda channel: round(255 * (channel / 255) ** 0.72))
            model = ImageEnhance.Color(rgb).enhance(1.16)
            model.putalpha(cropped.getchannel("A"))
            cropped = Image.new("RGBA", model.size, DUNGEON_GROUND[slug])
            cropped.alpha_composite(model)
        tga64 = cropped.resize((64, 64), Image.Resampling.LANCZOS)
        if slug in PORTRAIT_CROP:
            if slug not in DUNGEON_GROUND:
                tga64 = ImageEnhance.Brightness(tga64).enhance(1.09)
            tga64 = tga64.filter(ImageFilter.UnsharpMask(radius=1.05, percent=85, threshold=3))
        tga64.save(os.path.join(ZONE_DIR, f"{slug}.tga"), format="TGA")
        built += 1
    return built


def main():
    _require_rsvg()
    build_logo()
    build_icons()
    build_sheen()
    zones = build_zones()
    print(f"build_media ok: mark, {len(ICONS)} icons + {zones} zone icon(s) + sheen built")


if __name__ == "__main__":
    main()
