extends Node3D
## Drop-in loader for pre-baked 64m Church Hill spatial chunks (LOD0/LOD1/LOD2)
## with Godot VisibilityRange fading and decoupled footprint-only StaticBody3D collision.
## Ready for future integration into richmond_free_drive.tscn without modifying it now.

const DEFAULT_MANIFEST := "res://assets/church_hill_pilot_chunks/manifest.json"

@export var manifest_path: String = DEFAULT_MANIFEST
@export var load_collisions: bool = true
@export var lod0_end_m: float = 95.0
@export var lod1_end_m: float = 190.0
@export var lod2_end_m: float = 550.0

var manifest: Dictionary = {}
var chunk_nodes: Dictionary = {}
var osm_to_chunk: Dictionary = {}

func load_chunks() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	if f == null:
		push_error("ChurchHillChunkLoader: missing manifest " + manifest_path)
		return {"ok": false}
	manifest = JSON.parse_string(f.get_as_text())
	f.close()

	var loaded_chunks := 0
	var loaded_meshes := 0
	for rec in manifest.get("chunks", []):
		var cname := String(rec["chunk_name"])
		var holder := Node3D.new()
		holder.name = cname
		add_child(holder)

		for oid in rec.get("osm_ids", []):
			osm_to_chunk[int(oid)] = cname

		var lods: Dictionary = rec.get("lods", {})
		for lod_idx in [0, 1, 2]:
			var lkey := "lod%d" % lod_idx
			if not lods.has(lkey): continue
			var lpath := String(lods[lkey]["path"])
			var ps: PackedScene = load(lpath)
			if ps == null: continue
			var inst := ps.instantiate()
			inst.name = "%s_%s" % [cname, lkey]
			var v_begin := 0.0 if lod_idx == 0 else (lod0_end_m if lod_idx == 1 else lod1_end_m)
			var v_end := lod0_end_m if lod_idx == 0 else (lod1_end_m if lod_idx == 1 else lod2_end_m)
			for ch in inst.get_children():
				if ch is GeometryInstance3D:
					var gi: GeometryInstance3D = ch
					gi.visibility_range_begin = v_begin
					gi.visibility_range_end = v_end
					gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
					loaded_meshes += 1
			holder.add_child(inst)
		chunk_nodes[cname] = holder
		loaded_chunks += 1

	var col_shapes := 0
	if load_collisions and manifest.has("collision_path"):
		var col_ps: PackedScene = load(String(manifest["collision_path"]))
		if col_ps != null:
			var col_inst := col_ps.instantiate()
			add_child(col_inst)
			col_shapes = col_inst.get_child_count()

	var load_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	return {
		"ok": true,
		"chunks_loaded": loaded_chunks,
		"mesh_instances": loaded_meshes,
		"collision_shapes": col_shapes,
		"load_time_ms": snappedf(load_ms, 0.1),
	}

func get_chunk_for_osm(osm_id: int) -> String:
	return String(osm_to_chunk.get(osm_id, ""))
