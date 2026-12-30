"""S2-652: changed-views-and-controls-first ordering + reviewed image counts (offline)."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import richmond_visual_regression as rvr  # noqa: E402
from PIL import Image  # noqa: E402

RULES = {"pixel_threshold": 24, "max_changed_fraction": 0.045,
         "draw_call_increase": 35, "video_memory_increase_bytes": 33554432}


def _view(name, **extra):
    v = {"name": name, "position": [0, 0, 0], "target": [0, 0, 1], "light_from": [1, 1, 1]}
    v.update(extra)
    return v


def _capture(folder, views, *, fill=100, draw_calls=10, memory=1000, adapter="A", pixels=None):
    folder.mkdir(parents=True, exist_ok=True)
    report = []
    for v in views:
        color = (pixels or {}).get(v["name"], fill)
        Image.new("RGB", (4, 4), (color, color, color)).save(folder / (v["name"] + ".png"))
        report.append({"view": v["name"], "position": v["position"], "target": v["target"],
                       "light_from": v["light_from"], "draw_calls": draw_calls,
                       "video_memory_bytes": memory, "adapter": adapter})
    (folder / "render-report.json").write_text(json.dumps(report), encoding="utf-8")
    return folder


def _names(rows):
    return [r["view"] for r in rows]


def test_unchanged_run_no_changes_and_stable_order(tmp_path):
    views = [_view("a"), _view("b", control=True), _view("c")]
    base = _capture(tmp_path / "base", views)
    cand = _capture(tmp_path / "cand", views)  # identical pixels + identical render-report
    rows = rvr.compare(base, cand, views, RULES)
    assert all(r["status"] == "within_threshold" for r in rows)
    # no changes: controls before other unchanged (group1 < group2), original order preserved
    assert _names(rows) == ["b", "a", "c"]
    assert sum(1 for r in rows if rvr.review_order(r) == 0) == 0
    assert len(rows) == 3  # nothing dropped -> reviewed image count stable


def test_changed_view_emitted_first_and_count_matches_unchanged(tmp_path):
    views = [_view("a"), _view("b", control=True), _view("c"), _view("d")]
    base = _capture(tmp_path / "base", views)
    # change pixels for a non-control view 'c'
    cand = _capture(tmp_path / "cand", views, pixels={"c": 250})
    unchanged = rvr.compare(base, _capture(tmp_path / "cand0", views), views, RULES)
    changed = rvr.compare(base, cand, views, RULES)
    # changed view 'c' first
    assert changed[0]["view"] == "c" and changed[0]["status"] == "review"
    assert rvr.review_order(changed[0]) == 0
    # remaining unchanged keep stable order; 'c' moved to the front, rest intact
    assert _names(changed[1:]) == [n for n in _names(unchanged) if n != "c"]
    # reviewed image count identical between unchanged and changed runs; nothing dropped
    assert len(unchanged) == len(changed) == len(views)
    assert sum(1 for r in changed if rvr.review_order(r) == 0) == 1


def test_changed_control_is_changed_and_grouped(tmp_path):
    views = [_view("a"), _view("ctl", control=True), _view("z")]
    base = _capture(tmp_path / "base", views)
    cand = _capture(tmp_path / "cand", views, pixels={"ctl": 250})
    rows = rvr.compare(base, cand, views, RULES)
    assert rows[0]["view"] == "ctl" and rows[0]["is_control"] is True and rvr.review_order(rows[0]) == 0
    assert len(rows) == 3


def test_incomparable_is_changed_and_first(tmp_path):
    views = [_view("a"), _view("missing"), _view("c")]
    base = _capture(tmp_path / "base", views)
    cand = _capture(tmp_path / "cand", [v for v in views if v["name"] != "missing"])
    rows = rvr.compare(base, cand, views, RULES)
    assert rows[0]["view"] == "missing" and rows[0]["status"] == "incomparable"
    assert rvr.review_order(rows[0]) == 0 and len(rows) == 3


def test_is_control_marker_and_order_helper():
    assert rvr.review_order({"status": "within_threshold", "is_control": True}) == 1
    assert rvr.review_order({"status": "within_threshold", "is_control": False}) == 2
    assert rvr.review_order({"status": "review", "is_control": False}) == 0
    assert rvr.review_order({"status": "incomparable", "is_control": True}) == 0


def test_main_writes_reviewed_counts_offline(tmp_path, monkeypatch):
    views = [_view("a"), _view("b", control=True), _view("c")]
    base = _capture(tmp_path / "base", views)
    cand = _capture(tmp_path / "cand", views, pixels={"c": 250})
    views_file = tmp_path / "views.json"
    views_file.write_text(json.dumps(views), encoding="utf-8")
    out = tmp_path / "out.json"
    monkeypatch.setattr(sys, "argv", ["richmond_visual_regression.py",
                                      "--baseline", str(base), "--candidate", str(cand),
                                      "--views", str(views_file), "--output", str(out)])
    assert rvr.main() in (0, 1)  # not incomparable -> 0; offline, no rendering
    record = json.loads(out.read_text(encoding="utf-8"))
    assert record["schema"] == "rva-visual-regression/1"
    assert record["reviewed_image_count"] == 3
    assert record["changed_count"] == 1
    assert record["controls_count"] == 1
    assert record["views"][0]["view"] == "c"  # changed first
    assert record["views"][0]["is_control"] is False
    assert "changed views first" in record["review_order"]
