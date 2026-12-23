#!/usr/bin/env python3
"""Build a self-contained, local bundle of the listing copy and artwork."""
from pathlib import Path
import re
import sys
import zipfile

from PIL import Image

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import sync_vorschau as preview  # noqa: E402


def main():
    directory = preview.DOCS
    project = preview.load_json("project.json")
    target = project["campaign"]
    preview.sync_hub(True)
    if re.fullmatch(r"\d+\.\d+\.\d+", target) is None:
        raise SystemExit("Check the draft version.")
    series = target.rsplit(".", 1)[0]
    gallery, posts = preview.load_json("gallery.json"), preview.load_json("launch.json")
    document = preview.render()
    if document != Path(preview.OUT).read_text(encoding="utf-8"):
        raise SystemExit("Run sync_vorschau.py first.")
    files = {f: (directory / f).read_bytes() for f in (
        "vorschau.html", "description-draft.md", "gallery.json", "project.json", "launch.json"
    )}
    banner = project["banner"]["file"]
    images = {"avatar.png", banner, *(item["file"] for item in gallery), *(item["image"] for item in posts.values())}
    for name in sorted(images):
        path = preview.image_path(name)
        with Image.open(directory / path) as picture:
            picture.verify()
        with Image.open(directory / path) as picture:
            if picture.format != "PNG" or picture.getexif() or picture.text:
                raise SystemExit("Check artwork and embedded metadata: " + name)
            if name not in ("avatar.png", banner) and (picture.width < 1200 or picture.height < 630):
                raise SystemExit("Check image dimensions: " + name)
        files[path] = (directory / path).read_bytes()
    for source in re.findall(r'<img\b[^>]*\bsrc="([^"]+)"', document):
        if source not in files:
            raise SystemExit("Preview image missing from draft: " + source)
    url = "https://www.curseforge.com/wow/addons/" + project["slug"]
    for lang, post in posts.items():
        message = f'**{post["title"]}**\n\n{post["text"]}\n\n{url}\n'
        files[f"Ankündigung-{lang}.md"] = message.encode()
    files[f"Changelog-{target}.md"] = (preview.release_notes(target) + "\n").encode()
    listing = (directory / "LISTING.md").read_text(encoding="utf-8")
    categories = project["categories"]
    if not all(item in listing for item in (project["summary"], project["title"], *categories)):
        raise SystemExit("Update the project fields in LISTING.md.")
    gallery_guide = listing[listing.index("## Galerie in dieser Reihenfolge"):listing.index("Für die Auswahl der Routen")]
    if re.findall(r"\]\(art/([^)]+)\)", gallery_guide) != [entry["file"] for entry in gallery]:
        raise SystemExit("Check the picture order in LISTING.md.")
    files["Bilderplan.md"] = (gallery_guide.rstrip() + "\n").encode()
    launch = listing[listing.index("## Aufmerksamkeit"):listing.index("## Lokal bauen")]
    submission = re.findall(r"^> ?(.*)$", launch, re.M)
    if not submission or url not in submission:
        raise SystemExit("Missing directory submission.")
    files["Forever-Verzeichnis.md"] = ("\n".join(submission) + "\n").encode()
    files["Veröffentlichungsplan.md"] = launch.encode()
    files["Projektfelder.txt"] = f"""{url}

Titel
{project['title']}

Kurztext
{project['summary']}

Hauptkategorie
{categories[0]}

Weitere Kategorien
{', '.join(categories[1:])}

Karussell aktivieren und {gallery[0]['file']} an die erste Stelle setzen.
Weitere Bilder und ihre Beschriftungen stehen in gallery.json.

Quellcode
{project['source']}

Themen für GitHub
{', '.join(project['topics'])}
""".encode()
    files["LIESMICH.txt"] = f"""HIVE Farm {series} · Lokaler Entwurf für CurseForge

Entpacke den ganzen Ordner und öffne vorschau.html. Die Bilder liegen in art/.
Die Vorschau enthält Beispieldaten. Installieren ist hier deaktiviert.
Dieses Archiv ist für die Seitenvorschau bestimmt. Es enthält kein Addon.

Erst nach dem Spieltest und der Freigabe veröffentlichen.
Projektfelder.txt enthält die Texte fürs Autorenportal. Die Reihenfolge in
gallery.json beginnt mit dem Titelbild. Die öffentlichen Adressen der Bilder im
Text kommen nach der Prüfung in die ausgehende Beschreibung. Die lokale Vorschau behält ihren Bildpfad.

Für die Community liegen {posts['de']['image']} und {posts['en']['image']} bei.
Vor einer freigegebenen Ankündigung die sichtbare Version {target} prüfen.
Für den Beitrag im Forever-Verzeichnis vorher nach einem bestehenden Eintrag suchen.

Projekt {url}
""".encode()
    out = Path(preview.ROOT) / "dist"
    out.mkdir(exist_ok=True)
    name = f"HIVEFarm-CurseForge-{series}"
    archive = out / (name + ".zip")
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for path, data in sorted(files.items()):
            z.writestr(f"{name}/{path}", data)
    with zipfile.ZipFile(archive) as z:
        if z.testzip() or len(z.namelist()) != len(files) or any(
            z.read(f"{name}/{path}") != data for path, data in files.items()
        ):
            raise SystemExit("Draft verification failed.")
    print(f"{archive.name}: {len(files)} files including {len(images)} images verified.")


if __name__ == "__main__":
    main()
