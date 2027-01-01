class_name DrightInventorBuilder
extends RefCounted

## Deterministic procedural builder for the Dright inventor NPC (v3).
## Built to match the approved production character reference sheet
## (Gordon Dright — older eccentric Richmond maker-space hipster):
##   - Mid-40s ordinary, charming, sleep-deprived face with forehead creases,
##     crow's feet, under-eye bags, slightly larger nose, and lopsided grin
##   - Continuous sculpted head mesh with integrated UV-mapped short scruffy
##     salt-and-pepper beard & mustache (zero floating beard geometry)
##   - Solid layered messy medium-length brown hair with receding temples &
##     salt-and-pepper grey flecks (zero floating flat ribbons)
##   - Round tortoiseshell glasses sitting very faintly askew
##   - Full-length (below-knee) open WHITE-ON-WHITE FLANNEL PLAID lab coat
##     (ivory/cream/chalk-white/dove-gray checks), rolled-up mid-forearm sleeves,
##     rear vent, hip patch pockets, and front chest pocket ("frocket") with a
##     pocket protector & dark fountain pen with brass clip
##   - Faded charcoal-slate graphic T-shirt (sunburst & arched river-bridge art)
##   - Bright mustard-yellow sponsor lanyard & askew ID badge
##   - Subtle forearm tattoos (right: arched bridge; left: sun & gear motif)
##   - Articulated 5-finger hands holding PrototypeClicker on left hand
##   - Dark indigo cuffed jeans with lighter weft turn-ups & worn brown boots
##
## Rig convention: exact Wilson-compatible (assets/ren/ren.glb) Node3D hierarchy
## and local +Z forward orientation.
##
## Angle convention for shell helpers:
##   px = sin(rad) * rx,  pz = cos(rad) * rz
##   0 deg = FRONT (+Z), 90 deg = LEFT (+X), 180 deg = BACK (-Z), 270 deg = RIGHT (-X)

const TOTAL_HEIGHT := 1.78
const PELVIS_Y := 0.90

const PALETTE := {
	"skin": Color(0.81, 0.63, 0.51),
	"skin_warm": Color(0.73, 0.53, 0.42),
	"skin_shadow": Color(0.62, 0.45, 0.37),
	"sclera": Color(0.92, 0.90, 0.87),
	"iris": Color(0.36, 0.30, 0.22),
	"hair": Color(0.30, 0.22, 0.16),
	"hair_grey": Color(0.56, 0.55, 0.53),
	"tee_base": Color(0.24, 0.26, 0.25),
	"tee_rib": Color(0.19, 0.21, 0.20),
	"lanyard_mustard": Color(0.88, 0.66, 0.14),
	"lanyard_edge": Color(0.68, 0.48, 0.08),
	"denim": Color(0.15, 0.19, 0.26),
	"denim_cuff": Color(0.42, 0.46, 0.51),
	"belt": Color(0.28, 0.17, 0.11),
	"brass": Color(0.76, 0.59, 0.26),
	"tortoise": Color(0.26, 0.16, 0.10),
	"glasses_metal": Color(0.38, 0.31, 0.22),
	"boot": Color(0.30, 0.19, 0.13),
	"boot_scuff": Color(0.40, 0.27, 0.19),
	"sole": Color(0.15, 0.13, 0.12),
	"lace": Color(0.44, 0.32, 0.22),
	"sock": Color(0.20, 0.22, 0.23),
	"ink": Color(0.10, 0.09, 0.09),
	"accent_glow": Color(0.28, 0.90, 0.62),
	"fountain_pen": Color(0.14, 0.13, 0.16),
	"protector": Color(0.86, 0.87, 0.84),
	"clicker_body": Color(0.18, 0.19, 0.21),
	"clicker_solar": Color(0.12, 0.34, 0.42),
}


static func build_character() -> Node3D:
	var mats := _make_materials()
	var root := Node3D.new()
	root.name = "DrightInventorRig"
	root.set_meta("character_id", "dright_inventor_npc")
	root.set_meta("character_version", "v3_flannel_whitecoat_sheet")
	root.set_meta("rig_convention", "wilson_compatible_v1")
	root.set_meta("forward_axis", "+Z")
	root.set_meta("target_height_m", TOTAL_HEIGHT)

	# --- Core Wilson-compatible joint hierarchy ---
	var pelvis := _joint(root, "Pelvis", Vector3(0.0, PELVIS_Y, 0.0))
	var torso := _joint(pelvis, "Shirt", Vector3(0.0, 0.088, 0.0))
	var head := _joint(torso, "Head", Vector3(0.0, 0.532, 0.0))

	var thigh_r := _joint(pelvis, "ThighR", Vector3(-0.094, -0.044, 0.0))
	var shin_r := _joint(thigh_r, "ShinR", Vector3(-0.012, -0.376, 0.006))
	var shoe_r := _joint(shin_r, "ShoeR", Vector3(-0.006, -0.370, -0.006))

	var thigh_l := _joint(pelvis, "ThighL", Vector3(0.094, -0.044, 0.0))
	var shin_l := _joint(thigh_l, "ShinL", Vector3(0.012, -0.376, 0.006))
	var shoe_l := _joint(shin_l, "ShoeL", Vector3(0.006, -0.370, -0.006))

	var sleeve_r := _joint(torso, "SleeveR", Vector3(-0.208, 0.388, -0.004))
	var forearm_r := _joint(sleeve_r, "ForearmR", Vector3(-0.056, -0.268, 0.012))

	var sleeve_l := _joint(torso, "SleeveL", Vector3(0.208, 0.388, -0.004))
	var forearm_l := _joint(sleeve_l, "ForearmL", Vector3(0.056, -0.268, 0.012))

	var clicker := _joint(forearm_l, "PrototypeClicker", Vector3(0.014, -0.278, 0.068))

	_build_pelvis_belt_and_coat_skirt(pelvis, mats)
	_build_torso_tee_whitecoat_lanyard(torso, mats)
	_build_head_face_hair_glasses(head, mats)
	_build_arms_tattoos_and_hands(sleeve_r, forearm_r, -1.0, "R", mats, false)
	_build_arms_tattoos_and_hands(sleeve_l, forearm_l, 1.0, "L", mats, true)
	_build_clicker_prop(clicker, mats)
	_build_legs_and_boots(thigh_r, shin_r, shoe_r, -1.0, "R", mats)
	_build_legs_and_boots(thigh_l, shin_l, shoe_l, 1.0, "L", mats)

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


static func _build_pelvis_belt_and_coat_skirt(pelvis: Node3D, mats: Dictionary) -> void:
	# Dark indigo denim pelvis/hips (slightly fuller mid-40s build)
	_add_smooth_loft(pelvis, "PelvisDenim", [
		[0.098, 0.0, 0.156, 0.106, 0.004],
		[0.048, 0.0, 0.170, 0.114, 0.002],
		[-0.012, 0.0, 0.178, 0.120, -0.006],
		[-0.072, 0.0, 0.170, 0.114, -0.004],
		[-0.122, 0.0, 0.136, 0.090, 0.000],
	], 18, mats["denim"], 0.86)

	# Worn brown leather belt & brass buckle
	_add_smooth_loft(pelvis, "LeatherBelt", [
		[0.084, 0.0, 0.162, 0.110, 0.005],
		[0.050, 0.0, 0.166, 0.113, 0.005],
	], 20, mats["belt"], 0.84)
	_add_box(pelvis, "BeltBuckle", Vector3(0.0, 0.067, 0.119), Vector3(0.046, 0.036, 0.012), mats["brass"])
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		_add_box(pelvis, "BeltLoop" + suf, Vector3(s * 0.094, 0.067, 0.090), Vector3(0.014, 0.040, 0.012), mats["denim"]).rotation_degrees = Vector3(0, -s * 30, 0)

	# Full-length lab coat LOWER SKIRT: reaches down to y_rel = -0.49 m (world y = 0.41 m,
	# clearly below the knees at ~0.47 m, exposing lower calves, cuffs, and boots!).
	# Spans +28 deg (front-left) around back (180 deg) to +332 deg (front-right),
	# leaving the front (-28..+28 deg) wide open!
	_add_open_shell_loft(pelvis, "WhitecoatSkirt", [
		[0.096, 0.0, 0.194, 0.132, -0.008],
		[-0.020, 0.0, 0.208, 0.140, -0.010],
		[-0.180, 0.0, 0.220, 0.148, -0.012],
		[-0.340, 0.0, 0.232, 0.156, -0.014],
		[-0.490, 0.0, 0.242, 0.164, -0.016],
	], 24, deg_to_rad(28.0), deg_to_rad(332.0), mats["whitecoat_plaid"], 0.84, 0.012)

	# Subtle rear center vent seam line on back of coat skirt
	_add_box(pelvis, "CoatRearVentLine", Vector3(0.0, -0.320, -0.168), Vector3(0.007, 0.340, 0.006), mats["whitecoat_shadow"])

	# Lower hip patch pockets on front-sides of lab coat
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var hp := _add_box(pelvis, "CoatHipPocket" + suf, Vector3(s * 0.142, -0.135, 0.104), Vector3(0.078, 0.118, 0.012), mats["whitecoat_plaid"])
		hp.rotation_degrees = Vector3(0.0, s * 36.0, 0.0)


static func _build_torso_tee_whitecoat_lanyard(torso: Node3D, mats: Dictionary) -> void:
	# Anatomical neck with smooth trapezius flare
	_add_smooth_loft(torso, "NeckMesh", [
		[0.548, 0.0, 0.056, 0.056, 0.006],
		[0.498, 0.0, 0.060, 0.060, 0.004],
		[0.452, 0.0, 0.078, 0.070, 0.000],
		[0.422, 0.0, 0.118, 0.088, -0.004],
	], 18, mats["skin"], 0.90)

	# Faded charcoal-slate graphic T-shirt (slightly softer mid-40s torso)
	_add_smooth_loft(torso, "GraphicTeeCore", [
		[0.448, 0.0, 0.120, 0.092, 0.000],
		[0.402, 0.0, 0.194, 0.114, 0.004],
		[0.320, 0.0, 0.190, 0.124, 0.012],
		[0.205, 0.0, 0.174, 0.124, 0.014], # gentle natural mid-40s waist
		[0.095, 0.0, 0.164, 0.116, 0.008],
		[0.000, 0.0, 0.158, 0.108, 0.004],
	], 24, mats["tee_graphic"], 0.86)

	# Crew-neck ribbed collar ring
	_add_torus_tube(torso, "TeeCollarRib", Vector3(0.0, 0.442, 0.008), 0.078, 0.012, 22, 8, mats["tee_rib"], Vector3(10, 0, 0), Vector3(1.0, 1.0, 0.94))

	# OPEN WHITE-ON-WHITE FLANNEL PLAID LAB COAT (torso upper body)
	# Spans +34 deg (front-left) around back (180 deg) to +326 deg (front-right),
	# leaving (-34..+34 deg) completely open across the chest so the graphic tee
	# and mustard lanyard read clearly with ZERO clipping!
	_add_open_shell_loft(torso, "WhitecoatUpper", [
		[0.448, 0.0, 0.144, 0.108, -0.006],
		[0.402, 0.0, 0.224, 0.130, -0.008],
		[0.320, 0.0, 0.218, 0.138, -0.004],
		[0.205, 0.0, 0.202, 0.138, -0.004],
		[0.095, 0.0, 0.194, 0.132, -0.006],
		[0.004, 0.0, 0.192, 0.128, -0.008],
	], 24, deg_to_rad(34.0), deg_to_rad(326.0), mats["whitecoat_plaid"], 0.84, 0.013)

	# Lab coat collar wrapping back & sides of neck (+115 deg around back to +245 deg)
	_add_open_shell_loft(torso, "WhitecoatCollar", [
		[0.484, 0.0, 0.098, 0.088, -0.008],
		[0.444, 0.0, 0.118, 0.102, -0.006],
	], 16, deg_to_rad(108.0), deg_to_rad(252.0), mats["whitecoat_plaid"], 0.88, 0.010)

	# Notched lab-coat lapels resting cleanly along the open front edges
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var lapel := _add_box(torso, "WhitecoatLapel" + suf, Vector3(s * 0.104, 0.352, 0.114), Vector3(0.056, 0.210, 0.014), mats["whitecoat_plaid"])
		lapel.rotation_degrees = Vector3(-3.0, -s * 24.0, -s * 14.0)
		# Small front coat buttons along lower open edge
		for by in [0.16, 0.06]:
			_add_ellipsoid(torso, "CoatBtn_%s_%d" % [suf, int(by * 100)], Vector3(s * 0.102, by, 0.122), Vector3(0.008, 0.008, 0.005), 6, 4, mats["whitecoat_shadow"])

	# Left chest pocket ("frocket") + pocket protector + fountain pen with brass clip
	var frocket := _add_box(torso, "FrocketL", Vector3(0.132, 0.292, 0.118), Vector3(0.066, 0.082, 0.012), mats["whitecoat_plaid"])
	frocket.rotation_degrees = Vector3(-2.0, 26.0, 0.0)
	var protector := _add_box(torso, "PocketProtector", Vector3(0.134, 0.326, 0.122), Vector3(0.056, 0.032, 0.008), mats["protector"])
	protector.rotation_degrees = Vector3(-2.0, 26.0, 0.0)
	var pen := _add_smooth_loft(torso, "FountainPen", [
		[0.376, 0.132, 0.007, 0.007, 0.124],
		[0.322, 0.132, 0.006, 0.006, 0.124],
	], 10, mats["fountain_pen"], 1.0)
	var pen_cap := _add_box(torso, "FountainPenClip", Vector3(0.130, 0.354, 0.131), Vector3(0.004, 0.032, 0.004), mats["brass"])
	pen.rotation_degrees = Vector3(0, 0, -3)
	pen_cap.rotation_degrees = Vector3(0, 26, -3)

	# Mustard-yellow sponsor lanyard draped smoothly inside the open coat over the graphic tee
	var left_strap := [
		Vector3(0.022, 0.468, -0.078),
		Vector3(0.064, 0.452, -0.010),
		Vector3(0.068, 0.412, 0.084),
		Vector3(0.050, 0.336, 0.132),
		Vector3(0.024, 0.256, 0.140),
		Vector3(0.006, 0.194, 0.138),
	]
	var right_strap := [
		Vector3(-0.022, 0.468, -0.078),
		Vector3(-0.064, 0.452, -0.010),
		Vector3(-0.068, 0.412, 0.084),
		Vector3(-0.050, 0.336, 0.132),
		Vector3(-0.024, 0.256, 0.140),
		Vector3(-0.006, 0.194, 0.138),
	]
	_add_ribbon_path(torso, "LanyardStrapL", left_strap, 0.018, mats["lanyard"])
	_add_ribbon_path(torso, "LanyardStrapR", right_strap, 0.018, mats["lanyard"])
	_add_box(torso, "LanyardClip", Vector3(0.0, 0.186, 0.142), Vector3(0.022, 0.024, 0.010), mats["brass"])

	var badge := _add_textured_card(torso, "SponsorBadge", Vector3(0.002, 0.132, 0.146), Vector3(0.068, 0.092, 0.006), mats["badge_card"], mats["lanyard"])
	badge.rotation_degrees = Vector3(-3.0, 1.5, 4.5)
	_add_ellipsoid(torso, "SponsorBadgeLED", Vector3(-0.018, 0.156, 0.151), Vector3(0.0065, 0.0065, 0.004), 8, 6, mats["accent_glow"])


static func _build_head_face_hair_glasses(head: Node3D, mats: Dictionary) -> void:
	# Continuous sculpted early-40s male head mesh with UV-mapped 512x512 face texture:
	# forehead creases, crow's feet, tired under-eye bags, cheek warmth, integrated
	# natural short salt-and-pepper beard & mustache, and lopsided confident grin!
	var head_mi := MeshInstance3D.new()
	head_mi.name = "HeadMesh"
	head_mi.mesh = _build_sculpted_head_mesh()
	head_mi.material_override = mats["face_skin"]
	head.add_child(head_mi)

	# Curved ears tucked naturally against side of head
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var ear := _add_ellipsoid(head, "Ear" + suf, Vector3(s * 0.100, 0.128, -0.008), Vector3(0.018, 0.036, 0.026), 10, 8, mats["skin_warm"])
		ear.rotation_degrees = Vector3(-6.0, -s * 16.0, s * 10.0)
		var inner := _add_ellipsoid(head, "EarInner" + suf, Vector3(s * 0.106, 0.126, -0.004), Vector3(0.008, 0.020, 0.012), 8, 6, mats["skin_shadow"])
		inner.rotation_degrees = Vector3(-6.0, -s * 16.0, s * 10.0)

	# Slightly larger eccentric nose (natural bridge -> slightly rounded tip -> nostril wings)
	_add_smooth_loft(head, "Nose", [
		[0.150, 0.0, 0.013, 0.013, 0.098],
		[0.126, 0.0, 0.016, 0.020, 0.112],
		[0.104, 0.002, 0.021, 0.024, 0.126], # tiny crook for character!
		[0.094, 0.001, 0.017, 0.018, 0.116],
	], 12, mats["skin_warm"], 0.90)
	for s in [-1.0, 1.0]:
		_add_ellipsoid(head, "Nostril" + ("R" if s < 0 else "L"), Vector3(s * 0.014, 0.098, 0.112), Vector3(0.010, 0.008, 0.010), 8, 6, mats["skin_warm"])

	# Natural restrained eyes (NOT exaggerated cartoon eyes!)
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var ec := Vector3(s * 0.036, 0.142, 0.094)
		_add_ellipsoid(head, "EyeSclera" + suf, ec, Vector3(0.0155, 0.0095, 0.009), 10, 8, mats["sclera"])
		_add_ellipsoid(head, "EyeIris" + suf, ec + Vector3(0.0, -0.0005, 0.0075), Vector3(0.0072, 0.0072, 0.004), 8, 6, mats["iris"])
		_add_ellipsoid(head, "EyePupil" + suf, ec + Vector3(0.0, -0.0005, 0.0105), Vector3(0.0036, 0.0036, 0.003), 6, 4, mats["ink"])
		_add_ellipsoid(head, "EyeGlint" + suf, ec + Vector3(0.0024, 0.0024, 0.012), Vector3(0.0018, 0.0018, 0.0015), 6, 4, mats["glint"])
		# Subtle upper eyelid fold for sleep-deprived charm
		var lid := _add_ellipsoid(head, "UpperLid" + suf, ec + Vector3(0.0, 0.0055, 0.0035), Vector3(0.018, 0.0068, 0.010), 10, 6, mats["skin_shadow"])
		lid.rotation_degrees = Vector3(6.0, -s * 14.0, -s * 4.0)

	# Expressive slightly bushy salt-and-pepper eyebrows
	var brow_l := _add_ellipsoid(head, "BrowL", Vector3(0.038, 0.170, 0.100), Vector3(0.025, 0.0056, 0.007), 8, 6, mats["hair"])
	brow_l.rotation_degrees = Vector3(0.0, 18.0, 10.0)
	var brow_r := _add_ellipsoid(head, "BrowR", Vector3(-0.038, 0.165, 0.100), Vector3(0.025, 0.0056, 0.007), 8, 6, mats["hair"])
	brow_r.rotation_degrees = Vector3(0.0, -18.0, 4.0)

	# Round tortoiseshell glasses resting on nose bridge, very faintly askew (~1.6 deg)
	var glasses := Node3D.new()
	glasses.name = "Glasses"
	glasses.rotation_degrees = Vector3(0.0, 0.0, 1.6)
	head.add_child(glasses)
	var gz := 0.118
	var gy := 0.141
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var gx: float = float(s) * 0.037
		_add_torus_tube(glasses, "GlassRim" + suf, Vector3(gx, gy, gz), 0.026, 0.0038, 22, 8, mats["tortoise"], Vector3(90.0, 0.0, 0.0))
		var lens := _add_ellipsoid(glasses, "GlassLens" + suf, Vector3(gx, gy, gz), Vector3(0.024, 0.024, 0.0025), 14, 6, mats["glass_lens"])
		lens.rotation_degrees = Vector3(0.0, -s * 4.0, 0.0)
		_add_ribbon_path(glasses, "GlassTemple" + suf, [
			Vector3(gx + float(s) * 0.026, gy + 0.004, gz - 0.002),
			Vector3(float(s) * 0.090, gy + 0.006, 0.072),
			Vector3(float(s) * 0.102, gy + 0.002, -0.004),
			Vector3(float(s) * 0.098, gy - 0.014, -0.032),
		], 0.0055, mats["glasses_metal"])
	_add_ribbon_path(glasses, "GlassBridge", [
		Vector3(-0.012, gy + 0.005, gz),
		Vector3(0.0, gy + 0.011, gz + 0.004),
		Vector3(0.012, gy + 0.005, gz),
	], 0.005, mats["tortoise"])

	# --- Solid cohesive messy medium-length brown hair (NO floating thin ribbons!) ---
	# Main hair volume wrapping back & sides from +58 deg around back (180 deg) to +302 deg
	_add_open_shell_loft(head, "HairMassBack", [
		[0.258, 0.0, 0.068, 0.078, -0.012],
		[0.232, 0.0, 0.108, 0.122, -0.014],
		[0.186, 0.0, 0.116, 0.128, -0.020],
		[0.128, 0.0, 0.114, 0.120, -0.030],
		[0.068, 0.0, 0.102, 0.100, -0.042],
		[0.018, 0.0, 0.084, 0.078, -0.048],
	], 22, deg_to_rad(56.0), deg_to_rad(304.0), mats["hair"], 0.88, 0.014)

	# Solid crown cap covering top of skull (receding hairline starts slightly back from brow)
	var crown := _add_ellipsoid(head, "HairCrownCap", Vector3(0.0, 0.214, -0.018), Vector3(0.104, 0.056, 0.108), 16, 10, mats["hair"])
	crown.rotation_degrees = Vector3(-12.0, 0.0, 0.0)

	# Solid sculpted tousled hair tufts seated directly INTO the crown & temples (zero air gaps!)
	var tufts := [
		["TuftTopL", Vector3(0.032, 0.252, -0.002), Vector3(0.052, 0.030, 0.058), Vector3(-16, 14, -18), "hair"],
		["TuftTopR", Vector3(-0.036, 0.254, -0.010), Vector3(0.048, 0.032, 0.056), Vector3(-14, -16, 22), "hair"],
		["TuftFront", Vector3(0.012, 0.244, 0.040), Vector3(0.060, 0.026, 0.042), Vector3(-22, 12, -10), "hair"],
		["TempleGreyL", Vector3(0.096, 0.174, 0.006), Vector3(0.022, 0.054, 0.046), Vector3(6, 10, -8), "hair_grey"],
		["TempleGreyR", Vector3(-0.096, 0.174, 0.006), Vector3(0.022, 0.054, 0.046), Vector3(6, -10, 8), "hair_grey"],
		["SideCurlL", Vector3(0.102, 0.132, -0.034), Vector3(0.028, 0.056, 0.048), Vector3(12, 16, -16), "hair"],
		["SideCurlR", Vector3(-0.102, 0.132, -0.034), Vector3(0.028, 0.056, 0.048), Vector3(12, -16, 16), "hair"],
		["NapeVolume", Vector3(0.0, 0.068, -0.094), Vector3(0.088, 0.052, 0.038), Vector3(14, 0, 0), "hair"],
	]
	for tf in tufts:
		var t_mi := _add_ellipsoid(head, tf[0], tf[1], tf[2], 12, 8, mats[tf[4]])
		t_mi.rotation_degrees = tf[3]


static func _build_arms_tattoos_and_hands(arm_n: Node3D, fore_n: Node3D, s: float, suf: String, mats: Dictionary, is_holding_clicker: bool) -> void:
	# Upper rolled whitecoat sleeve (natural shoulder cap -> bicep taper)
	_add_smooth_loft(arm_n, "UpperCoatSleeve" + suf, [
		[0.042, 0.0, 0.062, 0.068, 0.0],
		[-0.022, s * 0.016, 0.068, 0.070, 0.0],
		[-0.140, s * 0.040, 0.062, 0.064, 0.004],
		[-0.258, s * 0.054, 0.056, 0.058, 0.010],
	], 16, mats["whitecoat_plaid"], 0.86)

	# Thick rolled-up flannel whitecoat cuff just below elbow
	_add_smooth_loft(fore_n, "RolledCoatCuff" + suf, [
		[0.026, 0.0, 0.058, 0.060, 0.0],
		[-0.034, s * 0.004, 0.064, 0.066, 0.006],
		[-0.062, s * 0.005, 0.058, 0.060, 0.010],
	], 16, mats["whitecoat_plaid"], 0.84)

	# Exposed forearm with subtle original slate-ink tattoos (L: sun/gear; R: arched bridge)
	var fore_mat: Material = mats["forearm_tattoo_l"] if suf == "L" else mats["forearm_tattoo_r"]
	_add_smooth_loft(fore_n, "ForearmSkin" + suf, [
		[-0.052, s * 0.005, 0.044, 0.046, 0.010],
		[-0.120, s * 0.009, 0.043, 0.045, 0.022],
		[-0.194, s * 0.012, 0.034, 0.035, 0.036],
		[-0.240, s * 0.014, 0.028, 0.026, 0.046],
	], 16, fore_mat, 0.90)

	# Articulated stylized 5-finger hand
	var hand_base := Vector3(s * 0.014, -0.248, 0.048)
	var palm := _add_ellipsoid(fore_n, "Palm" + suf, hand_base + Vector3(0.0, -0.030, 0.004), Vector3(0.030, 0.040, 0.015), 12, 8, mats["skin"])
	palm.rotation_degrees = Vector3(12.0, -s * 8.0, 0.0)

	var finger_x := [-0.021, -0.007, 0.007, 0.020]
	var finger_len := [0.052, 0.060, 0.055, 0.042]
	var finger_rad := [0.0076, 0.0080, 0.0076, 0.0066]
	for i in 4:
		var fx: float = finger_x[i] * s
		var fl: float = finger_len[i]
		var fr: float = finger_rad[i]
		var base_p := hand_base + Vector3(fx, -0.064, 0.012)
		var f_pts: Array = []
		if is_holding_clicker:
			f_pts = [
				base_p,
				base_p + Vector3(0.0, -fl * 0.45, 0.014),
				base_p + Vector3(0.0, -fl * 0.72, 0.036),
				base_p + Vector3(0.0, -fl * 0.62, 0.050),
			]
		else:
			var spread := float(i - 1.5) * 0.004 * s
			f_pts = [
				base_p,
				base_p + Vector3(spread, -fl * 0.50, 0.006 + float(i) * 0.002),
				base_p + Vector3(spread * 1.4, -fl * 0.96, 0.018 + float(i) * 0.004),
			]
		_add_tube_chain(fore_n, "Finger%s_%d" % [suf, i], f_pts, fr, fr * 0.72, 8, mats["skin"])

	var t_base := hand_base + Vector3(-s * 0.026, -0.024, 0.010)
	var t_pts: Array = []
	if is_holding_clicker:
		t_pts = [
			t_base,
			t_base + Vector3(-s * 0.010, -0.020, 0.020),
			t_base + Vector3(s * 0.006, -0.030, 0.036),
		]
	else:
		t_pts = [
			t_base,
			t_base + Vector3(-s * 0.016, -0.024, 0.014),
			t_base + Vector3(-s * 0.020, -0.044, 0.024),
		]
	_add_tube_chain(fore_n, "Thumb" + suf, t_pts, 0.0095, 0.0070, 8, mats["skin"])


static func _build_clicker_prop(clicker: Node3D, mats: Dictionary) -> void:
	_add_box(clicker, "ClickerBody", Vector3(0.0, 0.0, 0.0), Vector3(0.048, 0.086, 0.022), mats["clicker_body"])
	_add_box(clicker, "ClickerSolar", Vector3(0.0, 0.018, 0.012), Vector3(0.038, 0.030, 0.004), mats["clicker_solar"])
	_add_ellipsoid(clicker, "ClickerButton", Vector3(0.0, -0.018, 0.013), Vector3(0.011, 0.011, 0.005), 8, 6, mats["lanyard"])
	_add_ellipsoid(clicker, "ClickerLED", Vector3(0.012, 0.046, 0.0), Vector3(0.0055, 0.008, 0.0055), 8, 6, mats["accent_glow"])


static func _build_legs_and_boots(t_n: Node3D, k_n: Node3D, f_n: Node3D, s: float, suf: String, mats: Dictionary) -> void:
	_add_smooth_loft(t_n, "ThighDenim" + suf, [
		[0.046, 0.0, 0.086, 0.094, 0.0],
		[-0.140, s * 0.007, 0.076, 0.082, 0.002],
		[-0.315, s * 0.012, 0.064, 0.068, 0.006],
		[-0.382, s * 0.013, 0.058, 0.062, 0.008],
	], 18, mats["denim"], 0.88)

	_add_smooth_loft(k_n, "ShinDenim" + suf, [
		[0.028, 0.0, 0.060, 0.064, 0.0],
		[-0.140, s * 0.004, 0.063, 0.068, -0.006],
		[-0.275, s * 0.006, 0.054, 0.056, -0.002],
		[-0.305, s * 0.006, 0.056, 0.058, 0.000],
	], 18, mats["denim"], 0.88)

	_add_smooth_loft(k_n, "DenimCuff" + suf, [
		[-0.282, s * 0.006, 0.062, 0.064, 0.001],
		[-0.332, s * 0.006, 0.064, 0.066, 0.001],
		[-0.340, s * 0.006, 0.054, 0.056, 0.001],
	], 18, mats["denim_cuff"], 0.85)

	_add_smooth_loft(k_n, "Sock" + suf, [
		[-0.336, s * 0.006, 0.046, 0.048, 0.000],
		[-0.378, s * 0.006, 0.044, 0.046, 0.000],
	], 14, mats["sock"], 0.92)

	# Worn brown laced leather work boots (sole bottom flush at y_rel = -0.110 m -> world y = 0.0000 m)
	_add_smooth_loft(f_n, "BootShaft" + suf, [
		[0.056, 0.0, 0.048, 0.054, -0.002],
		[0.008, 0.0, 0.050, 0.060, 0.006],
		[-0.040, 0.0, 0.054, 0.088, 0.032],
		[-0.078, 0.0, 0.059, 0.124, 0.058],
	], 18, mats["boot"], 0.82)

	_add_ellipsoid(f_n, "BootToe" + suf, Vector3(0.0, -0.058, 0.132), Vector3(0.056, 0.034, 0.066), 14, 10, mats["boot_scuff"])
	_add_box(f_n, "BootSoleFront" + suf, Vector3(0.0, -0.098, 0.058), Vector3(0.114, 0.024, 0.256), mats["sole"])
	_add_box(f_n, "BootHeel" + suf, Vector3(0.0, -0.098, -0.028), Vector3(0.106, 0.024, 0.082), mats["sole"])
	_add_box(f_n, "BootWelt" + suf, Vector3(0.0, -0.084, 0.058), Vector3(0.118, 0.008, 0.258), mats["boot_scuff"])

	for ly in [-0.042, -0.018, 0.006, 0.030]:
		var lz: float = 0.098 - (float(ly) + 0.042) * 0.62
		_add_box(f_n, "LaceA_%s_%d" % [suf, int((float(ly) + 1.0) * 100)], Vector3(0.0, ly, lz), Vector3(0.052, 0.006, 0.008), mats["lace"]).rotation_degrees = Vector3(0, 0, 14)
		_add_box(f_n, "LaceB_%s_%d" % [suf, int((float(ly) + 1.0) * 100)], Vector3(0.0, ly, lz), Vector3(0.052, 0.006, 0.008), mats["lace"]).rotation_degrees = Vector3(0, 0, -14)


# ==============================================================================
# Procedural Textures (Pure Godot Image -> ImageTexture, zero external deps!)
# ==============================================================================

static func _make_materials() -> Dictionary:
	var out := {}
	for key in PALETTE:
		var m := StandardMaterial3D.new()
		m.resource_name = "v3_" + key
		m.albedo_color = PALETTE[key]
		m.roughness = 0.80
		m.metallic = 0.0
		if key in ["brass", "glasses_metal"]:
			m.metallic = 0.58
			m.roughness = 0.38
		elif key == "tortoise":
			m.roughness = 0.32
			m.metallic = 0.12
		elif key == "boot":
			m.roughness = 0.60
		elif key == "boot_scuff":
			m.roughness = 0.70
		elif key == "sole":
			m.roughness = 0.90
		elif key == "accent_glow":
			m.emission_enabled = true
			m.emission = PALETTE[key]
			m.emission_energy_multiplier = 1.4
		out[key] = m

	var glint := StandardMaterial3D.new()
	glint.albedo_color = Color(0.98, 0.99, 1.0)
	glint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	out["glint"] = glint

	var glass_lens := StandardMaterial3D.new()
	glass_lens.albedo_color = Color(0.82, 0.92, 0.95, 0.18)
	glass_lens.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_lens.roughness = 0.08
	glass_lens.metallic = 0.14
	glass_lens.cull_mode = BaseMaterial3D.CULL_DISABLED
	out["glass_lens"] = glass_lens

	var whitecoat_shadow := StandardMaterial3D.new()
	whitecoat_shadow.albedo_color = Color(0.68, 0.66, 0.62)
	whitecoat_shadow.roughness = 0.94
	out["whitecoat_shadow"] = whitecoat_shadow

	out["face_skin"] = _tex_mat("face_skin", _gen_face_skin_tex(), 0.70, 0.0, false)
	out["hair"] = _tex_mat("hair", _gen_hair_tex(), 0.66, 0.0, true)
	out["whitecoat_plaid"] = _tex_mat("whitecoat_plaid", _gen_white_flannel_plaid_tex(), 0.94, 0.0, true)
	out["tee_graphic"] = _tex_mat("tee_graphic", _gen_graphic_tee_tex(), 0.90, 0.0, false)
	out["denim"] = _tex_mat("denim", _gen_denim_tex(), 0.92, 0.0, false)
	out["lanyard"] = _tex_mat("lanyard", _gen_lanyard_tex(), 0.80, 0.0, true)
	out["badge_card"] = _tex_mat("badge_card", _gen_badge_tex(), 0.45, 0.0, false)
	out["forearm_tattoo_l"] = _tex_mat("forearm_tat_l", _gen_tattoo_skin_tex(true), 0.72, 0.0, false)
	out["forearm_tattoo_r"] = _tex_mat("forearm_tat_r", _gen_tattoo_skin_tex(false), 0.72, 0.0, false)

	return out


static func _tex_mat(label: String, tex: ImageTexture, rough: float, metal: float, double_sided: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "v3_" + label
	m.albedo_texture = tex
	m.roughness = rough
	m.metallic = metal
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _hash(x: int, y: int) -> float:
	var n := (x * 374761393 + y * 668265263) ^ 0x5bd1e995
	n = (n ^ (n >> 13)) * 1274126177
	return float((n ^ (n >> 16)) & 0xffff) / 65535.0


static func _gen_face_skin_tex() -> ImageTexture:
	# 512x512 cohesive mid-40s face texture with forehead creases, under-eye fatigue bags,
	# crow's feet, warm cheek flush, INTEGRATED short salt-and-pepper scruffy beard,
	# mustache, and lopsided confident grin — zero floating beard geometry!
	var w := 512
	var h := 512
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base := PALETTE["skin"]
	var beard_dark := Color(0.24, 0.18, 0.14)
	var beard_grey := Color(0.54, 0.52, 0.49)
	for y in h:
		var v := float(y) / float(h - 1) # 0 = top of crown, 1 = chin bottom
		for x in w:
			var u := float(x) / float(w - 1) # 0.5 = front center (+Z)
			var c := base
			var n := (_hash(x, y) - 0.5) * 0.024
			var front := exp(-pow((u - 0.5) / 0.18, 2.0))

			# Warm cheek/nose flush
			var cheek := exp(-pow((v - 0.54) / 0.11, 2.0)) * (exp(-pow((u - 0.41) / 0.065, 2.0)) + exp(-pow((u - 0.59) / 0.065, 2.0)))
			c = c.lerp(Color(0.84, 0.54, 0.46), clampf(cheek * 0.28, 0.0, 0.30))

			# Deeper mid-40s forehead creases
			var fh_zone := front * exp(-pow((v - 0.27) / 0.055, 2.0))
			var crease := pow(0.5 + 0.5 * sin((v - 0.22) * 190.0), 4.0)
			c = c.darkened(fh_zone * crease * 0.14)

			# Sleep-deprived under-eye bags
			var bag_y := exp(-pow((v - 0.485) / 0.032, 2.0))
			var bag_l := exp(-pow((u - 0.558) / 0.038, 2.0)) * bag_y
			var bag_r := exp(-pow((u - 0.442) / 0.038, 2.0)) * bag_y
			c = c.lerp(Color(0.46, 0.32, 0.33), clampf((bag_l + bag_r) * 0.56, 0.0, 0.56))

			# Natural short scruffy salt-and-pepper beard wrapping BOTH sides of jaw symmetrically
			var jaw_dist := absf(u - 0.50)
			var jaw_line_v := 0.625 + pow(clampf(jaw_dist / 0.26, 0.0, 1.0), 2.0) * 0.06
			var beard_mask := 0.0
			if v > jaw_line_v and jaw_dist < 0.28:
				var soft_top := clampf((v - jaw_line_v) / 0.075, 0.0, 1.0)
				var soft_side := clampf((0.28 - jaw_dist) / 0.07, 0.0, 1.0)
				beard_mask = soft_top * soft_side
			# Upper lip mustache curving across center above grin
			var st_v := absf(v - 0.652)
			if st_v < 0.030 and jaw_dist < 0.088:
				beard_mask = maxf(beard_mask, (1.0 - st_v / 0.030) * (1.0 - jaw_dist / 0.088) * 1.15)

			if beard_mask > 0.02:
				var h1 := _hash(x, y)
				var h2 := _hash(x / 2, y / 2)
				var salt := 0.28 if (h1 > 0.72 and v > 0.70) else 0.08
				var b_col := beard_dark.lerp(beard_grey, clampf(h2 * 0.35 + salt, 0.0, 0.72))
				var stipple := 0.52 + 0.48 * h1
				c = c.lerp(b_col, clampf(beard_mask * stipple * 0.88, 0.0, 0.88))

			# Subtle lopsided confident smile painted cohesively across lower face (higher on left u>0.5)
			var sm_dx := u - 0.502
			var sm_curve := 0.726 - sm_dx * 0.22 - sm_dx * sm_dx * 3.8
			if absf(sm_dx) < 0.062:
				var sm_dist := absf(v - sm_curve)
				if sm_dist < 0.011:
					c = c.lerp(Color(0.56, 0.34, 0.32), (1.0 - sm_dist / 0.011) * 0.78)
				if sm_dist < 0.0045:
					c = Color(0.24, 0.14, 0.13)

			img.set_pixel(x, y, Color(clampf(c.r + n, 0, 1), clampf(c.g + n, 0, 1), clampf(c.b + n, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_hair_tex() -> ImageTexture:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var c0 := PALETTE["hair"]
	var c1 := Color(0.42, 0.32, 0.24)
	var cg := PALETTE["hair_grey"]
	for y in h:
		for x in w:
			var strand := 0.5 + 0.5 * sin(float(x) * 0.9 + _hash(x / 3, 19) * 5.0)
			var fine := (_hash(x, y) - 0.5) * 0.05
			var c := c0.lerp(c1, strand * 0.52)
			# Subtle salt-and-pepper flecks mixed into brown hair
			if _hash(x / 2, y / 3) > 0.84:
				c = c.lerp(cg, 0.55)
			img.set_pixel(x, y, Color(clampf(c.r + fine, 0, 1), clampf(c.g + fine, 0, 1), clampf(c.b + fine, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_white_flannel_plaid_tex() -> ImageTexture:
	# Subtle tone-on-tone WHITE-ON-WHITE flannel plaid (matching approved concept sheet!)
	# Uses only crisp ivory, warm cream, soft chalk-white, and very pale dove-gray checks
	var s := 256
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var c_ivory := Color(0.95, 0.94, 0.90)
	var c_cream := Color(0.88, 0.86, 0.80)
	var c_dove := Color(0.81, 0.80, 0.77)
	var c_line := Color(0.75, 0.74, 0.70)
	for y in s:
		var ym := y % 64
		var y_band := 0 if ym < 24 else (1 if ym < 46 else 2)
		var y_pin := (ym == 12 or ym == 54)
		for x in s:
			var xm := x % 64
			var x_band := 0 if xm < 24 else (1 if xm < 46 else 2)
			var x_pin := (xm == 12 or xm == 54)
			var c := c_ivory
			if x_band == 1 and y_band == 1:
				c = c_dove
			elif x_band == 1 or y_band == 1:
				c = c_cream
			if x_pin or y_pin:
				c = c.lerp(c_line, 0.55)
			var twill := 0.015 * (1.0 if ((x + y) % 4) < 2 else -1.0)
			var fuzz := (_hash(x, y) - 0.5) * 0.022
			img.set_pixel(x, y, Color(clampf(c.r + twill + fuzz, 0, 1), clampf(c.g + twill + fuzz, 0, 1), clampf(c.b + twill + fuzz, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_graphic_tee_tex() -> ImageTexture:
	var w := 256
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bg := PALETTE["tee_base"]
	var cream := Color(0.86, 0.80, 0.66)
	var mustard := Color(0.84, 0.62, 0.18)
	var slate := Color(0.32, 0.34, 0.32)
	for y in h:
		var v := float(y) / float(h - 1)
		for x in w:
			var u := float(x) / float(w - 1)
			var n := (_hash(x, y) - 0.5) * 0.03
			var c := bg
			var dx := (u - 0.50) * 2.8
			var dy := (v - 0.38) * 2.2
			var dist := sqrt(dx * dx + dy * dy)
			if dist < 0.25 and dist > 0.21:
				c = cream
			elif dist <= 0.21:
				if dy < 0.03:
					var ang := atan2(dy, dx)
					c = mustard if sin(ang * 9.0) > 0.05 else slate
				else:
					c = bg
					var arch := absf(dy - (0.14 - 0.10 * absf(sin(dx * 16.0))))
					if arch < 0.022 or absf(dy - 0.04) < 0.018:
						c = cream
				if _hash(x, y) > 0.78:
					c = c.lerp(bg, 0.50)
			img.set_pixel(x, y, Color(clampf(c.r + n, 0, 1), clampf(c.g + n, 0, 1), clampf(c.b + n, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_denim_tex() -> ImageTexture:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base := PALETTE["denim"]
	for y in h:
		for x in w:
			var twill := 0.018 * sin(float(x + y) * 1.4)
			var grain := (_hash(x, y / 2) - 0.5) * 0.035
			var fade := 0.035 * exp(-pow((float(y) / float(h) - 0.45) / 0.25, 2.0))
			var c := base + Color(fade, fade, fade * 1.15)
			img.set_pixel(x, y, Color(clampf(c.r + twill + grain, 0, 1), clampf(c.g + twill + grain, 0, 1), clampf(c.b + twill + grain, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_lanyard_tex() -> ImageTexture:
	var w := 64
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var m := PALETTE["lanyard_mustard"]
	var e := PALETTE["lanyard_edge"]
	for y in h:
		for x in w:
			var c := e if (x < 6 or x >= w - 6) else m
			if (y % 16) < 3 and x > 14 and x < w - 14:
				c = c.darkened(0.24)
			var weave := (_hash(x, y) - 0.5) * 0.03
			img.set_pixel(x, y, Color(clampf(c.r + weave, 0, 1), clampf(c.g + weave, 0, 1), clampf(c.b + weave, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_badge_tex() -> ImageTexture:
	var w := 128
	var h := 160
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var paper := Color(0.95, 0.94, 0.89)
	var mustard := PALETTE["lanyard_mustard"]
	var ink := Color(0.14, 0.16, 0.18)
	for y in h:
		for x in w:
			var c := paper
			if y < 34:
				c = mustard
			elif y >= 132:
				c = ink
			elif x >= 18 and x <= 58 and y >= 48 and y <= 98:
				c = Color(0.72, 0.76, 0.74)
				if absf(x - 38) < 12 and y >= 58 and y <= 76:
					c = Color(0.32, 0.28, 0.26)
			elif x >= 68 and x <= 112 and ((y >= 54 and y <= 60) or (y >= 70 and y <= 75) or (y >= 84 and y <= 89)):
				c = ink
			elif y >= 108 and y <= 122 and x >= 18 and x <= 110:
				c = ink if ((x * 7) % 5 < 2) else paper
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _gen_tattoo_skin_tex(is_left: bool) -> ImageTexture:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base := PALETTE["skin"]
	var ink := Color(0.24, 0.30, 0.32)
	for y in h:
		var v := float(y) / float(h - 1)
		for x in w:
			var u := float(x) / float(w - 1)
			var c := base
			var n := (_hash(x, y) - 0.5) * 0.025
			var tat := 0.0
			if is_left:
				# Minimalist sun + gear motif on outer left forearm
				var dx := (u - 0.50) * 3.0
				var dy := (v - 0.44) * 3.0
				var r := sqrt(dx * dx + dy * dy)
				if absf(r - 0.28) < 0.045:
					tat = 0.56
				if r > 0.28 and r < 0.50 and absf(sin(atan2(dy, dx) * 8.0)) > 0.86:
					tat = 0.48
			else:
				# Minimalist Richmond arched bridge line tattoo on right forearm
				var dx := (u - 0.50) * 3.0
				var dy := (v - 0.48) * 3.0
				if absf(dy) < 0.032 and absf(dx) < 0.54:
					tat = 0.56
				if dy > 0.0 and dy < 0.26 and absf(dy - 0.14 * absf(sin(dx * 8.0))) < 0.035:
					tat = 0.50
			if tat > 0.0:
				c = c.lerp(ink, tat * 0.54)
			img.set_pixel(x, y, Color(clampf(c.r + n, 0, 1), clampf(c.g + n, 0, 1), clampf(c.b + n, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


# ==============================================================================
# Smooth Sculpted Mesh Helpers (Proper UVs + Verified Outward Normals!)
# ==============================================================================

static func _build_sculpted_head_mesh() -> ArrayMesh:
	var profiles := [
		[0.248, 0.038, 0.044, -0.010, 0.0],
		[0.226, 0.076, 0.088, -0.008, 0.0],
		[0.194, 0.096, 0.108, -0.006, 0.0],
		[0.164, 0.098, 0.110, -0.002, 0.02], # Brow
		[0.138, 0.096, 0.106,  0.000, 0.02], # Eye sockets
		[0.110, 0.094, 0.102,  0.002, 0.04], # Cheekbones
		[0.078, 0.086, 0.096,  0.008, 0.08], # Upper jaw
		[0.044, 0.076, 0.090,  0.016, 0.12], # Full natural jaw
		[0.016, 0.056, 0.076,  0.024, 0.18], # Chin
		[-0.006, 0.032, 0.044, 0.026, 0.20], # Chin base
	]
	var rows := profiles.size()
	var cols := 24
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	for r in rows:
		var p = profiles[r]
		var y: float = p[0]
		var rx: float = p[1]
		var rz: float = p[2]
		var cz: float = p[3]
		var pinch: float = p[4]
		var v := float(r) / float(rows - 1)
		for i in cols + 1:
			var u := float(i) / float(cols)
			var ang := -PI + u * TAU # u=0.5 -> ang=0 -> +Z front
			var sx := sin(ang)
			var sz := cos(ang)
			var px := sx * rx
			var pz := cz + sz * rz
			if sz > 0.2:
				if r == 3:
					pz += sz * 0.005
				elif r == 4:
					pz -= exp(-pow((absf(sx) - 0.36) / 0.18, 2.0)) * 0.006
				elif r == 5:
					px += signf(sx) * exp(-pow((absf(sx) - 0.62) / 0.22, 2.0)) * 0.005
				if pinch > 0.0:
					px *= (1.0 - pinch * sz * 0.24)
			verts.append(Vector3(px, y, pz))
			uvs.append(Vector2(u, v))

	var stride := cols + 1
	for r in rows - 1:
		for i in cols:
			var a := r * stride + i
			var b := (r + 1) * stride + i
			var c := (r + 1) * stride + i + 1
			var d := r * stride + i + 1
			st.set_uv(uvs[a]); st.add_vertex(verts[a])
			st.set_uv(uvs[d]); st.add_vertex(verts[d])
			st.set_uv(uvs[b]); st.add_vertex(verts[b])
			st.set_uv(uvs[d]); st.add_vertex(verts[d])
			st.set_uv(uvs[c]); st.add_vertex(verts[c])
			st.set_uv(uvs[b]); st.add_vertex(verts[b])

	st.index()
	st.generate_normals()
	return st.commit()


static func _add_smooth_loft(parent: Node3D, node_name: String, sections: Array, sides: int, mat: Material, power: float = 0.85) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := sections.size()
	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []

	for r in rows:
		var sec = sections[r]
		var y: float = sec[0]
		var cx: float = sec[1]
		var rx: float = sec[2]
		var rz: float = sec[3]
		var cz: float = sec[4]
		var v := float(r) / float(max(rows - 1, 1))
		for i in sides + 1:
			var u := float(i) / float(sides)
			var a := -PI + u * TAU
			var sa := sin(a)
			var ca := cos(a)
			var px := cx + signf(sa) * pow(absf(sa), power) * rx
			var pz := cz + signf(ca) * pow(absf(ca), power) * rz
			verts.append(Vector3(px, y, pz))
			uvs.append(Vector2(u, v))

	var stride := sides + 1
	for r in rows - 1:
		for i in sides:
			var a := r * stride + i
			var b := (r + 1) * stride + i
			var c := (r + 1) * stride + i + 1
			var d := r * stride + i + 1
			st.set_uv(uvs[a]); st.add_vertex(verts[a])
			st.set_uv(uvs[d]); st.add_vertex(verts[d])
			st.set_uv(uvs[b]); st.add_vertex(verts[b])
			st.set_uv(uvs[d]); st.add_vertex(verts[d])
			st.set_uv(uvs[c]); st.add_vertex(verts[c])
			st.set_uv(uvs[b]); st.add_vertex(verts[b])

	var top_sec = sections[0]
	var top_c := Vector3(top_sec[1], top_sec[0], top_sec[4])
	for i in sides:
		st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(top_c)
		st.set_uv(uvs[i]); st.add_vertex(verts[i])
		st.set_uv(uvs[i + 1]); st.add_vertex(verts[i + 1])

	var bot_sec = sections[rows - 1]
	var bot_c := Vector3(bot_sec[1], bot_sec[0], bot_sec[4])
	var base_b := (rows - 1) * stride
	for i in sides:
		st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(bot_c)
		st.set_uv(uvs[base_b + i + 1]); st.add_vertex(verts[base_b + i + 1])
		st.set_uv(uvs[base_b + i]); st.add_vertex(verts[base_b + i])

	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_open_shell_loft(parent: Node3D, node_name: String, sections: Array, cols: int, start_rad: float, end_rad: float, mat: Material, power: float = 0.85, thickness: float = 0.0) -> MeshInstance3D:
	# Angle convention: 0 = FRONT (+Z), +PI/2 = LEFT (+X), PI = BACK (-Z), 3*PI/2 = RIGHT (-X)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := sections.size()
	var verts_o: Array[Vector3] = []
	var uvs: Array[Vector2] = []

	for r in rows:
		var sec = sections[r]
		var y: float = sec[0]
		var cx: float = sec[1]
		var rx: float = sec[2]
		var rz: float = sec[3]
		var cz: float = sec[4]
		var v := float(r) / float(max(rows - 1, 1))
		for i in cols + 1:
			var u := float(i) / float(cols)
			var a := lerpf(start_rad, end_rad, u)
			var sa := sin(a)
			var ca := cos(a)
			var px := cx + signf(sa) * pow(absf(sa), power) * rx
			var pz := cz + signf(ca) * pow(absf(ca), power) * rz
			verts_o.append(Vector3(px, y, pz))
			uvs.append(Vector2(u, v))

	var stride := cols + 1
	for r in rows - 1:
		for i in cols:
			var a := r * stride + i
			var b := (r + 1) * stride + i
			var c := (r + 1) * stride + i + 1
			var d := r * stride + i + 1
			st.set_uv(uvs[a]); st.add_vertex(verts_o[a])
			st.set_uv(uvs[d]); st.add_vertex(verts_o[d])
			st.set_uv(uvs[b]); st.add_vertex(verts_o[b])
			st.set_uv(uvs[d]); st.add_vertex(verts_o[d])
			st.set_uv(uvs[c]); st.add_vertex(verts_o[c])
			st.set_uv(uvs[b]); st.add_vertex(verts_o[b])

	if thickness > 0.001:
		var verts_i: Array[Vector3] = []
		for r in rows:
			var sec = sections[r]
			var y: float = sec[0]
			var cx: float = sec[1]
			var rx: float = maxf(sec[2] - thickness, 0.01)
			var rz: float = maxf(sec[3] - thickness, 0.01)
			var cz: float = sec[4]
			for i in cols + 1:
				var u := float(i) / float(cols)
				var a := lerpf(start_rad, end_rad, u)
				var sa := sin(a)
				var ca := cos(a)
				var px := cx + signf(sa) * pow(absf(sa), power) * rx
				var pz := cz + signf(ca) * pow(absf(ca), power) * rz
				verts_i.append(Vector3(px, y, pz))
		for r in rows - 1:
			var o0 := r * stride
			var o1 := (r + 1) * stride
			st.set_uv(uvs[o0]); st.add_vertex(verts_o[o0])
			st.set_uv(uvs[o1]); st.add_vertex(verts_o[o1])
			st.set_uv(uvs[o0]); st.add_vertex(verts_i[o0])
			st.set_uv(uvs[o0]); st.add_vertex(verts_i[o0])
			st.set_uv(uvs[o1]); st.add_vertex(verts_o[o1])
			st.set_uv(uvs[o1]); st.add_vertex(verts_i[o1])

			var oe0 := r * stride + cols
			var oe1 := (r + 1) * stride + cols
			st.set_uv(uvs[oe0]); st.add_vertex(verts_o[oe0])
			st.set_uv(uvs[oe0]); st.add_vertex(verts_i[oe0])
			st.set_uv(uvs[oe1]); st.add_vertex(verts_o[oe1])
			st.set_uv(uvs[oe0]); st.add_vertex(verts_i[oe0])
			st.set_uv(uvs[oe1]); st.add_vertex(verts_i[oe1])
			st.set_uv(uvs[oe1]); st.add_vertex(verts_o[oe1])

	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_ellipsoid(parent: Node3D, node_name: String, pos: Vector3, radii: Vector3, segs: int, rings: int, mat: Material) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = segs
	sm.rings = rings
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = sm
	mi.position = pos
	mi.scale = radii
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_box(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_textured_card(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, front_mat: Material, edge_mat: Material) -> MeshInstance3D:
	var frame := _add_box(parent, node_name, pos, size, edge_mat)
	var quad := QuadMesh.new()
	quad.size = Vector2(size.x * 0.96, size.y * 0.96)
	var face := MeshInstance3D.new()
	face.name = node_name + "_Face"
	face.mesh = quad
	face.position = Vector3(0.0, 0.0, size.z * 0.5 + 0.0008)
	face.material_override = front_mat
	frame.add_child(face)
	return frame


static func _add_torus_tube(parent: Node3D, node_name: String, pos: Vector3, major_r: float, minor_r: float, major_segs: int, minor_segs: int, mat: Material, rot_deg: Vector3, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts: Array[Vector3] = []
	for i in major_segs + 1:
		var a := TAU * float(i) / float(major_segs)
		var ca := cos(a)
		var sa := sin(a)
		for j in minor_segs + 1:
			var b := TAU * float(j) / float(minor_segs)
			var r := major_r + minor_r * cos(b)
			verts.append(Vector3(r * ca, minor_r * sin(b), r * sa))
	var stride := minor_segs + 1
	for i in major_segs:
		for j in minor_segs:
			var p0 := i * stride + j
			var p1 := (i + 1) * stride + j
			var p2 := (i + 1) * stride + j + 1
			var p3 := i * stride + j + 1
			st.add_vertex(verts[p0]); st.add_vertex(verts[p1]); st.add_vertex(verts[p3])
			st.add_vertex(verts[p1]); st.add_vertex(verts[p2]); st.add_vertex(verts[p3])
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_ribbon_path(parent: Node3D, node_name: String, pts: Array, width: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := pts.size()
	var left_v: Array[Vector3] = []
	var right_v: Array[Vector3] = []
	for i in count:
		var p: Vector3 = pts[i]
		var tang: Vector3
		if i == 0:
			tang = (pts[1] - p).normalized()
		elif i == count - 1:
			tang = (p - pts[i - 1]).normalized()
		else:
			tang = (pts[i + 1] - pts[i - 1]).normalized()
		var side := tang.cross(Vector3(0, 0, 1))
		if side.length() < 0.2:
			side = tang.cross(Vector3(1, 0, 0))
		side = side.normalized() * (width * 0.5)
		left_v.append(p - side)
		right_v.append(p + side)
	for i in count - 1:
		var v0 := float(i) / float(max(count - 1, 1))
		var v1 := float(i + 1) / float(max(count - 1, 1))
		st.set_uv(Vector2(0, v0)); st.add_vertex(left_v[i])
		st.set_uv(Vector2(1, v0)); st.add_vertex(right_v[i])
		st.set_uv(Vector2(0, v1)); st.add_vertex(left_v[i + 1])
		st.set_uv(Vector2(1, v0)); st.add_vertex(right_v[i])
		st.set_uv(Vector2(1, v1)); st.add_vertex(right_v[i + 1])
		st.set_uv(Vector2(0, v1)); st.add_vertex(left_v[i + 1])
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_tube_chain(parent: Node3D, node_name: String, pts: Array, r_start: float, r_end: float, sides: int, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := pts.size()
	var rings: Array = []
	for i in count:
		var t := float(i) / float(max(count - 1, 1))
		var r := lerpf(r_start, r_end, t)
		var p: Vector3 = pts[i]
		var tang: Vector3
		if i == 0:
			tang = (pts[1] - p).normalized()
		elif i == count - 1:
			tang = (p - pts[i - 1]).normalized()
		else:
			tang = (pts[i + 1] - pts[i - 1]).normalized()
		var up := Vector3(0, 0, 1) if absf(tang.dot(Vector3(0, 0, 1))) < 0.9 else Vector3(1, 0, 0)
		var side := tang.cross(up).normalized()
		var fwd := side.cross(tang).normalized()
		var ring: Array[Vector3] = []
		for s in sides:
			var a := TAU * float(s) / float(sides)
			ring.append(p + (side * cos(a) + fwd * sin(a)) * r)
		rings.append(ring)
	for i in count - 1:
		for s in sides:
			var s1 := (s + 1) % sides
			st.add_vertex(rings[i][s]); st.add_vertex(rings[i][s1]); st.add_vertex(rings[i + 1][s])
			st.add_vertex(rings[i][s1]); st.add_vertex(rings[i + 1][s1]); st.add_vertex(rings[i + 1][s])
	var tip_c: Vector3 = pts[count - 1]
	for s in sides:
		var s1 := (s + 1) % sides
		st.add_vertex(tip_c); st.add_vertex(rings[count - 1][s]); st.add_vertex(rings[count - 1][s1])
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _joint(parent: Node3D, node_name: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	parent.add_child(n)
	return n


# ==============================================================================
# Animations (Preserved Wilson-compatible tracks: Idle, Present, Talk)
# ==============================================================================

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
	_add_rot_track(anim, "Pelvis/Shirt/SleeveR", t, [
		Vector3(-68, 18, 34), Vector3(-106, 26, 46), Vector3(-96, 22, 42), Vector3(-102, 24, 48), Vector3(-68, 18, 34),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveR/ForearmR", t, [
		Vector3(-34, 0, 10), Vector3(-16, 0, 6), Vector3(-22, 0, 8), Vector3(-14, 0, 4), Vector3(-34, 0, 10),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveL", t, [
		Vector3(-46, -10, -22), Vector3(-68, -16, -28), Vector3(-62, -14, -26), Vector3(-66, -15, -28), Vector3(-46, -10, -22),
	])
	_add_rot_track(anim, "Pelvis/Shirt/SleeveL/ForearmL", t, [
		Vector3(-64, 0, 0), Vector3(-44, 0, 0), Vector3(-48, 0, 0), Vector3(-42, 0, 0), Vector3(-64, 0, 0),
	])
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
