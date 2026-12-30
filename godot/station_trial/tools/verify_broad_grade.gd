extends SceneTree

const Network := preload("res://tools/metro_network.gd")

func _initialize() -> void:
	check.call_deferred()

func check() -> void:
	var world = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	root.add_child(world)
	var start := Vector3(Network.BROAD_START.x, 26, Network.BROAD_START.y)
	for i in 10:
		await physics_frame
	world.get_node("GISLayers").load_now(start)
	for i in 10:
		await physics_frame
	var space := world.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
	var failures := 0
	for route in [[44703328,307770892,253279191,120374942,102209662,102209704,572934555,120374943,653848524], [371244307,572933866,371244306,572934556,253279195,693428838,253279194,-307770892,-44703328]]:
		var peak := 0.0
		var count := 0
		for id in route:
			var pts: Array = Network.by_id[absi(id)].duplicate()
			if id < 0:
				pts.reverse()
			for i in range(1,pts.size()):
				var a := Vector2(pts[i-1][0],pts[i-1][2])
				var b := Vector2(pts[i][0],pts[i][2])
				var steps := ceili(a.distance_to(b)*2)
				for j in steps:
					var pos := a.lerp(b,float(j)/steps)
					if (pos-Network.BROAD_START).dot(Network.BROAD_RUN) > Network.BROAD_RUN.length_squared():
						continue
					# Sample wheel tracks as well as the route centerline.
					for lateral in [-0.85, 0.0, 0.85]:
						var track := pos + (b-a).normalized().orthogonal() * float(lateral)
						var at := Vector3(track.x,Network.broad_height(track),track.y)
						var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*2,at-Vector3.UP*2,17))
						var error := absf(hit.position.y-at.y) if hit else 99.0
						if error > .05:
							if failures < 8:
								print(id," ",at," ",error," ",hit.collider.get_path() if hit else "gap")
							failures += 1
						peak = maxf(error,peak)
						count += 1
		print("Broad samples=",count," max error=",peak)
	quit(1 if failures else 0)
