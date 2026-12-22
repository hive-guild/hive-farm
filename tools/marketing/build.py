#!/usr/bin/env python3
"""Assemble the offline press kit from reviewed text, preview renders and the listing."""
import csv
from hashlib import sha256
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import unquote
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DIST = ROOT / "dist"
DOCS = ROOT / "docs/reichweite"
CF = ROOT / "docs/curseforge"
NAME = "HIVE-Farm-Werbepaket"
CAMPAIGN = json.loads((CF / "project.json").read_text(encoding="utf-8"))
VERSION = CAMPAIGN["campaign"]
PROJECT = "https://www.curseforge.com/wow/addons/" + CAMPAIGN["slug"]
DAYS = ("Vorher", "24 h", "72 h", "7 Tage", "14 Tage", "30 Tage")


def read(path):
    return path.read_text(encoding="utf-8")


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text.strip() + "\n", encoding="utf-8")


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def require(value, message):
    if not value:
        raise ValueError(message)


class TextCopy(HTMLParser):
    """Preserve paragraph breaks and the actual links, skipping image-only paragraphs."""
    def __init__(self):
        super().__init__()
        self.lines = []
        self.line = ""
        self.href = None

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            self.href = dict(attrs)["href"]

    def handle_data(self, data):
        self.line += data

    def handle_endtag(self, tag):
        if tag == "a":
            if self.line.strip():
                self.line += " (" + self.href + ")"
            self.href = None
        if tag == "p":
            if self.line.strip():
                self.lines.append(self.line.strip())
            self.line = ""


def listing(root):
    series = VERSION.rsplit(".", 1)[0]
    name = "HIVEFarm-CurseForge-" + series
    base = root / "curseforge"
    with ZipFile(DIST / (name + ".zip")) as z:
        require(not z.testzip(), "Corrupt CurseForge kit")
        for entry in z.namelist():
            path = Path(entry).relative_to(name)
            require(".." not in path.parts and not path.is_absolute(), "Unexpected ZIP entry")
            target = base / path
            target.parent.mkdir(parents=True, exist_ok=True)
            data = z.read(entry)
            if (CF / path).is_file():
                require((CF / path).read_bytes() == data, "Rebuild CurseForge draft for " + entry)
            target.write_bytes(data)
    portal = subprocess.check_output(["node", str(HERE / "portal.mjs")], text=True, cwd=ROOT)
    write(base / "Portal-HTML.txt", portal)
    parser = TextCopy()
    parser.feed(portal)
    parser.close()
    write(base / "Portal-Text.txt", "\n\n".join(parser.lines))
    return read(base / "Forever-Verzeichnis.md").strip().split("\n\n", 1)


def media_files(source, root):
    files = {}
    out = root / "medien"
    out.mkdir()
    for item in json.loads(read(DOCS / "medien.json")):
        for language in (["alle"] if item.get("single") else ["de", "en"]):
            key = item["key"] if language == "alle" else item["key"] + "-" + language
            name = key + "." + item["format"]
            original = source / name
            if item["format"] == "png":
                with Image.open(original) as im:
                    im.verify()
                with Image.open(original) as im:
                    width, height = im.size
                    require(im.format == "PNG" and not im.getexif() and not im.text, name)
                if item.get("single"):
                    require((width, height) == (1280, 640) and original.stat().st_size < 1_000_000, name)
            else:
                stream, = json.loads(subprocess.check_output([
                    "ffprobe", "-v", "error", "-show_streams", "-of", "json", str(original)
                ]))["streams"]
                width, height = stream["width"], stream["height"]
                require((width, height, stream["codec_name"], stream["pix_fmt"]) == (1080, 1920, "h264", "yuv420p")
                        and stream["nb_frames"] == "384" and float(stream["duration"]) == 16, name)
                subtitles = original.with_suffix(".srt")
                require(read(subtitles).count(" --> ") == 4 and "00:00:16,000" in read(subtitles), name)
                shutil.copyfile(subtitles, out / subtitles.name)
            require(name not in files, name)
            shutil.copyfile(original, out / name)
            files[name] = dict(item, file=name, lang=language, width=width, height=height)
    require(set(p.name for p in source.glob("*.png")) == {k for k in files if k.endswith(".png")}, "PNG inventory")
    write(out / "Bildtexte.txt", "\n\n".join(f"{n}\nDE  {v['de']}\nEN  {v['en']}" for n, v in files.items()))
    return files


def prepare_copy(root, directory, media):
    posts = json.loads(read(DOCS / "ziele.json"))
    community = json.loads(read(CF / "launch.json"))
    for number, post in enumerate(posts, 1):
        key = post.get("source")
        if key == "directory":
            post["title"], post["text"] = directory
            require(3 <= len(post["title"]) <= 140 and len(post["text"]) <= 8000, "Directory length")
        elif key == "listing":
            post.update(title=CAMPAIGN["title"], text=CAMPAIGN["summary"])
        elif key in community:
            post.update(title=community[key]["title"], text=community[key]["text"] + "\n\n" + PROJECT)
        if post.get("asset"):
            require("assets" not in post, "Duplicate media fields in " + post["id"])
            post["assets"] = [post["asset"]]
        for asset in post.get("assets", []):
            require(asset in media, "Missing asset " + asset)
        require(re.fullmatch(r"[a-z0-9-]+", post["id"]), "Invalid post ID")
        if "report" in post:
            continue
        block = (post["title"] + "\n\n" if "title" in post else "") + post["text"]
        versions = re.findall(r"\b1\.\d+\.\d+\b", block)
        require(not set(versions) - {VERSION, "1.60.1"} and not re.search(r"\d-rc\.\d", block),
                "Outdated version in " + post["id"])
        post["file"] = f"texte/{number:02d}-{post['id']}.txt"
        write(root / post["file"], block)
    return posts


def spreadsheet(path, rows):
    with path.open("w", newline="", encoding="utf-8-sig") as file:
        csv.writer(file, delimiter=";").writerows(rows)


def worksheets(root, posts):
    spreadsheet(root / "Ziele.csv", [
        ("Ziel", "Sprache", "Zeitpunkt", "Bereich", "Adresse", "Bedingung", "Motiv", "Text", "Erledigt am", "Beleg"),
        *((p["name"], p["lang"], p["when"], p["place"], p.get("url", ""), p["guide"], ", ".join(p.get("assets", [])),
           p.get("file", "Nach der Messung in index.html"), "", "") for p in posts)
    ])
    queries = {
        "CurseForge": ["HIVE Farm", "hivefarm", "gold per hour", "GPH", "loot tracker", "instance lockout",
                       "gold farming", "dungeon timer", "farm tracker", "gold tracker", "disenchant", "clams",
                       "ZF", "Zul'Farrak", "Sul'thraze", "Zul’Farrak", "Sul’thraze", "zul farrak"],
        "WowUp Hub": ["HIVE Farm", "hivefarm"], "Google": ["HIVE Farm WoW Forever", "WoW Forever Gold pro Stunde Addon"],
        "WoW Forever Addons": ["HIVE Farm"], "WarcraftMaps": ["HIVE Farm"]
    }
    spreadsheet(root / "Suchen.csv", [
        ("Zeitpunkt", "Quelle", "Suchbegriff", "Datum und Uhrzeit", "Filter", "Platz 1–20, außerhalb, kein Treffer oder unbekannt",
         "Download geprüft", "Beleg", "Notiz"),
        *((day, service, q, "", "Forever" if service in ("CurseForge", "WowUp Hub") else "", "", "", "", "")
          for day in DAYS for service, terms in queries.items() for q in terms)
    ])
    spreadsheet(root / "Reichweite.csv", [
        ("Zeitpunkt", "Datum", "Änderung", "Quelle", "URL", "Vergleichbare Tage", "Projektdownloads im Zeitraum",
         "Davon Aktualisierungen falls bekannt", "Projektdownloads pro Tag", "Vollständige Tage seit Release",
         "Aufrufe", "Klicks falls gemessen", "Bestätigte Installationen", "Fragen ohne Namen", "Feiertag oder Update"),
        *((day, *[""] * 14) for day in DAYS)
    ])
    spreadsheet(root / "Stundentest.csv", [
        ("Datum", "Klasse", "Route", "Dauer in Minuten", "Volle Runs", "Wartezeit am Limit in MM:SS",
         "Münzen in Gold", "Verkauf neuer Beute in Gold", "Reparatur bezahlt in Gold", "Verbrauch bezahlt in Gold",
         "Restbeute geschätzt in Gold", "HUD Gold pro Stunde", "Notizen und Einstellungen"),
        ("", "", "", 60, *[""] * 9)
    ])


def reddit_bundle(root, post, media):
    """Keep the text and the ordered, original PNGs together in each language."""
    target = root.parent / "HIVE-Farm-Reddit"
    notes, heading, german = read(DOCS / "Reddit.md").partition("## Deutsche Fassung")
    match = re.fullmatch(r"[^\n]*\n\n\*\*([^\n]+)\*\*\n\n(.+)", german, re.S)
    require(match, "Missing German Reddit title or body in Reddit.md")
    title, body = match.groups()
    write(target / "DE/Post.txt", title + "\n\n" + body)
    write(target / "EN/Post.txt", read(root / post["file"]))
    links = ["[Hauptbeitrag mit beiden Bilderserien herunterladen](HIVE-Farm-Reddit.zip)"]
    for lang, label in (("en", "Englisch"), ("de", "Deutsch")):
        folder = target / lang.upper()
        captions, images = [], []
        for i, original in enumerate(post["assets"], 1):
            name = media[original]["key"] + "-" + lang + ".png"
            dest = folder / f"{i:02d}-{name}"
            shutil.copyfile(root / "medien" / name, dest)
            captions.append(dest.name + "\n" + media[name][lang])
            images.append(f"[{i}. {media[name]['name']}](medien/{name})")
        links.append(f"**{label}** · " + " · ".join(images))
        write(folder / ("Alt-text.txt" if lang == "en" else "Bildtexte.txt"), "\n\n".join(captions))
    write(target / "Hinweise.md", notes)
    pack(target, root / (target.name + ".zip"))
    title, instructions = notes.strip().split("\n\n", 1)
    return [title, *links, instructions, heading + german.rstrip()]


def docs(root, posts, media):
    for name in ("Produktcheck.md", "Antworten.md", "stand.json", "medien.json", "ziele.json"):
        shutil.copyfile(DOCS / name, root / name)
    # The guide is called Leitfaden.md inside the kit.
    analysis = read(DOCS / "Marktanalyse.md").replace("](README.md", "](Leitfaden.md")
    write(root / "Marktanalyse.md", analysis)
    reddit = reddit_bundle(root, next(p for p in posts if p["id"] == "reddit-addon"), media)
    for post in posts:
        if post["group"] == "Reddit" and "text" in post:
            reddit.append(f"## {post['name']}\n\n**{post['title']}**\n\n{post['text']}")
    write(root / "Reddit.md", "\n\n".join(reddit))
    guide = read(DOCS / "README.md").split("Zum Neubau den")[0]
    guide = guide.replace("../curseforge/vorschau.html", "curseforge/vorschau.html").replace(
        "../curseforge/LISTING.md", "curseforge/Bilderplan.md")
    write(root / "Leitfaden.md", guide)
    for file in ("Inter-Regular.ttf", "Inter-SemiBold.ttf", "OFL.txt"):
        shutil.copyfile(ROOT / "HIVEFarm/Media/Fonts" / file, root / file)
    shutil.copyfile(ROOT / "LICENSE", root / "Lizenz.txt")
    write(root / "Zuerst lesen.txt", f"""HIVE Farm · WoW Forever 1.60.1

Entpacke den ganzen Ordner. Öffne index.html im Browser. Die Mappe funktioniert offline.
Die Zielseiten öffnen sich erst nach einem Klick. Hier wird nichts verschickt.
Wenn der Browser die Zwischenablage sperrt, markiert die Mappe den Text zum Kopieren.

Beginne mit WoW Forever Addons und prüfe auf eine vorhandene Meldung.
Unter texte/ liegt jeder fertige Text auch einzeln. In Reddit.md findest du die drei
englischen Posts, eine deutsche Fassung und Tipps zu den Subreddits. HIVE-Farm-Reddit.zip
enthält den Hauptbeitrag mit fünf Bildern und Bildtexten auf Deutsch und Englisch.
Für die Messberichte brauchst du eine echte Stunde in Zul’Farrak. Trage die Zahlen
unter „Stundentest“ ein und sichere den Bericht als Text, bevor du den Tab schließt.
Es gibt keine automatische Speicherung.
Im 30-Tage-Plan kannst du die Projektdownloads pro Tag vergleichen. Halte die Zahlen
in Reichweite.csv fest.

Die öffentlichen Texte beziehen sich auf {VERSION}. Vor der nächsten Version den sichtbaren
Download und alle Versionsangaben prüfen. Spieltests stehen in Produktcheck.md.
Die Bilder und Videos zeigen das Addon mit Beispieldaten. Sie belegen keine Goldrate.
Die WoW-Bilder gehören Blizzard. HIVE-Marke und Inter unterliegen eigenen Bedingungen.
Siehe Lizenz.txt und OFL.txt. Dieses Paket ist kein installierbares Addon.

Projekt  {PROJECT}
""")


def validate_links(root, posts):
    for post in posts:
        for link in [*post.get("links", {}).values(), post.get("file"), post.get("url")]:
            if link and not link.startswith("https://"):
                require((root / link).is_file() and (root / link).resolve().is_relative_to(root.resolve()), link)
    for page in [root / "index.html", root / "curseforge/vorschau.html"]:
        for attr, link in re.findall(r'\b(href|src)="([^"]+)"', read(page)):
            if link.startswith("#") or (attr == "href" and link.startswith("https://")):
                continue
            require((page.parent / unquote(link)).is_file(), link)
    for page in root.rglob("*.md"):
        for link in re.findall(r"\]\(([^)]+)\)", read(page)):
            if not link.startswith(("https://", "#")):
                require((page.parent / link.split("#")[0]).is_file(), "Broken link in " + page.name + " " + link)
    for path in root.rglob("*"):
        if path.suffix in {".md", ".html", ".txt", ".json", ".csv", ".srt"}:
            require(not re.search(r"(/home/|/tmp/|file:///|localhost:|__BUNDLE_|__SCRIPT_)", read(path)), path.name)


def pack(root, dest):
    files = sorted(f for f in root.rglob("*") if f.is_file())
    manifest = root / "SHA256SUMS"
    write(manifest, "\n".join(f"{digest(p)}  {p.relative_to(root)}" for p in files))
    files.append(manifest)
    with ZipFile(dest, "w", compression=ZIP_DEFLATED) as z:
        for p in files:
            meta = ZipInfo(f"{root.name}/{p.relative_to(root)}", date_time=(2026, 12, 20, 0, 0, 0))
            meta.external_attr = 0o100644 << 16
            z.writestr(meta, p.read_bytes(), compress_type=ZIP_DEFLATED)
    with ZipFile(dest) as z:
        require(not z.testzip() and len(z.namelist()) == len(files), dest.name)
        for p in files:
            require(z.read(f"{root.name}/{p.relative_to(root)}") == p.read_bytes(), p.name)
    print(f"{dest.name} · {len(files)} Dateien · {dest.stat().st_size:,} Bytes · SHA-256 {digest(dest)}")


def main(source):
    DIST.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DIST) as stage:
        root = Path(stage) / NAME
        directory = listing(root)
        media = media_files(source, root)
        posts = prepare_copy(root, directory, media)
        docs(root, posts, media)
        worksheets(root, posts)
        answers = re.findall(r"^## (.+)\n\n\*\*DE\*\* (.+)\n\n\*\*EN\*\* (.+)$", read(root / "Antworten.md"), re.M)
        require(len(answers) == 8, "Missing reply")
        data = json.dumps({"posts": posts, "media": list(media.values()), "answers": answers},
                          ensure_ascii=False).replace("<", "\\u003c")
        parts = {"DATA":data, "CSS":read(HERE / "kit.css"), "HOUR":read(HERE / "hour.js"), "REACH":read(HERE / "reach.js"),
                 "JS":read(HERE / "kit.js"), "VERSION":VERSION}
        page = re.sub(r"__BUNDLE_([A-Z]+)__", lambda m: parts[m[1]], read(HERE / "kit.html"))
        write(root / "index.html", page)
        validate_links(root, posts)
        archive = Path(stage) / (NAME + ".zip")
        pack(root, archive)
        # Keep user notes and filled-in CSV sheets on repeat builds.
        target = DIST / NAME
        if target.exists():
            hashes = target / "SHA256SUMS"
            previous = {line[66:]: line[:64] for line in read(hashes).splitlines()} if hashes.is_file() else {}
            for file in target.rglob("*"):
                if not file.is_file() or file == hashes:
                    continue
                require(previous.get(str(file.relative_to(target))) == digest(file),
                        "Lokale Änderungen erhalten. Vor einem Neubau sichern: " + str(file))
            target.rename(Path(stage) / "previous")
        root.rename(target)
        archive.replace(DIST / archive.name)
        print(f"{len(posts)} Ziele · {len(media)} Motive und Clips · {target / 'index.html'}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("build.py MEDIA_DIR")
    main(Path(sys.argv[1]))
