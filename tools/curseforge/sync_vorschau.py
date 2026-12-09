#!/usr/bin/env python3
"""Synchronises docs/curseforge/vorschau.html from docs/curseforge/description-draft.md.

Generates a dual local preview showing BOTH:
  1. Realistic CurseForge Dark Page (header, sidebar, 836 px description body)
  2. Realistic WoWUp Modal Simulation (all inline style="..." attributes stripped,
     WoWUp's native block-img / bordered-table / #333 modal CSS applied)

Also validates CurseForge + WoWUp sanitizer guardrails (no backslash-escaped quotes,
no stripped CSS like padding/border-top, no layout <table>).

usage:
  python3 -I tools/curseforge/sync_vorschau.py          # write docs/curseforge/vorschau.html
  python3 -I tools/curseforge/sync_vorschau.py --check  # exit 0 if in sync, 1 if stale
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DRAFT = os.path.join(ROOT, "docs", "curseforge", "description-draft.md")
OUT = os.path.join(ROOT, "docs", "curseforge", "vorschau.html")

ALLOWED_STYLE_PROPS = {
    "align-items",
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
    "height",
    "line-height",
    "margin",
    "margin-top",
    "max-width",
    "min-width",
    "text-align",
    "width",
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
  .view-bar { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 10px; }
  .view-badge { font-size: 12px; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase; color: #aeb6c4; }
  .view-note { font-size: 12px; color: #7e8796; }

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
  .project-description { flex: 1 1 560px; min-width: 0; max-width: 836px; color: #c4c4c4; font-size: 16px; line-height: 23.2px; overflow-wrap: break-word; }
  .project-description h2 { color: #e5e5e5; font-size: 22px; line-height: 31.9px; font-weight: 400; margin: 20px 0 12px; }
  .project-description h3 { color: #e5e5e5; font-size: 18px; line-height: 25px; font-weight: 500; margin: 18px 0 10px; }
  .project-description p { margin: 0 0 14px; }
  .project-description strong { color: #f2f2f2; }
  .project-description a { color: #f16436; text-decoration: none; }
  .project-description code { color: #d0d0d0; background: #262626; font-size: 13px; font-weight: 700; padding: 1px 5px; border: 1px solid #4d4d4d; border-radius: 3px; }
  .cf-side { flex: 1 1 220px; max-width: 280px; font-size: 13px; }
  .cf-side h4 { color: #e5e5e5; font-size: 15px; font-weight: 600; margin: 0 0 10px; }
  .cf-side dl { display: grid; grid-template-columns: auto 1fr; gap: 6px 14px; margin: 0 0 18px; }
  .cf-side dt { color: #8c8c8c; }
  .cf-side dd { margin: 0; color: #d9d9d9; }
  .cf-cats { display: flex; flex-wrap: wrap; gap: 6px; }
  .cf-cats span { background: #262626; border: 1px solid #3a3a3a; color: #cfcfcf; border-radius: 4px; padding: 3px 9px; }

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
      <span class="view-badge">CurseForge Page Preview (Desktop 836 px)</span>
      <span class="view-note">Exact HTML from docs/curseforge/description-draft.md</span>
    </div>
    <div class="cf-mock">
      <div class="cf-head">
        <img src="art/avatar.png" alt="HIVE Farm avatar">
        <div class="cf-head-main">
          <h1 class="cf-title">HIVE Farm – Gold per Hour, Lockouts &amp; Run Timer</h1>
          <div class="cf-by">By <b>flyleaf_</b></div>
          <p class="cf-summary">Honest gold per hour (GPH) for WoW Forever: counts only what you farm, tracks your 5/h lockouts, times your runs and shows which spot pays best. Works with TSM, Auctionator, aux or vendor prices.</p>
          <div class="cf-meta"><span><b>0</b> Downloads</span><span>Updated <b>Dec 2026</b></span><span>Game Version <b>1.60.1</b></span></div>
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
            <dt>Project ID</dt><dd>TBD</dd>
            <dt>License</dt><dd>MIT</dd>
          </dl>
          <h4>Categories</h4>
          <div class="cf-cats"><span>Auction &amp; Economy</span><span>Loot</span><span>Bags &amp; Inventory</span><span>HUDs</span></div>
        </aside>
      </div>
    </div>
  </section>

  <section>
    <div class="view-bar">
      <span class="view-badge">WoWUp Preview Simulation</span>
      <span class="view-note">Same HTML with all inline style="..." attributes stripped + WoWUp CSS</span>
    </div>
    <div class="wowup-modal">
      <div class="wowup-head">
        <img src="art/avatar.png" alt="HIVE Farm avatar">
        <div>
          <div class="wowup-title">HIVE Farm – Gold per Hour, Lockouts &amp; Run Timer</div>
          <div class="wowup-sub">By flyleaf_ &middot; HIVE Farm 0.9.0</div>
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
</body>
</html>
"""


def validate(body):
    if '\\"' in body:
        raise SystemExit(
            'docs/curseforge/description-draft.md contains backslash-escaped quotes (\\"); '
            "fix them before syncing/publishing."
        )
    if re.search(r"<table\b", body, re.IGNORECASE):
        raise SystemExit(
            "docs/curseforge/description-draft.md uses <table>, which breaks into ragged "
            "bordered boxes in WoWUp. Use <div> cards with inner margin instead."
        )
    for m in re.finditer(r'style="([^"]*)"', body):
        for decl in m.group(1).split(";"):
            decl = decl.strip()
            if not decl:
                continue
            prop = decl.split(":", 1)[0].strip().lower()
            if prop not in ALLOWED_STYLE_PROPS:
                raise SystemExit(
                    f"CSS property '{prop}' is not on the live-verified CurseForge allowlist: "
                    f"{sorted(ALLOWED_STYLE_PROPS)}"
                )
    for m in re.finditer(r"<img\b([^>]*)>", body, re.IGNORECASE):
        attrs = m.group(1)
        if re.search(r'\b(width|height)\s*=', attrs, re.IGNORECASE):
            raise SystemExit(
                "<img> tag carries HTML width/height attributes, which can distort scaling "
                "in WoWUp once inline styles are stripped."
            )


def strip_for_wowup(body):
    return re.sub(r'\s+style="[^"]*"', "", body)


def render():
    with open(DRAFT, "r", encoding="utf-8") as fh:
        body = fh.read().strip()
    validate(body)
    wowup_body = strip_for_wowup(body)
    return TEMPLATE.replace("__CF_BODY__", body).replace("__WOWUP_BODY__", wowup_body)


def main():
    expected = render()
    if "--check" in sys.argv[1:]:
        current = open(OUT, "r", encoding="utf-8").read() if os.path.exists(OUT) else ""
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
