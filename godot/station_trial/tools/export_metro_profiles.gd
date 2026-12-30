extends SceneTree

func _initialize() -> void:
	var profiles := {}
	for pair in [["broad_st_us250_bridge","broad_st_us250_route"],["i95_shockoe_viaduct","i95_corridor_extended_route"]]:
		var model = load("res://tools/" + pair[0] + ".gd").new()
		var data = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://../../data/" + pair[1] + ".json")))
		for w in data.ways:
			var pts: Array = w.points_xyz
			var d := PackedFloat64Array([0.0])
			for i in range(1, pts.size()):
				d.append(d[-1] + Vector2(pts[i][0]-pts[i-1][0],pts[i][2]-pts[i-1][2]).length())
			var rows := []
			for i in pts.size():
				var p = pts[i]
				rows.append([p[0],model._eval_deck_y(int(w.osm_id), d[i]/d[-1], p[1]),p[2]])
			profiles[int(w.osm_id)] = rows
		model.free()
	FileAccess.open("res://../../outputs/metro_profiles.json",FileAccess.WRITE).store_string(JSON.stringify(profiles))
	quit()
