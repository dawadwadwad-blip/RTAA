extends Node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	run.call_deferred()

func run() -> void:
	var s = get_parent()
	var kind := OS.get_environment("RVA_UA3_TEST")
	var video := kind == "cold"
	var folder := OS.get_environment("APPDATA").replace("\\", "/") + "/frames/"
	DirAccess.make_dir_recursive_absolute(folder)
	var frames := 0
	var t := Time.get_ticks_msec()
	var last := -100
	var bad := 0
	var profile := ""
	for phase in ["new", "reload"]:
		if phase == "new":
			await get_tree().create_timer(0.6).timeout
			s.new_game()
		else:
			s.load_profile(profile)
		var exposed := 0
		var settled := 0
		var intervals := []
		var prev := 0
		while settled < 120:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_msec()
			if now - t > 240000 or s.mode == "error":
				print("UA3 startup timeout/error ", s.mode)
				get_tree().quit(2)
				return
			if video and now - last >= 65:
				var im := get_viewport().get_texture().get_image()
				im.resize(854,480)
				im.save_jpg(folder + "%08d.jpg" % (now-t),0.89)
				last = now
				frames += 1
			if s.startup_screen.visible and s.startup_screen.root.modulate.a >= 0.99999:
				continue
			exposed += 1
			if s.mode != "playing" or s.world == null:
				bad += 1
				continue
			var d = s.world.get_node("FreeDrive")
			var stream = s.world.get_node("GISLayers")
			if not d.initialized or not d.deferred_ready or not d._startup_camera_failure().is_empty() or not d._startup_pose_failure().is_empty() or stream.is_streaming():
				bad += 1
				print("UA3 bad frame ",exposed," ",d._startup_camera_failure()," ",d._startup_pose_failure()," stream=",stream.is_streaming())
			if not s.startup_screen.visible:
				settled += 1
				if prev > 0: intervals.append(now-prev)
				prev = now
		intervals.sort()
		print("UA3 ",kind," ",phase," exposed=",exposed," cumulative_bad=",bad," median/p95/max ms=",intervals[59],"/",intervals[113],"/",intervals.back())
		profile = s.active_path
		if video:
			Input.action_press("gas")
			for i in 90:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_msec()
				if now-last >= 65:
					var img := get_viewport().get_texture().get_image()
					img.resize(854,480)
					img.save_jpg(folder + "%08d.jpg" % (now-t),0.89)
					last = now
			Input.action_release("gas")
			video = false
	print("UA3 completed bad=",bad," frames=",frames)
	get_tree().quit(int(bad>0))
