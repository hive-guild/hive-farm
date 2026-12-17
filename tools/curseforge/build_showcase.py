#!/usr/bin/env python3
"""Compose the CurseForge showcase and gallery PNGs from offline UI preview renders.

Expects @2x renders + .work/json from ./tools/preview/run.sh <preview_dir> enUS
(run with HIVEFARM_ICON_CACHE populated so all Blizzard icons are 1:1 originals).

Outputs under docs/curseforge/art/:
  - showcase-overview-en.png   (1440x832, Featured: last vs. typical dungeon run)
  - gallery-session-en.png     (1440x832: session, merchant, drop alert and frameless HUD)
  - gallery-prices-hud-en.png  (1440x620: Prices tab + HUD settings tab side by side)

usage:
  python3 -I tools/curseforge/build_showcase.py /tmp/hivefarm-preview
"""
import json
import os
import sys

sys.dont_write_bytecode = True

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ART_DIR = os.path.join(ROOT, "docs", "curseforge", "art")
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
    draw.text((x, y), text, font=ImageFont.truetype(path, size), fill=color, anchor=anchor)


def save_canvas(canvas, filename):
    w, h = canvas.size
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, w - 1, h - 1), outline=(36, 42, 54, 255), width=1)
    os.makedirs(ART_DIR, exist_ok=True)
    out = os.path.join(ART_DIR, filename)
    canvas.convert("RGB").save(out, "PNG", optimize=True)
    print(f"wrote {os.path.relpath(out, ROOT)} ({w}x{h})")


def build_overview(preview_dir):
    # All panels and figures belong to the same simulated Stratholme run.
    compact = crop_exact(preview_dir, "hud-compact-recap-enUS")
    micro = crop_exact(preview_dir, "hud-micro-recap-enUS")
    stats = crop_exact(preview_dir, "window-stats-recap-enUS")
    canvas = make_backdrop(1440, 832)
    draw = ImageDraw.Draw(canvas)

    label(draw, 46, 80, "Worth another run?", 58)
    label(draw, 49, 122, "Stratholme in 7:10   ·   83g/h this session", 24, MUTED, regular=True)
    label(draw, 860, 62, "Last run", 24, MUTED)
    label(draw, 858, 121, "30g 53s*", 50, GOLD)
    draw.line((1116, 42, 1116, 123), fill="#44505b", width=2)
    label(draw, 1160, 62, "Typical run", 24, MUTED)
    label(draw, 1158, 121, "23g 41s*", 50)
    top = 158
    right_h = paste_panel(canvas, stats, 522, top, 870)
    left_h = paste_panel(canvas, compact, 48, top, 429)
    micro_y = top + right_h - round(micro.height * 429 / micro.width)
    label(draw, 48, micro_y - 15, "Micro bar", 19, MUTED)
    if micro_y - top - left_h < 45:
        raise ValueError("Check the micro bar caption after resizing the HUD")
    paste_panel(canvas, micro, 48, micro_y, 429)
    save_canvas(canvas, "showcase-overview-en.png")


def build_session_and_helpers(preview_dir):
    session = crop_exact(preview_dir, "window-session-enUS")
    toast = crop_exact(preview_dir, "toast-bigdrop-enUS")
    merchant = [crop_exact(preview_dir, f"merchant-{state}-enUS", ["HIVEFarmMerchantSellBtn"])
                for state in ("sell", "done")]
    frameless = crop_exact(preview_dir, "hud-compact-d2-frameless-instance-enUS", pad_px=40)
    canvas = make_backdrop(1440, 832, variant=1)
    draw = ImageDraw.Draw(canvas)

    label(draw, 46, 80, "Keep it or sell it?", 54)
    label(draw, 49, 120, "Compare vendor, auction and disenchant values before you sell.", 24, MUTED, regular=True)
    top, x, width = 151, 1000, 392
    bottom = top + paste_panel(canvas, session, 48, top, 904)
    y = top + paste_panel(canvas, toast, x, top, width)
    label(draw, x, y + 40, "At the merchant", 21, MUTED)
    y += 55
    for button in merchant:
        y += paste_panel(canvas, button, x, y, width) + 8
    frame_y = bottom - round(frameless.height * width / frameless.width)
    if frame_y - y < 20:
        raise ValueError("Check spacing above frameless HUD")
    paste_panel(canvas, frameless, x, frame_y, width)
    save_canvas(canvas, "gallery-session-en.png")


def build_prices_and_hud(preview_dir):
    canvas = make_backdrop(1440, 620, variant=2)
    draw = ImageDraw.Draw(canvas)
    for x, name, title in ((40, "prices", "Choose your prices and costs"),
                           (738, "hud", "Choose what stays on screen")):
        label(draw, x, 72, title, 32)
        paste_panel(canvas, crop_exact(preview_dir, f"window-{name}-enUS"), x, 105, 662)
    save_canvas(canvas, "gallery-prices-hud-en.png")


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: build_showcase.py <preview_dir>")
    build_overview(sys.argv[1])
    build_session_and_helpers(sys.argv[1])
    build_prices_and_hud(sys.argv[1])


if __name__ == "__main__":
    main()
