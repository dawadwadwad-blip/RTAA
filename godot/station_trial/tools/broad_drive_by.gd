extends SceneTree
## Render a continuous passenger-side view along cooked edge 204588078/5.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var out_dir := OS.get_environment("RVA_BROAD_FRAMES")
	if out_dir.is_empty() or DirAccess.make_dir_recursive_absolute(out_dir) != OK:
		quit(2)
		return
	var world := (load("res://assets/rva_gis/pilot/richmond_free_drive.tscn") as PackedScene).instantiate()
	root.add_child(world)
	var driver = world.get_node("FreeDrive")
	await driver.session_ready
	driver.process_mode = Node.PROCESS_MODE_DISABLED
	for layer in world.find_children("*","CanvasLayer",true,false):
		layer.hide()
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	cam.fov = 65.0
	cam.far = 1500
	driver.sun.global_basis = Basis.looking_at(-Vector3(-0.45,0.72,-0.53).normalized(),Vector3.UP)
	driver.sun.light_energy = 1.35
	driver.sun.light_color = Color(1.0,0.96,0.90)
	var start := Vector3(318.662,0,68.866)
	var along := Vector3(0.78535,0,0.619).normalized()
	var outward := Vector3.UP.cross(along)
	var east := "--east" in OS.get_cmdline_user_args()
	var frames := 450 if east else 330
	var focus := start+along*(49.5 if east else 12.5)+outward*11.8
	world.get_node("GISLayers").load_now(focus)
	driver.facades.set_focus(focus)
	await physics_frame
	await physics_frame
	var state := cam.get_world_3d().direct_space_state
	for i in range(-24,frames):
		var t := maxf(0,i)/(frames-1)
		var wall := start+along*(lerpf(20.0,90.0,t) if east else lerpf(-5.0,29.0,t))
		var at := wall+outward*11.8
		var ground := state.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*55,at+Vector3.UP*46,2))
		if ground.is_empty():
			printerr("No road at ",at)
			quit(3)
			return
		cam.look_at_from_position(ground.position+Vector3.UP*1.65,wall+along*(lerpf(5.7,-3.9,t)-9.1*smoothstep(0.76,1.0,t) if east else lerpf(5.7,-3.9,t))+Vector3.UP*55.60)
		await RenderingServer.frame_post_draw
		if i >= 0 and root.get_texture().get_image().save_jpg(out_dir.path_join("%04d.jpg"%i),0.96) != OK:
			quit(4)
			return
	print(frames," frames over continuous road hits")
	quit()
