"""Tests for the stylized art-direction profiles and facade stylizer.

Fixtures are synthetic: they exercise the processing contract without needing the
owner's photographic cache, so the checks stay deterministic and offline.
"""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))

import stylize_facade  # noqa: E402
import validate_art_style  # noqa: E402

PROFILES = ROOT / 'godot/station_trial/art_style/profiles.json'


def synthetic_facade(width: int = 48, height: int = 64) -> stylize_facade.Surface:
    """A brick wall with a pale sill, a dark sash and a cornice band."""
    surface = stylize_facade.Surface(width, height, bytearray(width * height * 3))
    for y in range(height):
        for x in range(width):
            if y < 5:
                color = (232, 226, 210)
            elif 16 <= y < 44 and 12 <= x < 36:
                color = (40, 44, 50)
            elif 44 <= y < 48 and 8 <= x < 40:
                color = (214, 208, 192)
            else:
                course = (y // 4) % 2
                color = (118 + course * 12, 62, 52) if (x + course * 5) % 9 else (196, 186, 172)
            surface.put(x, y, color)
    return surface


class ProfileContractTest(unittest.TestCase):
    def setUp(self) -> None:
        self.document = json.loads(PROFILES.read_text(encoding='utf-8'))

    def test_repository_profiles_satisfy_contract(self) -> None:
        problems = validate_art_style.Failures()
        counts = validate_art_style.validate_profiles(self.document, problems)
        self.assertEqual(list(problems), [])
        self.assertEqual(counts['variants'], 4)
        self.assertGreaterEqual(counts['inks'], 6)

    def test_control_variant_stays_disabled(self) -> None:
        self.assertFalse(self.document['variants']['A']['enabled'])
        self.assertEqual(self.document['variants']['A']['uniforms'], {})

    def test_restraint_palette_reduces_outlines(self) -> None:
        restraint = self.document['palettes']['jackson_ward_sincere']
        self.assertLessEqual(restraint['restraint']['outline_scale'], 0.5)
        default_bands = self.document['variants']['D']['uniforms']['bands']
        self.assertGreater(restraint['uniforms']['bands'], default_bands)

    def test_validator_rejects_enabled_control(self) -> None:
        broken = json.loads(PROFILES.read_text(encoding='utf-8'))
        broken['variants']['A']['enabled'] = True
        problems = validate_art_style.Failures()
        validate_art_style.validate_profiles(broken, problems)
        self.assertTrue(any('variant A' in message for message in problems))

    def test_validator_rejects_unknown_uniform(self) -> None:
        broken = json.loads(PROFILES.read_text(encoding='utf-8'))
        broken['variants']['C']['uniforms']['bloom_strength'] = 1.0
        problems = validate_art_style.Failures()
        validate_art_style.validate_profiles(broken, problems)
        self.assertTrue(any('not a recognised uniform' in message for message in problems))

    def test_validator_rejects_expensive_outline(self) -> None:
        broken = json.loads(PROFILES.read_text(encoding='utf-8'))
        broken['variants']['C']['outline_width'] = 0.9
        problems = validate_art_style.Failures()
        validate_art_style.validate_profiles(broken, problems)
        self.assertTrue(any('outline_width' in message for message in problems))


class StylizerTest(unittest.TestCase):
    def setUp(self) -> None:
        self.profile, self.palette, self.ink = stylize_facade.load_profile(PROFILES, 'D')

    def test_stylize_is_deterministic(self) -> None:
        surface = synthetic_facade()
        first, first_metrics = stylize_facade.stylize(surface, self.profile, self.palette, self.ink)
        second, second_metrics = stylize_facade.stylize(surface, self.profile, self.palette, self.ink)
        self.assertEqual(first_metrics['output_sha256'], second_metrics['output_sha256'])
        self.assertEqual(first.pixels, second.pixels)

    def test_quantized_base_is_bound_to_the_ink_palette(self) -> None:
        surface = synthetic_facade()
        quantized = stylize_facade.quantize(surface, self.palette)
        colors = {quantized.pixel(x, y) for y in range(quantized.height) for x in range(quantized.width)}
        self.assertTrue(colors.issubset(set(self.palette)))
        self.assertGreater(len(colors), 1)

    def test_full_result_stays_in_a_printable_range(self) -> None:
        # Halftone and paper tint add tonal steps, but the texture must stay a
        # small printed palette rather than drifting back to a photograph.
        surface = synthetic_facade()
        _result, metrics = stylize_facade.stylize(surface, self.profile, self.palette, self.ink)
        self.assertLessEqual(metrics['output_colors'], 256)
        self.assertGreater(metrics['source_colors'], 2)

    def test_linework_preserves_architectural_edges(self) -> None:
        surface = synthetic_facade()
        result, metrics = stylize_facade.stylize(surface, self.profile, self.palette, self.ink)
        self.assertGreater(metrics['edge_coverage'], 0.0)
        # The sash edge at x=12 must still be darker than the brick above it.
        brick = sum(result.pixel(20, 10)) / 3
        wall = sum(result.pixel(24, 20)) / 3
        self.assertLess(wall, brick)

    def test_zero_strength_steps_are_identity(self) -> None:
        surface = synthetic_facade(16, 16)
        self.assertEqual(stylize_facade.halftone(surface, 0, 0.5).pixels, surface.pixels)
        self.assertEqual(stylize_facade.halftone(surface, 3, 0.0).pixels, surface.pixels)
        self.assertEqual(stylize_facade.paper_tint(surface, (250, 240, 230), 0.0).pixels, surface.pixels)
        self.assertEqual(stylize_facade.desaturate(surface, 0.0).pixels, surface.pixels)
        self.assertEqual(stylize_facade.median_denoise(surface, 0).pixels, surface.pixels)

    def test_median_denoise_keeps_structure(self) -> None:
        surface = synthetic_facade(32, 32)
        noisy = surface.copy()
        noisy.put(10, 10, (255, 255, 255))
        cleaned = stylize_facade.median_denoise(noisy, 1)
        self.assertNotEqual(cleaned.pixel(10, 10), (255, 255, 255))
        self.assertEqual(cleaned.pixel(12, 12), surface.pixel(12, 12))

    def test_dominant_inks_keep_the_wall_its_own_colour(self) -> None:
        surface = synthetic_facade()
        inks = stylize_facade.dominant_inks(surface, 6)
        self.assertTrue(inks)
        # The defect being guarded against is green/teal supremacy; a neutral dark
        # sash ink is legitimate on a brick wall.
        greenish = [ink for ink in inks if ink[1] > ink[0] and ink[1] > ink[2]]
        self.assertEqual(greenish, [], 'brick must not acquire a green or teal ink')
        self.assertTrue(any(ink[0] > ink[1] and ink[0] > ink[2] for ink in inks),
                        'the wall keeps at least one red-dominant ink')

    def test_dominant_palette_does_not_tint_foliage_into_masonry(self) -> None:
        surface = synthetic_facade()
        result, metrics = stylize_facade.stylize(surface, self.profile, self.palette, self.ink, 'dominant')
        self.assertEqual(metrics['palette_mode'], 'dominant')
        for x, y in ((20, 10), (6, 30), (40, 55)):
            red, green, blue = result.pixel(x, y)
            self.assertGreaterEqual(red, green, f'pixel {x},{y} drifted cool: {result.pixel(x, y)}')

    def test_project_palette_mode_is_rejected_when_unknown(self) -> None:
        with self.assertRaises(ValueError):
            stylize_facade.stylize(synthetic_facade(8, 8), self.profile, self.palette, self.ink, 'random')

    def test_exposure_normalization_lifts_a_shadowed_crop(self) -> None:
        dark = stylize_facade.Surface(16, 16, bytearray([18, 16, 22] * 256))
        for x in range(16):
            for y in range(8):
                dark.put(x, y, (30, 28, 36))
        lifted = stylize_facade.normalize_exposure(dark)
        before = sum(stylize_facade.luminance(dark)) / 256
        after = sum(stylize_facade.luminance(lifted)) / 256
        self.assertGreater(after, before)
        flat = stylize_facade.Surface(8, 8, bytearray([90, 90, 90] * 64))
        self.assertEqual(stylize_facade.normalize_exposure(flat).pixels, flat.pixels)

    def test_matrix_shape(self) -> None:
        document = json.loads(PROFILES.read_text(encoding='utf-8'))
        self.assertEqual(set(document['stylizer_variants']), {'B', 'C', 'D'})
        self.assertEqual(document['stylizer_variants']['B']['line_strength'], 0.0)


class PngIoTest(unittest.TestCase):
    def test_round_trip(self) -> None:
        surface = synthetic_facade(17, 11)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'wall.png'
            stylize_facade.write_png(path, surface)
            restored = stylize_facade.read_png(path)
        self.assertEqual((restored.width, restored.height), (17, 11))
        self.assertEqual(restored.pixels, surface.pixels)

    def test_rejects_non_png(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'wall.png'
            path.write_bytes(b'not a png at all')
            with self.assertRaises(stylize_facade.PngError):
                stylize_facade.read_png(path)

    def test_rejects_mismatched_dimensions(self) -> None:
        with self.assertRaises(stylize_facade.PngError):
            stylize_facade.Surface(4, 4, bytearray(10))

    def test_cli_writes_report(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / 'source.png'
            stylize_facade.write_png(source, synthetic_facade())
            output = Path(directory) / 'out.png'
            report = Path(directory) / 'out.json'
            code = stylize_facade.main(['--input', str(source), '--output', str(output),
                                        '--report', str(report), '--profiles', str(PROFILES)])
            self.assertEqual(code, 0)
            metrics = json.loads(report.read_text(encoding='utf-8'))
            self.assertEqual(metrics['schema'], stylize_facade.SCHEMA)
            self.assertEqual(metrics['style'], 'D')
            self.assertTrue(output.is_file())


if __name__ == '__main__':
    unittest.main()
