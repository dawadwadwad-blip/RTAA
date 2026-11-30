import argparse
import json
import re
import sys
from pathlib import Path

from atomic_output import write_json

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "data/content/wrva_unhinged.json"
DESIGN = ROOT / "design/v2_campaign.json"
REPORT = ROOT / "reports/content_check.json"

RADIO_KINDS = {"station_id", "advertisement", "radio_bit", "weather", "traffic"}
STATUSES = {"proposal_for_review", "approved"}
PLAYABLE_AREAS = {
    "Church Hill", "Shockoe Bottom", "The Fan", "Monument Avenue", "Belle Isle",
    "Scott's Addition", "Manchester", "Oregon Hill", "Downtown", "Carytown",
    "VCU/Broad Street", "Southside", "Riverfront",
}
KEY = re.compile(r"^[a-z0-9_]+(\.[a-z0-9_]+)+$")
FORBIDDEN = ("TODO", "FIXME", "lorem ipsum", "placeholder")


def load_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def faction_codes(design):
    return {group["code"] for group in design.get("groups", [])}


def _text(value):
    return isinstance(value, str) and bool(value.strip())


def check_pack(pack, design):
    """Structural and consistency audit. Returns a list of problem strings."""
    problems = []
    if pack.get("schema_version") != 1:
        problems.append("schema_version must be 1")
    if pack.get("status") not in STATUSES:
        problems.append("status must be one of " + ", ".join(sorted(STATUSES)))
    station = pack.get("station")
    if not isinstance(station, dict):
        problems.append("station is required")
    else:
        if not _text(station.get("callsign")):
            problems.append("station.callsign is required")
        if station.get("fictional") is not True:
            problems.append("station.fictional must be true; every business and caller is invented")

    codes = faction_codes(design)
    seen_ids = set()
    seen_keys = set()

    def check_identity(entry, where):
        entry_id = entry.get("id")
        if not _text(entry_id):
            problems.append(f"{where}: id is required")
        elif entry_id in seen_ids:
            problems.append(f"duplicate id {entry_id}")
        else:
            seen_ids.add(entry_id)
        key = entry.get("localisation_key")
        if not _text(key):
            problems.append(f"{where}: localisation_key is required")
        elif not KEY.match(key):
            problems.append(f"{where}: localisation_key must be dotted lowercase: {key}")
        elif key in seen_keys:
            problems.append(f"duplicate localisation_key {key}")
        else:
            seen_keys.add(key)
        if entry.get("faction") is not None and entry.get("faction") not in codes:
            problems.append(f"{where}: unknown faction {entry.get('faction')!r}")

    def check_prose(entry, field, where, low, high):
        text = entry.get(field)
        if not _text(text):
            problems.append(f"{where}: {field} is required")
            return
        if not low <= len(text) <= high:
            problems.append(f"{where}: {field} must be {low}-{high} characters, got {len(text)}")
        lowered = text.lower()
        for marker in FORBIDDEN:
            if marker.lower() in lowered:
                problems.append(f"{where}: {field} still contains {marker!r}")

    segments = pack.get("segments")
    if not isinstance(segments, list) or not segments:
        problems.append("segments must be a non-empty list")
    else:
        for index, segment in enumerate(segments):
            where = f"segment {index} ({segment.get('id', 'no id')})"
            if not isinstance(segment, dict):
                problems.append(f"segment {index}: must be an object")
                continue
            if segment.get("kind") not in RADIO_KINDS:
                problems.append(f"{where}: kind must be one of {', '.join(sorted(RADIO_KINDS))}")
            duration = segment.get("duration_s")
            if not isinstance(duration, int) or not 5 <= duration <= 90:
                problems.append(f"{where}: duration_s must be an integer from 5 to 90")
            check_identity(segment, where)
            check_prose(segment, "script", where, 20, 280)
            # Only a sponsored slot needs a faction; a station-produced bit does not.
            if segment.get("kind") == "advertisement" and segment.get("faction") is None:
                problems.append(f"{where}: an advertisement needs a sponsoring faction code")

    ambient = pack.get("ambient")
    if not isinstance(ambient, list) or not ambient:
        problems.append("ambient must be a non-empty list")
    else:
        for index, bark in enumerate(ambient):
            where = f"ambient {index} ({bark.get('id', 'no id')})"
            if not isinstance(bark, dict):
                problems.append(f"ambient {index}: must be an object")
                continue
            if bark.get("kind") != "street_bark":
                problems.append(f"{where}: kind must be street_bark")
            if bark.get("district") not in PLAYABLE_AREAS:
                problems.append(f"{where}: unknown district {bark.get('district')!r}")
            check_identity(bark, where)
            check_prose(bark, "line", where, 20, 200)
    return problems


def main():
    parser = argparse.ArgumentParser(description="Validate the WRVA-UNHINGED content pack.")
    parser.add_argument("--pack", type=Path, default=PACK)
    parser.add_argument("--report", type=Path, default=REPORT)
    args = parser.parse_args()
    for path in (args.pack, DESIGN):
        if not path.is_file():
            print(f"Missing content input: {path}", file=sys.stderr)
            return 3
    try:
        pack = load_json(args.pack)
        design = load_json(DESIGN)
        problems = check_pack(pack, design)
    except (OSError, ValueError, KeyError, TypeError) as exc:
        print(f"Content audit failed: {exc}", file=sys.stderr)
        return 1
    for problem in problems:
        print("FAIL: " + problem)
    if problems:
        print(f"{len(problems)} content problem(s).", file=sys.stderr)
        return 1
    write_json(Path(args.report), {
        "status": pack["status"],
        "segment_count": len(pack["segments"]),
        "ambient_count": len(pack["ambient"]),
        "factions_used": sorted({entry["faction"] for entry in pack["segments"] + pack["ambient"]
                                 if entry.get("faction")}),
        "districts_used": sorted({bark["district"] for bark in pack["ambient"]}),
    })
    print(f"PASS: {len(pack['segments'])} radio segment(s) and {len(pack['ambient'])} bark(s) "
          f"match the established factions, districts and tone markers.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
