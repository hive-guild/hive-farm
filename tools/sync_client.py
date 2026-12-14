#!/usr/bin/env python3
"""Links HIVEFarm/ into the WoW Forever Interface/AddOns directory.

Usage:
  python3 -I tools/sync_client.py          create/verify symlink
  python3 -I tools/sync_client.py --check  verify only (exit 1 if missing/wrong)

Override target directory with $HIVE_WOW_ADDONS.
"""
import argparse
import os
import shutil
import sys
import time
from pathlib import Path

ADDON = "HIVEFarm"
DEFAULT_ADDONS = Path(os.path.expanduser(
    "~/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
))
BACKUP_DIR = Path(os.path.expanduser(
    "~/.local/state/hive-farm/removed-from-client"
))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="only check symlink state")
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    src = (repo_root / ADDON).resolve()
    if not (src / f"{ADDON}.toc").is_file():
        sys.exit(f"sync_client: {src / (ADDON + '.toc')} nicht gefunden")

    addons_dir = Path(os.environ.get("HIVE_WOW_ADDONS", str(DEFAULT_ADDONS))).expanduser()
    if not addons_dir.is_dir():
        sys.exit(f"sync_client: AddOns-Ordner fehlt: {addons_dir}")

    dst = addons_dir / ADDON
    if dst.is_symlink():
        target = dst.resolve()
        if target == src:
            print(f"sync_client: ok ({dst} -> {src})")
            return
        if args.check:
            sys.exit(f"sync_client: falscher Symlink: {dst} -> {target} (erwartet {src})")
        dst.unlink()
    elif dst.exists():
        if args.check:
            sys.exit(f"sync_client: {dst} ist kein Symlink")
        BACKUP_DIR.mkdir(parents=True, exist_ok=True)
        stamp = time.strftime("%Y%m%d-%H%M%S")
        backup = BACKUP_DIR / f"{ADDON}-{stamp}"
        suffix = 1
        while backup.exists():
            backup = BACKUP_DIR / f"{ADDON}-{stamp}-{suffix}"
            suffix += 1
        shutil.move(str(dst), str(backup))
        print(f"sync_client: vorhandenen Ordner gesichert nach {backup}")
    elif args.check:
        sys.exit(f"sync_client: Symlink fehlt: {dst}")

    dst.symlink_to(src)
    print(f"sync_client: verlinkt {dst} -> {src}")


if __name__ == "__main__":
    main()
