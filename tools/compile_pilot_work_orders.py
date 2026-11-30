"""Compile local Work Order choices for the existing Godot Tour runtime."""
import argparse
import json
from pathlib import Path
import re

from atomic_output import write_text

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data/pilot_work_orders.json"
TARGET = ROOT / "godot/station_trial/pilot_work_orders_data.gd"
GATES = {"Church Hill": ("first_delivery", {"character", "affordable"}),
         "Shockoe Bottom": ("franklin_hearing", {"delivery", "walking"})}
CHOICE_FIELDS = {"title", "benefit", "cost", "receipt"}
RETURN_RESPONSES_FIELD = "return_responses"


def require_text(record, fields):
    if not isinstance(record, dict) or not fields <= record.keys():
        raise ValueError(f"Expected Work Order text fields {sorted(fields)}")
    for key in fields:
        if not isinstance(record[key], str) or not record[key].strip():
            raise ValueError(f"Work Order field {key} must be nonempty text")


def _validate_return_responses(choice, reviewers, district, key):
    """P5-01: each resident authors a post-covenant response to the remaining cost."""
    responses = choice.get(RETURN_RESPONSES_FIELD)
    if responses is None:
        return
    if not isinstance(responses, dict) or set(responses) != set(reviewers):
        raise ValueError(
            f"Work Order {key} return_responses must cover exactly reviewers {sorted(reviewers)} for {district}")
    for reviewer, text in responses.items():
        if not isinstance(text, str) or not text.strip():
            raise ValueError(f"Work Order {key} return_responses.{reviewer} must be nonempty text")


def compile_catalog(document):
    if not isinstance(document, dict) or document.get("schema") != "rva-local-work-orders/1":
        raise ValueError("Expected rva-local-work-orders/1")
    rows = document.get("districts")
    if not isinstance(rows, dict) or set(rows) != set(GATES):
        raise ValueError("Work Orders must target the two existing playable districts")
    ids = set()
    for name, row in rows.items():
        require_text(row, {"wish", "fear"})
        kind, reviewers = GATES[name]
        assigned = row.get("reviewers")
        if not isinstance(assigned, list) or len(assigned) != len(reviewers) or set(assigned) != reviewers:
            raise ValueError(f"Work Order reviewers do not match the scene for {name}")
        gate = row.get("prerequisite")
        require_text(gate, {"kind", "message"})
        if gate["kind"] != kind:
            raise ValueError(f"Unknown Work Order prerequisite for {name}")
        choices = row.get("choices")
        if not isinstance(choices, dict) or not choices:
            raise ValueError(f"No choices for {name}")
        for key, choice in choices.items():
            if key in ids or not re.fullmatch(r"[a-z][a-z0-9_]*",key):
                raise ValueError(f"Duplicate or invalid Work Order ID {key}")
            require_text(choice, CHOICE_FIELDS)
            _validate_return_responses(choice, reviewers, name, key)
            ids.add(key)
    return ("extends RefCounted\n## Generated from data/pilot_work_orders.json.\n\nconst DISTRICTS := "
            +json.dumps(rows,ensure_ascii=False,indent="\t")+"\n")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    source=compile_catalog(json.loads(SOURCE.read_text(encoding="utf-8")))
    if TARGET.is_file() and TARGET.read_text(encoding="utf-8")==source:
        print("Work Order catalog current")
    elif args.check:
        raise SystemExit("Run tools/compile_pilot_work_orders.py to update the catalog")
    else:
        write_text(TARGET,source)
        print("Compiled existing neighborhood Work Orders")
    return 0


if __name__=="__main__":
    raise SystemExit(main())
