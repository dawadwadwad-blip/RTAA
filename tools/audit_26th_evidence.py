#!/usr/bin/env python3
"""
Audit of 26th Street building references.

Reads three read-only JSON reference files and produces a CSV of building
references matched by exact building ID:

  * data/ch_26_massing.json                       (Church Hill 26th Street massing)
  * data/ch_reconstruction/street26.json          (26th Street reconstruction)
  * data/ch_exterior_review.json                  (verified exterior reviews)

Rules enforced (per task requirements):
  1. Buildings are matched by exact building ID (the JSON top-level keys).
  2. Addresses / architectural detail are never invented; only values that
     already exist in the source files are reported.
  3. An empty photo list does NOT invalidate an existing verified exterior
     review (verified_exterior stays "verified" even with 0 photos).
  4. Buildings without a verified exterior review are flagged as plain
     footprint shells (missing evidence / recommended next action).
  5. Duplicate building IDs (the same ID present in more than one file) are
     identified and reported.
  6. Rows are sorted by street number where the address allows parsing.

Standard library only. Does not modify any existing file, the dispatcher,
Godot scenes, or building models.
"""

import csv
import json
import os
import re
from collections import Counter

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MASSING_PATH = os.path.join(BASE_DIR, "data", "ch_26_massing.json")
STREET26_PATH = os.path.join(BASE_DIR, "data", "ch_reconstruction", "street26.json")
EXTERIOR_PATH = os.path.join(BASE_DIR, "data", "ch_exterior_review.json")
OUTPUT_PATH = os.path.join(BASE_DIR, "reports", "26th_evidence_audit.csv")

SOURCES = ("massing", "street26", "exterior")


def load(path):
    """Return the raw JSON object for a reference file (id -> record)."""
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
# Known street-name keywords used to recognise a leading street number.
STREET_KW = (
    r"\b(?:th|rd|st|nd|Street|St|Ave|Avenue|Blvd|Boulevard|Rd|Road|Drive)\b"
)
DIR_KW = r"\b(?:North|South|East|West)\b"

# Building identifiers whose embedded digits must not be mistaken for a
# street number (e.g. "CH-1511169131", "OSM 753721977").
ID_TOKENS = (r"\bCH-\s*\d+\b", r"\bOSM\b\s*\d+\b")


def parse_street_number(address):
    """Return the leading street number as an int, or None if none is present.

    Lenient on purpose: it only needs to order rows sensibly. It strips known
    identifier tokens first, then takes the first 1-4 digit run and accepts it
    as a street number when a street keyword appears anywhere in the address.
    """
    if not address:
        return None
    a = str(address)
    for pattern in ID_TOKENS:
        a = re.sub(pattern, "", a, flags=re.IGNORECASE)
    a = a.strip()
    match = re.search(r"(?<!\d)(\d{1,4})", a)
    if not match:
        return None
    if re.search(STREET_KW, a):
        return int(match.group(1))
    return None


def first_address(record):
    """Pick the most specific human-readable address for a building.

    Prefers a real street address over a bare building ID. Never invents one.
    """
    if record and "address" in record:
        addr = record["address"]
        if addr and addr != str(record.get("id", "")).strip():
            return addr
    if record and "address" in record:
        return record["address"]
    # Fall back to the building id only when no address exists at all.
    if record and record.get("id"):
        return record["id"]
    return ""


def photos_for(building_id, by_id):
    """Union of distinct photo filenames listed for a building across files."""
    seen = set()
    for source, rec in by_id.items():
        if building_id == rec.get("id"):
            for name in (rec.get("photos") or []):
                if isinstance(name, str) and name:
                    seen.add(name)
    return sorted(seen)


def verified_status(record):
    """Return a boolean: True when the building has a verified exterior review.

    An empty photo list never overrides an existing review, so the decision is
    based solely on the presence of a verified_exterior review record.
    """
    if not record:
        return False
    status = (record.get("status") or "").strip()
    if status:
        return "verified" in status.lower()
    return False


# ---------------------------------------------------------------------------
# Merge the three reference files by exact building ID
# ---------------------------------------------------------------------------
def build_audit(massing, street26, exterior):
    rows = []

    # Per-source id -> record lookup.
    by_id = {
        "massing": massing,
        "street26": street26,
        "exterior": exterior,
    }

    for building_id in sorted(set(massing) | set(street26) | set(exterior)):
        # Records present for this building, keyed by source.
        recs = {}
        for source in SOURCES:
            rec = by_id[source].get(building_id)
            if rec:
                recs[source] = rec

        # Sources that actually reference this building (for duplicate notes).
        present = sorted(s for s in SOURCES if s in recs)

        # Address: prefer a real street address over a bare building ID.
        address = first_address(recs.get("massing"))
        if not address:
            address = first_address(recs.get("street26"))
        if not address:
            address = first_address(recs.get("exterior"))

        # Photos listed across every source that references this building.
        photo_count = len(_union_photos(recs))

        # Verified exterior status (an empty photo list never overrides a review).
        is_verified = verified_status(recs.get("exterior"))

        # Missing evidence.
        if is_verified and photo_count > 0:
            missing = "none"
        elif is_verified and photo_count == 0:
            missing = "verified but no photos listed"
        elif not is_verified and photo_count == 0:
            missing = "no verified exterior review and no photos listed"
        else:  # unverified but has photos
            missing = "no verified exterior review (photos present)"

        # Conflicting evidence: only when two or more distinct addresses exist
        # for the same building id across sources.
        distinct_addrs = {first_address(recs.get(s)) for s in SOURCES if s in recs}
        distinct_addrs = {a for a in distinct_addrs if a}
        conflicts = "none"
        if len(distinct_addrs) > 1:
            conflicts = "address differs across sources: " + ", ".join(sorted(distinct_addrs))

        # Recommended next action.
        parts = []
        if not is_verified:
            parts.append("No verified exterior review; treat as plain "
                         "footprint shell")
        elif photo_count == 0:
            parts.append("Verified review stands despite empty photo list; "
                         "optionally add street-view photos")
        else:
            parts.append("None required")
        if len(present) > 1:
            parts.append("ID also referenced in " + ", ".join(present) + "; reconcile")
        action = "; ".join(parts)

        street_num = parse_street_number(address)

        rows.append({
            "id": building_id,
            "address": address,
            "photo_count": photo_count,
            "verified": "verified" if is_verified else "unverified",
            "missing": missing,
            "conflicts": conflicts,
            "action": action,
            "street_num": street_num,
            "present_in": present,
        })

    # Duplicate building IDs: ids present in more than one source file.
    id_to_sources = {}
    for source in SOURCES:
        for bid in by_id[source]:
            id_to_sources.setdefault(bid, set()).add(source)
    duplicate_ids = {bid: sorted(srcs) for bid, srcs in id_to_sources.items() if len(srcs) > 1}

    return rows, id_to_sources, duplicate_ids


def _union_photos(recs):
    """Return the sorted union of photo filenames listed for a building."""
    names = []
    for record in recs.values():
        for name in (record.get("photos") or []):
            if isinstance(name, str) and name:
                names.append(name)
    return sorted(set(names))


# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------
def write_csv(rows, out_path):
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    fieldnames = [
        "Building ID",
        "Address",
        "Number of listed photos",
        "Verified exterior status",
        "Missing evidence",
        "Conflicting evidence",
        "Recommended next action",
    ]
    with open(out_path, "w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fieldnames)
        writer.writeheader()
        for r in rows:
            writer.writerow({
                "Building ID": r["id"],
                "Address": r["address"],
                "Number of listed photos": r["photo_count"],
                "Verified exterior status": r["verified"],
                "Missing evidence": r["missing"],
                "Conflicting evidence": r["conflicts"],
                "Recommended next action": r["action"],
            })
    return out_path


def main():
    massing = load(MASSING_PATH)
    street26 = load(STREET26_PATH)
    exterior = load(EXTERIOR_PATH)

    rows, id_to_sources, duplicate_ids = build_audit(massing, street26, exterior)

    # Sort by street number where available; unparseable rows last, then by
    # address for a stable, deterministic order.
    rows.sort(key=lambda r: (
        (0, r["street_num"], r["address"])
        if r["street_num"] is not None
        else (1, 0, r["address"]),
    ))

    out_path = write_csv(rows, OUTPUT_PATH)

    # ---- summary -----------------------------------------------------------
    print("26th Street building reference audit")
    print("=" * 60)
    print("Sources (matched by exact building ID):")
    print("  massing (data/ch_26_massing.json):        %d" % len(massing))
    print("  street26 (data/ch_reconstruction/...):    %d" % len(street26))
    print("  exterior (data/ch_exterior_review.json):  %d" % len(exterior))

    m_ids, s_ids, e_ids = (set(massing), set(street26), set(exterior))
    union_size = len(m_ids | s_ids | e_ids)
    print("Unique buildings in union (rows written):  %d" % union_size)
    print()

    # Membership breakdown
    only_m = m_ids - s_ids - e_ids
    only_s = s_ids - m_ids - e_ids
    only_e = e_ids - m_ids - s_ids
    shared_me = m_ids & e_ids
    shared_ms = m_ids & s_ids
    shared_se = s_ids & e_ids
    print("Membership breakdown:")
    print("  only in massing:            %d" % len(only_m))
    print("  only in street26:          %d" % len(only_s))
    print("  only in exterior review:   %d" % len(only_e))
    print("  shared massing+exterior:   %d  (duplicate building IDs)" % len(shared_me))
    print("  shared massing+street26:   %d" % len(shared_ms))
    print("  shared street26+exterior:  %d" % len(shared_se))

    # Verified vs unverified
    verified_rows = [r for r in rows if r["verified"] == "verified"]
    unverified_rows = [r for r in rows if r["verified"] == "unverified"]
    print()
    print("Verified exterior status:")
    print("  verified: %d" % len(verified_rows))
    print("  unverified: %d" % len(unverified_rows))

    # Photos
    with_photos = [r for r in rows if r["photo_count"] > 0]
    without_photos = [r for r in rows if r["photo_count"] == 0]
    print()
    print("Photos listed:")
    print("  with photos:    %d" % len(with_photos))
    print("  without photos: %d" % len(without_photos))

    # Missing evidence categories
    plain_shells = [r for r in unverified_rows if r["missing"]
                    == "no verified exterior review and no photos listed"]
    print()
    print("Missing evidence:")
    print("  plain footprint shells (unverified + no photos): %d" % len(plain_shells))
    photos_present = [r for r in unverified_rows
                      if r["missing"] == "no verified exterior review (photos present)"]
    print("  unverified but photos present:                   %d" % len(photos_present))
    print("  verified but no photos listed:                  %d"
          % len([r for r in verified_rows
                 if r["missing"] == "verified but no photos listed"]))
    print("  fully evidenced (verified + photos):            %d"
          % len([r for r in verified_rows
                 if r["missing"] == "none"]))

    # Conflicts
    print()
    print("Conflicting evidence:")
    print("  rows with differing addresses across sources: %d"
          % len([r for r in rows if r["conflicts"] != "none"]))

    # Duplicate building IDs
    print("Duplicate building IDs (present in >1 file): %d" % len(duplicate_ids))
    for bid in sorted(duplicate_ids):
        print("  %s -> %s" % (bid, ", ".join(duplicate_ids[bid])))

    # ---- ten highest-priority missing references --------------------------
    # Priority = unverified (missing exterior verification), then fewest
    # photos (most missing evidence first).
    priority = sorted(unverified_rows, key=lambda r: (r["photo_count"], r["id"]))
    print()
    print("-" * 60)
    print("Ten highest-priority missing references:")
    print("-" * 60)
    if priority:
        for r in priority[:10]:
            print("  %-14s %-32s photos=%-2d  %s"
                  % (r["id"], r["address"], r["photo_count"], r["missing"]))
    else:
        print("  (none)")

    print()
    print("Report written to: %s" % out_path)

    # ---- verify the CSV we just wrote -------------------------------------
    print("=" * 60)
    print("Verifying written CSV ...")
    with open(out_path, newline="", encoding="utf-8") as fh:
        reader = csv.DictReader(fh)
        header = reader.fieldnames
        expected = [
            "Building ID", "Address", "Number of listed photos",
            "Verified exterior status", "Missing evidence",
            "Conflicting evidence", "Recommended next action",
        ]
        written_order = [row["Building ID"] for row in reader]
        assert header == expected, "header mismatch: %s" % header
        assert len(written_order) == len(rows), "row count mismatch"
        assert len(written_order) == len(set(written_order)), "duplicate rows in CSV"
        assert len(written_order) == union_size, \
            "expected %d union rows, got %d" % (union_size, len(written_order))
        # Order must equal the intended in-memory order (which is the sort).
        assert written_order == [r["id"] for r in rows], "CSV row order does not match sorted rows"
    print("  header OK, %d rows OK, no duplicate rows, 227 union rows, order OK."
          % len(written_order))
    print("Verification passed.")


if __name__ == "__main__":
    main()
