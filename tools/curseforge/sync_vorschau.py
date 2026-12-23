#!/usr/bin/env python3
"""Build the offline CurseForge, WoWUp, search and launch preview.
Run with --check to validate the listing and fail if the HTML is out of sync.
"""
from html import escape
from pathlib import Path
import json
from html.parser import HTMLParser
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DRAFT = os.path.join(ROOT, "docs", "curseforge", "description-draft.md")
OUT = os.path.join(ROOT, "docs", "curseforge", "vorschau.html")
TOC = os.path.join(ROOT, "HIVEFarm", "HIVEFarm.toc")

# Live-verified via CurseForge author portal PUT/GET sanitizer checks on 2026-12-09.
# CurseForge strips padding, margin*, max-width, min-width, height, and border-top.
ALLOWED_STYLE_PROPS = {
    "background-color",
    "border",
    "border-radius",
    "color",
    "display",
    "flex",
    "flex-wrap",
    "font-size",
    "font-weight",
    "gap",
    "line-height",
    "text-align",
    "width",
}

VOID_TAGS = {
    "area", "base", "br", "col", "embed", "hr", "img", "input",
    "link", "meta", "param", "source", "track", "wbr",
}

DOCS = Path(DRAFT).parent


class _PublishedContent(HTMLParser):
    """Compare visible words and destinations after CurseForge rewrites the markup."""

    def __init__(self):
        super().__init__()
        self.parts = []
        self.words = []

    def flush_words(self):
        text = " ".join(" ".join(self.words).split())
        if text:
            self.parts.append(["text", text])
        self.words.clear()

    def handle_data(self, data):
        self.words.append(data)

    def handle_starttag(self, tag, attrs):
        if tag in ("a", "img"):
            self.flush_words()
            key = "href" if tag == "a" else "src"
            values = [value for name, value in attrs if name == key]
            self.parts.append([tag, values[0] if len(values) == 1 else None])

    def handle_endtag(self, tag):
        if tag == "a":
            self.flush_words()
            self.parts.append(["/a", ""])

    def close(self):
        super().close()
        self.flush_words()


class _SanitizerValidator(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=False)
        self._bg_stack = []
        self.errors = []

    def _parse_style(self, style_text):
        decls = []
        for raw in style_text.split(";"):
            raw = raw.strip()
            if not raw:
                continue
            if ":" not in raw:
                self.errors.append(f"Malformed CSS declaration '{raw}' in style attribute.")
                continue
            prop, val = raw.split(":", 1)
            decls.append((prop.strip().lower(), val.strip()))
        return decls

    def _check_tag(self, tag, attrs, is_self_closing):
        tag_l = tag.lower()
        attr_map = {k.lower(): (v or "") for k, v in attrs}

        if tag_l == "table":
            self.errors.append(
                "docs/curseforge/description-draft.md uses <table>, which breaks into ragged "
                "bordered boxes in WoWUp. Use <p>/<div> cards with inner border padding instead."
            )

        if tag_l == "img" and ("width" in attr_map or "height" in attr_map):
            self.errors.append(
                "<img> tag carries HTML width/height attributes, which can distort scaling "
                "in WoWUp once inline styles are stripped."
            )

        decls = self._parse_style(attr_map["style"]) if "style" in attr_map else []
        has_bg = any(prop == "background-color" for prop, _ in decls)
        in_dark_surface = has_bg or any(self._bg_stack)

        for prop, val in decls:
            if prop not in ALLOWED_STYLE_PROPS:
                self.errors.append(
                    f"CSS property '{prop}' is stripped by CurseForge's live sanitizer; allowed: "
                    f"{sorted(ALLOWED_STYLE_PROPS)}"
                )
            elif prop == "color" and not in_dark_surface:
                self.errors.append(
                    f"<{tag_l}> sets inline 'color:{val}' outside a container with background-color, "
                    "which breaks readability in CurseForge Light Mode."
                )

        if not is_self_closing and tag_l not in VOID_TAGS:
            self._bg_stack.append(has_bg)

    def handle_starttag(self, tag, attrs):
        self._check_tag(tag, attrs, is_self_closing=False)

    def handle_startendtag(self, tag, attrs):
        self._check_tag(tag, attrs, is_self_closing=True)

    def handle_endtag(self, tag):
        if tag.lower() not in VOID_TAGS and self._bg_stack:
            self._bg_stack.pop()


def validate(body):
    if '\\"' in body:
        raise SystemExit(
            'docs/curseforge/description-draft.md contains backslash-escaped quotes (\\"); '
            "fix them before syncing/publishing."
        )
    if "&nbsp;" in body.lower() or "\u00a0" in body:
        raise SystemExit(
            "docs/curseforge/description-draft.md contains &nbsp; or U+00A0 spacer/badge hacks, "
            "which turn into blank lines or weird text in WoWUp."
        )
    if re.search(r"[—–]|&(mdash|ndash);", body, re.IGNORECASE):
        raise SystemExit(
            "docs/curseforge/description-draft.md contains em/en-dash noise (—/–); "
            "rephrase naturally without dash clutter."
        )
    parser = _SanitizerValidator()
    parser.feed(body)
    parser.close()
    if parser.errors:
        raise SystemExit("\n".join(parser.errors))


def strip_for_wowup(body):
    return re.sub(r"""\s+style\s*=\s*(?:"[^"]*"|'[^']*')""", "", body, flags=re.IGNORECASE)


def read_toc_meta():
    fields = {}
    with open(TOC, "r", encoding="utf-8") as fh:
        for line in fh:
            m = re.match(r"^##\s*([^:]+):\s*(.+?)\s*$", line)
            if m:
                fields[m.group(1).strip()] = m.group(2).strip()
    version = fields.get("Version")
    if not version:
        raise SystemExit(f"Could not find '## Version:' in {TOC}")
    project_id = fields.get("X-Curse-Project-ID")
    if not project_id or not project_id.isdigit():
        raise SystemExit(f"Could not find numeric '## X-Curse-Project-ID:' in {TOC}")
    raw_iface = fields.get("Interface")
    if not raw_iface or not raw_iface.isdigit():
        raise SystemExit(f"Could not find numeric '## Interface:' in {TOC}")
    iface = int(raw_iface)
    game_version = f"{iface // 10000}.{iface // 100 % 100}.{iface % 100}"
    return version, project_id, game_version


def load_json(name):
    return json.loads((DOCS / name).read_text(encoding="utf-8"))


def release_notes(version):
    log = (Path(ROOT) / "CHANGELOG.md").read_text(encoding="utf-8")
    heading = "## " + version + "\n"
    if not log.startswith("# Changelog") or log.count("\n" + heading) != 1:
        raise SystemExit(f"Missing or ambiguous release notes for {version}")
    return log.split("\n" + heading, 1)[1].split("\n## ", 1)[0].strip()


def paragraphs(markdown):
    """Render the lists, paragraphs, bold and code used in release notes."""
    def inline(text):
        text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", escape(text))
        return re.sub(r"\x60(.+?)\x60", r"<code>\1</code>", text)
    blocks = []
    for block in markdown.strip().split("\n\n"):
        if block.startswith("- "):
            lines = "".join("<li>" + inline(line[2:]) + "</li>" for line in block.splitlines())
            blocks.append("<ul>" + lines + "</ul>")
        else:
            blocks.append("<p>" + inline(block) + "</p>")
    return "\n".join(blocks)


def image_path(filename):
    if not re.fullmatch(r"[a-z0-9-]+\.png", filename) or not (DOCS / "art" / filename).is_file():
        raise SystemExit(f"Invalid or missing artwork: {filename}")
    return "art/" + filename


def sync_hub(check):
    """WowUp reads actual image files from .previews at the release tag."""
    dest = Path(ROOT) / ".previews"
    sources = [DOCS / image_path(item["file"]) for item in load_json("gallery.json")[:4]]
    targets = {dest / f"{i:02d}-{source.name}": source for i, source in enumerate(sources, 1)}
    if dest.is_symlink() or any(target.is_symlink() for target in targets):
        raise SystemExit("Check symbolic links in .previews before syncing WowUp images.")
    stale = sorted(set(dest.glob("*.png")) - targets.keys())
    for path in stale:
        # Never delete unknown artwork or edited copies. A managed slot is
        # disposable only if an identical source image remains in docs.
        slot = re.fullmatch(r"0[1-4]-([a-z0-9-]+\.png)", path.name)
        original = DOCS / "art" / slot[1] if slot else None
        if (check or original is None or path.is_symlink() or not path.is_file()
                or not original.is_file() or path.read_bytes() != original.read_bytes()):
            raise SystemExit(f"Unexpected WowUp image: {path.name}. Check .previews before syncing.")
    if not check:
        dest.mkdir(exist_ok=True)
    for target, source in targets.items():
        if target.is_file() and target.read_bytes() == source.read_bytes():
            continue
        if check:
            raise SystemExit(f"WowUp image out of sync: {target.name}. Run sync_vorschau.py")
        target.write_bytes(source.read_bytes())
    if not check:
        for path in stale:
            path.unlink()


def render():
    body = Path(DRAFT).read_text(encoding="utf-8").strip()
    validate(body)
    _, project_id, game_version = read_toc_meta()
    project, gallery, posts = map(load_json, ("project.json", "gallery.json", "launch.json"))
    previous = project["previous"]
    # This is the campaign preview. A later patch needs only its own release notes.
    target = project["campaign"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", target):
        raise SystemExit("Check the campaign version.")
    if len(project["title"]) > 128 or not 1 <= len(project["summary"]) <= 256:
        raise SystemExit("Check project title and summary lengths.")
    if not 1 <= len(project["categories"]) <= 5 or len(set(project["categories"])) != len(project["categories"]):
        raise SystemExit("Check category count and duplicates.")
    if (not gallery or not gallery[0]["featured"] or sum(g["featured"] for g in gallery) != 1
            or len({g["file"] for g in gallery}) != len(gallery)):
        raise SystemExit("The first image must be the only featured image. Do not repeat files.")
    if not re.fullmatch(r"[a-z0-9-]+", project["slug"]):
        raise SystemExit("Invalid slug")
    url = "https://www.curseforge.com/wow/addons/" + project["slug"]
    if url + "/gallery" not in body:
        raise SystemExit("Check the gallery link in the description.")
    sources = re.findall(r'<img\b[^>]*\bsrc="([^"]+)"', body)
    paths = [image_path(g["file"]) for g in gallery]
    if not sources or len(set(sources)) != len(sources) or not set(sources) <= {*paths[1:], image_path(project["banner"]["file"])}:
        raise SystemExit("Use local gallery pictures only. CurseForge shows the featured image above the description.")
    if len(re.sub(r"<[^>]*>", "", body.split("<img", 1)[0]).split()) < 25:
        raise SystemExit("Leave room for the introduction between the gallery and the first inline picture.")
    thumbs = []
    for g in gallery:
        if not 1 <= len(g["title"]) <= 128 or not 1 <= len(g["description"]) <= 255:
            raise SystemExit("Check gallery labels for " + g["file"])
        thumbs.append('<button><img src="{}" alt="{}" data-detail="{}"></button>'.format(
            image_path(g["file"]), escape(g["title"]), escape(g["description"])))
    notes = release_notes(target)
    english, german = notes.removeprefix("### English\n").split("### Deutsch\n")
    changes, messages, wowlog = [], [], []
    for lang, name, section in (("en", "English", english), ("de", "Deutsch", german)):
        html = paragraphs(section)
        changes.append(f'<div id="lang-{lang}" lang="{lang}"' + (" hidden" if lang == "de" else "") + f">{html}</div>")
        wowlog.append(f'<h3>{name}</h3><div lang="{lang}">{html}</div>')
        post = posts[lang]
        messages.append(f'<div id="post-{lang}" lang="{lang}"' + (" hidden" if lang == "en" else "") +
                        f'><h2>{escape(post["title"])}</h2>{paragraphs(post["text"])}'
                        f'<a href="{url}" target="_blank" rel="noopener">{url}</a>'
                        f'<img src="{image_path(post["image"])}" alt="{escape(post["alt"])}"></div>')

    def result(summary):
        return ('<div class="result" lang="en"><img alt="" src="' + image_path("avatar.png") +
                '"><div><h2>' + escape(project["title"]) + '</h2><div class="by">By <b>' +
                escape(project["author"]) + '</b></div><p>' + escape(summary) +
                '</p><span class="version">' + escape(game_version) + ' · ' +
                escape(project["categories"][0]) + '</span></div></div>')

    values = {
        "VERSION": escape(target), "PROJECT_ID": project_id, "GAME_VERSION": game_version,
        "SOURCE": escape(project["source"]), "TITLE": escape(project["title"]),
        "AUTHOR": escape(project["author"]), "SUMMARY": escape(project["summary"]),
        "COUNT": str(len(gallery)), "THUMBS": "\n".join(thumbs), "CHANGES": "\n".join(changes),
        "COVER": paths[0], "COVER_ALT": escape(gallery[0]["title"] + ". " + gallery[0]["description"]),
        "CATEGORIES": "".join("<span>" + escape(c) + "</span>" for c in project["categories"]),
        "CF_BODY": body, "WOWUP_BODY": strip_for_wowup(body), "WOWLOG": "\n".join(wowlog),
        "NEW_RESULT": result(project["summary"]), "OLD_RESULT": result(previous["summary"]),
        "PREVIOUS": escape(previous["version"]), "LENGTH": str(len(project["summary"])),
        "OLD_LENGTH": str(len(previous["summary"])), "POSTS": "\n".join(messages),
    }
    template = Path(__file__).with_name("preview.html").read_text(encoding="utf-8")
    return re.sub(r"__([A-Z_]+)__", lambda m: values[m[1]], template)


def main():
    if sys.argv[1:] == ["--fingerprint"]:
        parser = _PublishedContent()
        parser.feed(sys.stdin.read())
        parser.close()
        print(json.dumps(parser.parts))
        return 0
    expected = render()
    sync_hub("--check" in sys.argv[1:])
    if "--check" in sys.argv[1:]:
        if os.path.exists(OUT):
            with open(OUT, "r", encoding="utf-8") as fh:
                current = fh.read()
        else:
            current = ""
        if current != expected:
            print(
                "docs/curseforge/vorschau.html is out of sync with the release sources; "
                "run python3 -I tools/curseforge/sync_vorschau.py",
                file=sys.stderr,
            )
            return 1
        print("docs/curseforge/vorschau.html is in sync with the release sources")
        return 0
    with open(OUT, "w", encoding="utf-8") as fh:
        fh.write(expected)
    print("wrote %s (%d bytes)" % (os.path.relpath(OUT, ROOT), len(expected.encode("utf-8"))))
    return 0


if __name__ == "__main__":
    sys.exit(main())
