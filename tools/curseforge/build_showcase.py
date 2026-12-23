#!/usr/bin/env python3
"""Draw the CurseForge gallery from the addon's own views, without a client.

One frame for HIVE's addons (HIVE Combat's tools/curseforge/gallery_render.py): 2560 x 1440, the title large at the top
left, the logo at the top right, the addon as the main thing and one short sentence for each point.

Reads the scenes that ./tools/preview/run.sh wrote to <preview_dir>/.work/json and renders them itself at four pixels per
UI unit. The numbers in a caption must also stand in the view beside it (require_labels). HIVEFARM_ICON_CACHE holds the
original icons and the journal texture of Zul'Farrak, see tools/preview/README.md.

usage:
  HIVEFARM_ICON_CACHE=/path/to/cache HIVEFARM_STRICT_ICONS=1 python3 -I tools/curseforge/build_showcase.py <preview_dir> [name ...]
"""
from functools import lru_cache
import io
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "docs/curseforge/art"
FONTS = ROOT / "HIVEFarm/Media/Fonts"
sys.path.insert(0, str(ROOT / "tools/preview"))
import render  # noqa: E402

SIZE = (2560, 1440)
LEFT, RIGHT = 96, 2464
INK, TEXT, BODY, GOLD, EMBER = "#0b0d11", "#f4f6fa", "#c5ceda", "#ffcf54", "#ff174d"
WHITE = TEXT
FACES = {"title": "BigShouldersDisplay-Black.ttf", "body": "Inter-SemiBold-Large.ttf"}
DETAIL = 4


# ---------- the addon's views ----------
@lru_cache(maxsize=32)
def document(preview_dir, name):
    source = Path(preview_dir) / ".work/json" / (name + ".json")
    if not source.is_file():
        raise SystemExit(f"Missing scene {name}: run tools/preview/run.sh {preview_dir} first")
    return json.loads(source.read_text(encoding="utf-8"))


def require_labels(preview_dir, name, *expected):
    """Every number a caption or an announcement names has to be visible in the view it stands next to."""
    doc = document(preview_dir, name)
    scene, focused, labels = render.Scene(doc), set(doc.get("focus") or []), set()
    for node in scene.order:
        frame = node.parent if node.visible and node.kind == "FontString" else None
        while frame and frame.id not in focused:
            frame = frame.parent
        if frame:
            labels.add(node.d.get("text"))
    missing = set(expected) - labels
    if missing:
        raise ValueError(f"Not in {name}: {sorted(missing)}")


def crop_exact(preview_dir, name, frames=None, *, clear=False, without=None):
    """The view cut to its frame. clear: on nothing, for the HUD without a background. without: a frame left out."""
    doc = document(preview_dir, name)
    scene = render.Scene(doc)
    render.place_slider_thumbs(scene)
    canvas = render.Canvas(render.collect_focus_rect(scene), DETAIL, scene.H)
    if clear:
        canvas.img = Image.new("RGBA", canvas.img.size, (0, 0, 0, 0))
    for node in render.draw_list(scene):
        frame = node if without else None
        while frame and frame.d.get("name") != without:
            frame = frame.parent
        if frame:
            continue
        if node.kind == "Texture":
            render.render_texture(canvas, scene, node, True)
        else:
            render.render_text(canvas, scene, node)
    want = set(frames or doc.get("focus") or [])
    boxes = [canvas.px(scene.rect(n)) for n in scene.order
             if n.visible and (n.id in want or n.d.get("name") in want) and scene.rect(n)]
    if not boxes:
        raise ValueError(f"No frame to cut in {name}")
    x0, y0, x1, y1 = zip(*boxes)
    return canvas.img.crop((max(0, min(x0)), max(0, min(y0)), min(canvas.W, max(x1)), min(canvas.H, max(y1))))


def offset(preview_dir, name, inner, outer):
    """Where one frame of a scene stands in another, as a share of the outer one's width."""
    scene = render.Scene(document(preview_dir, name))
    a, b = (scene.rect(next(n for n in scene.order if n.visible and n.d.get("name") == f)) for f in (inner, outer))
    width = b[2] - b[0]
    return (a[0] - b[0]) / width, (b[3] - a[3]) / width, (a[2] - a[0]) / width


# ---------- logo ----------
def _paths():
    source = (ROOT / "docs/art/logo.svg").read_text(encoding="utf-8")
    return re.search(r'<svg x="32\.0".*?</svg>', source, re.S)[0]


@lru_cache(maxsize=4)
def logo(width, name_only=False):
    """The horse, HIVE and FARM in gold on one line, as on HIVE Combat's pictures. The horse is docs/art/logo.svg's."""
    h, y = 54, 18
    wx, s = 0 if name_only else h * 1.95, h / 114
    horse = re.sub(r'x="32\.0" y="2\.0" width="336" height="336"',
                   f'x="{h * .78 - h:.2f}" y="{y + h / 2 - h:.2f}" width="{2 * h}" height="{2 * h}"', _paths())
    if name_only:
        horse = ""
    bars = ((0, 0, 25, 114), (95, 0, 25, 114), (0, 46, 120, 21), (174, 28, 25, 86),
            (409, 0, 25, 114), (409, 0, 106, 20), (409, 46, 83, 21), (409, 93, 106, 21))
    rect = lambda a, b, w, t, fill: (f'<rect x="{wx + a * s:.2f}" y="{y + b * s:.2f}" width="{w * s:.2f}" '
                                     f'height="{t * s:.2f}" fill="{fill}"/>')
    vee = " ".join(f"{wx + a * s:.2f},{y + b * s:.2f}" for a, b in (
        (229.5, 0), (256.5, 0), (299.5, 76.8), (342.5, 0), (369.5, 0), (305.7, 114), (293.3, 114)))
    start = wx + 515 * s + h * .62
    font = face(1000, "title")
    cap = -font.getbbox("H", anchor="ls")[1] / 1000
    size = h / cap
    end = start + font.getlength("FARM") * size / 1000 + 3 * .02 * size
    k = width / end
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {end:.1f} 90">{horse}'
           + "".join(rect(*bar, "#fff") for bar in bars) + rect(174, 0, 25, 23, EMBER)
           + f'<polygon fill="#fff" points="{vee}"/></svg>')
    png = subprocess.run(["rsvg-convert", "-w", str(width)], input=svg.encode(), check=True, capture_output=True).stdout
    mark = Image.open(io.BytesIO(png)).convert("RGBA")
    # The name in four times the size, then down with the rest: Pillow sets letters on whole pixels.
    big = Image.new("RGBA", (mark.width * 4, mark.height * 4))
    draw, x = ImageDraw.Draw(big), start * k * 4
    letters = ImageFont.truetype(str(FONTS / FACES["title"]), size * k * 4)
    for c in "FARM":
        draw.text((x, (y + h) * k * 4), c, font=letters, fill=GOLD, anchor="ls")
        x += letters.getlength(c) + .02 * size * k * 4
    mark.alpha_composite(big.resize(mark.size, Image.Resampling.LANCZOS))
    return mark


def wordmark(canvas, x, y, width=300):
    """The logo on an announcement, its letters standing on y."""
    mark = logo(width)
    canvas.paste(mark, (x, y - round(mark.height * .8)), mark)


# ---------- the page ----------
@lru_cache(maxsize=48)
def face(size, kind="body"):
    return ImageFont.truetype(str(FONTS / FACES[kind]), size)


def journal(file_id=608191):
    """The painted part of the client's journal texture. 608191 is Zul'Farrak."""
    path = Path(os.getenv("HIVEFARM_ICON_CACHE") or "") / f"zone-{file_id}.png"
    if not path.is_file():
        raise SystemExit(f"Missing original journal art in HIVEFARM_ICON_CACHE: {path.name}")
    with Image.open(path) as texture:
        return texture.crop((26, 26, 370, 398)).convert("RGB")


def scenery(size, light=.62, centre=.42):
    """The gate of Zul'Farrak, out of focus: the texture is far smaller than the picture."""
    scene = ImageOps.fit(journal(), size, Image.Resampling.BICUBIC, centering=(.5, centre))
    return Image.blend(Image.new("RGB", size, INK), scene.filter(ImageFilter.GaussianBlur(5)), light)


def shade(page, box, start, end, sideways=True):
    """Darken a box towards the ink, from one strength to the other, without a visible edge."""
    x0, y0, x1, y1 = box
    n = x1 - x0 if sideways else y1 - y0
    ramp = Image.new("L", (n, 1))
    ramp.putdata([round(255 * (end + (start - end) * (1 + math.cos(math.pi * i / max(1, n - 1))) / 2)) for i in range(n)])
    mask = ramp.resize((x1 - x0, y1 - y0)) if sideways else ramp.rotate(-90, expand=True).resize((x1 - x0, y1 - y0))
    page.paste(Image.new("RGB", (x1 - x0, y1 - y0), INK), (x0, y0), mask)


def wrap(draw, text, x, y, width, font, max_rows=3, fill=BODY):
    """Left-aligned text of up to three rows. The last word never stands alone."""
    words, rows = text.split(), [[]]
    for word in words:
        if rows[-1] and font.getlength(" ".join([*rows[-1], word])) > width:
            rows.append([])
        rows[-1].append(word)
    if len(rows) > 1 and len(rows[-1]) == 1 and len(rows[-2]) > 2:
        rows[-1].insert(0, rows[-2].pop())
    if len(rows) > max_rows or max(font.getlength(" ".join(row)) for row in rows) > width:
        raise ValueError("Gallery text too wide: " + text)
    for i, row in enumerate(rows):
        draw.text((x, y + round(i * font.size * 1.26)), " ".join(row), font=font, fill=fill, anchor="ls")


def heading(title):
    page = Image.new("RGB", SIZE, INK)
    draw = ImageDraw.Draw(page)
    wrap(draw, title.upper(), LEFT, 172, 1820, face(124, "title"), 1, TEXT)
    mark = logo(450)
    page.paste(mark, (RIGHT - mark.width, 88), mark)
    draw.line((LEFT, 232, RIGHT - 1, 232), fill="#272e39", width=2)
    return page


def caption(draw, name, text, x, middle, room, size=76, body=44):
    wrap(draw, name.upper(), x, middle - 26, room, face(size, "title"), 1, TEXT)
    wrap(draw, text, x, middle + 40, room, face(body))


def paste_panel(canvas, panel, x, y, width):
    """One view with a thin edge, refusing to cut it off."""
    x, y, width = round(x), round(y), round(width)
    height = round(panel.height * width / panel.width)
    if x < 1 or y < 1 or x + width >= canvas.width or y + height >= canvas.height:
        raise ValueError(f"Panel would be cropped at {x},{y} ({width}x{height})")
    canvas.paste(panel.convert("RGB").resize((width, height), Image.Resampling.LANCZOS), (x, y))
    ImageDraw.Draw(canvas).rectangle((x - 1, y - 1, x + width, y + height), outline="#374151", width=2)
    return height


def window(title, panel, rows, *, width=1400):
    """The window large on the left, up to three points on the right."""
    page = heading(title)
    draw = ImageDraw.Draw(page)
    height = paste_panel(page, panel, LEFT, 288, width)
    x = LEFT + width + 72
    for i, (name, text) in enumerate(rows):
        caption(draw, name, text, x, 288 + round(height * (i + .5) / len(rows)), RIGHT - x)
    return page


# ---------- the pictures ----------
def cover(d):
    name = "hud-compact-recap-enUS"
    require_labels(d, name, "64g", "/h*", "52g 74s*", "00:49:14 · Paused (outside)", "4/5")
    page = scenery(SIZE, .95, .5)
    shade(page, (0, 0, 1900, SIZE[1]), .98, 0)
    shade(page, (0, 1000, *SIZE), 0, .72, sideways=False)
    draw = ImageDraw.Draw(page)
    mark = logo(558)
    page.paste(mark, (LEFT, 92), mark)
    draw.text((LEFT, 560), "KNOW WHAT YOUR", font=face(180, "title"), fill=TEXT, anchor="ls")
    draw.text((LEFT, 738), "FARMING PAYS.", font=face(180, "title"), fill=GOLD, anchor="ls")
    wrap(draw, "Gold per hour, loot value and run times while you farm.", 100, 842, 980, face(48), 2, TEXT)
    draw.text((98, 1202), "Dungeons, raids and open world in WoW Forever", font=face(44), fill=TEXT, anchor="ls")
    size, gap = 88, 16
    for i, file_id in enumerate((236406, 236432, 236410, 236434, 254646, 236409, 254648, 254652, 254650)):
        x = 98 + i * (size + gap)
        icon = render.load_texture("Interface/Icons/" + render.FILE_ID_TO_ICON[file_id])
        cut = round(icon.width * .08)
        icon = icon.crop((cut, cut, icon.width - cut, icon.height - cut)).resize((size, size), Image.Resampling.LANCZOS)
        draw.rectangle((x - 4, 1236, x + size + 3, 1240 + size + 3), fill="#05070a")
        page.paste(icon, (x, 1240), icon)
    hud = crop_exact(d, name)
    width = 960
    paste_panel(page, hud, RIGHT - width, (SIZE[1] - hud.height * width / hud.width) / 2, width)
    return page


def spots(d):
    name = "window-stats-recap-enUS"
    require_labels(d, name, "Zul'Farrak", "64g/h", "12g 57s*", "Typical run", "Winterspring")
    return window("Which farm pays best?", crop_exact(d, name), (
        ("Gold per hour", "Dungeons and open world in one list. Zul'Farrak leads this one with 64g."),
        ("Typical run", "The median of your last runs, so one lucky drop doesn't fool you."),
        ("Safe or estimated", "Green is coins and vendor value. Yellow still has to sell."),
    ))


def sessions(d):
    name = "window-stats-log-enUS"
    require_labels(d, name, "PAST SESSIONS", "Received", "13g 38s", "64g/h", "Best rate: 64g/h in Zul'Farrak")
    return window("Your last 30 sessions", crop_exact(d, name), (
        ("Spot and time", "Press New and the finished session joins the list."),
        ("Gold received", "What you've really been paid, next to what the loot was worth."),
        ("Share it", "Shift-click a session to post it to your party or raid."),
    ))


def vendor(d):
    name = "window-merchant-enUS"
    require_labels(d, name, "Mageweave Cloth", "20×", "AH", "1g 90s", "RECEIVED", "12g 90s")
    steps = (("merchant-sell-enUS", ("12/14", "+12g 31s"), "First click", "12 items, cheapest first."),
             ("merchant-more-enUS", ("2×", "+5g 45s"), "Second click", "The two best ones last, still in buyback."),
             ("merchant-done-enUS", ("14 sold", "1 kept"), "Cloth stays", "It's worth more at the auction house."))
    page = heading("Sell the loot, keep the cloth")
    draw = ImageDraw.Draw(page)
    width = 1400
    height = paste_panel(page, crop_exact(d, name), LEFT, 288, width)
    x, step = LEFT + width + 72, height // 3
    for i, (scene, labels, title, text) in enumerate(steps):
        require_labels(d, scene, *labels)
        y = 288 + i * step
        h = paste_panel(page, crop_exact(d, scene, ["HIVEFarmMerchantSellBtn"]), x, y, RIGHT - x - 2)
        wrap(draw, title.upper(), x, y + h + 92, RIGHT - x, face(76, "title"), 1, TEXT)
        wrap(draw, text, x, y + h + 158, RIGHT - x, face(44), 2)
    return page


def item_rules(d):
    name = "window-session-pricemenu-enUS"
    require_labels(d, name, "Big-mouth Clam", "Market value (AH)", "Vendor price", "Custom price", "Ignored", "4g 50s")
    page = heading("Your own price for any item")
    draw = ImageDraw.Draw(page)
    width = 1400
    height = paste_panel(page, crop_exact(d, name, ["HIVEFarmWindow"], without="HIVEFarmItemPriceMenu"), LEFT, 288, width)
    dx, dy, w = offset(d, name, "HIVEFarmItemPriceMenu", "HIVEFarmWindow")
    paste_panel(page, crop_exact(d, name, ["HIVEFarmItemPriceMenu"]), LEFT + dx * width + 40, 288 + dy * width - 84, w * width)
    x = LEFT + width + 72
    for i, (title, text) in enumerate((
            ("Right-click", "Pick market value, vendor price or a price of your own."),
            ("Clams at 0g", "What you open anyway no longer adds to your rate."),
            ("Kept for you", "What you price yourself is not sold at the vendor."))):
        caption(draw, title, text, x, 288 + round(height * (i + .5) / 3), RIGHT - x)
    return page


def swords(d):
    page = heading("Combine the Zul'Farrak swords")
    draw = ImageDraw.Draw(page)
    rows, top, bottom, gap, width = 3, 288, 1344, 32, 1400
    h = (bottom - top - (rows - 1) * gap) // rows
    ground = scenery((width, bottom - top), .55)
    steps = (("hud-micro-combine-equip-enUS", ("Equip sword", "+93s"), "Equip Jang'thraze",
              "The button shows up when the combined sword sells for more."),
             ("hud-micro-combine-cooldown-enUS", ("Combine", "30s"), "Wait 30 seconds", "The countdown is on the button."),
             ("hud-micro-combine-enUS", ("Combine", "+93s"), "Get Sul'thraze", "Your old weapon goes back on by itself."))
    for i, (name, labels, title, text) in enumerate(steps):
        require_labels(d, name, *labels)
        y = top + i * (h + gap)
        page.paste(ground.crop((0, y - top, width, y - top + h)), (LEFT, y))
        hud = crop_exact(d, name)
        w = round((h - 56) * hud.width / hud.height)
        paste_panel(page, hud, LEFT + (width - w) / 2, y + 28, w)
        x = LEFT + width + 72
        caption(draw, title, text, x, y + h // 2, RIGHT - x)
    return page


def side_by_side(title, columns, *, unit):
    """HUDs at one scale in front of the same place, one point under each."""
    page = heading(title)
    draw = ImageDraw.Draw(page)
    top, height = 288, 800
    page.paste(scenery((RIGHT - LEFT, height), .56), (LEFT, top))
    room = (RIGHT - LEFT) / len(columns)
    for i, (hud, framed, name, text) in enumerate(columns):
        # A wide tooltip gives way instead of hanging over the scenery
        scale = min(unit / DETAIL, (room - 48) / hud.width)
        w, h = round(hud.width * scale), round(hud.height * scale)
        x, y = round(LEFT + i * room + (room - w) / 2), round(top + (height - h) / 2)
        if framed:
            paste_panel(page, hud, x, y, w)
        else:
            hud = hud.resize((w, h), Image.Resampling.LANCZOS)
            page.paste(hud, (x, y), hud)
        left = round(LEFT + i * room)
        wrap(draw, name.upper(), left, 1194, room - 40, face(76, "title"), 1, TEXT)
        wrap(draw, text, left, 1262, room - 56, face(44), 2)
    return page


def loot_list(d):
    tile, fresh, tip = "loot-value-enUS", "loot-fresh-enUS", "loot-tip-gear-enUS"
    require_labels(d, tile, "Mageweave Cloth", "×34", "3g 23s", "4 more · 7g 09s")
    require_labels(d, fresh, "Runecloth", "+4", "×26")
    require_labels(d, tip, "The Hand of Antu'sul", "Speed 2.70", "Value", "4g 82s 22c", "Vendor")
    return side_by_side("Your loot, worth most first", (
        (crop_exact(d, tile), True, "One row per item", "34 Mageweave Cloth, one value. The icon by Loot sorts."),
        (crop_exact(d, fresh), True, "New drops shimmer", "4 Runecloth just came in, from further down the list."),
        (crop_exact(d, tip, ["HIVEFarmPreviewTip"]), True, "The item and its value", "WoW's own tooltip, with the value and its price source below."),
    ), unit=2.5)


def timer(d):
    run, limit = "hud-compact-c-instance-enUS", "hud-compact-limit-enUS"
    require_labels(d, run, "10:15", "12:07", "-1:52", "4/5")
    require_labels(d, limit, "5/5", "free in 12:41")
    return side_by_side("Run timer and instance limit", (
        (crop_exact(d, run), True, "Against your best", "10:15 now, 12:07 is the time to beat."),
        (crop_exact(d, limit), True, "Five per hour", "At the limit you see when the next one is free."),
    ), unit=2.2)


def layouts(d):
    tile, bar, bare = "hud-compact-recap-enUS", "hud-micro-recap-enUS", "hud-compact-d2-frameless-instance-enUS"
    for name in (tile, bar):
        require_labels(d, name, "64g", "52g 74s*", "4/5")
    return side_by_side("Tile, bar or no frame at all", (
        (crop_exact(d, tile), True, "Compact tile", "Rate, loot, last run and limit."),
        (crop_exact(d, bar), True, "Micro bar", "The same run, a quarter of the height."),
        (crop_exact(d, bare, clear=True), False, "No background", "Works for both of them."),
    ), unit=2.15)


def databar(d):
    """The whole bar in front of the gate, the tooltip under it as in the game, three points beside that."""
    name = "databar-enUS"
    require_labels(d, name, "63g/h*", "4/5", "Session & settings")
    page = heading("Gold per hour in your data bar")
    draw = ImageDraw.Draw(page)
    page.paste(scenery((RIGHT - LEFT, 1056), .56), (LEFT, 288))
    left = LEFT + 48
    height = paste_panel(page, crop_exact(d, name, ["HIVEFarmPreviewBar"]), left, 336, RIGHT - LEFT - 96)
    top = 336 + height + 28
    tip = crop_exact(d, name, ["HIVEFarmPreviewTip"])
    width = 960
    tall = paste_panel(page, tip, left, top, width)
    if top + tall > 1344:
        raise ValueError("The tooltip hangs out of the picture")
    x = left + width + 72
    for i, (label, text) in enumerate((
        ("Always in view", "Your rate stands in the bar, even with the HUD hidden."),
        ("Point at it", "Session, earnings and instances at a glance."),
        ("Click it", "Left for the HUD, right for session and settings."),
    )):
        caption(draw, label, text, x, top + round(tall * (i + .5) / 3), RIGHT - x - 48)
    return page


def prices(d):
    name = "window-prices-all8-enUS"
    require_labels(d, name, "TradeSkillMaster", "Auctionator", "NaowhForever", "Goldwright", "AuctionDB (AHDB)", "Auctioneer",
                   "auxForever", "Vendor", "Auction cut (5%)")
    return window("Prices from your auction addon", crop_exact(d, name), (
        ("Drag to sort", "The first addon with a price wins. Vendor value always works."),
        ("After the cut", "Take off the 5% auction cut, repairs and consumables."),
        ("Worth the trip", "Set how much more an auction has to pay than the vendor."),
    ))


def run_card(d, locale):
    """The picture for announcements, 1200 x 630: the last run on the HUD."""
    de = locale == "deDE"
    name = "hud-compact-recap-" + locale
    require_labels(d, name, "Letzter Run" if de else "Last run", "11:50", "16g 66s*")
    page = scenery((2400, 1260), .95, .5)
    shade(page, (0, 0, 1900, 1260), .98, 0)
    draw = ImageDraw.Draw(page)
    mark = logo(558)
    page.paste(mark, (LEFT, 92), mark)
    lines = ("WAR DAS EIN", "GUTER RUN?") if de else ("WAS THAT A", "GOOD RUN?")
    draw.text((LEFT, 520), lines[0], font=face(180, "title"), fill=TEXT, anchor="ls")
    draw.text((LEFT, 698), lines[1], font=face(180, "title"), fill=GOLD, anchor="ls")
    wrap(draw, "Zul'Farrak in 11:50, Beute für 16g 66s." if de else "Zul'Farrak in 11:50 with 16g 66s in loot.", 100, 806, 1100,
         face(50), 2, TEXT)
    draw.text((100, 1150), "* Beispiel mit geschätzten Preisen" if de else "* Example with estimated prices", font=face(38),
              fill=BODY, anchor="ls")
    hud = crop_exact(d, name)
    width = 960
    paste_panel(page, hud, 1340, (1260 - hud.height * width / hud.width) / 2, width)
    return page.resize((1200, 630), Image.Resampling.LANCZOS)


PICTURES = {
    "gallery-farms-en": cover,
    "showcase-overview-en": spots,
    "gallery-sessions-en": sessions,
    "gallery-loot-en": loot_list,
    "gallery-session-en": vendor,
    "gallery-item-rules-en": item_rules,
    "gallery-sulthraze-en": swords,
    "gallery-timer-en": timer,
    "gallery-hud-en": layouts,
    "gallery-databar-en": databar,
    "gallery-prices-hud-en": prices,
    "farm-run-en": lambda d: run_card(d, "enUS"),
    "farm-run-de": lambda d: run_card(d, "deDE"),
}


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    names = sys.argv[2:] or list(PICTURES)
    out = Path(os.getenv("HIVEFARM_ART_OUT") or ART)
    out.mkdir(parents=True, exist_ok=True)
    for name in names:
        page = PICTURES[name](sys.argv[1]).convert("RGB")
        if name == "gallery-farms-en":
            # CurseForge silently drops uploads above about 2 MB. A painting loses nothing visible with its last bit gone.
            page = page.point([min(254, (v + 1) // 2 * 2) for v in range(256)] * 3)
        page.save(out / (name + ".png"), "PNG", optimize=True)
        print(name, page.size, (out / (name + ".png")).stat().st_size)


if __name__ == "__main__":
    main()
