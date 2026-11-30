"""P5-01: compiler validation of authored post-covenant return_responses."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from compile_pilot_work_orders import compile_catalog, SOURCE  # noqa: E402


def _doc():
    return json.loads(SOURCE.read_bytes())


def test_shipped_source_compiles_with_return_responses():
    out = compile_catalog(_doc())
    assert "return_responses" in out
    assert "porch_care" in out


def test_return_responses_require_every_reviewer():
    doc = _doc()
    doc["districts"]["Church Hill"]["choices"]["porch_care"]["return_responses"].pop("affordable")
    try:
        compile_catalog(doc)
    except ValueError as exc:
        assert "return_responses" in str(exc)
    else:
        raise AssertionError("expected ValueError for missing reviewer response")


def test_return_responses_reject_unknown_reviewer():
    doc = _doc()
    doc["districts"]["Church Hill"]["choices"]["porch_care"]["return_responses"]["unmapped_npc"] = "hi"
    try:
        compile_catalog(doc)
    except ValueError as exc:
        assert "return_responses" in str(exc)
    else:
        raise AssertionError("expected ValueError for unknown reviewer")


def test_return_responses_reject_empty_text():
    doc = _doc()
    doc["districts"]["Shockoe Bottom"]["choices"]["walking_access"]["return_responses"]["walking"] = "  "
    try:
        compile_catalog(doc)
    except ValueError as exc:
        assert "nonempty" in str(exc)
    else:
        raise AssertionError("expected ValueError for empty response")


def test_return_responses_optional_for_backward_compatibility():
    doc = _doc()
    for district in doc["districts"].values():
        for choice in district["choices"].values():
            choice.pop("return_responses", None)
    out = compile_catalog(doc)
    assert "porch_care" in out
