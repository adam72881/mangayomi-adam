#!/usr/bin/env python3
"""Update the SideStore apps.json without dropping earlier releases.

Usage:
  update_sidestore_apps.py already APPS_JSON VERSION BUILD
  update_sidestore_apps.py publish APPS_JSON VERSION BUILD DATE SIZE DOWNLOAD_URL
"""

import json
import os
import sys

BUNDLE_ID = "com.kodjodevf.mangayomi"
ICON_URL = "https://raw.githubusercontent.com/adam72881/mangayomi-adam-releases/main/icon.png"
SOURCE_URL = "https://raw.githubusercontent.com/adam72881/mangayomi-adam-releases/main/apps.json"


def _same_release(item, version, build):
    return str(item.get("version", "")) == version and str(item.get("buildVersion", "")) == build


def _load(path):
    if not os.path.exists(path):
        return {
            "name": "Mangayomi Adam",
            "identifier": "com.adam72881.mangayomi.source",
            "sourceURL": SOURCE_URL,
            "iconURL": ICON_URL,
            "apps": [],
            "news": [],
        }
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        raise SystemExit("apps.json must be a JSON object")
    return data


def _app(data):
    apps = data.setdefault("apps", [])
    if not isinstance(apps, list):
        raise SystemExit("apps.json apps must be a list")
    for item in apps:
        if isinstance(item, dict) and item.get("bundleIdentifier") == BUNDLE_ID:
            return item
    app = {
        "name": "Mangayomi",
        "bundleIdentifier": BUNDLE_ID,
        "developerName": "Adam",
        "subtitle": "Versione personale",
        "localizedDescription": "Mangayomi personale di Adam.",
        "iconURL": ICON_URL,
    }
    apps.append(app)
    return app


def _history(app):
    versions = [item for item in (app.get("versions") or []) if isinstance(item, dict)]
    current_version = str(app.get("version") or "")
    current_build = str(app.get("buildVersion") or "")
    if current_version and current_build and not any(
        _same_release(item, current_version, current_build) for item in versions
    ):
        kept = {
            "version": current_version,
            "buildVersion": current_build,
            "date": app.get("versionDate") or app.get("date") or "",
            "localizedDescription": app.get("versionDescription")
            or app.get("localizedDescription")
            or "",
            "downloadURL": app.get("downloadURL") or "",
            "size": app.get("size") or 0,
        }
        if app.get("minOSVersion"):
            kept["minOSVersion"] = app["minOSVersion"]
        versions.append(kept)
    return versions


def already_published(path, version, build):
    if not os.path.exists(path):
        return False
    data = _load(path)
    for item in data.get("apps") or []:
        if not isinstance(item, dict) or item.get("bundleIdentifier") != BUNDLE_ID:
            continue
        if _same_release(item, version, build):
            return True
        for entry in item.get("versions") or []:
            if isinstance(entry, dict) and _same_release(entry, version, build):
                return True
    return False


def publish(path, version, build, date, size, url):
    data = _load(path)
    app = _app(data)
    versions = [
        item
        for item in _history(app)
        if not _same_release(item, version, build)
    ]
    previous = versions[0] if versions else {}
    entry = {
        "version": version,
        "buildVersion": build,
        "date": date,
        "localizedDescription": "Versione %s, build %s." % (version, build),
        "downloadURL": url,
        "size": int(size),
        "minOSVersion": previous.get("minOSVersion") or app.get("minOSVersion") or "15.0",
    }
    versions.insert(0, entry)
    app["iconURL"] = ICON_URL
    app["version"] = version
    app["buildVersion"] = build
    app["versionDate"] = date
    app["downloadURL"] = url
    app["size"] = int(size)
    app["versions"] = versions
    data.setdefault("iconURL", ICON_URL)
    data.setdefault("sourceURL", SOURCE_URL)
    data.setdefault("news", [])
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(data, handle, indent=2, ensure_ascii=False)
        handle.write("\n")


def main(argv):
    if len(argv) < 2:
        raise SystemExit(__doc__)
    command = argv[1]
    if command == "already" and len(argv) == 5:
        print("yes" if already_published(argv[2], argv[3], argv[4]) else "no")
        return
    if command == "publish" and len(argv) == 8:
        publish(argv[2], argv[3], argv[4], argv[5], argv[6], argv[7])
        return
    raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
