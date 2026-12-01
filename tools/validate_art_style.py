"""Validate the RVA art-style profiles and gauntlet evidence.

Two independent checks so the artistic system cannot silently drift:

    python tools/validate_art_style.py --profiles godot/station_trial/art_style/profiles.json
    python tools/validate_art_style.py --gauntlet outputs/art_style/gauntlet-2/report.json

Exit 0 means the artifact satisfies its contract. It never means the art looks
good: attraction, humour and Richmond recognizability need human review.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

PROFILE_SCHEMA = 'rva-art-style/1'
GAUNTLET_SCHEMA = 'rva-art-style-gauntlet/1'
VARIANTS = ('A', 'B', 'C', 'D')
NUMERIC_UNIFORMS = ('bands', 'band_softness', 'shade_floor', 'light_energy', 'posterize',
                    'saturation', 'halftone_px', 'halftone_depth', 'grain', 'paper_mix',
                    'line_strength', 'ambient_lift', 'flat_value')
COLOR_UNIFORMS = ('shadow_tint', 'light_tint')


class Failures(list):
    def check(self, condition: bool, message: str) -> bool:
        if not condition:
            self.append(message)
        return condition


def validate_profiles(document: dict, problems: Failures) -> dict:
    counts = {}
    problems.check(document.get('schema') == PROFILE_SCHEMA, f'profile schema must be {PROFILE_SCHEMA}')
    variants = document.get('variants')
    if not problems.check(isinstance(variants, dict), 'variants must be an object'):
        return counts
    counts['variants'] = len(variants)
    for name in VARIANTS:
        entry = variants.get(name)
        if not problems.check(isinstance(entry, dict), f'variant {name} is missing'):
            continue
        problems.check(isinstance(entry.get('label'), str) and entry['label'], f'variant {name} needs a label')
        problems.check(isinstance(entry.get('enabled'), bool), f'variant {name} needs a boolean enabled flag')
        uniforms = entry.get('uniforms')
        if not problems.check(isinstance(uniforms, dict), f'variant {name} needs a uniforms object'):
            continue
        counts[f'{name}_uniforms'] = len(uniforms)
        for key, value in uniforms.items():
            if key in COLOR_UNIFORMS or key.endswith('_tint'):
                if not problems.check(isinstance(value, list) and len(value) == 4,
                                      f'{name}.{key} must be an RGBA list of four numbers'):
                    continue
                problems.check(all(isinstance(c, (int, float)) and 0.0 <= float(c) <= 1.0 for c in value),
                               f'{name}.{key} components must be within 0..1')
            elif key in NUMERIC_UNIFORMS or key.endswith('_px') or key.endswith('_width'):
                problems.check(isinstance(value, (int, float)) and math.isfinite(float(value)),
                               f'{name}.{key} must be a finite number')
            else:
                problems.append(f'{name}.{key} is not a recognised uniform')
        if name != 'A':
            problems.check(uniforms.get('bands', 0) >= 2, f'{name} needs at least two lighting bands')
        if entry.get('outline'):
            width = entry.get('outline_width')
            problems.check(isinstance(width, (int, float)) and 0.0 < float(width) <= 0.2,
                           f'{name} outline_width must be positive and small')
    # Variant A is the untouched control and must not enable anything.
    control = variants.get('A', {})
    problems.check(control.get('enabled') is False, 'variant A must stay disabled so the shipped presentation is the control')
    problems.check(not control.get('uniforms'), 'variant A must not carry uniforms')

    palettes = document.get('palettes')
    if problems.check(isinstance(palettes, dict), 'palettes must be an object'):
        counts['palettes'] = len(palettes)
        problems.check('default' in palettes, 'a default palette is required')
        for name, palette in palettes.items():
            if not problems.check(isinstance(palette, dict), f'palette {name} must be an object'):
                continue
            problems.check(isinstance(palette.get('uniforms'), dict), f'palette {name} needs a uniforms object')
            if name != 'default':
                problems.check(bool(palette.get('uniforms')), f'palette {name} must override something')
    restraint = (palettes or {}).get('jackson_ward_sincere', {})
    if restraint:
        problems.check(isinstance(restraint.get('restraint'), dict),
                       'the sincere palette must document its restraint settings')
        scale = (restraint.get('restraint') or {}).get('outline_scale')
        problems.check(isinstance(scale, (int, float)) and 0.0 <= float(scale) <= 0.5,
                       'sincere outline_scale must reduce outline intensity')

    inks = document.get('inks')
    if problems.check(isinstance(inks, dict) and bool(inks), 'a shared ink palette is required'):
        counts['inks'] = len(inks)
        for name, value in inks.items():
            problems.check(isinstance(value, list) and len(value) == 3 and
                           all(isinstance(c, (int, float)) and 0.0 <= float(c) <= 1.0 for c in value),
                           f'ink {name} must be three components within 0..1')
        for required in ('paper', 'ink', 'masonry_red'):
            problems.check(required in inks, f'ink palette is missing {required}')

    stylizer = document.get('stylizer')
    if problems.check(isinstance(stylizer, dict), 'a stylizer block is required'):
        for key in ('median_radius', 'edge_threshold', 'line_strength', 'halftone_cell',
                    'halftone_strength', 'paper_amount', 'desaturate'):
            problems.check(key in stylizer and isinstance(stylizer[key], (int, float)),
                           f'stylizer.{key} must be numeric')
        problems.check(0 <= int(stylizer.get('halftone_cell', 0)) <= 16, 'stylizer.halftone_cell must stay small')
        problems.check(0.0 <= float(stylizer.get('line_strength', 0.0)) <= 1.0, 'stylizer.line_strength must be within 0..1')
    return counts


def validate_gauntlet(document: dict, problems: Failures) -> dict:
    counts = {}
    problems.check(document.get('schema') == GAUNTLET_SCHEMA, f'gauntlet schema must be {GAUNTLET_SCHEMA}')
    problems.check(bool(document.get('renderer')), 'gauntlet report must record the renderer')
    problems.check(bool(document.get('gpu')), 'gauntlet report must record the GPU')
    problems.check(int(document.get('stylized_wall_textures', 0)) > 0,
                   'variant D needs at least one building-specific stylized texture')
    reversibility = document.get('reversibility') or {}
    problems.check(reversibility.get('identical') is True,
                   'the block must return to identical pixels after revert()')
    variants = document.get('variants') or []
    problems.check(len(variants) == 4, 'all four variants are required')
    seen = set()
    for record in variants:
        name = record.get('variant')
        seen.add(name)
        views = record.get('views') or {}
        for view in ('WalkView', 'DriveView'):
            entry = views.get(view)
            if not problems.check(isinstance(entry, dict), f'{name}/{view} is missing'):
                continue
            for key in ('median_ms', 'p95_ms', 'max_ms'):
                value = entry.get(key)
                problems.check(isinstance(value, (int, float)) and math.isfinite(float(value)) and value > 0,
                               f'{name}/{view}.{key} must be a positive measurement')
            problems.check(int(entry.get('draw_calls', 0)) > 0, f'{name}/{view} must report draw calls')
            problems.check(int(entry.get('samples', 0)) >= 24, f'{name}/{view} needs a useful frame sample')
            problems.check(isinstance(entry.get('image'), str) and entry['image'].endswith('.png'),
                           f'{name}/{view} must reference a PNG capture')
        if name != 'A':
            problems.check(float(record.get('meshes_stylized', 0)) > 0, f'{name} stylized no meshes')
            problems.check(bool(record.get('uniforms')), f'{name} must record the parameters used')
        else:
            problems.check(int(record.get('meshes_stylized', 0)) == 0, 'variant A must change no materials')
    problems.check(seen == set(VARIANTS), f'variant labels must be {VARIANTS}')
    diff = (variants[1].get('views', {}).get('WalkView', {}).get('mean_abs_diff_vs_A') if len(variants) > 1 else None)
    problems.check(isinstance(diff, (int, float)) and diff > 0.0,
                   'variant B must differ from variant A; an unchanged image means the style did not apply')
    counts['variants'] = len(variants)
    return counts


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--profiles', type=Path)
    parser.add_argument('--gauntlet', type=Path)
    arguments = parser.parse_args(argv)
    if not arguments.profiles and not arguments.gauntlet:
        parser.error('pass --profiles and/or --gauntlet')
    problems = Failures()
    report: dict = {'schema': 'rva-art-style-validation/1', 'problems': [], 'checks': {}}
    try:
        if arguments.profiles:
            document = json.loads(arguments.profiles.read_text(encoding='utf-8'))
            report['checks']['profiles'] = validate_profiles(document, problems)
            report['profiles'] = str(arguments.profiles)
        if arguments.gauntlet:
            document = json.loads(arguments.gauntlet.read_text(encoding='utf-8'))
            report['checks']['gauntlet'] = validate_gauntlet(document, problems)
            report['gauntlet'] = str(arguments.gauntlet)
    except (OSError, json.JSONDecodeError) as error:
        print(f'validate_art_style: {error}', file=sys.stderr)
        return 1
    report['problems'] = list(problems)
    report['passed'] = not problems
    report['subjective_visual_acceptance'] = 'unverified'
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0 if not problems else 1


if __name__ == '__main__':
    raise SystemExit(main())
