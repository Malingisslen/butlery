"""Runs patch_live_files.py against a recorded live version, with no network.

Run: python3 tools/hosting/patch_live_files_test.py
"""

import contextlib
import copy
import io
import json
import os
import re
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

import patch_live_files as script  # noqa: E402

LIVE = "sites/test-site/versions/live"
CLONE = "sites/test-site/versions/clone"
OLD_REDIRECT = {"glob": "/old", "location": "/new", "statusCode": 301}
NEW_REDIRECT = {
    "regex": "^/s/[A-Za-z0-9]{22}$",
    "location": "https://butlery.se/",
    "statusCode": 302,
}
LIVE_CONFIG = {
    "headers": [{"glob": "**", "headers": {"X-Live": "kept"}}],
    "rewrites": [{"glob": "**", "path": "/index.html"}],
    "redirects": [OLD_REDIRECT],
    "cleanUrls": True,
}


class FakeHosting:
    def __init__(self, config):
        self.config = config
        self.calls = []

    def __call__(self, token, method, url, body=None, raw=None, content_type=None):
        self.calls.append((method, url.removeprefix(script.API + "/"), copy.deepcopy(body)))
        if url.endswith("releases?pageSize=1"):
            version = {"name": LIVE, "config": copy.deepcopy(self.config)}
            return {"releases": [{"version": version}]}
        if url.endswith("versions:clone"):
            return {"done": True, "response": {"name": CLONE}}
        return {}


class PatchLiveFilesTest(unittest.TestCase):
    def setUp(self):
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(ROOT)

    def run_script(self, *args, config=LIVE_CONFIG):
        hosting = FakeHosting(config)
        out = io.StringIO()
        with mock.patch.object(script, "call", hosting), mock.patch.object(
            script, "access_token", return_value="token"
        ), mock.patch.object(
            script.urllib.request, "urlopen", side_effect=AssertionError("network")
        ), mock.patch.object(
            sys, "argv", ["patch_live_files.py", "--site", "test-site", *args]
        ), contextlib.redirect_stdout(out):
            script.main()
        return hosting.calls, out.getvalue()

    def test_replaces_only_the_redirects(self):
        calls, _ = self.run_script("--redirects-from-target", "app")
        self.assertEqual(
            calls,
            [
                ("GET", "sites/test-site/releases?pageSize=1", None),
                (
                    "POST",
                    "sites/test-site/versions:clone",
                    {"sourceVersion": LIVE, "finalize": False},
                ),
                (
                    "PATCH",
                    f"{CLONE}?update_mask=config",
                    {"config": {**LIVE_CONFIG, "redirects": [NEW_REDIRECT]}},
                ),
                ("PATCH", f"{CLONE}?update_mask=status", {"status": "FINALIZED"}),
                ("POST", f"sites/test-site/releases?versionName={CLONE}", {}),
            ],
        )

    def test_dry_run_only_reads_and_shows_both_sides(self):
        calls, out = self.run_script("--dry-run", "--redirects-from-target", "app")
        self.assertEqual([method for method, _, _ in calls], ["GET"])
        self.assertIn("  - " + json.dumps(OLD_REDIRECT, sort_keys=True), out)
        self.assertIn("  + " + json.dumps(NEW_REDIRECT, sort_keys=True), out)

    def test_a_site_without_redirects_or_with_the_same_ones(self):
        without = {k: v for k, v in LIVE_CONFIG.items() if k != "redirects"}
        _, out = self.run_script("--dry-run", "--redirects-from-target", "app", config=without)
        self.assertIn("  + ", out)
        self.assertNotIn("  - ", out)
        same = {**LIVE_CONFIG, "redirects": [NEW_REDIRECT]}
        _, out = self.run_script("--dry-run", "--redirects-from-target", "app", config=same)
        self.assertIn("redirects already as in firebase.json", out)

    def test_replacing_files_leaves_the_config_alone(self):
        with tempfile.NamedTemporaryFile() as local:
            calls, _ = self.run_script(f"/x.txt={local.name}")
        self.assertFalse([url for _, url, _ in calls if "update_mask=config" in url])

    def test_replacing_headers_keeps_the_live_redirects(self):
        calls, _ = self.run_script("--headers-from-target", "app")
        sent = next(body for _, url, body in calls if "update_mask=config" in url)["config"]
        self.assertEqual(sent["redirects"], [OLD_REDIRECT])
        self.assertEqual(sent["rewrites"], LIVE_CONFIG["rewrites"])
        self.assertNotEqual(sent["headers"], LIVE_CONFIG["headers"])

    def test_refuses_a_target_without_redirects(self):
        for target in ("admin", "nope"):
            with self.assertRaises(SystemExit):
                self.run_script("--redirects-from-target", target)

    def test_only_the_long_link_code_is_redirected(self):
        [rule] = script.hosting_target("app")["redirects"]
        self.assertEqual(script.api_redirect(rule), NEW_REDIRECT)
        self.assertTrue(re.search(rule["regex"], "/s/" + "aB3" * 7 + "x"))
        for path in (
            "/",
            "/s/" + "a" * 8,
            "/s/" + "a" * 21,
            "/s/" + "a" * 23,
            "/s/" + "a" * 22 + "/bild",
            "/r/" + "a" * 22,
            "/invite/" + "a" * 22,
            "/.well-known/assetlinks.json",
            "/.well-known/apple-app-site-association",
        ):
            self.assertIsNone(re.search(rule["regex"], path), path)


if __name__ == "__main__":
    unittest.main()
