"""Summarize repeatable, isolated Free Drive measurements without asserting FPS parity."""
import json
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "outputs/ch-photo-live"
def load(p):
    return json.loads(p.read_bytes())

def main():
    base, new = [load(OUT / (s + ".json")) for s in ("baseline", "revised")]
    manifest = load(ROOT / "godot/station_trial/assets/ch_photo/manifest.json")
    assert base["gpu"] == new["gpu"] and base["size"] == new["size"]
    assert base["position"] == new["position"]
    chunks = manifest["chunks"].values()
    verify = new["validation"]
    assert not verify["failures"], verify
    rows = [
        ("Median frame time (ms)", "frame_ms_median", 1),
        ("95th percentile (ms)", "frame_ms_p95", 1),
        ("Draw calls", "draw_calls", 1),
        ("Reported frame primitives", "primitives", 1),
        ("Static memory (MiB)", "static_memory_bytes", 2**20),
        ("Video memory (MiB)", "video_memory_bytes", 2**20),
        ("Ready including launch (ms)", "session_ready_including_load_ms", 1),
    ]
    report = [
        "# Church Hill Free Drive validation", "",
        f"Godot 4.7.2 on {new['gpu']} at {new['size']}. The truck is stationary on East Franklin at {new['position']}. "
        "Each run warms up for 90 frames and records 180 frames with VSync disabled. This short sample does not establish route performance. Other processes, shader compilation and caching can affect both runs.", "",
        "| Metric | Original | Revised | Change |", "|---|---:|---:|---:|",
    ]
    for label, key, unit in rows:
        a, b = base[key] / unit, new[key] / unit
        if key in {"draw_calls", "primitives", "session_ready_including_load_ms"}:
            report.append(f"| {label} | {a:,.0f} | {b:,.0f} | {b-a:+,.0f} |")
        else:
            report.append(f"| {label} | {a:,.3f} | {b:,.3f} | {b-a:+,.3f} |")
    report.extend(["", "## Streaming and collision", "",
        f"The bake registered {len(manifest['sites'])} buildings across {len(chunks)} chunks measuring 64 m per side. "
        f"All chunks combined contain {', '.join(format(sum(c['triangles'][i] for c in chunks), ',.0f') for i in range(3))} triangles at near, medium and far detail respectively. "
        f"Visible detail counts were {verify['visible_lods']}. "
        f"All {verify['roof_rays']} vertical physics rays hit the expected replacement bodies at their intended eave heights. "
        "The original shell triangles and associated collision faces are removed in the selected scene only. "
        "Convex footprint collision simplifies roofs and excludes small details. Walking and climbing each porch, mission progression and a high-speed district crossing remain untested.", ""])
    for event in new["chunk_loading"]:
        report.append(f"- {event['chunks']} chunks loaded together. The asynchronous wait took {event['async_wait_ms']:.2f} ms. Maximum off-tree preparation per frame was {max(event['prepare_frames_ms']):.2f} ms. Atomic attachment took {event['attach_ms']:.2f} ms. Total time including intervening frames was {event['total_ms']:.2f} ms.")
    report.extend(["", "The renderer logged shader cache write errors during testing. Both runs produced screenshots and frame data. The raw samples are in baseline.json and revised.json beside the PNG captures.", "",
        "## Reproduce", "", "Run Bake-Church-Hill-Photo.cmd from the repository root after changing specifications or geometry. Unchanged chunk scenes are reused by hash. Run Play-Church-Hill-Photo.cmd for the playable variant or Measure-Church-Hill-Photo.cmd for both automated samples. The normal Free Drive scene remains available through its existing launcher.", ""])
    (OUT / "performance.md").write_text("\n".join(report), encoding="utf-8")

if __name__ == "__main__":
    main()
