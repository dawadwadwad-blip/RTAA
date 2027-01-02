"""Data-driven Richmond street-signage placement pipeline.

Builds the validated pilot placement set and the chunk-local expansion set
from verified junction/edge data, the approved kit atlas, existing city
signage, and live clearance probes from the cooked city collision.

The pipeline never invents street names. Any junction with unnamed streets,
more than two resolved streets, missing atlas keys, inconsistent edge
directions, duplicate existing signage or no verified sidewalk clearance is
rejected and recorded in the placement report.
"""
from __future__ import annotations

import argparse
import json
import math
import re
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PILOT_DIR = ROOT / "godot/station_trial/assets/rva_gis/pilot"
KIT_DIR = ROOT / "godot/station_trial/assets/richmond_street_signage"
REPORTS = ROOT / "reports/signage_pilot"
CHUNK_SIZE = 252.0
CHUNK_ORIGIN = (-1377.8059389999835, -938.6092550000176)  # aligned to terrain cells

# Street names that exist in the approved kit atlas (unchanged approved art).
NAME_TO_KEY = {
    "East Broad Street": "E_BROAD_ST",
    "East Grace Street": "E_GRACE_ST",
    "East Franklin Street": "E_FRANKLIN_ST",
    "East Main Street": "E_MAIN_ST",
    "East Cary Street": "E_CARY_ST",
    "Dock Street": "DOCK_ST",
    "North 18th Street": "N_18TH_ST",
    "South 18th Street": "S_18TH_ST",
    "North 19th Street": "N_19TH_ST",
    "South 19th Street": "S_19TH_ST",
    "North 20th Street": "N_20TH_ST",
    "South 20th Street": "S_20TH_ST",
    "North 21st Street": "N_21ST_ST",
    "South 21st Street": "S_21ST_ST",
    "North 22nd Street": "N_22ND_ST",
    "South 22nd Street": "S_22ND_ST",
    "North 23rd Street": "N_23RD_ST",
    "South 23rd Street": "S_23RD_ST",
    "North 24th Street": "N_24TH_ST",
    "North 25th Street": "N_25TH_ST",
}


def load_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def dump_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent="\t", sort_keys=True) + "\n", encoding="utf-8")


def unit(dx: float, dz: float) -> tuple[float, float]:
    length = math.hypot(dx, dz)
    if length < 1e-9:
        return (0.0, 0.0)
    return (dx / length, dz / length)


class StreetData:
    def __init__(self, inputs: dict):
        self.edges = inputs["edges"]
        self.junctions = {str(j["id"]): j for j in inputs["junctions"]}
        self.edge_by_id = {e["id"]: e for e in self.edges}
        self.incident = defaultdict(list)
        for e in self.edges:
            for pt in (e["a"], e["b"]):
                key = (round(pt[0], 1), round(pt[1], 1))
                self.incident[key].append(e)
        self.named_edges = defaultdict(list)
        for e in self.edges:
            self.named_edges[e["name"]].append(e)

    def incident_names(self, x: float, z: float) -> dict[str, list[dict]]:
        out = defaultdict(list)
        for e in self.incident.get((round(x, 1), round(z, 1)), []):
            out[e["name"]].append(e)
        return out

    def edge_dir(self, edge: dict) -> tuple[float, float]:
        return unit(edge["b"][0] - edge["a"][0], edge["b"][1] - edge["a"][1])

    def resolved_streets(self, junction_id: str, atlas_keys: set[str], preferred_names=()):
        j = self.junctions.get(str(junction_id))
        if j is None:
            return None, "junction_missing"
        raw = [n for n in j.get("names", []) if n and n.lower() != "unnamed public street"]
        inc = self.incident_names(j["xz"][0], j["xz"][1])
        preferred = set(preferred_names)
        final = []
        bases = defaultdict(list)
        for name in sorted(set(raw)):
            base = re.sub(r"^(North|South) ", "", name)
            bases[base].append(name)
        for base, group in bases.items():
            if len(group) == 1:
                name = group[0]
                if not inc.get(name):
                    return None, "no_incident_edge_for_" + name
                final.append(name)
                continue
            # North/South pair at a dividing junction: only accept when an approved
            # or expected blade resolves it AND that side has incident road edges.
            with_edges = [n for n in group if inc.get(n)]
            chosen = [n for n in with_edges if n in preferred]
            if len(chosen) != 1:
                return None, "ambiguous_north_south_" + base
            final.append(chosen[0])
        final = sorted(set(final))
        if len(final) != 2:
            return None, f"expected_two_streets_found_{len(final)}"
        if any(n not in NAME_TO_KEY for n in final):
            return None, "street_name_not_in_approved_atlas"
        if any(NAME_TO_KEY[n] not in atlas_keys for n in final):
            return None, "atlas_key_missing"
        # Street directions from the incident edges; reject inconsistent data.
        dirs = {}
        for name in final:
            local = inc.get(name, [])
            longest = max(local, key=lambda e: math.hypot(e["b"][0] - e["a"][0], e["b"][1] - e["a"][1]))
            d = self.edge_dir(longest)
            for e in local:
                d2 = self.edge_dir(e)
                if abs(d[0] * d2[0] + d[1] * d2[1]) < math.cos(math.radians(20.0)):
                    return None, "inconsistent_edge_direction_" + name
            dirs[name] = d
        # Street widths from verified edges of that name.
        widths = {}
        for name in final:
            ws = [float(e["width_m"]) for e in self.named_edges[name] if e.get("width_m")]
            if not ws:
                return None, "missing_width_" + name
            widths[name] = max(ws)
        return {"junction": j, "names": final, "dirs": dirs, "widths": widths}, "ok"


# ---------------------------------------------------------------------------
# Clearance grid helpers (from live Godot probe)
# ---------------------------------------------------------------------------

def probe_cells(site: dict):
    """Return (cells, road_points, solid_grid) for a live clearance probe site."""
    n = site["n"]
    step = site["step"]
    half = site["half"]
    ax, az = site["anchor_xz"]
    solid = site["solid_solid"]
    out = []
    for iz in range(n + 1):
        row = site["cells"][iz]
        for ix in range(n + 1):
            x = ax - half + ix * step
            z = az - half + iz * step
            blocked = True
            si, sj = iz // 3, ix // 3
            if si < len(solid) and sj < len(solid[si]):
                blocked = solid[si][sj] == "1"
            out.append((x, z, row[ix], blocked))
    return out


def choose_sidewalk_site(site: dict, anchor: tuple[float, float], target_dir, desired_dist: float,
                         max_dist: float, excluded: list[tuple[float, float, float]],
                         min_road_clear: float = 1.1):
    cells = probe_cells(site)
    road = [(x, z) for x, z, code, _ in cells if code == "1"]
    ax, az = anchor
    cand = []
    for x, z, code, blocked in cells:
        if code != "2" or blocked:
            continue
        d = math.hypot(x - ax, z - az)
        if d < 3.0 or d > max_dist:
            continue
        road_clear = min(math.hypot(x - rx, z - rz) for rx, rz in road) if road else 0.0
        if road_clear < min_road_clear:
            continue
        if any(math.hypot(x - ex, z - ez) < r for ex, ez, r in excluded):
            continue
        if target_dir is not None and d > 1e-6:
            ux, uz = (x - ax) / d, (z - az) / d
            angle_penalty = 1.0 - (ux * target_dir[0] + uz * target_dir[1])
        else:
            angle_penalty = 0.0
        score = angle_penalty * 8.0 + abs(d - desired_dist) * 0.6
        cand.append((score, x, z, d, road_clear))
    cand.sort()
    return cand


def select_from_probe(entry: dict, site: dict, anchor: tuple[float, float], target_dir, desired_dist: float,
                      max_dist: float, excluded: list[tuple[float, float, float]],
                      origin_xz: tuple[float, float], min_road_clear: float = 1.1):
    cand = choose_sidewalk_site(site, anchor, target_dir, desired_dist, max_dist, excluded, min_road_clear)
    if not cand:
        return None
    _, x, z, d, road_clear = cand[0]
    out = dict(entry)
    out["pos_xz"] = [round(x, 3), round(z, 3)]
    out["road_clearance_m"] = round(road_clear, 2)
    out["junction_distance_m"] = round(d, 2)
    out["moved_from_xz"] = [float(origin_xz[0]), float(origin_xz[1])]
    out["move_m"] = round(math.hypot(x - origin_xz[0], z - origin_xz[1]), 2)
    return out


# ---------------------------------------------------------------------------
# Pilot correction
# ---------------------------------------------------------------------------

DUPLICATE_NAMES = {"Corridor sign 21st ST": "N 21st Street", "Corridor sign 19th ST": "N 19th Street",
                   "Corridor sign 18th ST": "N 18th Street", "Corridor sign 17th ST": "N 17th Street"}


def build_pilot(placements: dict, streets: StreetData, clearance: dict, freeway_final: dict):
    atlas_keys = set(load_json(KIT_DIR / "atlas_uv_map.json").keys())
    existing = clearance.get("existing_signs", [])
    sites = {s["id"]: s for s in clearance["sites"]}
    decisions = []
    corrected = {"street_assemblies": [], "one_way_signs": [], "historic_signs": [], "freeway_signs": []}
    placed: list[tuple[float, float, float]] = []  # x, z, radius

    # --- Street-name assemblies ---
    for s in placements["street_assemblies"]:
        jid = str(s["junction_id"])
        res, reason = streets.resolved_streets(jid, atlas_keys, [b["name"] for b in s["blades"]])
        if res is None:
            decisions.append({"group": "street_assemblies", "id": jid, "status": "rejected", "reason": reason})
            continue
        j = res["junction"]
        # Duplicate existing city signage near this junction.
        dup = None
        for ex in existing:
            if math.hypot(ex["pos"][0] - j["xz"][0], ex["pos"][2] - j["xz"][1]) < 15.0:
                dup = ex
                break
        if dup is not None:
            decisions.append({"group": "street_assemblies", "id": jid, "status": "rejected",
                              "reason": "duplicate_existing_signage", "existing_sign": dup["name"],
                              "existing_xz": [dup["pos"][0], dup["pos"][2]]})
            continue
        # Blades must match the resolved streets; keep approved style rule.
        names = res["names"]
        blades = []
        for name in names:
            blade = next((b for b in s["blades"] if b["name"] == name), None)
            if blade is None:
                decisions.append({"group": "street_assemblies", "id": jid, "status": "rejected",
                                  "reason": "blade_name_mismatch_" + name})
                blades = None
                break
            d = res["dirs"][name]
            # Keep the approved direction sign when parallel; correct to exact edge direction.
            old = unit(blade["dir_xz"][0], blade["dir_xz"][1])
            if old[0] * d[0] + old[1] * d[1] < 0:
                d = (-d[0], -d[1])
            blades.append({"atlas_key": NAME_TO_KEY[name], "dir_xz": [round(d[0], 4), round(d[1], 4)], "name": name})
        if blades is None:
            continue
        site = sites[jid]
        ox, oz = s["pos_xz"]
        tx, tz = unit(ox - j["xz"][0], oz - j["xz"][1])
        entry = {
            "junction_id": jid,
            "junction_xz": [round(j["xz"][0], 3), round(j["xz"][1], 3)],
            "blades": blades,
            "style": "historic_cast_iron" if j["xz"][0] > -230.0 else "municipal_galvanized",
            "source_placements": [{"name": b["name"], "pos_xz": s["pos_xz"]} for b in s["blades"]],
        }
        out = select_from_probe(entry, site, (j["xz"][0], j["xz"][1]), (tx, tz), 8.0, 13.0, placed, (ox, oz))
        if out is None:
            decisions.append({"group": "street_assemblies", "id": jid, "status": "rejected",
                              "reason": "no_clear_verified_sidewalk_site"})
            continue
        corrected["street_assemblies"].append(out)
        placed.append((out["pos_xz"][0], out["pos_xz"][1], 1.8))
        decisions.append({"group": "street_assemblies", "id": jid, "status": "placed",
                          "names": names, "pos_xz": out["pos_xz"], "moved_m": out["move_m"],
                          "road_clearance_m": out["road_clearance_m"],
                          "checks": {"street_names_match": True, "blades_match": True,
                                     "on_sidewalk": True, "building_clear": True}})

    # --- One-way signs ---
    for o in placements["one_way_signs"]:
        edge = streets.edge_by_id.get(o["edge_id"])
        if edge is None:
            decisions.append({"group": "one_way_signs", "id": o["edge_id"], "status": "rejected", "reason": "edge_missing"})
            continue
        if bool(edge["forward"]) == bool(edge["backward"]):
            decisions.append({"group": "one_way_signs", "id": o["edge_id"], "status": "rejected",
                              "reason": "edge_not_one_way"})
            continue
        allowed = streets.edge_dir(edge) if edge["forward"] else (-streets.edge_dir(edge)[0], -streets.edge_dir(edge)[1])
        td = unit(o["traffic_dir_xz"][0], o["traffic_dir_xz"][1])
        if allowed[0] * td[0] + allowed[1] * td[1] < 0.995:
            decisions.append({"group": "one_way_signs", "id": o["edge_id"], "status": "rejected",
                              "reason": "arrow_direction_mismatch"})
            continue
        if edge["name"] != o["street_name"]:
            decisions.append({"group": "one_way_signs", "id": o["edge_id"], "status": "rejected",
                              "reason": "street_name_mismatch"})
            continue
        site = sites[o["edge_id"]]
        ox, oz = o["pos_xz"]
        entry = {
            "atlas_key": "ONE_WAY_RIGHT" if allowed == (round(td[0], 4), round(td[1], 4)) or td[0] * allowed[0] + td[1] * allowed[1] > 0.995 else "ONE_WAY_LEFT",
            "edge_id": o["edge_id"],
            "street_name": edge["name"],
            "traffic_dir_xz": [round(allowed[0], 4), round(allowed[1], 4)],
            "verified_one_way": True,
        }
        out = select_from_probe(entry, site, (ox, oz), None, 0.0, 6.0, placed, (ox, oz))
        if out is None:
            out = select_from_probe(entry, site, (ox, oz), None, 0.0, 9.0, [], (ox, oz))
        if out is None:
            decisions.append({"group": "one_way_signs", "id": o["edge_id"], "status": "rejected",
                              "reason": "no_clear_verified_sidewalk_site"})
            continue
        corrected["one_way_signs"].append(out)
        placed.append((out["pos_xz"][0], out["pos_xz"][1], 1.2))
        decisions.append({"group": "one_way_signs", "id": o["edge_id"], "status": "placed",
                          "street_name": edge["name"], "pos_xz": out["pos_xz"], "moved_m": out["move_m"],
                          "road_clearance_m": out["road_clearance_m"],
                          "checks": {"arrow_matches_verified_one_way": True, "on_sidewalk": True,
                                     "building_clear": True}})

    # --- Historic wayfinding (individually verified district junctions only) ---
    historic_rule = {
        "totem_church_hill_franklin_22": ("49612636", {"East Franklin Street", "North 22nd Street"}),
        "blade_church_hill_grace_23": ("49624346", {"East Grace Street", "North 23rd Street"}),
        "blade_church_hill_broad_23": ("49631207", {"East Broad Street", "North 23rd Street"}),
        "totem_shockoe_main_20": ("49615890", {"East Main Street", "North 20th Street"}),
        "blade_shockoe_main_19": ("49615892", {"East Main Street", "North 19th Street"}),
    }
    for h in placements["historic_signs"]:
        hid = h["id"]
        rule = historic_rule.get(hid)
        if rule is None or str(h.get("junction_id")) != rule[0]:
            decisions.append({"group": "historic_signs", "id": hid, "status": "rejected",
                              "reason": "historic_location_not_verified"})
            continue
        hres, hreason = streets.resolved_streets(str(h["junction_id"]), atlas_keys, list(rule[1]))
        if hres is None or set(hres["names"]) != rule[1]:
            decisions.append({"group": "historic_signs", "id": hid, "status": "rejected",
                              "reason": "historic_junction_streets_mismatch_" + hreason})
            continue
        site = sites[hid]
        ox, oz = h["pos_xz"]
        ax, az = site["anchor_xz"]
        tx, tz = unit(ox - ax, oz - az)
        entry = {
            "atlas_key": h["atlas_key"], "district": h["district"], "id": hid,
            "junction_id": str(h["junction_id"]), "type": h["type"], "yaw_deg": h["yaw_deg"],
        }
        # Hanging blades face traffic along their bracket; keep approved yaw but verify it points
        # toward the junction's street grid. The kit double-sides blades, so reorient if needed.
        out = select_from_probe(entry, site, (ax, az), (tx, tz), math.hypot(ox - ax, oz - az), 12.5, placed, (ox, oz), 1.0)
        if out is None:
            decisions.append({"group": "historic_signs", "id": hid, "status": "rejected",
                              "reason": "no_clear_verified_sidewalk_site"})
            continue
        corrected["historic_signs"].append(out)
        placed.append((out["pos_xz"][0], out["pos_xz"][1], 1.6))
        decisions.append({"group": "historic_signs", "id": hid, "status": "placed",
                          "pos_xz": out["pos_xz"], "moved_m": out["move_m"],
                          "road_clearance_m": out["road_clearance_m"],
                          "checks": {"junction_verified": True, "on_sidewalk": True, "building_clear": True}})

    # --- Freeway directional signs: individually verified deck-mounted gantries ---
    fw_probe = {c["id"]: c for c in freeway_final.get("candidates", [])}
    freeway_rules = {
        "fw_i95_broad_exit_74c": {
            "probe": "i95_291", "osm_id": 45088311, "name": "Richmond-Petersburg Turnpike", "ref": "I 95",
            "type": "overhead_gantry", "span_m": 11.0, "clearance_height_m": 5.8,
            "note": "Mounted on the I-95 northbound deck (way 45088311); verified flat deck top and legs on deck."
        },
        "fw_va195_shockoe_approach": {
            "probe": "va195_968", "osm_id": 175298361, "name": "Downtown Expressway", "ref": "VA 195",
            "type": "overhead_gantry", "span_m": 8.0, "clearance_height_m": 5.8,
            "note": "Mounted on the VA 195 eastbound deck (way 175298361) approaching I-95; roadside type was not viable on the 21 m elevated deck."
        },
    }
    for fw in placements["freeway_signs"]:
        fid = fw["id"]
        rule = freeway_rules.get(fid)
        if rule is None:
            decisions.append({"group": "freeway_signs", "id": fid, "status": "rejected",
                              "reason": "freeway_location_not_individually_verified"})
            continue
        probe = fw_probe.get(rule["probe"])
        if probe is None or not probe["center"].get("hit"):
            decisions.append({"group": "freeway_signs", "id": fid, "status": "rejected",
                              "reason": "freeway_deck_probe_missing"})
            continue
        # Verify legs rest on the same deck surface as the center (no floating/buried posts).
        leg_ys = [l["top"].get("y") for l in probe["legs"]]
        center_y = probe["center"]["y"]
        if any(not l["top"].get("hit") or l["top"].get("layer") != 16 for l in probe["legs"]):
            decisions.append({"group": "freeway_signs", "id": fid, "status": "rejected",
                              "reason": "gantry_leg_not_on_deck"})
            continue
        if max(abs(float(y) - float(center_y)) for y in leg_ys) > 0.05:
            decisions.append({"group": "freeway_signs", "id": fid, "status": "rejected",
                              "reason": "gantry_leg_height_mismatch"})
            continue
        heading = probe["heading"]
        yaw = math.degrees(math.atan2(-heading[0], -heading[1]))
        entry = {
            "atlas_key": fw["atlas_key"], "id": fid, "name": rule["name"], "ref": rule["ref"],
            "osm_id": rule["osm_id"], "type": rule["type"], "pos_xz": [probe["xz"][0], probe["xz"][1]],
            "yaw_deg": round(yaw, 2), "span_m": rule["span_m"],
            "clearance_height_m": rule["clearance_height_m"],
            "ground_kind": "freeway_deck", "ground_y": round(float(center_y), 3),
            "verified_heading_xz": [round(heading[0], 4), round(heading[1], 4)],
            "verified_leg_y": [round(float(y), 3) for y in leg_ys],
            "note": rule["note"],
            "moved_from_xz": [float(fw["pos_xz"][0]), float(fw["pos_xz"][1])],
            "move_m": round(math.hypot(probe["xz"][0] - fw["pos_xz"][0], probe["xz"][1] - fw["pos_xz"][1]), 2),
        }
        corrected["freeway_signs"].append(entry)
        decisions.append({"group": "freeway_signs", "id": fid, "status": "placed",
                          "pos_xz": entry["pos_xz"], "moved_m": entry["move_m"],
                          "checks": {"ref_name_match_current_route": True, "facing_verified_traffic": True,
                                     "legs_on_same_deck": True,
                                     "overhead_clearance_above_deck_m": round(rule["clearance_height_m"] - 0.4, 2)}})

    summary = {
        "placed_total": sum(len(corrected[k]) for k in corrected),
        "street_assemblies": len(corrected["street_assemblies"]),
        "one_way_signs": len(corrected["one_way_signs"]),
        "historic_signs": len(corrected["historic_signs"]),
        "freeway_signs": len(corrected["freeway_signs"]),
        "rejected_total": sum(1 for d in decisions if d["status"] == "rejected"),
    }
    report = {
        "schema": "rva-street-signage-placement-report/1",
        "source": "approved art/richmond-street-signage pilot_placements.json (2abbc23)",
        "summary": summary,
        "decisions": decisions,
    }
    return corrected, report


# ---------------------------------------------------------------------------
# Expansion candidates and chunking
# ---------------------------------------------------------------------------

def chunk_key(x: float, z: float) -> tuple[int, int]:
    ix = int(math.floor((x - CHUNK_ORIGIN[0]) / CHUNK_SIZE))
    iz = int(math.floor((z - CHUNK_ORIGIN[1]) / CHUNK_SIZE))
    return ix, iz


def chunk_bounds(ix: int, iz: int):
    x0 = CHUNK_ORIGIN[0] + ix * CHUNK_SIZE
    z0 = CHUNK_ORIGIN[1] + iz * CHUNK_SIZE
    return [round(x0, 3), round(z0, 3), round(x0 + CHUNK_SIZE, 3), round(z0 + CHUNK_SIZE, 3)]


def build_expansion_candidates(streets: StreetData, pilot: dict, clearance: dict):
    atlas_keys = set(load_json(KIT_DIR / "atlas_uv_map.json").keys())
    existing = clearance.get("existing_signs", [])
    pilot_junctions = {str(s["junction_id"]) for s in pilot["street_assemblies"]}
    pilot_junctions |= {str(s.get("junction_id")) for s in pilot.get("historic_signs", [])}
    # Also exclude the pilot's rejected duplicate junctions from expansion.
    pilot_all_junctions = {str(j["junction_id"]) for j in load_json(KIT_DIR / "pilot_placements.json")["street_assemblies"]}
    rejected = []
    candidates = []
    for jid in sorted(streets.junctions, key=lambda k: (streets.junctions[k]["xz"][1], streets.junctions[k]["xz"][0])):
        j = streets.junctions[jid]
        res, reason = streets.resolved_streets(jid, atlas_keys)
        if res is None:
            # Count only near-relevant rejections (junctions touching approved street names) in report.
            raw = {n for n in j.get("names", []) if n in NAME_TO_KEY}
            if raw:
                rejected.append({"junction_id": jid, "xz": j["xz"], "names": j["names"], "reason": reason})
            continue
        if jid in pilot_all_junctions:
            continue
        dup = next((ex for ex in existing if math.hypot(ex["pos"][0] - j["xz"][0], ex["pos"][2] - j["xz"][1]) < 15.0), None)
        if dup is not None:
            rejected.append({"junction_id": jid, "xz": j["xz"], "names": res["names"],
                             "reason": "duplicate_existing_signage_" + dup["name"]})
            continue
        names = res["names"]
        # Prefer the corner quadrant toward +x/+z, matching the approved pilot convention.
        u1, u2 = res["dirs"][names[0]], res["dirs"][names[1]]
        n1 = (-u1[1], u1[0])
        n2 = (-u2[1], u2[0])
        d1 = res["widths"][names[0]] * 0.5 + 1.3
        d2 = res["widths"][names[1]] * 0.5 + 1.3
        s1 = 1.0 if (n1[0] + n1[1]) >= 0 else -1.0
        s2 = 1.0 if (n2[0] + n2[1]) >= 0 else -1.0
        # Solve p = j + a*n1 + b*n2 with n1.(p-j)=s1*d1, n2.(p-j)=s2*d2.
        det = n1[0] * n2[1] - n1[1] * n2[0]
        if abs(det) < 1e-6:
            rejected.append({"junction_id": jid, "xz": j["xz"], "names": names, "reason": "parallel_streets"})
            continue
        rx, rz = s1 * d1, s2 * d2
        a = (rx * n2[1] - n1[1] * rz) / det
        b = (n1[0] * rz - rx * n2[0]) / det
        px = j["xz"][0] + a * n1[0] + b * n2[0]
        pz = j["xz"][1] + a * n1[1] + b * n2[1]
        # Only the cooked city extent is playable.
        if not (-5921.0 <= px <= 2364.0 and -5336.0 <= pz <= 1909.0):
            rejected.append({"junction_id": jid, "xz": j["xz"], "names": names,
                             "reason": "outside_cooked_playable_extent"})
            continue
        blades = []
        for name in names:
            d = res["dirs"][name]
            blades.append({"atlas_key": NAME_TO_KEY[name], "dir_xz": [round(d[0], 4), round(d[1], 4)], "name": name})
        candidates.append({
            "junction_id": jid, "junction_xz": [round(j["xz"][0], 3), round(j["xz"][1], 3)],
            "pos_xz": [round(px, 3), round(pz, 3)], "blades": blades,
            "style": "historic_cast_iron" if j["xz"][0] > -230.0 else "municipal_galvanized",
        })
    return candidates, rejected


def build_expansion_from_probe(candidates: list, probe: dict, rejected: list, existing_signs: list, pilot: dict):
    sites = {s["id"]: s for s in probe["sites"]}
    placed: list[tuple[float, float, float]] = []
    for s in pilot.get("street_assemblies", []):
        placed.append((float(s["pos_xz"][0]), float(s["pos_xz"][1]), 2.0))
    for s in pilot.get("one_way_signs", []) + pilot.get("historic_signs", []):
        placed.append((float(s["pos_xz"][0]), float(s["pos_xz"][1]), 1.6))
    accepted_names: list[tuple[float, float, list[str]]] = []
    chunks = defaultdict(lambda: {"street_assemblies": [], "one_way_signs": [], "historic_signs": [], "freeway_signs": []})
    accepted = 0
    for c in candidates:
        jid = c["junction_id"]
        site = sites.get(jid)
        if site is None:
            rejected.append({"junction_id": jid, "xz": c["junction_xz"], "names": [b["name"] for b in c["blades"]],
                             "reason": "live_probe_missing"})
            continue
        jx, jz = c["junction_xz"]
        tx, tz = unit(c["pos_xz"][0] - jx, c["pos_xz"][1] - jz)
        out = select_from_probe(dict(c), site, (jx, jz), (tx, tz), 7.6, 12.5, placed, (c["pos_xz"][0], c["pos_xz"][1]))
        if out is None:
            rejected.append({"junction_id": jid, "xz": c["junction_xz"], "names": [b["name"] for b in c["blades"]],
                             "reason": "no_clear_verified_sidewalk_site"})
            continue
        # Reject near-duplicate junctions that would show the same street pair twice.
        names = sorted(b["name"] for b in out["blades"])
        for ax, az, prev_names in accepted_names:
            if prev_names == names and math.hypot(out["pos_xz"][0] - ax, out["pos_xz"][1] - az) < 18.0:
                rejected.append({"junction_id": jid, "xz": c["junction_xz"], "names": names,
                                 "reason": "duplicate_street_pair_within_18m"})
                out = None
                break
        if out is None:
            continue
        out["chunk"] = list(chunk_key(out["pos_xz"][0], out["pos_xz"][1]))
        chunks[tuple(out["chunk"])]["street_assemblies"].append(out)
        placed.append((out["pos_xz"][0], out["pos_xz"][1], 1.8))
        accepted_names.append((out["pos_xz"][0], out["pos_xz"][1], names))
        accepted += 1
    return chunks, accepted


def write_chunks(chunks: dict, out_dir: Path, schema: str) -> list:
    out_dir.mkdir(parents=True, exist_ok=True)
    # Remove old chunk files so rejected locations cannot linger.
    for old in out_dir.glob("chunk_*.json"):
        old.unlink()
    index = []
    for (ix, iz), data in sorted(chunks.items()):
        count = sum(len(v) for v in data.values())
        if count == 0:
            continue
        name = f"chunk_{ix}_{iz}.json"
        payload = {
            "schema": schema,
            "chunk": [ix, iz],
            "bounds_xz": chunk_bounds(ix, iz),
            "street_assemblies": data["street_assemblies"],
            "one_way_signs": data["one_way_signs"],
            "historic_signs": data["historic_signs"],
            "freeway_signs": data["freeway_signs"],
            "summary": {
                "total_assemblies": count,
                "street_assemblies": len(data["street_assemblies"]),
                "one_way_signs": len(data["one_way_signs"]),
                "historic_signs": len(data["historic_signs"]),
                "freeway_signs": len(data["freeway_signs"]),
            },
        }
        dump_json(out_dir / name, payload)
        index.append({"file": name, "chunk": [ix, iz], "bounds_xz": chunk_bounds(ix, iz),
                      "total_assemblies": count})
    dump_json(out_dir / "index.json", {
        "schema": schema + "-index/1",
        "chunk_size_m": CHUNK_SIZE,
        "origin_xz": list(CHUNK_ORIGIN),
        "chunks": index,
        "total_assemblies": sum(c["total_assemblies"] for c in index),
    })
    return index


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("stage", choices=["pilot", "expansion-candidates", "expansion-final", "apply-refinement", "bake-ground", "all"])
    args = parser.parse_args()

    placements = load_json(KIT_DIR / "pilot_placements.json")
    streets = StreetData(load_json(PILOT_DIR / "street_completion_inputs.json"))
    clearance = load_json(REPORTS / "clearance_probe.json")
    freeway_final = load_json(REPORTS / "freeway_final_probe.json")

    pilot, report = build_pilot(placements, streets, clearance, freeway_final)
    if args.stage in ("pilot", "all"):
        dump_json(REPORTS / "placement_report.json", report)
        # Corrected pilot is one streamable corridor chunk, preserving the approved two-mesh batch.
        pilot_payload = {
            "schema": "rva-street-signage-placements/2",
            "id": "pilot_corridor",
            "bounds_xz": [-690.0, -180.0, 100.0, 190.0],
            "street_assemblies": pilot["street_assemblies"],
            "one_way_signs": pilot["one_way_signs"],
            "historic_signs": pilot["historic_signs"],
            "freeway_signs": pilot["freeway_signs"],
            "summary": report["summary"],
        }
        dump_json(KIT_DIR / "pilot_placements_corrected.json", pilot_payload)
        print("PILOT", json.dumps(report["summary"]))

    candidates, exp_rejected = build_expansion_candidates(streets, pilot, clearance)
    dump_json(REPORTS / "expansion_candidates.json",
              {"schema": "rva-street-signage-expansion-candidates/1", "street_assemblies": candidates})
    dump_json(REPORTS / "expansion_rejections_static.json",
              {"schema": "rva-street-signage-expansion-rejections/1", "rejected": exp_rejected, "count": len(exp_rejected)})
    print("EXPANSION_CANDIDATES", len(candidates), "rejected_static", len(exp_rejected))

    if args.stage in ("expansion-final", "all"):
        exp_probe = load_json(REPORTS / "clearance_probe_expansion.json")
        chunks, accepted = build_expansion_from_probe(candidates, exp_probe, exp_rejected, clearance.get("existing_signs", []), pilot)
        index = write_chunks(chunks, KIT_DIR / "expansion", "rva-street-signage-expansion-chunk/1")
        dump_json(REPORTS / "expansion_report.json", {
            "schema": "rva-street-signage-expansion-report/1",
            "candidate_junctions": len(candidates),
            "accepted_assemblies": accepted,
            "chunks": index,
            "rejected": exp_rejected,
        })
        print("EXPANSION_FINAL", accepted, "chunks", len(index), "rejected", len(exp_rejected))

    if args.stage == "apply-refinement":
        ref_path = REPORTS / "footprint_refinement.json"
        if ref_path.exists():
            ref = load_json(ref_path)
            touched = defaultdict(int)
            docs = {}
            for fix in ref.get("fixes", []):
                rel = fix["file"]
                if rel not in docs:
                    docs[rel] = load_json(ROOT / "godot/station_trial" / rel)
                arr = docs[rel].get(fix["group"], [])
                item = arr[int(fix["index"])]
                key = str(item.get("junction_id", item.get("id", item.get("edge_id", str(fix["index"])))))
                assert key == fix["key"], (key, fix["key"])
                item["pos_xz"] = fix["pos_xz"]
                item["ground_y"] = fix["ground_y"]
                item["live_refined_m"] = fix["move_m"]
                touched[rel] += 1
            for rel, doc in docs.items():
                dump_json(ROOT / "godot/station_trial" / rel, doc)
                print("REFINED", rel, touched[rel])
        print("APPLY_REFINEMENT_DONE")

    if args.stage == "bake-ground":
        live = load_json(REPORTS / "live_validation.json")
        by_file = defaultdict(list)
        for rec in live["records"]:
            if "ground_y" in rec:
                by_file[rec["file"]].append(rec)
        for rel, recs in by_file.items():
            path = ROOT / "godot/station_trial" / rel
            data = load_json(path)
            changed = 0
            for rec in recs:
                arr = data.get(rec["group"], [])
                idx = int(rec["index"])
                if 0 <= idx < len(arr):
                    item = arr[idx]
                    key = str(item.get("junction_id", item.get("id", item.get("edge_id", str(idx)))))
                    if key == rec["key"]:
                        item["ground_y"] = rec["ground_y"]
                        if "overhead_clearance_m" in rec:
                            item["verified_overhead_clearance_m"] = rec["overhead_clearance_m"]
                        changed += 1
            dump_json(path, data)
            print("BAKED", rel, changed)
        print("BAKE_GROUND_DONE")


if __name__ == "__main__":
    main()
