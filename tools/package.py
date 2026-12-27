#!/usr/bin/env python3
"""Writes dist/HIVEFarm-<version>.zip: the addon as a player installs it.

The package holds only HIVEFarm/, with its Lua modules, OFL fonts, brand/icon/zone media,
and licences. No docs, tests, tools, or local status files are shipped.

usage: python3 -I tools/package.py [--out DIR]
"""
import argparse
import os
import re
import tempfile
import zipfile
from pathlib import Path

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = "HIVEFarm"


# The faces tools/build_fonts.py builds, then titles and small caps.
FONTS = ("Inter-Regular.ttf", "Inter-SemiBold.ttf", "Inter-SemiBold-Large.ttf", "Inter-Regular-12.ttf",
         "Inter-Regular-13.ttf",
         *("Inter-SemiBold-%d.ttf" % size for size in (12, 13, 14, 16, 18, 24, 26, 28)),
         "BigShouldersDisplay-Black.ttf", "BarlowCondensed-BoldCaps.ttf")


def fail(message):
    raise SystemExit("package: " + message)


def toc(path):
    """A TOC's fields ("## Name: value") and the files it lists."""
    fields, files = {}, []
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        match = re.match(r"^##\s*([^:]+):\s*(.*?)\s*$", line)
        if match:
            fields[match.group(1)] = match.group(2)
        elif line.strip() and not line.startswith("#"):
            files.append(line.strip())
    return fields, files


def version(root=ROOT):
    return toc(os.path.join(root, ADDON, ADDON + ".toc"))[0].get("Version")


def names_expressway(path):
    """Whether a font file names Expressway anywhere in it (ASCII or UTF-16)."""
    data = Path(path).read_bytes().lower()
    word = "expressway"
    return any(form in data for form in (word.encode("ascii"), word.encode("utf-16-be"), word.encode("utf-16-le")))


def strip_lua_comments(raw):
    raw = re.sub(r"--\[(=*)\[.*?\]\1\]", "", raw, flags=re.S)
    cleaned = []
    for line in raw.splitlines():
        in_q = None
        esc = False
        cut = len(line)
        for idx, ch in enumerate(line):
            if in_q:
                if esc:
                    esc = False
                elif ch == "\\":
                    esc = True
                elif ch == in_q:
                    in_q = None
            elif ch in ('"', "'"):
                in_q = ch
            elif ch == "-" and idx + 1 < len(line) and line[idx + 1] == "-":
                cut = idx
                break
        cleaned.append(line[:cut])
    return "\n".join(cleaned)


def check_addon(root):
    addon_dir = os.path.join(root, ADDON)
    toc_path = os.path.join(addon_dir, ADDON + ".toc")
    fields, listed = toc(toc_path)
    if not fields.get("Version"):
        fail("the TOC has no version")
    if fields.get("Interface") != "16001":
        fail("expected Interface 16001 for WoW Forever, got: " + str(fields.get("Interface")))
    if fields.get("SavedVariables") != "HIVEFarmDB" or "SavedVariablesPerCharacter" in fields:
        fail("the only SavedVariables must be HIVEFarmDB")
    if not os.path.isfile(os.path.join(addon_dir, "LICENSE.txt")):
        fail("the addon licence is missing: LICENSE.txt")
    for name in listed:
        if not os.path.isfile(os.path.join(addon_dir, name.replace("\\", "/"))):
            fail("the TOC lists a file that is not there: " + name)

    fonts_dir = os.path.join(addon_dir, "Media", "Fonts")
    for req in (*FONTS, "OFL.txt"):
        if not os.path.isfile(os.path.join(fonts_dir, req)):
            fail("required font/licence file missing: Media/Fonts/" + req)

    known_fonts = {name.lower() for name in FONTS}
    toc_set = {name.replace("\\", "/") for name in listed}
    doc_allow = {
        ADDON + ".toc",
        "LICENSE.txt",
        "Media/Fonts/OFL.txt",
        *("Media/Fonts/" + name for name in FONTS),
    }

    corpus_parts = [Path(toc_path).read_text(encoding="utf-8", errors="ignore")]
    for name in toc_set:
        if name.lower().endswith(".lua"):
            raw = Path(os.path.join(addon_dir, name)).read_text(encoding="utf-8", errors="ignore")
            corpus_parts.append(strip_lua_comments(raw))
    corpus = "\n".join(corpus_parts).lower()
    norm_corpus = corpus.replace("\\\\", "/").replace("\\", "/")

    for folder, _, files in os.walk(addon_dir):
        for name in files:
            full = os.path.join(folder, name)
            rel = os.path.relpath(full, addon_dir).replace(os.sep, "/")
            low = name.lower()
            if "expressway" in low:
                fail("Expressway font may not be shipped: " + full)
            if low.endswith((".ttf", ".otf")):
                if os.path.dirname(rel) != "Media/Fonts" or low not in known_fonts:
                    fail("unexpected font file in addon folder: " + rel)
                if names_expressway(full):
                    fail("Expressway font may not be shipped: " + full + " names it inside")
            if rel in doc_allow or rel in toc_set:
                continue
            if rel.startswith("Media/"):
                stem = os.path.splitext(low)[0]
                rel_no_ext = os.path.splitext(rel.lower())[0]
                sub_no_ext = rel_no_ext[len("media/"):]
                subdir = os.path.dirname(rel).lower()
                referenced = (
                    low in norm_corpus
                    or rel_no_ext in norm_corpus
                    or sub_no_ext in norm_corpus
                )
                if not referenced and subdir in ("media/brand", "media/icons", "media/shapes", "media/zones"):
                    referenced = ('"' + stem + '"') in norm_corpus or ("'" + stem + "'") in norm_corpus
                if not referenced:
                    fail("unreferenced media file would ship in package: " + rel)
            else:
                fail("file not listed in TOC would ship in package: " + rel)
    return fields


def manifest(root=ROOT):
    """Every file of the package, checked: (path in the zip, path on disk), sorted."""
    check_addon(root)
    out = []
    for folder, _, files in os.walk(os.path.join(root, ADDON)):
        for name in files:
            path = os.path.join(folder, name)
            out.append((os.path.relpath(path, root).replace(os.sep, "/"), path))
    for name, _ in out:
        if not name.startswith(ADDON + "/"):
            fail("not part of the package: " + name)
    return sorted(out)


def build(out=None, root=ROOT, files=None):
    files = manifest(root) if files is None else files
    out = out or os.path.join(root, "dist")
    os.makedirs(out, exist_ok=True)
    target = os.path.join(out, "%s-%s.zip" % (ADDON, version(root)))
    fd, tmp_path = tempfile.mkstemp(prefix=".%s-" % ADDON, suffix=".zip.tmp", dir=out)
    os.close(fd)
    try:
        with zipfile.ZipFile(tmp_path, "w", zipfile.ZIP_DEFLATED) as z:
            for name, path in files:
                z.write(path, name)
        os.chmod(tmp_path, 0o644)
        os.replace(tmp_path, target)
    except BaseException:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise
    print("%s: %d files, %.0f kB" % (target, len(files), os.path.getsize(target) / 1024))
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", help="the folder for the zip (dist/ if not given)")
    build(parser.parse_args().out)


if __name__ == "__main__":
    main()
