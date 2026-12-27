#!/usr/bin/env python3
"""Builds the two text faces (HIVEFarm/Media/Fonts/Inter-Regular.ttf and Inter-SemiBold.ttf) from Inter's variable font
(tools/fonts/inter, SIL OFL 1.1), fitted to how the game's client draws small text, and Inter-SemiBold-Large.ttf,
Inter as designed, for the figures of 16 and more (Media.SetFont).

What the client does, measured on a screenshot of the menu (2560 x 1440, 1 unit = 1 pixel; every row of the
Tile Look page met within a hair by a model of these rules):
  - It hints nothing: neither the font's own instructions nor FreeType's autohinter.
  - Every letter moves the pen by its advance rounded UP to whole pixels, and there is no kerning from GPOS.
    Plain Inter at 13 came out 7 % too wide, with holes beside the narrow letters.
  - A letter whose ink begins exactly on a pixel (in FreeType's 1/64) is put one pixel too far left, as if its bearing
    were rounded up less one. Inter's l n h m p r begin at 64/64 at size 13 ("Styl e", "Displ ay").

So the fitting is done in the outlines, for PX = 13, the size of the rows, buttons and navigation:
  - x: a letter's first stem begins a hair before a whole pixel, its last stem ends on one, middle stems begin on one.
  - y: baseline, x-height (7) and capitals and ascenders (10) on whole pixels, overshoots with them, crossbars too.
  - Advances: the pixels wanted at 13, a hair under. At other sizes half a pixel (of 13) less than designed, so that
    rounding up lands on the nearest pixel on average.
  - No letter's left or upper edge lies on a pixel's line itself at any of the menu's sizes (HAIR, SIZES).
The body face is Inter at 500 (400 before: strokes of 1.2 pixels were grey on the dark ground), the strong one at 600.

The files keep their names: a client that has the old ones open goes on drawing those until it is restarted.
HIVE Combat (tools/menu_font.py), HIVE Guild Tools (tools/menu_font.py) and HIVE Farm (tools/build_fonts.py) build the
same small letters, only paths and family names differ: change all three together.

usage: python3 -I tools/build_fonts.py            write the files
       python3 -I tools/build_fonts.py --check    exit 1 unless the shipped files are what this builds
"""
import hashlib
import io
import os
import sys

import fontTools
from fontTools import subset
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont, newTable
from fontTools.ttLib.tables._g_l_y_f import GlyphCoordinates
from fontTools.ttLib.tables.ttProgram import Program
from fontTools.varLib import instancer

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "tools", "fonts", "inter", "Inter-VF.ttf")
SOURCE_SHA256 = "29160a80ff49ddcab2c97711247e08b1fab27a484a329ce8b813d820dc559031"
FONTTOOLS_VERSION = "4.69.1"   # the bytes depend on it
MEDIA = os.path.join(ROOT, "HIVEFarm", "Media", "Fonts")
# file: weight, room added to every letter in pixels, family, size it is fitted to, capitals and space in its pixels.
# The first two are shared with the other addons. The rest exist for one size each: a letter fitted to 13 pixels has
# its edges between the pixels at 12 or 16 (Media.SetFont picks the file).
FACES = {
    "Inter-Regular.ttf": (500, 0.12, "HIVE Farm Inter", 13, 10, 4),
    "Inter-SemiBold.ttf": (600, 0.08, "HIVE Farm Inter SemiBold", 13, 10, 4),
    "Inter-Regular-12.ttf": (500, 0.12, "HIVE Farm Inter 12", 12, 9, 4),
    "Inter-SemiBold-12.ttf": (600, 0.08, "HIVE Farm Inter SemiBold 12", 12, 9, 4),
    "Inter-Regular-13.ttf": (500, 0.12, "HIVE Farm Inter 13", 13, 10, 4),
    "Inter-SemiBold-13.ttf": (600, 0.08, "HIVE Farm Inter SemiBold 13", 13, 10, 4),
    "Inter-SemiBold-14.ttf": (600, 0.08, "HIVE Farm Inter SemiBold 14", 14, 10, 4),
    "Inter-SemiBold-16.ttf": (600, 0.08, "HIVE Farm Inter SemiBold 16", 16, 12, 5),
    "Inter-SemiBold-18.ttf": (600, 0.08, "HIVE Farm Inter SemiBold 18", 18, 13, 5),
    "Inter-SemiBold-24.ttf": (600, 0.08, "HIVE Farm Inter SemiBold 24", 24, 17, 6),
    "Inter-SemiBold-26.ttf": (600, 0.08, "HIVE Farm Inter SemiBold 26", 26, 19, 7),
    "Inter-SemiBold-28.ttf": (600, 0.08, "HIVE Farm Inter SemiBold 28", 28, 20, 7),
}
# Pixels a face stands lower. The client sets size 13 one pixel above the middle of its line (measured on three
# screenshots beside an icon, in a button and beside size 12), so capitals miss the icon and the text next to them.
DROP = {"Inter-Regular-13.ttf": 1, "Inter-SemiBold-13.ttf": 1}
LARGE, LARGE_FAMILY = "Inter-SemiBold-Large.ttf", "HIVE Farm Inter Large"
PX = 13
SIZES = (11, 12, 13, 14, 15)   # what the three HIVE addons write in; the letters are the same in all of them
HAIR = 0.05                # pixels; 0.95 is a bearing the client was seen to draw in its place
CLEAR = 1 / 40             # how near a pixel's line an edge may come: more than 1/64
# What the files held before: the Latin blocks, punctuation, arrows and a few signs (HIVE Guild Tools' build_media.py).
CHARS = (list(range(0x20, 0x7F)) + list(range(0xA0, 0x250)) + list(range(0x1E00, 0x1F00)) + list(range(0x2000, 0x2070))
         + [0x20AC, 0x2122, 0x2212, 0x2713, 0x2715] + list(range(0x2190, 0x219A)) + [0x0394, 0x221E, 0x2260, 0x25CF])


def fonttools_mismatch(installed=None):
    installed = installed or fontTools.version
    if installed == FONTTOOLS_VERSION:
        return None
    return ("fontTools %s installed, %s pinned: install %s (pip install fonttools==%s) or rebuild and commit the font"
            % (installed, FONTTOOLS_VERSION, FONTTOOLS_VERSION, FONTTOOLS_VERSION))


def edges(glyph, axis):
    """The straight edges across an axis: position, from, to, direction."""
    found, start = [], 0
    for end in glyph.endPtsOfContours:
        points = glyph.coordinates[start:end + 1]
        start = end + 1
        for i, p in enumerate(points):
            q = points[(i + 1) % len(points)]
            length = q[1 - axis] - p[1 - axis]
            if abs(p[axis] - q[axis]) <= 6 and abs(length) > 60:
                found.append(((p[axis] + q[axis]) / 2, min(p[1 - axis], q[1 - axis]), max(p[1 - axis], q[1 - axis]),
                              1 if length > 0 else -1))
    return found


def stems(found, shortest, thinnest, thickest):
    """Two opposite edges a stroke's width apart that face each other: (from, to), in order, none over another."""
    joined = []
    for pos, low, high, way in found:
        for edge in joined:
            if edge[1] == way and abs(edge[0] - pos) <= 12:
                edge[2], edge[3], edge[4] = min(edge[2], low), max(edge[3], high), edge[4] + high - low
                break
        else:
            joined.append([pos, way, low, high, high - low])
    joined = [edge for edge in joined if edge[4] >= shortest]
    pairs = []
    for a in joined:
        facing = [b[0] for b in joined if b[1] == -a[1] and thinnest <= b[0] - a[0] <= thickest
                  and min(a[3], b[3]) - max(a[2], b[2]) > 0.25 * min(a[3] - a[2], b[3] - b[2])]
        if facing:
            pairs.append((a[0], min(facing)))
    out = []
    for pair in sorted(pairs):
        if not out or pair[0] >= out[-1][1] - 5:
            out.append(pair)
    return out


def warp(anchors):
    """Moves each anchor to its place, what lies between with it, the ends as their nearest anchor."""
    kept = []
    for a in sorted(anchors):
        if not kept or (a[0] > kept[-1][0] + 1 and a[1] >= kept[-1][1] + 1):
            kept.append(a)

    def move(v):
        if not kept:
            return v
        if v <= kept[0][0]:
            return v + kept[0][1] - kept[0][0]
        for (a, at), (b, bt) in zip(kept, kept[1:]):
            if v <= b:
                return at + (bt - at) * (v - a) / (b - a)
        return v + kept[-1][1] - kept[-1][0]
    return move


def fit(glyph, unit, caps, x_height, capitals, ascender):
    """The letter on the pixels of the size its face is made for."""
    hair = HAIR * unit

    def pixel(v):
        return round(v / unit) * unit
    # A hair under the line, as the left edges are before it.
    tops = ((x_height, pixel(x_height) - hair), (capitals, caps * unit - hair), (ascender, caps * unit - hair))

    def top(v):
        return next((to for at, to in tops if abs(v - at) <= 40), None)
    ys, done = [y for _, y in glyph.coordinates], []
    for low, high in stems(edges(glyph, 1), 110, 100, 360):
        if abs(low) <= 40:
            done += [(low, 0), (high, high - low)]
        elif top(high) is not None:
            done += [(low, top(high) - high + low), (high, top(high))]
        else:
            done += [(low, pixel(low)), (high, pixel(low) + high - low)]
    if abs(min(ys)) <= 40 and not any(abs(at - min(ys)) < 30 for at, _ in done):
        done.append((min(ys), 0))
    if top(max(ys)) is not None and not any(abs(at - max(ys)) < 30 for at, _ in done):
        done.append((max(ys), top(max(ys))))
    move_y = warp(done)
    done, upright = [], stems(edges(glyph, 0), 250, 120, 420)
    if upright:
        first, last = upright[0], upright[-1]
        left = pixel(first[0]) - hair
        done += [(first[0], left), (first[1], left + first[1] - first[0])]
        if len(upright) > 1:
            right = pixel(last[1])
            for low, high in upright[1:-1]:
                at = pixel((low - first[0]) / (last[1] - first[0]) * (right - left) + left)
                done += [(low, at), (high, at + high - low)]
            done += [(last[0], right - last[1] + last[0]), (last[1], right)]
    move_x = warp(done)
    glyph.coordinates = GlyphCoordinates([(round(move_x(x)), round(move_y(y))) for x, y in glyph.coordinates])


def on_a_line(value, em, sizes):
    """Whether an edge lies on a pixel's line at one of the sizes."""
    return any(abs(value * size / em - round(value * size / em)) < CLEAR for size in sizes)


def clear(value, em, sizes):
    """The nearest way off every line, in units."""
    return min((step for step in range(-12, 13) if not on_a_line(value + step, em, sizes)), key=abs, default=0)


def build(name):
    weight, room, family, px, caps, space = FACES.get(name) or (600, None, LARGE_FAMILY, PX, 0, 0)
    sizes = SIZES if px == PX else (px,)
    with open(SOURCE, "rb") as file:
        data = file.read()
    if hashlib.sha256(data).hexdigest() != SOURCE_SHA256:
        raise SystemExit("Inter-VF.ttf is not the source this was made for")
    font = TTFont(io.BytesIO(data), recalcTimestamp=False)
    options = subset.Options()
    options.layout_features, options.name_IDs, options.notdef_outline = [], ["*"], True
    cutter = subset.Subsetter(options)
    cutter.populate(unicodes=CHARS)
    cutter.subset(font)
    font = instancer.instantiateVariableFont(font, {"wght": weight, "opsz": 14})
    em, glyf, metrics = font["head"].unitsPerEm, font["glyf"], font["hmtx"]
    unit = em / px
    drawn, plain = font.getGlyphSet(), {}
    for glyph_name in font.getGlyphOrder():   # accents as parts of their letter, so that they move with it
        pen, out = DecomposingRecordingPen(drawn), TTGlyphPen(None)
        drawn[glyph_name].draw(pen)
        pen.replay(out)
        plain[glyph_name] = out.glyph()
        plain[glyph_name].recalcBounds(glyf)
    cmap = font.getBestCmap()
    heights = font["OS/2"].sxHeight, font["OS/2"].sCapHeight, plain[cmap[ord("l")]].yMax
    for glyph_name, glyph in plain.items():
        advance = metrics[glyph_name][0]
        if room is None:
            glyf[glyph_name] = glyph
            continue
        pixels = advance / unit
        if glyph.numberOfContours > 0:
            after = advance - glyph.xMax
            fit(glyph, unit, caps, *heights)
            glyph.recalcBounds(glyf)
            glyph.coordinates.translate((clear(glyph.xMin, em, sizes), -round(DROP.get(name, 0) * unit)))
            glyph.recalcBounds(glyf)
            pixels = (glyph.xMax + after) / unit
        if advance > 0:
            pixels = space if glyph_name in (cmap[0x20], cmap[0xA0]) else max(1, round(pixels + room))
            advance = int(min(pixels * unit - 6, max((pixels - 1) * unit + 6, advance + (room - 0.5) * unit)))
        glyf[glyph_name] = glyph
        metrics[glyph_name] = (advance, glyph.xMin if glyph.numberOfContours > 0 else 0)
    for tag in ("GPOS", "GSUB", "GDEF", "STAT"):
        if tag in font:
            del font[tag]
    # Instructions that do nothing, long enough that FreeType leaves the outlines alone elsewhere too (its autohinter
    # takes a font with fewer than eight bytes of them), as the client does.
    font["prep"] = newTable("prep")
    font["prep"].program = Program()
    font["prep"].program.fromBytecode(bytes([0xB0, 0x00, 0x21] * 4))
    for record in font["name"].names:
        if record.nameID in (1, 4, 16):
            record.string = family
        elif record.nameID in (3, 6):
            record.string = family.replace(" ", "")
    out = io.BytesIO()
    font.save(out)
    return out.getvalue()


def main():
    mismatch = fonttools_mismatch()
    if mismatch:
        raise SystemExit(mismatch)
    for name in (*FACES, LARGE):
        path, data = os.path.join(MEDIA, name), build(name)
        if "--check" in sys.argv[1:]:
            with open(path, "rb") as file:
                if file.read() != data:
                    raise SystemExit(name + " is not what tools/build_fonts.py builds: run python3 -I tools/build_fonts.py")
        else:
            # Whole or not at all: a running client may have the folder open.
            with open(path + ".new", "wb") as file:
                file.write(data)
            os.replace(path + ".new", path)
        print(name, len(data), "bytes")


if __name__ == "__main__":
    main()
