"""Incremental, offline Church Hill world build and bounded model review packets."""
import copy
import importlib.metadata
import json
import re
from pathlib import Path
import sys
import time

from world_pipeline_core import StageCache, apply_overrides, digest, fingerprint, read, write

ROOT = Path(__file__).resolve().parents[1]
AREA = ROOT/"outputs/facades/church_hill"
BATCH = AREA/"ten-building-batch"
OUTPUT = AREA/"world-pipeline"
PROFILE = ROOT/"godot/station_trial/tools/facade_opening_profiles.json"
ASSETS = ROOT/"godot/station_trial/assets/church_hill_facades"


def file_inputs(paths):
    return {str(Path(p).relative_to(ROOT)) if Path(p).is_relative_to(ROOT) else str(p):digest(p) for p in sorted(set(paths))}


def code_inputs(*names):
    return file_inputs([ROOT/"tools"/n for n in ("world_pipeline_core.py", *names)]
                       + [ROOT/"requirements-facades.txt"]) | {"python_version":sys.version}


def validate_config(config):
    if config.get("schema") != "rva-world-pipeline/1" or config.get("area") != "church_hill":
        raise ValueError("Only the existing Church Hill area is supported")
    if not 1 <= config["max_review_items"] <= 20:
        raise ValueError("Review packet must be bounded to 1..20 decisions")
    for profile in config["street_profiles"].values():
        if profile["finish"] not in ("brick", "concrete") or not 0 < profile["max_apron_depth_m"] <= 6:
            raise ValueError("Invalid bounded street profile")
    if not 0 < config["pose_bounds"]["translation_m"] <= 2 or not 0 < config["pose_bounds"]["heading_deg"] <= 5:
        raise ValueError("Unsafe camera correction bounds")
    if config["rules"]["min_independent_buildings"] < 2 or config["rules"]["min_training_anchors"] < 4:
        raise ValueError("Independent camera controls cannot be disabled")


def union_length(intervals):
    total, end = 0., float("-inf")
    for lo, hi in sorted(intervals):
        if hi > end:
            total += hi-max(lo,end)
            end = hi
    return total


def metrics_and_exceptions(registry, profiles, overrides, acceptance, previous, usage=None, survey=None, finishes=None):
    if acceptance.get("schema") != "rva-world-acceptance/1" or set(acceptance) != {"schema", "reviews"}:
        raise ValueError("Expected rva-world-acceptance/1")
    reviews = {}
    correction_minutes = 0.
    for review in acceptance["reviews"]:
        wid = review["wall_id"]
        if wid in reviews or wid not in registry["walls"] or not review["reviewer"] or not review["evidence"]:
            raise ValueError("Invalid, duplicate, or unreviewed visual acceptance")
        if review["status"] not in ("source_supported", "plausible", "rejected"):
            raise ValueError("Unknown visual acceptance status")
        if review["correction_minutes"] < 0:
            raise ValueError("Negative correction time")
        for lo,hi in review["accepted_intervals_m"]:
            if not 0 <= lo < hi <= registry["walls"][wid]["length_m"]:
                raise ValueError("Accepted interval outside wall")
        reviews[wid] = review
        correction_minutes += review["correction_minutes"]
    survey = survey or {}
    finishes = finishes or {}
    queue, total, enhanced, supported, plausible = [], 0., 0., 0., 0.
    stale_edits = {r["wall_id"] for r in overrides if r["status"] == "needs_review"}
    batch_ids = registry["scope_building_ids"]
    for wid, wall in sorted(registry["walls"].items()):
        if wall["building_id"] not in batch_ids or not wall["street_facing"] or wall["shared"]:
            continue
        length, profile = wall["length_m"], profiles.get(wid)
        total += length
        intervals = [[a*length,b*length] for a,b in wall["photo_intervals"]]
        if profile:
            intervals.append(profile.get("visible_interval_from_a_m",[0,length]))
        enhanced += union_length(intervals)
        review = reviews.get(wid)
        current_review = bool(review and review["geometry_signature"] == wall["geometry_signature"] and
                              review["profile_signature"] == fingerprint(profile))
        if current_review and review["status"] != "rejected":
            value = union_length(review["accepted_intervals_m"])
            if review["status"] == "source_supported":
                supported += value
            else:
                plausible += value
            if value >= length-.01:
                continue
        reasons = []
        if wid in stale_edits:
            reasons.append("reviewed_override_geometry_changed")
        if review and not current_review:
            reasons.append("visual_acceptance_stale")
        building = registry["buildings"][wall["building_id"]]
        if building["height_status"] == "inferred":
            reasons.append("roof_height_uses_district_default")
        groups = wall["view_groups"]
        if len(groups) < 2:
            reasons.append("insufficient_independent_cached_views")
        if not profile and not intervals:
            reasons.append("no_supported_profile_or_photo")
        if not current_review:
            reasons.append("visual_review_required")
        elif review["status"] == "rejected":
            reasons.append("visual_review_rejected")
        if not reasons:
            reasons.append("partial_frontage_acceptance")
        front = registry["frontages"].get(wid+"/frontage", {})
        front_distance = max(1.,front.get("centerline_distance_m",100))
        # A graph proximity priority, not a claim that foliage/traffic visibility
        # or on-road image coverage has been measured.
        priority = round(length/front_distance*(1+min(len(groups),2)/2),3)
        source = survey.get(wid,{})
        road = source.get("roadside_visibility",{}) if source.get("geometry_signature")==wall["geometry_signature"] else {}
        treatment = finishes.get(wid)
        if road and road["positions_with_clear_ray"]==0:
            reasons.append("no_clear_ray_from_sampled_roads")
        if treatment and treatment["style"]=="commercial_grid":
            reasons.append("modeled_comparison_available")
        if not groups and not treatment:
            review_state = "hold_for_view"
        elif road and road["positions_with_clear_ray"]==0:
            review_state = "hold_for_view"
        elif current_review and review["status"]=="rejected" and not treatment:
            review_state = "hold_for_new_evidence"
        else:
            review_state = "review_comparison"
        observation = registry.get("observations",{}).get(wall["building_id"],{})
        evidence = fingerprint([wall["geometry_signature"], groups, profile, intervals, review, reasons, front, road, treatment,
                                observation.get("source_crop_sha256",{}),observation.get("alignment_signature"),
                                {pid:registry["cameras"][pid]["sha256"] for pid in wall["source_image_ids"]}])
        prior = previous.get(wid, {})
        queue.append(dict(wall_id=wid, building_id=wall["building_id"], reasons=reasons, priority=priority,
                          geometry_signature=wall["geometry_signature"],profile_signature=fingerprint(profile),
                          priority_basis="frontage length, road proximity and independent camera groups",
                          review_state=review_state, roadside_ray_summary=road or None,
                          source_image_ids=[g["pid"] for g in groups[:3]], evidence_key=evidence,
                          evidence_changed=prior.get("evidence_key") != evidence,
                          retry_policy="Only refit when geometry, sources, anchors, masks, rules or reviewed corrections change",
                          unblocks_with="Reviewed wall/neighbor anchors, roof evidence or a recorded visual decision"))
    accepted = supported+plausible
    tokens = None
    if usage is not None:
        if usage.get("schema") != "rva-world-usage/1" or not isinstance(usage.get("total_tokens"), int) or usage["total_tokens"] < 0 or not usage.get("source"):
            raise ValueError("Usage requires actual nonnegative token count and its source")
        tokens = usage["total_tokens"]
    metrics = dict(batch_buildings=len(batch_ids), street_frontage_m=round(total,3),
                   enhanced_interval_m=round(enhanced,3), visually_accepted_source_supported_m=round(supported,3),
                   visually_accepted_plausible_m=round(plausible,3), recorded_correction_minutes=correction_minutes,
                   total_tokens=tokens, tokens_per_accepted_meter=tokens/accepted if accepted and tokens is not None else None,
                   coverage_policy="Enhancement is not visual acceptance; missing usage is unknown, never zero",
                   unresolved_walls=len(queue))
    return metrics, sorted(queue,key=lambda r:(r["review_state"]!="review_comparison",
                                              not r["evidence_changed"],-r["priority"],r["wall_id"]))


def contact_sheet(registry, queue, output, before=None, after=None):
    from PIL import Image, ImageDraw, ImageOps
    sheet = Image.new("RGB", (1050, len(registry["scope_building_ids"])*170), "#202328")
    draw = ImageDraw.Draw(sheet)
    for row,bid in enumerate(registry["scope_building_ids"]):
        observation = registry["observations"][bid]
        candidates = observation.get("candidates", [])
        paths = [ROOT/candidates[0]["crop"] if candidates else None,
                 before/(bid.replace("osm/", "").replace("/","-")+".png") if before else BATCH/observation["baseline"],
                 after/(bid.replace("osm/", "").replace("/","-")+".png") if after else BATCH/observation.get("fitted_render",observation.get("hybrid",""))]
        draw.text((5,row*170+3),bid + " | source / " + ("fresh before / after" if after else "saved baseline / prior render (not rebuilt views)"), fill="white")
        for col,path in enumerate(paths):
            if path and path.is_file():
                with Image.open(path) as im:
                    sheet.paste(ImageOps.contain(im.convert("RGB"),(340,145)), (col*350,row*170+23))
            else:
                draw.text((col*350+4,row*170+70),"No saved image",fill="white")
    sheet.save(output/"contact.jpg",quality=88)


def _run(building=None, force=False, screenshots=False, bake=True, usage_path=None):
    from facade_camera_fixture import build as build_fixture
    from review_facade_batch import review as build_alignment
    from evaluate_facade_openings import run as evaluate, cache_stem
    from fit_facade_openings import fit, ANNOTATIONS, DETAIL_LINES
    from world_registry import build_registry
    from world_block_alignment import align_block
    from world_frontages import plan_frontages
    from world_finishes import plan_finishes
    from church_hill_roof_plan import plan as plan_roofs, EVIDENCE as roof_evidence, AUTHOR as roof_reviews
    from world_review_views import prepare_review_views
    from prepare_richmond_free_drive import read_surface
    from build_facades import godot, capture, GODOT
    from run_task import run_lock
    OUTPUT.mkdir(parents=True, exist_ok=True)
    started = time.perf_counter()
    cache = StageCache(OUTPUT/"cache",force)
    config = read(ROOT/"data/world_pipeline.json")
    validate_config(config)
    ledger = read(BATCH/"ledger.json")
    selected = [r["building_id"] for r in ledger]
    if building and building not in selected:
        raise ValueError("Requested building is outside the frozen ten-building batch")
    environment = {name:importlib.metadata.version(name) for name in ("numpy","scipy","shapely","Pillow","pyproj")}
    # A single writer protects generated profiles and the resumable cache. No
    # new remote services, model calls or GIS acquisition occur in this command.
    with run_lock(OUTPUT/".build.lock"):
        panos = sorted((AREA/"lab/cache/panos").glob("*.jpg"))
        inputs = file_inputs([AREA/p for p in ("area.json","buildings.json","context_buildings.json","lab/cache/panos.json",
                                              "lab/out/rva32-adapted/align/cameras.json")] + [BATCH/"ledger.json",*panos,
            ROOT/"outputs/facades/vendor/OpenFACADES/src/openfacades/detection/pano2pers.py"])
        cache.run("camera-fixture",inputs|code_inputs("facade_camera_fixture.py")|{"environment":environment},
                  build_fixture,[BATCH/"camera-fixture/fixture.json",BATCH/"camera-fixture/ranked.jpg"])
        reports = read(AREA/"openfacades-report.json")
        crops = [ROOT/v["path"] for r in reports["buildings"] for v in r["views"]]
        inputs = file_inputs([AREA/p for p in ("area.json","buildings.json","context_buildings.json","openfacades-report.json")]
                             + [BATCH/"ledger.json",*crops])
        cache.run("wall-alignment",inputs|code_inputs("review_facade_batch.py")|{"environment":environment},
                  build_alignment,lambda:[p for p in (BATCH/"wall-alignment").glob("*") if p.suffix in (".jpg",".json")])
        buildings, area = read(AREA/"buildings.json"),read(AREA/"area.json")
        alignment_path, block_path = OUTPUT/"aligned-walls.json", OUTPUT/"block-alignment.json"
        def align():
            aligned, result = align_block(read(BATCH/"wall-alignment/report.json"),buildings,area,reports,
                                         read(ROOT/"data/world_pose_anchors.json"),config)
            write(alignment_path,aligned)
            write(block_path,result)
        cache.run("block-alignment",file_inputs([BATCH/"wall-alignment/report.json",ROOT/"data/world_pose_anchors.json",
                  AREA/"buildings.json",AREA/"area.json",AREA/"openfacades-report.json",*crops])
                  |code_inputs("world_block_alignment.py")|{"config":config["pose_bounds"]|config["rules"],"environment":environment},
                  align,[alignment_path,block_path])
        before, after = None, None
        gis = ROOT/"outputs/rva_gis"
        terrain_manifest = read(gis/"rva_gis_manifest.json")
        surface = read_surface(gis,terrain_manifest) if screenshots else None
        views_path = OUTPUT/"review-views.json"
        if screenshots:
            views = prepare_review_views(read(BATCH/"views.json"),ledger,buildings,surface)
            write(views_path,views)
            if any(v["camera_review"]=="blocked" for v in views):
                raise ValueError("A review camera is obstructed. See "+str(views_path))
            before = OUTPUT/"before"
            capture("hybrid","world-pipeline/before",views_path)
        generated_path = OUTPUT/"generated-profiles.json"
        generated = copy.deepcopy(read(generated_path if generated_path.exists() else PROFILE))
        for bid in ([building] if building else selected):
            generated = {wid:p for wid,p in generated.items() if not wid.startswith(bid+"/ring/")}
            if bid.split("/")[-1] not in ANNOTATIONS:
                continue
            # Detector caches already hash the original panorama, crop, pose,
            # model revision and generated image/mask artifacts per camera.
            rows = evaluate(bid, force=force, alignment_path=alignment_path, cache_events=cache.steps)
            target = OUTPUT/"generated"/(bid.replace("/","_")+".json")
            wall_rows = [r for r in read(alignment_path)["buildings"] if r["building_id"] == bid]
            dependencies = [BATCH/"rectified-evaluation"/(cache_stem(bid,r["source_id"])+suffix) for r in rows
                            for suffix in (".jpg","-mask.png")]
            def fit_one(bid=bid, rows=rows, target=target):
                profiles,observations = fit(read(alignment_path),rows,building=bid)
                write(target,dict(profiles=profiles,observations=observations))
            cache.run("profile-"+bid.replace("/","_"),code_inputs("fit_facade_openings.py")
                      |file_inputs(dependencies)|{"wall_rows":wall_rows,"evaluation":rows,
                          "observations":ANNOTATIONS[bid.split("/")[-1]],
                          "detail_lines":{r["source_id"]:DETAIL_LINES.get(r["source_id"],{}) for r in rows}},fit_one,[target])
            generated.update(read(target)["profiles"])
        walls = {w["id"]:w for b in buildings for w in b["walls"]}
        resolved, decisions = apply_overrides(generated,walls,read(ROOT/"data/world_overrides.json"))
        from world_pipeline_core import validate_profile
        for wid, profile in resolved.items():
            validate_profile(profile,walls[wid])
        # Persist regenerated parameters separately from authored corrections.
        write(OUTPUT/"generated-profiles.json",generated)
        write(OUTPUT/"override-decisions.json",decisions)
        write(PROFILE,resolved)
        streets_path = ROOT/"outputs/development/cache/streets.json"
        streets, fixture = read(streets_path),read(BATCH/"camera-fixture/fixture.json")
        manifest = read(ASSETS/"manifest.json")
        registry = build_registry(area,buildings,ledger,streets,fixture,resolved,manifest["photographic_walls"])
        aligned_rows = {r["building_id"]:r for r in read(alignment_path)["buildings"]}
        for bid, observation in registry["observations"].items():
            registry["observations"][bid] = observation | {
                "source_crop_sha256":{c["crop"]:digest(ROOT/c["crop"]) for c in observation.get("candidates",[])},
                "alignment_signature":fingerprint(aligned_rows[bid])}
        write(OUTPUT/"registry.json",registry)
        frontage_path = ASSETS/"frontages.json"
        def frontages():
            terrain = surface if surface is not None else read_surface(gis,terrain_manifest)
            write(frontage_path,plan_frontages(registry,buildings,streets,config,terrain))
        cache.run("frontages",file_inputs([streets_path,AREA/"buildings.json",gis/"rva_gis_manifest.json",
                  gis/terrain_manifest["heightmap"]["raw_little_endian_uint16"]])
                  |code_inputs("world_frontages.py","station_approach.py","prepare_richmond_free_drive.py","build_pilot_mesh_preview.py")
                  |{"scope":selected,"profiles":config["street_profiles"],"environment":environment},frontages,[frontage_path])
        finish_source = ROOT/"data/church_hill_finish_reviews.json"
        finish_path = ASSETS/"finishes.json"
        if finish_source.exists():
            def finishes():
                write(finish_path,plan_finishes(registry,buildings,read(finish_source)))
            cache.run("finish-decisions",file_inputs([finish_source,AREA/"buildings.json"])
                      |code_inputs("world_finishes.py","church_hill_followup_evidence.py")
                      |{"scope":selected,"camera_ids":sorted(registry["cameras"]),"environment":environment},finishes,[finish_path])
        roof_path = ASSETS/"visual_roofs.json"
        roof_inputs = [p for p in (roof_evidence,roof_reviews) if p.is_file()]
        terrain_path = gis/"rva_gis_manifest.json"
        review = read(roof_reviews) if len(roof_inputs)==2 else {}
        blue_review = review.get("blue_roof_review")
        school_review = review.get("school_roof_review")
        grace_review = review.get("grace_roof_review")
        old_bellevue_review = review.get("old_bellevue_roof_review")
        blue_path = AREA/"blue-roof/fine-cells.json"
        if blue_review:
            from church_hill_blue_roof import DEST as lidar_dir, extract
            source_lock = lidar_dir/"source-lock.json"
            tiles = [lidar_dir/"noaa"/row["file"] for row in read(source_lock)["tiles"]]
            def blue_evidence():
                target = next(row for row in buildings if row["id"]==blue_review["building_id"])
                observed = next(row for row in read(roof_evidence)["buildings"] if row["building_id"]==target["id"])
                write(blue_path,extract(target,observed))
            cache.run("blue-roof-evidence",file_inputs([roof_evidence,source_lock,*tiles,AREA/"area.json",AREA/"buildings.json"])
                      |code_inputs("church_hill_blue_roof.py","build_church_hill_roof_evidence.py"),
                      blue_evidence,[blue_path])
        school_path = AREA / "school-roof/fine-survey.json"
        grace_path = AREA / "grace-roof/fine-survey.json"
        old_bellevue_path = AREA / "old-bellevue-roof/fine-survey.json"
        detailed_surveys = (("school", school_review, school_path), ("grace", grace_review, grace_path),
                            ("old-bellevue", old_bellevue_review, old_bellevue_path))
        for label, authored, sample_path in detailed_surveys:
            if not authored:
                continue
            from church_hill_school_roof import survey as survey_roof
            from church_hill_roof_residuals import SOURCE_LOCK, source_tiles

            def fine_roof_evidence(building_id=authored["building_id"], destination=sample_path):
                target = next(row for row in buildings if row["id"] == building_id)
                observed = next(row for row in read(roof_evidence)["buildings"] if row["building_id"] == target["id"])
                write(destination, survey_roof(target, observed))

            cache.run(label + "-roof-evidence", file_inputs([roof_evidence, terrain_path, AREA/"area.json",
                      AREA/"buildings.json", AREA/"context_buildings.json", *source_tiles(read(SOURCE_LOCK))])
                      | code_inputs("church_hill_school_roof.py", "church_hill_roof_residuals.py",
                                    "build_church_hill_roof_evidence.py") | {"environment": environment, "building_id": authored["building_id"]},
                      fine_roof_evidence, [sample_path])
        def visual_roofs():
            if len(roof_inputs)==2:
                camera_ids = registry["cameras"].keys()
                approved = [*review["reviews"], *review.get("lower_reviews", []), *review.get("split_reviews", []),
                            *(row for row in (blue_review, school_review, grace_review, old_bellevue_review) if row)]
                if any(not set(row["source_ids"]) <= camera_ids for row in approved):
                    raise ValueError("A reviewed roof view is absent from the cached registry")
                value = plan_roofs(buildings,selected,read(roof_evidence),review,digest(terrain_path),
                                   read(blue_path) if blue_review else None, read(school_path) if school_review else None,
                                   read(grace_path) if grace_review else None,
                                   read(old_bellevue_path) if old_bellevue_review else None)
            else:
                value = {"schema":"rva-church-hill-visual-roofs/1","scope":sorted(selected),
                         "visual_only":True,"additions":[],"replacements":[],"decisions":[]}
            write(roof_path,value)
        roof_samples = ([blue_path] if blue_review else []) + [path for _, authored, path in detailed_surveys if authored]
        cache.run("visual-roof-plan",file_inputs([AREA/"buildings.json",terrain_path,*roof_inputs,*roof_samples])
                  |code_inputs("church_hill_blue_roof.py","church_hill_roof_plan.py","church_hill_apartment_roof.py","church_hill_roof_segments.py","roof_plane_proposals.py","church_hill_school_roof.py","church_hill_grace_roof.py", "church_hill_old_bellevue.py")|{"scope":selected,"environment":environment,
                    "camera_ids":sorted(registry["cameras"])},visual_roofs,[roof_path])
        roof_catalog = ASSETS/"roof_review.json"
        if roof_evidence.is_file():
            import church_hill_roof_residuals as residuals

            audit_path = residuals.DEST / "audit.json"
            audit_inputs = []
            if residuals.SOURCE_LOCK.is_file():
                inputs = residuals.source_tiles(read(residuals.SOURCE_LOCK))
                if all(path.is_file() for path in inputs):
                    def audit_roofs():
                        residuals.run(audit_path)

                    cache.run("roof-residuals", file_inputs([*inputs, roof_evidence, roof_path, terrain_path,
                              OUTPUT/"registry.json", AREA/"area.json", AREA/"buildings.json", AREA/"context_buildings.json"])
                              | code_inputs("church_hill_roof_residuals.py", "build_church_hill_roof_evidence.py")
                              | {"environment": environment}, audit_roofs, [audit_path])
                    audit_inputs.append(audit_path)

            tobacco_path = None
            if audit_inputs:
                import church_hill_tobacco_roof as tobacco
                roof_plan = read(roof_path)
                if any(row["building_id"] == tobacco.BUILDING_ID for row in roof_plan["additions"]):
                    tobacco_path = tobacco.STUDY

                    def prepare_tobacco_roof_review():
                        tobacco.run(audit_path, roof_path, tobacco_path)

                    cache.run("tobacco-roof-review", file_inputs([audit_path, roof_path, AREA/"buildings.json"])
                              | code_inputs("church_hill_tobacco_roof.py", "church_hill_roof_residuals.py",
                                            "church_hill_school_roof.py") | {"environment": environment},
                              prepare_tobacco_roof_review, [tobacco_path])

            def roof_inspections():
                from church_hill_roof_segments import build
                build(audit_inputs[0] if audit_inputs else None, tobacco_path)
            references = [ROOT/entry["crop"] for row in read(BATCH/"ledger.json") for entry in row["candidates"][:1]]
            cache.run("roof-inspections",file_inputs([OUTPUT/"registry.json",roof_evidence,roof_path,AREA/"buildings.json",
                      AREA/"followups/baseline-views.json",BATCH/"ledger.json",terrain_path,*references,*audit_inputs,
                      *([tobacco_path] if tobacco_path else [])])
                      |code_inputs("church_hill_roof_segments.py","roof_plane_proposals.py","fitted_roof_shells.py")|{"scope":selected},
                      roof_inspections,lambda:[roof_catalog,AREA/"roof-segments/queue.json",*sorted((AREA/"fitted-roofs/models").glob("*.glb")),*sorted((ASSETS/"review").glob("*.jpg"))])
        if bake:
            inputs = file_inputs([ASSETS/"manifest.json",PROFILE,frontage_path,roof_path,GODOT,
                *[ROOT/"godot/station_trial/tools"/p for p in ("bake_facades.gd","facade_opaque_cutout.gd","facade_openings.gd","facade_portico.gd","richmond_street_details.gd","visual_roofs.gd","short_roofs.gd")]])
            free_drive = ROOT/"godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn"
            if read(roof_path).get("replacements"):
                local = ROOT/"godot/station_trial"
                layers = re.findall(r'"path": "res://([^"]+/buildings_[^"]+\.scn)"',
                                    free_drive.read_text(encoding="utf-8"))
                active_meshes = {Path(path).stem.removeprefix("buildings_") + ".glb" for path in layers}
                meshes = (path for path in (local/"assets/rva_gis/meshes").rglob("*.glb") if path.name in active_meshes)
                inputs |= file_inputs([free_drive,*(local/path for path in layers),*meshes])
            if finish_source.exists():
                inputs |= file_inputs([finish_path])
            texture_paths = [ASSETS/name for photo in manifest["photographic_walls"]
                             for name in (photo["texture"],photo.get("inferred_fill_texture")) if name]
            inputs |= file_inputs(texture_paths)
            inputs |= file_inputs([ROOT/"godot/station_trial/assets/shockoe_materials"/name
                for name in ("sidewalk_concrete.tres","red_paving.tres","warehouse_brick.tres",
                             *[prefix+suffix+".jpg" for prefix in ("Concrete025_","PavingStones052_","Bricks097_")
                               for suffix in ("Color","NormalGL","Roughness")])])
            cache.run("godot-bake",inputs,lambda:godot(["--script","res://tools/bake_facades.gd"],"world-pipeline/bake"),
                      lambda:[ASSETS/"facades.tscn",ASSETS/"index.json",*sorted((ASSETS/"chunks").glob("*.scn")),
                              *[ASSETS/"chunks"/Path(mesh["mesh"]).name for mesh in read(ASSETS/"index.json").get("shell_meshes",[]) if mesh["mesh"]]])
        if screenshots:
            after = OUTPUT/"after"
            capture("hybrid","world-pipeline/after",views_path)
        previous_path = OUTPUT/"exceptions.json"
        previous = {r["wall_id"]:r for r in read(previous_path)} if previous_path.exists() else {}
        survey_path = AREA/"followups/wall-evidence.json"
        survey = read(survey_path)["walls"] if survey_path.exists() else {}
        finish_decisions = read(finish_path)["decisions"] if finish_source.exists() else {}
        metrics,queue = metrics_and_exceptions(registry,resolved,decisions,read(ROOT/"data/world_visual_acceptance.json"),
                                              previous,read(usage_path) if usage_path else None,survey,finish_decisions)
        write(previous_path,queue)
        write(OUTPUT/"metrics.json",metrics)
        write(OUTPUT/"review-packet.json",dict(schema="rva-world-review-packet/1", scope=selected, metrics=metrics,
              block_alignment=dict(accepted_cameras=read(block_path)["accepted_cameras"],
                                   reviewed_anchors=read(block_path)["reviewed_anchor_count"]),
              decisions=queue[:config["max_review_items"]],
              inputs={"overrides":"data/world_overrides.json","anchors":"data/world_pose_anchors.json",
                      "acceptance":"data/world_visual_acceptance.json"},
              contact_sheet=str((OUTPUT/"contact.jpg").relative_to(ROOT)),
              render_status="fresh_before_and_after" if screenshots else "saved_views_only",
              next_action="Review the highest priority unresolved frontage; record evidence or retain fallback"))
        contact_sheet(registry,queue,OUTPUT,before,after)
        summary = dict(schema="rva-world-build/1", passed=True, seconds=round(time.perf_counter()-started,3),
                       steps=cache.steps, metrics=metrics, environment=environment,
                       baked=bake, screenshots=screenshots, source_acquisition=False,
                       frontage_area_m2=read(frontage_path)["added_area_m2"],
                       visual_roof_sectors=len(read(roof_path)["additions"]),
                       override_decisions=decisions, block_alignment=read(block_path)["accepted_cameras"])
        write(OUTPUT/"summary.json",summary)
        write(OUTPUT/"current.json",dict(schema="rva-world-current/1",scope=selected,metrics=metrics,
              summary="summary.json",last_attempt="last-attempt.json",review="review-packet.json",registry="registry.json",
              resume="python tools/build_facades.py --stage world-build",next_action="Review compact packet before opening full logs"))
        print(json.dumps({"passed":True,"seconds":summary["seconds"],"rebuilt":[s["name"] for s in cache.steps if s["status"]=="rebuilt"],
                          "cached":sum(s["status"]=="cached" for s in cache.steps),"review_packet":str(OUTPUT/"review-packet.json")}))
        return summary


def run(building=None, force=False, screenshots=False, bake=True, usage_path=None):
    OUTPUT.mkdir(parents=True, exist_ok=True)
    write(OUTPUT/"last-attempt.json",dict(status="running",building=building))
    start = time.perf_counter()
    try:
        result = _run(building,force,screenshots,bake,usage_path)
    except Exception as error:
        write(OUTPUT/"last-attempt.json",dict(status="failed",error=str(error),seconds=round(time.perf_counter()-start,3),
                                              last_success="summary.json"))
        raise
    write(OUTPUT/"last-attempt.json",dict(status="passed",seconds=result["seconds"],summary="summary.json"))
    return result


if __name__ == "__main__":
    run()
