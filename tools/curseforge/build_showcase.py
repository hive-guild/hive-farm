#!/usr/bin/env python3
"""Compose docs/curseforge/art/showcase-overview-en.png from offline UI preview renders.

Expects @2x renders + .work/json from ./tools/preview/run.sh <preview_dir> enUS
(run with HIVEFARM_ICON_CACHE populated so all Blizzard icons are 1:1 originals).

usage:
  python3 -I tools/curseforge/build_showcase.py /tmp/hivefarm-preview
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "docs", "curseforge", "art", "showcase-overview-en.png")
FONT_DIR = os.path.join(ROOT, "HIVEFarm", "Media", "Fonts")
FONT_REG = os.path.join(FONT_DIR, "Inter-Regular.ttf")
FONT_BOLD = os.path.join(FONT_DIR, "Inter-SemiBold.ttf")


def crop_exact(preview_dir, name):
    """Crop the exact UI frame bounds (zero world-backdrop pixels) from a @2x preview."""
    sys.path.insert(0, os.path.join(ROOT, "tools", "preview"))
    import render

    json_path = os.path.join(preview_dir, ".work", "json", f"{name}.json")
    img_path = os.path.join(preview_dir, f"{name}@2x.png")
    doc = json.load(open(json_path, "r", encoding="utf-8"))
    im = Image.open(img_path).convert("RGBA")
    scene = render.Scene(doc)
    crop = render.collect_focus_rect(scene)
    cv = render.Canvas(crop, 2, scene.H)

    xs0, ys0, xs1, ys1 = [], [], [], []
    for fid in doc.get("focus") or []:
        n = scene.nodes.get(fid)
        if not n or not n.visible:
            continue
        r = scene.rect(n)
        if not r:
            continue
        x0, y0, x1, y1 = cv.px(r)
        xs0.append(x0)
        ys0.append(y0)
        xs1.append(x1)
        ys1.append(y1)
    box = (min(xs0), min(ys0), max(xs1), max(ys1))
    return im.crop(box)


def make_backdrop(w, h):
    """Calm Obsidian backdrop with faint HIVE accent ambient glows."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    tx = xx / float(w)
    ty = yy / float(h)

    # Subtle obsidian vertical gradient (#0c0f15 -> #080a0e)
    r = 12.0 * (1.0 - ty) + 8.0 * ty
    g = 15.0 * (1.0 - ty) + 10.0 * ty
    b = 21.0 * (1.0 - ty) + 14.0 * ty

    # Faint crimson glow top-left (behind Compact HUD)
    d1 = ((tx - 0.16) / 0.28) ** 2 + ((ty - 0.18) / 0.34) ** 2
    g1 = np.exp(-d1 * 1.6)
    r += g1 * 20.0
    g += g1 * 4.5
    b += g1 * 8.0

    # Faint emerald glow upper-right (behind Spot Comparison)
    d2 = ((tx - 0.68) / 0.34) ** 2 + ((ty - 0.20) / 0.36) ** 2
    g2 = np.exp(-d2 * 1.7)
    r += g2 * 4.5
    g += g2 * 15.0
    b += g2 * 11.0

    # Faint gold warmth lower-left (behind Micro Bar)
    d3 = ((tx - 0.18) / 0.26) ** 2 + ((ty - 0.84) / 0.28) ** 2
    g3 = np.exp(-d3 * 1.9)
    r += g3 * 14.0
    g += g3 * 10.5
    b += g3 * 3.5

    arr = np.stack([r, g, b, np.full_like(r, 255.0)], axis=-1)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def paste_panel(canvas, panel, x, y, target_w):
    """Paste a cleanly Lanczos-scaled UI panel with soft elevation shadow and hairline rim."""
    pw, ph = panel.size
    target_h = int(round(ph * (target_w / float(pw))))
    scaled = panel.resize((target_w, target_h), Image.Resampling.LANCZOS)

    # Soft dark drop shadow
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

    # Crisp 1px subtle outer rim so dark panels separate cleanly without painting over panel pixels
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((x - 1, y - 1, x + target_w, y + target_h), outline=(46, 54, 68, 130), width=1)
    return target_h


def draw_label(draw, x, y, dot_rgb, title, font_bold):
    r = 5
    cy = y + 11
    draw.ellipse((x, cy - r, x + r * 2, cy + r), fill=dot_rgb + (255,))
    tx = x + r * 2 + 10
    draw.text((tx, y), title, font=font_bold, fill=(235, 239, 246, 255))


def main():
    if len(sys.argv) < 2:
        raise SystemExit("usage: build_showcase.py <preview_dir>")
    preview_dir = sys.argv[1]

    compact = crop_exact(preview_dir, "hud-compact-c-instance-enUS")
    micro = crop_exact(preview_dir, "hud-micro-c-instance-enUS")
    stats = crop_exact(preview_dir, "window-stats-enUS")

    W, H = 1440, 760
    canvas = make_backdrop(W, H)
    draw = ImageDraw.Draw(canvas)

    font_bold = ImageFont.truetype(FONT_BOLD, 18)

    margin_x = 52
    top_y = 43
    col_gap = 44
    left_w = 426
    right_w = W - margin_x * 2 - left_w - col_gap  # 866
    label_h = 34

    # Left top: Compact HUD
    draw_label(draw, margin_x, top_y, (255, 207, 84), "COMPACT HUD", font_bold)
    compact_h = paste_panel(canvas, compact, margin_x, top_y + label_h, left_w)

    # Right: Lifetime Spot Comparison
    right_x = margin_x + left_w + col_gap
    draw_label(draw, right_x, top_y, (58, 208, 120), "LIFETIME SPOT COMPARISON", font_bold)
    stats_h = paste_panel(canvas, stats, right_x, top_y + label_h, right_w)

    # Left bottom: Slim Micro Bar (bottom-aligned to Stats Window!)
    micro_h = int(round(micro.size[1] * (left_w / float(micro.size[0]))))
    micro_panel_y = top_y + label_h + stats_h - micro_h
    draw_label(draw, margin_x, micro_panel_y - label_h, (240, 45, 75), "SLIM MICRO BAR", font_bold)
    paste_panel(canvas, micro, margin_x, micro_panel_y, left_w)

    # Subtle outer border frame on final PNG
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, W - 1, H - 1), outline=(36, 42, 54, 255), width=1)

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    canvas.convert("RGB").save(OUT, "PNG", optimize=True)
    print(
        f"wrote {os.path.relpath(OUT, ROOT)} ({W}x{H}, compact={left_w}x{compact_h}, "
        f"micro={left_w}x{micro_h}, stats={right_w}x{stats_h})"
    )


if __name__ == "__main__":
    main()
