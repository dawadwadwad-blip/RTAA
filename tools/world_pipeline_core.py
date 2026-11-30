"""Deterministic local build records and geometry-bound reviewed corrections."""
import copy
import hashlib
import inspect
import json
import math
import os
from pathlib import Path
import tempfile
import time


def read(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def fingerprint(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()).hexdigest()


def digest(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for block in iter(lambda: stream.read(1048576), b""):
            h.update(block)
    return h.hexdigest()


def write(path, value):
    """Atomic, unchanged-content preserving output; unique temporary files."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(value, sort_keys=True, indent=2, allow_nan=False) + "\n"
    if path.exists() and path.read_text(encoding="utf-8") == text:
        return
    fd, name = tempfile.mkstemp(prefix=path.name + ".", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(text)
        for attempt in range(8):
            try:
                os.replace(name, path)
                break
            except PermissionError:
                if attempt == 7:
                    raise
                time.sleep(min(.8, .05*2**attempt))
    finally:
        if os.path.exists(name):
            os.unlink(name)


def wall_signature(wall):
    # Preserve A/B orientation: x_m is measured in that orientation. Edge IDs
    # alone cannot protect corrections when OSM changes ring vertex order.
    return fingerprint({k: wall[k] for k in ("a_xz", "b_xz", "base_m", "roof_m", "outward_xz")})


class StageCache:
    def __init__(self, directory, force=False):
        self.directory = Path(directory)
        self.directory.mkdir(parents=True, exist_ok=True)
        self.force = force
        self.steps = []

    def run(self, name, inputs, action, outputs):
        # Hash this stage's action, not the entire orchestration/reporting file.
        # Reporting edits must not invalidate unrelated camera/detector work.
        inputs = inputs | {"stage_action_sha256":fingerprint(inspect.getsource(action).strip())}
        stamp = self.directory / (name + ".json")
        try:
            previous = read(stamp) if stamp.exists() else {}
        except (json.JSONDecodeError, UnicodeDecodeError):
            previous = {}
        if not isinstance(previous, dict):
            previous = {}
        key = fingerprint(inputs)
        start = time.perf_counter()
        valid = previous.get("key") == key and bool(previous.get("artifacts"))
        if valid:
            valid = all(Path(p).is_file() and digest(p) == h for p, h in previous["artifacts"].items())
        changed = sorted(k for k in set(inputs) | set(previous.get("inputs", {}))
                         if inputs.get(k) != previous.get("inputs", {}).get(k))
        status = "cached" if valid and not self.force else "rebuilt"
        if status == "rebuilt":
            action()
            paths = sorted(set(map(Path, outputs() if callable(outputs) else outputs)))
            if not paths or any(not p.is_file() for p in paths):
                raise ValueError("Missing stage artifacts: " + name)
            write(stamp, dict(key=key, inputs=inputs, artifacts={str(p.resolve()): digest(p) for p in paths}))
        self.steps.append(dict(name=name, status=status, changed_inputs=changed,
                               seconds=round(time.perf_counter() - start, 4)))
        return status


PROFILE_FIELDS = {"family", "source_ids", "dimension_status", "openings", "foundation",
                  "visible_interval_from_a_m", "confidence", "roof_treatment", "downspout_x_m",
                  "corner_treatment", "source_credits"}


def validate_profile(profile, wall):
    if profile.get("family") not in ("siding", "metal_upper") or not profile.get("source_ids"):
        raise ValueError("Unsupported profile family or missing source IDs")
    if wall["shared"]:
        raise ValueError("Cannot fit shared wall")
    length = wall["length_m"]
    low, high = profile.get("visible_interval_from_a_m", [0, length])
    if not 0 <= low < high <= length + .001:
        raise ValueError("Invalid visible wall interval")
    height = wall["roof_m"] - max(wall["base_m"])
    if profile["family"] == "metal_upper":
        height = min(2.4, height * .18)
    boxes = []
    for item in profile["openings"]:
        x, y = item["x_m"], item["row_fraction"] * height
        w, h = item["size_m"]
        if not all(math.isfinite(v) for v in (x, y, w, h)) or min(w, h) <= .14:
            raise ValueError("Invalid opening dimensions")
        box = (x-w/2, y-h/2, x+w/2, y+h/2)
        if box[0] < -length/2 or box[2] > length/2 or box[1] < 0 or box[3] > height:
            raise ValueError("Opening outside wall")
        if any(box[0] < b[2] and box[2] > b[0] and box[1] < b[3] and box[3] > b[1] for b in boxes):
            raise ValueError("Overlapping openings")
        boxes.append(box)


def apply_overrides(profiles, walls, document):
    if document.get("schema") != "rva-world-overrides/1" or set(document) != {"schema", "patches"}:
        raise ValueError("Expected rva-world-overrides/1")
    result, decisions, seen = copy.deepcopy(profiles), [], set()
    for patch in document["patches"]:
        required = {"wall_id", "geometry_signature", "reviewer", "evidence", "set"}
        if set(patch) != required or not patch["reviewer"] or not patch["evidence"]:
            raise ValueError("Corrections require wall identity, geometry signature, reviewer and evidence")
        wid = patch["wall_id"]
        if wid in seen or wid not in walls:
            raise ValueError("Duplicate or unknown correction wall: " + wid)
        seen.add(wid)
        if not isinstance(patch["set"], dict) or not patch["set"] or set(patch["set"]) - PROFILE_FIELDS:
            raise ValueError("Unsupported correction fields")
        if patch["geometry_signature"] != wall_signature(walls[wid]):
            # Stale edits are retained in their authored file, never rebased by guess.
            decisions.append(dict(wall_id=wid, status="needs_review", reason="geometry_changed"))
            continue
        candidate = result.get(wid, {}) | copy.deepcopy(patch["set"])
        validate_profile(candidate, walls[wid])
        result[wid] = candidate
        decisions.append(dict(wall_id=wid, status="applied", reviewer=patch["reviewer"], evidence=patch["evidence"]))
    return result, decisions
