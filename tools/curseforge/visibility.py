#!/usr/bin/env python3
"""Compare the listing with public catalogs on demand. No account or API keys."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import urllib.error
import urllib.request
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[2]
PROJECT = 1863739
REPO = "hive-guild/hive-farm"
GITHUB = "https://api.github.com/repos/" + REPO
DIRECTORY = "https://wowforeveraddons.com"
SOURCES = {
    "cfwidget": f"https://api.cfwidget.com/{PROJECT}",
    "repository": GITHUB,
    "github_release": GITHUB + "/releases/latest",
    "directory": DIRECTORY + "/sitemap.xml",
}


def compare(source, data, draft):
    if source == "directory":
        urls = {node.text.rstrip("/") for node in ElementTree.fromstring(data).findall("./{*}url/{*}loc") if node.text}
        if not any(url.startswith(DIRECTORY + "/addons/") for url in urls):
            raise ValueError("unrecognized sitemap")
        return {"slug_in_sitemap": DIRECTORY + "/addons/" + draft["slug"] in urls}
    row = json.loads(data)
    if source == "cfwidget":
        if row["id"] != PROJECT or row["game"] != "wow" or not row["files"]:
            raise ValueError("wrong project or missing files")
        latest = max(row["files"], key=lambda f: f["uploaded_at"])
        return {
            "file": latest["name"], "uploaded_at": latest["uploaded_at"],
            "release_for_forever": latest["type"] == "release" and "1.60.1" in latest["versions"],
            "downloads_total": row["downloads"]["total"], "downloads_file": latest["downloads"],
            "title_matches": row["title"] == draft["title"], "summary_matches": row["summary"] == draft["summary"],
            "categories_missing": sorted(set(draft["categories"]) - set(row["categories"])),
            "categories_extra": sorted(set(row["categories"]) - set(draft["categories"])),
        }
    if source == "repository":
        if row["full_name"].lower() != REPO or row["private"]:
            raise ValueError("unexpected repository")
        return {"homepage_matches": row["homepage"] == "https://www.curseforge.com/wow/addons/" + draft["slug"],
                "topics_missing": sorted(set(draft["topics"]) - set(row["topics"]))}
    version = row["tag_name"].removeprefix("v")
    names = {asset["name"] for asset in row["assets"]}
    return {"tag": row["tag_name"], "zip": f"HIVEFarm-{version}-forever.zip" in names,
            "release_json": "release.json" in names}


def snapshot(draft):
    report = {}
    for source, url in SOURCES.items():
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "HIVEFarm/public-listing-check"})
            with urllib.request.urlopen(request, timeout=15) as result:
                report[source] = compare(source, result.read(4_000_000), draft)
        except urllib.error.HTTPError as error:
            error.close()
            # A private or unavailable repository also returns HTTP 404.
            absent = source == "github_release" and error.code == 404 and "topics_missing" in report["repository"]
            report[source] = {"status": "no_public_release" if absent else "unknown", "http": error.code}
        except (OSError, KeyError, TypeError, ValueError, AttributeError, ElementTree.ParseError):
            report[source] = {"status": "unknown"}
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--live", action="store_true", help="Read public URLs and save a dated local report.")
    if not parser.parse_args().live:
        print("Nur mit --live werden die folgenden öffentlichen Quellen abgefragt.")
        print("\n".join(SOURCES.values()))
        return
    draft = json.loads((ROOT / "docs/curseforge/project.json").read_text(encoding="utf-8"))
    stamp = datetime.now(timezone.utc)
    report = {"utc": stamp.isoformat(timespec="seconds"), "sources": SOURCES, **snapshot(draft)}
    path = ROOT / "dist" / "curseforge" / str(PROJECT) / stamp.strftime("visibility-%Y%m%dT%H%M%SZ.json")
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(report, ensure_ascii=False, indent=2)
    path.write_text(text + "\n", encoding="utf-8")
    print(text)
    print(f"{path}\nProjekt- und Dateidownloads überschneiden sich. Suchposition und Klickrate sind unbekannt.")


if __name__ == "__main__":
    main()
