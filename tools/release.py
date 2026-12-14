#!/usr/bin/env python3
"""A release of HIVE Farm on CurseForge in one go. From the project root:

  python3 -I tools/release.py 0.9.0             check, zip, upload as a release, tag and push
  python3 -I tools/release.py 0.9.0 --beta      the same, uploaded as a beta
  python3 -I tools/release.py 0.9.0 --dry-run   checks and zip only: nothing uploaded, tagged or pushed
"""
import importlib.util
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
import uuid
import zipfile
from pathlib import Path

sys.dont_write_bytecode = True

API = "https://wow.curseforge.com/api"
TOKEN = os.path.expanduser(os.environ.get("HIVE_CURSEFORGE_TOKEN_FILE") or "~/.config/hive/curseforge-token")
ADDON = "HIVEFarm"
DISPLAY = "HIVE Farm"
TOC = "HIVEFarm/HIVEFarm.toc"
CORE = "HIVEFarm/Core.lua"
CHANGELOG = "CHANGELOG.md"


def fail(message):
    sys.exit("release: " + message)


def git(*args):
    return subprocess.run(["git", *args], check=True, text=True, capture_output=True).stdout.strip()


def parts(version):
    return tuple(int(part) for part in version.split("."))


def has_remote():
    return "origin" in git("remote").split()


def check_repo(version, dry=False):
    if git("branch", "--show-current") != "main":
        fail("nicht auf main")
    if git("status", "--porcelain"):
        fail("offene Änderungen; erst committen")
    if not dry and has_remote():
        git("fetch", "-q", "origin")
        if subprocess.run(["git", "merge-base", "--is-ancestor", "origin/main", "HEAD"]).returncode != 0:
            fail("main liegt hinter origin/main oder daneben; erst pullen")
    tags = [tag for tag in git("tag", "-l", "v*").split() if re.fullmatch(r"v\d+\.\d+\.\d+", tag)]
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
    if toc != version or core != version:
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


def api(path, key, body=None, content_type=None):
    request = urllib.request.Request(
        API + path,
        data=body,
        method="POST" if body else "GET",
        headers={"X-Api-Token": key, "User-Agent": "hive-release/1"},
    )
    if content_type:
        request.add_header("Content-Type", content_type)
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        fail("CurseForge %s: HTTP %d %s" % (path, error.code, error.read().decode("utf-8", "replace")[:300]))
    except urllib.error.URLError as error:
        fail("CurseForge %s: Netzwerkfehler (%s)" % (path, error.reason))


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


def package_mod():
    spec = importlib.util.spec_from_file_location(
        "package", os.path.join(os.path.dirname(os.path.abspath(__file__)), "package.py")
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def build(version):
    module = package_mod()
    try:
        files = module.manifest()
        path = module.build(files=files)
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


def main():
    os.chdir(Path(__file__).resolve().parent.parent)
    args = sys.argv[1:]
    dry, beta = "--dry-run" in args, "--beta" in args
    versions = [arg for arg in args if re.fullmatch(r"\d+\.\d+\.\d+", arg)]
    if len(versions) != 1 or len(args) != 1 + dry + beta:
        sys.exit(__doc__)
    version = versions[0]
    check_repo(version, dry=dry)
    check_version(version)
    notes = changelog(version)
    project_id = project()
    if dry:
        key, game_id, game_name = None, None, interface_name()
        print("WoW Forever %s (Probelauf lokal), Changelog %d Zeichen, Projekt %d" % (game_name, len(notes), project_id))
    else:
        key = token()
        game_id, game_name = game_version(key)
        print("WoW Forever %s (CurseForge %d), Changelog %d Zeichen, Projekt %d" % (game_name, game_id, len(notes), project_id))
    run_gate(["sh", "tests/run.sh"], "Tests rot: tests/run.sh")
    run_gate(["sh", "tools/lint.sh"], "luacheck meldet etwas: tools/lint.sh")
    run_gate([sys.executable, "-I", "tools/curseforge/sync_vorschau.py", "--check"], "CurseForge-Vorschau nicht synchron")
    print("Tests, luacheck und CurseForge-Vorschau grün")
    path = build(version)
    if dry:
        print("Probelauf: %s gebaut; nichts hochgeladen, getaggt oder gepusht" % path)
        return
    release_type = "beta" if beta else "release"
    file_id = upload(path, key, project_id, game_id, notes, version, release_type)
    print("hochgeladen als %s: CurseForge-Datei %d" % (release_type, file_id))
    git("tag", "-a", "v" + version, "-m", "%s %s (CurseForge file %d, %s)" % (DISPLAY, version, file_id, release_type))
    if has_remote():
        git("push", "-q", "origin", "main", "v" + version)
        print("v%s getaggt, main und Tag gepusht" % version)
    else:
        print("v%s getaggt (kein Remote, nichts gepusht)" % version)
    sync = subprocess.run([sys.executable, "-I", "tools/sync_client.py", "--check"], capture_output=True, text=True)
    sync_msg = (sync.stdout or sync.stderr).strip()
    if sync.returncode != 0:
        print(
            "Warnung: Client-Symlink-Prüfung fehlgeschlagen%s" % (": " + sync_msg if sync_msg else ""),
            file=sys.stderr,
        )
    elif sync_msg:
        print(sync_msg)


if __name__ == "__main__":
    main()
