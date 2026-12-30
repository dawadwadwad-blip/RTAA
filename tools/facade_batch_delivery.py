"""Create the ten-building evidence sheet and machine-readable coverage report."""
from PIL import Image, ImageDraw, ImageOps

from facade_area import OUT, ROOT, read, sha, write


def sheet(rows, output):
    width, height = 392, 244
    canvas = Image.new("RGB",(width*max(map(len,rows)),height*len(rows)),"#20242a")
    draw = ImageDraw.Draw(canvas)
    for index,row in enumerate(rows):
        for col,(label,path) in enumerate(row):
            x,y = width*col,height*index
            draw.text((x+5,y+3),label,fill="white")
            if path and path.is_file():
                with Image.open(path) as image:
                    canvas.paste(ImageOps.contain(image,(width-5,height-24)),(x+2,y+21))
    canvas.save(output,quality=92)


def run():
    batch = OUT/"ten-building-batch"
    ledger = read(batch/"ledger.json")
    profiles = read(ROOT/"godot/station_trial/tools/facade_opening_profiles.json")
    manifest = read(ROOT/"godot/station_trial/assets/church_hill_facades/manifest.json")
    frame = read(batch/"camera-fixture/fixture.json")
    registered = {row["building_id"]:row for row in frame["buildings"]}
    corner_walls = {wall for p in profiles.values() if "corner_treatment" in p
                    for wall in (p["corner_treatment"]["frontage"],p["corner_treatment"]["return"])}
    photographs = {photo["wall_id"]:photo for photo in manifest["photographic_walls"]}
    views = {row["id"]:row for row in read(OUT/"buildings.json")}
    rows,images = [],[]
    for item in ledger:
        key = item["building_id"]
        suffix = key.split("/")[-1]
        target = item["camera_wall_id"]
        photo_walls = [wall["id"] for wall in views[key]["walls"] if wall["id"] in photographs]
        street_walls = [wall["id"] for wall in views[key]["walls"] if wall["street_facing"] and not wall["shared"]]
        profile = profiles.get(target)
        decision = "inferred_wall" if profile else "partial_photo" if photo_walls else "procedural_fallback"
        camera = next((c for c in item["candidates"] if profile and c["source_id"] in profile["source_ids"]),None)
        if camera is None and item["candidates"]:
            camera = item["candidates"][0]
        walls = registered[key]["walls"]
        rows.append(dict(building_id=key,reviewed_wall=target,mode=decision,prior_mode=item["status"],
                         photo_walls=photo_walls,street_walls=street_walls,
                         supported_style_walls=[wall["id"] for wall in views[key]["walls"] if wall["id"] in corner_walls],
                         fallback_street_walls=[wall for wall in street_walls if wall not in photo_walls and wall not in profiles and wall not in corner_walls],
                         camera_groups=len(next(w["groups"] for w in walls if w["wall"]["id"]==target)),
                         reviewed_sources=profile["source_ids"] if profile else registered[key]["prior_ids"],
                         opening_count=len(profile["openings"]) if profile else 0,
                         roof_review=profile.get("roof_treatment","unresolved_return") if profile else "unresolved",
                         decision_evidence=item["review_note"],height_source=views[key]["height_source"]))
        label = f"{suffix}  " + (camera["source_id"] if camera else "No crop")
        basename = f"way-{suffix}.png"
        images.append([(label,ROOT/camera["crop"] if camera else None),
                       ("Existing procedural",batch/item["baseline"]),
                       (decision.replace("_"," "),batch/"delivery-hybrid"/basename)])
    roof_examples = []
    for profile in profiles.values():
        kind = profile.get("roof_treatment","unresolved")
        if kind != "unresolved":
            roof_examples.append(dict(treatment=kind,dimension_status=profile["dimension_status"],
                                      source_ids=profile["source_ids"],
                                      return_treatment="reference_informed" if profile.get("corner_treatment") else "unresolved"))
    for photo in photographs.values():
        side = photo.get("side_profile")
        if side is None:
            continue
        rises = side["rises_m"]
        assert len(rises)==len(side["breaks"])+1
        assert side["breaks"]==sorted(set(side["breaks"]))
        assert all(0<x<1 for x in side["breaks"])
        record = dict(treatment="stepped_side",building_id=photo["building_id"],rises_m=rises,
                      breaks=side["breaks"],source_ids=side["sources"])
        if photo["building_id"]=="osm/way/746447813":
            assert rises[2]>max(rises[0],rises[-1]) and min(rises[1],rises[3])>rises[2]
            record.update(front_m=rises[0],middle_m=rises[2],rear_m=rises[-1],chimney_segments=[1,3])
        roof_examples.append(record)
    write(batch/"roof-treatment-audit.json",dict(control_buildings=roof_examples,
          unresolved=[r["reviewed_wall"] for r in rows if r["roof_review"]=="unresolved"],
          visual_control="review-renders/aerial-review.jpg"))
    sizes={}
    for label,folder,glob in [
        ("cached_panoramas",OUT/"lab/cache/panos","*.jpg"),
        ("current_rectification_review",batch/"rectified-evaluation","*"),
        ("offline_facade_chunks",ROOT/"godot/station_trial/assets/church_hill_facades/chunks","*.scn"),
    ]:
        sizes[label]=sum(p.stat().st_size for p in folder.glob(glob) if p.is_file())
    write(batch/"delivery-coverage.json",dict(denominator=len(rows),building_counts={
        mode:sum(r["mode"]==mode for r in rows) for mode in ("inferred_wall","partial_photo","procedural_fallback")},
        street_walls=sum(len(r["street_walls"]) for r in rows),
        photo_street_walls=sum(len(set(r["street_walls"]) & set(r["photo_walls"])) for r in rows),
        fallback_street_walls=sum(len(r["fallback_street_walls"]) for r in rows),
        supported_style_street_walls=sum(len(set(r["street_walls"]) & corner_walls) for r in rows),
        generated_openings=sum(r["opening_count"] for r in rows),
        camera_fixture_sha256=sha(batch/"camera-fixture/fixture.json"),storage_bytes=sizes,buildings=rows))
    if (batch/"delivery-hybrid/render-report.json").is_file():
        sheet(images,batch/"delivery-comparison.jpg")


if __name__=="__main__":
    run()

