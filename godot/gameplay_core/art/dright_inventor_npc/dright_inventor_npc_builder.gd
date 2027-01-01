class_name DrightInventorBuilder
extends RefCounted

## Deterministic procedural builder for the Dright eccentric inventor NPC.
##
## Visual style: stylized late-PS2 / early-PS3 low-poly civic satire character.
## Rig convention: matches Wilson's (assets/ren/ren.glb) articulated joint
## hierarchy and local +Z forward orientation so motion/dialogue scripts can
## reuse compatible node names:
##
##   DrightInventorRig (Node3D, floor at y=0, +Z forward)
##     Pelvis
##       Shirt
##         Head
##         SleeveR -> ForearmR
##         SleeveL -> ForearmL -> PrototypeClicker
##       ThighR -> ShinR -> ShoeR
##       ThighL -> ShinL -> ShoeL
##
## Built purely with Godot ArrayMesh and StandardMaterial3D (GL Compatibility
## safe, zero external meshes or textures).

const TOTAL_HEIGHT := 1.76
const PELVIS_Y := 0.89

const PALETTE := {
	"skin": Color(0.79, 0.57, 0.43),
	"skin_warm": Color(0.72, 0.48, 0.36),
	"hair": Color(0.32, 0.19, 0.13),
	"hair_streak": Color(0.68, 0.67, 0.64),
	"blazer": Color(0.24, 0.33, 0.36),       # Rumpled slate-teal tweed
	"blazer_dark": Color(0.17, 0.24, 0.27),  # Lapel underside / pocket shadow
	"shirt": Color(0.93, 0.90, 0.82),        # Off-white rumpled dress shirt
	"bowtie": Color(0.86, 0.63, 0.12),       # Mustard-gold signature bow tie
	"bowtie_dark": Color(0.68, 0.47, 0.08),  # Knot crease
	"lanyard": Color(0.14, 0.50, 0.48),      # Prototype-company teal strap
	"badge_card": Color(0.96, 0.95, 0.91),   # White badge stock
	"badge_accent": Color(0.89, 0.66, 0.14), # Mustard solar stripe
	"trousers": Color(0.28, 0.26, 0.24),     # Warm charcoal chinos
	"belt": Color(0.26, 0.16, 0.11),
	"brass": Color(0.78, 0.60, 0.24),
	"goggle_frame": Color(0.18, 0.17, 0.19),
	"goggle_strap": Color(0.13, 0.12, 0.14),
	"goggle_lens": Color(0.38, 0.78, 0.84),
	"goggle_glint": Color(0.82, 0.96, 0.98),
	"shoe": Color(0.34, 0.17, 0.13),         # Oxblood leather
	"sole": Color(0.86, 0.82, 0.74),
	"ink": Color(0.12, 0.10, 0.11),
	"teeth": Color(0.96, 0.94, 0.88),
	"accent_glow": Color(0.28, 0.88, 0.62),  # Tiny clean-energy LED
	"pen_red": Color(0.78, 0.22, 0.18),
}


static func build_character() -> Node3D:
	var mats := _make_materials()
	var root := Node3D.new()
	root.name = "DrightInventorRig"
	root.set_meta("character_id", "dright_inventor_npc")
	root.set_meta("rig_convention", "wilson_compatible_v1")
	root.set_meta("forward_axis", "+Z")
	root.set_meta("target_height_m", TOTAL_HEIGHT)

	# --- Core Wilson-compatible joint hierarchy ---
	var pelvis := _joint(root, "Pelvis", Vector3(0.0, PELVIS_Y, 0.0))
	var torso := _joint(pelvis, "Shirt", Vector3(0.0, 0.085, 0.0))
	var head := _joint(torso, "Head", Vector3(0.0, 0.535, 0.0))

	var thigh_r := _joint(pelvis, "ThighR", Vector3(-0.095, -0.045, 0.0))
	var shin_r := _joint(thigh_r, "ShinR", Vector3(-0.015, -0.37, 0.006))
	var shoe_r := _joint(shin_r, "ShoeR", Vector3(-0.008, -0.365, -0.006))

	var thigh_l := _joint(pelvis, "ThighL", Vector3(0.095, -0.045, 0.0))
	var shin_l := _joint(thigh_l, "ShinL", Vector3(0.015, -0.37, 0.006))
	var shoe_l := _joint(shin_l, "ShoeL", Vector3(0.008, -0.365, -0.006))

	var sleeve_r := _joint(torso, "SleeveR", Vector3(-0.21, 0.39, 0.0))
	var forearm_r := _joint(sleeve_r, "ForearmR", Vector3(-0.06, -0.27, 0.01))

	var sleeve_l := _joint(torso, "SleeveL", Vector3(0.21, 0.39, 0.0))
	var forearm_l := _joint(sleeve_l, "ForearmL", Vector3(0.06, -0.27, 0.01))

	var clicker := _joint(forearm_l, "PrototypeClicker", Vector3(0.018, -0.265, 0.075))

	# --- Geometry: Pelvis & Belt ---
	_add_loft(pelvis, "PelvisMesh", [
		[0.095, 0.0, 0.145, 0.098, 0.0],
		[0.035, 0.0, 0.165, 0.112, 0.0],
		[-0.025, 0.0, 0.172, 0.118, -0.004],
		[-0.088, 0.0, 0.162, 0.110, 0.0],
		[-0.125, 0.0, 0.135, 0.088, 0.0],
	], 10, mats["trousers"], 0.78)
	_add_box(pelvis, "Belt", Vector3(0.0, 0.055, 0.0), Vector3(0.328, 0.036, 0.226), mats["belt"])
	_add_box(pelvis, "BeltBuckle", Vector3(0.0, 0.055, 0.118), Vector3(0.052, 0.040, 0.014), mats["brass"])
	# Rumpled blazer skirt flare over hips (slightly asymmetrical for character)
	_add_loft(pelvis, "BlazerSkirt", [
		[0.088, 0.0, 0.178, 0.118, -0.012],
		[0.005, 0.004, 0.196, 0.130, -0.016],
		[-0.075, -0.006, 0.208, 0.138, -0.022],
		[-0.135, 0.005, 0.200, 0.130, -0.028],
	], 10, mats["blazer"], 0.72)

	# --- Geometry: Torso / Rumpled Blazer / Dress Shirt / Bow Tie / Lanyard ---
	_add_loft(torso, "TorsoShirtCore", [
		[0.485, 0.0, 0.072, 0.068, 0.0],
		[0.445, 0.0, 0.125, 0.095, 0.005],
		[0.375, 0.0, 0.195, 0.118, 0.005],
		[0.240, 0.0, 0.172, 0.124, 0.008],
		[0.105, 0.0, 0.155, 0.112, 0.004],
		[0.000, 0.0, 0.150, 0.102, 0.0],
	], 10, mats["shirt"], 0.80)

	# Blazer body shell wrapping back and sides (open front V)
	_add_loft(torso, "BlazerShell", [
		[0.445, 0.0, 0.145, 0.105, -0.010],
		[0.398, 0.0, 0.222, 0.128, -0.012],
		[0.335, 0.0, 0.214, 0.134, -0.012],
		[0.225, 0.0, 0.192, 0.136, -0.010],
		[0.105, 0.0, 0.178, 0.126, -0.010],
		[0.005, 0.0, 0.178, 0.120, -0.012],
	], 12, mats["blazer"], 0.72)

	# White front shirt triangle/panel so dress shirt reads clearly between lapels
	_add_box(torso, "ShirtFrontPanel", Vector3(0.0, 0.265, 0.122), Vector3(0.115, 0.34, 0.032), mats["shirt"])
	# Shirt buttons
	for by in [0.33, 0.25, 0.17]:
		_add_box(torso, "ShirtBtn_%d" % int(by * 100), Vector3(0.0, by, 0.140), Vector3(0.014, 0.014, 0.008), mats["ink"])

	# Asymmetric rumpled lapels (left slightly popped for eccentric silhouette)
	var lapel_l := _add_box(torso, "LapelL", Vector3(0.088, 0.335, 0.128), Vector3(0.072, 0.255, 0.026), mats["blazer_dark"])
	lapel_l.rotation_degrees = Vector3(-4.0, 14.0, -21.0)
	var lapel_r := _add_box(torso, "LapelR", Vector3(-0.086, 0.328, 0.128), Vector3(0.068, 0.245, 0.026), mats["blazer_dark"])
	lapel_r.rotation_degrees = Vector3(-2.0, -13.0, 17.0)

	# Collar stand
	_add_loft(torso, "Neck", [
		[0.545, 0.0, 0.056, 0.054, 0.004],
		[0.480, 0.0, 0.066, 0.062, 0.002],
		[0.440, 0.0, 0.080, 0.072, 0.0],
	], 8, mats["skin"], 0.85)
	_add_box(torso, "ShirtCollarL", Vector3(0.044, 0.456, 0.066), Vector3(0.068, 0.040, 0.028), mats["shirt"]).rotation_degrees = Vector3(14, 18, -16)
	_add_box(torso, "ShirtCollarR", Vector3(-0.044, 0.456, 0.066), Vector3(0.068, 0.040, 0.028), mats["shirt"]).rotation_degrees = Vector3(14, -18, 16)

	# Signature Mustard-Gold Bow Tie
	var bt_center := Vector3(0.0, 0.432, 0.105)
	_add_box(torso, "BowTieKnot", bt_center, Vector3(0.032, 0.032, 0.024), mats["bowtie_dark"])
	var bt_l := _add_box(torso, "BowTieWingL", bt_center + Vector3(0.042, 0.002, -0.002), Vector3(0.064, 0.048, 0.020), mats["bowtie"])
	bt_l.rotation_degrees = Vector3(0.0, -8.0, 9.0)
	var bt_r := _add_box(torso, "BowTieWingR", bt_center + Vector3(-0.042, -0.002, -0.002), Vector3(0.064, 0.048, 0.020), mats["bowtie"])
	bt_r.rotation_degrees = Vector3(0.0, 8.0, -7.0)

	# Prototype-company Lanyard & Badge
	var strap_l := _add_box(torso, "LanyardStrapL", Vector3(0.056, 0.340, 0.136), Vector3(0.018, 0.240, 0.008), mats["lanyard"])
	strap_l.rotation_degrees = Vector3(-5.0, 6.0, 17.0)
	var strap_r := _add_box(torso, "LanyardStrapR", Vector3(-0.056, 0.340, 0.136), Vector3(0.018, 0.240, 0.008), mats["lanyard"])
	strap_r.rotation_degrees = Vector3(-5.0, -6.0, -17.0)
	_add_box(torso, "LanyardNeckBack", Vector3(0.0, 0.460, -0.072), Vector3(0.118, 0.018, 0.014), mats["lanyard"])
	_add_box(torso, "LanyardClip", Vector3(0.0, 0.214, 0.146), Vector3(0.024, 0.028, 0.014), mats["brass"])
	var badge := _add_box(torso, "BadgeCard", Vector3(0.0, 0.162, 0.149), Vector3(0.068, 0.092, 0.008), mats["badge_card"])
	badge.rotation_degrees = Vector3(-2.0, 0.0, 3.5) # Slightly askew
	_add_box(torso, "BadgeHeader", Vector3(0.0, 0.194, 0.154), Vector3(0.062, 0.020, 0.004), mats["lanyard"]).rotation_degrees = Vector3(-2.0, 0.0, 3.5)
	_add_box(torso, "BadgeStripe", Vector3(0.0, 0.142, 0.154), Vector3(0.054, 0.016, 0.004), mats["badge_accent"]).rotation_degrees = Vector3(-2.0, 0.0, 3.5)
	_add_box(torso, "BadgeLED", Vector3(-0.018, 0.166, 0.155), Vector3(0.012, 0.012, 0.004), mats["accent_glow"])

	# Breast pocket + pen
	_add_box(torso, "BreastPocket", Vector3(0.105, 0.305, 0.128), Vector3(0.056, 0.018, 0.016), mats["blazer_dark"]).rotation_degrees = Vector3(0, 12, -3)
	_add_box(torso, "PocketPen", Vector3(0.102, 0.330, 0.130), Vector3(0.010, 0.052, 0.010), mats["pen_red"]).rotation_degrees = Vector3(0, 0, -10)
	_add_box(torso, "PocketPenCap", Vector3(0.108, 0.354, 0.130), Vector3(0.012, 0.016, 0.012), mats["brass"]).rotation_degrees = Vector3(0, 0, -10)

	# --- Geometry: Head, Hair, Safety Goggles, Confident Grin ---
	_add_loft(head, "HeadMesh", [
		[0.245, 0.0, 0.056, 0.064, -0.008],
		[0.205, 0.0, 0.094, 0.106, -0.004],
		[0.145, 0.0, 0.102, 0.112, 0.000],
		[0.085, 0.0, 0.092, 0.104, 0.008],
		[0.032, 0.0, 0.072, 0.088, 0.022],
		[-0.005, 0.0, 0.042, 0.054, 0.030],
	], 10, mats["skin"], 0.78)

	# Ears
	for s in [-1.0, 1.0]:
		var ear := _add_box(head, "Ear%s" % ("R" if s < 0 else "L"), Vector3(s * 0.104, 0.125, -0.004), Vector3(0.026, 0.054, 0.032), mats["skin_warm"])
		ear.rotation_degrees = Vector3(0, -s * 12, s * 6)

	# Sculpted nose
	var nose := _add_box(head, "Nose", Vector3(0.0, 0.105, 0.112), Vector3(0.028, 0.052, 0.038), mats["skin_warm"])
	nose.rotation_degrees = Vector3(-16, 0, 0)

	# Eccentric tousled hair cap + swooping cowlick + temple grey streaks
	_add_loft(head, "HairCap", [
		[0.278, 0.008, 0.068, 0.078, -0.010],
		[0.242, 0.006, 0.108, 0.122, -0.012],
		[0.185, 0.0, 0.114, 0.124, -0.024],
		[0.120, 0.0, 0.108, 0.108, -0.038],
		[0.065, 0.0, 0.088, 0.078, -0.042],
	], 10, mats["hair"], 0.72)
	_add_box(head, "HairSwoopMain", Vector3(0.024, 0.272, 0.062), Vector3(0.145, 0.062, 0.110), mats["hair"]).rotation_degrees = Vector3(-18, 12, -16)
	_add_box(head, "HairCowlick", Vector3(-0.048, 0.292, 0.028), Vector3(0.076, 0.052, 0.078), mats["hair"]).rotation_degrees = Vector3(-24, -18, 28)
	_add_box(head, "HairStreakL", Vector3(0.102, 0.160, -0.012), Vector3(0.024, 0.080, 0.056), mats["hair_streak"]).rotation_degrees = Vector3(6, 0, 8)
	_add_box(head, "HairStreakR", Vector3(-0.102, 0.160, -0.012), Vector3(0.024, 0.080, 0.056), mats["hair_streak"]).rotation_degrees = Vector3(6, 0, -8)

	# Expressive eyebrows (one cocked higher for wildly overconfident energy)
	_add_box(head, "BrowL", Vector3(0.044, 0.174, 0.108), Vector3(0.044, 0.012, 0.014), mats["hair"]).rotation_degrees = Vector3(0, 12, 16)
	_add_box(head, "BrowR", Vector3(-0.044, 0.164, 0.108), Vector3(0.044, 0.012, 0.014), mats["hair"]).rotation_degrees = Vector3(0, -12, 6)

	# Eyes behind goggles
	for s in [-1.0, 1.0]:
		_add_box(head, "Eye%s" % ("R" if s < 0 else "L"), Vector3(s * 0.042, 0.138, 0.104), Vector3(0.022, 0.018, 0.012), mats["ink"])

	# Safety goggles (chunky brass-and-ink frames with aqua tinted lenses & strap)
	_add_box(head, "GoggleBridge", Vector3(0.0, 0.140, 0.120), Vector3(0.032, 0.018, 0.022), mats["goggle_frame"])
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		_add_box(head, "GoggleRim%s" % suf, Vector3(s * 0.048, 0.140, 0.118), Vector3(0.072, 0.062, 0.036), mats["goggle_frame"])
		_add_box(head, "GoggleBezel%s" % suf, Vector3(s * 0.048, 0.140, 0.130), Vector3(0.060, 0.050, 0.018), mats["brass"])
		_add_box(head, "GoggleLens%s" % suf, Vector3(s * 0.048, 0.140, 0.136), Vector3(0.048, 0.038, 0.010), mats["goggle_lens"])
		_add_box(head, "GoggleGlint%s" % suf, Vector3(s * 0.048 + 0.010, 0.150, 0.142), Vector3(0.018, 0.008, 0.004), mats["goggle_glint"]).rotation_degrees = Vector3(0, 0, 28)
		_add_box(head, "GoggleStrapSide%s" % suf, Vector3(s * 0.108, 0.142, 0.006), Vector3(0.018, 0.028, 0.212), mats["goggle_strap"])
	_add_box(head, "GoggleStrapBack", Vector3(0.0, 0.142, -0.106), Vector3(0.228, 0.028, 0.020), mats["goggle_strap"])

	# Confident wide grin
	_add_box(head, "GrinBase", Vector3(0.0, 0.052, 0.100), Vector3(0.076, 0.024, 0.016), mats["ink"]).rotation_degrees = Vector3(8, 0, -4)
	_add_box(head, "GrinTeeth", Vector3(0.0, 0.055, 0.106), Vector3(0.064, 0.013, 0.010), mats["teeth"]).rotation_degrees = Vector3(8, 0, -4)

	# --- Geometry: Arms & Hands (with rolled cuffs & prototype clicker prop) ---
	for side_cfg in [[-1.0, sleeve_r, forearm_r, "R"], [1.0, sleeve_l, forearm_l, "L"]]:
		var s: float = side_cfg[0]
		var arm_n: Node3D = side_cfg[1]
		var fore_n: Node3D = side_cfg[2]
		var suf: String = side_cfg[3]
		_add_loft(arm_n, "UpperSleeve" + suf, [
			[0.035, 0.0, 0.054, 0.064, 0.0],
			[-0.025, s * 0.016, 0.064, 0.068, 0.0],
			[-0.140, s * 0.042, 0.058, 0.060, 0.0],
			[-0.258, s * 0.058, 0.050, 0.052, 0.008],
		], 8, mats["blazer"], 0.78)
		_add_loft(fore_n, "ForearmSleeve" + suf, [
			[0.020, 0.0, 0.050, 0.052, 0.0],
			[-0.075, s * 0.008, 0.046, 0.048, 0.014],
			[-0.175, s * 0.012, 0.042, 0.044, 0.028],
			[-0.215, s * 0.014, 0.046, 0.048, 0.036],
		], 8, mats["blazer"], 0.78)
		# Crisp white shirt cuff peeking out of blazer sleeve
		_add_loft(fore_n, "ShirtCuff" + suf, [
			[-0.210, s * 0.014, 0.040, 0.042, 0.038],
			[-0.240, s * 0.015, 0.038, 0.040, 0.044],
		], 8, mats["shirt"], 0.78)
		# Hand (palm + fingers + thumb)
		_add_box(fore_n, "Palm" + suf, Vector3(s * 0.014, -0.270, 0.052), Vector3(0.056, 0.068, 0.030), mats["skin"])
		_add_box(fore_n, "Fingers" + suf, Vector3(s * 0.014, -0.320, 0.056), Vector3(0.050, 0.046, 0.022), mats["skin_warm"]).rotation_degrees = Vector3(-18, 0, 0)
		_add_box(fore_n, "Thumb" + suf, Vector3(-s * 0.022, -0.268, 0.066), Vector3(0.020, 0.036, 0.020), mats["skin"]).rotation_degrees = Vector3(-24, 0, s * 22)

	# Prototype handheld solar remote / clicker on left hand
	_add_box(clicker, "ClickerBody", Vector3(0.0, 0.0, 0.0), Vector3(0.050, 0.088, 0.024), mats["goggle_frame"])
	_add_box(clicker, "ClickerSolar", Vector3(0.0, 0.018, 0.013), Vector3(0.040, 0.032, 0.004), mats["lanyard"])
	_add_box(clicker, "ClickerButton", Vector3(0.0, -0.018, 0.014), Vector3(0.022, 0.018, 0.008), mats["badge_accent"])
	_add_box(clicker, "ClickerLED", Vector3(0.012, 0.048, 0.0), Vector3(0.010, 0.018, 0.010), mats["accent_glow"])

	# --- Geometry: Legs & Shoes (floor precisely at y = 0.0) ---
	for leg_cfg in [[-1.0, thigh_r, shin_r, shoe_r, "R"], [1.0, thigh_l, shin_l, shoe_l, "L"]]:
		var s: float = leg_cfg[0]
		var t_n: Node3D = leg_cfg[1]
		var k_n: Node3D = leg_cfg[2]
		var f_n: Node3D = leg_cfg[3]
		var suf: String = leg_cfg[4]
		_add_loft(t_n, "ThighMesh" + suf, [
			[0.045, 0.0, 0.080, 0.090, 0.0],
			[-0.140, s * 0.008, 0.074, 0.082, 0.0],
			[-0.310, s * 0.014, 0.064, 0.070, 0.006],
			[-0.375, s * 0.015, 0.056, 0.062, 0.008],
		], 8, mats["trousers"], 0.78)
		_add_loft(k_n, "ShinMesh" + suf, [
			[0.025, 0.0, 0.058, 0.064, 0.0],
			[-0.150, s * 0.005, 0.062, 0.068, -0.006],
			[-0.315, s * 0.008, 0.052, 0.056, 0.0],
			[-0.365, s * 0.008, 0.048, 0.052, 0.002],
		], 8, mats["trousers"], 0.78)
		# Shoe: joint y = 0.89 - 0.045 - 0.37 - 0.365 = 0.110 m -> sole bottom at -0.110 m
		_add_loft(f_n, "ShoeUpper" + suf, [
			[0.018, 0.0, 0.046, 0.056, 0.008],
			[-0.036, 0.0, 0.052, 0.082, 0.032],
			[-0.082, 0.0, 0.058, 0.122, 0.058],
		], 8, mats["shoe"], 0.65)
		_add_box(f_n, "ShoeSole" + suf, Vector3(0.0, -0.096, 0.056), Vector3(0.112, 0.028, 0.252), mats["sole"])

	# --- Animations: Idle, Present (enthusiastic presentation), Talk ---
	var anim_player := AnimationPlayer.new()
	anim_player.name = "AnimationPlayer"
	root.add_child(anim_player)

	var lib := AnimationLibrary.new()
	lib.add_animation("Idle", _build_idle_anim())
	lib.add_animation("Present", _build_present_anim())
	lib.add_animation("Talk", _build_talk_anim())
	anim_player.add_animation_library("", lib)
	anim_player.autoplay = "Idle"

	return root


static func _make_materials() -> Dictionary:
	var out := {}
	for key in PALETTE:
		var mat := StandardMaterial3D.new()
		mat.resource_name = "dright_npc_" + key
		mat.albedo_color = PALETTE[key]
		mat.roughness = 0.82
		mat.metallic = 0.0
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		if key in ["brass", "goggle_frame"]:
			mat.metallic = 0.45
			mat.roughness = 0.42
		elif key == "goggle_lens":
			mat.roughness = 0.18
			mat.metallic = 0.12
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.32, 0.80, 0.86, 0.72)
		elif key == "goggle_glint":
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		elif key == "accent_glow":
			mat.emission_enabled = true
			mat.emission = PALETTE[key]
			mat.emission_energy_multiplier = 1.2
		out[key] = mat
	return out


static func _joint(parent: Node3D, node_name: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	parent.add_child(n)
	return n


static func _add_box(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_loft(parent: Node3D, node_name: String, sections: Array, sides: int, mat: Material, power: float = 0.8) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rings: Array = []
	for sec in sections:
		var y: float = sec[0]
		var cx: float = sec[1]
		var rx: float = sec[2]
		var rz: float = sec[3]
		var cz: float = sec[4]
		var ring: Array[Vector3] = []
		for i in sides:
			var a: float = TAU * float(i) / float(sides)
			var ca := cos(a)
			var sa := sin(a)
			var px := cx + signf(ca) * pow(absf(ca), power) * rx
			var pz := cz + signf(sa) * pow(absf(sa), power) * rz
			ring.append(Vector3(px, y, pz))
		rings.append(ring)

	# Side quads
	for r in range(rings.size() - 1):
		var a_ring: Array[Vector3] = rings[r]
		var b_ring: Array[Vector3] = rings[r + 1]
		for i in sides:
			var j := (i + 1) % sides
			st.add_vertex(a_ring[i])
			st.add_vertex(b_ring[i])
			st.add_vertex(b_ring[j])
			st.add_vertex(a_ring[i])
			st.add_vertex(b_ring[j])
			st.add_vertex(a_ring[j])

	# Top cap
	var top_sec = sections[0]
	var top_c := Vector3(top_sec[1], top_sec[0], top_sec[4])
	var top_r: Array[Vector3] = rings[0]
	for i in sides:
		var j := (i + 1) % sides
		st.add_vertex(top_c)
		st.add_vertex(top_r[j])
		st.add_vertex(top_r[i])

	# Bottom cap
	var bot_sec = sections[sections.size() - 1]
	var bot_c := Vector3(bot_sec[1], bot_sec[0], bot_sec[4])
	var bot_r: Array[Vector3] = rings[rings.size() - 1]
	for i in sides:
		var j := (i + 1) % sides
		st.add_vertex(bot_c)
		st.add_vertex(bot_r[i])
		st.add_vertex(bot_r[j])

	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_rot_track(anim: Animation, path: String, times: Array, deg_keys: Array) -> void:
	var track := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(track, NodePath(path))
	for i in times.size():
		var d: Vector3 = deg_keys[i]
		var q := Basis.from_euler(Vector3(deg_to_rad(d.x), deg_to_rad(d.y), deg_to_rad(d.z))).get_rotation_quaternion()
		anim.rotation_track_insert_key(track, times[i], q)


static func _add_pos_track(anim: Animation, path: String, times: Array, pos_keys: Array) -> void:
	var track := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(track, NodePath(path))
	for i in times.size():
		anim.position_track_insert_key(track, times[i], pos_keys[i])


static func _build_idle_anim() -> Animation:
	var anim := Animation.new()
	anim.length = 3.2
	anim.loop_mode = Animation.LOOP_LINEAR
	var t := [0.0, 0.8, 1.6, 2.4, 3.2]

	_add_pos_track(anim, "Pelvis", t, [
		Vector3(0.0, PELVIS_Y, 0.0),
		Vector3(0.0, PELVIS_Y - 0.008, 0.0),
		Vector3(0.0, PELVIS_Y, 0.0),
		Vector3(0.0, PELVIS_Y - 0.006, 0.0),
		Vector3(0.0, PELVIS_Y, 0.0),
	])
	_add_rot_track(anim, "Pelvis", t, [
		Vector3(0, 0, 0), Vector3(0, 2.5, 0), Vector3(0, 0, 0), Vector3(0, -2.5, 0), Vector3(0, 0, 0),
	])
	_add_rot_track(anim, "Pelvis/Shirt", t, [
		Vector3(1.5, 0, 0), Vector3(3.0, -2.0, 0.8), Vector3(1.5, 0, 0), Vector3(2.8, 2.0, -0.8), Vector3(1.5, 0, 0),
	])
	_add_rot_track(anim, "Pelvis/Shirt/Head", t, [
		Vector3(-1.5, 0, 0), Vector3(-3.0, 5.0, -1.5), Vector3(-1.0, 0, 1.0), Vector3(-2.5, -5.0, 1.5), Vector3(-1.5, 0, 0),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveR", t, [
		Vector3(-4, 0, 6), Vector3(-8, 0, 8), Vector3(-4, 0, 6), Vector3(-2, 0, 5), Vector3(-4, 0, 6),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveR/ForearmR", t, [
		Vector3(-22, 0, 0), Vector3(-26, 0, 0), Vector3(-22, 0, 0), Vector3(-18, 0, 0), Vector3(-22, 0, 0),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveL", t, [
		Vector3(-14, 0, -9), Vector3(-18, 0, -11), Vector3(-14, 0, -9), Vector3(-12, 0, -8), Vector3(-14, 0, -9),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveL/ForearmL", t, [
		Vector3(-48, 0, 0), Vector3(-52, 0, 0), Vector3(-48, 0, 0), Vector3(-44, 0, 0), Vector3(-48, 0, 0),
	])
	_add_rot_track(anim, "Pelvis/ThighR", t, [Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0)])
	_add_rot_track(anim, "Pelvis/ThighL", t, [Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0)])
	_add_rot_track(anim, "Pelvis/ThighR/ShinR", t, [Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0)])
	_add_rot_track(anim, "Pelvis/ThighL/ShinL", t, [Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0)])
	return anim


static func _build_present_anim() -> Animation:
	## Enthusiastic big-reveal presentation pose: chest puffed, right arm thrown
	## out presenting an invisible solar miracle, left hand raising the clicker!
	var anim := Animation.new()
	anim.length = 2.4
	anim.loop_mode = Animation.LOOP_LINEAR
	var t := [0.0, 0.55, 1.2, 1.85, 2.4]

	_add_pos_track(anim, "Pelvis", t, [
		Vector3(0.0, PELVIS_Y - 0.015, 0.0),
		Vector3(0.0, PELVIS_Y + 0.004, 0.015),
		Vector3(0.0, PELVIS_Y - 0.008, 0.018),
		Vector3(0.0, PELVIS_Y + 0.002, 0.010),
		Vector3(0.0, PELVIS_Y - 0.015, 0.0),
	])
	_add_rot_track(anim, "Pelvis", t, [
		Vector3(0, -10, 0), Vector3(-2, -16, -2), Vector3(-1, -12, 0), Vector3(-2, -15, 2), Vector3(0, -10, 0),
	])
	_add_rot_track(anim, "Pelvis/Shirt", t, [
		Vector3(-4, 6, 0), Vector3(-9, 14, -3), Vector3(-7, 10, 0), Vector3(-8, 13, 2), Vector3(-4, 6, 0),
	])
	_add_rot_track(anim, "Pelvis/Shirt/Head", t, [
		Vector3(3, 6, -4), Vector3(-5, -2, -7), Vector3(-2, 4, -5), Vector3(-4, -1, 3), Vector3(3, 6, -4),
	])
	# Right arm sweeping high & wide in grand founder presentation gesture
	_add_rot_track(anim, "Pelvis/Shirt/SleeveR", t, [
		Vector3(-68, 18, 34), Vector3(-106, 26, 46), Vector3(-96, 22, 42), Vector3(-102, 24, 48), Vector3(-68, 18, 34),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveR/ForearmR", t, [
		Vector3(-34, 0, 10), Vector3(-16, 0, 6), Vector3(-22, 0, 8), Vector3(-14, 0, 4), Vector3(-34, 0, 10),
	])
	# Left arm presenting the prototype clicker proudly forward
	_add_rot_track(anim, "Pelvis/Shirt/SleeveL", t, [
		Vector3(-46, -10, -22), Vector3(-68, -16, -28), Vector3(-62, -14, -26), Vector3(-66, -15, -28), Vector3(-46, -10, -22),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveL/ForearmL", t, [
		Vector3(-64, 0, 0), Vector3(-44, 0, 0), Vector3(-48, 0, 0), Vector3(-42, 0, 0), Vector3(-64, 0, 0),
	])
	# Slight confident stance shift
	_add_rot_track(anim, "Pelvis/ThighR", t, [
		Vector3(-4, 0, 3), Vector3(-8, 0, 4), Vector3(-6, 0, 3), Vector3(-7, 0, 4), Vector3(-4, 0, 3),
	])
	_add_rot_track(anim, "Pelvis/ThighL", t, [
		Vector3(4, 0, -3), Vector3(7, 0, -4), Vector3(5, 0, -3), Vector3(6, 0, -4), Vector3(4, 0, -3),
	])
	_add_rot_track(anim, "Pelvis/ThighR/ShinR", t, [
		Vector3(4, 0, 0), Vector3(8, 0, 0), Vector3(6, 0, 0), Vector3(7, 0, 0), Vector3(4, 0, 0),
	])
	_add_rot_track(anim, "Pelvis/ThighL/ShinL", t, [
		Vector3(2, 0, 0), Vector3(3, 0, 0), Vector3(2, 0, 0), Vector3(3, 0, 0), Vector3(2, 0, 0),
	])
	return anim


static func _build_talk_anim() -> Animation:
	var anim := Animation.new()
	anim.length = 2.0
	anim.loop_mode = Animation.LOOP_LINEAR
	var t := [0.0, 0.45, 1.0, 1.5, 2.0]

	_add_pos_track(anim, "Pelvis", t, [
		Vector3(0.0, PELVIS_Y, 0.0),
		Vector3(0.0, PELVIS_Y - 0.008, 0.006),
		Vector3(0.0, PELVIS_Y - 0.002, 0.0),
		Vector3(0.0, PELVIS_Y - 0.010, 0.004),
		Vector3(0.0, PELVIS_Y, 0.0),
	])
	_add_rot_track(anim, "Pelvis/Shirt", t, [
		Vector3(2, -4, 0), Vector3(4, 5, -2), Vector3(1, -3, 1.5), Vector3(5, 4, -1), Vector3(2, -4, 0),
	])
	_add_rot_track(anim, "Pelvis/Shirt/Head", t, [
		Vector3(-2, 4, 2), Vector3(-6, -4, -3), Vector3(2, 5, 3), Vector3(-4, -3, -2), Vector3(-2, 4, 2),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveR", t, [
		Vector3(-28, 6, 14), Vector3(-52, 12, 22), Vector3(-34, 8, 16), Vector3(-58, 14, 24), Vector3(-28, 6, 14),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveR/ForearmR", t, [
		Vector3(-56, 0, 0), Vector3(-38, 0, 0), Vector3(-62, 0, 0), Vector3(-42, 0, 0), Vector3(-56, 0, 0),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveL", t, [
		Vector3(-22, 0, -12), Vector3(-36, -6, -16), Vector3(-28, -2, -14), Vector3(-32, -4, -15), Vector3(-22, 0, -12),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveL/ForearmL", t, [
		Vector3(-62, 0, 0), Vector3(-48, 0, 0), Vector3(-58, 0, 0), Vector3(-50, 0, 0), Vector3(-62, 0, 0),
	])
	return anim
