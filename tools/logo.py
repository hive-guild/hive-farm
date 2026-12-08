#!/usr/bin/env python3
"""Builds HIVE Farm logo variants, CurseForge avatar and WoW 64x64 TGA icon.

Uses only shipped OFL fonts (Overpass-Bold.ttf) + rsvg-convert + Pillow + fontTools.
Outputs:
  docs/art/logo-varianten.png         4 HIVE-family drafts at 240/64/32/20 px
  docs/art/logo.svg, logo-512.png     active icon vector & preview
  docs/art/avatar.png                 400x400 badge with FARM band
  HIVEFarm/Media/Brand/icon.tga       64x64 32-bit uncompressed RGBA TGA for WoW Forever

usage: python3 -I tools/logo.py
"""
import io
import math
import os
import subprocess
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT = os.path.join(ROOT, "HIVEFarm", "Media", "Overpass-Bold.ttf")

PLATE = "#08090c"
NIGHT = "#0e1116"
BAND = "#1b212b"
EMBER = "#ff174d"
GOLD = "#ffcf54"
EMERALD = "#3ad078"
TRACK = "#1d232d"
DIMPIP = "#3a4352"
TEXT = "#eef0f3"

SIGNET = (
    "M787 126 877 667C820 684 760 677 691 614L676 561 653 554V825H594V526"
    "C549 491 518 439 515 389H572C581 449 631 496 719 509L742 581Q777 605 "
    "809 615L744 239 668 301C590 262 506 255 438 292C365 325 313 390 313 "
    "466C313 518 333 561 364 593V462H423V629C468 646 518 654 576 654V712"
    "C388 712 256 620 256 471C256 301 437 147 661 235Z"
)
EYE = "M724 366 753 459 696 404 721 399Z"
FOOT = "M356 693Q384 708 415 717V825H356Z"
SIG_C = (566.5, 475.5)
VX, VY, VW, VH = 190, 85, 760, 760
CX, CY = 570, 465
RX = 96

_font = TTFont(FONT)
_gs = _font.getGlyphSet()
_cmap = _font.getBestCmap()
_upm = _font["head"].unitsPerEm
CAP = _font["OS/2"].sCapHeight / _upm


def text_width(s, size, tracking=0.0):
    return sum(_font["hmtx"][_cmap[ord(c)]][0] for c in s) * size / _upm + tracking * (len(s) - 1)


def text_path(s, size, x, baseline, tracking=0.0, fill=TEXT, anchor="start"):
    k = size / _upm
    if anchor == "middle":
        x -= text_width(s, size, tracking) / 2
    parts = []
    for c in s:
        g = _cmap[ord(c)]
        pen = SVGPathPen(_gs)
        _gs[g].draw(TransformPen(pen, (k, 0, 0, -k, x, baseline)))
        parts.append(pen.getCommands())
        x += _font["hmtx"][g][0] * k + tracking
    return f'<path fill="{fill}" d="{" ".join(parts)}"/>'


def signet(scale=0.80, dx=0, dy=0, accent=EMBER):
    tx = CX + dx - SIG_C[0] * scale
    ty = CY + dy - SIG_C[1] * scale
    return (
        f'<g transform="translate({tx:.1f} {ty:.1f}) scale({scale:.3f})">'
        f'<path fill="#fff" stroke="#fff" stroke-width="8" stroke-linejoin="round" d="{SIGNET}"/>'
        f'<path fill="{accent}" d="{EYE}"/>'
        f'<path fill="{accent}" d="{FOOT}"/>'
        f"</g>"
    )


def arc(cx, cy, r, a0, a1):
    r0, r1 = math.radians(a0 - 90), math.radians(a1 - 90)
    x0, y0 = cx + r * math.cos(r0), cy + r * math.sin(r0)
    x1, y1 = cx + r * math.cos(r1), cy + r * math.sin(r1)
    large = 1 if (a1 - a0) > 180 else 0
    return f"M{x0:.1f} {y0:.1f}A{r} {r} 0 {large} 1 {x1:.1f} {y1:.1f}"


def card_edge(color, width=68):
    return (
        f'<g clip-path="url(#plate)">'
        f'<rect x="{VX}" y="{VY}" width="{width}" height="{VH}" fill="{color}"/>'
        f"</g>"
    )


# Variant A: HIVE family sibling to HIVE Combat (emerald profit edge + classic signet)
VAR_A = card_edge(EMERALD) + signet(scale=0.76, dx=26, dy=0, accent=EMBER)

# Variant B: 5-segment Forever hourly lockout ring (3 gold, 2 dim) around HIVE signet
_segs = []
for idx in range(5):
    start = idx * 72 + 8
    end = (idx + 1) * 72 - 8
    col = GOLD if idx < 3 else DIMPIP
    _segs.append(f'<path d="{arc(CX, CY, 314, start, end)}" fill="none" stroke="{col}" stroke-width="40" stroke-linecap="round"/>')
VAR_B = "".join(_segs) + signet(scale=0.58, dx=0, dy=0, accent=EMBER)

# Variant C: Gold-to-emerald split edge + crisp minimal gold coin badge in bottom right
VAR_C = (
    '<g clip-path="url(#plate)">'
    f'<rect x="{VX}" y="{VY}" width="66" height="{VH // 2}" fill="{GOLD}"/>'
    f'<rect x="{VX}" y="{VY + VH // 2}" width="66" height="{VH - VH // 2}" fill="{EMERALD}"/>'
    "</g>"
    + signet(scale=0.70, dx=16, dy=-16, accent=EMBER)
    + f'<circle cx="798" cy="702" r="92" fill="{PLATE}" stroke="{GOLD}" stroke-width="24"/>'
    + f'<circle cx="798" cy="702" r="44" fill="{GOLD}"/>'
)

# Variant D: Classic HIVE-Red edge + warm gold accents inside the HIVE signet
VAR_D = card_edge(EMBER) + signet(scale=0.76, dx=26, dy=0, accent=GOLD)

VARIANTS = [
    ("A", "Smaragd-Karte", "HIVE-Combat-Geschwister: Smaragd-Kante fuer Farm/Profit, Signet unveraendert.", VAR_A, EMERALD),
    ("B", "5er-Takt", "Fuenf Forever-Lockout-Segmente in Gold rund um das HIVE-Signet.", VAR_B, GOLD),
    ("C", "Gold-Muenze", "Gold/Smaragd-Kante plus klares Muenzen-Detail unten rechts.", VAR_C, GOLD),
    ("D", "HIVE-Rot & Gold", "Klassische HIVE-Rot-Kante mit warmen Gold-Akzenten im Signet.", VAR_D, EMBER),
]
CHOSEN = "A"


def icon_svg(body, title="HIVE Farm"):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{VX} {VY} {VW} {VH}">\n'
        f"  <title>{title}</title>\n"
        f'  <defs><clipPath id="plate"><rect x="{VX}" y="{VY}" width="{VW}" height="{VH}" rx="{RX}"/></clipPath></defs>\n'
        f'  <rect x="{VX}" y="{VY}" width="{VW}" height="{VH}" rx="{RX}" fill="{PLATE}"/>\n'
        f"  {body}\n</svg>\n"
    )


def avatar_word(s, width, y_mid, cx, fill, tracking_em=0.08, heavy=3.0):
    unit = text_width(s, 1.0, tracking_em)
    size = (width - heavy) / unit
    base = y_mid + CAP * size / 2
    p = text_path(s, size, cx, base, tracking_em * size, fill, "middle")
    if heavy:
        p = p.replace("<path ", f'<path stroke="{fill}" stroke-width="{heavy:.2f}" stroke-linejoin="round" ', 1)
    return p


def avatar_svg(edge_color=EMERALD, signet_accent=EMBER):
    x, y, w, h, edge, r = 30, 30, 340, 340, 20, 14
    by = 292
    word = avatar_word("FARM", 220, (by + y + h) / 2, x + (w + edge) / 2, TEXT, 0.08, heavy=3.0)
    card = (
        f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="#0d1015"/>'
        f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="none" stroke="#202631" stroke-width="2"/>'
        f'<path d="M{x + r} {y}h{edge - r}v{h}h{-(edge - r)}a{r} {r} 0 0 1 {-r} {-r}V{y + r}a{r} {r} 0 0 1 {r} {-r}z" '
        f'fill="{edge_color}"/>'
    )
    band = (
        f'<clipPath id="c{x}"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}"/></clipPath>'
        f'<g clip-path="url(#c{x})">'
        f'<rect x="{x + edge}" y="{by}" width="{w - edge}" height="{y + h - by}" fill="{BAND}"/>'
        f'<rect x="{x + edge}" y="{by}" width="{w - edge}" height="2" fill="{edge_color}"/>'
        f"</g>"
    )
    box = 248
    cx, cy = x + (w + edge) / 2, (y + by) / 2
    sig = (
        f'<svg x="{cx - box / 2}" y="{cy - box / 2}" width="{box}" height="{box}" '
        f'viewBox="{VX} {VY} {VW} {VH}">{signet(scale=0.80, accent=signet_accent)}</svg>'
    )
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="400" height="400" viewBox="0 0 400 400">'
        '<defs><radialGradient id="g" cx="50%" cy="42%" r="70%">'
        '<stop offset="0" stop-color="#171b22"/><stop offset="1" stop-color="#090a0d"/>'
        "</radialGradient></defs>"
        '<rect width="400" height="400" fill="url(#g)"/>'
        + card + band + sig + word
        + "</svg>\n"
    )


def render(svg, w, h=None):
    args = ["rsvg-convert", "-w", str(w)] + (["-h", str(h)] if h else [])
    png = subprocess.run(args, input=svg.encode(), check=True, capture_output=True).stdout
    return Image.open(io.BytesIO(png)).convert("RGBA")


def build_sheet(path):
    fnt = lambda z: ImageFont.truetype(FONT, z)
    n = len(VARIANTS)
    sheet = Image.new("RGB", (n * 290 + 30, 470), (14, 17, 22))
    d = ImageDraw.Draw(sheet)
    d.rectangle([24, 22, 28, 46], fill=(240, 45, 75))
    d.text((38, 34), "HIVE Farm · Vektor-Logo-Entwuerfe (Vorschlag A als v0.1.0-Default)",
           font=fnt(19), fill=(238, 240, 243), anchor="lm")
    for i, (key, name, idea, body, _) in enumerate(VARIANTS):
        x = 30 + i * 290
        svg = icon_svg(body)
        big = render(svg, 236, 236)
        sheet.paste(big, (x, 72), big)
        for j, z in enumerate((64, 32, 20)):
            sm = render(svg, z, z)
            sheet.paste(sm, (x + j * 76, 324), sm)
        chosen = (key == CHOSEN)
        d.text((x, 400), f"{key} · {name}" + (" (Default)" if chosen else ""),
               font=fnt(15), fill=(58, 208, 120) if chosen else (238, 240, 243), anchor="la")
        line, q = "", 0
        for word in idea.split(" "):
            if d.textlength(line + word, font=fnt(11)) > 246 and line:
                d.text((x, 422 + q * 15), line.strip(), font=fnt(11), fill=(148, 157, 172), anchor="la")
                line, q = "", q + 1
            line += word + " "
        d.text((x, 422 + q * 15), line.strip(), font=fnt(11), fill=(148, 157, 172), anchor="la")
    sheet.save(path, format="PNG", optimize=False)


def main():
    art = os.path.join(ROOT, "docs", "art")
    os.makedirs(art, exist_ok=True)
    chosen_body = next(b for k, _, _, b, _ in VARIANTS if k == CHOSEN)
    chosen_edge = next(c for k, _, _, _, c in VARIANTS if k == CHOSEN)
    svg = icon_svg(chosen_body)
    with open(os.path.join(art, "logo.svg"), "w") as f:
        f.write(svg)
    render(svg, 512, 512).save(os.path.join(art, "logo-512.png"), format="PNG", optimize=False)
    build_sheet(os.path.join(art, "logo-varianten.png"))
    render(svg, 64, 64).save(os.path.join(ROOT, "HIVEFarm", "Media", "Brand", "icon.tga"), format="TGA")
    render(avatar_svg(chosen_edge), 400, 400).convert("RGB").save(
        os.path.join(art, "avatar.png"), format="PNG", optimize=False
    )
    print("logo build ok")


if __name__ == "__main__":
    main()
