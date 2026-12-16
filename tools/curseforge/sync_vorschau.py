#!/usr/bin/env python3
"""Synchronises docs/curseforge/vorschau.html from docs/curseforge/description-draft.md.

Generates a dual local preview showing BOTH:
  1. Realistic CurseForge Page (header, sidebar, 836 px description body, with Dark/Light switch)
  2. Realistic WoWUp Modal Simulation (all inline style="..." attributes stripped,
     WoWUp's native block-img / bordered-table / #363636 modal CSS applied)

Also validates CurseForge + WoWUp sanitizer guardrails (only the 13 live-verified
CurseForge properties, no layout <table>, no HTML width/height on <img>, no &nbsp; hacks,
no em/en-dash clutter, no free-text color outside dark cards).

usage:
  python3 -I tools/curseforge/sync_vorschau.py          # write docs/curseforge/vorschau.html
  python3 -I tools/curseforge/sync_vorschau.py --check  # exit 0 if in sync, 1 if stale
"""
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

TEMPLATE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>HIVE Farm — CurseForge &amp; WoWUp Dual Preview</title>
<style>
  body { margin: 0; padding: 24px; background: #090a0d; color: #c8ced8; font-family: "Lato", system-ui, -apple-system, "Segoe UI", sans-serif; font-size: 16px; line-height: 1.45; }
  *, *::before, *::after { box-sizing: border-box; }
  .preview-wrap { max-width: 1180px; margin: 0 auto; display: flex; flex-direction: column; gap: 28px; }
  .view-bar { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 10px; flex-wrap: wrap; }
  .view-bar-left { display: flex; align-items: center; gap: 12px; flex-wrap: wrap; }
  .view-badge { font-size: 12px; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase; color: #aeb6c4; }
  .view-note { font-size: 12px; color: #7e8796; }
  .theme-switch { display: inline-flex; background: #151922; border: 1px solid #2b3240; border-radius: 6px; padding: 2px; gap: 2px; }
  .theme-switch button { border: 0; background: transparent; color: #9aa3b2; font: inherit; font-size: 12px; font-weight: 600; padding: 4px 10px; border-radius: 4px; cursor: pointer; }
  .theme-switch button.on { background: #2a3344; color: #eef1f6; }

  /* --- CurseForge Dark Shell --- */
  .cf-mock { background: #0d0d0d; color: #b8b8b8; border: 1px solid #262626; border-radius: 10px; padding: 24px; }
  .cf-head { display: flex; gap: 18px; align-items: flex-start; flex-wrap: wrap; }
  .cf-head img { width: 92px; height: 92px; border-radius: 8px; flex: none; }
  .cf-head-main { flex: 1 1 320px; min-width: 0; }
  .cf-title { color: #f2f2f2; font-size: 25px; line-height: 1.2; font-weight: 700; margin: 0 0 4px; }
  .cf-by { font-size: 14px; color: #8c8c8c; margin-bottom: 8px; }
  .cf-by b { color: #f16436; font-weight: 600; }
  .cf-summary { font-size: 14px; color: #bdbdbd; margin: 0 0 10px; max-width: 760px; }
  .cf-meta { display: flex; flex-wrap: wrap; gap: 6px 18px; font-size: 13px; color: #8c8c8c; }
  .cf-meta span b { color: #d9d9d9; font-weight: 600; }
  .cf-install { flex: none; align-self: center; background: #f16436; color: #fff; font-weight: 700; font-size: 14px; padding: 10px 24px; border-radius: 6px; }
  .cf-tabs { display: flex; gap: 26px; border-bottom: 1px solid #2a2a2a; margin: 20px 0 18px; font-size: 14px; overflow-x: auto; }
  .cf-tabs span { padding: 0 0 10px; color: #8c8c8c; white-space: nowrap; }
  .cf-tabs span.on { color: #f2f2f2; border-bottom: 2px solid #f16436; }
  .cf-body { display: flex; gap: 28px; flex-wrap: wrap; align-items: flex-start; }
  .project-description { flex: 1 1 560px; min-width: 0; max-width: 836px; color: #999999; font-size: 16px; line-height: 23.2px; overflow-wrap: break-word; }
  .project-description h2 { color: #e5e5e5; font-size: 22px; line-height: 31.9px; font-weight: 400; margin: 0 0 24px; }
  .project-description h3 { color: #e5e5e5; font-size: 16px; line-height: 23.2px; font-weight: 400; margin: 0 0 24px; }
  .project-description p { margin: 0 0 16px; }
  .project-description hr { margin: 0 0 12px; }
  .project-description img { max-width: 100%; height: auto; }
  .project-description strong { color: #f2f2f2; }
  .project-description a { color: #f16436; text-decoration: none; }
  .project-description code { color: #d0d0d0; background: #262626; font-size: 14px; font-weight: 700; padding: 2px 4px; border: 1px solid #4d4d4d; border-radius: 3px; }
  .cf-side { flex: 1 1 220px; max-width: 280px; font-size: 13px; }
  .cf-side h4 { color: #e5e5e5; font-size: 15px; font-weight: 600; margin: 0 0 10px; }
  .cf-side dl { display: grid; grid-template-columns: auto 1fr; gap: 6px 14px; margin: 0 0 18px; }
  .cf-side dt { color: #8c8c8c; }
  .cf-side dd { margin: 0; color: #d9d9d9; }
  .cf-cats { display: flex; flex-wrap: wrap; gap: 6px; }
  .cf-cats span { background: #262626; border: 1px solid #3a3a3a; color: #cfcfcf; border-radius: 4px; padding: 3px 9px; }

  /* --- CurseForge Light Mode --- */
  .cf-mock.light { background: #ffffff; color: #3d3d3d; border-color: #dcdcdc; }
  .cf-mock.light .cf-title { color: #1a1a1a; }
  .cf-mock.light .cf-by, .cf-mock.light .cf-meta, .cf-mock.light .cf-side dt { color: #666666; }
  .cf-mock.light .cf-summary { color: #3d3d3d; }
  .cf-mock.light .cf-meta span b, .cf-mock.light .cf-side dd, .cf-mock.light .cf-side h4 { color: #1f1f1f; }
  .cf-mock.light .cf-tabs { border-bottom-color: #e2e2e2; }
  .cf-mock.light .cf-tabs span { color: #666666; }
  .cf-mock.light .cf-tabs span.on { color: #1a1a1a; }
  .cf-mock.light .project-description { color: #333333; }
  .cf-mock.light .project-description h2, .cf-mock.light .project-description h3 { color: #1a1a1a; }
  .cf-mock.light .project-description strong { color: #111111; }
  .cf-mock.light .project-description a { color: #d94e1f; }
  .cf-mock.light .project-description code { color: #222222; background: #f0f0f0; border-color: #cccccc; }
  .cf-mock.light .cf-cats span { background: #f3f3f3; border-color: #d8d8d8; color: #333333; }

  /* --- WoWUp Stripped-Style Modal Simulation --- */
  .wowup-modal { max-width: 760px; margin: 0 auto; width: 100%; background: #363636; color: #e6e6e6; border: 1px solid #4a4a4a; border-radius: 6px; padding: 20px 24px 16px; box-shadow: 0 10px 28px rgba(0, 0, 0, 0.45); font-family: "Roboto", system-ui, -apple-system, sans-serif; }
  .wowup-head { display: flex; align-items: center; gap: 14px; margin-bottom: 14px; }
  .wowup-head img { width: 48px; height: 48px; border-radius: 4px; flex: none; }
  .wowup-title { font-size: 18px; font-weight: 500; color: #f5f5f5; margin: 0; }
  .wowup-sub { font-size: 12px; color: #b8b8b8; margin-top: 2px; }
  .wowup-tabs { display: flex; border-bottom: 1px solid #525252; margin-bottom: 16px; font-size: 13px; }
  .wowup-tabs span { flex: 1; text-align: center; padding: 8px 0; color: #b5b5b5; }
  .wowup-tabs span.on { color: #fff; border-bottom: 2px solid #7c6df0; font-weight: 500; }
  .wowup-desc { font-size: 14px; line-height: 1.55; color: #e0e0e0; overflow-wrap: break-word; }
  .wowup-desc img { display: block; max-width: 100%; height: auto; margin: 0 0 14px; }
  .wowup-desc h2 { font-size: 18px; font-weight: 600; color: #ffffff; margin: 18px 0 8px; }
  .wowup-desc h3 { font-size: 15px; font-weight: 600; color: #ffffff; margin: 14px 0 4px; }
  .wowup-desc p { margin: 0 0 10px; color: #dcdcdc; }
  .wowup-desc a { color: #9fa8ff; text-decoration: none; }
  .wowup-desc hr { border: 0; border-top: 1px solid #585858; margin: 16px 0 12px; }
  .wowup-desc code { font-family: ui-monospace, monospace; background: #262626; padding: 1px 5px; border-radius: 3px; font-size: 13px; }
  .wowup-desc table { border-collapse: collapse; margin: 10px 0; border: 1px solid #aaa; }
  .wowup-desc td, .wowup-desc th { border: 1px solid #aaa; padding: 8px 10px; }
  .wowup-foot { display: flex; justify-content: flex-end; gap: 10px; margin-top: 18px; padding-top: 12px; border-top: 1px solid #4b4b4b; }
  .wowup-btn { font-size: 13px; padding: 7px 14px; border-radius: 4px; border: 1px solid #666; color: #e5e5e5; background: transparent; }
  .wowup-btn.primary { background: #6b63d9; border-color: #6b63d9; color: #fff; font-weight: 500; }

  @media (max-width: 860px) { .cf-side { max-width: none; } }
  @media (max-width: 520px) { body { padding: 10px; } .cf-mock, .wowup-modal { padding: 14px; } }
</style>
</head>
<body>
<div class="preview-wrap">
  <section>
    <div class="view-bar">
      <div class="view-bar-left">
        <span class="view-badge">CurseForge Page Preview (Desktop 836 px)</span>
        <span class="view-note">Exact HTML from docs/curseforge/description-draft.md</span>
      </div>
      <div class="theme-switch" role="group" aria-label="CurseForge theme">
        <button type="button" id="cf-dark" class="on" onclick="setCfTheme(false)">Dark</button>
        <button type="button" id="cf-light" onclick="setCfTheme(true)">Light</button>
      </div>
    </div>
    <div class="cf-mock" id="cf-shell">
      <div class="cf-head">
        <img src="https://media.forgecdn.net/avatars/2285/897/639324318200178566.png" alt="HIVE Farm avatar">
        <div class="cf-head-main">
          <h1 class="cf-title">HIVE Farm – Gold per Hour, Loot &amp; Instance Lockout Tracker</h1>
          <div class="cf-by">By <b>flyleaf_</b></div>
          <p class="cf-summary">The dungeon farming HUD for WoW Forever: honest gold per hour (GPH), loot tracker, 5/h instance lockouts, run timer, 1-click reset and disenchant. Works with TSM, Auctionator, NaowhForever, Goldwright, auxForever or vendor prices alone.</p>
          <div class="cf-meta"><span>Updated <b>Dec 2026</b></span><span>Game Version <b>__GAME_VERSION__</b></span></div>
        </div>
        <div class="cf-install">Install</div>
      </div>

      <div class="cf-tabs"><span class="on">Description</span><span>Files</span><span>Images</span><span>Relations</span></div>

      <div class="cf-body">
        <main class="project-description">
<!-- GENERATED FROM docs/curseforge/description-draft.md BY tools/curseforge/sync_vorschau.py -->
__CF_BODY__
        </main>
        <aside class="cf-side">
          <h4>About Project</h4>
          <dl>
            <dt>Created</dt><dd>Dec 2026</dd>
            <dt>Project ID</dt><dd>__PROJECT_ID__</dd>
            <dt>License</dt><dd>MIT</dd>
          </dl>
          <h4>Categories</h4>
          <div class="cf-cats"><span>Auction &amp; Economy</span><span>Bags &amp; Inventory</span><span>Boss Encounters</span><span>Enchanting</span><span>Miscellaneous</span></div>
        </aside>
      </div>
    </div>
  </section>

  <section>
    <div class="view-bar">
      <div class="view-bar-left">
        <span class="view-badge">WoWUp Preview Simulation</span>
        <span class="view-note">Same HTML with all inline style="..." attributes stripped + WoWUp CSS</span>
      </div>
    </div>
    <div class="wowup-modal">
      <div class="wowup-head">
        <img src="https://media.forgecdn.net/avatars/2285/897/639324318200178566.png" alt="HIVE Farm avatar">
        <div>
          <div class="wowup-title">HIVE Farm – Gold per Hour, Loot &amp; Instance Lockout Tracker</div>
          <div class="wowup-sub">By flyleaf_ &middot; HIVE Farm __VERSION__ &middot; WoW Forever __GAME_VERSION__</div>
        </div>
      </div>
      <div class="wowup-tabs"><span class="on">Description</span><span>Changelog</span><span>Previews</span></div>
      <div class="wowup-desc">
__WOWUP_BODY__
      </div>
      <div class="wowup-foot">
        <span class="wowup-btn">View on Curse</span>
        <span class="wowup-btn primary">Install</span>
      </div>
    </div>
  </section>
</div>
<script>
function setCfTheme(light) {
  document.getElementById("cf-shell").classList.toggle("light", light);
  document.getElementById("cf-dark").classList.toggle("on", !light);
  document.getElementById("cf-light").classList.toggle("on", light);
}
</script>
</body>
</html>
"""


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


def render():
    with open(DRAFT, "r", encoding="utf-8") as fh:
        body = fh.read().strip()
    validate(body)
    wowup_body = strip_for_wowup(body)
    version, project_id, game_version = read_toc_meta()
    return (
        TEMPLATE.replace("__VERSION__", version)
        .replace("__PROJECT_ID__", project_id)
        .replace("__GAME_VERSION__", game_version)
        .replace("__CF_BODY__", body)
        .replace("__WOWUP_BODY__", wowup_body)
    )


def main():
    expected = render()
    if "--check" in sys.argv[1:]:
        if os.path.exists(OUT):
            with open(OUT, "r", encoding="utf-8") as fh:
                current = fh.read()
        else:
            current = ""
        if current != expected:
            print(
                "docs/curseforge/vorschau.html is out of sync with description-draft.md; "
                "run python3 -I tools/curseforge/sync_vorschau.py",
                file=sys.stderr,
            )
            return 1
        print("docs/curseforge/vorschau.html is in sync with description-draft.md")
        return 0
    with open(OUT, "w", encoding="utf-8") as fh:
        fh.write(expected)
    print("wrote %s (%d bytes)" % (os.path.relpath(OUT, ROOT), len(expected.encode("utf-8"))))
    return 0


if __name__ == "__main__":
    sys.exit(main())
