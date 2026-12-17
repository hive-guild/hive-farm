#!/usr/bin/env python3
"""Compose the CurseForge showcase and gallery PNGs from offline UI preview renders.

Expects @2x renders + .work/json from ./tools/preview/run.sh <preview_dir>
(run with HIVEFARM_ICON_CACHE populated so all Blizzard icons are 1:1 originals).

Outputs the gallery from gallery.json and the German announcement image.
The cover uses the Forever client's Stratholme journal texture (FileDataID 608177,
saved as zone-608177.png in HIVEFARM_ICON_CACHE). Both languages are required.

usage:
  HIVEFARM_ICON_CACHE=/path/to/cache python3 -I tools/curseforge/build_showcase.py /tmp/hivefarm-preview
"""
import json
import os
import sys
from pathlib import Path

sys.dont_write_bytecode = True

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ART_DIR = os.path.join(ROOT, "docs", "curseforge", "art")
SOURCES = Path(ART_DIR).parent / "sources"
FONT_DIR = os.path.join(ROOT, "HIVEFarm", "Media", "Fonts")
FONT_BOLD = os.path.join(FONT_DIR, "Inter-SemiBold.ttf")

_PREVIEW_DIR = os.path.join(ROOT, "tools", "preview")
if _PREVIEW_DIR not in sys.path:
    sys.path.insert(0, _PREVIEW_DIR)
import render  # noqa: E402


def crop_exact(preview_dir, name, frame_ids=None, pad_px=0):
    """Crop the exact UI frame bounds from a @2x preview (optional backdrop padding in px)."""
    json_path = os.path.join(preview_dir, ".work", "json", f"{name}.json")
    img_path = os.path.join(preview_dir, f"{name}@2x.png")
    with open(json_path, "r", encoding="utf-8") as fh:
        doc = json.load(fh)
    im = Image.open(img_path).convert("RGBA")
    scene = render.Scene(doc)
    crop = render.collect_focus_rect(scene)
    cv = render.Canvas(crop, 2, scene.H)

    if frame_ids:
        want = set(frame_ids)
        nodes = [n for n in scene.order if n.visible and (n.id in want or n.d.get("name") in want)]
    else:
        nodes = [scene.nodes[fid] for fid in (doc.get("focus") or []) if fid in scene.nodes and scene.nodes[fid].visible]
    xs0, ys0, xs1, ys1 = [], [], [], []
    for n in nodes:
        r = scene.rect(n)
        if not r:
            continue
        x0, y0, x1, y1 = cv.px(r)
        xs0.append(x0)
        ys0.append(y0)
        xs1.append(x1)
        ys1.append(y1)
    if not xs0:
        raise RuntimeError(f"no visible frame bounds found in {json_path} (frame_ids={frame_ids!r})")
    box = (
        max(0, min(xs0) - pad_px),
        max(0, min(ys0) - pad_px),
        min(im.size[0], max(xs1) + pad_px),
        min(im.size[1], max(ys1) + pad_px),
    )
    if name.startswith("window-"):
        # Use the real top edge of the footer so the crop follows UI changes.
        # Release branding and the version line belong outside the gallery.
        footers = [n.parent for n in scene.order if n.visible and n.kind == "FontString"
                   and n.d.get("text", "").startswith("HIVE Farm ") and "WoW Forever" in n.d["text"]]
        if len(footers) != 1:
            raise ValueError(f"Check the window footer in {name}")
        bottom = cv.px(scene.rect(footers[0]))[1]
        box = (*box[:3], bottom)
    return im.crop(box)


def make_backdrop(w, h, variant=0):
    """Calm Obsidian backdrop with faint HIVE accent ambient glows."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    tx = xx / float(w)
    ty = yy / float(h)

    r = 12.0 * (1.0 - ty) + 8.0 * ty
    g = 15.0 * (1.0 - ty) + 10.0 * ty
    b = 21.0 * (1.0 - ty) + 14.0 * ty

    if variant == 0:
        glows = [
            (0.16, 0.18, 0.28, 0.34, 1.6, (20.0, 4.5, 8.0)),
            (0.68, 0.20, 0.34, 0.36, 1.7, (4.5, 15.0, 11.0)),
            (0.18, 0.84, 0.26, 0.28, 1.9, (14.0, 10.5, 3.5)),
        ]
    elif variant == 1:
        glows = [
            (0.26, 0.22, 0.34, 0.36, 1.7, (16.0, 12.0, 4.0)),
            (0.82, 0.20, 0.26, 0.30, 1.8, (15.0, 6.0, 22.0)),
            (0.80, 0.78, 0.28, 0.30, 1.8, (5.0, 14.0, 10.0)),
        ]
    else:
        glows = [
            (0.24, 0.24, 0.32, 0.38, 1.7, (5.0, 15.0, 11.0)),
            (0.76, 0.24, 0.32, 0.38, 1.7, (19.0, 5.0, 8.0)),
        ]

    for cx, cy, sx, sy, k, (cr, cg, cb) in glows:
        d = ((tx - cx) / sx) ** 2 + ((ty - cy) / sy) ** 2
        glow = np.exp(-d * k)
        r += glow * cr
        g += glow * cg
        b += glow * cb

    arr = np.stack([r, g, b, np.full_like(r, 255.0)], axis=-1)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def paste_panel(canvas, panel, x, y, target_w):
    """Paste a cleanly Lanczos-scaled UI panel with soft elevation shadow and subtle outer rim."""
    pw, ph = panel.size
    target_h = round(ph * target_w / pw)
    if x < 1 or y < 1 or x + target_w >= canvas.width or y + target_h >= canvas.height:
        raise ValueError(f"Panel would be cropped at {x},{y} ({target_w}x{target_h})")
    scaled = panel.resize((target_w, target_h), Image.Resampling.LANCZOS)

    pad = 28
    shadow = Image.new("RGBA", (target_w + pad * 2, target_h + pad * 2), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        (pad, pad + 6, pad + target_w, pad + target_h + 6),
        radius=4,
        fill=(0, 0, 0, 145),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=14))
    canvas.alpha_composite(shadow, (x - pad, y - pad))
    canvas.alpha_composite(scaled, (x, y))

    draw = ImageDraw.Draw(canvas)
    draw.rectangle((x - 1, y - 1, x + target_w, y + target_h), outline=(46, 54, 68, 130), width=1)
    return target_h


WHITE = "#f3f5f9"
GOLD = "#ffcf54"
MUTED = "#b8c2d0"


def label(draw, x, y, text, size, color=WHITE, *, anchor="ls", regular=False):
    path = os.path.join(FONT_DIR, "Inter-Regular.ttf") if regular else FONT_BOLD
    font = ImageFont.truetype(path, size)
    draw.text((x, y), text, font=font, fill=color, anchor=anchor)


def save_canvas(canvas, filename):
    w, h = canvas.size
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, w - 1, h - 1), outline=(36, 42, 54, 255), width=1)
    os.makedirs(ART_DIR, exist_ok=True)
    out = os.path.join(ART_DIR, filename)
    canvas.convert("RGB").save(out, "PNG", optimize=True)
    print(f"wrote {os.path.relpath(out, ROOT)} ({w}x{h})")


def fade_scene(scene, width, left, right, opacity, *, shade_title=False):
    """Keep the original scene visible where it won't compete with the copy."""
    w, h = 1200, 630
    canvas = Image.new("RGBA", (w, h), "#0b0d11")
    scene = scene.convert("RGB").resize((width, h), Image.Resampling.LANCZOS)
    x = np.arange(width, dtype=np.float32) + (w - width)
    a = np.clip((x - left) / (right - left), 0, 1)
    mix = opacity * a * a * (3 - 2 * a)
    if shade_title:
        # Keep the entire scene, including the floor underneath the HUD.
        y = np.arange(h, dtype=np.float32)[:, None]
        mix = (.11 + mix) * (.60 + .40 * np.minimum(y / 205, 1))
    mask = Image.fromarray(np.rint(255 * mix).astype(np.uint8).reshape(-1, width)).resize(scene.size)
    canvas.paste(scene, (w - width, 0), mask)
    return canvas


def wordmark(canvas, x, y):
    brand = Path(ROOT) / "HIVEFarm/Media/Brand"
    horse = Image.open(brand / "icon-frameless.tga").convert("RGBA")
    mark = Image.open(brand / "wordmark.tga").convert("RGBA")
    canvas.alpha_composite(horse.resize((62, 62), Image.Resampling.LANCZOS), (x - 4, y - 45))
    canvas.alpha_composite(mark.crop(mark.getbbox()).resize((123, 29), Image.Resampling.LANCZOS),
                           (x + 71, y - 29))
    draw = ImageDraw.Draw(canvas)
    label(draw, x + 207, y, "FARM", 32, MUTED)
    label(draw, x + 313, y, "1.0", 32, GOLD)


def build_cover(preview_dir, locale, journal):
    de = locale == "deDE"
    hud = crop_exact(preview_dir, "hud-compact-recap-" + locale)
    # Only the top-left portion of the journal atlas contains artwork.
    canvas = fade_scene(journal.crop((6, 8, 389, 420)), 696, 504, 807, .90)
    draw = ImageDraw.Draw(canvas)
    wordmark(canvas, 55, 96)
    label(draw, 52, 231, "Noch ein Run?" if de else "Worth another run?", 64)
    label(draw, 55, 285, "Stratholme in 7:10", 32, MUTED, regular=True)
    label(draw, 55, 384, "Letzter Run" if de else "Last run", 26, MUTED)
    label(draw, 53, 453, "30g 53s*", 56, GOLD)
    draw.line((349, 364, 349, 454), fill="#515966", width=2)
    label(draw, 390, 384, "Typischer Run" if de else "Typical run", 26, MUTED)
    label(draw, 388, 453, "23g 41s*", 56)
    note = "* Beispiel mit geschätzten Preisen" if de else "* Example with estimated prices"
    label(draw, 55, 572, note, 21, MUTED, regular=True)
    width = 448
    top = (canvas.height - round(hud.height * width / hud.width)) // 2
    paste_panel(canvas, hud, 704, top, width)
    save_canvas(canvas, "farm-1-0-de.png" if de else "farm-1-0-en.png")


def build_timer(preview_dir):
    scene = Image.open(SOURCES / "zul-farrak.png")
    canvas = fade_scene(scene, 1200, 0, 938, .87, shade_title=True)
    label(ImageDraw.Draw(canvas), 112, 80, "Beat your best time", 49)
    hud = crop_exact(preview_dir, "hud-compact-c-instance-enUS")
    paste_panel(canvas, hud, 114, 118, 454)
    save_canvas(canvas, "gallery-timer-en.png")


def build_overview(preview_dir):
    # All panels and figures belong to the same simulated Stratholme run.
    compact = crop_exact(preview_dir, "hud-compact-recap-enUS")
    micro = crop_exact(preview_dir, "hud-micro-recap-enUS")
    stats = crop_exact(preview_dir, "window-stats-recap-enUS")
    canvas = make_backdrop(1440, 832)
    draw = ImageDraw.Draw(canvas)

    label(draw, 46, 80, "Compare your farming spots", 51)
    label(draw, 49, 122, "Stratholme after a Righteous Orb drop", 24, MUTED, regular=True)
    label(draw, 860, 62, "Last run", 24, MUTED)
    label(draw, 858, 121, "30g 53s*", 50, GOLD)
    draw.line((1116, 42, 1116, 123), fill="#44505b", width=2)
    label(draw, 1160, 62, "Typical run", 24, MUTED)
    label(draw, 1158, 121, "23g 41s*", 50)
    top = 158
    right_h = paste_panel(canvas, stats, 490, top, 902)
    left_h = paste_panel(canvas, compact, 48, top, 402)
    micro_y = top + right_h - round(micro.height * 402 / micro.width)
    label(draw, 48, micro_y - 15, "Micro bar", 19, MUTED)
    if micro_y - top - left_h < 45:
        raise ValueError("Check the micro bar caption after resizing the HUD")
    paste_panel(canvas, micro, 48, micro_y, 402)
    save_canvas(canvas, "showcase-overview-en.png")


def build_session_and_helpers(preview_dir):
    session = crop_exact(preview_dir, "window-session-recap-enUS")
    merchant = [crop_exact(preview_dir, f"merchant-{state}-enUS", ["HIVEFarmMerchantSellBtn"])
                for state in ("sell", "more", "done")]
    canvas = make_backdrop(1440, 808, variant=1)
    draw = ImageDraw.Draw(canvas)

    label(draw, 46, 77, "Keep the orb. Sell the junk.", 54)
    label(draw, 49, 119, "Vendor, auction or disenchant", 24, MUTED, regular=True)
    paste_panel(canvas, session, 48, 151, 882)
    x, width = 971, 421
    label(draw, x, 204, "At the merchant", 32)
    label(draw, x, 246, "Example with 14 stacks of junk", 24, MUTED, regular=True)
    for y, button, text in zip((297, 441, 585), merchant,
                               ("Sell 12 stacks", "Sell the last two", "Keep the Righteous Orb")):
        paste_panel(canvas, button, x, y, width)
        label(draw, x, y + 82, text, 23)
    label(draw, x, 747, "Hover to review before selling.", 21, MUTED, regular=True)
    save_canvas(canvas, "gallery-session-en.png")


def build_prices_and_hud(preview_dir):
    canvas = make_backdrop(1440, 808, variant=2)
    draw = ImageDraw.Draw(canvas)
    label(draw, 46, 77, "What you keep after fees", 54)
    label(draw, 49, 119, "One profit margin for auctions and disenchanting.", 24, MUTED, regular=True)
    paste_panel(canvas, crop_exact(preview_dir, "window-prices-enUS"), 48, 151, 882)
    x = 978
    orb = render.load_texture("Interface/Icons/inv_misc_gem_pearl_03")
    if orb is None:
        raise ValueError("Missing Righteous Orb icon in HIVEFARM_ICON_CACHE")
    canvas.alpha_composite(orb.resize((52, 52), Image.Resampling.LANCZOS), (x, 184))
    label(draw, x + 70, 223, "Righteous Orb", 34)
    for y, term, value, color in ((340, "Auction price", "22g", WHITE),
                                  (493, "5% auction cut", "1g 10s", WHITE),
                                  (646, "Estimated payout", "20g 90s", GOLD)):
        label(draw, x, y, term, 24, MUTED)
        label(draw, x - 2, y + 60, value, 48, color)
    save_canvas(canvas, "gallery-prices-hud-en.png")

    canvas = make_backdrop(1440, 778)
    draw = ImageDraw.Draw(canvas)
    label(draw, 46, 77, "Switch layouts in one click", 54)
    label(draw, 49, 119, "Click the arrows by the gear to switch layouts.", 24, MUTED, regular=True)
    paste_panel(canvas, crop_exact(preview_dir, "tour-enUS"), 48, 153, 484)
    paste_panel(canvas, crop_exact(preview_dir, "window-hud-enUS"), 557, 153, 835)
    save_canvas(canvas, "gallery-hud-en.png")


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: build_showcase.py <preview_dir>")
    cache = os.getenv("HIVEFARM_ICON_CACHE")
    if not cache or not (Path(cache) / "zone-608177.png").is_file():
        raise SystemExit("HIVEFARM_ICON_CACHE needs the Stratholme journal texture (zone-608177.png)")
    journal = Image.open(Path(cache) / "zone-608177.png")
    for locale in ("enUS", "deDE"):
        build_cover(sys.argv[1], locale, journal)
    build_timer(sys.argv[1])
    build_overview(sys.argv[1])
    build_session_and_helpers(sys.argv[1])
    build_prices_and_hud(sys.argv[1])


if __name__ == "__main__":
    main()
