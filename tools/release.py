#!/usr/bin/env python3
"""Prepare or publish HIVE Farm. Use --dry-run for the complete offline rehearsal."""
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import uuid
import zipfile
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import package  # noqa: E402

API = "https://wow.curseforge.com/api"
TOKEN = os.path.expanduser(os.environ.get("HIVE_CURSEFORGE_TOKEN_FILE") or "~/.config/hive/curseforge-token")
ADDON = "HIVEFarm"
DISPLAY = "HIVE Farm"
TOC = "HIVEFarm/HIVEFarm.toc"
CORE = "HIVEFarm/Core.lua"
CHANGELOG = "CHANGELOG.md"
REPO = "hive-guild/hive-farm"
PROJECT = 1863739
DIST = Path("dist")


def fail(message):
    sys.exit("release: " + message)


def git(*args):
    return subprocess.run(["git", *args], check=True, text=True, capture_output=True).stdout.strip()


def parts(version):
    return tuple(int(part) for part in version.split("."))


def has_remote():
    return "origin" in git("remote").split()


def check_repo(version, dry=False, github_only=False):
    if git("branch", "--show-current") != "main":
        fail("nicht auf main")
    if git("status", "--porcelain"):
        if not dry:
            fail("offene Änderungen, erst committen")
        print("Lokaler Entwurf mit offenen Änderungen.")
    if not dry and has_remote():
        git("fetch", "-q", "origin")
        if subprocess.run(["git", "merge-base", "--is-ancestor", "origin/main", "HEAD"]).returncode != 0:
            fail("main liegt hinter origin/main oder daneben; erst pullen")
    tags = [tag for tag in git("tag", "-l", "v*").split() if re.fullmatch(r"v\d+\.\d+\.\d+", tag)]
    if github_only:
        if "v" + version not in tags or git("rev-list", "-1", "v" + version) != git("rev-parse", "HEAD"):
            fail("Der vorhandene Release-Tag muss genau auf diesen Stand zeigen.")
        return
    if "v" + version in tags:
        fail("v%s gibt es schon" % version)
    newest = max(tags, key=lambda tag: parts(tag[1:]), default=None)
    if newest and parts(version) <= parts(newest[1:]):
        fail("%s ist nicht neuer als %s" % (version, newest))


def check_version(version):
    toc_match = re.search(r"^## Version: (\S+)", Path(TOC).read_text(encoding="utf-8"), re.M)
    if not toc_match:
        fail("keine „## Version“ in %s" % TOC)
    core_match = re.search(r'^ns\.VERSION\s*=\s*"([^"]+)"', Path(CORE).read_text(encoding="utf-8"), re.M)
    if not core_match:
        fail("kein ns.VERSION in %s" % CORE)
    toc, core = toc_match.group(1), core_match.group(1)
    if not version or toc != version or core != version:
        fail("Version %s verlangt, in der TOC steht %s, in Core.lua %s" % (version, toc, core))


def project():
    match = re.search(r"^## X-Curse-Project-ID: (\d+)", Path(TOC).read_text(encoding="utf-8"), re.M)
    if not match:
        fail("keine „## X-Curse-Project-ID“ in %s" % TOC)
    return int(match.group(1))


def changelog(version):
    text = Path(CHANGELOG).read_text(encoding="utf-8")
    match = re.search(r"^## %s\n(.*?)(?=^## |\Z)" % re.escape(version), text, re.M | re.S)
    if not match or not match.group(1).strip():
        fail("kein Abschnitt „## %s“ in %s" % (version, CHANGELOG))
    return match.group(1).strip()


def token():
    try:
        value = Path(TOKEN).read_text(encoding="utf-8").strip()
    except OSError:
        fail("kein Token in %s" % TOKEN)
    if os.stat(TOKEN).st_mode & 0o077:
        fail("%s ist für andere lesbar (chmod 600)" % TOKEN)
    return value


class Declined(Exception):
    """A definite rejection allows retry. Timeouts and unknown outcomes never do."""


def api(path, key, body=None, content_type=None):
    request = urllib.request.Request(
        API + path,
        data=body,
        method="POST" if body else "GET",
        headers={"User-Agent": "hive-release/1"},
    )
    request.add_unredirected_header("X-Api-Token", key)
    if content_type:
        request.add_header("Content-Type", content_type)
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        error.close()
        if body and error.code in (400, 401, 403, 404, 413, 415, 422):
            raise Declined(f"CurseForge hat die Datei abgelehnt (HTTP {error.code}).") from None
        fail(f"CurseForge {path} (HTTP {error.code})")
    except (OSError, ValueError):
        fail(f"CurseForge {path} hat keine lesbare Antwort geliefert.")


def interface_name():
    match = re.search(r"^## Interface: (\d+)", Path(TOC).read_text(encoding="utf-8"), re.M)
    if not match:
        fail("kein „## Interface“ in %s" % TOC)
    interface = int(match.group(1))
    return "%d.%d.%d" % (interface // 10000, interface // 100 % 100, interface % 100)


def game_version(key):
    name = interface_name()
    types = {entry["id"]: entry["slug"] for entry in api("/game/version-types", key)}
    for entry in api("/game/versions", key):
        if entry["name"] == name and types.get(entry["gameVersionTypeID"]) == "wow-forever":
            return entry["id"], name
    fail("CurseForge kennt WoW Forever %s nicht" % name)


def build(version, root=package.ROOT, out=DIST):
    try:
        files = package.manifest(root)
        path = Path(package.build(out=out, root=root, files=files))
        wanted = {name: Path(source).read_bytes() for name, source in files}
    except SystemExit as error:
        fail("Paket: %s" % error)
    if os.path.basename(path) != "%s-%s.zip" % (ADDON, version):
        fail("%s ist nicht das Paket von %s" % (path, version))
    with zipfile.ZipFile(path) as archive:
        if sorted(archive.namelist()) != sorted(wanted) or any(
            archive.read(name) != data for name, data in wanted.items()
        ):
            fail("%s weicht vom Paketmanifest ab (%s/)" % (path, ADDON))
    return path


def rehearse(source, version):
    """Only these two version fields change, in a temporary tree of manifest files."""
    if not re.fullmatch(re.escape(version) + r"-rc\.\d+", source):
        fail(f"Der Teststand {source} gehört nicht zu {version}.")
    out = DIST / ("curseforge-" + version.rsplit(".", 1)[0]) / "Probelauf"
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DIST) as stage:
        for name, src in package.manifest():
            data = Path(src).read_bytes()
            if name in (TOC, CORE):
                if data.count(source.encode()) != 1:
                    fail("Versionsfeld nicht eindeutig in " + name)
                data = data.replace(source.encode(), version.encode())
            dest = Path(stage) / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
        return build(version, root=stage, out=out)


def test_archive(path):
    with tempfile.TemporaryDirectory(dir=DIST) as tmp:
        with zipfile.ZipFile(path) as archive:
            archive.extractall(tmp)  # build() already matched every entry to the manifest
        count = len(package.manifest(tmp))
        run_gate(["lua5.1", "tests/run.lua", str(Path(tmp).resolve() / ADDON)], "Tests im entpackten Paket fehlgeschlagen")
    print(f"{path.name} mit {count} Dateien entpackt und getestet.")


def hub_assets(path, version):
    # WowUp reads BigWigs metadata first. Its GitHub fallback needs a
    # client suffix as well, or the bare zip can be mistaken for Retail.
    archive = path.with_name(f"{ADDON}-{version}-forever.zip")
    archive.write_bytes(path.read_bytes())
    if archive.read_bytes() != path.read_bytes():
        fail("Das WowUp-Paket weicht vom geprüften Addon ab.")
    payload = {"releases": [{
        "name": DISPLAY, "version": version, "filename": archive.name, "nolib": False,
        "metadata": [{"flavor": "forever", "interface": 16001}],
    }]}
    target = path.with_name("release.json")
    target.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    return archive, target


def upload(path, key, project_id, game_version_id, notes, version, release_type):
    meta = {
        "changelog": notes,
        "changelogType": "markdown",
        "displayName": "%s %s" % (DISPLAY, version),
        "gameVersions": [game_version_id],
        "releaseType": release_type,
    }
    boundary = uuid.uuid4().hex
    body = b"".join([
        ('--%s\r\nContent-Disposition: form-data; name="metadata"\r\nContent-Type: application/json\r\n\r\n' % boundary).encode(),
        json.dumps(meta).encode(),
        b"\r\n",
        ('--%s\r\nContent-Disposition: form-data; name="file"; filename="%s"\r\nContent-Type: application/zip\r\n\r\n' % (boundary, os.path.basename(path))).encode(),
        Path(path).read_bytes(),
        b"\r\n",
        ("--%s--\r\n" % boundary).encode(),
    ])
    return api("/projects/%d/upload-file" % project_id, key, body, "multipart/form-data; boundary=" + boundary)["id"]


def run_gate(cmd, label):
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        tail = "\n".join((res.stdout + "\n" + res.stderr).strip().splitlines()[-40:])
        if tail:
            sys.stderr.write(tail + "\n")
        fail(label)
    for line in res.stdout.splitlines():
        if line.startswith(("HIVEFarm tests ok:", "lint ok:")):
            print(line, flush=True)


def upload_once(path, key, project_id, game_id, notes, version, channel):
    # All checkouts sharing this Git directory also share upload receipts.
    receipts = Path(git("rev-parse", "--git-common-dir")) / "hivefarm-uploads"
    receipts.mkdir(mode=0o700, exist_ok=True)
    file = receipts / f"{project_id}-{version}.json"
    record = {"project": project_id, "version": version, "channel": channel,
              "commit": git("rev-parse", "HEAD"), "game": game_id}
    try:
        with file.open("x", encoding="utf-8") as handle:
            json.dump(record, handle)
            handle.flush()
            os.fsync(handle.fileno())
    except FileExistsError:
        try:
            old = json.loads(file.read_text(encoding="utf-8"))
            file_id = old.pop("file_id", None)
        except (OSError, ValueError, TypeError, AttributeError):
            fail(f"Ungültiger Beleg in {file}. Vor einem erneuten Upload im Autorenportal prüfen.")
        if old == record and type(file_id) is int and file_id > 0:
            print(f"Der Upload ist schon bestätigt (Datei {file_id}).")
            return file_id
        fail(f"Upload für {version} bereits begonnen. Vor einer Wiederholung {file} und das Autorenportal abgleichen.")
    try:
        file_id = upload(path, key, project_id, game_id, notes, version, channel)
        if type(file_id) is not int or file_id <= 0:
            raise ValueError("invalid upload response")
    except Declined as error:
        file.unlink()
        fail(str(error))
    except (Exception, SystemExit):
        fail(f"Ausgang des Uploads offen. Beleg in {file} erhalten. Vor einem neuen Versuch im Autorenportal prüfen.")
    tmp = file.with_suffix(".tmp")
    tmp.write_text(json.dumps({**record, "file_id": file_id}), encoding="utf-8")
    tmp.replace(file)
    return file_id


def github_plan(project_info, current):
    if (project_info["source"] != "https://github.com/" + REPO
            or current["full_name"].lower() != REPO or current.get("private", True)):
        fail("GitHub-Repository stimmt nicht mit dem öffentlichen Projekt überein.")
    topics = project_info["topics"]
    if any(not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,49}", topic) for topic in topics):
        fail("Ungültiges GitHub-Thema.")
    existing = current.get("topics") or []
    if len(set(existing + topics)) > 20:
        fail("Die vorhandenen und geplanten Themen überschreiten das GitHub-Limit.")
    options = []
    for topic in topics:
        if topic not in existing:
            options.extend(["--add-topic", topic])
    if not current.get("homepage"):
        options.extend(["--homepage", "https://www.curseforge.com/wow/addons/" + project_info["slug"]])
    return options


def github_preflight(project_info):
    if not has_remote():
        fail("WowUp benötigt das öffentliche GitHub-Repository.")
    remote = git("remote", "get-url", "--push", "origin").lower().removesuffix(".git")
    if remote not in {prefix + REPO for prefix in ("git@github.com:", "https://github.com/", "ssh://git@github.com/")}:
        fail("Das Push-Ziel ist nicht das HIVE-Farm-Repository.")
    result = subprocess.run(["gh", "api", "--hostname", "github.com", "repos/" + REPO,
                             "--jq", "{full_name,private,homepage,topics}"],
                            check=True, capture_output=True, text=True)
    return github_plan(project_info, json.loads(result.stdout))


def publish_github(version, path, metadata, notes, options):
    # Verify the exact remote tag before exposing the two release assets to WowUp.
    tag = "v" + version
    revs = git("ls-remote", "origin", f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}").splitlines()
    if not revs or revs[-1].split()[0] != git("rev-parse", "HEAD"):
        fail("Der veröffentlichte Tag stimmt nicht mit dem getesteten Stand überein.")
    remote = "github.com/" + REPO
    if options:
        subprocess.run(["gh", "repo", "edit", remote, *options], check=True)
    subprocess.run(["gh", "release", "create", tag, str(path), str(metadata),
                    "--repo", remote, "--verify-tag", "--title", f"{DISPLAY} {version}",
                    "--notes-file", "-"], input=notes, text=True, check=True)


def main(argv=None):
    os.chdir(Path(__file__).resolve().parent.parent)
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("version", help="Target version X.Y.Z")
    parser.add_argument("--dry-run", action="store_true", help="Offline, including an RC to final rehearsal")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--beta", action="store_true", help="Publish a CurseForge beta")
    mode.add_argument("--wowup", action="store_true", help="Also publish to GitHub for the WowUp Hub")
    mode.add_argument("--github-only", action="store_true", help="Resume at GitHub using an existing release tag")
    args = parser.parse_args(argv)
    version = args.version
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        parser.error("Use a version of the form X.Y.Z.")
    source = package.version()
    check_version(source if args.dry_run else version)
    if project() != PROJECT or interface_name() != "1.60.1":
        fail("Projekt oder Spielversion weicht von HIVE Farm für WoW Forever 1.60.1 ab.")
    if source != version and not re.fullmatch(re.escape(version) + r"-rc\.\d+", source):
        fail("Die lokale Version gehört nicht zu diesem Release.")
    check_repo(version, dry=args.dry_run, github_only=args.github_only)
    commit = git("rev-parse", "HEAD")
    notes = changelog(version)
    info = json.loads(Path("docs/curseforge/project.json").read_text(encoding="utf-8"))
    print(f"HIVE Farm {source} → {version}, WoW Forever {interface_name()}, Projekt {PROJECT}", flush=True)
    run_gate(["sh", "tests/run.sh"], "Lua-Tests fehlgeschlagen")
    run_gate(["sh", "tools/lint.sh"], "Lua-Prüfung fehlgeschlagen")
    run_gate([sys.executable, "-I", "tools/curseforge/sync_vorschau.py", "--check"], "Vorschau nicht synchron")
    run_gate([sys.executable, "-I", "tests/test_release.py"], "Release-Tests fehlgeschlagen")
    run_gate(["node", "--test", "--test-concurrency=1", "tests/listing.test.mjs"], "Galerie-Tests fehlgeschlagen")
    run_gate(["node", "tools/curseforge/gallery.mjs", "--plan"], "Ungültiger Galerieplan")
    if version == info["campaign"]:
        subprocess.run([sys.executable, "-I", "tools/curseforge/pack_draft.py"], check=True)
    print("Tests, Lua-Prüfung, Galerie und Vorschau grün.", flush=True)
    path = build(source, out=DIST)
    test_archive(path)
    if args.dry_run and source != version:
        path = rehearse(source, version)
        test_archive(path)
    archive, metadata = hub_assets(path, version)
    if args.dry_run:
        print(f"Lokaler Probelauf abgeschlossen. CurseForge erhält {path.name}, WowUp {archive.name} und {metadata}.")
        print("Keine Verbindung zu externen Diensten, kein Upload, Tag oder Push.")
        return
    gh = args.wowup or args.github_only
    options = github_preflight(info) if gh else []
    if git("status", "--porcelain") or git("rev-parse", "HEAD") != commit:
        fail("Der Stand wurde während der Prüfung verändert.")
    if not args.github_only:
        key = token()
        game_id, _ = game_version(key)
        channel = "beta" if args.beta else "release"
        file_id = upload_once(path, key, PROJECT, game_id, notes, version, channel)
        print(f"CurseForge-Datei {file_id} ({channel}) bestätigt.")
        if git("rev-parse", "HEAD") != commit:
            fail("HEAD hat sich seit dem Upload geändert. Bitte den bestätigten Upload prüfen.")
        git("tag", "-a", "v" + version, commit, "-m", f"{DISPLAY} {version} (CurseForge file {file_id}, {channel})")
        if has_remote():
            git("push", "-q", "origin", "main", "v" + version)
            print(f"main und v{version} veröffentlicht.")
    if gh:
        publish_github(version, archive, metadata, notes, options)
    sync = subprocess.run([sys.executable, "-I", "tools/sync_client.py", "--check"], capture_output=True, text=True)
    if sync.returncode:
        print("Warnung zur Client-Verknüpfung", (sync.stdout or sync.stderr).strip(), file=sys.stderr)


if __name__ == "__main__":
    main()
