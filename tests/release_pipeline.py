"""Offline release rehearsal. No network, credentials, tags or uploads."""
from contextlib import redirect_stdout
from email.parser import BytesParser
from hashlib import sha256
from io import StringIO
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import release as r

DATA = b"PK\x00\xff\r\n"
SHA = "a" * 40
NAME = "Leyliner-1.0.2-forever.zip"
NOTES = "## Leyliner 1.0.2\n\nExample change.\n"
ROW = dict(gameVersionTypeID=88568, name="1.60.1", id=123)
ENV = dict(GITHUB_REPOSITORY="flowgon/Leyliner", GITHUB_REF="refs/heads/main",
           GITHUB_SHA=SHA, GITHUB_ACTOR="flowgon", GITHUB_TRIGGERING_ACTOR="flowgon",
           GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_RUN_ATTEMPT="1", MODE="publish",
           VERSION_INPUT="1.0.2", EXPECTED_SHA256=sha256(DATA).hexdigest(),
           CF_API_TOKEN="fixture", GH_TOKEN="fixture")


class Pipeline(unittest.TestCase):
    def setUp(self):
        self.writes = []
        self.rows = [ROW]
        self.head = SHA
        self.tag = None
        self.digest = "sha256:" + ENV["EXPECTED_SHA256"]
        self.latest = "v1.0.1"

    def api(self, host, path, **params):
        if "body" in params:
            self.writes.append((host, path, params))
            return [{}, {"id": 42}, {"digest": self.digest, "name": NAME},
                    {"draft": False, "tag_name": "v1.0.2"}, {"id": 1234}][len(self.writes)-1]
        return {"/api/game/wow/versions": self.rows,
                r.BASE + "/releases/latest": {"tag_name": self.latest},
                r.BASE + "/git/ref/tags/v1.0.2": self.tag,
                r.BASE + "/git/ref/heads/main": {"object": {"sha": self.head}}}[path]

    def simulate(self, **env):
        with redirect_stdout(StringIO()):
            r.publish("1.0.2", NAME, DATA, NOTES, ENV | env, self.api)

    def test_delivery(self):
        self.simulate()
        tag, draft, asset, publish, upload = self.writes
        self.assertEqual(tag[2]["body"], {"ref": "refs/tags/v1.0.2", "sha": SHA})
        self.assertTrue(draft[2]["body"]["draft"])
        self.assertEqual(asset[2]["body"], DATA)
        self.assertEqual(publish[2]["method"], "PATCH")
        self.assertEqual(upload[:2], ("wow.curseforge.com", "/api/projects/1907004/upload-file"))
        form = BytesParser().parsebytes(("Content-Type: " + upload[2]["content"] +
                                         "\r\n\r\n").encode() + upload[2]["body"])
        metadata, file = form.get_payload()
        self.assertEqual(file.get_filename(), NAME)
        self.assertEqual(file.get_payload(decode=True), DATA)
        self.assertEqual(json.loads(metadata.get_payload()), dict(
            gameVersions=[123], releaseType="release", isMarkedForManualRelease=False,
            displayName="Leyliner 1.0.2 — WoW Forever", changelog=NOTES, changelogType="markdown"))

    def test_guards(self):
        for key in ENV.keys() - {"GITHUB_SHA"}:
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.simulate(**{key: ""})
        with self.assertRaises(ValueError):
            r.publish("1.0.1", NAME, DATA, NOTES, ENV | {"VERSION_INPUT": "1.0.1"}, self.api)
        self.assertFalse(self.writes)

    def test_preflight(self):
        for key, value in [("rows", []), ("rows", [ROW, ROW]),
                           ("rows", [ROW | {"name": "1.60.2"}]),
                           ("rows", [ROW | {"gameVersionTypeID": 517}]),
                           ("latest", "v1.0.10"), ("tag", {}), ("head", "old")]:
            with patch.object(self, key, value), self.assertRaises(ValueError):
                self.simulate()
        self.assertFalse(self.writes)

    def test_mismatch_leaves_draft(self):
        self.digest = "wrong"
        with self.assertRaises(ValueError):
            self.simulate()
        self.assertEqual(len(self.writes), 3)

    def test_no_retry_after_timeout(self):
        real = self.api

        def timeout(host, path, **params):
            result = real(host, path, **params)
            if path.endswith("upload-file"):
                raise TimeoutError
            return result

        with patch.object(self, "api", timeout), self.assertRaises(TimeoutError):
            self.simulate()
        self.assertEqual(len(self.writes), 5)

    def test_transport(self):
        with patch.object(r, "HTTPSConnection") as https, patch.dict(r.os.environ, {
                "GH_TOKEN": "github-fixture", "CF_API_TOKEN": "cf-fixture"}):
            conn = https.return_value
            response = conn.getresponse.return_value
            response.status = 302
            with self.assertRaisesRegex(ValueError, "HTTP 302"):
                r.request(r.CURSE, "/api/game/wow/versions")
            self.assertEqual(conn.request.call_count, 1)
            headers = conn.request.call_args.args[3]
            self.assertEqual(headers["X-Api-Token"], "cf-fixture")
            self.assertNotIn("Authorization", headers)
            response.status = 200
            response.read.return_value = b'{"draft":false}'
            r.request(r.GITHUB, "/test", body={"draft": False}, method="PATCH")
            method, _, body, headers = conn.request.call_args.args
            self.assertEqual(method, "PATCH")
            self.assertEqual(json.loads(body), {"draft": False})
            self.assertNotIn("X-Api-Token", headers)
            self.assertEqual(headers["Authorization"], "Bearer github-fixture")
            with self.assertRaises(ValueError):
                r.request("example.invalid", "/test")

    def test_notes(self):
        text = "# Log\n## Unreleased\ninternal\n## 1.0.2\nExample change.\n## 1.0.1\nold"
        self.assertEqual(r.notes_for(text, "1.0.2"), NOTES)
        for bad in [text + "\n## 1.0.2\nduplicate", "## 1.0.2\n", "## 1.0.1\nold"]:
            with self.assertRaises(ValueError):
                r.notes_for(bad, "1.0.2")


if __name__ == "__main__":
    with patch.object(r, "HTTPSConnection", side_effect=AssertionError("network disabled")):
        unittest.main()
