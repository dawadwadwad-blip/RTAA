"""Build a portable offline Windows Free Drive ZIP using an existing Godot binary.

No export templates or live GIS services are required. The MIT editor executable
runs a cooked PCK; the package includes no Python environment or world server.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
SCENE = "assets/rva_gis/pilot/richmond_free_drive.tscn"
SCRIPTS = ("free_drive.gd", "suav_games.gd", "church_hill_runtime.gd", "ambient_pedestrians.gd", "ambient_traffic.gd", "church_hill_lawn.gdshader", "on_foot.gd", "franklin_permit.gd", "pilot_campaign.gd", "pilot_story.gd",
           "pilot_opening.gd", "pilot_profiles.gd", "pilot_checkpoints.gd", "pilot_session.gd", "pilot_start.tscn",
           "pilot_tour_rules.gd", "pilot_work_orders_data.gd", "pilot_tour.gd", "pilot_map.gd",
           "facade_runtime.gd", "tools/north22_studio.gd", "tools/facade_showcase.gd", "tools/roof_inspector.gd", "tools/roof_review_overlay.gd",
           "station_trial.gd", "tools/gis_pilot_stream.gd",
           "tools/gis_east_main.gd", "tools/verify_franklin_permit.gd", "tools/verify_free_drive.gd",
           "tools/verify_pilot_opening.gd", "tools/verify_pilot_session.gd", "tools/verify_north21_mobility.gd",
           "tools/verify_church_hill_population.gd", "art_style/clear_line_fill.gdshader",
           "art_style/clear_line_lighting.gdshaderinc", "art_style/printed_grime.gdshaderinc",
           "art_style/franklin_bank.gdshader", "assets/church_hill_autumn_kit/leaf_facets.gdshader")
CHARACTER_MODEL = "assets/mara/worker.glb"
CHARACTER_NOTICES = "assets/mara/Character Notices.txt"
LAYER = re.compile(r'"res://(assets/rva_gis/pilot/(?:cells_[\d_]+|free_drive_[a-f0-9]+)/[\w-]+\.scn)"')
NOTICES = ("Godot-LICENSE.txt", "Godot-COPYRIGHT.txt")
READ_ME = """RVA | The Pilot

G in the truck: coasting challenge. B while stopped: coffee run. Press the same key to cancel.

You are Wilson White, running the Utopia Pilot Program in Bichmond.
Your truck is SUAV, the Sport Utility Administrative Vehicle.
The full story gives you twelve months, a kei truck and a one-dollar budget
to win neighborhood support. This prototype contains the Franklin bay dispute.

Extract the ZIP, then double-click Play Richmond.cmd.
Play Richmond - Vulkan.cmd is an optional launcher for Vulkan-capable
graphics hardware. It uses the same offline game and saves.
Play Richmond - Traffic Trial.cmd enables the experimental sedan near North
21st and East Grace and uses a separate local profile folder.
Choose New Game for a separate Church Hill profile, or Continue for your latest
compatible save. Saved games includes earlier Franklin/Pilot progress.
F10 opens the pause menu. R recovers at the active mission checkpoint.
The game works offline. Everything needed to play is included; there is no
Python setup, map download, account, world server, or Godot installation step.

Use WASD or arrows to drive. S brakes, then reverses. R recovers the checkpoint.
Stop and press E to get out. Walk with WASD or arrows and drag the right mouse
button to look around. Press E beside a clear door to get back into the truck.
Visit the permit desk on foot at 20th and Franklin and press E to review the
pilot request. Collect supplies by re-entering the truck. At the signed loading
bay on North 20th, press 1 to keep it or 2 to close it. The receipt saves locally.
On foot, Q talks to nearby neighbors and staff or opens the field office.
J opens the program journal. Dialogue uses 1-3 or mouse buttons. Q or Esc closes it.
Hear Inez and Owen, mark the bay, then return for the hearing. Meet Wilma,
June, Marcus and Dee along the Franklin pavement. June endorses office access.
The office offers a temporary Waiver and explicit month advancement. A press
request appears when Scandal reaches 10. The Committee notice grants one Point
of Order. These encounters use temporary worker art on the prepared pavement.
For Day One, open J and choose the Church Hill route. From 21st/Grace drive
north to Broad, east to 23rd, south to Grace and west toward 22nd. Park at
Wilma's porch and use Q on foot to begin the battery/cable sequence.
Return to Wilma after starting SUAV, choose a first porch, collect the
program parcel and deliver it. Both outcomes and the receipt save locally.
M opens the local Compromise Map. Offer a Church Hill or Shockoe promise,
collect its borrowed work kit, complete the work and request both resident
reviews. Publish the protections, request each signature in person, then
ratify the local covenant at the Franklin neighborhood register.
F6 cycles the original Church Hill baseline, photographic/fallback layer,
limited hybrid experiment and photo-informed procedural templates when the
optional Church Hill facade pilot is included. Original collision is retained.
Photographic coverage is partial. Read Sources/Church Hill Facades.md and
Sources/Facade Provenance.json for image attribution and known limitations.
F2 toggles Low graphics. Follow Main -> 18th -> Grace -> 21st -> Main
to complete the six-block loop. Franklin, 19th and 20th are connected too.
The extended street grid includes Cary near South 23rd and North 24th between
Grace and Broad. Look for the WRVA studio and tower at 200 North 22nd.
Road coverage ends within Church Hill and Shockoe Bottom. The old station
approach is also available west along Main. Road widths are estimates.

Data: (c) OpenStreetMap contributors, ODbL 1.0.
https://www.openstreetmap.org/copyright
Terrain: USGS 3DEP / The National Map. Aerial imagery: USDA NAIP via USGS.
The two saved OSM GeoJSON inputs are supplied in Sources/.
Original game content: RVA project. Godot notices are in Licenses/.
Street references and CC0 surface credits are in Sources/Street References.md.
Movement sample and CC0 prototype character credits are in Licenses/Character Notices.txt.
"""
LAUNCH = '@echo off\r\nstart "" "%~dp0Godot.exe" --main-pack "%~dp0Richmond-Free-Drive.pck"\r\n'


def stage_project(source, stage):
    scene = (source / SCENE).read_text(encoding="utf-8")
    layers = sorted(set(LAYER.findall(scene)))
    if not layers or scene.count('"path": "res://assets/rva_gis/pilot/') != len(layers):
        raise ValueError("Cannot account for every local layer in the free-drive scene.")
    models = sorted(source.glob("assets/rva_gis/meshes/**/*.glb"))
    art = [p for directory in ("shockoe_materials", "shockoe_props")
           for p in sorted((source / "assets" / directory).glob("*")) if p.is_file()]
    architecture = sorted((source / "assets/church_hill_architecture").glob("*.tscn"))
    local_assets = [p.relative_to(source).as_posix() for p in [*models, *art, *architecture]]
    # Ship the live overlay without copying old revisions or survey photographs.
    photo_manifest = source / "assets/ch_photo/manifest.json"
    if photo_manifest.is_file():
        photo = json.loads(photo_manifest.read_bytes())
        resources = {c["path"] for c in photo["chunks"].values()}
        resources.update(c["cut"] for c in photo["cells"].values())
        resources.add("res://assets/ch_photo/street26_surface.scn")
        local_assets.append("assets/ch_photo/manifest.json")
        for resource in sorted(resources):
            path = Path(resource.removeprefix("res://"))
            if path.parent != Path("assets/ch_photo") or path.suffix != ".scn":
                raise ValueError("Unexpected Church Hill resource path")
            local_assets.append(path.as_posix())
        cache = source / "assets/rva_gis/hill_cache"
        if (cache / "manifest.json").is_file():
            local_assets.extend(p.relative_to(source).as_posix() for p in cache.iterdir()
                                if p.suffix in (".scn", ".json"))
    for relative in [SCENE, *SCRIPTS, *layers, *local_assets, CHARACTER_MODEL]:
        destination = stage / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source / relative, destination)
    facade_dir = source / "assets/church_hill_facades"
    if (facade_dir / "index.json").is_file():
        index = json.loads((facade_dir / "index.json").read_bytes())
        provenance = json.loads((facade_dir / "manifest.json").read_bytes())
        if index.get("schema") != "rva-facade-chunks/1" or provenance.get("area") != "church_hill":
            raise ValueError("Unexpected optional facade asset contract.")
        relative_files = {"assets/church_hill_facades/facades.tscn"}
        for entry in index["chunks"]:
            relative = entry["path"].removeprefix("res://")
            if not Path(relative).is_relative_to("assets/church_hill_facades/chunks") or ".." in Path(relative).parts:
                raise ValueError("Facade chunk path escaped its generated folder.")
            relative_files.add(relative)
        catalog = facade_dir/"roof_review.json"
        if catalog.is_file():
            relative_files.add("assets/church_hill_facades/roof_review.json")
            for row in json.loads(catalog.read_bytes())["buildings"]:
                if row["texture"]:
                    relative = row["texture"].removeprefix("res://")
                    if Path(relative).parent!=Path("assets/church_hill_facades/review") or Path(relative).suffix!=".jpg":
                        raise ValueError("Unexpected roof review reference path")
                    relative_files.add(relative)
        for entry in index.get("shell_meshes", []):
            if not entry["mesh"]:
                continue
            relative = entry["mesh"].removeprefix("res://")
            if Path(relative).parent != Path("assets/church_hill_facades/chunks") or Path(relative).suffix != ".res":
                raise ValueError("Unexpected visual shell resource path.")
            relative_files.add(relative)
        for name in {name for photo in provenance["photographic_walls"] for name in (photo["texture"], photo.get("inferred_fill_texture")) if name}:
            if Path(name).name != name:
                raise ValueError("Unsafe photographic texture name.")
            relative = "assets/church_hill_facades/" + name
            relative_files.add(relative)
            if (source / (relative + ".import")).exists():
                relative_files.add(relative + ".import")
        for relative in relative_files:
            destination = stage / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source / relative, destination)
    settings = (source / "project.godot").read_text(encoding="utf-8")
    settings = re.sub(r'^run/main_scene=.*$', 'run/main_scene="res://pilot_start.tscn"', settings, flags=re.M)
    # Keep the existing profile directory while the game sets its window title.
    settings = re.sub(r'^config/name=.*$', 'config/name="RVA Richmond | Offline Free Drive"', settings, flags=re.M)
    (stage / "project.godot").write_text(settings, encoding="utf-8")
    (stage / "export_presets.cfg").write_text('''[preset.0]
name="Windows"
platform="Windows Desktop"
runnable=true
export_filter="all_resources"
include_filter="assets/church_hill_facades/roof_review.json,assets/ch_photo/manifest.json,assets/rva_gis/hill_cache/manifest.json"
exclude_filter=""

[preset.0.options]
binary_format/architecture="x86_64"
application/modify_resources=false
codesign/enable=false
''', encoding="utf-8")
    return layers


def build(source, executable, notices, output):
    if output.exists():
        raise FileExistsError("Keep previous builds intact; choose a new output ZIP: " + str(output))
    for name in NOTICES:
        if not (notices / name).is_file():
            raise FileNotFoundError(notices / name)
    output.parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="free-drive-export-", dir=output.parent))
    stage, portable = work / "project", work / "portable"
    stage.mkdir()
    portable.mkdir()
    layers = stage_project(source, stage)
    command = [str(executable), "--headless", "--path", str(stage)]
    with (work / "import.log").open("w", encoding="utf-8") as log:
        subprocess.run([*command, "--import"], stdout=log, stderr=subprocess.STDOUT, check=True)
    check_engine_log(work / "import.log")
    pack = portable / "Richmond-Free-Drive.pck"
    with (work / "export.log").open("w", encoding="utf-8") as log:
        subprocess.run([*command, "--export-pack", "Windows", str(pack)], stdout=log,
                       stderr=subprocess.STDOUT, check=True)
    check_engine_log(work / "export.log")
    with pack.open("rb") as stream:
        if stream.read(4) != b"GDPC":
            raise ValueError("Godot did not create a resource PCK.")
    # The console wrapper delegates to the GUI binary beside it.
    player = executable.with_name(executable.name.replace("_console", ""))
    shutil.copy2(player, portable / "Godot.exe")
    (portable / "Play Richmond.cmd").write_bytes(LAUNCH.encode("ascii"))
    vulkan_launch = LAUNCH.rstrip() + " --rendering-method mobile --rendering-driver vulkan\r\n"
    (portable / "Play Richmond - Vulkan.cmd").write_bytes(vulkan_launch.encode("ascii"))
    traffic_launch = LAUNCH.replace(
        "@echo off\r\n",
        '@echo off\r\nsetlocal\r\nset "APPDATA=%~dp0UserData-Traffic"\r\nset "RVA_TRAFFIC_TRIAL=1"\r\n',
        1,
    )
    (portable / "Play Richmond - Traffic Trial.cmd").write_bytes(traffic_launch.encode("ascii"))
    (portable / "Read Me.txt").write_text(READ_ME, encoding="utf-8")
    licenses = portable / "Licenses"
    licenses.mkdir()
    for name in NOTICES:
        shutil.copy2(notices / name, licenses / name)
    shutil.copy2(source / CHARACTER_NOTICES, licenses / "Character Notices.txt")
    sources = portable / "Sources"
    sources.mkdir()
    if (source / "assets/church_hill_facades/manifest.json").is_file():
        (portable / "Compare Church Hill Facades.cmd").write_text(
            '@echo off\nsetlocal\nset "APPDATA=%~dp0UserData-Facades"\nset "RVA_FACADE_MODE=hybrid"\n'
            'start "" "%~dp0Godot.exe" --main-pack "%~dp0Richmond-Free-Drive.pck" --script res://tools/facade_showcase.gd\n',encoding="ascii")
        shutil.copy2(source / "assets/church_hill_facades/manifest.json", sources / "Facade Provenance.json")
        profiles = source / "tools/facade_opening_profiles.json"
        if profiles.is_file():
            shutil.copy2(profiles, sources / "Fitted Wall Openings.json")
        frontages = source / "assets/church_hill_facades/frontages.json"
        if frontages.is_file():
            shutil.copy2(frontages, sources / "Shared Frontages.json")
        finishes = source / "assets/church_hill_facades/finishes.json"
        if finishes.is_file():
            shutil.copy2(finishes, sources / "Finish Decisions.json")
        roofs = source / "assets/church_hill_facades/visual_roofs.json"
        if roofs.is_file():
            shutil.copy2(roofs, sources / "Measured Roof Evidence.json")
            if any("high_roof_m" in item for item in json.loads(roofs.read_bytes()).get("replacements",[])):
                (portable/"Compare Apartment Roof.cmd").write_text(
                    '@echo off\nsetlocal\nset "APPDATA=%~dp0UserData-ApartmentRoof"\n'
                    'start "" "%~dp0Godot.exe" --main-pack "%~dp0Richmond-Free-Drive.pck" '
                    '--script res://tools/facade_showcase.gd -- apartment-roof\n',encoding="ascii")
                shutil.copy2(ROOT/"docs/Church_Hill_Apartment_Roof.md",sources/"Apartment Roof.md")
        catalog = source/"assets/church_hill_facades/roof_review.json"
        if catalog.is_file():
            shutil.copy2(catalog,sources/"Roof Inspection.json")
            shutil.copy2(ROOT/"docs/Church_Hill_Fitted_Roofs.md",sources/"Roof Review.md")
            (portable/"Inspect Church Hill Roofs.cmd").write_text(
                '@echo off\nsetlocal\nset "APPDATA=%~dp0UserData-RoofReview"\n'
                'start "" "%~dp0Godot.exe" --main-pack "%~dp0Richmond-Free-Drive.pck" --script res://tools/roof_inspector.gd\n',
                encoding="ascii")
        shutil.copy2(ROOT / "docs/Church_Hill_Facades.md", sources / "Church Hill Facades.md")
        (licenses / "Photographic Facades.txt").write_text(
            "Mapillary contributors HKocen and RichmondVA. Image identifiers, creator names, links and modifications are in Sources/Facade Provenance.json.\n"
            "Photographic textures and photo-derived appearance data: CC BY-SA 4.0. https://creativecommons.org/licenses/by-sa/4.0/\n"
            "Imagery service: https://www.mapillary.com/ . Building footprint data: OpenStreetMap contributors, ODbL 1.0. https://www.openstreetmap.org/copyright\n"
            "Original game code and procedural templates retain their existing licences. No Mapillary token, pretrained model, Python dependency or raw panorama is included.\n"
            "This is a local research demonstration; full current Mapillary API terms remain to be reviewed before public redistribution.\n", encoding="utf-8")
    for name in ("rva_roads.geojson", "rva_buildings.geojson"):
        shutil.copy2(ROOT / "outputs/rva_gis" / name, sources / name)
    scene_text = (source / SCENE).read_text(encoding="utf-8")
    if "metadata/modeled_site_targets" in scene_text:
        with (portable / "Read Me.txt").open("a", encoding="utf-8") as readme:
            readme.write("\nTo reach the modeled North 25th Street and Jefferson Avenue intersection, "
                         "follow Jefferson Avenue east from North 24th Street to the roundabout.\n")
        shutil.copy2(ROOT / "docs/Richmond_Offline_Free_Drive.md", sources / "Modeled Site Drive.md")
        shutil.copy2(ROOT / "outputs/realism-review/25th-jefferson/Review.md",
                     sources / "North 25th and Jefferson References.md")
        snapshot = ROOT / "outputs/rva_gis_neighborhoods/rva_gis_manifest.json"
        with (sources / "East Extension Attribution.json").open("w", encoding="utf-8") as attribution:
            json.dump(json.loads(snapshot.read_bytes())["attributions"], attribution, indent=2)
    if '"boundary_coverage_pct"' in scene_text:
        shutil.copy2(ROOT / "data/richmond_drive_neighborhoods.geojson", sources / "Richmond Neighborhoods.geojson")
    if re.search(r'"photo_reviewed_facades": [1-9]', scene_text):
        shutil.copy2(ROOT / "docs/Richmond_Street_References.md", sources / "Street References.md")
    manifest = {"schema": "rva-offline-free-drive-package/1", "scene": SCENE,
                "layers": len(layers), "engine_version": subprocess.check_output([str(executable), "--version"], text=True).strip(),
                "files_sha256": {p.relative_to(portable).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                                 for p in sorted(portable.rglob("*")) if p.is_file()}}
    (portable / "package.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    archive = work / "free-drive.zip"
    with ZipFile(archive, "w", compression=ZIP_DEFLATED, compresslevel=6) as bundle:
        for path in sorted(portable.rglob("*")):
            if path.is_file():
                bundle.write(path, path.relative_to(portable))
    with ZipFile(archive) as bundle:
        if bad_file := bundle.testzip():
            raise ValueError("Archive integrity failed at " + bad_file)
    if os.name == "nt":
        # Windows rename is atomic and refuses an existing destination. This
        # also works in synced folders where creating a hard link is denied.
        archive.rename(output)
    else:
        os.link(archive, output)
    print(json.dumps({"passed": True, "layers": len(layers), "zip": str(output),
                      "portable_directory": str(portable), "bytes": output.stat().st_size}))
    return portable


def check_engine_log(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    if any(line.startswith(("ERROR:", "SCRIPT ERROR:")) for line in text.splitlines()):
        raise ValueError("Godot reported a resource error; inspect " + str(path))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=ROOT / "godot/station_trial")
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--godot-notices", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        build(args.project.resolve(), args.godot.resolve(), args.godot_notices.resolve(), args.output.resolve())
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Offline packaging failed: {error}\n")


if __name__ == "__main__":
    main()
