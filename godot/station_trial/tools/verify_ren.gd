extends SceneTree
## Run with --headless --fixed-fps 60 --script res://tools/verify_ren.gd

const WALKER := preload("res://on_foot.gd")
const REN := preload("res://assets/ren/ren.glb")


func _initialize() -> void:
	check_player.call_deferred()


func check_player() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	root.add_child(ground)
	var ren := WALKER.new(REN)
	root.add_child(ren)
	var pedestrian := WALKER.new()
	root.add_child(pedestrian)
	if pedestrian.clipboard != null or pedestrian.model == REN or ren.visible or not ren.clipboard:
		push_error("Incorrect player or pedestrian appearance")
		quit(1)
		return
	for carrying in [false, true, false]:
		ren.set_parcel(carrying)
		ren.step_out(Vector3.ZERO, 0)
		for moving in [false, true, false]:
			for frame in 30:
				await physics_frame
				ren.walk_direction(1.0 / 60, Vector3.BACK if moving else Vector3.ZERO, 2.5)
			var expected := ("Carry" if carrying else "") + ("Walk" if moving else "Idle")
			if ren.animation.current_animation != expected or ren.clipboard.visible == carrying \
					or ren.parcel.is_visible_in_tree() != carrying or not ren.is_on_floor():
				push_error("Incorrect state for " + expected)
				quit(1)
				return
		ren.step_in()
		if ren.visible or ren.animation.is_playing() or ren.parcel.is_visible_in_tree():
			push_error("Player still active after entering truck")
			quit(1)
			return
	print("Wilson passed idle, walk, cargo, stow and ambient model checks")
	quit()
