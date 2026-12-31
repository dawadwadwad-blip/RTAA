extends SceneTree
## Targeted, non-destructive updater for a cooked richmond_free_drive.tscn.
## Wires OverpassStructurePilot (6dd87d1) and DowntownExpresswayCap (7f78e99)
## directly into the scene without rebaking the city, altering road grades,
## modifying GPS graph metadata, or mutating shared cooked assets.
##
## Usage:
##   godot --headless --script res://tools/wire_freeway_corridors.gd -- <src.tscn> <dst.tscn>

const ENTRIES := [
	{
		"res_id": "6_ovpst",
		"script": "res://tools/overpass_structure_pilot.gd",
		"node_name": "OverpassStructurePilot",
		"unique_id": "1840195001",
	},
	{
		"res_id": "7_expwy",
		"script": "res://tools/downtown_expressway_cap.gd",
		"node_name": "DowntownExpresswayCap",
		"unique_id": "1840195002",
	},
]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var src_path := args[0] if args.size() >= 1 else "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
	var dst_path := args[1] if args.size() >= 2 else src_path
	var text := FileAccess.get_file_as_string(src_path)
	if text.is_empty():
		push_error("wire_freeway_corridors: cannot read " + src_path)
		quit(1)
		return

	var added := 0
	var ext_anchor := '[ext_resource type="Script" path="res://tools/target_area_roads.gd" id="5_q376k"]'
	var node_anchor := '[node name="TargetAreaRoads" type="Node3D" parent="." unique_id=95412292]'

	if not text.contains(ext_anchor):
		push_error("wire_freeway_corridors: missing TargetAreaRoads ext_resource anchor")
		quit(2)
		return
	if not text.contains(node_anchor):
		push_error("wire_freeway_corridors: missing TargetAreaRoads node anchor")
		quit(3)
		return

	var ext_insert := ""
	var node_insert := ""
	for e: Dictionary in ENTRIES:
		var script_path := str(e.script)
		var node_name := str(e.node_name)
		if not text.contains('path="' + script_path + '"'):
			ext_insert += '\n[ext_resource type="Script" path="%s" id="%s"]' % [script_path, str(e.res_id)]
		if not text.contains('[node name="' + node_name + '"'):
			node_insert += '\n\n[node name="%s" type="Node3D" parent="." unique_id=%s]\nscript = ExtResource("%s")' % [node_name, str(e.unique_id), str(e.res_id)]
			added += 1

	if not ext_insert.is_empty():
		text = text.replace(ext_anchor, ext_anchor + ext_insert)
	if not node_insert.is_empty():
		var target_block := node_anchor + '\nscript = ExtResource("5_q376k")'
		text = text.replace(target_block, target_block + node_insert)

	var out := FileAccess.open(dst_path, FileAccess.WRITE)
	if out == null:
		push_error("wire_freeway_corridors: cannot write " + dst_path)
		quit(4)
		return
	out.store_string(text)
	out.close()
	print("WIRE_FREEWAYS_DONE added=", added, " dst=", dst_path)
	quit(0)
