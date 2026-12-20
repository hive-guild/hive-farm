"""Offline gates for the local rehearsal and the optional publishing paths."""
from contextlib import ExitStack, redirect_stdout
import io
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import urllib.error

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import release as r  # noqa: E402
from curseforge import visibility as v  # noqa: E402
from curseforge import sync_vorschau as preview  # noqa: E402


class HubPreviewTests(unittest.TestCase):
    def test_only_retire_unchanged_generated_slots(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(preview, "ROOT", tmp):
            preview.sync_hub(False)
            dest = Path(tmp) / ".previews"
            original = sorted(dest.glob("*.png"))
            self.assertEqual(len(original), 4)
            stale = dest / ("04-" + original[0].name[3:])
            stale.write_bytes(original[0].read_bytes())
            with self.assertRaisesRegex(SystemExit, "Unexpected WowUp image"):
                preview.sync_hub(True)
            self.assertTrue(stale.is_file())
            preview.sync_hub(False)
            self.assertEqual(sorted(dest.glob("*.png")), original)
            preview.sync_hub(True)
            for path in (stale, dest / "my-preview.png"):
                path.write_bytes(b"unsaved edits")
                with self.assertRaisesRegex(SystemExit, "Unexpected WowUp image"):
                    preview.sync_hub(False)
                self.assertEqual(path.read_bytes(), b"unsaved edits")
                path.unlink()
            stale.symlink_to(original[0])
            with self.assertRaisesRegex(SystemExit, "Unexpected WowUp image"):
                preview.sync_hub(False)
            self.assertTrue(stale.is_symlink())


class VisibilityTests(unittest.TestCase):
    draft = json.loads((ROOT / "docs/curseforge/project.json").read_text())

    def test_public_release_and_overlapping_counts_are_separate(self):
        data = {"id": 1863739, "game": "wow", "title": self.draft["title"], "summary": "old",
                "categories": ["Auction & Economy", "Boss Encounters"], "downloads": {"total": 532},
                "files": [{"uploaded_at": "2026-11-01"}, {"name": "new.zip", "uploaded_at": "2026-12-01",
                           "type": "release", "versions": ["1.60.1"], "downloads": 200}]}
        result = v.compare("cfwidget", json.dumps(data), self.draft)
        self.assertEqual((result["downloads_total"], result["downloads_file"]), (532, 200))
        self.assertTrue(result["release_for_forever"])
        self.assertFalse(result["summary_matches"])
        self.assertEqual(result["categories_extra"], ["Boss Encounters"])
        for field, value in (("type", "beta"), ("versions", ["1.15.8"])):
            previous = data["files"][1][field]
            data["files"][1][field] = value
            self.assertFalse(v.compare("cfwidget", json.dumps(data), self.draft)["release_for_forever"])
            data["files"][1][field] = previous

    def test_exact_sitemap_path_and_both_hub_assets(self):
        source = '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><url><loc>' + v.DIRECTORY
        for slug, present in (("hive-farm", True), ("hive-farm/", True), ("hive-farm-copy", False)):
            xml = source + "/addons/" + slug + "</loc></url></urlset>"
            self.assertEqual(v.compare("directory", xml, self.draft)["slug_in_sitemap"], present)
        assets = [{"name": "HIVEFarm-1.0.0-forever.zip"}, {"name": "release.json"}]
        data = json.dumps({"tag_name": "v1.0.0", "assets": assets})
        self.assertEqual(v.compare("github_release", data, self.draft),
                         {"tag": "v1.0.0", "zip": True, "release_json": True})
        for wrong in ("HIVEFarm-1.0.0.zip", "HIVEFarm-1.0.1-forever.zip", "HIVEFarm-1.0.0-classic.zip"):
            bad = data.replace("HIVEFarm-1.0.0-forever.zip", wrong)
            self.assertFalse(v.compare("github_release", bad, self.draft)["zip"])

    def test_unknown_responses_never_claim_missing_listings(self):
        def absent():
            return urllib.error.HTTPError(v.GITHUB, 404, "", {}, io.BytesIO())
        replies = [io.BytesIO(b"{}"), absent(), absent(), io.BytesIO(b"<urlset/>"), io.BytesIO(b"[]"),
                   io.BytesIO(b"<html>Cloudflare</html>"), TimeoutError()]
        with patch.object(v.urllib.request, "urlopen", side_effect=replies):
            self.assertTrue(all(row["status"] == "unknown" for row in v.snapshot(self.draft).values()))
        repo = {"full_name": "hive-guild/hive-farm", "private": False, "homepage": None, "topics": ["lua"]}
        replies = [TimeoutError(), io.BytesIO(json.dumps(repo).encode()), absent(), io.BytesIO(b"<html>"),
                   absent(), TimeoutError(), TimeoutError()]
        with patch.object(v.urllib.request, "urlopen", side_effect=replies):
            report = v.snapshot(self.draft)
            self.assertNotIn("lua", report["repository"]["topics_missing"])
            self.assertEqual(report["github_release"]["status"], "no_public_release")

    def test_exact_wowup_query_and_directory_name(self):
        empty = '<h2 class="empty"> No WoW Forever addons on the Hub match “HIVE Farm”. </h2>'
        self.assertEqual(v.compare("wowup", empty.encode(), self.draft)["status"], "empty")
        for changed in ("Retail", "HIVE Combat", "hivefarm"):
            with self.assertRaises(ValueError):
                v.compare("wowup", empty.replace("HIVE Farm", changed), self.draft)
        with self.assertRaises(ValueError):
            v.compare("wowup", empty.replace("WoW Forever", "Retail"), self.draft)
        html = 'Results for “HIVE Farm” <p>1 addon for WoW Forever, most downloaded first</p>'
        html += '<a class="result__name" href="/addons/1">HIVE Farm</a>'
        self.assertTrue(v.compare("wowup", html, self.draft)["name_match"])
        self.assertFalse(v.compare("wowup", html.replace(">HIVE Farm<", ">HIVE Farmer<"), self.draft)["name_match"])
        directory = [{"type": "addon", "href": "/addons/other", "name": "HIVE Farm"}]
        self.assertEqual(v.compare("directory_search", json.dumps(directory), self.draft),
                         {"name_in_search": True, "slug_in_search": False})


class ListingPerformanceTests(unittest.TestCase):
    def test_loot_comparison_is_supported_in_both_event_orders(self):
        # The 1.0 launch copy is a comparison to the released v0.9.7 addon
        # (tree 58a5b6b2), measured with this same mixed ten-drop fixture.
        # Subsequent patches don't need to rewrite the 1.0 announcement.
        if r.package.version().split("-rc.")[0] != "1.0.0":
            self.skipTest("Only the 1.0 launch advertises this comparison.")
        baseline = {"chat": 2184, "bags": 2016}
        output = subprocess.check_output(["lua5.1", "tests/measure.lua"], text=True, cwd=ROOT)
        rows = re.findall(r"^10 drops, (chat|bags) first: (\d+) slot reads \(84 slots, 64 old items\)$", output, re.M)
        self.assertEqual(sorted(order for order, _ in rows), sorted(baseline))
        results = []
        for order, reads in rows:
            self.assertGreater(int(reads), 0)
            results.append(int(100 * (1 - int(reads) / baseline[order]) + 0.5))
        body = (ROOT / "docs/curseforge/description-draft.md").read_text(encoding="utf-8")
        advertised = [str(min(results))]
        self.assertEqual(re.findall(r"(\d+)% fewer bag slot checks", body), advertised)
        notes = r.changelog("1.0.0")
        self.assertEqual(re.findall(r"(\d+)% fewer bag slot checks", notes), advertised)
        self.assertEqual(re.findall(r"(\d+) % weniger Abfragen einzelner Taschenplätze", notes), advertised)
        self.assertIn("0.9.7", body)


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        self.base = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        stack.enter_context(redirect_stdout(io.StringIO()))
        stack.enter_context(patch.object(r, "DIST", self.base))
        self.git = stack.enter_context(patch.object(r, "git", side_effect=self.local_git))
        self.post = stack.enter_context(patch.object(r, "upload", return_value=123))
        self.request = stack.enter_context(patch.object(r.urllib.request, "urlopen", side_effect=AssertionError))
        self.run = stack.enter_context(patch.object(r.subprocess, "run"))
        self.key = stack.enter_context(patch.object(r, "token", side_effect=AssertionError))
        self.args = [self.base / "addon.zip", None, 1863739, 7, "notes", "1.0.0", "release"]

    def local_git(self, *args):
        return {
            ("rev-parse", "--git-common-dir"): str(self.base),
            ("rev-parse", "HEAD"): "abc",
            ("branch", "--show-current"): "main",
            ("status", "--porcelain"): "",
            ("tag", "-l", "v*"): "",
            ("ls-remote", "origin", "refs/tags/v1.0.0", "refs/tags/v1.0.0^{}"):
                "tag\trefs/tags/v1.0.0\nabc\trefs/tags/v1.0.0^{}",
        }[args]

    def test_receipt_reuses_confirmed_upload_only_for_exact_release(self):
        self.assertEqual(r.upload_once(*self.args), 123)
        self.assertEqual(r.upload_once(*self.args), 123)
        self.args[-1] = "beta"
        with self.assertRaises(SystemExit):
            r.upload_once(*self.args)
        self.post.assert_called_once()

    def test_timeout_or_invalid_file_id_cannot_be_retried_blindly(self):
        self.post.side_effect = [TimeoutError(), 0, None, "200"]
        for n in range(4):
            self.args[-2] = "1.0." + str(n)
            with self.assertRaisesRegex(SystemExit, "offen"):
                r.upload_once(*self.args)
            with self.assertRaisesRegex(SystemExit, "bereits begonnen"):
                r.upload_once(*self.args)
        self.assertEqual(self.post.call_count, 4)

    def test_explicit_rejection_permits_corrected_attempt(self):
        self.post.side_effect = [r.Declined("rejected"), 456]
        with self.assertRaisesRegex(SystemExit, "rejected"):
            r.upload_once(*self.args)
        self.assertEqual(r.upload_once(*self.args), 456)

    def test_http_failure_classification_and_no_reflected_response(self):
        for status in [400, 403, 408, 409, 422, 500, 504]:
            self.request.side_effect = urllib.error.HTTPError(r.API, status, "", {}, io.BytesIO(b"payload"))
            reject = status in (400, 403, 422)
            with self.assertRaises(r.Declined if reject else SystemExit) as exc:
                r.api("/test", "example", b"archive")
            self.assertNotIn("payload", str(exc.exception))
            self.assertNotIn("example", str(exc.exception))

    def test_only_forever_version_matches(self):
        with patch.object(r, "api", side_effect=[
            [{"id": 12, "slug": "wow-forever"}, {"id": 13, "slug": "other"}],
            [{"id": 42, "name": "1.60.1", "gameVersionTypeID": 13},
             {"id": 24, "name": "1.60.1", "gameVersionTypeID": 12}],
        ]):
            self.assertEqual(r.game_version(None), (24, "1.60.1"))

    def test_rehearsal_never_accesses_credentials_or_services_and_keeps_source(self):
        paths = {name: (ROOT / name).read_bytes() for name in (r.TOC, r.CORE)}
        target_version = r.package.version().split("-rc.")[0]
        with patch.object(r, "run_gate"), patch.object(r, "test_archive") as check:
            r.main([target_version, "--dry-run", "--wowup"])
        self.assertEqual(check.call_count, 2 if "-rc." in r.package.version() else 1)
        self.key.assert_not_called()
        self.post.assert_not_called()
        self.request.assert_not_called()
        for call in self.run.call_args_list:
            self.assertIn("tools/curseforge/pack_draft.py", call.args[0])
        target = check.call_args.args[0]
        self.assertEqual(target.name, f"HIVEFarm-{target_version}.zip")
        self.assertEqual({name: (ROOT / name).read_bytes() for name in paths}, paths)
        with r.zipfile.ZipFile(target) as z:
            for name, src in r.package.manifest():
                expected = Path(src).read_bytes()
                if name in paths:
                    expected = expected.replace(r.package.version().encode(), target_version.encode())
                self.assertEqual(z.read(name), expected)
        asset = json.loads(target.with_name("release.json").read_text())["releases"][0]
        self.assertEqual(asset["filename"], f"HIVEFarm-{target_version}-forever.zip")
        self.assertEqual(target.with_name(asset["filename"]).read_bytes(), target.read_bytes())
        self.assertEqual(asset["metadata"], [{"flavor": "forever", "interface": 16001}])

    def test_unrelated_or_unapproved_version_cannot_reach_the_network(self):
        with self.assertRaises(SystemExit):
            r.main(["8.8.8", "--dry-run"])
        with self.assertRaises(SystemExit):
            r.main(["8.8.8", "--wowup"])
        self.key.assert_not_called()
        self.request.assert_not_called()
        self.run.assert_not_called()

    def test_topics_are_additive_and_existing_homepage_stays(self):
        info = json.loads((ROOT / "docs/curseforge/project.json").read_text())
        current = {"full_name": r.REPO, "private": False, "homepage": "existing", "topics": ["lua", "keep"]}
        opts = r.github_plan(info, current)
        self.assertIn("wow-auction-economy", opts)
        self.assertNotIn("lua", opts)
        self.assertNotIn("--homepage", opts)
        self.assertNotIn("--remove-topic", opts)
        current["private"] = True
        with self.assertRaises(SystemExit):
            r.github_plan(info, current)

    def test_git_host_release_reuses_verified_tag_and_never_touches_curseforge(self):
        r.publish_github("1.0.0", Path("HIVEFarm-1.0.0-forever.zip"), Path("release.json"), "notes", [])
        command = self.run.call_args.args[0]
        self.assertEqual(command[:4], ["gh", "release", "create", "v1.0.0"])
        self.assertIn("--verify-tag", command)
        self.assertEqual([arg for arg in command if arg.endswith(".zip")], ["HIVEFarm-1.0.0-forever.zip"])
        self.assertIn("release.json", command)
        self.post.assert_not_called()
        self.key.assert_not_called()
        self.git.side_effect = ["other\trefs/tags/v1.0.0", "abc"]
        with self.assertRaises(SystemExit):
            r.publish_github("1.0.0", Path("archive.zip"), Path("release.json"), "", [])
        self.run.assert_called_once()


if __name__ == "__main__":
    unittest.main()
