"""Deterministic facade stylization for the Aggressive Altruism art direction.

Turns a legally permissible facade photograph into a screen-printed, illustrated
texture while preserving the observed architecture. Every step is deterministic
and pure standard library, so it runs in the existing offline environment with no
new dependency and gives byte-identical output for identical input bytes.

Steps, in order:
    1. median denoise      removes photo grain without erasing openings
    2. palette quantization  snaps color to a fixed ink set (screen printing)
    3. Sobel linework      keeps sills, lintels, cornices, sash and course edges
    4. halftone            ordered dot pattern in the darker tonal steps
    5. paper tint          printed stock

Nothing here invents architectural detail: the output carries the source's own
openings, materials and proportions at a reduced palette.

Usage:
    python tools/stylize_facade.py --input facade.png --output facade_stylized.png \
        --report facade_stylized.json [--profiles art_style/profiles.json] [--style D]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
import zlib
from pathlib import Path

SCHEMA = 'rva-facade-stylize/1'
BAYER4 = (
    (0, 8, 2, 10),
    (12, 4, 14, 6),
    (3, 11, 1, 9),
    (15, 7, 13, 5),
)


class PngError(ValueError):
    """Raised when an input PNG is unsupported or malformed."""


class Surface:
    """An 8-bit RGB image with packed row-major bytes."""

    __slots__ = ('width', 'height', 'pixels')

    def __init__(self, width: int, height: int, pixels: bytearray) -> None:
        if width <= 0 or height <= 0:
            raise PngError('Image dimensions must be positive')
        if len(pixels) != width * height * 3:
            raise PngError('Pixel buffer does not match dimensions')
        self.width = width
        self.height = height
        self.pixels = pixels

    def pixel(self, x: int, y: int) -> tuple[int, int, int]:
        offset = (y * self.width + x) * 3
        return self.pixels[offset], self.pixels[offset + 1], self.pixels[offset + 2]

    def put(self, x: int, y: int, color: tuple[int, int, int]) -> None:
        offset = (y * self.width + x) * 3
        self.pixels[offset] = _clamp(color[0])
        self.pixels[offset + 1] = _clamp(color[1])
        self.pixels[offset + 2] = _clamp(color[2])

    def copy(self) -> 'Surface':
        return Surface(self.width, self.height, bytearray(self.pixels))

    def hexdigest(self) -> str:
        return hashlib.sha256(self.pixels).hexdigest()


def _clamp(value: float) -> int:
    return 0 if value < 0 else 255 if value > 255 else int(value + 0.5)


# --- PNG input/output --------------------------------------------------------

def read_png(path: Path) -> Surface:
    data = path.read_bytes()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise PngError(f'{path.name} is not a PNG')
    offset = 8
    header = None
    compressed = bytearray()
    while offset + 8 <= len(data):
        length, kind = struct.unpack('>I4s', data[offset:offset + 8])
        payload = data[offset + 8:offset + 8 + length]
        if len(payload) != length:
            raise PngError('Truncated PNG chunk')
        offset += 12 + length
        if kind == b'IHDR':
            header = struct.unpack('>IIBBBBB', payload)
        elif kind == b'IDAT':
            compressed += payload
        elif kind == b'IEND':
            break
    if header is None:
        raise PngError('PNG has no header')
    width, height, depth, color_type, compression, filtering, interlace = header
    if depth != 8:
        raise PngError(f'Only 8-bit PNG input is supported (got {depth})')
    if compression != 0 or filtering != 0:
        raise PngError('Unsupported PNG compression or filter method')
    if interlace != 0:
        raise PngError('Interlaced PNG input is not supported')
    channels = {0: 1, 2: 3, 4: 2, 6: 4}.get(color_type)
    if channels is None:
        raise PngError(f'Unsupported PNG color type {color_type}')
    raw = zlib.decompress(bytes(compressed))
    stride = width * channels
    if len(raw) != (stride + 1) * height:
        raise PngError('PNG data length does not match the header')
    rows = _unfilter(raw, stride, height, channels)
    pixels = bytearray(width * height * 3)
    for y in range(height):
        row = rows[y]
        for x in range(width):
            source = x * channels
            target = (y * width + x) * 3
            if channels <= 2:
                value = row[source]
                pixels[target] = pixels[target + 1] = pixels[target + 2] = value
            else:
                pixels[target] = row[source]
                pixels[target + 1] = row[source + 1]
                pixels[target + 2] = row[source + 2]
    return Surface(width, height, pixels)


def _unfilter(raw: bytes, stride: int, height: int, channels: int) -> list[bytearray]:
    rows: list[bytearray] = []
    previous = bytearray(stride)
    position = 0
    for _y in range(height):
        method = raw[position]
        position += 1
        line = bytearray(raw[position:position + stride])
        position += stride
        if method == 0:
            pass
        elif method == 1:
            for index in range(channels, stride):
                line[index] = (line[index] + line[index - channels]) & 0xFF
        elif method == 2:
            for index in range(stride):
                line[index] = (line[index] + previous[index]) & 0xFF
        elif method == 3:
            for index in range(stride):
                left = line[index - channels] if index >= channels else 0
                line[index] = (line[index] + ((left + previous[index]) >> 1)) & 0xFF
        elif method == 4:
            for index in range(stride):
                left = line[index - channels] if index >= channels else 0
                up = previous[index]
                upper_left = previous[index - channels] if index >= channels else 0
                line[index] = (line[index] + _paeth(left, up, upper_left)) & 0xFF
        else:
            raise PngError(f'Unsupported PNG filter {method}')
        rows.append(line)
        previous = line
    return rows


def _paeth(left: int, up: int, upper_left: int) -> int:
    estimate = left + up - upper_left
    left_distance = abs(estimate - left)
    up_distance = abs(estimate - up)
    corner_distance = abs(estimate - upper_left)
    if left_distance <= up_distance and left_distance <= corner_distance:
        return left
    if up_distance <= corner_distance:
        return up
    return upper_left


def write_png(path: Path, surface: Surface) -> None:
    width, height = surface.width, surface.height
    stride = width * 3
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        raw += surface.pixels[y * stride:(y + 1) * stride]

    def chunk(kind: bytes, payload: bytes) -> bytes:
        return struct.pack('>I', len(payload)) + kind + payload + struct.pack('>I', zlib.crc32(kind + payload) & 0xFFFFFFFF)

    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('wb') as handle:
        handle.write(b'\x89PNG\r\n\x1a\n')
        handle.write(chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)))
        handle.write(chunk(b'IDAT', zlib.compress(bytes(raw), 9)))
        handle.write(chunk(b'IEND', b''))


# --- Stylization steps -------------------------------------------------------

def luminance(surface: Surface) -> list[float]:
    values = [0.0] * (surface.width * surface.height)
    pixels = surface.pixels
    for index in range(surface.width * surface.height):
        offset = index * 3
        values[index] = (pixels[offset] * 0.299 + pixels[offset + 1] * 0.587 + pixels[offset + 2] * 0.114) / 255.0
    return values


def normalize_exposure(surface: Surface, low: float = 0.02, high: float = 0.98) -> Surface:
    """Percentile luminance stretch so a shadowed crop still separates into inks."""
    if not 0.0 <= low < high <= 1.0:
        raise ValueError('Exposure percentiles must satisfy 0 <= low < high <= 1')
    values = sorted(luminance(surface))
    if not values:
        return surface.copy()
    floor = values[min(len(values) - 1, int(low * len(values)))]
    ceiling = values[min(len(values) - 1, int(high * len(values)))]
    if ceiling - floor < 0.02:
        return surface.copy()
    gain = 1.0 / (ceiling - floor)
    result = surface.copy()
    for y in range(surface.height):
        for x in range(surface.width):
            result.put(x, y, tuple(_clamp((channel / 255.0 - floor) * gain * 255.0) for channel in surface.pixel(x, y)))
    return result


def median_denoise(surface: Surface, radius: int = 1) -> Surface:
    if radius <= 0:
        return surface.copy()
    result = surface.copy()
    width, height = surface.width, surface.height
    for y in range(height):
        for x in range(width):
            window = [[], [], []]
            for dy in range(-radius, radius + 1):
                sample_y = min(height - 1, max(0, y + dy))
                for dx in range(-radius, radius + 1):
                    sample_x = min(width - 1, max(0, x + dx))
                    color = surface.pixel(sample_x, sample_y)
                    for channel in range(3):
                        window[channel].append(color[channel])
            result.put(x, y, tuple(sorted(window[channel])[len(window[channel]) // 2] for channel in range(3)))
    return result


def dominant_inks(surface: Surface, count: int = 8, bits: int = 5) -> list[tuple[int, int, int]]:
    """The facade's own most common colours, coarsened into printable inks.

    A shared project palette makes brick acquire unrelated foliage or vehicle
    hues. Deriving the base inks from the wall itself keeps the observed masonry
    and siding colours while still collapsing the photograph to a small set.
    """
    levels = (1 << bits) - 1
    buckets: dict[int, int] = {}
    for y in range(surface.height):
        for x in range(surface.width):
            red, green, blue = surface.pixel(x, y)
            key = ((red * levels // 255) << 2 * bits) | ((green * levels // 255) << bits) | (blue * levels // 255)
            buckets[key] = buckets.get(key, 0) + 1
    ordered = sorted(buckets.items(), key=lambda item: (-item[1], item[0]))
    inks = []
    for key, _count in ordered[:count]:
        red = ((key >> 2 * bits) & levels) * 255 // levels
        green = ((key >> bits) & levels) * 255 // levels
        blue = (key & levels) * 255 // levels
        inks.append((red, green, blue))
    return inks or [(128, 128, 128)]


def quantize(surface: Surface, ink_palette: list[tuple[int, int, int]]) -> Surface:
    if not ink_palette:
        raise ValueError('An ink palette is required')
    result = surface.copy()
    # Weighted RGB distance reads closer to how the inks separate on paper than
    # plain Euclidean distance, and the first nearest ink wins ties deterministically.
    for y in range(surface.height):
        for x in range(surface.width):
            red, green, blue = surface.pixel(x, y)
            best_index = 0
            best_distance = float('inf')
            for index, ink in enumerate(ink_palette):
                dr = (red - ink[0]) * 0.30
                dg = (green - ink[1]) * 0.59
                db = (blue - ink[2]) * 0.11
                distance = dr * dr + dg * dg + db * db
                if distance < best_distance:
                    best_distance = distance
                    best_index = index
            result.put(x, y, ink_palette[best_index])
    return result


def sobel_edges(surface: Surface) -> list[float]:
    width, height = surface.width, surface.height
    values = luminance(surface)
    edges = [0.0] * (width * height)
    for y in range(height):
        for x in range(width):
            def at(dx: int, dy: int) -> float:
                return values[min(height - 1, max(0, y + dy)) * width + min(width - 1, max(0, x + dx))]
            gx = -at(-1, -1) + at(1, -1) - 2.0 * at(-1, 0) + 2.0 * at(1, 0) - at(-1, 1) + at(1, 1)
            gy = -at(-1, -1) - 2.0 * at(0, -1) - at(1, -1) + at(-1, 1) + 2.0 * at(0, 1) + at(1, 1)
            edges[y * width + x] = (gx * gx + gy * gy) ** 0.5
    return edges


def linework(surface: Surface, edges: list[float], ink: tuple[int, int, int], threshold: float, strength: float) -> tuple[Surface, float]:
    """Darkens architectural edges. Returns the surface and the covered fraction."""
    result = surface.copy()
    width, height = surface.width, surface.height
    marked = 0
    for y in range(height):
        for x in range(width):
            value = edges[y * width + x]
            if value <= threshold:
                continue
            marked += 1
            # Thicken horizontally by one pixel so printed lines survive mipmapping.
            weight = min(1.0, (value - threshold) / max(threshold, 1e-6)) * strength
            for dx in (0, 1):
                px = min(width - 1, x + dx)
                base = result.pixel(px, y)
                blended = tuple(_clamp(base[channel] * (1.0 - weight) + ink[channel] * weight) for channel in range(3))
                if dx == 0 or value > threshold * 1.6:
                    result.put(px, y, blended)
    return result, marked / float(width * height)


def halftone(surface: Surface, cell: int, strength: float) -> Surface:
    if cell <= 0 or strength <= 0.0:
        return surface.copy()
    result = surface.copy()
    for y in range(surface.height):
        for x in range(surface.width):
            red, green, blue = surface.pixel(x, y)
            value = (red * 0.299 + green * 0.587 + blue * 0.114) / 255.0
            screen = (BAYER4[y % 4][x % 4] + 0.5) / 16.0
            # Ink lands in the darker tonal steps; larger cells give a coarser screen.
            ink = (1.0 - value) * strength * (cell / 3.0)
            keep = 1.0 - ink * (1.0 - screen) * 1.6
            result.put(x, y, tuple(_clamp(channel * keep) for channel in (red, green, blue)))
    return result


def paper_tint(surface: Surface, tint: tuple[int, int, int], amount: float) -> Surface:
    if amount <= 0.0:
        return surface.copy()
    result = surface.copy()
    for y in range(surface.height):
        for x in range(surface.width):
            base = surface.pixel(x, y)
            blended = tuple(
                _clamp(base[channel] * (1.0 - amount) + (base[channel] * tint[channel] / 255.0) * amount)
                for channel in range(3))
            result.put(x, y, blended)
    return result


def desaturate(surface: Surface, amount: float) -> Surface:
    if amount <= 0.0:
        return surface.copy()
    result = surface.copy()
    for y in range(surface.height):
        for x in range(surface.width):
            red, green, blue = surface.pixel(x, y)
            grey = red * 0.299 + green * 0.587 + blue * 0.114
            result.put(x, y, tuple(_clamp(channel * (1.0 - amount) + grey * amount) for channel in (red, green, blue)))
    return result


# --- Profiles ----------------------------------------------------------------

DEFAULT_STYLIZER = {
    'median_radius': 1,
    'edge_threshold': 0.16,
    'line_strength': 0.72,
    'halftone_cell': 3,
    'halftone_strength': 0.18,
    'paper_amount': 0.10,
    'desaturate': 0.06,
    'normalize': True,
}


def load_profile(path: Path, variant: str = 'D') -> tuple[dict, list[tuple[int, int, int]], tuple[int, int, int]]:
    document = json.loads(path.read_text(encoding='utf-8'))
    if document.get('schema') != 'rva-art-style/1':
        raise ValueError(f'{path} is not an rva-art-style/1 profile document')
    stylizer = dict(DEFAULT_STYLIZER)
    stylizer.update(document.get('stylizer', {}))
    variant_style = document.get('stylizer_variants', {}).get(variant)
    if variant_style:
        stylizer.update(variant_style)
    inks = [(0, 0, 0), (255, 255, 255)]
    palette = list(inks)
    for name, value in document.get('inks', {}).items():
        if not (isinstance(value, list) and len(value) == 3):
            raise ValueError(f'Ink {name} is not an RGB triple')
        palette.append(tuple(_clamp(float(channel) * 255.0) for channel in value))
    ink = tuple(_clamp(float(channel) * 255.0) for channel in document.get('inks', {}).get('ink', [0.12, 0.10, 0.12]))
    return stylizer, palette, ink


def stylize(surface: Surface, profile: dict, palette: list[tuple[int, int, int]], ink: tuple[int, int, int],
            palette_mode: str = 'project') -> tuple[Surface, dict]:
    source_colors = len({surface.pixel(x, y) for y in range(surface.height) for x in range(surface.width)})
    normalized = normalize_exposure(surface) if profile.get('normalize', True) else surface
    working = median_denoise(source_desaturate := desaturate(normalized, profile['desaturate']), int(profile['median_radius']))
    if palette_mode == 'dominant':
        # This wall's own colours lead. Black and paper anchors keep sashes and trim
        # separate so a shadowed crop still reads as architecture.
        palette = dominant_inks(working, 8) + [(20, 19, 21), (246, 238, 223), ink]
    elif palette_mode != 'project':
        raise ValueError(f'Unknown palette mode {palette_mode}')
    working = quantize(working, palette)
    edges = sobel_edges(working)
    working, edge_coverage = linework(working, edges, ink, float(profile['edge_threshold']), float(profile['line_strength']))
    working = halftone(working, int(profile['halftone_cell']), float(profile['halftone_strength']))
    working = paper_tint(working, (246, 238, 223), float(profile['paper_amount']))
    output_colors = len({working.pixel(x, y) for y in range(working.height) for x in range(working.width)})
    metrics = {
        'schema': SCHEMA,
        'width': surface.width,
        'height': surface.height,
        'source_colors': source_colors,
        'output_colors': output_colors,
        'palette_inks': len(palette),
        'palette_mode': palette_mode,
        'edge_coverage': round(edge_coverage, 5),
        'source_sha256': surface.hexdigest(),
        'output_sha256': working.hexdigest(),
        'desaturated': source_desaturate.hexdigest() != surface.hexdigest(),
        'exposure_normalized': normalized.hexdigest() != surface.hexdigest(),
        'profile': {key: profile[key] for key in sorted(profile)},
    }
    return working, metrics


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--input', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--report', type=Path)
    parser.add_argument('--profiles', type=Path, default=Path(__file__).resolve().parents[1] / 'godot/station_trial/art_style/profiles.json')
    parser.add_argument('--style', default='D', choices=['B', 'C', 'D'])
    parser.add_argument('--palette', default='dominant', choices=['dominant', 'project'],
                        help='dominant keeps each wall its own colour; project uses the shared ink set')
    arguments = parser.parse_args(argv)
    try:
        profile, palette, ink = load_profile(arguments.profiles, arguments.style)
        surface = read_png(arguments.input)
        result, metrics = stylize(surface, profile, palette, ink, arguments.palette)
        metrics['style'] = arguments.style
        metrics['profiles'] = str(arguments.profiles)
    except (OSError, PngError, ValueError) as error:
        print(f'stylize_facade: {error}', file=sys.stderr)
        return 1
    write_png(arguments.output, result)
    if arguments.report:
        arguments.report.parent.mkdir(parents=True, exist_ok=True)
        arguments.report.write_text(json.dumps(metrics, indent=2, sort_keys=True) + '\n', encoding='utf-8')
    print(json.dumps({'output': str(arguments.output), 'output_colors': metrics['output_colors'], 'edge_coverage': metrics['edge_coverage']}, separators=(',', ':')))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
