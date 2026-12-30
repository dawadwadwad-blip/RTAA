extends SceneTree
## Independent full-resolution viewport. Never rescale a source camera to fit a window.
const Old := preload("res://tools/church_hill_building_generator_v3.gd")
const Kit := preload("res://tools/church_hill_component_kit_v2.gd")

var view := SubViewport.new()
var camera := Camera3D.new()
var sun := DirectionalLight3D.new()

func _initialize() -> void:
	call_deferred("_capture")

func _capture() -> void:
	var job_path := OS.get_cmdline_user_args()[0]
	var jobs: Array = JSON.parse_string(FileAccess.get_file_as_string(job_path))
	var out := job_path.get_base_dir()
	if DisplayServer.get_name() == "headless":
		push_error("A graphics display is required")
		quit(1)
		return
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	view.add_child(camera)
	camera.current = true
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("d5e2eb")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("eff5ff")
	env.ambient_light_energy = 0.69
	camera.environment = env
	view.add_child(sun)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 155
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.light_energy = 0.43
	sun.light_color = Color("fff6ea")
	var ground := MeshInstance3D.new()
	var slab := PlaneMesh.new()
	slab.size = Vector2(190,190)
	ground.mesh = slab
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color = Color("928c81")
	ground.material_override = concrete
	view.add_child(ground)
	var mats := Kit.create_shared_materials()
	for job in jobs:
		var b: Dictionary = job.b
		var before := Old.generate(b, mats, 0)
		var after: Node3D
		if job.get("baseline_only", false):
			after = Old.generate(b, mats, 0)
		else:
			var builder = load("res://tools/ch_reconstruct.gd")
			after = builder.build(b, job.spec, 0)
		if after == null or after.get_child_count() == 0:
			push_error("No mesh for " + b.id)
			quit(1)
			return
		view.add_child(before)
		view.add_child(after)
		var n: Array = job.normal
		var normal := Vector3(n[0], 0, n[1]).normalized()
		sun.rotation = Vector3(deg_to_rad(-37), atan2(normal.x,normal.z) + 0.62, 0)
		# Isolated geometry lacks the road mesh. A neutral surface marks approximate grade.
		ground.visible = true
		ground.transform = Transform3D.IDENTITY
		ground.position.y = float(job.spec.get('grade',0)) - 0.03
		if b.id == "CH-1511169131":
			var corner: Array = b.pts_xz_local[0]
			var tangent := Vector3.UP.cross(normal)
			ground.transform = Transform3D(Basis(tangent, Vector3.UP, normal) * Basis(Vector3.FORWARD,-0.034) * Basis(Vector3.RIGHT,-0.078),Vector3(corner[0],-0.10,corner[1]))
		if b.id in ["CH-822722115","CH-266957167"]:
			var front: Array = b.pts_xz_local[int(job.spec.edge)]
			var slope := 0.108 if b.id == "CH-822722115" else -0.227
			ground.transform = Transform3D(Basis(Vector3.UP.cross(normal), Vector3.UP, normal) * Basis(Vector3.RIGHT,slope), Vector3(front[0],ground.position.y,front[1]))
		if job.spec.has("street_gradient"):
			var axis_x := Vector3.UP.cross(normal)
			var gradient: Array = job.spec.street_gradient
			var wall_end: Array = b.pts_xz_local[int(job.spec.edge)]
			var basis_x := axis_x + Vector3.UP * float(gradient[0])
			var basis_z := normal + Vector3.UP * float(gradient[1])
			ground.transform = Transform3D(Basis(basis_x,basis_z.cross(basis_x).normalized(),basis_z),Vector3(wall_end[0],ground.position.y,wall_end[1]))
		for p in job.photos:
			var photo := Image.load_from_file(p.path)
			if photo == null:
				quit(1)
				return
			photo.convert(Image.FORMAT_RGB8)
			var sz := photo.get_size()
			view.size = sz
			var sheet := Image.create(sz.x * 3, sz.y, false, Image.FORMAT_RGB8)
			sheet.blit_rect(photo, Rect2i(Vector2i.ZERO,sz), Vector2i.ZERO)
			camera.position = Vector3(p.x - b.world_cx, p.y - b.ground_y, p.z - b.world_cz)
			ground.visible = ground.to_local(camera.position).y > 0.01
			camera.rotation_degrees = Vector3(p.pitch, -p.grid_yaw, p.roll)
			camera.set_perspective(p.fov, 0.05, 400)
			var prefix := out.path_join(p.key)
			for variant in [0,1]:
				before.visible = variant == 0
				after.visible = variant == 1
				var img: Image = await _readback()
				if img.save_jpg(prefix + ["_old.jpg","_new.jpg"][variant],0.975) != OK:
					quit(1)
					return
				sheet.blit_rect(img, Rect2i(Vector2i.ZERO,sz), Vector2i(sz.x * (variant + 1),0))
			if sheet.save_jpg(prefix+".jpg",0.96) != OK:
				quit(1)
				return
		# Project all bounding corners on the wall axes, keeping sloped roofs and projections.
		var bounds := AABB()
		var started := false
		for m in after.find_children("*","MeshInstance3D",true,false):
			var box: AABB = m.global_transform * m.get_aabb()
			bounds = bounds.merge(box) if started else box
			started = true
		if not started:
			quit(1)
			return
		view.size = Vector2i(1280,800)
		# Fit both versions in one perspective frustum, preserving identical poses.
		var center := bounds.get_center()
		center.y = bounds.end.y * 0.48
		var drift := normal.rotated(Vector3.UP,0.17)
		camera.position = center + drift * 10.0
		camera.look_at(center,Vector3.UP)
		camera.set_perspective(52.0,0.05,600)
		var distance := 1.0
		for model in [before,after]:
			for m in model.find_children("*","MeshInstance3D",true,false):
				var to_center: Transform3D = Transform3D(camera.basis,center).affine_inverse() * m.global_transform
				for v in m.mesh.get_faces():
					var u: Vector3 = to_center * v
					distance = maxf(distance,u.z + 1.10*maxf(absf(u.x),absf(u.y)*1.6)/tan(deg_to_rad(26)))
		camera.position = center + drift * distance
		ground.visible = true
		for variant in [0,1]:
			before.visible = variant == 0
			after.visible = variant == 1
			var focused: Image = await _readback()
			if focused.save_jpg(out.path_join(b.id+["_focused_old.jpg","_focused_new.jpg"][variant]),0.96) != OK:
				quit(1)
				return
		ground.visible = job.spec.has("street_front") or job.spec.has("cottage") or job.spec.has("block12")
		for oblique in [false,true]:
			var axis := normal.rotated(Vector3.UP,0.55) if oblique else normal
			var dist := bounds.size.length() + 8.0
			camera.position = bounds.get_center() + axis * dist
			if oblique:
				camera.position.y += dist * 0.17
			elif job.spec.has("street_front") or job.spec.has("cottage") or job.spec.has("block12"):
				camera.position.y += dist * 0.12
			camera.look_at(bounds.get_center(),Vector3.UP)
			var frame := Rect2()
			for m in after.find_children("*","MeshInstance3D",true,false):
				var to_view: Transform3D = camera.global_transform.affine_inverse() * m.global_transform
				for v in m.mesh.get_faces():
					var u: Vector3 = to_view * v
					frame = frame.expand(Vector2(u.x, u.y))
			camera.translate_object_local(Vector3(frame.get_center().x, frame.get_center().y, 0))
			camera.set_orthogonal(maxf(frame.size.x,frame.size.y*1.6)*1.12,0.05,400)
			var render: Image = await _readback()
			var suffix := "_oblique.jpg" if oblique else "_elevation.jpg"
			if render.save_jpg(out.path_join(b.id+suffix),0.97) != OK:
				quit(1)
				return
		before.free()
		after.free()
		print("CAPTURED ", b.id, " ", job.photos.size())
	quit(0)

func _readback() -> Image:
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := view.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img
