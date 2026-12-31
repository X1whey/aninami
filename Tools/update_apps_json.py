#!/usr/bin/env python3
"""Update apps.json (AltStore / LiveContainer source) for a new Aninami build.

Usage: python3 Tools/update_apps_json.py <version> <ipa-path> <apps.json> [build-number]
"""
import datetime
import json
import os
import sys

BUNDLE_ID = "io.github.x1whey.aninami"
DOWNLOAD_URL = "https://github.com/X1whey/anixart/releases/latest/download/Aninami.ipa"


def main():
    if len(sys.argv) < 4:
        print("usage: update_apps_json.py <version> <ipa> <apps.json> [build]")
        return 1
    version = sys.argv[1]
    ipa_path = sys.argv[2]
    out_path = sys.argv[3]
    build = sys.argv[4] if len(sys.argv) > 4 else version

    size = os.path.getsize(ipa_path)
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    old_versions = []
    if os.path.exists(out_path):
        try:
            with open(out_path, "r", encoding="utf-8") as f:
                data = json.load(f)
            apps = data.get("apps") or []
            if apps:
                old_versions = [v for v in (apps[0].get("versions") or []) if v.get("downloadURL", "").endswith("Aninami.ipa")]
        except Exception:
            old_versions = []

    new_version = {
        "version": version,
        "date": now,
        "localizedDescription": f"Сборка {build} от {now[:10]}",
        "downloadURL": DOWNLOAD_URL,
        "size": size,
    }
    versions = [new_version] + [v for v in old_versions if v.get("version") != version][:9]

    source = {
        "name": "Aninami",
        "identifier": "io.github.x1whey.aninami.source",
        "subtitle": "Аниме-каталог (Aninami)",
        "description": "Aninami — нативный клиент каталога аниме для iPhone со встроенным плеером.",
        "website": "https://github.com/X1whey/anixart",
        "tintColor": "#F04E5C",
        "apps": [
            {
                "name": "Aninami",
                "bundleIdentifier": BUNDLE_ID,
                "developerName": "X1whey",
                "subtitle": "Аниме-каталог и плеер",
                "localizedDescription": "Aninami: каталог аниме, поиск, страницы релизов, озвучки, серии, избранное, история и встроенный плеер на Liquid Glass.",
                "tintColor": "#F04E5C",
                "category": "entertainment",
                "versions": versions,
            }
        ],
    }

    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(source, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"updated {out_path}: version {version}, size {size}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
