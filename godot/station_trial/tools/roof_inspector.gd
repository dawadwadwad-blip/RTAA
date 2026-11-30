extends SceneTree
## Dedicated offline evidence review. Uses fixed cameras and an isolated runtime profile.
const CATALOG := "res://assets/church_hill_facades/roof_review.json"
const OVERLAY := preload("res://tools/roof_review_overlay.gd")
var world: Node3D
var driver: Node
var camera: Camera3D
var overlay: Node3D
var catalog: Dictionary
var selected := 0
var elevated := true
var detail: Label
var reference: TextureRect
var source: Label
var panel: PanelContainer
var plateau_button: Button


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	catalog = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if catalog.get("schema")!="rva-roof-review/1" or catalog.buildings.size()!=10:
		push_error("Missing frozen Church Hill roof review catalog")
		quit(1)
		return
	world = (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node("FreeDrive")
	await driver.session_ready
	driver.process_mode = Node.PROCESS_MODE_DISABLED
	for node in world.find_children("*","CanvasLayer",true,false):
		node.hide()
	camera = Camera3D.new()
	camera.far = 1500
	world.add_child(camera)
	camera.make_current()
	overlay = OVERLAY.new()
	world.add_child(overlay)
	overlay.key_pressed.connect(_unhandled_key_input)
	driver.facades.set_mode(2)
	driver.survey_stream.cell_ready.connect(_review_cell)
	interface()
	select_building(0)
	DisplayServer.window_set_title("RVA | Church Hill Roof Inspection")
	if OS.get_environment("RVA_ROOF_INSPECTOR_TEST")=="1":
		await verify()


func interface() -> void:
	var canvas := CanvasLayer.new()
	root.add_child(canvas)
	panel = PanelContainer.new()
	panel.position = Vector2(14,14)
	panel.custom_minimum_size = Vector2(350,0)
	canvas.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	var controls := HBoxContainer.new()
	box.add_child(controls)
	for item in [["Previous",previous],["Next",next],["Street / Roof",toggle_camera]]:
		var button := Button.new()
		button.text = item[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(item[1])
		controls.add_child(button)
	var switches := HBoxContainer.new()
	box.add_child(switches)
	for item in [["A / Hybrid",toggle_mode],["X-ray samples",toggle_overlay],["Proposals",toggle_proposal]]:
		var button := Button.new()
		button.text = item[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(item[1])
		switches.add_child(button)
	var model_button := Button.new()
	model_button.text = "M · Isolate fitted models"
	model_button.focus_mode = Control.FOCUS_NONE
	model_button.pressed.connect(toggle_solid)
	box.add_child(model_button)
	if catalog.has("residual_review"):
		var residual_button := Button.new()
		residual_button.text = "R · Roof height differences"
		residual_button.focus_mode = Control.FOCUS_NONE
		residual_button.pressed.connect(toggle_residuals)
		box.add_child(residual_button)
	if catalog.has("plateau_review"):
		plateau_button = Button.new()
		plateau_button.text = "T · Roof patch candidates"
		plateau_button.focus_mode = Control.FOCUS_NONE
		plateau_button.pressed.connect(toggle_plateaus)
		box.add_child(plateau_button)
	detail = Label.new()
	detail.custom_minimum_size.x = 350
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(detail)
	reference = TextureRect.new()
	reference.custom_minimum_size = Vector2(350,210)
	reference.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	reference.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(reference)
	source = Label.new()
	source.custom_minimum_size.x = 350
	source.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(source)
	var help := Label.new()
	help.text = "Left/Right select · V camera · F6 mode\nO samples · P planes · M models\nTab hide panel · Esc close"
	box.add_child(help)


func select_building(index: int) -> void:
	selected = posmod(index,catalog.buildings.size())
	var row: Dictionary = catalog.buildings[selected]
	var view: Dictionary = row.street_view
	var at := Vector3(view.position[0],view.position[1],view.position[2])
	var target := Vector3(view.target[0],view.target[1],view.target[2])
	if elevated:
		var center := Vector2.ZERO
		for point: Array in row.outline_xz:
			center += Vector2(point[0],point[1])
		center /= float(row.outline_xz.size())
		var high: float = maxf(row.prior_roof_m,row.registered_roof_m)
		target = Vector3(center.x,high-2,center.y)
		var away := Vector2(at.x-center.x,at.z-center.y).normalized()
		var distance := 78.0 if row.has("plateau_review") else 43.0
		var rise := 74.0 if row.has("plateau_review") else 35.0
		at = target + Vector3(away.x * distance, rise, away.y * distance)
	camera.position = at
	camera.look_at(target)
	camera.fov = 64
	driver.survey_stream.load_now(at)
	driver.facades.set_focus(at)
	overlay.show_building(row)
	if plateau_button != null:
		plateau_button.visible = row.has("plateau_review")
	apply_isolation()
	reference.texture = load(row.texture) as Texture2D if not row.texture.is_empty() else null
	source.text = row.attribution.get("credit","No cached reference")+"\n"+row.attribution.get("image_id","")
	refresh()


func refresh() -> void:
	var row: Dictionary = catalog.buildings[selected]
	if overlay.plateaus.visible:
		var study: Dictionary = row.plateau_review
		var error: Dictionary = study.fit_in_proposed_patches
		detail.text = "%s\nRoof study · review only\n%d patches · %.0f of %.0f m²\n90th-percentile height error  %.2f m\n%d held groups marked with crosses\nExisting street corner remains visible" % [
			row.label, study.candidate_patches.size(), study.patch_area_m2, study.remaining_footprint_m2,
			error.p90_absolute_m, study.hold_groups.size()]
		return
	if overlay.residuals.visible and row.has("residual_review"):
		var audit: Dictionary = row.residual_review
		var counts: Dictionary = audit.cell_counts
		var prior: Variant = audit.baseline.p90_absolute_m
		var current: Variant = audit.playable.p90_absolute_m
		var comparison := "No interior cells available"
		if prior != null and current != null:
			comparison = "90th-percentile error  %.2f → %.2f m" % [prior, current]
		detail.text = "%d / %d   %s\n%s\nLiDAR versus Hybrid roof plan\n%s\n%d above · %d below · %d within %.2f m\n%d edge cells excluded · %d mismatch groups\nOrange above · blue below · green within\nSand near footprint edges" % [
			selected + 1, catalog.buildings.size(), row.label, row.building_id, comparison,
			counts.get("above", 0), counts.get("below", 0), counts.get("within", 0), catalog.residual_review.tolerance_m,
			counts.get("edge", 0), audit.patches.size()]
		return
	detail.text = "%d / %d   %s\n%s\nShell %.2f m · roof median %.2f m\n%d useful groups · %.0f%% sampled\n%s\n%s" % [
		selected+1,catalog.buildings.size(),row.label,row.building_id,row.prior_roof_m,row.registered_roof_m,
		row.useful_group_count,row.sampled_fraction*100,row.geometry_status,
		"Hybrid" if driver.facades.mode==2 else "Procedural"]
	for group: Dictionary in row.groups:
		if group.status=="reviewable_samples" and group.id<3:
			detail.text += "\nGroup %d · %.2f m · slope %.1f°" % [group.id,group.median_y_m,group.slope_degrees]
	var candidates: Array = row.get("proposals",[]).filter(func(item: Dictionary) -> bool: return item.status=="preview")
	detail.text += "\n%d plane previews · %s" % [candidates.size(),"visible" if overlay.show_proposal else "hidden"]
	var shells: Array = row.get("fitted_shells",[]).filter(func(item: Dictionary) -> bool: return item.status=="fitted_review")
	detail.text += "\n%d closed models · %s" % [shells.size(),"isolated" if overlay.show_solid else "context"]
	detail.text += "\nEstimated boundaries and wall closure."


func previous() -> void:
	select_building(selected-1)


func next() -> void:
	select_building(selected+1)


func toggle_camera() -> void:
	elevated = not elevated
	select_building(selected)


func toggle_mode() -> void:
	driver.facades.set_mode(0 if driver.facades.mode==2 else 2)
	refresh()


func toggle_proposal() -> void:
	overlay.toggle_proposal()
	refresh()


func toggle_solid() -> void:
	overlay.toggle_solid()
	apply_isolation()
	refresh()


func _review_cell(_path: String, _layer: Node) -> void:
	apply_isolation()


func apply_isolation() -> void:
	for node: MeshInstance3D in world.get_node("GISLayers").find_children("*","MeshInstance3D",true,false):
		if "rva_" in str(node.name):
			node.visible = not overlay.show_solid
	driver.facades.visible = not overlay.show_solid


func toggle_overlay() -> void:
	overlay.toggle_samples()


func toggle_residuals() -> void:
	if catalog.has("residual_review"):
		overlay.toggle_residuals()
		refresh()


func toggle_plateaus() -> void:
	if catalog.buildings[selected].has("plateau_review"):
		overlay.toggle_plateaus()
		refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_LEFT: previous()
		KEY_RIGHT: next()
		KEY_V: toggle_camera()
		KEY_F6: toggle_mode()
		KEY_O: toggle_overlay()
		KEY_P: toggle_proposal()
		KEY_M: toggle_solid()
		KEY_R: toggle_residuals()
		KEY_T: toggle_plateaus()
		KEY_TAB: panel.visible = not panel.visible
		KEY_ESCAPE: quit()


func verify() -> void:
	var ids := []
	var measured := 0
	var previewed_patches := 0
	for index in catalog.buildings.size():
		select_building(index)
		if not camera.position.is_finite() or overlay.active.get_child_count()!=catalog.buildings[index].groups.size():
			push_error("Roof review camera or overlay mismatch")
			quit(1)
			return
		toggle_proposal()
		if overlay.proposal.get_child_count()!=catalog.buildings[index].proposals.filter(func(item: Dictionary) -> bool: return item.status=="preview").size():
			push_error("Proposal count mismatch")
			quit(1)
			return
		toggle_proposal()
		toggle_solid()
		if overlay.solid.get_child_count()!=catalog.buildings[index].fitted_shells.filter(func(item: Dictionary) -> bool: return item.status=="fitted_review").size():
			push_error("Fitted model count mismatch")
			quit(1)
			return
		toggle_solid()
		if catalog.has("residual_review"):
			var audit: Dictionary = catalog.buildings[index].get("residual_review", {})
			var groups: Dictionary = audit.get("preview_xzy_residual_m", {})
			var class_count := groups.values().filter(func(group: Array) -> bool: return not group.is_empty()).size()
			var point_count := 0
			for group: Array in groups.values():
				point_count += group.size()
			toggle_residuals()
			if class_count == 0 or point_count > 240 or overlay.residuals.get_child_count() != class_count or not overlay.residuals.visible or overlay.active.visible:
				push_error("Roof height difference overlay mismatch")
				quit(1)
				return
			toggle_solid()
			if overlay.residuals.visible:
				push_error("Roof height differences obscured isolated model")
				quit(1)
				return
			toggle_solid()
			toggle_residuals()
			measured += 1
		if catalog.buildings[index].has("plateau_review"):
			var study: Dictionary = catalog.buildings[index].plateau_review
			toggle_plateaus()
			var seen := {}
			for patch: Node in overlay.plateaus.get_children():
				if patch.has_meta("review_patch_id"):
					seen[patch.get_meta("review_patch_id")] = true
			if (seen.size() != study.candidate_patches.size() or not overlay.plateaus.visible
					or overlay.active.visible or overlay.residuals.visible or overlay.proposal.visible
					or not overlay.plateaus.find_children("*", "CollisionObject3D", true, false).is_empty()):
				push_error("Roof patch preview geometry or visibility failed")
				quit(1)
				return
			toggle_solid()
			if overlay.plateaus.visible:
				push_error("Roof patch proposals are visible in model isolation")
				quit(1)
				return
			toggle_solid()
			toggle_plateaus()
			previewed_patches += seen.size()
			var review_capture := OS.get_environment("RVA_TOBACCO_ROOF_CAPTURE")
			if not review_capture.is_empty() and not await capture_plateaus(review_capture):
				push_error("Could not capture the roof patch review")
				quit(1)
				return
		toggle_camera()
		toggle_mode()
		toggle_mode()
		if not catalog.buildings[index].texture.is_empty() and reference.texture==null:
			push_error("Missing offline reference")
			quit(1)
			return
		await process_frame
		var directory := OS.get_environment("RVA_ROOF_INSPECTOR_CAPTURE")
		if not directory.is_empty() and index in [1,4,9]:
			DirAccess.make_dir_recursive_absolute(directory)
			elevated = true
			select_building(index)
			if not overlay.show_proposal:
				toggle_proposal()
			for frame in 12:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(directory.path_join("building-"+str(index)+".png"))
			toggle_solid()
			for frame in 12:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(directory.path_join("fitted-"+str(index)+".png"))
			toggle_solid()
			if catalog.has("residual_review"):
				toggle_residuals()
				for frame in 12:
					await process_frame
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(directory.path_join("residual-"+str(index)+".png"))
				toggle_residuals()
		ids.append(catalog.buildings[index].building_id)
	previous()
	next()
	toggle_overlay()
	toggle_overlay()
	var report := {"passed":true,"building_ids":ids,"views_checked":20,"offline_sources":true,"proposals_checked":true,"fitted_models_checked":true,"height_difference_buildings":measured,"roof_patch_previews":previewed_patches}
	var output := OS.get_environment("RVA_ROOF_INSPECTOR_REPORT")
	if not output.is_empty():
		var file := FileAccess.open(output,FileAccess.WRITE)
		file.store_string(JSON.stringify(report,"  "))
	print("PASS: Ten-building offline roof inspector cameras, sources and switches")
	quit()


func capture_plateaus(directory: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return false
	for name: String in ["current", "proposed"]:
		for frame in 12:
			await process_frame
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(directory.path_join(name + ".png")) != OK:
			return false
		toggle_plateaus()
	return true
