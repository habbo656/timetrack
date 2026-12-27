#!/usr/bin/env python3
"""Fail when a text of the app has no German translation.

Checks App/Localizable.xcstrings for keys without a complete German translation, and the texts the compiler
found in the code of the app and the widgets (.stringsdata files of a build) for keys the catalog lacks:
xcodebuild does not add them, so they would silently stay English. Build the app first.
Usage: check-translations.py [<derived data path>, default: build]
"""
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
derived_data = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else root / "build"
catalog_path = "App/Localizable.xcstrings"
errors = []


def string_units(node):
    """All texts of a localization, also those within plural variations and substitutions."""
    if isinstance(node, dict):
        for name, value in node.items():
            if name == "stringUnit":
                yield value
            else:
                yield from string_units(value)


catalog = json.loads((root / catalog_path).read_text())["strings"]
for key, entry in catalog.items():
    if entry.get("shouldTranslate") is False:
        continue
    units = list(string_units(entry.get("localizations", {}).get("de", {})))
    if not units or any(unit["state"] != "translated" or not unit["value"] for unit in units):
        errors.append((catalog_path, 1, f'No German translation: "{key}"'))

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
print(f"All {len(catalog)} texts have a German translation.")
