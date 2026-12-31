#!/usr/bin/env python3
"""Fail when a text of the app has no German translation.

Checks App/Localizable.xcstrings and App/InfoPlist.xcstrings for keys without a complete German translation, and for
keys they lack, which would silently stay English: the texts the compiler found in the code of the app and the
widgets (.stringsdata files of a build), since xcodebuild does not add them, and the usage descriptions in project.yml,
which macOS shows when it asks for a permission. Build the app first.
Usage: check-translations.py [<derived data path>, default: build]
"""
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
derived_data = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else root / "build"
catalog_path = "App/Localizable.xcstrings"
info_path = "App/InfoPlist.xcstrings"
errors = []


def string_units(node):
    """All texts of a localization, also those within plural variations and substitutions."""
    if isinstance(node, dict):
        for name, value in node.items():
            if name == "stringUnit":
                yield value
            else:
                yield from string_units(value)


def read_catalog(path):
    """The catalog's texts; reports those without a complete German translation."""
    texts = json.loads((root / path).read_text())["strings"]
    for key, entry in texts.items():
        if entry.get("shouldTranslate") is False:
            continue
        units = list(string_units(entry.get("localizations", {}).get("de", {})))
        if not units or any(unit["state"] != "translated" or not unit["value"] for unit in units):
            errors.append((path, 1, f'No German translation: "{key}"'))
    return texts


catalog = read_catalog(catalog_path)
info = read_catalog(info_path)
for number, line in enumerate((root / "project.yml").read_text().splitlines(), 1):
    usage = re.match(r"\s*(NS\w+UsageDescription):", line)
    if usage and usage[1] not in info:
        errors.append(("project.yml", number, f'Not in {info_path}: "{usage[1]}"'))

used = set()
for target in ("Timetrack", "TimetrackWidgets"):
    files = list(derived_data.glob(f"Build/Intermediates.noindex/Timetrack.build/Debug/{target}.build/**/*.stringsdata"))
    if not files:
        sys.exit(f"::error::No .stringsdata files of {target} in {derived_data}. Build the app (Debug) first.")
    for file in files:
        data = json.loads(file.read_text())
        source = Path(data.get("source", ""))
        # An incremental build keeps the files of deleted sources.
        if not source.is_file():
            continue
        for entry in data["tables"].get("Localizable", []):
            key = entry["key"]
            if key not in catalog and key not in used:
                name = source.relative_to(root) if source.is_relative_to(root) else source
                errors.append((name, entry["location"]["startingLine"], f'Not in {catalog_path}: "{key}"'))
            used.add(key)

for path, line, message in errors:
    # One line per annotation: GitHub needs line breaks and percent signs escaped.
    message = message.replace("%", "%25").replace("\n", "%0A")
    print(f"::error file={path},line={line}::{message}")
for key in sorted(catalog.keys() - used):
    print(f"Note: no longer used in the code: {key!r}")
if errors:
    sys.exit(1)
print(f"All {len(catalog) + len(info)} texts have a German translation.")
