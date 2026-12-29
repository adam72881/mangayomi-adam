#!/usr/bin/env python3
"""The publish step must prepend a build and keep the hand-published history."""

import json
import os
import subprocess
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SCRIPT = os.path.join(ROOT, ".github", "scripts", "update_sidestore_apps.py")

PUBLISHED = {
    "name": "Mangayomi Adam",
    "identifier": "com.adam72881.mangayomi.source",
    "sourceURL": "https://raw.githubusercontent.com/adam72881/mangayomi-adam-releases/main/apps.json",
    "iconURL": "https://raw.githubusercontent.com/adam72881/mangayomi-adam-releases/main/icon.png",
    "apps": [
        {
            "name": "Mangayomi",
            "bundleIdentifier": "com.kodjodevf.mangayomi",
            "developerName": "Adam",
            "subtitle": "Versione personale",
            "localizedDescription": "Mangayomi personale di Adam.",
            "iconURL": "https://raw.githubusercontent.com/adam72881/mangayomi-adam-releases/main/icon.png",
            "version": "0.9.98",
            "buildVersion": "134",
            "versionDate": "2026-12-29",
            "downloadURL": "https://github.com/adam72881/mangayomi-adam-releases/releases/download/v0.9.98-134/Mangayomi-0.9.98-134.ipa",
            "size": 115476491,
            "versions": [
                {
                    "version": "0.9.98",
                    "buildVersion": "134",
                    "date": "2026-12-29",
                    "localizedDescription": "Build 134 di prova.",
                    "downloadURL": "https://github.com/adam72881/mangayomi-adam-releases/releases/download/v0.9.98-134/Mangayomi-0.9.98-134.ipa",
                    "size": 115476491,
                    "minOSVersion": "15.0",
                }
            ],
        }
    ],
    "news": [],
}


def run(args):
    return subprocess.check_output(["python3", SCRIPT, *args], text=True).strip()


class UpdateSidestoreAppsTest(unittest.TestCase):
    def test_publish_prepends_135_and_keeps_134(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "apps.json")
            with open(path, "w", encoding="utf-8") as handle:
                json.dump(PUBLISHED, handle)
            self.assertEqual(run(["already", path, "0.9.98", "135"]), "no")
            self.assertEqual(run(["already", path, "0.9.98", "134"]), "yes")
            run([
                "publish",
                path,
                "0.9.98",
                "135",
                "2026-12-30",
                "120000000",
                "https://github.com/adam72881/mangayomi-adam-releases/releases/download/v0.9.98-135/Mangayomi-0.9.98-135.ipa",
            ])
            with open(path, encoding="utf-8") as handle:
                data = json.load(handle)
            app = data["apps"][0]
            self.assertEqual(data["identifier"], "com.adam72881.mangayomi.source")
            self.assertEqual(data["name"], "Mangayomi Adam")
            self.assertEqual(app["developerName"], "Adam")
            self.assertEqual(app["subtitle"], "Versione personale")
            self.assertEqual(app["localizedDescription"], "Mangayomi personale di Adam.")
            self.assertEqual(app["version"], "0.9.98")
            self.assertEqual(app["buildVersion"], "135")
            self.assertEqual(app["versionDate"], "2026-12-30")
            self.assertEqual(app["size"], 120000000)
            self.assertEqual(
                [item["buildVersion"] for item in app["versions"]],
                ["135", "134"],
            )
            self.assertEqual(app["versions"][0]["minOSVersion"], "15.0")
            self.assertEqual(app["versions"][1]["localizedDescription"], "Build 134 di prova.")
            self.assertEqual(app["versions"][1]["size"], 115476491)
            self.assertEqual(run(["already", path, "0.9.98", "135"]), "yes")

    def test_top_level_release_is_kept_when_versions_is_missing(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "apps.json")
            legacy = json.loads(json.dumps(PUBLISHED))
            del legacy["apps"][0]["versions"]
            with open(path, "w", encoding="utf-8") as handle:
                json.dump(legacy, handle)
            run([
                "publish",
                path,
                "0.9.98",
                "135",
                "2026-12-30",
                "120000000",
                "https://example.test/Mangayomi-0.9.98-135.ipa",
            ])
            with open(path, encoding="utf-8") as handle:
                app = json.load(handle)["apps"][0]
            self.assertEqual(
                [item["buildVersion"] for item in app["versions"]],
                ["135", "134"],
            )
            self.assertEqual(
                app["versions"][1]["downloadURL"],
                PUBLISHED["apps"][0]["downloadURL"],
            )


if __name__ == "__main__":
    unittest.main()
