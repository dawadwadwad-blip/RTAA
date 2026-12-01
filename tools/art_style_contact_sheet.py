"""Assemble the art-style comparison contact sheet from gauntlet captures.

    python tools/art_style_contact_sheet.py --gauntlet outputs/art_style/gauntlet-10

Writes `contact_walk.png` and `contact_drive.png`: one row per view, one column
per variant, plus a difference panel against variant A. Pure standard library,
same PNG helpers as the facade stylizer.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import stylize_facade  # noqa: E402

ORDER = ('A', 'B', 'C', 'D')
SCALE = 2  # store every sheet pixel at half resolution to keep files small


def downscale(surface: stylize_facade.Surface, factor: int) -> stylize_facade.Surface:
    width = surface.width // factor
    height = surface.height // factor
    result = stylize_facade.Surface(width, height, bytearray(width * height * 3))
    for y in range(height):
        for x in range(width):
            total = [0, 0, 0]
            for dy in range(factor):
                for dx in range(factor):
                    color = surface.pixel(x * factor + dx, y * factor + dy)
                    for channel in range(3):
                        total[channel] += color[channel]
            count = factor * factor
            result.put(x, y, (total[0] // count, total[1] // count, total[2] // count))
    return result


def difference(a: stylize_facade.Surface, b: stylize_facade.Surface) -> stylize_facade.Surface:
    result = stylize_facade.Surface(a.width, a.height, bytearray(a.width * a.height * 3))
    for y in range(a.height):
        for x in range(a.width):
            left = a.pixel(x, y)
            right = b.pixel(x, y)
            # Amplify the delta so structural changes are visible at a glance.
            result.put(x, y, tuple(min(255, abs(left[c] - right[c]) * 4) for c in range(3)))
    return result


def tile(rows: list[list[stylize_facade.Surface]], gap: int = 6) -> stylize_facade.Surface:
    width = max(sum(cell.width for cell in row) + gap * (len(row) - 1) for row in rows)
    height = sum(row[0].height for row in rows) + gap * (len(rows) - 1)
    sheet = stylize_facade.Surface(width, height, bytearray(width * height * 3))
    for y in range(height):
        for x in range(width):
            sheet.put(x, y, (24, 22, 26))
    offset_y = 0
    for row in rows:
        offset_x = 0
        for cell in row:
            for y in range(cell.height):
                base = ((offset_y + y) * width + offset_x) * 3
                source = y * cell.width * 3
                sheet.pixels[base:base + cell.width * 3] = cell.pixels[source:source + cell.width * 3]
            offset_x += cell.width + gap
        offset_y += row[0].height + gap
    return sheet


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--gauntlet', type=Path, required=True)
    arguments = parser.parse_args(argv)
    folder = arguments.gauntlet
    report = json.loads((folder / 'report.json').read_text(encoding='utf-8'))
    written = []
    for view in ('WalkView', 'DriveView'):
        shots = {}
        for variant in ORDER:
            path = folder / f'{variant}_{view}.png'
            if not path.is_file():
                print(f'art_style_contact_sheet: missing {path}', file=sys.stderr)
                return 1
            shots[variant] = downscale(stylize_facade.read_png(path), SCALE)
        row = [shots[variant] for variant in ORDER]
        row.append(difference(shots['A'], shots['D']))
        sheet = tile([row])
        target = folder / f'contact_{view.lower()}.png'
        stylize_facade.write_png(target, sheet)
        written.append(target.name)
    print(json.dumps({'sheet': written, 'variants': list(ORDER), 'diff_panel': 'D vs A, amplified x4',
                      'source': report.get('schema')}, separators=(',', ':')))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
