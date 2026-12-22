#!/usr/bin/env python3
"""Compose the CurseForge showcase and gallery PNGs from offline UI preview renders.

Expects @2x renders + .work/json from ./tools/preview/run.sh <preview_dir>
(run with HIVEFARM_ICON_CACHE populated so all Blizzard icons are 1:1 originals).

Builds the English gallery and both announcement images. The backgrounds use
local Forever journal textures. See tools/preview/README.md for file IDs.

usage:
  HIVEFARM_ICON_CACHE=/path/to/cache python3 -I tools/curseforge/build_showcase.py /tmp/hivefarm-preview
"""
import json
import os
import sys
from pathlib import Path

sys.dont_write_bytecode = True

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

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
    if name.startswith("window-") and "pricemenu" not in name:
        # Use the real top edge of the footer so the crop follows UI changes.
        # Release branding and the version line belong outside the gallery.
        footers = [n.parent for n in scene.order if n.visible and n.kind == "FontString"
                   and n.d.get("text", "").startswith("HIVE Farm ") and "WoW Forever" in n.d["text"]]
        if len(footers) != 1:
            raise ValueError(f"Check the window footer in {name}")
        bottom = cv.px(scene.rect(footers[0]))[1]
        box = (*box[:3], bottom)
    return im.crop(box)


def journal(file_id):
    """Use only the painted portion of the client's journal atlas (falls back to repo Zul'Farrak crop)."""
    cache = os.getenv("HIVEFARM_ICON_CACHE")
    path = Path(cache or "") / f"zone-{file_id}.png"
    if cache and path.is_file():
        with Image.open(path) as texture:
            return texture.crop((9, 10, 386, 413)).convert("RGB")
    zf = SOURCES / "zul-farrak.png"
    if zf.is_file():
        with Image.open(zf) as texture:
            return texture.convert("RGB")
    raise SystemExit(f"Missing original journal art in HIVEFARM_ICON_CACHE: {path.name}")


def make_backdrop(w, h, file_id):
    """A quiet detail from the instance itself, with room for the UI."""
    scene = ImageOps.fit(journal(file_id), (w, h), Image.Resampling.LANCZOS, centering=(.5, .47))
    scene = scene.filter(ImageFilter.GaussianBlur(radius=1.6))
    # Preserve the edges of the painting without putting text over highlights.
    yy, xx = np.ogrid[0:h, 0:w]
    amount = .07 + .23 * (xx / w) ** 1.8 + .12 * (yy / h)
    mask = Image.fromarray((255 * amount).astype(np.uint8))
    return Image.composite(scene, Image.new("RGB", (w, h), "#080b10"), mask).convert("RGBA")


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


def visible_labels(preview_dir, name):
    source = Path(preview_dir) / ".work/json" / (name + ".json")
    scene = render.Scene(json.loads(source.read_text(encoding="utf-8")))
    focused = set(scene.doc.get("focus") or [])
    labels = set()
    for node in scene.order:
        if node.visible and node.kind == "FontString":
            frame = node.parent
            while frame:
                if frame.id in focused:
                    labels.add(node.d.get("text"))
                    break
                frame = frame.parent
    if not labels:
        raise ValueError(f"No visible labels in {name}")
    return labels


def require_labels(preview_dir, name, *expected):
    missing = set(expected) - visible_labels(preview_dir, name)
    if missing:
        raise ValueError(f"Missing callouts in {name}: {sorted(missing)}")


def portrait_icon(path):
    """Keep the original beveled rim of the other 64px achievement icons on the cover."""
    rim = render.load_texture("Interface/Icons/" + render.FILE_ID_TO_ICON[236406]).convert("RGBA")
    with Image.open(path) as portrait:
        if rim.size != (64, 64) or portrait.size != rim.size:
            raise ValueError("Check the icon crop")
        center = Image.new("L", rim.size)
        ImageDraw.Draw(center).polygon([(6, 3), (57, 3), (60, 6), (60, 57),
                                       (57, 60), (6, 60), (3, 57), (3, 6)], fill=255)
        return Image.composite(portrait.convert("RGBA"), rim, center)


def build_cover(preview_dir):
    """Use exactly the figures shown on the compact HUD."""
    panel = "hud-compact-recap-enUS"
    require_labels(preview_dir, panel, "62g", "/h*", "52g 74s", "Session", "00:51:08",
                   "31g 67s", "21g 07s", "Safe", "AH/DE*")
    hud = crop_exact(preview_dir, panel)
    canvas = fade_scene(journal(608191), 866, 355, 884, .91)
    draw = ImageDraw.Draw(canvas)
    wordmark(canvas, 55, 85)
    label(draw, 52, 200, "Gold per hour", 70)
    label(draw, 49, 346, "62g", 132, GOLD)
    label(draw, 304, 345, "/h*", 64, MUTED)
    line = "#515966"
    draw.line((55, 400, 592, 400), fill=line, width=1)
    label(draw, 55, 453, "Session value", 27, MUTED)
    label(draw, 53, 518, "52g 74s", 51)
    label(draw, 345, 453, "Time", 27, MUTED)
    label(draw, 343, 518, "00:51:08", 51)
    label(draw, 55, 583, "* Example with estimated prices", 21, MUTED, regular=True)
    width = 465
    top = (canvas.height - round(hud.height * width / hud.width)) // 2
    paste_panel(canvas, hud, 683, top, width)
    save_canvas(canvas, "gallery-farms-en.png")


def build_launch(preview_dir, locale):
    de = locale == "deDE"
    panel = "hud-compact-recap-" + locale
    title, duration, amount = "Letzter Run" if de else "Last run", "11:50", "16g 66s*"
    require_labels(preview_dir, panel, title, duration, amount)
    hud = crop_exact(preview_dir, panel)
    canvas = fade_scene(journal(608191), 750, 450, 876, .92)
    draw = ImageDraw.Draw(canvas)
    wordmark(canvas, 55, 96)
    label(draw, 378, 95, "WoW Forever", 29, MUTED, regular=True)
    label(draw, 52, 237, title, 69)
    boss = render.load_texture("Interface/Icons/" + render.FILE_ID_TO_ICON[236406])
    canvas.alpha_composite(boss.convert("RGBA").resize((44, 44), Image.Resampling.LANCZOS), (55, 263))
    label(draw, 113, 297, "Zul'Farrak", 34, MUTED, regular=True)
    label(draw, 55, 389, "Dauer" if de else "Run time", 26, MUTED)
    label(draw, 52, 470, duration, 70)
    draw.line((283, 369, 283, 470), fill="#515966", width=2)
    label(draw, 326, 389, "Beutewert" if de else "Loot value", 26, MUTED)
    label(draw, 323, 470, amount, 70, GOLD)
    note = "* Beispiel mit geschätzten Preisen" if de else "* Example with estimated prices"
    label(draw, 55, 572, note, 21, MUTED, regular=True)
    width = 448
    top = (canvas.height - round(hud.height * width / hud.width)) // 2
    paste_panel(canvas, hud, 704, top, width)
    save_canvas(canvas, "farm-run-de.png" if de else "farm-run-en.png")


def build_timer(preview_dir):
    panel = "hud-micro-pace-enUS"
    timer, visits = "10:15", "4/5"
    if not {timer, visits} <= visible_labels(preview_dir, panel):
        raise ValueError("Both callouts must be visible in the micro bar")
    scene = Image.open(SOURCES / "zul-farrak.png")
    canvas = fade_scene(scene, 1200, 170, 1010, .87, shade_title=True)
    draw = ImageDraw.Draw(canvas)
    boss = render.load_texture("Interface/Icons/" + render.FILE_ID_TO_ICON[236406])
    canvas.alpha_composite(boss.convert("RGBA").resize((64, 64), Image.Resampling.LANCZOS), (134, 74))
    label(draw, 216, 127, "Zul'Farrak", 58)
    label(draw, 135, 222, "Run time", 29, WHITE)
    label(draw, 131, 303, timer, 76, GOLD)
    draw.line((386, 200, 386, 303), fill="#857568", width=2)
    label(draw, 446, 222, "Instances this hour", 29, WHITE)
    label(draw, 442, 303, visits, 76)
    hud = crop_exact(preview_dir, panel)
    height = paste_panel(canvas, hud, 134, 368, 552)
    # This area of the source has been anonymised. Keep it entirely under the bar.
    if height < 145 or scene.size != (764, 401):
        raise ValueError("Check the micro bar against the anonymous game crop")
    save_canvas(canvas, "gallery-timer-en.png")


def build_overview(preview_dir):
    """Magnify the four dungeon rows in the adjacent Stats panel, in the same order."""
    panel = "window-stats-recap-enUS"
    stats = crop_exact(preview_dir, panel)
    canvas = make_backdrop(1440, 808, 608170)
    draw = ImageDraw.Draw(canvas)
    label(draw, 46, 77, "Which farm pays best?", 54)
    label(draw, 49, 119, "Dungeons and open-world zones, sorted by gold per hour.", 24, MUTED, regular=True)
    rows = (
        ("Zul'Farrak", "64g/h", 236406),
        ("Maraudon", "61g/h", 236432),
        ("Blackmaw Hold", "50g/h", None),
        ("Blackrock Depths", "42g/h", 236410),
    )
    label(draw, 49, 233, "Dungeon", 23, MUTED)
    label(draw, 480, 233, "Rate", 23, MUTED, anchor="rs")
    for i, (name, rate, file_id) in enumerate(rows):
        require_labels(preview_dir, panel, name, rate)
        if file_id:
            icon = render.load_texture("Interface/Icons/" + render.FILE_ID_TO_ICON[file_id])
        else:
            icon = portrait_icon(Path(ROOT) / "HIVEFarm/Media/Zones/blackmaw-hold.tga")
        y = 309 + 99 * i
        canvas.alpha_composite(icon.convert("RGBA").resize((51, 51), Image.Resampling.LANCZOS), (49, y - 25))
        label(draw, 115, y, name, 25, WHITE, anchor="lm")
        label(draw, 480, y, rate, 34, GOLD if not i else WHITE, anchor="rm")
        if i < len(rows) - 1:
            draw.line((49, y + 50, 480, y + 50), fill="#424340", width=1)
    label(draw, 49, 705, "Example with estimated prices", 21, MUTED, regular=True)
    paste_panel(canvas, stats, 522, 155, 870)
    save_canvas(canvas, "showcase-overview-en.png")


def build_sessions(preview_dir):
    """The list of finished sessions, with the best rate called out from its own footer."""
    panel = "window-stats-log-enUS"
    best = "62g/h"
    require_labels(preview_dir, panel, "Past sessions", "Received", "Zul'Farrak", "Blackmaw Hold", best,
                   f"Best rate: {best} in Maraudon")
    canvas = make_backdrop(1440, 808, 608161)
    draw = ImageDraw.Draw(canvas)
    label(draw, 46, 77, "Every session at a glance", 54)
    label(draw, 49, 119, "Press New and the finished session joins the list.", 24, MUTED, regular=True)
    paste_panel(canvas, crop_exact(preview_dir, panel), 48, 151, 882)
    x = 983
    label(draw, x, 224, "Your best rate", 27, MUTED)
    label(draw, x - 4, 313, best, 84, GOLD)
    label(draw, x, 362, "in Maraudon", 23, WHITE, regular=True)
    draw.line((x, 420, 1388, 420), fill="#534d47", width=1)
    label(draw, x, 492, "The last", 27, MUTED)
    label(draw, x - 4, 580, "30", 84, WHITE)
    label(draw, x, 629, "sessions with spot, time and gold", 23, WHITE, regular=True)
    label(draw, x, 747, "Example with estimated prices", 21, MUTED, regular=True)
    save_canvas(canvas, "gallery-sessions-en.png")


def build_session_and_helpers(preview_dir):
    panel = "window-merchant-enUS"
    require_labels(preview_dir, panel, "9 entries", "Mageweave Cloth", "20×", "AH", "1g 90s", "Vendor",
                   "Right-click", "Price & options", "Shift-click", "Always offer this item for sale",
                   "The Hand of Antu'sul", "Zum'rah's Vexing Cane", "Sang'thraze the Deflector",
                   "Gahz'rilla Fang", "Gahz'rilla Scale Armor", "Bad Mojo Mask", "Whetted Claymore", "Crochet Cloak")
    require_labels(preview_dir, "merchant-sell-enUS", "12/14", "+12g 31s")
    require_labels(preview_dir, "merchant-more-enUS", "2×", "+5g 45s")
    require_labels(preview_dir, "merchant-done-enUS", "14 sold", "1 kept")
    session = crop_exact(preview_dir, panel)
    merchant = [crop_exact(preview_dir, f"merchant-{state}-enUS", ["HIVEFarmMerchantSellBtn"])
                for state in ("sell", "more", "done")]
    canvas = make_backdrop(1440, 808, 608191)
    draw = ImageDraw.Draw(canvas)

    label(draw, 46, 77, "Keep the cloth. Sell the rest.", 54)
    label(draw, 49, 119, "Mageweave Cloth is worth more at auction in this run.", 24, MUTED, regular=True)
    paste_panel(canvas, session, 48, 151, 882)
    x, width = 971, 421
    label(draw, x, 204, "At the merchant", 32)
    label(draw, x, 246, "14 items in two clicks", 24, MUTED, regular=True)
    for y, button, text in zip((297, 441, 585), merchant,
                               ("Sell 12 items", "Sell the last two", "Keep the Mageweave Cloth")):
        paste_panel(canvas, button, x, y, width)
        label(draw, x, y + 82, text, 23)
    label(draw, x, 747, "Hover to review before selling.", 21, MUTED, regular=True)
    save_canvas(canvas, "gallery-session-en.png")


def build_prices(preview_dir):
    panel = "window-prices-with-rules-btn-enUS"
    if not (Path(preview_dir) / f"{panel}@2x.png").is_file():
        panel = "window-prices-enUS"
    require_labels(preview_dir, panel, "Subtract 5% auction cut", "5%",
                   "Minimum profit for auctions and disenchanting", "AuctionDB (AHDB)")
    canvas = make_backdrop(1440, 808, 608161)
    draw = ImageDraw.Draw(canvas)
    label(draw, 46, 77, "Choose how to value your loot", 54)
    label(draw, 49, 119, "Eight price sources, custom item rules, fees and minimum profit.", 24, MUTED, regular=True)
    paste_panel(canvas, crop_exact(preview_dir, panel), 48, 151, 882)
    x = 983
    label(draw, x, 224, "Price sources", 27, MUTED)
    label(draw, x - 4, 313, "8", 84, GOLD)
    label(draw, x, 362, "TSM, Auctionator, Naowh, Goldwright,", 21, WHITE, regular=True)
    label(draw, x, 392, "AHDB, Auctioneer, auxForever & Vendor", 21, MUTED, regular=True)
    draw.line((x, 444, 1388, 444), fill="#534d47", width=1)
    label(draw, x, 524, "Cut & minimum profit", 27, MUTED)
    label(draw, x - 4, 622, "5%", 84, WHITE)
    label(draw, x, 672, "Plus per-item rules and /hf price", 23, WHITE, regular=True)
    save_canvas(canvas, "gallery-prices-hud-en.png")


def build_item_rules(preview_dir):
    panel = "window-session-pricemenu-enUS"
    require_labels(preview_dir, panel, "Big-mouth Clam", "Market value (AH)",
                   "Vendor price", "Custom price", "0g", "Ignored", "4g 50s")
    canvas = make_backdrop(1440, 808, 608191)
    draw = ImageDraw.Draw(canvas)
    label(draw, 46, 77, "Right-click any item to price it", 54)
    label(draw, 49, 119, "Pick Market, Vendor, or a Custom price like 0g for clams you open.", 24, MUTED, regular=True)
    # Composite the main window (above its version footer) and the floating popover cleanly with zero backdrop bleed.
    win = crop_exact(preview_dir, panel, ["HIVEFarmWindow"])
    pop = crop_exact(preview_dir, panel, ["HIVEFarmItemPriceMenu"])
    # Strip the version footer from HIVEFarmWindow just like the other gallery slides.
    doc = json.loads((Path(preview_dir) / ".work/json" / (panel + ".json")).read_text(encoding="utf-8"))
    scene = render.Scene(doc)
    crop = render.collect_focus_rect(scene)
    cv = render.Canvas(crop, 2, scene.H)
    w_node = next(n for n in scene.order if n.visible and n.d.get("name") == "HIVEFarmWindow")
    p_node = next(n for n in scene.order if n.visible and n.d.get("name") == "HIVEFarmItemPriceMenu")
    wx0, wy0, _, _ = cv.px(scene.rect(w_node))
    px0, py0, _, _ = cv.px(scene.rect(p_node))
    footers = [n.parent for n in scene.order if n.visible and n.kind == "FontString"
               and n.d.get("text", "").startswith("HIVE Farm ") and "WoW Forever" in n.d["text"]]
    if len(footers) == 1:
        f_top = cv.px(scene.rect(footers[0]))[1]
        win = win.crop((0, 0, win.width, max(1, f_top - wy0)))
    target_w = 860
    scale = target_w / win.width
    paste_panel(canvas, win, 48, 151, target_w)
    pop_x = 48 + round((px0 - wx0) * scale) + 18
    pop_y = 151 + round((py0 - wy0) * scale) - 34
    paste_panel(canvas, pop, pop_x, pop_y, round(pop.width * scale))
    x = 966
    label(draw, x, 218, "Clams & containers", 27, MUTED)
    label(draw, x - 4, 304, "0g", 82, GOLD)
    label(draw, x, 352, "One click ignores opened drops", 22, WHITE, regular=True)
    draw.line((x, 404, 1388, 404), fill="#534d47", width=1)
    label(draw, x, 468, "Custom & market", 27, MUTED)
    label(draw, x - 4, 542, "4g 50s", 62, WHITE)
    label(draw, x, 588, "Exact custom value, no 5% AH cut", 22, WHITE, regular=True)
    draw.line((x, 634, 1388, 634), fill="#534d47", width=1)
    label(draw, x, 694, "Safe by default", 27, MUTED)
    label(draw, x, 734, "Vendor sales stay off until you opt in.", 21, WHITE, regular=True)
    save_canvas(canvas, "gallery-item-rules-en.png")


def mark_switch(preview_dir, name):
    """Outline the actual hit target on an unchanged capture, never a drawn replacement."""
    data = json.loads((Path(preview_dir) / ".work/json" / (name + ".json")).read_text(encoding="utf-8"))
    scene = render.Scene(data)
    root = scene.nodes[data["focus"][0]]
    left, _, _, top = scene.rect(root)
    target = "collapse" if "compact" in name else "expand"
    def icon_center(icon):
        match, = (n for n in scene.order if n.kind == "Texture" and n.visible
                  and str(n.d.get("texture", "")).endswith("\\Icons\\" + icon))
        l, b, r, t = scene.rect(match.parent)
        return l + r - 2*left, 2*top - t - b, r - l
    x, y, radius = icon_center(target)
    gx, gy, _ = icon_center("gear")
    if abs(y - gy) > 1 or not 0 < gx - x < 3*radius:
        raise ValueError(f"Check the layout switch next to the gear in {name}")
    panel = crop_exact(preview_dir, name)
    ring = Image.new("RGBA", (panel.width * 2, panel.height * 2))
    ImageDraw.Draw(ring).ellipse(((x-radius)*2, (y-radius)*2, (x+radius)*2, (y+radius)*2),
                                 outline=GOLD, width=5)
    panel.alpha_composite(ring.resize(panel.size, Image.Resampling.LANCZOS))
    return panel


def build_layouts(preview_dir):
    tile, bar = "hud-compact-recap-enUS", "hud-micro-recap-enUS"
    for name in (tile, bar):
        require_labels(preview_dir, name, "62g", "52g 74s", "16g 66s*", "4/5", "+5g 49s")
    canvas = make_backdrop(1200, 734, 608191)
    draw = ImageDraw.Draw(canvas)
    label(draw, 61, 82, "Switch layouts in one click", 56)
    label(draw, 65, 157, "Compact tile", 27, MUTED)
    compact, micro = mark_switch(preview_dir, tile), mark_switch(preview_dir, bar)
    # The same scale makes the space gained in micro mode visible.
    width = 488
    right_width = round(width * micro.width / compact.width)
    x = canvas.width - 65 - right_width
    height = paste_panel(canvas, compact, 65, 180, width)
    y = 180 + (height - round(micro.height * right_width / micro.width)) // 2
    label(draw, x, y - 23, "Micro bar", 27, MUTED)
    bottom = y + paste_panel(canvas, micro, x, y, right_width)
    label(draw, x, bottom + 53, "Click the arrows next to the gear.", 25, WHITE, regular=True)
    save_canvas(canvas, "gallery-hud-en.png")


def build_swords(preview_dir):
    """Use the actual action button in each state, with the result icon throughout."""
    stages = (
        ("equip-", "Equip sword", "+93s", "Equip Jang’thraze", "Keep Sang’thraze in your bags."),
        ("cooldown-", "Combine", "30s", "Wait 30 seconds", "The button shows the time left."),
        ("", "Combine", "+93s", "Combine both swords", "Your old weapon goes back on by itself."),
    )
    canvas = make_backdrop(1280, 808, 608191)
    draw = ImageDraw.Draw(canvas)
    icon = render.load_texture("Interface/Icons/" + render.FILE_ID_TO_ICON[135350])
    if icon is None:
        raise ValueError("Missing original Sul’thraze icon (135350)")
    canvas.alpha_composite(icon.resize((64, 64), Image.Resampling.LANCZOS), (50, 42))
    label(draw, 137, 90, "Sul’thraze the Lasher", 54)
    label(draw, 1227, 86, "Zul’Farrak", 32, GOLD, anchor="rs")
    for step, (suffix, action, detail, heading, hint) in enumerate(stages):
        name = "hud-micro-combine-" + suffix + "enUS"
        require_labels(preview_dir, name, action, detail, "9g 11s", "1/5")
        data = Path(preview_dir) / ".work/json" / (name + ".json")
        scene = render.Scene(json.loads(data.read_text(encoding="utf-8")))
        if not any(n.visible and n.d.get("fileID") == 135350 for n in scene.order):
            raise ValueError(f"Check the Sul’thraze icon in {name}")
        y = 149 + step * 206
        if step:
            draw.line((52, y - 14, 641, y - 14), fill="#494544", width=1)
        label(draw, 51, y + 78, heading, 39)
        label(draw, 52, y + 128, hint, 25, MUTED, regular=True)
        paste_panel(canvas, crop_exact(preview_dir, name), 716, y, 512)
    save_canvas(canvas, "gallery-sulthraze-en.png")


def build_receipts(preview_dir):
    """One session, before and after selling the same items shown on the vendor page."""
    canvas = make_backdrop(1280, 808, 608170)
    draw = ImageDraw.Draw(canvas)
    label(draw, 46, 79, "Gold received", 54)
    label(draw, 49, 126, "The green number includes looted coins and gold from selling this session’s drops.", 26,
          MUTED, regular=True)
    for x, stage, caption, amount in ((49, "before", "Before selling", "12g 90s"),
                                      (659, "after", "After selling", "30g 66s")):
        name = "hud-compact-receipts-" + stage + "-enUS"
        require_labels(preview_dir, name, "Received " + amount, "32g 56s", "00:50:25", "1g 90s")
        label(draw, x, 203, caption, 33)
        paste_panel(canvas, crop_exact(preview_dir, name), x, 224, 572)
    save_canvas(canvas, "gallery-received-en.png")


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: build_showcase.py <preview_dir>")
    build_cover(sys.argv[1])
    for locale in ("enUS", "deDE"):
        build_launch(sys.argv[1], locale)
    build_swords(sys.argv[1])
    build_receipts(sys.argv[1])
    build_timer(sys.argv[1])
    build_overview(sys.argv[1])
    build_sessions(sys.argv[1])
    build_session_and_helpers(sys.argv[1])
    build_item_rules(sys.argv[1])
    build_prices(sys.argv[1])
    build_layouts(sys.argv[1])


if __name__ == "__main__":
    main()
