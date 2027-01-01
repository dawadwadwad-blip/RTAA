class_name DrightInventorBuilder
extends RefCounted

## Deterministic procedural builder for the redesigned Dright inventor NPC (v2).
##
## Visual style: polished early-PS3 stylized human — distinctly Richmond grungy
## hipster / thrift-store maker-space entrepreneur:
##   - Messy medium-length tousled hair (layered curved strands + nape flow)
##   - Expressive, slightly sleep-deprived face with sculpted brow, eyelids,
##     under-eye bags, nose, ears, cheekbones, jawline, scruffy beard & grin
##   - Thin round tortoise/wire glasses with translucent lenses
##   - Faded charcoal-sage graphic T-shirt (procedural clean-energy emblem)
##   - Open muted-burgundy/charcoal/ochre plaid flannel shirt with rolled sleeves
##   - Mustard-yellow sponsor lanyard & askew ID badge (comic contrast)
##   - Subtle original forearm tattoos (Richmond bridge/sun & circuit leaf)
##   - Articulated 5-finger hands holding the PrototypeClicker on left hand
##   - Cuffed dark indigo denim jeans with lighter weft turned-up cuffs
##   - Worn laced leather work boots with stacked rubber heel soles
##
## Rig convention: preserves exact Wilson-compatible (assets/ren/ren.glb)
## articulated Node3D hierarchy and local +Z forward orientation:
##
##   DrightInventorRig (Node3D, floor at y=0, +Z forward)
##     Pelvis
##       Shirt
##         Head
##         SleeveR -> ForearmR
##         SleeveL -> ForearmL -> PrototypeClicker
##       ThighR -> ShinR -> ShoeR
##       ThighL -> ShinL -> ShoeL

const TOTAL_HEIGHT := 1.78
const PELVIS_Y := 0.90

const PALETTE := {
	"skin": Color(0.80, 0.60, 0.47),
	"skin_warm": Color(0.70, 0.48, 0.37),
	"lip": Color(0.64, 0.40, 0.36),
	"teeth": Color(0.95, 0.93, 0.87),
	"sclera": Color(0.93, 0.91, 0.87),
	"iris": Color(0.32, 0.42, 0.28),
	"hair": Color(0.24, 0.16, 0.12),
	"hair_hi": Color(0.40, 0.28, 0.20),
	"beard": Color(0.23, 0.16, 0.12),
	"tee_base": Color(0.24, 0.26, 0.25),
	"tee_rib": Color(0.20, 0.22, 0.21),
	"flannel_dark": Color(0.28, 0.13, 0.14),
	"lanyard_mustard": Color(0.88, 0.65, 0.12),
	"lanyard_edge": Color(0.68, 0.46, 0.08),
	"denim": Color(0.14, 0.16, 0.22),
	"denim_cuff": Color(0.42, 0.45, 0.50),
	"belt": Color(0.24, 0.14, 0.10),
	"brass": Color(0.72, 0.56, 0.26),
	"glasses_frame": Color(0.22, 0.16, 0.12),
	"glasses_metal": Color(0.36, 0.30, 0.22),
	"boot": Color(0.26, 0.14, 0.10),
	"boot_scuff": Color(0.38, 0.23, 0.17),
	"sole": Color(0.14, 0.13, 0.13),
	"lace": Color(0.46, 0.36, 0.26),
	"sock": Color(0.22, 0.24, 0.23),
	"ink": Color(0.10, 0.09, 0.09),
	"accent_glow": Color(0.28, 0.90, 0.62),
	"pen_red": Color(0.74, 0.22, 0.18),
	"clicker_body": Color(0.18, 0.19, 0.21),
	"clicker_solar": Color(0.12, 0.34, 0.42),
}


static func build_character() -> Node3D:
	var mats := _make_materials()
	var root := Node3D.new()
	root.name = "DrightInventorRig"
	root.set_meta("character_id", "dright_inventor_npc")
	root.set_meta("character_version", "v2_richmond_hipster")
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

	var sleeve_r := _joint(torso, "SleeveR", Vector3(-0.205, 0.392, -0.004))
	var forearm_r := _joint(sleeve_r, "ForearmR", Vector3(-0.056, -0.268, 0.012))

	var sleeve_l := _joint(torso, "SleeveL", Vector3(0.205, 0.392, -0.004))
	var forearm_l := _joint(sleeve_l, "ForearmL", Vector3(0.056, -0.268, 0.012))

	var clicker := _joint(forearm_l, "PrototypeClicker", Vector3(0.014, -0.278, 0.068))

	_build_pelvis_and_belt(pelvis, mats)
	_build_torso_tee_flannel_lanyard(torso, mats)
	_build_head_face_hair_glasses(head, mats)
	_build_arms_tattoos_and_hands(sleeve_r, forearm_r, -1.0, "R", mats, false)
	_build_arms_tattoos_and_hands(sleeve_l, forearm_l, 1.0, "L", mats, true)
	_build_clicker_prop(clicker, mats)
	_build_legs_and_boots(thigh_r, shin_r, shoe_r, -1.0, "R", mats)
	_build_legs_and_boots(thigh_l, shin_l, shoe_l, 1.0, "L", mats)

	# --- Animations: Idle, Present, Talk ---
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


static func _build_pelvis_and_belt(pelvis: Node3D, mats: Dictionary) -> void:
	# Anatomical dark-denim pelvis/hips
	_add_smooth_loft(pelvis, "PelvisDenim", [
		[0.098, 0.0, 0.148, 0.100, 0.002],
		[0.048, 0.0, 0.164, 0.110, 0.000],
		[-0.012, 0.0, 0.174, 0.118, -0.008],
		[-0.072, 0.0, 0.166, 0.112, -0.004],
		[-0.122, 0.0, 0.132, 0.088, 0.000],
	], 18, mats["denim"], 0.85)

	# Leather belt (smooth contoured ring, not a sharp box)
	_add_smooth_loft(pelvis, "LeatherBelt", [
		[0.082, 0.0, 0.156, 0.106, 0.004],
		[0.048, 0.0, 0.160, 0.109, 0.004],
	], 20, mats["belt"], 0.82)
	_add_rounded_box(pelvis, "BeltBuckle", Vector3(0.0, 0.065, 0.114), Vector3(0.048, 0.038, 0.012), mats["brass"], 0.004)
	_add_rounded_box(pelvis, "BeltLoopL", Vector3(0.092, 0.065, 0.086), Vector3(0.014, 0.042, 0.012), mats["denim"], 0.003).rotation_degrees = Vector3(0, 32, 0)
	_add_rounded_box(pelvis, "BeltLoopR", Vector3(-0.092, 0.065, 0.086), Vector3(0.014, 0.042, 0.012), mats["denim"], 0.003).rotation_degrees = Vector3(0, -32, 0)

	# Subtle untucked back tail of the open flannel shirt draping over the hips
	_add_open_shell_loft(pelvis, "FlannelTailBack", [
		[0.105, 0.0, 0.172, 0.116, -0.008],
		[0.025, 0.002, 0.190, 0.128, -0.014],
		[-0.055, -0.004, 0.200, 0.136, -0.020],
		[-0.120, 0.002, 0.198, 0.132, -0.024],
	], 16, deg_to_rad(132.0), deg_to_rad(408.0), mats["flannel"], 0.80, 0.012)


static func _build_torso_tee_flannel_lanyard(torso: Node3D, mats: Dictionary) -> void:
	# Smooth human neck with subtle trapezius blend into shoulders
	_add_smooth_loft(torso, "NeckMesh", [
		[0.548, 0.0, 0.052, 0.054, 0.008],
		[0.500, 0.0, 0.056, 0.058, 0.006],
		[0.452, 0.0, 0.072, 0.066, 0.002],
		[0.422, 0.0, 0.110, 0.084, -0.004],
	], 16, mats["skin"], 0.90)

	# Adam's apple hint
	var throat := _add_ellipsoid(torso, "AdamsApple", Vector3(0.0, 0.494, 0.054), Vector3(0.014, 0.015, 0.012), 8, 6, mats["skin_warm"])
	throat.rotation_degrees = Vector3(10, 0, 0)

	# Faded graphic T-shirt torso (full anatomical chest/ribcage/waist contour)
	_add_smooth_loft(torso, "GraphicTeeCore", [
		[0.448, 0.0, 0.116, 0.090, 0.000],
		[0.402, 0.0, 0.192, 0.112, 0.004],
		[0.325, 0.0, 0.188, 0.122, 0.010],
		[0.215, 0.0, 0.166, 0.118, 0.008],
		[0.105, 0.0, 0.152, 0.108, 0.004],
		[0.000, 0.0, 0.150, 0.102, 0.002],
	], 22, mats["tee_graphic"], 0.85)

	# Crew-neck ribbed collar ring around base of neck
	_add_torus_tube(torso, "TeeCollarRib", Vector3(0.0, 0.442, 0.008), 0.078, 0.012, 20, 8, mats["tee_rib"], Vector3(10, 0, 0), Vector3(1.0, 1.0, 0.96))

	# Open plaid flannel shirt wrapping back & both sides, leaving the front graphic tee exposed!
	_add_open_shell_loft(torso, "FlannelOpenBody", [
		[0.448, 0.0, 0.140, 0.104, -0.006],
		[0.402, 0.0, 0.218, 0.126, -0.010],
		[0.325, 0.0, 0.212, 0.136, -0.006],
		[0.215, 0.0, 0.190, 0.134, -0.006],
		[0.105, 0.0, 0.178, 0.126, -0.008],
		[0.004, 0.0, 0.176, 0.120, -0.010],
	], 20, deg_to_rad(124.0), deg_to_rad(416.0), mats["flannel"], 0.82, 0.013)

	# Flannel folded collar wrapping sides & back of neck
	_add_open_shell_loft(torso, "FlannelCollar", [
		[0.486, 0.0, 0.090, 0.082, -0.008],
		[0.444, 0.0, 0.112, 0.096, -0.006],
	], 16, deg_to_rad(134.0), deg_to_rad(406.0), mats["flannel_dark"], 0.88, 0.010)

	# Folded front collar points resting on the open flannel chest
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var cp := _add_rounded_box(torso, "FlannelCollarPt" + suf, Vector3(s * 0.072, 0.422, 0.088), Vector3(0.068, 0.044, 0.014), mats["flannel_dark"], 0.004)
		cp.rotation_degrees = Vector3(18.0, -s * 24.0, -s * 22.0)

		# Small horn button strip detail on inner front flannel edge
		for by in [0.33, 0.25, 0.17, 0.09]:
			_add_ellipsoid(torso, "FlannelBtn_%s_%d" % [suf, int(by * 100)], Vector3(s * 0.088, by, 0.124), Vector3(0.008, 0.008, 0.005), 6, 4, mats["ink"])

	# Left chest patch pocket + thrift-store maker pen
	var pocket := _add_rounded_box(torso, "FlannelPocketL", Vector3(0.126, 0.300, 0.114), Vector3(0.064, 0.070, 0.012), mats["flannel_dark"], 0.004)
	pocket.rotation_degrees = Vector3(-4.0, 28.0, -2.0)
	var pen := _add_smooth_loft(torso, "MakerPen", [
		[0.372, 0.132, 0.006, 0.006, 0.116],
		[0.320, 0.128, 0.005, 0.005, 0.116],
	], 8, mats["pen_red"], 1.0)
	pen.rotation_degrees = Vector3(0, 0, -6)

	# Comic contrast: MUSTARD-YELLOW sponsor lanyard draped naturally over the tee & collar
	var left_strap_pts := [
		Vector3(0.022, 0.472, -0.074),
		Vector3(0.066, 0.456, -0.012),
		Vector3(0.072, 0.415, 0.078),
		Vector3(0.056, 0.340, 0.128),
		Vector3(0.028, 0.258, 0.134),
		Vector3(0.006, 0.198, 0.132),
	]
	var right_strap_pts := [
		Vector3(-0.022, 0.472, -0.074),
		Vector3(-0.066, 0.456, -0.012),
		Vector3(-0.072, 0.415, 0.078),
		Vector3(-0.056, 0.340, 0.128),
		Vector3(-0.028, 0.258, 0.134),
		Vector3(-0.006, 0.198, 0.132),
	]
	_add_ribbon_path(torso, "LanyardStrapL", left_strap_pts, 0.018, mats["lanyard"])
	_add_ribbon_path(torso, "LanyardStrapR", right_strap_pts, 0.018, mats["lanyard"])
	_add_rounded_box(torso, "LanyardClip", Vector3(0.0, 0.190, 0.136), Vector3(0.022, 0.026, 0.012), mats["brass"], 0.003)

	# Askew sponsor ID badge with custom texture & blinking green LED
	var badge := _add_textured_card(torso, "SponsorBadge", Vector3(0.002, 0.136, 0.140), Vector3(0.070, 0.094, 0.006), mats["badge_card"], mats["badge_edge"])
	badge.rotation_degrees = Vector3(-4.0, 2.0, 5.5)
	_add_ellipsoid(torso, "SponsorBadgeLED", Vector3(-0.018, 0.160, 0.145), Vector3(0.007, 0.007, 0.005), 8, 6, mats["accent_glow"])


static func _build_head_face_hair_glasses(head: Node3D, mats: Dictionary) -> void:
	# High-control sculpted stylized-human head mesh (smooth normals + UV-mapped face skin texture
	# carrying under-eye sleep-deprivation shadows, blush, faint stubble transition, forehead lines)
	var head_mesh := _build_sculpted_head_mesh()
	var head_mi := MeshInstance3D.new()
	head_mi.name = "HeadMesh"
	head_mi.mesh = head_mesh
	head_mi.material_override = mats["face_skin"]
	head.add_child(head_mi)

	# Sculpted ears with natural outer curve & inner shadow pocket
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var ear := _add_ellipsoid(head, "Ear" + suf, Vector3(s * 0.098, 0.128, -0.006), Vector3(0.018, 0.036, 0.026), 10, 8, mats["skin_warm"])
		ear.rotation_degrees = Vector3(-8.0, -s * 18.0, s * 10.0)
		var inner := _add_ellipsoid(head, "EarInner" + suf, Vector3(s * 0.105, 0.126, -0.002), Vector3(0.008, 0.020, 0.012), 8, 6, mats["skin_shadow"])
		inner.rotation_degrees = Vector3(-8.0, -s * 18.0, s * 10.0)

	# Sculpted nose: bridge -> soft tip -> slight nostril wings
	_add_smooth_loft(head, "NoseBridge", [
		[0.148, 0.0, 0.012, 0.012, 0.098],
		[0.128, 0.0, 0.014, 0.018, 0.108],
		[0.106, 0.0, 0.018, 0.022, 0.120],
		[0.096, 0.0, 0.015, 0.016, 0.114],
	], 10, mats["skin_warm"], 0.90)
	for s in [-1.0, 1.0]:
		_add_ellipsoid(head, "Nostril" + ("R" if s < 0 else "L"), Vector3(s * 0.013, 0.098, 0.110), Vector3(0.010, 0.008, 0.010), 8, 6, mats["skin_warm"])

	# Expressive slightly sleep-deprived eyes (almond sclera, hazel-green iris, pupil, glint, heavy upper lids)
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var ec := Vector3(s * 0.036, 0.142, 0.092)
		_add_ellipsoid(head, "EyeSclera" + suf, ec, Vector3(0.017, 0.011, 0.010), 10, 8, mats["sclera"])
		_add_ellipsoid(head, "EyeIris" + suf, ec + Vector3(s * 0.001, -0.001, 0.008), Vector3(0.008, 0.008, 0.005), 8, 6, mats["iris"])
		_add_ellipsoid(head, "EyePupil" + suf, ec + Vector3(s * 0.001, -0.001, 0.011), Vector3(0.004, 0.004, 0.003), 6, 4, mats["ink"])
		_add_ellipsoid(head, "EyeGlint" + suf, ec + Vector3(s * 0.003 + 0.002, 0.003, 0.013), Vector3(0.0022, 0.0022, 0.002), 6, 4, mats["glint"])
		# Slightly lowered heavy upper eyelid for tired-founder charm
		var lid := _add_ellipsoid(head, "UpperLid" + suf, ec + Vector3(0.0, 0.006, 0.004), Vector3(0.020, 0.008, 0.011), 10, 6, mats["skin_shadow"])
		lid.rotation_degrees = Vector3(8.0, -s * 14.0, -s * 6.0)
		# Lower eyelid crease hint
		var llid := _add_ellipsoid(head, "LowerLid" + suf, ec + Vector3(0.0, -0.009, 0.001), Vector3(0.019, 0.004, 0.009), 8, 4, mats["skin_shadow"])
		llid.rotation_degrees = Vector3(-6.0, -s * 14.0, s * 4.0)

	# Expressive asymmetric eyebrows (left eyebrow cocked high in overconfident grin)
	var brow_l := _add_ellipsoid(head, "BrowL", Vector3(0.038, 0.172, 0.098), Vector3(0.025, 0.0058, 0.007), 8, 6, mats["hair"])
	brow_l.rotation_degrees = Vector3(0.0, 18.0, 15.0)
	var brow_r := _add_ellipsoid(head, "BrowR", Vector3(-0.038, 0.163, 0.098), Vector3(0.025, 0.0058, 0.007), 8, 6, mats["hair"])
	brow_r.rotation_degrees = Vector3(0.0, -18.0, 4.0)

	# Scruffy contoured beard & mustache (jaw/chin volume + textured whisker transition)
	_add_open_shell_loft(head, "BeardJaw", [
		[0.094, 0.0, 0.088, 0.094, 0.008],
		[0.064, 0.0, 0.082, 0.096, 0.014],
		[0.034, 0.0, 0.068, 0.086, 0.024],
		[0.006, 0.0, 0.044, 0.058, 0.032],
	], 18, deg_to_rad(-16.0), deg_to_rad(196.0), mats["beard"], 0.88, 0.006)
	# Mustache framing the smirk
	var stache_l := _add_ellipsoid(head, "MustacheL", Vector3(0.018, 0.077, 0.098), Vector3(0.022, 0.009, 0.012), 8, 6, mats["beard"])
	stache_l.rotation_degrees = Vector3(10.0, 22.0, -14.0)
	var stache_r := _add_ellipsoid(head, "MustacheR", Vector3(-0.018, 0.075, 0.098), Vector3(0.022, 0.009, 0.012), 8, 6, mats["beard"])
	stache_r.rotation_degrees = Vector3(10.0, -22.0, 10.0)

	# Overconfident asymmetric grin (curved lips + flash of teeth)
	var grin := _add_ellipsoid(head, "GrinTeeth", Vector3(0.006, 0.058, 0.099), Vector3(0.028, 0.0075, 0.010), 10, 6, mats["teeth"])
	grin.rotation_degrees = Vector3(8.0, 8.0, 10.0)
	var ulip := _add_ellipsoid(head, "UpperLip", Vector3(0.005, 0.065, 0.100), Vector3(0.030, 0.0042, 0.009), 10, 5, mats["lip"])
	ulip.rotation_degrees = Vector3(8.0, 8.0, 10.0)
	var llip := _add_ellipsoid(head, "LowerLip", Vector3(0.006, 0.050, 0.098), Vector3(0.026, 0.0050, 0.010), 10, 5, mats["lip"])
	llip.rotation_degrees = Vector3(8.0, 8.0, 10.0)

	# Thin round hipster glasses (true torus frames + bridge + curved temples + translucent lenses)
	var gz := 0.114
	var gy := 0.142
	for s in [-1.0, 1.0]:
		var suf := "R" if s < 0 else "L"
		var gx: float = float(s) * 0.038
		_add_torus_tube(head, "GlassRim" + suf, Vector3(gx, gy, gz), 0.028, 0.0036, 22, 8, mats["glasses_frame"], Vector3(90.0, 0.0, 0.0), Vector3(1.0, 1.0, 1.0))
		var lens := _add_ellipsoid(head, "GlassLens" + suf, Vector3(gx, gy, gz), Vector3(0.026, 0.026, 0.003), 14, 6, mats["glass_lens"])
		lens.rotation_degrees = Vector3(0.0, -s * 6.0, 0.0)
		var glint := _add_rounded_box(head, "GlassGlint" + suf, Vector3(gx + 0.008, gy + 0.009, gz + 0.0035), Vector3(0.012, 0.0035, 0.001), mats["glint"], 0.001)
		glint.rotation_degrees = Vector3(0.0, 0.0, 32.0)
		# Temple arm going cleanly back to rest on ear
		_add_ribbon_path(head, "GlassTemple" + suf, [
			Vector3(gx + s * 0.028, gy + 0.004, gz - 0.002),
			Vector3(s * 0.088, gy + 0.006, 0.072),
			Vector3(s * 0.101, gy + 0.002, -0.002),
			Vector3(s * 0.098, gy - 0.016, -0.032),
		], 0.0055, mats["glasses_metal"])
	# Nose bridge arch
	_add_ribbon_path(head, "GlassBridge", [
		Vector3(-0.011, gy + 0.006, gz),
		Vector3(0.0, gy + 0.012, gz + 0.004),
		Vector3(0.011, gy + 0.006, gz),
	], 0.005, mats["glasses_metal"])

	# --- Messy Medium-Length Hipster Hair (crown dome + sculpted layered curtain strands + nape flow) ---
	_add_open_shell_loft(head, "HairCrown", [
		[0.268, 0.004, 0.070, 0.082, -0.012],
		[0.240, 0.002, 0.106, 0.120, -0.014],
		[0.194, 0.0, 0.114, 0.126, -0.024],
		[0.132, 0.0, 0.112, 0.116, -0.036],
		[0.068, 0.0, 0.098, 0.092, -0.048],
		[0.012, 0.0, 0.082, 0.070, -0.056],
	], 20, deg_to_rad(130.0), deg_to_rad(410.0), mats["hair"], 0.88, 0.014)

	# Layered messy curtain bangs & side locks framing the forehead and temples
	var strand_defs := [
		# [name, points, start_w, end_w]
		["BangSweepL1", [Vector3(0.018, 0.258, 0.044), Vector3(0.058, 0.228, 0.092), Vector3(0.084, 0.172, 0.098), Vector3(0.092, 0.116, 0.072)], 0.044, 0.014],
		["BangSweepL2", [Vector3(0.004, 0.266, 0.038), Vector3(0.036, 0.242, 0.098), Vector3(0.056, 0.196, 0.106)], 0.036, 0.012],
		["BangSweepR1", [Vector3(-0.006, 0.256, 0.046), Vector3(-0.048, 0.228, 0.094), Vector3(-0.082, 0.174, 0.096), Vector3(-0.094, 0.112, 0.064)], 0.046, 0.014],
		["BangSweepR2", [Vector3(-0.022, 0.262, 0.028), Vector3(-0.068, 0.214, 0.080), Vector3(-0.098, 0.148, 0.054), Vector3(-0.106, 0.088, 0.022)], 0.040, 0.014],
		["SideLockL", [Vector3(0.084, 0.216, 0.012), Vector3(0.112, 0.162, 0.010), Vector3(0.116, 0.098, -0.008), Vector3(0.106, 0.046, -0.024)], 0.042, 0.016],
		["SideLockR", [Vector3(-0.084, 0.216, 0.012), Vector3(-0.114, 0.158, 0.008), Vector3(-0.118, 0.092, -0.010), Vector3(-0.104, 0.040, -0.028)], 0.042, 0.016],
		["CrownTuft1", [Vector3(-0.016, 0.270, -0.010), Vector3(0.026, 0.292, 0.028), Vector3(0.066, 0.272, 0.058)], 0.042, 0.014],
		["CrownTuft2", [Vector3(0.020, 0.266, -0.022), Vector3(-0.032, 0.288, 0.008), Vector3(-0.072, 0.262, 0.042)], 0.040, 0.014],
		["NapeFlowL", [Vector3(0.058, 0.154, -0.082), Vector3(0.074, 0.086, -0.096), Vector3(0.068, 0.020, -0.100), Vector3(0.058, -0.022, -0.090)], 0.048, 0.018],
		["NapeFlowC", [Vector3(0.0, 0.152, -0.094), Vector3(0.004, 0.080, -0.108), Vector3(-0.006, 0.014, -0.106), Vector3(-0.002, -0.032, -0.094)], 0.058, 0.020],
		["NapeFlowR", [Vector3(-0.058, 0.154, -0.082), Vector3(-0.076, 0.084, -0.094), Vector3(-0.070, 0.018, -0.098), Vector3(-0.056, -0.024, -0.088)], 0.048, 0.018],
	]
	for sd in strand_defs:
		_add_hair_strand(head, sd[0], sd[1], sd[2], sd[3], mats["hair"])


static func _build_arms_tattoos_and_hands(arm_n: Node3D, fore_n: Node3D, s: float, suf: String, mats: Dictionary, is_holding_clicker: bool) -> void:
	# Upper flannel sleeve (natural shoulder cap -> bicep taper)
	_add_smooth_loft(arm_n, "UpperFlannel" + suf, [
		[0.042, 0.0, 0.058, 0.066, 0.0],
		[-0.020, s * 0.016, 0.066, 0.068, 0.0],
		[-0.140, s * 0.040, 0.058, 0.060, 0.004],
		[-0.258, s * 0.054, 0.052, 0.054, 0.010],
	], 16, mats["flannel"], 0.85)

	# Rolled-up flannel cuff just below elbow
	_add_smooth_loft(fore_n, "FlannelCuff" + suf, [
		[0.024, 0.0, 0.054, 0.056, 0.0],
		[-0.032, s * 0.004, 0.058, 0.060, 0.006],
		[-0.056, s * 0.005, 0.054, 0.056, 0.010],
	], 16, mats["flannel_dark"], 0.85)

	# Bare forearm with subtle original tattoo texture (different motif on L vs R!)
	var fore_mat: Material = mats["forearm_tattoo_l"] if suf == "L" else mats["forearm_tattoo_r"]
	_add_smooth_loft(fore_n, "ForearmSkin" + suf, [
		[-0.048, s * 0.005, 0.044, 0.046, 0.010],
		[-0.118, s * 0.009, 0.043, 0.045, 0.022],
		[-0.194, s * 0.012, 0.034, 0.035, 0.036],
		[-0.240, s * 0.014, 0.028, 0.026, 0.046],
	], 16, fore_mat, 0.90)

	# Articulated stylized human hand (sculpted palm + 4 tapered fingers + opposable thumb)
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
			# Curled comfortably around the PrototypeClicker body
			f_pts = [
				base_p,
				base_p + Vector3(0.0, -fl * 0.45, 0.014),
				base_p + Vector3(0.0, -fl * 0.72, 0.036),
				base_p + Vector3(0.0, -fl * 0.62, 0.050),
			]
		else:
			# Relaxed expressive open presentation curl
			var spread := float(i - 1.5) * 0.004 * s
			f_pts = [
				base_p,
				base_p + Vector3(spread, -fl * 0.50, 0.006 + float(i) * 0.002),
				base_p + Vector3(spread * 1.4, -fl * 0.96, 0.018 + float(i) * 0.004),
			]
		_add_tube_chain(fore_n, "Finger%s_%d" % [suf, i], f_pts, fr, fr * 0.72, 8, mats["skin"])

	# Opposable articulated thumb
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
	_add_rounded_box(clicker, "ClickerBody", Vector3(0.0, 0.0, 0.0), Vector3(0.048, 0.086, 0.022), mats["clicker_body"], 0.005)
	_add_rounded_box(clicker, "ClickerSolar", Vector3(0.0, 0.018, 0.011), Vector3(0.038, 0.030, 0.004), mats["clicker_solar"], 0.002)
	_add_ellipsoid(clicker, "ClickerButton", Vector3(0.0, -0.018, 0.012), Vector3(0.011, 0.011, 0.005), 8, 6, mats["lanyard"])
	_add_ellipsoid(clicker, "ClickerLED", Vector3(0.012, 0.046, 0.0), Vector3(0.0055, 0.008, 0.0055), 8, 6, mats["accent_glow"])


static func _build_legs_and_boots(t_n: Node3D, k_n: Node3D, f_n: Node3D, s: float, suf: String, mats: Dictionary) -> void:
	# Smooth anatomical dark denim jeans
	_add_smooth_loft(t_n, "ThighDenim" + suf, [
		[0.046, 0.0, 0.084, 0.092, 0.0],
		[-0.140, s * 0.007, 0.074, 0.080, 0.002],
		[-0.315, s * 0.012, 0.064, 0.068, 0.006],
		[-0.382, s * 0.013, 0.058, 0.062, 0.008],
	], 18, mats["denim"], 0.88)

	# Shin jeans tapering down into a slightly slouched turned-up cuff
	_add_smooth_loft(k_n, "ShinDenim" + suf, [
		[0.028, 0.0, 0.060, 0.064, 0.0],
		[-0.140, s * 0.004, 0.063, 0.068, -0.006],
		[-0.275, s * 0.006, 0.054, 0.056, -0.002],
		[-0.305, s * 0.006, 0.056, 0.058, 0.000],
	], 18, mats["denim"], 0.88)

	# Distinct thick cuffed denim turn-up (lighter interior weft contrast!)
	_add_smooth_loft(k_n, "DenimCuff" + suf, [
		[-0.282, s * 0.006, 0.062, 0.064, 0.001],
		[-0.332, s * 0.006, 0.064, 0.066, 0.001],
		[-0.340, s * 0.006, 0.054, 0.056, 0.001],
	], 18, mats["denim_cuff"], 0.85)

	# Hint of dark sock above the boot shaft
	_add_smooth_loft(k_n, "Sock" + suf, [
		[-0.336, s * 0.006, 0.046, 0.048, 0.000],
		[-0.378, s * 0.006, 0.044, 0.046, 0.000],
	], 14, mats["sock"], 0.92)

	# Worn laced leather work boot (joint y = 0.90 - 0.044 - 0.376 - 0.370 = 0.110 m -> sole bottom at -0.110 m)
	_add_smooth_loft(f_n, "BootShaft" + suf, [
		[0.056, 0.0, 0.048, 0.054, -0.002],
		[0.008, 0.0, 0.050, 0.060, 0.006],
		[-0.040, 0.0, 0.054, 0.088, 0.032],
		[-0.078, 0.0, 0.059, 0.124, 0.058],
	], 18, mats["boot"], 0.82)

	# Rounded worn toe cap volume
	_add_ellipsoid(f_n, "BootToe" + suf, Vector3(0.0, -0.058, 0.132), Vector3(0.056, 0.034, 0.066), 14, 10, mats["boot_scuff"])

	# Stacked rugged rubber sole + heel block (bottom flush at -0.110 m!)
	_add_rounded_box(f_n, "BootSoleFront" + suf, Vector3(0.0, -0.095, 0.058), Vector3(0.114, 0.024, 0.256), mats["sole"], 0.006)
	_add_rounded_box(f_n, "BootHeel" + suf, Vector3(0.0, -0.098, -0.028), Vector3(0.106, 0.024, 0.082), mats["sole"], 0.005)
	_add_rounded_box(f_n, "BootWelt" + suf, Vector3(0.0, -0.082, 0.058), Vector3(0.118, 0.008, 0.258), mats["boot_scuff"], 0.003)

	# Crisscrossed boot laces up the instep
	for ly in [-0.042, -0.018, 0.006, 0.030]:
		var lz: float = 0.098 - (float(ly) + 0.042) * 0.62
		_add_rounded_box(f_n, "LaceA_%s_%d" % [suf, int((ly + 1.0) * 100)], Vector3(0.0, ly, lz), Vector3(0.052, 0.006, 0.008), mats["lace"], 0.002).rotation_degrees = Vector3(0, 0, 14)
		_add_rounded_box(f_n, "LaceB_%s_%d" % [suf, int((ly + 1.0) * 100)], Vector3(0.0, ly, lz), Vector3(0.052, 0.006, 0.008), mats["lace"], 0.002).rotation_degrees = Vector3(0, 0, -14)


# ==============================================================================
# Procedural Textures (Pure Godot Image -> ImageTexture, zero external deps!)
# ==============================================================================

static func _make_materials() -> Dictionary:
	var out := {}

	# Basic solid PBR materials
	for key in PALETTE:
		var m := StandardMaterial3D.new()
		m.resource_name = "v2_" + key
		m.albedo_color = PALETTE[key]
		m.roughness = 0.80
		m.metallic = 0.0
		m.cull_mode = BaseMaterial3D.CULL_BACK
		if key in ["brass", "glasses_metal"]:
			m.metallic = 0.62
			m.roughness = 0.36
		elif key == "glasses_frame":
			m.roughness = 0.32
			m.metallic = 0.15
		elif key == "boot":
			m.roughness = 0.62
		elif key == "boot_scuff":
			m.roughness = 0.72
		elif key == "sole":
			m.roughness = 0.90
		elif key == "accent_glow":
			m.emission_enabled = true
			m.emission = PALETTE[key]
			m.emission_energy_multiplier = 1.4
		out[key] = m

	# Skin helper variants
	var skin_shadow := StandardMaterial3D.new()
	skin_shadow.albedo_color = Color(0.60, 0.41, 0.33)
	skin_shadow.roughness = 0.76
	out["skin_shadow"] = skin_shadow

	var glint := StandardMaterial3D.new()
	glint.albedo_color = Color(0.98, 0.99, 1.0)
	glint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	out["glint"] = glint

	var glass_lens := StandardMaterial3D.new()
	glass_lens.albedo_color = Color(0.76, 0.90, 0.94, 0.22)
	glass_lens.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_lens.roughness = 0.10
	glass_lens.metallic = 0.18
	glass_lens.cull_mode = BaseMaterial3D.CULL_DISABLED
	out["glass_lens"] = glass_lens

	# Procedural Textured Materials
	out["face_skin"] = _tex_mat("face_skin", _gen_face_skin_tex(), 0.70, 0.0, false)
	out["hair"] = _tex_mat("hair", _gen_hair_tex(), 0.62, 0.0, true)
	out["beard"] = _tex_mat("beard", _gen_beard_tex(), 0.88, 0.0, true)
	out["flannel"] = _tex_mat("flannel", _gen_flannel_tex(), 0.92, 0.0, true)
	out["flannel_dark"] = _tex_mat("flannel_dark", _gen_flannel_tex(0.78), 0.92, 0.0, true)
	out["tee_graphic"] = _tex_mat("tee_graphic", _gen_graphic_tee_tex(), 0.90, 0.0, false)
	out["denim"] = _tex_mat("denim", _gen_denim_tex(), 0.92, 0.0, false)
	out["lanyard"] = _tex_mat("lanyard", _gen_lanyard_tex(), 0.78, 0.0, true)
	out["badge_card"] = _tex_mat("badge_card", _gen_badge_tex(), 0.45, 0.0, false)
	out["badge_edge"] = out["lanyard"]
	out["forearm_tattoo_l"] = _tex_mat("forearm_tat_l", _gen_tattoo_skin_tex(true), 0.72, 0.0, false)
	out["forearm_tattoo_r"] = _tex_mat("forearm_tat_r", _gen_tattoo_skin_tex(false), 0.72, 0.0, false)

	return out


static func _tex_mat(label: String, tex: ImageTexture, rough: float, metal: float, double_sided: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "v2_" + label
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
	var w := 256
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base := PALETTE["skin"]
	for y in h:
		var v := float(y) / float(h - 1) # 0 = top of head, 1 = chin
		for x in w:
			var u := float(x) / float(w - 1) # 0.5 = front center (+Z)
			var c := base
			var n := (_hash(x, y) - 0.5) * 0.025
			# Slight warm flush across cheeks & nose bridge
			var front := exp(-pow((u - 0.5) / 0.14, 2.0))
			var cheek := exp(-pow((v - 0.56) / 0.12, 2.0)) * (exp(-pow((u - 0.42) / 0.07, 2.0)) + exp(-pow((u - 0.58) / 0.07, 2.0)))
			c = c.lerp(Color(0.84, 0.50, 0.40), clampf(cheek * 0.34, 0.0, 0.38))
			# Sleep-deprived subtle under-eye shadows (purple-brown soft crescent)
			var bag_y := exp(-pow((v - 0.49) / 0.036, 2.0))
			var bag_l := exp(-pow((u - 0.555) / 0.038, 2.0)) * bag_y
			var bag_r := exp(-pow((u - 0.445) / 0.038, 2.0)) * bag_y
			c = c.lerp(Color(0.46, 0.30, 0.31), clampf((bag_l + bag_r) * 0.58, 0.0, 0.58))
			# Faint tired forehead lines
			var brow_f := front * exp(-pow((v - 0.28) / 0.045, 2.0))
			var crease := sin(v * 140.0) * 0.5 + 0.5
			c = c.darkened(brow_f * crease * 0.045)
			# Subtle jaw stubble transition so beard blends organically into skin
			if v > 0.62:
				var st_mask := clampf((v - 0.62) / 0.20, 0.0, 1.0) * exp(-pow((u - 0.5) / 0.24, 2.0))
				var stipple := 0.35 + 0.65 * _hash(x, y)
				c = c.lerp(Color(0.26, 0.18, 0.14), clampf(st_mask * stipple * 0.38, 0.0, 0.42))
			img.set_pixel(x, y, Color(clampf(c.r + n, 0, 1), clampf(c.g + n, 0, 1), clampf(c.b + n, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_hair_tex() -> ImageTexture:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var c0 := PALETTE["hair"]
	var c1 := PALETTE["hair_hi"]
	for y in h:
		for x in w:
			var strand := 0.5 + 0.5 * sin(float(x) * 0.85 + _hash(x / 3, 17) * 5.0)
			var sheen := exp(-pow((float(y) / float(h) - 0.38) / 0.16, 2.0)) * 0.28
			var fine := (_hash(x, y) - 0.5) * 0.05
			var c := c0.lerp(c1, clampf(strand * 0.55 + sheen, 0.0, 1.0))
			img.set_pixel(x, y, Color(clampf(c.r + fine, 0, 1), clampf(c.g + fine, 0, 1), clampf(c.b + fine, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_beard_tex() -> ImageTexture:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var b0 := PALETTE["beard"]
	var b1 := Color(0.36, 0.25, 0.18)
	for y in h:
		for x in w:
			var n := _hash(x, y)
			var tuft := _hash(x / 2, y / 4)
			var c := b0.lerp(b1, clampf(tuft * 0.55 + n * 0.25, 0.0, 1.0))
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _gen_flannel_tex(darken: float = 1.0) -> ImageTexture:
	# Authentic thrift-store muted burgundy / charcoal / ochre plaid flannel
	var s := 256
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var c_bg := Color(0.34, 0.13, 0.14) * darken      # Deep faded burgundy
	var c_dark := Color(0.11, 0.12, 0.14) * darken    # Charcoal twill band
	var c_ochre := Color(0.76, 0.56, 0.20) * darken   # Subtle mustard-cream pincheck
	var c_slate := Color(0.24, 0.28, 0.30) * darken   # Muted teal-slate stripe
	for y in s:
		var ym := y % 64
		var y_band := 0 if ym < 22 else (1 if ym < 44 else 2)
		var y_pin := (ym == 32 or ym == 33)
		for x in s:
			var xm := x % 64
			var x_band := 0 if xm < 22 else (1 if xm < 44 else 2)
			var x_pin := (xm == 32 or xm == 33)
			var c := c_bg
			if x_band == 1 and y_band == 1:
				c = c_dark
			elif x_band == 1 or y_band == 1:
				c = c_bg.lerp(c_dark, 0.52)
			elif x_band == 2 or y_band == 2:
				c = c.lerp(c_slate, 0.42)
			if x_pin or y_pin:
				c = c.lerp(c_ochre, 0.72)
			# Twill weave micro-grain
			var twill := 0.035 * (1.0 if ((x + y) % 4) < 2 else -1.0)
			var fuzz := (_hash(x, y) - 0.5) * 0.04
			img.set_pixel(x, y, Color(clampf(c.r + twill + fuzz, 0, 1), clampf(c.g + twill + fuzz, 0, 1), clampf(c.b + twill + fuzz, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_graphic_tee_tex() -> ImageTexture:
	# Faded charcoal-sage vintage graphic tee with clean-energy sunburst + arch bridge print
	var w := 256
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bg := PALETTE["tee_base"]
	var cream := Color(0.86, 0.80, 0.66)
	var mustard := Color(0.84, 0.60, 0.18)
	var teal := Color(0.28, 0.58, 0.56)
	for y in h:
		var v := float(y) / float(h - 1)
		for x in w:
			var u := float(x) / float(w - 1)
			var n := (_hash(x, y) - 0.5) * 0.035
			var c := bg
			# Centered on front chest (u ~ 0.5, v ~ 0.28..0.52 in loft UV where u=0.5 is +Z)
			var dx := (u - 0.50) * 2.6
			var dy := (v - 0.36) * 2.2
			var dist := sqrt(dx * dx + dy * dy)
			if dist < 0.26 and dist > 0.22:
				c = cream
			elif dist <= 0.22:
				# Retro sunburst rays over stylized river bridge arches
				if dy < 0.02:
					var ang := atan2(dy, dx)
					var ray := sin(ang * 10.0)
					c = mustard if ray > 0.15 else teal
				else:
					c = Color(0.18, 0.22, 0.24)
					var arch := absf(dy - (0.14 - 0.10 * absf(sin(dx * 16.0))))
					if arch < 0.022 or absf(dy - 0.04) < 0.018:
						c = cream
				# Distress / thrift-store fade
				if _hash(x, y) > 0.78:
					c = c.lerp(bg, 0.52)
			img.set_pixel(x, y, Color(clampf(c.r + n, 0, 1), clampf(c.g + n, 0, 1), clampf(c.b + n, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


static func _gen_denim_tex() -> ImageTexture:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base := PALETTE["denim"]
	for y in h:
		for x in w:
			var twill := 0.022 * sin(float(x + y) * 1.4)
			var grain := (_hash(x / 1, y / 2) - 0.5) * 0.04
			var fade := 0.03 * exp(-pow((float(y) / float(h) - 0.45) / 0.25, 2.0))
			var c := base + Color(fade, fade, fade * 1.2)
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
			# Fake ID photo box
			elif x >= 18 and x <= 58 and y >= 48 and y <= 98:
				c = Color(0.72, 0.76, 0.74)
				if absf(x - 38) < 12 and y >= 58 and y <= 76:
					c = Color(0.32, 0.28, 0.26)
			# Fake text lines
			elif x >= 68 and x <= 112 and ((y >= 54 and y <= 60) or (y >= 70 and y <= 75) or (y >= 84 and y <= 89)):
				c = ink
			# Barcode stripes
			elif y >= 108 and y <= 122 and x >= 18 and x <= 110:
				c = ink if ((x * 7) % 5 < 2) else paper
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _gen_tattoo_skin_tex(is_left: bool) -> ImageTexture:
	# Subtle faded vintage slate-ink forearm tattoos (Richmond maker-space vibe)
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
			var n := (_hash(x, y) - 0.5) * 0.028
			var tat := 0.0
			if is_left:
				# Minimalist geometric diamond + lightning/leaf linework on outer forearm
				var dx := absf(u - 0.52) * 3.0
				var dy := absf(v - 0.48) * 3.0
				if absf((dx + dy) - 0.56) < 0.045:
					tat = 0.55
				if absf((u - 0.52) - (v - 0.48) * 0.35) < 0.025 and v > 0.30 and v < 0.66:
					tat = 0.62
				# Tiny horizontal band near wrist
				if absf(v - 0.78) < 0.018:
					tat = 0.38
			else:
				# Minimalist Richmond arched bridge + half-sun line tattoo
				var dx := (u - 0.48) * 2.8
				var dy := (v - 0.50) * 2.8
				var r := sqrt(dx * dx + dy * dy)
				if dy < 0.0 and absf(r - 0.36) < 0.045:
					tat = 0.52
				if absf(dy) < 0.032 and absf(dx) < 0.52:
					tat = 0.58
				if dy > 0.0 and dy < 0.24 and absf(dy - 0.14 * absf(sin(dx * 8.0))) < 0.035:
					tat = 0.50
			if tat > 0.0:
				c = c.lerp(ink, tat * 0.52)
			img.set_pixel(x, y, Color(clampf(c.r + n, 0, 1), clampf(c.g + n, 0, 1), clampf(c.b + n, 0, 1), 1.0))
	return ImageTexture.create_from_image(img)


# ==============================================================================
# Smooth Sculpted Mesh Helpers (Proper UVs + Welded Smooth Normals!)
# ==============================================================================

static func _build_sculpted_head_mesh() -> ArrayMesh:
	# Parametric stylized human head: y from -0.008 (chin bottom) to 0.248 (crown top)
	# Ring angles start at u=0 (-Z back), u=0.5 (+Z front face) so texture maps cleanly!
	var profiles := [
		# [y, rx, rz, cz, jaw_pinch]
		[0.248, 0.034, 0.040, -0.010, 0.0],
		[0.228, 0.072, 0.084, -0.008, 0.0],
		[0.198, 0.094, 0.106, -0.006, 0.0],
		[0.166, 0.096, 0.108, -0.002, 0.02], # Brow level
		[0.140, 0.094, 0.104,  0.000, 0.03], # Eye socket level
		[0.114, 0.092, 0.100,  0.002, 0.05], # Cheekbones
		[0.082, 0.084, 0.094,  0.008, 0.10], # Upper jaw
		[0.048, 0.072, 0.086,  0.018, 0.16], # Mouth / smile
		[0.018, 0.052, 0.072,  0.026, 0.22], # Chin
		[-0.006, 0.028, 0.040, 0.028, 0.25], # Chin base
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
			var ang := -PI + u * TAU # 0 at u=0.5 (+Z front)
			var sx := sin(ang)
			var sz := cos(ang)
			var px := sx * rx
			var pz := cz + sz * rz
			# Subtle anatomical sculpt: brow prominence, slight eye-socket recess, cheekbones
			if sz > 0.2:
				if r == 3:
					pz += sz * 0.006 # Brow ridge
				elif r == 4:
					pz -= exp(-pow((absf(sx) - 0.36) / 0.18, 2.0)) * 0.007 # Eye socket recess
				elif r == 5:
					px += signf(sx) * exp(-pow((absf(sx) - 0.62) / 0.22, 2.0)) * 0.006 # Cheekbone width
				if pinch > 0.0:
					px *= (1.0 - pinch * sz * 0.35)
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
			var a := -PI + u * TAU # u=0.5 -> +Z front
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

	# Smooth indexed caps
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
	# Open curved shell with optional inward thickness for crisp flannel lapels/collar/cuffs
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
			var a := lerpf(start_rad, end_rad, u) # 0 rad = +Z front? Wait: use sin(a) for X, cos(a) for Z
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
		# Close front vertical edges (i=0 and i=cols) for solid clothing edge feel
		for r in rows - 1:
			var o0 := r * stride
			var o1 := (r + 1) * stride
			var i0 := r * stride
			var i1 := (r + 1) * stride
			st.set_uv(uvs[o0]); st.add_vertex(verts_o[o0])
			st.set_uv(uvs[o1]); st.add_vertex(verts_o[o1])
			st.set_uv(uvs[i0]); st.add_vertex(verts_i[i0])
			st.set_uv(uvs[i0]); st.add_vertex(verts_i[i0])
			st.set_uv(uvs[o1]); st.add_vertex(verts_o[o1])
			st.set_uv(uvs[i1]); st.add_vertex(verts_i[i1])

			var oe0 := r * stride + cols
			var oe1 := (r + 1) * stride + cols
			var ie0 := r * stride + cols
			var ie1 := (r + 1) * stride + cols
			st.set_uv(uvs[oe0]); st.add_vertex(verts_o[oe0])
			st.set_uv(uvs[ie0]); st.add_vertex(verts_i[ie0])
			st.set_uv(uvs[oe1]); st.add_vertex(verts_o[oe1])
			st.set_uv(uvs[ie0]); st.add_vertex(verts_i[ie0])
			st.set_uv(uvs[ie1]); st.add_vertex(verts_i[ie1])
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


static func _add_rounded_box(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, mat: Material, bevel: float = 0.004) -> MeshInstance3D:
	# Slightly chamfered/soft box using BoxMesh with subtle bevel via subdivide-free clean material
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
	var frame := _add_rounded_box(parent, node_name, pos, size, edge_mat, 0.002)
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


static func _add_hair_strand(parent: Node3D, node_name: String, pts: Array, start_w: float, end_w: float, mat: Material) -> MeshInstance3D:
	# Slightly arched 3D hair lock ribbon (3 vertices across width for sculpted ridge volume!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := pts.size()
	var rings: Array = []
	var uvs: Array = []
	for i in count:
		var t := float(i) / float(max(count - 1, 1))
		var w := lerpf(start_w, end_w, t) * 0.5
		var p: Vector3 = pts[i]
		var out_n := Vector3(p.x, maxf(p.y - 0.14, 0.0) * 0.4, p.z).normalized()
		var tang: Vector3
		if i == 0:
			tang = (pts[1] - p).normalized()
		elif i == count - 1:
			tang = (p - pts[i - 1]).normalized()
		else:
			tang = (pts[i + 1] - pts[i - 1]).normalized()
		var side := tang.cross(out_n).normalized()
		var crest := out_n * (w * 0.42)
		rings.append([p - side * w, p + crest, p + side * w])
		uvs.append([Vector2(0.0, t), Vector2(0.5, t), Vector2(1.0, t)])
	for i in count - 1:
		for c in 2:
			var a: Vector3 = rings[i][c]
			var b: Vector3 = rings[i][c + 1]
			var d: Vector3 = rings[i + 1][c]
			var e: Vector3 = rings[i + 1][c + 1]
			st.set_uv(uvs[i][c]); st.add_vertex(a)
			st.set_uv(uvs[i][c + 1]); st.add_vertex(b)
			st.set_uv(uvs[i + 1][c]); st.add_vertex(d)
			st.set_uv(uvs[i][c + 1]); st.add_vertex(b)
			st.set_uv(uvs[i + 1][c + 1]); st.add_vertex(e)
			st.set_uv(uvs[i + 1][c]); st.add_vertex(d)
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
	# Tip cap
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
