#!/usr/bin/env python3
"""Compose the CurseForge showcase and gallery PNGs from offline UI preview renders.

Expects @2x renders + .work/json from ./tools/preview/run.sh <preview_dir> enUS
(run with HIVEFARM_ICON_CACHE populated so all Blizzard icons are 1:1 originals).

Outputs under docs/curseforge/art/:
  - showcase-overview-en.png   (1440x760, Featured: Compact HUD, Slim Micro Bar, Lifetime Spot Comparison)
  - gallery-session-en.png     (1440x760: Session tab + Valuable Drop Toast + Merchant Sell + Frameless HUD)
  - gallery-prices-hud-en.png  (1440x600: Prices tab + HUD settings tab side by side)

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


def paste_panel(canvas, panel, x, y, target_w, target_h=None):
    """Paste a cleanly Lanczos-scaled UI panel with soft elevation shadow and subtle outer rim."""
    pw, ph = panel.size
    if target_h is None:
        target_h = int(round(ph * (target_w / float(pw))))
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


def draw_label(draw, x, y, dot_rgb, title, font_bold):
    r = 5
    cy = y + 11
    draw.ellipse((x, cy - r, x + r * 2, cy + r), fill=dot_rgb + (255,))
    tx = x + r * 2 + 10
    draw.text((tx, y), title, font=font_bold, fill=(235, 239, 246, 255))


def save_canvas(canvas, filename):
    w, h = canvas.size
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, w - 1, h - 1), outline=(36, 42, 54, 255), width=1)
    os.makedirs(ART_DIR, exist_ok=True)
    out = os.path.join(ART_DIR, filename)
    canvas.convert("RGB").save(out, "PNG", optimize=True)
    print(f"wrote {os.path.relpath(out, ROOT)} ({w}x{h})")


def build_overview(preview_dir, font_bold):
    compact = crop_exact(preview_dir, "hud-compact-c-instance-enUS")
    micro = crop_exact(preview_dir, "hud-micro-c-instance-enUS")
    stats = crop_exact(preview_dir, "window-stats-enUS")

    W, H = 1440, 760
    canvas = make_backdrop(W, H, variant=0)
    draw = ImageDraw.Draw(canvas)

    margin_x, top_y, col_gap = 52, 43, 44
    left_w = 426
    right_w = W - margin_x * 2 - left_w - col_gap  # 866
    label_h = 34

    draw_label(draw, margin_x, top_y, (255, 207, 84), "COMPACT HUD", font_bold)
    paste_panel(canvas, compact, margin_x, top_y + label_h, left_w)

    right_x = margin_x + left_w + col_gap
    draw_label(draw, right_x, top_y, (58, 208, 120), "LIFETIME SPOT COMPARISON", font_bold)
    stats_h = paste_panel(canvas, stats, right_x, top_y + label_h, right_w)

    micro_h = int(round(micro.size[1] * (left_w / float(micro.size[0]))))
    micro_panel_y = top_y + label_h + stats_h - micro_h
    draw_label(draw, margin_x, micro_panel_y - label_h, (240, 45, 75), "SLIM MICRO BAR", font_bold)
    paste_panel(canvas, micro, margin_x, micro_panel_y, left_w)

    save_canvas(canvas, "showcase-overview-en.png")


def build_session_and_helpers(preview_dir, font_bold):
    session = crop_exact(preview_dir, "window-session-recent-enUS")
    toast = crop_exact(preview_dir, "toast-bigdrop-enUS")
    merchant_btn = crop_exact(preview_dir, "merchant-sell-enUS", frame_ids=["HIVEFarmMerchantSellBtn"])

    W, H = 1440, 760
    canvas = make_backdrop(W, H, variant=1)
    draw = ImageDraw.Draw(canvas)

    margin_x, top_y, col_gap = 52, 43, 44
    left_w = 866
    right_w = W - margin_x * 2 - left_w - col_gap  # 426
    right_x = margin_x + left_w + col_gap
    label_h = 34

    draw_label(draw, margin_x, top_y, (255, 207, 84), "SESSION LOOT, LOCKOUTS, RUNS & SHARE", font_bold)
    session_h = paste_panel(canvas, session, margin_x, top_y + label_h, left_w)
    bottom_y = top_y + label_h + session_h

    # Right column: Valuable Drop Toast (top), Merchant 1-Click Sell (mid), Frameless HUD (bottom)
    draw_label(draw, right_x, top_y, (179, 136, 255), "VALUABLE DROP ALERT", font_bold)
    toast_h = paste_panel(canvas, toast, right_x, top_y + label_h, right_w)

    mid_y = top_y + label_h + toast_h + 24
    draw_label(draw, right_x, mid_y, (58, 208, 120), "MERCHANT 1-CLICK SELL", font_bold)
    merch_h = paste_panel(canvas, merchant_btn, right_x, mid_y + label_h, right_w)

    # Fit Frameless HUD cleanly into remaining vertical space with seamless natural world grain
    avail_top = mid_y + label_h + merch_h + 24
    draw_label(draw, right_x, avail_top, (240, 45, 75), "FRAMELESS HUD", font_bold)
    frame_y = avail_top + label_h
    max_fh = bottom_y - frame_y
    frameless_full = crop_exact(preview_dir, "hud-compact-d-frameless-enUS", pad_px=48)
    # Trim excess top/bottom backdrop slightly so aspect ratio fills right_w x max_fh naturally
    fw_nat, fh_nat = frameless_full.size
    desired_h = int(round(fw_nat * (max_fh / float(right_w))))
    if desired_h < fh_nat:
        trim = (fh_nat - desired_h) // 2
        frameless_fit = frameless_full.crop((0, trim, fw_nat, trim + desired_h))
    else:
        frameless_fit = frameless_full
    paste_panel(canvas, frameless_fit, right_x, frame_y, right_w, max_fh)

    save_canvas(canvas, "gallery-session-en.png")


def build_prices_and_hud(preview_dir, font_bold):
    prices = crop_exact(preview_dir, "window-prices-enUS")
    hud = crop_exact(preview_dir, "window-hud-enUS")

    W, H = 1440, 600
    canvas = make_backdrop(W, H, variant=2)
    draw = ImageDraw.Draw(canvas)

    margin_x, col_gap, label_h = 52, 44, 34
    col_w = (W - margin_x * 2 - col_gap) // 2  # 646
    panel_h = int(round(prices.size[1] * (col_w / float(prices.size[0]))))
    top_y = (H - (label_h + panel_h)) // 2

    draw_label(draw, margin_x, top_y, (58, 208, 120), "PRICE SOURCES & FEES", font_bold)
    paste_panel(canvas, prices, margin_x, top_y + label_h, col_w)

    right_x = margin_x + col_w + col_gap
    draw_label(draw, right_x, top_y, (240, 45, 75), "HUD & ALERTS", font_bold)
    paste_panel(canvas, hud, right_x, top_y + label_h, col_w)

    save_canvas(canvas, "gallery-prices-hud-en.png")


def main():
    if len(sys.argv) < 2:
        raise SystemExit("usage: build_showcase.py <preview_dir>")
    preview_dir = sys.argv[1]
    font_bold = ImageFont.truetype(FONT_BOLD, 18)
    build_overview(preview_dir, font_bold)
    build_session_and_helpers(preview_dir, font_bold)
    build_prices_and_hud(preview_dir, font_bold)


if __name__ == "__main__":
    main()
