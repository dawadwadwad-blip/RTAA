#!/usr/bin/env python3
"""Lightweight validator for the First in Dright PR asset content pack."""

import argparse
import json
import sys
from pathlib import Path


REQUIRED_FIELDS = {
    "slogans": ["id", "text", "category"],
    "event_signage": ["id", "text", "location", "status"],
    "press_releases": ["id", "headline", "body", "date", "status"],
    "countdown_announcements": ["id", "text", "category"],
}


def load(path: Path) -> dict:
    with path.open("r", encoding="utf-8") as fh:
        return json.load(fh)


def collect_items(data: dict):
    content = data.get("content", {})
    items = []
    # slogans
    for item in content.get("slogans", []):
        items.append(("slogans", item))
    # event_signage
    for item in content.get("event_signage", []):
        items.append(("event_signage", item))
    # press_releases
    for item in content.get("press_releases", []):
        items.append(("press_releases", item))
    # countdown
    for item in content.get("countdown_announcements", []):
        items.append(("countdown_announcements", item))
    # headlines (all groups)
    headlines = content.get("headlines", {})
    if isinstance(headlines, dict):
        for group, group_items in headlines.items():
            if isinstance(group_items, list):
                for item in group_items:
                    items.append((f"headlines.{group}", item))
    return items


def validate(data: dict) -> list[str]:
    errors = []
    content = data.get("content")
    if not isinstance(content, dict):
        return ["Missing 'content' object"]

    # check required sections
    for section in REQUIRED_FIELDS:
        if section not in content:
            errors.append(f"Missing section: {section}")
    if "headlines" not in content:
        errors.append("Missing section: headlines")
    else:
        headlines = content.get("headlines", {})
        for required_group in ("success", "failure"):
            if required_group not in headlines:
                errors.append(f"Missing headlines group: {required_group}")

    # check each section's required fields
    for section, fields in REQUIRED_FIELDS.items():
        for idx, item in enumerate(content.get(section, [])):
            for field in fields:
                if field not in item:
                    errors.append(f"{section}[{idx}] missing field: {field}")
                elif item.get(field) is None or (isinstance(item.get(field), str) and not item[field].strip()):
                    errors.append(f"{section}[{idx}] empty field: {field}")

    # headlines: all groups (success, failure, building_damage, ...)
    headlines = content.get("headlines", {})
    if not isinstance(headlines, dict):
        errors.append("'headlines' must be an object")
        headlines = {}
    for group, items in headlines.items():
        if not isinstance(items, list):
            errors.append(f"headlines.{group} must be a list")
            continue
        for idx, item in enumerate(items):
            if "id" not in item:
                errors.append(f"headlines.{group}[{idx}] missing field: id")
            elif item.get("id") is None or (isinstance(item.get("id"), str) and not item["id"].strip()):
                errors.append(f"headlines.{group}[{idx}] empty field: id")
            if "text" not in item:
                errors.append(f"headlines.{group}[{idx}] missing field: text")
            elif not str(item.get("text", "")).strip():
                errors.append(f"headlines.{group}[{idx}] empty field: text")

    # unique IDs across all items
    ids = []
    for section, item in collect_items(data):
        if "id" in item:
            ids.append(item["id"])
    seen = set()
    for iid in ids:
        if iid in seen:
            errors.append(f"Duplicate content id: {iid}")
        seen.add(iid)

    return errors


def main():
    parser = argparse.ArgumentParser(description="Validate PR asset content pack")
    parser.add_argument("path", nargs="?", default="data/pr_assets.json", help="Path to JSON file")
    args = parser.parse_args()

    path = Path(args.path)
    if not path.exists():
        print(f"File not found: {path}", file=sys.stderr)
        return 1

    try:
        data = load(path)
    except json.JSONDecodeError as exc:
        print(f"Invalid JSON: {exc}", file=sys.stderr)
        return 1

    errors = validate(data)
    if errors:
        for e in errors:
            print(e, file=sys.stderr)
        return 1
    print("Validation passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
