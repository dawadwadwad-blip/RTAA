#!/usr/bin/env python3
"""Validate the Earl's Mustard brand kit SVG assets."""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

HERE = Path(__file__).resolve().parent

EXPECTED_SIZES = {
    "logo.svg": (256, 256),
    "innovation-campus-sign.svg": (512, 128),
    "event-banner.svg": (800, 200),
    "sponsor-decal.svg": (256, 128),
    "promotional-poster.svg": (600, 900),
    "preview-sheet.svg": (800, 600),
}

SVG_NS = "{http://www.w3.org/2000/svg}"


def validate(path: Path, expected_size):
    errors = []
    try:
        tree = ET.parse(path)
    except ET.ParseError as exc:
        return ["XML parse error: %s" % exc]
    root = tree.getroot()
    if root.tag != SVG_NS + "svg":
        errors.append("root element is not <svg>")
    width = root.attrib.get("width")
    height = root.attrib.get("height")
    if width is None or height is None:
        errors.append("missing width or height attribute")
    else:
        try:
            actual = (int(float(width)), int(float(height)))
        except ValueError:
            errors.append("non-numeric width or height: %s x %s" % (width, height))
        else:
            if actual != expected_size:
                errors.append("size %dx%d, expected %dx%d" % (actual[0], actual[1], *expected_size))
    return errors


def main():
    failed = False
    for name, expected_size in EXPECTED_SIZES.items():
        path = HERE / name
        if not path.is_file():
            print("FAIL %s: missing" % name)
            failed = True
            continue
        errors = validate(path, expected_size)
        if errors:
            failed = True
            for error in errors:
                print("FAIL %s: %s" % (name, error))
        else:
            print("OK   %s %dx%d" % (name, *expected_size))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
