extends RefCounted
## Late-PS2 / early-PS3 visual refinement pass for the Dright Sunchaser.
##
## Attaches sculpted compact hybrid hatchback bodywork, glazing, lights,
## photovoltaic solar panels, articulated airfoil wings, multi-blade electric
## propellers, alloy wheels and Gothic Earl's Mustard livery directly onto the
## existing 15 animation pivots of `dright_solar_car.tscn`.
##
## The imported `dright_solar_car.tscn` file stays byte-identical for the
## regression suite, and NONE of the 15 pivot names, transforms, metadata or
## gameplay collision interfaces are modified.

const MESH_BATCH := preload("res://first_in_dright/first_in_dright_mesh_batch.gd")
const WHEEL_RADIUS := 0.30
const DECAL_TEX_PATH := "res://first_in_dright/assets/brand/sponsor-decal.svg"
const LOGO_TEX_PATH := "res://first_in_dright/assets/brand/logo.svg"


static func apply(vehicle_root: Node3D) -> void:
	if vehicle_root == null:
		return
	var mats := _build_materials()

	# Hide only the original boxy LOD0 visual meshes; keep LOD1 and all pivot
	# nodes, transforms, metadata and Label3D hooks completely intact.
	_hide_legacy_lod0(vehicle_root)

	var body := vehicle_root.get_node_or_null("Body") as Node3D
	if body != null:
		# Hide oversized legacy Label3D billboards on the body so the crisp
		# Gothic Earl's Mustard decal plates carry the livery cleanly.
		for legacy_name in ["Brand_Side_L", "Brand_Side_R", "Brand_Side_L_Sub", "Brand_Side_R_Sub", "Brand_Rear", "Brand_Rear_Sub"]:
			var lbl := body.get_node_or_null(legacy_name) as CanvasItem
			if lbl != null:
				lbl.visible = false
		_build_hatchback_body(body, mats)

	for wheel_name: String in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
		var wheel := vehicle_root.get_node_or_null("Wheels/" + wheel_name) as Node3D
		if wheel != null:
			var is_right: bool = wheel_name.ends_with("FR") or wheel_name.ends_with("RR")
			_build_wheel(wheel, 1.0 if is_right else -1.0, mats)

	for side_info in [
		{"name": "Wing_L", "sign": -1.0, "aileron": "Aileron_L", "prop": "Prop_Wing_L"},
		{"name": "Wing_R", "sign": 1.0, "aileron": "Aileron_R", "prop": "Prop_Wing_R"},
	]:
		var wing := vehicle_root.get_node_or_null("Wings/" + String(side_info.name)) as Node3D
		if wing != null:
			var old_lbl := wing.get_node_or_null("Brand_Wing") as Node3D
			if old_lbl != null:
				old_lbl.visible = false
			var s := float(side_info.sign)
			_build_wing(wing, s, mats)
			var aileron := wing.get_node_or_null(String(side_info.aileron)) as Node3D
			if aileron != null:
				_build_aileron(aileron, s, mats)
			var wprop := wing.get_node_or_null(String(side_info.prop)) as Node3D
			if wprop != null:
				_build_propeller(wprop, 0.34, mats)

	for prop_path in ["Propellers/Prop_Rear_L", "Propellers/Prop_Rear_R"]:
		var rprop := vehicle_root.get_node_or_null(prop_path) as Node3D
		if rprop != null:
			_build_propeller(rprop, 0.44, mats)

	for elev_name in ["Elevator_L", "Elevator_R"]:
		var elev := vehicle_root.get_node_or_null("TailControls/" + elev_name) as Node3D
		if elev != null:
			var s := -1.0 if elev_name.ends_with("L") else 1.0
			_build_elevator(elev, s, mats)

	var rudder := vehicle_root.get_node_or_null("TailControls/Rudder") as Node3D
	if rudder != null:
		_build_rudder(rudder, mats)

	# Consolidate polished sub-meshes inside each animation pivot by material
	# and shadow flag so the hero vehicle stays within a tight draw-call budget
	# while preserving all 15 animation pivots, transforms and LOD1 fallback.
	for sub_path in [
		"Body/PolishedHatchback",
		"Wheels/Wheel_FL/PolishedWheel",
		"Wheels/Wheel_FR/PolishedWheel",
		"Wheels/Wheel_RL/PolishedWheel",
		"Wheels/Wheel_RR/PolishedWheel",
		"Wings/Wing_L/PolishedWing",
		"Wings/Wing_R/PolishedWing",
		"Wings/Wing_L/Aileron_L/PolishedAileron",
		"Wings/Wing_R/Aileron_R/PolishedAileron",
		"Wings/Wing_L/Prop_Wing_L/PolishedProp",
		"Wings/Wing_R/Prop_Wing_R/PolishedProp",
		"Propellers/Prop_Rear_L/PolishedProp",
		"Propellers/Prop_Rear_R/PolishedProp",
		"TailControls/Elevator_L/PolishedElevator",
		"TailControls/Elevator_R/PolishedElevator",
		"TailControls/Rudder/PolishedRudder",
	]:
		var holder := vehicle_root.get_node_or_null(sub_path) as Node3D
		if holder != null:
			var is_major: bool = sub_path.ends_with("PolishedHatchback") or sub_path.ends_with("PolishedWing") or sub_path.ends_with("PolishedWheel")
			MESH_BATCH.merge_by_material(holder, "Merged", 44.0, is_major, true)


static func _hide_legacy_lod0(root: Node3D) -> void:
	for child in root.get_children():
		if child is MeshInstance3D and child.name == "LOD0":
			(child as MeshInstance3D).visible = false
		elif child is MeshInstance3D and child.name == "LOD1":
			# Keep LOD1 only as far-distance fallback past 42m.
			(child as MeshInstance3D).visibility_range_begin = 42.0
		if child is Node3D:
			_hide_legacy_lod0(child as Node3D)


static func _build_materials() -> Dictionary:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.95, 0.92, 0.84) # Warm parchment pearl hatchback body
	paint.metallic = 0.28
	paint.roughness = 0.24
	paint.clearcoat_enabled = true
	paint.clearcoat = 0.55
	paint.clearcoat_roughness = 0.18

	var mustard := StandardMaterial3D.new()
	mustard.albedo_color = Color(0.84, 0.63, 0.09) # Earl's Mustard royal gold #D4A017
	mustard.metallic = 0.35
	mustard.roughness = 0.28

	var burgundy := StandardMaterial3D.new()
	burgundy.albedo_color = Color(0.46, 0.06, 0.12) # Gothic Earl's burgundy accent
	burgundy.metallic = 0.18
	burgundy.roughness = 0.36

	var trim_dark := StandardMaterial3D.new()
	trim_dark.albedo_color = Color(0.11, 0.12, 0.14)
	trim_dark.metallic = 0.15
	trim_dark.roughness = 0.58

	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.08, 0.14, 0.20, 0.92)
	glass.metallic = 0.72
	glass.roughness = 0.10
	glass.clearcoat_enabled = true
	glass.clearcoat = 0.9

	var solar := StandardMaterial3D.new()
	solar.albedo_texture = _make_solar_texture()
	solar.albedo_color = Color(0.92, 0.96, 1.0)
	solar.metallic = 0.62
	solar.roughness = 0.18
	solar.uv1_scale = Vector3(2.0, 2.0, 2.0)

	var tire := StandardMaterial3D.new()
	tire.albedo_color = Color(0.09, 0.09, 0.10)
	tire.roughness = 0.86

	var alloy := StandardMaterial3D.new()
	alloy.albedo_color = Color(0.76, 0.79, 0.82)
	alloy.metallic = 0.82
	alloy.roughness = 0.24

	var headlight := StandardMaterial3D.new()
	headlight.albedo_color = Color(1.0, 0.96, 0.82)
	headlight.emission_enabled = true
	headlight.emission = Color(1.0, 0.93, 0.72)
	headlight.emission_energy_multiplier = 2.2
	headlight.roughness = 0.12

	var amber_drl := StandardMaterial3D.new()
	amber_drl.albedo_color = Color(1.0, 0.72, 0.16)
	amber_drl.emission_enabled = true
	amber_drl.emission = Color(1.0, 0.68, 0.10)
	amber_drl.emission_energy_multiplier = 1.6

	var taillight := StandardMaterial3D.new()
	taillight.albedo_color = Color(0.92, 0.14, 0.10)
	taillight.emission_enabled = true
	taillight.emission = Color(1.0, 0.16, 0.08)
	taillight.emission_energy_multiplier = 2.0
	taillight.roughness = 0.15

	var blade := StandardMaterial3D.new()
	blade.albedo_color = Color(0.18, 0.20, 0.23)
	blade.metallic = 0.35
	blade.roughness = 0.40

	var blade_tip := StandardMaterial3D.new()
	blade_tip.albedo_color = Color(0.94, 0.74, 0.12)
	blade_tip.roughness = 0.42

	var wing_body := StandardMaterial3D.new()
	wing_body.albedo_color = Color(0.94, 0.91, 0.83)
	wing_body.metallic = 0.22
	wing_body.roughness = 0.30

	var decal_door := StandardMaterial3D.new()
	decal_door.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	decal_door.roughness = 0.35
	if ResourceLoader.exists(DECAL_TEX_PATH):
		decal_door.albedo_texture = load(DECAL_TEX_PATH)
	else:
		decal_door.albedo_color = Color(0.84, 0.63, 0.09)

	var decal_hood := StandardMaterial3D.new()
	decal_hood.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	decal_hood.roughness = 0.35
	if ResourceLoader.exists(LOGO_TEX_PATH):
		decal_hood.albedo_texture = load(LOGO_TEX_PATH)
	else:
		decal_hood.albedo_color = Color(0.84, 0.63, 0.09)

	return {
		"paint": paint,
		"mustard": mustard,
		"burgundy": burgundy,
		"trim_dark": trim_dark,
		"glass": glass,
		"solar": solar,
		"tire": tire,
		"alloy": alloy,
		"headlight": headlight,
		"amber_drl": amber_drl,
		"taillight": taillight,
		"blade": blade,
		"blade_tip": blade_tip,
		"wing_body": wing_body,
		"decal_door": decal_door,
		"decal_hood": decal_hood,
	}


static func _make_solar_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var base := Color(0.06, 0.14, 0.29)
	var cell_alt := Color(0.08, 0.18, 0.35)
	var grid_line := Color(0.62, 0.74, 0.88)
	var busbar := Color(0.78, 0.84, 0.90)
	for y in range(size):
		for x in range(size):
			var cx := x % 32
			var cy := y % 32
			var col := base if ((x / 32 + y / 32) % 2 == 0) else cell_alt
			# Slight metallic sheen variation across each cell
			col = col.lightened(0.04 * float(cy) / 32.0)
			if cx == 0 or cy == 0 or cx == 31:
				col = grid_line
			elif cx == 10 or cx == 21:
				col = busbar
			elif cy % 8 == 0:
				col = col.lerp(grid_line, 0.35)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _add_part(parent: Node3D, node_name: String, mesh: Mesh, mat: Material,
		pos := Vector3.ZERO, rot_deg := Vector3.ZERO, scale_val := Vector3.ONE,
		cast_shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scale_val
	mi.visibility_range_end = 44.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func _prism(size: Vector3, left_to_right := 0.5) -> PrismMesh:
	var m := PrismMesh.new()
	m.size = size
	m.left_to_right = left_to_right
	return m


static func _cyl(r_top: float, r_bot: float, height: float, segs := 16) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bot
	m.height = height
	m.radial_segments = segs
	return m


static func _quad(size: Vector2) -> QuadMesh:
	var m := QuadMesh.new()
	m.size = size
	return m


## Sculpted compact hybrid hatchback shell centered on +Z forward, ground y=0.
static func _build_hatchback_body(parent: Node3D, mats: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "PolishedHatchback"
	parent.add_child(root)

	# --- Sculpted lower chassis (lofted profile via beveled multi-tier boxes) ---
	_add_part(root, "Undertray", _box(Vector3(1.56, 0.14, 3.88)), mats.trim_dark, Vector3(0.0, 0.25, 0.02))
	_add_part(root, "LowerBody", _box(Vector3(1.74, 0.44, 4.02)), mats.paint, Vector3(0.0, 0.52, 0.02))
	# Burgundy lower beltline racing stripe wrapping sides & front/rear
	_add_part(root, "BeltStripe", _box(Vector3(1.77, 0.075, 3.92)), mats.burgundy, Vector3(0.0, 0.62, 0.02))
	_add_part(root, "GoldPinstripe", _box(Vector3(1.78, 0.026, 3.88)), mats.mustard, Vector3(0.0, 0.67, 0.02))

	# Upper shoulder body (slightly narrower for hatchback tumblehome)
	_add_part(root, "MidBody", _box(Vector3(1.66, 0.28, 3.68)), mats.paint, Vector3(0.0, 0.84, -0.04))

	# --- Tapered aerodynamic nose & sculpted hood ---
	_add_part(root, "HoodDeck", _box(Vector3(1.52, 0.14, 1.18)), mats.paint, Vector3(0.0, 0.88, 1.38), Vector3(11.0, 0.0, 0.0))
	_add_part(root, "NoseCap", _box(Vector3(1.58, 0.34, 0.34)), mats.paint, Vector3(0.0, 0.58, 1.98), Vector3(14.0, 0.0, 0.0))
	# Front bumper & splitter
	_add_part(root, "FrontBumper", _box(Vector3(1.76, 0.22, 0.28)), mats.trim_dark, Vector3(0.0, 0.36, 2.04))
	_add_part(root, "FrontSplitter", _box(Vector3(1.78, 0.05, 0.36)), mats.mustard, Vector3(0.0, 0.24, 2.09))
	# Front grille recess & emblem bar
	_add_part(root, "FrontGrille", _box(Vector3(0.92, 0.16, 0.06)), mats.trim_dark, Vector3(0.0, 0.53, 2.13))
	_add_part(root, "GrilleBar", _box(Vector3(0.86, 0.03, 0.07)), mats.mustard, Vector3(0.0, 0.56, 2.14))

	# Recessed hood photovoltaic solar array
	_add_part(root, "HoodSolarFrame", _box(Vector3(1.06, 0.03, 0.72)), mats.trim_dark, Vector3(0.0, 0.96, 1.36), Vector3(11.0, 0.0, 0.0))
	_add_part(root, "HoodSolarCells", _box(Vector3(0.98, 0.035, 0.65)), mats.solar, Vector3(0.0, 0.968, 1.36), Vector3(11.0, 0.0, 0.0))

	# --- Multi-element headlights & amber DRL strips ---
	for side in [-1.0, 1.0]:
		var s := float(side)
		_add_part(root, "HeadlightHousing", _box(Vector3(0.32, 0.12, 0.12)), mats.trim_dark, Vector3(s * 0.62, 0.72, 2.02), Vector3(10.0, s * -10.0, 0.0))
		_add_part(root, "HeadlightLens", _box(Vector3(0.26, 0.075, 0.08)), mats.headlight, Vector3(s * 0.62, 0.72, 2.07), Vector3(10.0, s * -10.0, 0.0))
		_add_part(root, "HeadlightDRL", _box(Vector3(0.28, 0.025, 0.09)), mats.amber_drl, Vector3(s * 0.62, 0.665, 2.07), Vector3(10.0, s * -10.0, 0.0))

	# --- Compact hatchback greenhouse (cabin glass, pillars, arched roof) ---
	_add_part(root, "CabinCore", _box(Vector3(1.36, 0.44, 1.88)), mats.glass, Vector3(0.0, 1.18, -0.22))
	# Raked front windshield
	_add_part(root, "Windshield", _box(Vector3(1.38, 0.05, 0.84)), mats.glass, Vector3(0.0, 1.20, 0.86), Vector3(36.0, 0.0, 0.0))
	# Fastback rear hatch glass
	_add_part(root, "RearGlass", _box(Vector3(1.32, 0.05, 0.74)), mats.glass, Vector3(0.0, 1.19, -1.42), Vector3(-34.0, 0.0, 0.0))
	# Arched roof cap + full-length solar canopy
	_add_part(root, "RoofPanel", _box(Vector3(1.34, 0.11, 1.72)), mats.paint, Vector3(0.0, 1.44, -0.28))
	_add_part(root, "RoofSolarFrame", _box(Vector3(1.12, 0.03, 1.42)), mats.trim_dark, Vector3(0.0, 1.50, -0.28))
	_add_part(root, "RoofSolarCells", _box(Vector3(1.04, 0.035, 1.34)), mats.solar, Vector3(0.0, 1.508, -0.28))
	# Subtle roof spoiler lip
	_add_part(root, "RoofSpoiler", _box(Vector3(1.36, 0.06, 0.24)), mats.burgundy, Vector3(0.0, 1.46, -1.24), Vector3(-8.0, 0.0, 0.0))

	# A / B / C pillars for realistic hatchback silhouette
	for side in [-1.0, 1.0]:
		var s := float(side)
		_add_part(root, "APillar", _box(Vector3(0.08, 0.56, 0.09)), mats.paint, Vector3(s * 0.68, 1.19, 0.79), Vector3(36.0, 0.0, s * -10.0))
		_add_part(root, "BPillar", _box(Vector3(0.07, 0.46, 0.09)), mats.trim_dark, Vector3(s * 0.70, 1.19, -0.10))
		_add_part(root, "CPillar", _box(Vector3(0.11, 0.54, 0.14)), mats.paint, Vector3(s * 0.68, 1.19, -1.32), Vector3(-34.0, 0.0, s * 10.0))
		# Aerodynamic side mirrors
		_add_part(root, "MirrorStalk", _box(Vector3(0.14, 0.04, 0.06)), mats.trim_dark, Vector3(s * 0.84, 0.99, 0.64))
		_add_part(root, "MirrorCap", _box(Vector3(0.16, 0.10, 0.12)), mats.mustard, Vector3(s * 0.92, 1.02, 0.60))
		# Side rocker skirts
		_add_part(root, "RockerSkirt", _box(Vector3(0.10, 0.12, 2.38)), mats.trim_dark, Vector3(s * 0.87, 0.29, 0.02))
		# Door seam / handle accents
		_add_part(root, "DoorHandle", _box(Vector3(0.04, 0.035, 0.16)), mats.trim_dark, Vector3(s * 0.88, 0.84, -0.12))

	# Sculpted wheel arch flares
	for side in [-1.0, 1.0]:
		var s := float(side)
		for wz in [1.26, -1.24]:
			_add_part(root, "WheelArch", _box(Vector3(0.12, 0.10, 0.78)), mats.trim_dark, Vector3(s * 0.86, 0.64, wz))
			_add_part(root, "WheelArchRear", _box(Vector3(0.12, 0.24, 0.08)), mats.trim_dark, Vector3(s * 0.86, 0.48, wz - 0.36))
			_add_part(root, "WheelArchFront", _box(Vector3(0.12, 0.24, 0.08)), mats.trim_dark, Vector3(s * 0.86, 0.48, wz + 0.36))

	# --- Sculpted hatchback rear fascia & full-width taillight bar ---
	_add_part(root, "RearHatch", _box(Vector3(1.56, 0.42, 0.24)), mats.paint, Vector3(0.0, 0.74, -1.88))
	_add_part(root, "RearBumper", _box(Vector3(1.76, 0.24, 0.28)), mats.trim_dark, Vector3(0.0, 0.38, -2.02))
	_add_part(root, "RearDiffuser", _box(Vector3(1.32, 0.10, 0.22)), mats.mustard, Vector3(0.0, 0.25, -2.04))
	_add_part(root, "TaillightBar", _box(Vector3(1.48, 0.075, 0.06)), mats.taillight, Vector3(0.0, 0.82, -2.01))
	for side in [-1.0, 1.0]:
		_add_part(root, "TaillightCluster", _box(Vector3(0.28, 0.13, 0.07)), mats.taillight, Vector3(float(side) * 0.64, 0.80, -2.01))
	# Recessed rear plate
	_add_part(root, "RearPlate", _box(Vector3(0.42, 0.14, 0.04)), mats.paint, Vector3(0.0, 0.56, -2.01))

	# Tail boom / twin rear ducted thruster pods anchoring the rear propellers
	for side in [-1.0, 1.0]:
		var s := float(side)
		_add_part(root, "ThrusterPylon", _box(Vector3(0.14, 0.16, 0.42)), mats.trim_dark, Vector3(s * 0.52, 0.90, -1.94))
		_add_part(root, "ThrusterPod", _cyl(0.14, 0.11, 0.48, 12), mats.burgundy, Vector3(s * 0.52, 0.96, -2.06), Vector3(90.0, 0.0, 0.0))

	# Crisp Gothic Earl's Mustard SVG sponsor decals on doors and rear hatch
	_add_part(root, "DoorDecal_R", _quad(Vector2(0.86, 0.42)), mats.decal_door, Vector3(0.895, 0.50, 0.06), Vector3(0.0, 90.0, 0.0))
	_add_part(root, "DoorDecal_L", _quad(Vector2(0.86, 0.42)), mats.decal_door, Vector3(-0.895, 0.50, 0.06), Vector3(0.0, -90.0, 0.0))
	_add_part(root, "RearCrest", _quad(Vector2(0.26, 0.26)), mats.decal_hood, Vector3(0.0, 0.67, -2.015), Vector3(0.0, 180.0, 0.0))


## Rounded 16-segment tire + 5-spoke machined alloy rim + brake caliper.
static func _build_wheel(pivot: Node3D, side_sign: float, mats: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "PolishedWheel"
	pivot.add_child(root)

	# Outer rubber tire
	_add_part(root, "Tire", _cyl(WHEEL_RADIUS, WHEEL_RADIUS, 0.22, 16), mats.tire, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	# Rim lip ring & dish
	_add_part(root, "RimLip", _cyl(0.195, 0.195, 0.23, 14), mats.alloy, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	_add_part(root, "RimRecess", _cyl(0.165, 0.165, 0.235, 12), mats.trim_dark, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	# 5 machined alloy spokes
	for i in range(5):
		var a := float(i) * (TAU / 5.0)
		_add_part(root, "Spoke_%d" % i, _box(Vector3(0.035, 0.31, 0.048)), mats.alloy,
			Vector3(side_sign * 0.105, 0.0, 0.0), Vector3(rad_to_deg(a), 0.0, 0.0))
	# Center mustard hub cap
	_add_part(root, "HubCap", _cyl(0.062, 0.062, 0.255, 10), mats.mustard, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))


## Streamlined airfoil wing with upper solar array, winglet & motor nacelle.
static func _build_wing(pivot: Node3D, side_sign: float, mats: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "PolishedWing"
	pivot.add_child(root)

	var span := 2.28
	var mid_x := side_sign * (span * 0.5)
	# Main wing core (tapered slab approximating airfoil chord)
	_add_part(root, "WingCore", _box(Vector3(span, 0.085, 0.92)), mats.wing_body, Vector3(mid_x, 0.0, -0.05))
	# Rounded leading edge fairing
	_add_part(root, "LeadingEdge", _cyl(0.046, 0.046, span, 10), mats.burgundy, Vector3(mid_x, 0.0, 0.41), Vector3(0.0, 0.0, 90.0))
	# Upper wing solar cell strips
	_add_part(root, "WingSolarFrame", _box(Vector3(span - 0.30, 0.02, 0.52)), mats.trim_dark, Vector3(mid_x, 0.046, 0.02))
	_add_part(root, "WingSolarCells", _box(Vector3(span - 0.36, 0.024, 0.46)), mats.solar, Vector3(mid_x, 0.052, 0.02))
	# Royal mustard accent stripe near wingtip
	_add_part(root, "TipStripe", _box(Vector3(0.24, 0.095, 0.94)), mats.mustard, Vector3(side_sign * (span - 0.16), 0.0, -0.05))
	# Turned-up aerodynamic winglet
	_add_part(root, "Winglet", _box(Vector3(0.055, 0.34, 0.52)), mats.burgundy,
		Vector3(side_sign * (span + 0.05), 0.14, -0.14), Vector3(-12.0, 0.0, side_sign * -18.0))
	# Streamlined under-wing electric motor nacelle (aligns with Prop_Wing_L/R)
	_add_part(root, "MotorNacelle", _cyl(0.11, 0.09, 0.58, 12), mats.trim_dark,
		Vector3(side_sign * 1.15, -0.08, 0.18), Vector3(90.0, 0.0, 0.0))
	_add_part(root, "NacelleRing", _cyl(0.118, 0.118, 0.08, 12), mats.mustard,
		Vector3(side_sign * 1.15, -0.08, 0.42), Vector3(90.0, 0.0, 0.0))


static func _build_aileron(pivot: Node3D, side_sign: float, mats: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "PolishedAileron"
	pivot.add_child(root)
	_add_part(root, "Blade", _box(Vector3(1.18, 0.042, 0.24)), mats.mustard, Vector3(side_sign * 0.0, 0.0, -0.10))
	_add_part(root, "Hinge", _box(Vector3(1.18, 0.05, 0.04)), mats.trim_dark, Vector3(0.0, 0.0, 0.01))


static func _build_propeller(pivot: Node3D, radius: float, mats: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "PolishedProp"
	pivot.add_child(root)
	# Tapered metallic bullet spinner
	_add_part(root, "Spinner", _cyl(0.025, 0.095, 0.20, 12), mats.alloy, Vector3(0.0, 0.0, 0.08), Vector3(90.0, 0.0, 0.0))
	_add_part(root, "SpinnerRing", _cyl(0.098, 0.098, 0.035, 12), mats.mustard, Vector3(0.0, 0.0, -0.01), Vector3(90.0, 0.0, 0.0))
	# 3 pitched airfoil blades with yellow safety tips
	for i in range(3):
		var a := float(i) * (TAU / 3.0)
		var blade_holder := Node3D.new()
		blade_holder.rotation.z = a
		root.add_child(blade_holder)
		_add_part(blade_holder, "Blade_%d" % i, _box(Vector3(0.075, radius * 0.84, 0.018)), mats.blade,
			Vector3(0.0, radius * 0.44, 0.0), Vector3(0.0, 18.0, 0.0))
		_add_part(blade_holder, "Tip_%d" % i, _box(Vector3(0.078, radius * 0.16, 0.02)), mats.blade_tip,
			Vector3(0.0, radius * 0.90, 0.0), Vector3(0.0, 18.0, 0.0))


static func _build_elevator(pivot: Node3D, side_sign: float, mats: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "PolishedElevator"
	pivot.add_child(root)
	_add_part(root, "Tailplane", _box(Vector3(0.76, 0.048, 0.34)), mats.wing_body, Vector3(side_sign * 0.0, 0.0, -0.14))
	_add_part(root, "Trim", _box(Vector3(0.76, 0.052, 0.08)), mats.burgundy, Vector3(0.0, 0.0, -0.27))


static func _build_rudder(pivot: Node3D, mats: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "PolishedRudder"
	pivot.add_child(root)
	_add_part(root, "Fin", _box(Vector3(0.06, 0.68, 0.42)), mats.wing_body, Vector3(0.0, 0.30, -0.16), Vector3(-12.0, 0.0, 0.0))
	_add_part(root, "FinStripe", _box(Vector3(0.066, 0.14, 0.40)), mats.burgundy, Vector3(0.0, 0.50, -0.20), Vector3(-12.0, 0.0, 0.0))
	_add_part(root, "FinTip", _box(Vector3(0.07, 0.07, 0.36)), mats.mustard, Vector3(0.0, 0.64, -0.24), Vector3(-12.0, 0.0, 0.0))
