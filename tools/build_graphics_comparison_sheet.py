"""Build a self-contained HTML visual & performance comparison sheet from bench_*.json + PNGs."""
from __future__ import annotations

import base64
import html
import json
from pathlib import Path

OUT_DIR = Path(__file__).resolve().parent.parent / "godot" / "station_trial" / "outputs" / "graphics_bench"
PRESETS = ["low", "balanced", "high"]
COLORS = {"low": "#8fbdb3", "balanced": "#d7a249", "high": "#f2e8d2"}


def img_data_uri(path: Path) -> str:
    if not path.exists():
        return ""
    raw = path.read_bytes()
    return f"data:image/png;base64,{base64.b64encode(raw).decode('ascii')}"


def fmt_ms(v: float) -> str:
    return f"{v:.1f} ms"


def build_sheet(out_dir: Path = OUT_DIR) -> Path:
    reports: dict[str, dict] = {}
    for p in PRESETS:
        jp = out_dir / f"bench_{p}.json"
        if jp.exists():
            reports[p] = json.loads(jp.read_text(encoding="utf-8"))

    if not reports:
        raise FileNotFoundError(f"No bench_*.json files found in {out_dir}")

    available = [p for p in PRESETS if p in reports]
    view_ids = [vp["id"] for vp in reports[available[0]].get("viewpoints", [])]
    view_labels = {vp["id"]: vp.get("label", vp["id"]) for vp in reports[available[0]].get("viewpoints", [])}

    rows_html = []
    for p in available:
        r = reports[p]
        st = r["settings"]
        dr = r["driving_route"]
        mem = r["memory_mb"]
        badge = " · Arc 140V Rec." if p == "balanced" else (" · Current Default" if p == "high" else "")
        rows_html.append(
            f"<tr>"
            f"<td><strong style='color:{COLORS[p]}'>{html.escape(r['label'])}</strong><span class='badge'>{html.escape(badge)}</span></td>"
            f"<td>{round(st['render_scale']*100)}%</td>"
            f"<td>{html.escape(st['shadows'].title())}</td>"
            f"<td>{html.escape(st['distant_detail'].title())}</td>"
            f"<td>{html.escape(st['foliage_density'].title())}</td>"
            f"<td>{round(st['traffic_density']*100)}%</td>"
            f"<td class='num'>{fmt_ms(dr['p50_ms'])} <span class='sub'>({dr['fps_p50']:.0f} fps)</span></td>"
            f"<td class='num'>{fmt_ms(dr['p95_ms'])}</td>"
            f"<td class='num'>{fmt_ms(dr['p99_ms'])}</td>"
            f"<td class='num'>{dr['over_50ms']} / {dr['over_100ms']}</td>"
            f"<td class='num'>{mem['start']:.0f} / <strong>{mem['peak']:.0f}</strong> MB</td>"
            f"</tr>"
        )

    viewpoint_sections = []
    for vid in view_ids:
        cards = []
        for p in available:
            r = reports[p]
            vp = next((x for x in r["viewpoints"] if x["id"] == vid), None)
            if not vp:
                continue
            uri = img_data_uri(out_dir / vp["screenshot"])
            img_html = f"<img src='{uri}' alt='{html.escape(r['label'])} {html.escape(vid)}'>" if uri else "<div class='missing'>No screenshot</div>"
            cards.append(
                f"<div class='card'>"
                f"<div class='card-head'><span style='color:{COLORS[p]}'>{html.escape(r['label'])}</span>"
                f"<span class='metric'>p50 {fmt_ms(vp['p50_ms'])} ({vp['fps_p50']:.0f} fps) · p95 {fmt_ms(vp['p95_ms'])} · p99 {fmt_ms(vp['p99_ms'])}</span></div>"
                f"{img_html}"
                f"</div>"
            )
        viewpoint_sections.append(
            f"<section><h2>{html.escape(view_labels[vid])}</h2><div class='grid'>{''.join(cards)}</div></section>"
        )

    menu_uri = img_data_uri(out_dir / "menu_balanced.png")
    menu_section = ""
    if menu_uri:
        menu_section = (
            "<section><h2>In-Game Graphics Settings Menu (F7 / Pause Menu)</h2>"
            f"<div class='menu-wrap'><img src='{menu_uri}' alt='Graphics Settings Menu'></div></section>"
        )

    renderer_name = reports[available[0]].get("renderer", "gl_compatibility")
    window_size = reports[available[0]].get("window", "1280x720")
    route_m = reports[available[0]].get("route_distance_m", 0)

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>The Pilot — Graphics Presets Comparison Sheet</title>
<style>
  :root {{
    --bg: #0f1413;
    --panel: #141a19;
    --raised: #1f2a27;
    --cream: #f2e8d2;
    --muted: #9ea79d;
    --amber: #d7a249;
    --teal: #8fbdb3;
    --rule: rgba(242, 232, 210, 0.16);
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0; padding: 28px 32px 48px;
    background: var(--bg); color: var(--cream);
    font-family: "Segoe UI", system-ui, -apple-system, sans-serif;
    line-height: 1.45;
  }}
  header {{
    border-top: 4px solid var(--amber);
    background: var(--panel);
    padding: 20px 24px;
    margin-bottom: 24px;
  }}
  h1 {{ margin: 0 0 6px; font-size: 26px; letter-spacing: 0.03em; text-transform: uppercase; }}
  .meta {{ color: var(--muted); font-size: 13px; }}
  h2 {{
    margin: 28px 0 12px;
    font-size: 17px; letter-spacing: 0.04em; text-transform: uppercase;
    border-bottom: 1px solid var(--rule); padding-bottom: 6px; color: var(--cream);
  }}
  table {{
    width: 100%; border-collapse: collapse; background: var(--panel);
    font-size: 13px;
  }}
  th, td {{ padding: 10px 12px; border-bottom: 1px solid var(--rule); text-align: left; }}
  th {{ color: var(--muted); font-weight: 600; font-size: 11px; text-transform: uppercase; letter-spacing: 0.05em; }}
  td.num, th.num {{ text-align: right; font-variant-numeric: tabular-nums; }}
  .badge {{ color: var(--amber); font-size: 11px; }}
  .sub {{ color: var(--muted); font-size: 11px; }}
  .grid {{ display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; }}
  .card {{ background: var(--panel); border: 1px solid var(--rule); }}
  .card-head {{
    display: flex; justify-content: space-between; align-items: baseline;
    padding: 8px 10px; font-size: 12px; font-weight: 600;
    background: var(--raised);
  }}
  .metric {{ color: var(--muted); font-weight: 400; font-variant-numeric: tabular-nums; font-size: 11px; }}
  .card img {{ display: block; width: 100%; height: auto; }}
  .menu-wrap {{ max-width: 960px; border: 1px solid var(--rule); background: var(--panel); }}
  .menu-wrap img {{ display: block; width: 100%; height: auto; }}
  .notes {{
    margin-top: 24px; background: var(--panel); border-left: 3px solid var(--teal);
    padding: 14px 18px; font-size: 13px; color: var(--cream);
  }}
  .notes ul {{ margin: 6px 0 0 18px; padding: 0; }}
</style>
</head>
<body>
<header>
  <h1>RVA: The Pilot — Graphics Presets Comparison Sheet</h1>
  <div class="meta">
    Renderer: <strong>{html.escape(renderer_name)}</strong> · Window: <strong>{html.escape(window_size)}</strong> ·
    GPU: <strong>Intel Arc 140V (16 GB)</strong> · Driving Route: <strong>{route_m:.0f} m</strong> (Church Hill → Shockoe Bottom → Downtown) ·
    Branch: <strong>feat/graphics-settings</strong>
  </div>
</header>

<section>
  <h2>Driving Route Performance &amp; Memory Summary</h2>
  <table>
    <thead>
      <tr>
        <th>Preset</th>
        <th>Render Scale</th>
        <th>Shadows</th>
        <th>Distant Detail</th>
        <th>Foliage</th>
        <th>Traffic</th>
        <th class="num">p50 Frame</th>
        <th class="num">p95 Frame</th>
        <th class="num">p99 Frame</th>
        <th class="num">&gt;50 / &gt;100 ms</th>
        <th class="num">Static RAM Start / Peak</th>
      </tr>
    </thead>
    <tbody>{''.join(rows_html)}</tbody>
  </table>
</section>

{''.join(viewpoint_sections)}
{menu_section}

<div class="notes">
  <strong>Notes &amp; Safety Guarantees</strong>
  <ul>
    <li>Only settings that demonstrably work in Godot 4.7.2 GL Compatibility are exposed (3D render scale, directional shadows, mesh LOD + decorative detail range, foliage draw distance, traffic density).</li>
    <li>Essential road, terrain, sidewalk, building/facade geometry and all <code>CollisionShape3D</code> / <code>StaticBody3D</code> nodes are never removed or modified.</li>
    <li>Existing runtime defaults are retained until owner review (non-<code>--laptop</code> launches match High; <code>--laptop</code> launches keep their orthogonal 52 m shadow and 1600×900 budget cap).</li>
    <li>Recommended default for Intel Arc 140V (16 GB RAM): <strong>Balanced</strong> (keeps near contact shadows, readable foliage, and 75% traffic while reducing 3D fill cost and shadow splits).</li>
  </ul>
</div>
</body>
</html>
"""
    dest = out_dir / "graphics_comparison_sheet.html"
    dest.write_text(page, encoding="utf-8")
    print(f"WROTE_COMPARISON_SHEET={dest} ({dest.stat().st_size:,} bytes)")
    return dest


if __name__ == "__main__":
    build_sheet()
