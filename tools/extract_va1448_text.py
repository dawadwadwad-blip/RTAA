import re
import zlib
from pathlib import Path

pdf_path = Path(r"C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Monumental-Church\godot\station_trial\outputs\monumental_church\habs\va1448data.pdf")
raw = pdf_path.read_bytes()

# Extract FlateDecode content streams and pull PDF text operators
chunks = []
for m in re.finditer(rb"stream\r?\n(.*?)\r?\nendstream", raw, re.DOTALL):
    s = m.group(1)
    try:
        dec = zlib.decompress(s)
    except Exception:
        continue
    # Skip binary image streams / non-text streams
    if b"BT" not in dec and b"Tj" not in dec and b"TJ" not in dec:
        continue
    text_parts = []
    for tm in re.finditer(rb"\(([^()\\]*(?:\\.[^()\\]*)*)\)", dec):
        val = tm.group(1)
        val = val.replace(rb"\(", b"(").replace(rb"\)", b")").replace(rb"\\", b"\\")
        try:
            text_parts.append(val.decode("latin-1"))
        except Exception:
            pass
    if text_parts:
        chunks.append(" ".join(text_parts))

out_txt = pdf_path.with_suffix(".txt")
full = "\n\n---\n\n".join(chunks)
out_txt.write_text(full, encoding="utf-8")
print(f"Extracted {len(chunks)} text streams, {len(full)} chars -> {out_txt}")

# Print lines containing key architectural dimension keywords
for kw in ["Overall", "diameter", "octagonal", "portico", "dome", "gallery", "pew", "height", "feet", "wide", "thick", "wall", "column", "steps", "ceiling", "floor", "cupola", "lantern", "pulpit", "apron", "plinth"]:
    hits = [ln for ln in re.split(r"(?<=[.!?])\s+", full) if kw.lower() in ln.lower() and any(ch.isdigit() for ch in ln)]
    if hits:
        print(f"\n[{kw}] ({len(hits)} hits)")
        for h in hits[:3]:
            print("  ", h[:260].replace("\n", " "))
