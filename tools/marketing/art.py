"""Original campaign layouts using the addon frames from the offline Forever client."""
from functools import lru_cache
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/curseforge"))
import build_showcase as show  # noqa: E402

GOLD, WHITE, MUTED = show.GOLD, show.WHITE, "#c6cfd9"
RED, GREEN, INK = "#f02d4b", "#62e09f", "#0b0d11"
BRAND = ROOT / "HIVEFarm/Media/Brand"
ANTIALIAS = Image.Resampling.LANCZOS
LANGS = {"de": "deDE", "en": "enUS"}


@lru_cache(maxsize=64)
def font(size, regular=False):
    return ImageFont.truetype(str(BRAND.parent / "Fonts" / f"Inter-{'Regular' if regular else 'SemiBold'}.ttf"), size)


def put(im, x, y, text, size, color=WHITE, *, anchor="ls", limit=None, plain=False):
    """Align type on a baseline. Refuse silent clipping after a copy change."""
    draw = ImageDraw.Draw(im)
    face = font(size, plain)
    x0, y0, x1, y1 = draw.textbbox((x, y), text, font=face, anchor=anchor)
    if x0 < 0 or y0 < 0 or x1 > im.width or y1 > im.height or (limit and x1 - x0 > limit):
        raise ValueError(f"{text!r} does not fit ({x0}, {y0}, {x1}, {y1})")
    draw.text((x, y), text, font=face, fill=color, anchor=anchor)


def save(im, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    im.convert("RGB").save(dest, format="PNG", compress_level=8)


def background(w, h, place="right"):
    """Keep the original ZF arch visible and reserve a quiet reading area."""
    art = show.journal(608191)
    canvas = Image.new("RGB", (w, h), INK)
    if place == "right":
        side = round(w * .77)
        canvas.paste(ImageOps.fit(art, (side, h), ANTIALIAS, centering=(.5, .34)), (w - side, 0))
        yy, xx = np.ogrid[0:h, 0:w]
        strength = np.clip((xx / w - .23) * 1.65, 0, 1) * (.78 - .53 * (yy / h))
    else:
        height = round(w * 1.04)
        resized = ImageOps.fit(art, (w, height), ANTIALIAS, centering=(.5, .22))
        canvas.paste(resized)
        yy, xx = np.ogrid[0:h, 0:w]
        fade = np.clip((height - yy) / (height * .59), 0, 1)
        strength = fade * (.41 + .45 * (xx / w) ** 2)
    mask = Image.fromarray((strength * 255).astype('uint8'))
    return Image.composite(canvas, Image.new("RGB", (w, h), INK), mask).convert("RGBA")


def stamp(im, x, y, right):
    show.wordmark(im, x, y)
    put(im, im.width - x, y, right, 30, WHITE, anchor="rs")


def social():
    """The centre square doubles as WowUp's icon when it crops a social preview."""
    im = Image.new("RGBA", (1280, 640), INK)
    art = ImageOps.fit(show.journal(608191), im.size, ANTIALIAS, centering=(.5, .20))
    yy, xx = np.ogrid[0:640, 0:1280]
    side = (np.abs(xx - 640) / 640) ** 1.4
    strength = .09 + .65 * side * (1 - (yy / 850) ** 2)
    im = Image.composite(art.convert("RGBA"), im, Image.fromarray((strength * 255).astype('uint8')))
    horse = Image.open(BRAND / "icon-frameless.tga").convert("RGBA")
    horse = horse.crop(horse.getbbox())
    # The source texture has limited resolution. Scale the original mark once.
    horse = ImageOps.contain(horse, (285, 285), ANTIALIAS)
    im.alpha_composite(horse, ((1280 - horse.width) // 2, 67))
    word = show.logo(462, name_only=True)
    im.alpha_composite(word, (409, 394))
    put(im, 640, 546, "WoW Forever", 42, GOLD, anchor="ms")
    return im


def comparison(hud, de):
    im = background(1600, 900)
    show.wordmark(im, 85, 110)
    put(im, 410, 110, "WoW Forever", 30, MUTED, plain=True)
    put(im, 81, 254, "Wie gut war der Run?" if de else "How good was that run?", 68, limit=825)
    put(im, 86, 326, "Zul’Farrak   /   4 Runs" if de else "Zul’Farrak   /   4 runs", 38, MUTED, plain=True)
    put(im, 84, 461, "Letzter Run" if de else "Last run", 39)
    put(im, 816, 466, "16g 66s*", 74, GOLD, anchor="rs")
    ImageDraw.Draw(im).line((85, 512, 815, 512), "#424852", width=2)
    put(im, 84, 608, "Typischer Run" if de else "Typical run", 39)
    put(im, 816, 613, "12g 57s*", 74, WHITE, anchor="rs")
    put(im, 85, 746, "/hf stats", 44, GOLD)
    put(im, 85, 811, "* Beispiel mit Schätzwerten" if de else "* Sample runs with estimated prices", 30, MUTED, plain=True)
    show.paste_panel(im, hud, 916, 137, 600)
    return im


def breakdown(hud, de):
    im = background(1080, 1350, "top")
    stamp(im, 68, 102, "WoW Forever")
    put(im, 66, 236, "Wie viel ist geschätzt?" if de else "How much is estimated?", 67, limit=950)
    show.paste_panel(im, hud, 230, 296, 620)
    x, w = 70, 940
    cut = x + round(w * 3167 / 5274)
    draw = ImageDraw.Draw(im)
    draw.rectangle((x, 994, cut - 4, 1011), GREEN)
    draw.rectangle((cut + 4, 994, x + w, 1011), GOLD)
    put(im, x - 2, 1112, "31g 67s", 73, GREEN)
    put(im, cut, 1112, "21g 07s*", 73, GOLD, limit=375)
    put(im, x, 1167, "Münzen und Händlerwert" if de else "Coins and vendor value", 36, WHITE, plain=True)
    put(im, cut + 2, 1167, "AH und Material" if de else "AH and materials", 36, WHITE, plain=True)
    put(im, x, 1273, "* Schätzung in einer Beispielsession" if de else "* Estimated value in a sample session", 32, MUTED, plain=True)
    return im


def visits(micro, de):
    im = background(1080, 1350, "top")
    stamp(im, 68, 102, "WoW Forever")
    put(im, 67, 270, "Noch ein Run?" if de else "One more run?", 89)
    put(im, 55, 513, "4/5", 218, GOLD)
    put(im, 72, 605, "Lokal gezählte Instanzen" if de else "Instances counted locally", 44)
    show.paste_panel(im, micro, 68, 684, 944)
    rows = (("Ein Reset macht keinen Platz frei.", "Ob du reinkommst, entscheidet WoW.") if de else
            ("A reset won’t free up a slot.", "WoW decides whether you can enter."))
    for i, line in enumerate(rows):
        put(im, 70, 1110 + i * 58, line, 44, plain=i > 0, limit=945)
    put(im, 70, 1275, "Zul’Farrak  ·  Beispiel" if de else "Zul’Farrak  ·  Sample run", 31, MUTED, plain=True)
    return im


def story(panels, de, frame, standalone=False):
    """Four standalone slides. Keep the text away from Shorts' right controls and bottom caption."""
    im = background(1080, 1920, "top")
    stamp(im, 90, 226, "WoW Forever")
    data = [
        ("Zul’Farrak", "Noch ein Run?", "One more run?", "pace",
         "HIVE Farm zählt vier Besuche.", "HIVE Farm counts four visits.",
         "Ein Reset gibt keinen Platz zurück.", "Resetting won’t free up a slot."),
        ("Zul’Farrak  /  11:50", "16g 66s*", "16g 66s*", "recap",
         "So viel war die Beute wert.", "That’s the value of this run’s loot.",
         "Aber was ist hier typisch?", "How does that compare?"),
        ("Zul’Farrak  /  Median", "12g 57s*", "12g 57s*", "compare",
         "Das ist der Median aus vier Runs.", "That’s the median of four runs.",
         "Der letzte lag 4g 09s darüber.", "The last one beat it by 4g 09s."),
        ("HIVE Farm  /  CurseForge", "/hf start", "/hf start", "ready",
         "Vor dem ersten Pull eingeben.", "Type it before your first pull.",
         "Nach drei Runs im selben Dungeon", "After three runs in one dungeon"),
    ]
    tag, title_de, title_en, key, de1, en1, de2, en2 = data[frame]
    put(im, 89, 362, tag, 42, WHITE, limit=864)
    put(im, 83, 533, title_de if de else title_en, 107 if frame == 0 else 144, GOLD, limit=865)
    if key == "compare":
        draw = ImageDraw.Draw(im)
        for y, label, amount, value, color in (
            (765, "Letzter Run" if de else "Last run", "16g 66s*", 1666, WHITE),
            (1010, "Median", "12g 57s*", 1257, GOLD),
        ):
            put(im, 88, y, label, 46, color)
            put(im, 938, y, amount, 60, color, anchor="rs")
            draw.rectangle((90, y + 44, 937, y + 83), "#333843")
            draw.rectangle((90, y + 44, 89 + round(848 * value / 1666), y + 83), color)
    else:
        w = 770 if key == "ready" else 864
        h = round(panels[key].height * w / panels[key].width)
        show.paste_panel(im, panels[key], (1032 - w) // 2, 899 - h // 2, w)
    put(im, 88, 1316, de1 if de else en1, 46, WHITE, limit=874)
    put(im, 88, 1382, de2 if de else en2, 45, MUTED, plain=True, limit=874)
    if frame == 3:
        put(im, 88, 1446, "siehst du den Median mit /hf stats." if de else "see your median with /hf stats.", 45, WHITE, limit=880)
    if standalone:
        put(im, 88, 1502, "HIVE Farm auf CurseForge" if de else "HIVE Farm on CurseForge", 42, GOLD)
    put(im, 90, 1560, "* Beispieldaten mit Schätzwerten" if de else "* Sample data with estimates", 30, MUTED, plain=True)
    if standalone:
        return im
    for i in range(4):
        ImageDraw.Draw(im).rectangle((90 + 214 * i, 1600, 287 + 214 * i, 1607), GOLD if i == frame else "#323844")
    return im


def captions(de):
    cues = (
        ("HIVE Farm zählt 4 von 5 Besuchen.\nEin Reset gibt keinen Platz zurück.",
         "HIVE Farm counts 4 of 5 visits.\nResetting won't free up a slot."),
        ("Zul’Farrak in 11:50. Die Beute ist\nim Beispiel geschätzte 16g 66s wert.",
         "Zul’Farrak in 11:50. Estimated loot\nfor this sample run is 16g 66s."),
        ("Der Median aus vier Runs liegt bei\n12g 57s*. Der letzte lag 4g 09s darüber.",
         "Median of four runs is 12g 57s*.\nThe last run beat it by 4g 09s."),
        ("/hf start vor dem ersten Pull.\nNach drei vollen Runs dort /hf stats.",
         "/hf start before the first pull.\nAfter three full runs there, /hf stats."),
    )
    return "\n".join(f"{i + 1}\n00:00:{i*4:02},000 --> 00:00:{(i+1)*4:02},000\n{cue[0 if de else 1]}\n"
                     for i, cue in enumerate(cues))


def video(stills, dest):
    # All four PNGs have the same dimensions. An image sequence keeps the
    # export independent of shell quoting and does not create an audio track.
    subprocess.run([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-threads", "1",
        "-framerate", "1/4", "-i", str(stills / "%d.png"), "-vf", "fps=24,format=yuv420p",
        "-c:v", "libx264", "-threads", "2", "-crf", "16", "-preset", "medium", "-movflags", "+faststart",
        "-map_metadata", "-1", "-t", "16", str(dest),
    ], check=True)


def build(preview, out, only=None):
    if not os.getenv("HIVEFARM_ICON_CACHE") or os.getenv("HIVEFARM_STRICT_ICONS") != "1":
        raise RuntimeError("Use the local Forever icon cache with HIVEFARM_STRICT_ICONS=1.")
    out.mkdir(parents=True, exist_ok=True)
    save(social(), out / "github-1280x640.png")
    for lang, locale in LANGS.items():
        if only and lang != only:
            continue
        de = lang == "de"
        names = {key: prefix + "-" + locale for key, prefix in {
            "compact": "hud-compact-recap", "split": "hud-compact-split", "pace": "hud-micro-pace", "recap": "hud-micro-recap",
            "ready": "hud-compact-a-ready", "stats": "window-stats-recap",
            "clam": "hud-micro-f-open", "combine": "hud-micro-combine",
        }.items()}
        show.require_labels(preview, names["compact"], "16g 66s*", "11:50", "52g 74s*")
        show.require_labels(preview, names["split"], "31g 67s", "21g 07s", "52g 74s*")
        show.require_labels(preview, names["stats"], "Zul'Farrak", "12g 57s*")
        show.require_labels(preview, names["split"], "Erhalten 13g 38s" if de else "Received 13g 38s")
        show.require_labels(preview, names["pace"], "4/5", "10:15", "Entzaubern" if de else "Disenchant")
        show.require_labels(preview, names["clam"], "Öffnen" if de else "Open", "3×")
        show.require_labels(preview, names["combine"], "Kombinieren" if de else "Combine", "+93s", "10:02")
        show.require_labels(preview, names["recap"], "16g 66s*")
        panels = {key: show.crop_exact(preview, name) for key, name in names.items()}
        for key in ("compact", "pace", "clam", "combine", "stats"):
            save(panels[key], out / f"ui-{key}-{lang}.png")
        save(comparison(panels["compact"], de), out / f"zf-{lang}.png")
        save(breakdown(panels["split"], de), out / f"wert-{lang}.png")
        save(visits(panels["pace"], de), out / f"limit-{lang}.png")
        save(story(panels, de, 0, standalone=True), out / f"story-{lang}.png")
        (out / f"zf-{lang}.srt").write_text(captions(de), encoding="utf-8")
        with tempfile.TemporaryDirectory(prefix="hf-reel-") as work:
            for frame in range(4):
                im = story(panels, de, frame)
                save(im, Path(work) / f"{frame}.png")
            video(Path(work), out / f"zf-{lang}.mp4")
        print(lang, "PNG + MP4 ready", flush=True)


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        raise SystemExit("art.py PREVIEW_DIR OUTPUT_DIR [de|en]")
    build(Path(sys.argv[1]), Path(sys.argv[2]), *sys.argv[3:])
