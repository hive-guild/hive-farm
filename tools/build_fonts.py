#!/usr/bin/env python3
"""Build the two HIVE Farm text faces with their original TrueType hints.

Download https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip
and run python3 -I tools/build_fonts.py /path/to/Inter-4.1.zip (fontTools 4.69.1).
The archive stays outside the repository and is never executed.
"""

import argparse
import hashlib
import io
from pathlib import Path
import zipfile

from fontTools import subset
from fontTools.ttLib import TTFont


OUT = Path(__file__).resolve().parents[1] / "HIVEFarm" / "Media" / "Fonts"
INTER_SHA256 = "9883fdd4a49d4fb66bd8177ba6625ef9a64aa45899767dde3d36aa425756b11e"
# Same text coverage and advances as the 0.9.7 subsets.
CHARS = (
    list(range(0x20, 0x7F)) + list(range(0xA0, 0x250)) + list(range(0x1E00, 0x1F00))
    + list(range(0x2000, 0x2070)) + [0x20AC, 0x2122, 0x2212, 0x2713, 0x2715]
    + list(range(0x2190, 0x219A)) + [0x0394, 0x221E, 0x2260, 0x25CF]
)


def build_face(data, style):
    font = TTFont(io.BytesIO(data), recalcTimestamp=False)
    options = subset.Options()
    options.name_IDs = ["*"]
    options.name_languages = ["*"]
    options.notdef_outline = True
    options.hinting = True
    sub = subset.Subsetter(options)
    sub.populate(unicodes=CHARS)
    sub.subset(font)

    # Keep a unique family and PostScript name so it cannot collide with
    # either upstream Inter or unhinted Inter subsets from other addons.
    names = font["name"]
    family = "HIVE Farm Inter"
    face = f"{family} {style}"
    postscript = "HIVEFarmInter-" + style
    fields = {1: face if style != "Regular" else family, 3: "4.001;" + postscript,
              4: face, 6: postscript, 16: family}
    for record in list(names.names):
        if record.nameID in fields:
            names.setName(fields[record.nameID], record.nameID, record.platformID,
                          record.platEncID, record.langID)

    if len(font.getBestCmap()) != 874 or not all(k in font for k in ("fpgm", "prep", "cvt ")):
        raise ValueError(f"{style}: missing glyphs or hinting instructions")
    result = io.BytesIO()
    font.save(result)
    return result.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    archive = parser.parse_args().archive
    with archive.open("rb") as src:
        sha = hashlib.file_digest(src, "sha256").hexdigest()
    if sha != INTER_SHA256:
        parser.error("Expected the original Inter-4.1.zip from rsms/inter v4.1")
    with zipfile.ZipFile(archive) as src:
        outputs = {"OFL.txt": src.read("LICENSE.txt")}
        for style in ("Regular", "SemiBold"):
            name = f"Inter-{style}.ttf"
            outputs[name] = build_face(src.read("extras/ttf/" + name), style)
    for name, data in outputs.items():
        (OUT / name).write_bytes(data)
        print(f"{name}: {len(data)} bytes")


if __name__ == "__main__":
    main()
