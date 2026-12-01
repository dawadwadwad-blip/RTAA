class_name RVAArtFactory
extends RefCounted

## Deterministic procedural asset factory for the screen-printed direction.
##
## No Blender, no paid tools, no external meshes: every asset is built from
## unshaded flat-colour primitives driven by configuration data, so the same
## identifier always produces the same geometry, materials and node names.
##
## `catalog()` is the single source of truth (identity, family, dimensions,
## triangle budget, collision requirement, licence, regeneration command). The
## suite and the `art-assets` gate validate that catalog, and every build is
## reproducible through `tools/build_art.gd`.
##
## Budgets are provisional and documented in docs/Art_Asset_Factory.md.

const LICENSE := "project-procedural (no third-party meshes, textures or fonts)"
const REGENERATE := "godot --headless --path godot/gameplay_core --script res://tools/build_art.gd"

## Screen-print palette. Every material is a flat colour; outline and halftone
## values are recorded for the future shader pass and are not rendered here.
const PALETTE := {
	"ink": Color(0.09, 0.09, 0.12),
	"paper": Color(0.93, 0.90, 0.82),
	"brick": Color(0.58, 0.27, 0.21),
	"brick_dark": Color(0.40, 0.18, 0.15),
	"siding": Color(0.72, 0.70, 0.62),
	"concrete": Color(0.66, 0.65, 0.61),
	"asphalt": Color(0.24, 0.23, 0.25),
	"metal": Color(0.55, 0.57, 0.58),
	"glass": Color(0.55, 0.72, 0.76),
	"foliage": Color(0.25, 0.42, 0.26),
	"foliage_dry": Color(0.55, 0.44, 0.22),
	"fabric": Color(0.44, 0.38, 0.52),
	"plastic": Color(0.82, 0.80, 0.74),
	"paint_cream": Color(0.88, 0.84, 0.70),
	"paint_red": Color(0.68, 0.22, 0.18),
	"paint_blue": Color(0.20, 0.34, 0.48),
	"paint_green": Color(0.30, 0.45, 0.32),
	"paint_grey": Color(0.45, 0.46, 0.47),
	"print_red": Color(0.72, 0.16, 0.14),
	"print_blue": Color(0.14, 0.28, 0.44),
	"print_yellow": Color(0.86, 0.70, 0.20),
	"gold": Color(0.78, 0.62, 0.20),
	"mint": Color(0.30, 0.55, 0.44),
	"stamp": Color(0.60, 0.11, 0.13),
	"skin_light": Color(0.86, 0.72, 0.60),
	"skin_mid": Color(0.66, 0.48, 0.36),
	"skin_deep": Color(0.42, 0.29, 0.22),
	"hair_ink": Color(0.12, 0.11, 0.12),
	"hair_brown": Color(0.35, 0.24, 0.18),
	"hair_grey": Color(0.72, 0.72, 0.70),
	"clinic": Color(0.84, 0.88, 0.86),
}

const VEHICLES := {
	"gladys": {"family": "vehicle", "dims": Vector3(1.48, 1.78, 3.42), "budget": 1200,
		"paint": "paint_cream", "trim": "paint_red", "cab": 1.30, "bed": true,
		"wheels": 4, "collision": true, "markers": true, "style": "kei"},
	"outback_pickup": {"family": "vehicle", "dims": Vector3(1.82, 1.62, 4.86), "budget": 1300,
		"paint": "paint_green", "trim": "paint_grey", "cab": 1.90, "bed": true,
		"wheels": 4, "collision": true, "markers": true, "style": "wagon_pickup"},
	"hybrid_hatch": {"family": "vehicle", "dims": Vector3(1.76, 1.50, 4.30), "budget": 1100,
		"paint": "paint_blue", "trim": "glass", "cab": 2.30, "bed": false,
		"wheels": 4, "collision": true, "markers": true, "style": "hatch"},
	"ev_pickup": {"family": "vehicle", "dims": Vector3(1.96, 1.80, 5.30), "budget": 1300,
		"paint": "paint_grey", "trim": "ink", "cab": 2.10, "bed": true,
		"wheels": 4, "collision": true, "markers": true, "style": "adventure"},
	"ambient_hatch": {"family": "vehicle", "dims": Vector3(1.70, 1.48, 4.10), "budget": 900,
		"paint": "paint_red", "trim": "glass", "cab": 2.20, "bed": false,
		"wheels": 4, "collision": true, "style": "hatch"},
	"ambient_wagon": {"family": "vehicle", "dims": Vector3(1.80, 1.52, 4.80), "budget": 900,
		"paint": "paint_cream", "trim": "paint_grey", "cab": 2.60, "bed": false,
		"wheels": 4, "collision": true, "style": "wagon"},
	"ambient_pickup": {"family": "vehicle", "dims": Vector3(1.94, 1.74, 5.20), "budget": 950,
		"paint": "paint_blue", "trim": "metal", "cab": 1.70, "bed": true,
		"wheels": 4, "collision": true, "style": "pickup"},
	"ambient_van": {"family": "vehicle", "dims": Vector3(2.00, 2.10, 5.40), "budget": 900,
		"paint": "paper", "trim": "paint_blue", "cab": 3.40, "bed": false,
		"wheels": 4, "collision": true, "style": "van"},
	"delivery_truck": {"family": "vehicle", "dims": Vector3(2.20, 2.60, 6.40), "budget": 1000,
		"paint": "paper", "trim": "print_blue", "cab": 1.60, "bed": true,
		"wheels": 4, "collision": true, "style": "box_truck"},
	"ambient_sedan": {"family": "vehicle", "dims": Vector3(1.78, 1.42, 4.60), "budget": 850,
		"paint": "ink", "trim": "glass", "cab": 2.40, "bed": false,
		"wheels": 4, "collision": true, "style": "sedan"},
	"ambient_crossover": {"family": "vehicle", "dims": Vector3(1.86, 1.66, 4.70), "budget": 900,
		"paint": "paint_grey", "trim": "metal", "cab": 2.50, "bed": false,
		"wheels": 4, "collision": true, "style": "crossover"},
	"cargo_bike": {"family": "vehicle", "dims": Vector3(0.80, 1.10, 2.20), "budget": 420,
		"paint": "print_red", "trim": "ink", "cab": 0.0, "bed": true,
		"wheels": 3, "collision": true, "style": "cargo_bike"},
	"bicycle": {"family": "vehicle", "dims": Vector3(0.60, 1.05, 1.75), "budget": 320,
		"paint": "paint_blue", "trim": "ink", "cab": 0.0, "bed": false,
		"wheels": 2, "collision": true, "style": "bicycle"},
	"scooter": {"family": "vehicle", "dims": Vector3(0.55, 1.10, 1.60), "budget": 300,
		"paint": "mint", "trim": "ink", "cab": 0.0, "bed": false,
		"wheels": 2, "collision": true, "style": "scooter"},
}

const CAST := {
	"ren_marlowe": {"height": 1.78, "build": 1.0, "skin": "skin_light", "hair": "hair_brown",
		"top": "paint_blue", "bottom": "paint_grey", "shoes": "ink",
		"accessories": ["lanyard", "clipboard"]},
	"miss_birdie": {"height": 1.62, "build": 0.92, "skin": "skin_deep", "hair": "hair_grey",
		"top": "fabric", "bottom": "hair_brown", "shoes": "ink",
		"accessories": ["glasses", "parcel"]},
	"june_castellanos": {"height": 1.66, "build": 0.88, "skin": "skin_mid", "hair": "hair_ink",
		"top": "print_yellow", "bottom": "paint_blue", "shoes": "paper",
		"accessories": ["bag", "phone"]},
	"marcus_thibodeaux": {"height": 1.82, "build": 1.06, "skin": "skin_mid", "hair": "hair_grey",
		"top": "paint_green", "bottom": "concrete", "shoes": "hair_brown",
		"accessories": ["tools", "hat"]},
	"dee_fairweather": {"height": 1.72, "build": 0.96, "skin": "skin_light", "hair": "hair_ink",
		"top": "print_red", "bottom": "ink", "shoes": "ink",
		"accessories": ["phone", "bag"]},
	"lenora_pike": {"height": 1.68, "build": 0.98, "skin": "skin_deep", "hair": "hair_grey",
		"top": "ink", "bottom": "ink", "shoes": "ink",
		"accessories": ["gavel", "glasses"]},
	"winslow_tate": {"height": 1.86, "build": 1.04, "skin": "skin_light", "hair": "hair_grey",
		"top": "paint_grey", "bottom": "paint_blue", "shoes": "hair_brown",
		"accessories": ["watch", "folder"]},
	"garrett_ames": {"height": 1.80, "build": 1.0, "skin": "skin_mid", "hair": "hair_ink",
		"top": "paint_grey", "bottom": "concrete", "shoes": "ink",
		"accessories": ["charter", "badge"]},
}

## Street furniture, civic props and narrative props as compound part lists.
## Each part: size, at, tint, and kind (box, prism, sphere). This is the whole
## prop library; variants come from data rather than bespoke meshes.
const PROPS := {
	"streetlight": {"family": "prop", "budget": 260, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.22, 5.4, 0.22), "at": Vector3(0, 2.7, 0), "tint": "ink"},
		{"kind": "box", "size": Vector3(1.5, 0.16, 0.16), "at": Vector3(0.65, 5.35, 0), "tint": "ink"},
		{"kind": "box", "size": Vector3(0.5, 0.22, 0.3), "at": Vector3(1.3, 5.2, 0), "tint": "print_yellow"}]},
	"utility_pole": {"family": "prop", "budget": 200, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.26, 8.0, 0.26), "at": Vector3(0, 4.0, 0), "tint": "hair_brown"},
		{"kind": "box", "size": Vector3(2.2, 0.14, 0.14), "at": Vector3(0, 7.2, 0), "tint": "hair_brown"}]},
	"traffic_signal": {"family": "prop", "budget": 320, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.2, 4.4, 0.2), "at": Vector3(0, 2.2, 0), "tint": "ink"},
		{"kind": "box", "size": Vector3(0.34, 1.0, 0.32), "at": Vector3(0, 4.0, 0.2), "tint": "ink"},
		{"kind": "box", "size": Vector3(0.2, 0.2, 0.1), "at": Vector3(0, 4.3, 0.4), "tint": "print_red"},
		{"kind": "box", "size": Vector3(0.2, 0.2, 0.1), "at": Vector3(0, 4.0, 0.4), "tint": "print_yellow"},
		{"kind": "box", "size": Vector3(0.2, 0.2, 0.1), "at": Vector3(0, 3.7, 0.4), "tint": "mint"}]},
	"stop_sign": {"family": "prop", "budget": 120, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.08, 2.4, 0.08), "at": Vector3(0, 1.2, 0), "tint": "metal"},
		{"kind": "box", "size": Vector3(0.62, 0.62, 0.05), "at": Vector3(0, 2.4, 0), "tint": "print_red"}]},
	"parking_sign": {"family": "prop", "budget": 110, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.06, 2.3, 0.06), "at": Vector3(0, 1.15, 0), "tint": "metal"},
		{"kind": "box", "size": Vector3(0.42, 0.6, 0.04), "at": Vector3(0, 2.2, 0), "tint": "paper"}]},
	"street_name_sign": {"family": "prop", "budget": 130, "collision": false, "parts": [
		{"kind": "prism", "size": Vector3(0.07, 2.6, 0.07), "at": Vector3(0, 1.3, 0), "tint": "metal"},
		{"kind": "box", "size": Vector3(0.9, 0.18, 0.04), "at": Vector3(0.3, 2.5, 0), "tint": "print_blue"}]},
	"crosswalk_marker": {"family": "prop", "budget": 60, "collision": false, "parts": [
		{"kind": "box", "size": Vector3(0.6, 0.02, 2.4), "at": Vector3(0, 0.01, 0), "tint": "paper"}]},
	"bench": {"family": "prop", "budget": 200, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(1.8, 0.1, 0.5), "at": Vector3(0, 0.45, 0), "tint": "hair_brown"},
		{"kind": "box", "size": Vector3(1.8, 0.5, 0.08), "at": Vector3(0, 0.75, -0.2), "tint": "hair_brown"},
		{"kind": "prism", "size": Vector3(0.1, 0.45, 0.4), "at": Vector3(-0.7, 0.22, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.1, 0.45, 0.4), "at": Vector3(0.7, 0.22, 0), "tint": "ink"}]},
	"bike_rack": {"family": "prop", "budget": 120, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.06, 0.9, 0.06), "at": Vector3(-0.5, 0.45, 0), "tint": "metal"},
		{"kind": "prism", "size": Vector3(0.06, 0.9, 0.06), "at": Vector3(0.5, 0.45, 0), "tint": "metal"},
		{"kind": "box", "size": Vector3(1.1, 0.06, 0.06), "at": Vector3(0, 0.9, 0), "tint": "metal"}]},
	"trash_can": {"family": "prop", "budget": 110, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.5, 0.9, 0.5), "at": Vector3(0, 0.45, 0), "tint": "paint_grey"},
		{"kind": "prism", "size": Vector3(0.56, 0.08, 0.56), "at": Vector3(0, 0.94, 0), "tint": "ink"}]},
	"recycling_bin": {"family": "prop", "budget": 110, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.55, 1.0, 0.5), "at": Vector3(0, 0.5, 0), "tint": "print_blue"},
		{"kind": "box", "size": Vector3(0.6, 0.06, 0.55), "at": Vector3(0, 1.03, 0), "tint": "ink"}]},
	"mailbox": {"family": "prop", "budget": 120, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.1, 1.0, 0.1), "at": Vector3(0, 0.5, 0), "tint": "hair_brown"},
		{"kind": "box", "size": Vector3(0.4, 0.3, 0.55), "at": Vector3(0, 1.15, 0), "tint": "print_blue"}]},
	"fire_hydrant": {"family": "prop", "budget": 130, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.24, 0.62, 0.24), "at": Vector3(0, 0.31, 0), "tint": "print_red"},
		{"kind": "prism", "size": Vector3(0.34, 0.12, 0.34), "at": Vector3(0, 0.62, 0), "tint": "print_red"}]},
	"porch_railing": {"family": "prop", "budget": 150, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(2.4, 0.08, 0.08), "at": Vector3(0, 1.0, 0), "tint": "paper"},
		{"kind": "prism", "size": Vector3(0.07, 1.0, 0.07), "at": Vector3(-1.1, 0.5, 0), "tint": "paper"},
		{"kind": "prism", "size": Vector3(0.07, 1.0, 0.07), "at": Vector3(1.1, 0.5, 0), "tint": "paper"}]},
	"fence_module": {"family": "prop", "budget": 220, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(2.4, 0.07, 0.05), "at": Vector3(0, 1.3, 0), "tint": "ink"},
		{"kind": "box", "size": Vector3(2.4, 0.07, 0.05), "at": Vector3(0, 0.4, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.06, 1.5, 0.06), "at": Vector3(-1.15, 0.75, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.06, 1.5, 0.06), "at": Vector3(0, 0.75, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.06, 1.5, 0.06), "at": Vector3(1.15, 0.75, 0), "tint": "ink"}]},
	"bollard": {"family": "prop", "budget": 120, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.18, 0.95, 0.18), "at": Vector3(0, 0.47, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.22, 0.07, 0.22), "at": Vector3(0, 0.97, 0), "tint": "print_yellow"}]},
	"retaining_wall": {"family": "prop", "budget": 90, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(3.0, 0.9, 0.5), "at": Vector3(0, 0.45, 0), "tint": "concrete"},
		{"kind": "box", "size": Vector3(3.1, 0.1, 0.55), "at": Vector3(0, 0.95, 0), "tint": "siding"}]},
	"residential_stairs": {"family": "prop", "budget": 240, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(1.4, 0.18, 0.34), "at": Vector3(0, 0.09, 0.0), "tint": "concrete"},
		{"kind": "box", "size": Vector3(1.4, 0.18, 0.34), "at": Vector3(0, 0.27, 0.34), "tint": "concrete"},
		{"kind": "box", "size": Vector3(1.4, 0.18, 0.34), "at": Vector3(0, 0.45, 0.68), "tint": "concrete"},
		{"kind": "box", "size": Vector3(1.4, 0.18, 0.34), "at": Vector3(0, 0.63, 1.02), "tint": "concrete"}]},
	"planter": {"family": "prop", "budget": 200, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.8, 0.5, 0.8), "at": Vector3(0, 0.25, 0), "tint": "brick"},
		{"kind": "box", "size": Vector3(0.7, 0.08, 0.7), "at": Vector3(0, 0.5, 0), "tint": "hair_brown"},
		{"kind": "sphere", "size": Vector3(0.5, 0.35, 0.5), "at": Vector3(0, 0.7, 0), "tint": "foliage"}]},
	"traffic_cone": {"family": "prop", "budget": 120, "collision": false, "parts": [
		{"kind": "prism", "size": Vector3(0.34, 0.06, 0.34), "at": Vector3(0, 0.03, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.16, 0.6, 0.16), "at": Vector3(0, 0.33, 0), "tint": "print_red"}]},
	"barricade": {"family": "prop", "budget": 160, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(2.0, 0.24, 0.08), "at": Vector3(0, 0.9, 0), "tint": "print_yellow"},
		{"kind": "box", "size": Vector3(2.0, 0.24, 0.08), "at": Vector3(0, 0.55, 0), "tint": "paper"},
		{"kind": "prism", "size": Vector3(0.08, 1.05, 0.4), "at": Vector3(-0.9, 0.52, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.08, 1.05, 0.4), "at": Vector3(0.9, 0.52, 0), "tint": "ink"}]},
	"loading_sign": {"family": "prop", "budget": 110, "collision": false, "parts": [
		{"kind": "prism", "size": Vector3(0.06, 2.2, 0.06), "at": Vector3(0, 1.1, 0), "tint": "metal"},
		{"kind": "box", "size": Vector3(0.5, 0.7, 0.04), "at": Vector3(0, 2.1, 0), "tint": "paper"}]},
	"cafe_table": {"family": "prop", "budget": 140, "collision": true, "parts": [
		{"kind": "prism", "size": Vector3(0.06, 0.72, 0.06), "at": Vector3(0, 0.36, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.7, 0.05, 0.7), "at": Vector3(0, 0.74, 0), "tint": "paper"}]},
	"cafe_chair": {"family": "prop", "budget": 130, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.4, 0.05, 0.4), "at": Vector3(0, 0.45, 0), "tint": "print_blue"},
		{"kind": "box", "size": Vector3(0.4, 0.45, 0.05), "at": Vector3(0, 0.68, -0.18), "tint": "print_blue"},
		{"kind": "prism", "size": Vector3(0.05, 0.45, 0.05), "at": Vector3(-0.16, 0.22, 0.16), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.05, 0.45, 0.05), "at": Vector3(0.16, 0.22, 0.16), "tint": "ink"}]},
	"utility_cabinet": {"family": "prop", "budget": 140, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.8, 1.3, 0.5), "at": Vector3(0, 0.65, 0), "tint": "siding"},
		{"kind": "box", "size": Vector3(0.7, 0.06, 0.52), "at": Vector3(0, 1.0, 0.01), "tint": "ink"}]},
	"clipboard": {"family": "civic", "budget": 50, "collision": false, "parts": [
		{"kind": "box", "size": Vector3(0.24, 0.32, 0.02), "at": Vector3(0, 0.16, 0), "tint": "hair_brown"},
		{"kind": "box", "size": Vector3(0.2, 0.26, 0.01), "at": Vector3(0, 0.16, 0.015), "tint": "paper"},
		{"kind": "box", "size": Vector3(0.08, 0.03, 0.03), "at": Vector3(0, 0.3, 0), "tint": "metal"}]},
	"lanyard": {"family": "civic", "budget": 40, "collision": false, "parts": [
		{"kind": "box", "size": Vector3(0.03, 0.5, 0.01), "at": Vector3(0, 0.25, 0), "tint": "print_blue"},
		{"kind": "box", "size": Vector3(0.12, 0.16, 0.01), "at": Vector3(0, 0.42, 0.02), "tint": "paper"}]},
	"permit_folder": {"family": "civic", "budget": 45, "collision": false, "parts": [
		{"kind": "box", "size": Vector3(0.26, 0.34, 0.03), "at": Vector3(0, 0.17, 0), "tint": "print_yellow"},
		{"kind": "box", "size": Vector3(0.2, 0.06, 0.035), "at": Vector3(0, 0.28, 0), "tint": "paper"}]},
	"official_stamp": {"family": "civic", "budget": 80, "collision": false, "parts": [
		{"kind": "prism", "size": Vector3(0.1, 0.16, 0.1), "at": Vector3(0, 0.08, 0), "tint": "hair_brown"},
		{"kind": "box", "size": Vector3(0.2, 0.06, 0.2), "at": Vector3(0, 0.03, 0), "tint": "stamp"}]},
	"folding_table": {"family": "civic", "budget": 140, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(1.6, 0.06, 0.7), "at": Vector3(0, 0.74, 0), "tint": "paper"},
		{"kind": "prism", "size": Vector3(0.07, 0.74, 0.07), "at": Vector3(-0.7, 0.37, 0.28), "tint": "metal"},
		{"kind": "prism", "size": Vector3(0.07, 0.74, 0.07), "at": Vector3(0.7, 0.37, -0.28), "tint": "metal"}]},
	"folding_chair": {"family": "civic", "budget": 80, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.42, 0.05, 0.42), "at": Vector3(0, 0.45, 0), "tint": "metal"},
		{"kind": "box", "size": Vector3(0.42, 0.4, 0.05), "at": Vector3(0, 0.68, -0.2), "tint": "metal"}]},
	"comment_microphone": {"family": "civic", "budget": 180, "collision": false, "parts": [
		{"kind": "prism", "size": Vector3(0.05, 1.1, 0.05), "at": Vector3(0, 0.55, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.14, 0.2, 0.14), "at": Vector3(0, 1.15, 0), "tint": "metal"},
		{"kind": "prism", "size": Vector3(0.3, 0.04, 0.3), "at": Vector3(0, 0.02, 0), "tint": "ink"}]},
	"hearing_podium": {"family": "civic", "budget": 110, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.9, 1.05, 0.6), "at": Vector3(0, 0.52, 0), "tint": "hair_brown"},
		{"kind": "box", "size": Vector3(1.0, 0.06, 0.7), "at": Vector3(0, 1.06, 0), "tint": "ink"}]},
	"notice_board": {"family": "civic", "budget": 130, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(1.6, 1.0, 0.08), "at": Vector3(0, 1.6, 0), "tint": "print_blue"},
		{"kind": "box", "size": Vector3(1.3, 0.7, 0.02), "at": Vector3(0, 1.6, 0.05), "tint": "paper"},
		{"kind": "prism", "size": Vector3(0.08, 1.2, 0.08), "at": Vector3(-0.6, 0.6, 0), "tint": "hair_brown"},
		{"kind": "prism", "size": Vector3(0.08, 1.2, 0.08), "at": Vector3(0.6, 0.6, 0), "tint": "hair_brown"}]},
	"waiver_sign": {"family": "civic", "budget": 100, "collision": false, "parts": [
		{"kind": "prism", "size": Vector3(0.06, 1.6, 0.06), "at": Vector3(0, 0.8, 0), "tint": "metal"},
		{"kind": "box", "size": Vector3(0.7, 0.5, 0.03), "at": Vector3(0, 1.6, 0), "tint": "print_yellow"}]},
	"compromise_map": {"family": "civic", "budget": 160, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(1.9, 1.2, 0.1), "at": Vector3(0, 1.7, 0), "tint": "paper"},
		{"kind": "box", "size": Vector3(1.7, 1.0, 0.02), "at": Vector3(0, 1.7, 0.06), "tint": "mint"},
		{"kind": "prism", "size": Vector3(0.09, 1.4, 0.09), "at": Vector3(-0.8, 0.7, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.09, 1.4, 0.09), "at": Vector3(0.8, 0.7, 0), "tint": "ink"}]},
	"ballot_display": {"family": "civic", "budget": 120, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.8, 1.2, 0.4), "at": Vector3(0, 0.6, 0), "tint": "ink"},
		{"kind": "box", "size": Vector3(0.6, 0.5, 0.04), "at": Vector3(0, 0.9, 0.21), "tint": "paper"}]},
	"assessment_binder": {"family": "civic", "budget": 60, "collision": false, "parts": [
		{"kind": "box", "size": Vector3(0.3, 0.4, 0.08), "at": Vector3(0, 0.2, 0), "tint": "ink"},
		{"kind": "box", "size": Vector3(0.28, 0.38, 0.02), "at": Vector3(0, 0.2, 0.05), "tint": "paper"}]},
	"impact_statement": {"family": "civic", "budget": 90, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.6, 0.9, 0.3), "at": Vector3(0, 0.45, 0), "tint": "print_blue"},
		{"kind": "box", "size": Vector3(0.5, 0.06, 0.32), "at": Vector3(0, 0.6, 0), "tint": "paper"}]},
	"donor_signage": {"family": "civic", "budget": 160, "collision": false, "parts": [
		{"kind": "box", "size": Vector3(2.2, 1.1, 0.08), "at": Vector3(0, 1.8, 0), "tint": "gold"},
		{"kind": "box", "size": Vector3(2.0, 0.9, 0.02), "at": Vector3(0, 1.8, 0.05), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.1, 1.3, 0.1), "at": Vector3(-0.9, 0.65, 0), "tint": "hair_brown"},
		{"kind": "prism", "size": Vector3(0.1, 1.3, 0.1), "at": Vector3(0.9, 0.65, 0), "tint": "hair_brown"}]},
	"festival_tent": {"family": "civic", "budget": 260, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(3.4, 0.12, 3.4), "at": Vector3(0, 2.4, 0), "tint": "print_red"},
		{"kind": "prism", "size": Vector3(0.09, 2.4, 0.09), "at": Vector3(-1.5, 1.2, -1.5), "tint": "metal"},
		{"kind": "prism", "size": Vector3(0.09, 2.4, 0.09), "at": Vector3(1.5, 1.2, -1.5), "tint": "metal"},
		{"kind": "prism", "size": Vector3(0.09, 2.4, 0.09), "at": Vector3(-1.5, 1.2, 1.5), "tint": "metal"},
		{"kind": "prism", "size": Vector3(0.09, 2.4, 0.09), "at": Vector3(1.5, 1.2, 1.5), "tint": "metal"}]},
	"portable_barrier": {"family": "civic", "budget": 150, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(2.0, 0.1, 0.08), "at": Vector3(0, 1.0, 0), "tint": "print_blue"},
		{"kind": "box", "size": Vector3(2.0, 0.1, 0.08), "at": Vector3(0, 0.6, 0), "tint": "print_blue"},
		{"kind": "prism", "size": Vector3(0.1, 1.1, 0.4), "at": Vector3(-0.9, 0.55, 0), "tint": "metal"},
		{"kind": "prism", "size": Vector3(0.1, 1.1, 0.4), "at": Vector3(0.9, 0.55, 0), "tint": "metal"}]},
	"vending_machine": {"family": "civic", "budget": 190, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(1.0, 1.9, 0.8), "at": Vector3(0, 0.95, 0), "tint": "clinic"},
		{"kind": "box", "size": Vector3(0.7, 0.9, 0.05), "at": Vector3(0, 1.25, 0.42), "tint": "glass"},
		{"kind": "box", "size": Vector3(0.24, 0.3, 0.06), "at": Vector3(0.3, 0.55, 0.43), "tint": "ink"},
		{"kind": "box", "size": Vector3(0.5, 0.12, 0.02), "at": Vector3(0, 1.8, 0.42), "tint": "print_red"}]},
	"raft": {"family": "civic", "budget": 210, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(2.6, 0.3, 4.2), "at": Vector3(0, 0.3, 0), "tint": "print_yellow"},
		{"kind": "prism", "size": Vector3(0.5, 0.5, 4.2), "at": Vector3(-1.4, 0.35, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.5, 0.5, 4.2), "at": Vector3(1.4, 0.35, 0), "tint": "ink"}]},
	"jump_start_cables": {"family": "civic", "budget": 70, "collision": false, "parts": [
		{"kind": "box", "size": Vector3(0.9, 0.04, 0.04), "at": Vector3(0, 0.02, 0), "tint": "print_red"},
		{"kind": "box", "size": Vector3(0.9, 0.04, 0.04), "at": Vector3(0, 0.08, 0), "tint": "ink"},
		{"kind": "box", "size": Vector3(0.1, 0.1, 0.06), "at": Vector3(-0.48, 0.02, 0), "tint": "metal"},
		{"kind": "box", "size": Vector3(0.1, 0.1, 0.06), "at": Vector3(0.48, 0.08, 0), "tint": "metal"}]},
	"civic_work_kit": {"family": "civic", "budget": 120, "collision": true, "parts": [
		{"kind": "box", "size": Vector3(0.6, 0.3, 0.35), "at": Vector3(0, 0.15, 0), "tint": "print_red"},
		{"kind": "box", "size": Vector3(0.5, 0.06, 0.3), "at": Vector3(0, 0.33, 0), "tint": "ink"},
		{"kind": "prism", "size": Vector3(0.04, 0.3, 0.04), "at": Vector3(0.2, 0.5, 0), "tint": "metal"}]},
}

const VEGETATION := {
	"street_tree_summer": {"family": "vegetation", "budget": 360, "collision": true, "season": "summer",
		"trunk": 4.2, "canopy": 5.4, "tint": "foliage"},
	"street_tree_autumn": {"family": "vegetation", "budget": 360, "collision": true, "season": "autumn",
		"trunk": 4.2, "canopy": 5.4, "tint": "foliage_dry"},
	"street_tree_winter": {"family": "vegetation", "budget": 280, "collision": true, "season": "winter",
		"trunk": 4.2, "canopy": 2.0, "tint": "hair_brown"},
	"residential_tree": {"family": "vegetation", "budget": 360, "collision": true, "season": "summer",
		"trunk": 2.6, "canopy": 3.2, "tint": "foliage"},
	"shrub": {"family": "vegetation", "budget": 160, "collision": false, "season": "summer",
		"trunk": 0.0, "canopy": 1.2, "tint": "foliage"},
	"grass_patch": {"family": "vegetation", "budget": 160, "collision": false, "season": "summer",
		"trunk": 0.0, "canopy": 0.6, "tint": "foliage"},
	"ivy_patch": {"family": "vegetation", "budget": 160, "collision": false, "season": "summer",
		"trunk": 0.0, "canopy": 0.4, "tint": "foliage_dry"},
	"flower_bed": {"family": "vegetation", "budget": 160, "collision": false, "season": "spring",
		"trunk": 0.0, "canopy": 0.8, "tint": "print_yellow"},
}

const SKELETON_POSES := ["standing", "seated", "meeting", "festival"]
const SKELETON_COSTUMES := ["plain", "safety_vest", "rain_gear", "office"]

const PEDESTRIAN_PRESETS := ["vcu_student", "municipal", "office", "cyclist", "festival",
	"resident", "construction", "brewery", "tourist"]


static func catalog() -> Array:
	var entries: Array = []
	for id in VEHICLES:
		entries.append(_entry(String(id), VEHICLES[id], "vehicle"))
	for id in CAST:
		entries.append(_entry(String(id), CAST[id], "character"))
	for id in PROPS:
		entries.append(_entry(String(id), PROPS[id], String(PROPS[id].get("family", "prop"))))
	for id in VEGETATION:
		entries.append(_entry(String(id), VEGETATION[id], "vegetation"))
	for pose in SKELETON_POSES:
		entries.append({"id": "skeleton_" + pose, "family": "skeleton", "budget": 520,
			"collision": pose != "standing", "dimensions": Vector3(1.6, 2.9, 0.9),
			"license": LICENSE, "regeneration": REGENERATE})
	for preset in PEDESTRIAN_PRESETS:
		entries.append({"id": "pedestrian_" + preset, "family": "pedestrian", "budget": 320,
			"collision": false, "dimensions": Vector3(0.6, 1.8, 0.4),
			"license": LICENSE, "regeneration": REGENERATE})
	entries.append({"id": "material_chart", "family": "material", "budget": 400,
		"collision": false, "dimensions": Vector3(4.0, 1.0, 0.1),
		"license": LICENSE, "regeneration": REGENERATE})
	entries.sort_custom(func(a, b): return String(a["id"]) < String(b["id"]))
	return entries


static func _entry(id: String, spec: Dictionary, family: String) -> Dictionary:
	var dimensions: Vector3 = spec.get("dims", Vector3(0.8, 1.8, 0.6))
	return {"id": id, "family": family,
		"budget": int(spec.get("budget", 300)), "collision": bool(spec.get("collision", false)),
		"dimensions": dimensions, "license": LICENSE, "regeneration": REGENERATE}


static func palette_ids() -> Array:
	var ids: Array = PALETTE.keys()
	ids.sort()
	return ids


static func family_of(id: String) -> String:
	if VEHICLES.has(id):
		return "vehicle"
	if CAST.has(id):
		return "character"
	if PROPS.has(id):
		return "prop"
	if VEGETATION.has(id):
		return "vegetation"
	if id.begins_with("skeleton_"):
		return "skeleton"
	if id.begins_with("pedestrian_"):
		return "pedestrian"
	return "material"


static func build(id: String) -> Node3D:
	if VEHICLES.has(id):
		return _build_vehicle(id, VEHICLES[id])
	if CAST.has(id):
		return _build_character(id, CAST[id])
	if PROPS.has(id):
		return _compound(id, PROPS[id]["parts"], bool(PROPS[id].get("collision", false)),
			PALETTE.get(String(PROPS[id]["parts"][0]["tint"]), Color.WHITE))
	if VEGETATION.has(id):
		return _build_vegetation(id, VEGETATION[id])
	if id.begins_with("skeleton_"):
		return _build_skeleton(id.trim_prefix("skeleton_"))
	if id.begins_with("pedestrian_"):
		return build_pedestrian(id.trim_prefix("pedestrian_"), id.hash())
	if id == "material_chart":
		return _build_material_chart()
	var empty := Node3D.new()
	empty.name = "Unknown"
	return empty


static func _material(tint: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = PALETTE.get(tint, Color.MAGENTA)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.roughness = 1.0
	return mat


static func _mesh_node(kind: String, size: Vector3, at: Vector3, tint: String, part_name: String) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = part_name
	if kind == "prism":
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = size.x * 0.5
		cylinder.bottom_radius = size.z * 0.5
		cylinder.height = size.y
		cylinder.radial_segments = 8
		cylinder.rings = 1
		instance.mesh = cylinder
	elif kind == "sphere":
		var sphere := SphereMesh.new()
		sphere.radius = maxf(0.05, size.x * 0.5)
		sphere.height = size.y
		sphere.radial_segments = 10
		sphere.rings = 6
		instance.mesh = sphere
	else:
		var box := BoxMesh.new()
		box.size = size
		instance.mesh = box
	instance.position = at
	instance.material_override = _material(tint)
	return instance


static func _compound(id: String, parts: Array, collision: bool, _fallback: Color) -> Node3D:
	var root := Node3D.new()
	root.name = id.to_pascal_case()
	var index := 0
	var bounds := AABB()
	var first := true
	for part in parts:
		if not part is Dictionary:
			continue
		var size: Vector3 = part.get("size", Vector3.ONE)
		var at: Vector3 = part.get("at", Vector3.ZERO)
		var node := _mesh_node(String(part.get("kind", "box")), size, at,
			String(part.get("tint", "paper")), "%s_%d" % [String(part.get("name", "Part")), index])
		root.add_child(node)
		var part_box := AABB(at - size * 0.5, size)
		bounds = part_box if first else bounds.merge(part_box)
		first = false
		index += 1
	if collision:
		_add_collision(root, bounds.size, bounds.get_center())
	return root


static func _add_collision(root: Node3D, size: Vector3, center: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = "Collision"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(0.05, size.x), maxf(0.05, size.y), maxf(0.05, size.z))
	shape.shape = box
	shape.position = center
	body.add_child(shape)
	root.add_child(body)


static func _build_vehicle(id: String, spec: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = id.to_pascal_case()
	var dims: Vector3 = spec["dims"]
	var paint := String(spec.get("paint", "paper"))
	var trim := String(spec.get("trim", "ink"))
	var style := String(spec.get("style", "sedan"))
	var wheel_radius := 0.32
	var ground := wheel_radius
	var body_height := dims.y - wheel_radius * 1.4
	var chassis_size := Vector3(dims.x, body_height * 0.55, dims.z)
	root.add_child(_mesh_node("box", chassis_size, Vector3(0.0, ground + body_height * 0.28, 0.0),
		paint, "Chassis"))
	if style == "box_truck" or style == "van":
		root.add_child(_mesh_node("box", Vector3(dims.x, body_height, dims.z * 0.72),
			Vector3(0.0, ground + body_height * 0.5, -dims.z * 0.1), paint, "CargoBox"))
	elif float(spec.get("cab", 0.0)) > 0.0:
		var cab_length := minf(float(spec["cab"]), dims.z * 0.55)
		root.add_child(_mesh_node("box", Vector3(dims.x * 0.94, body_height * 0.85, cab_length),
			Vector3(0.0, ground + body_height * 0.95, dims.z * 0.5 - cab_length * 0.55),
			paint, "Cab"))
		root.add_child(_mesh_node("box", Vector3(dims.x * 0.80, body_height * 0.42, 0.06),
			Vector3(0.0, ground + body_height * 1.10,
				dims.z * 0.5 - cab_length * 0.95), "glass", "Windshield"))
		root.add_child(_mesh_node("box", Vector3(dims.x * 0.10, body_height * 0.45, cab_length * 0.8),
			Vector3(-dims.x * 0.47, ground + body_height * 1.02,
				dims.z * 0.5 - cab_length * 0.55), "glass", "SideGlassL"))
		root.add_child(_mesh_node("box", Vector3(dims.x * 0.10, body_height * 0.45, cab_length * 0.8),
			Vector3(dims.x * 0.47, ground + body_height * 1.02,
				dims.z * 0.5 - cab_length * 0.55), "glass", "SideGlassR"))
	if bool(spec.get("bed", false)):
		var bed_length := dims.z * 0.44
		root.add_child(_mesh_node("box", Vector3(dims.x * 0.96, 0.12, bed_length),
			Vector3(0.0, ground + body_height * 0.52, -dims.z * 0.26), trim, "BedFloor"))
		root.add_child(_mesh_node("box", Vector3(0.08, 0.34, bed_length),
			Vector3(-dims.x * 0.46, ground + body_height * 0.66, -dims.z * 0.26), trim, "BedWallL"))
		root.add_child(_mesh_node("box", Vector3(0.08, 0.34, bed_length),
			Vector3(dims.x * 0.46, ground + body_height * 0.66, -dims.z * 0.26), trim, "BedWallR"))
	var wheel_positions := _wheel_positions(dims, int(spec.get("wheels", 4)))
	var index := 0
	for position in wheel_positions:
		var label: String = ["FL", "FR", "RL", "RR"][mini(index, 3)]
		var wheel := _mesh_node("prism", Vector3(wheel_radius * 2.0, 0.22, wheel_radius * 2.0),
			Vector3(float(position[0]), wheel_radius, float(position[1])), "ink", "Wheel_" + String(label))
		wheel.rotation.z = PI * 0.5
		root.add_child(wheel)
		index += 1
	if bool(spec.get("markers", false)):
		root.add_child(_mesh_node("box", Vector3(0.3, 0.3, 0.3),
			Vector3(-dims.x * 0.28, ground + body_height * 0.9, dims.z * 0.16), "stamp", "DriverMarker"))
		root.add_child(_mesh_node("box", Vector3(0.2, 0.2, 0.2),
			Vector3(dims.x * 0.42, ground + body_height * 0.42, dims.z * 0.10), "gold", "DoorMarker"))
		root.add_child(_mesh_node("box", Vector3(0.2, 0.2, 0.2),
			Vector3(-dims.x * 0.30, ground + body_height * 0.55, -dims.z * 0.34), "mint", "CargoPointA"))
		root.add_child(_mesh_node("box", Vector3(0.2, 0.2, 0.2),
			Vector3(dims.x * 0.30, ground + body_height * 0.55, -dims.z * 0.34), "mint", "CargoPointB"))
	if bool(spec.get("collision", false)):
		_add_collision(root, dims, Vector3(0.0, dims.y * 0.5, 0.0))
	return root


static func _wheel_positions(dims: Vector3, count: int) -> Array:
	var half_width := dims.x * 0.5 - 0.10
	var front := dims.z * 0.34
	var rear := -dims.z * 0.34
	if count <= 2:
		return [Vector2(0.0, front), Vector2(0.0, rear)]
	if count == 3:
		return [Vector2(-half_width, front), Vector2(-half_width, rear), Vector2(half_width, rear)]
	return [Vector2(-half_width, front), Vector2(half_width, front),
		Vector2(-half_width, rear), Vector2(half_width, rear)]


static func _build_character(id: String, spec: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = id.to_pascal_case()
	var scale_build := float(spec.get("build", 1.0))
	var height := float(spec.get("height", 1.75))
	var leg := height * 0.45
	var torso := height * 0.34
	var head := height * 0.13
	var depth := 0.22 * scale_build
	root.add_child(_mesh_node("box", Vector3(0.16, leg, 0.16),
		Vector3(-0.09, leg * 0.5, 0.0), String(spec["bottom"]), "LegL"))
	root.add_child(_mesh_node("box", Vector3(0.16, leg, 0.16),
		Vector3(0.09, leg * 0.5, 0.0), String(spec["bottom"]), "LegR"))
	root.add_child(_mesh_node("box", Vector3(0.34 * scale_build, torso, depth),
		Vector3(0.0, leg + torso * 0.5, 0.0), String(spec["top"]), "Torso"))
	root.add_child(_mesh_node("box", Vector3(0.10, torso * 0.9, 0.10),
		Vector3(-0.22 * scale_build, leg + torso * 0.45, 0.0), String(spec["top"]), "ArmL"))
	root.add_child(_mesh_node("box", Vector3(0.10, torso * 0.9, 0.10),
		Vector3(0.22 * scale_build, leg + torso * 0.45, 0.0), String(spec["top"]), "ArmR"))
	root.add_child(_mesh_node("sphere", Vector3(head * 0.9, head, head * 0.9),
		Vector3(0.0, leg + torso + head * 0.5, 0.0), String(spec["skin"]), "Head"))
	root.add_child(_mesh_node("box", Vector3(head * 0.92, head * 0.32, head * 0.92),
		Vector3(0.0, leg + torso + head * 0.92, -0.02), String(spec["hair"]), "Hair"))
	root.add_child(_mesh_node("box", Vector3(0.14, 0.08, 0.26),
		Vector3(-0.09, 0.04, 0.03), String(spec["shoes"]), "ShoeL"))
	root.add_child(_mesh_node("box", Vector3(0.14, 0.08, 0.26),
		Vector3(0.09, 0.04, 0.03), String(spec["shoes"]), "ShoeR"))
	for accessory in spec.get("accessories", []):
		_add_accessory(root, String(accessory), leg + torso, depth)
	_add_collision(root, Vector3(0.7, height, 0.45), Vector3(0.0, height * 0.5, 0.0))
	return root


static func _add_accessory(root: Node3D, accessory: String, torso_top: float, depth: float) -> void:
	match accessory:
		"lanyard":
			root.add_child(_mesh_node("box", Vector3(0.03, torso_top * 0.5, 0.01),
				Vector3(0.0, torso_top * 0.7, depth * 0.55), "print_blue", "Lanyard"))
		"clipboard":
			root.add_child(_mesh_node("box", Vector3(0.24, 0.32, 0.02),
				Vector3(0.26, torso_top * 0.55, depth * 0.4), "paper", "Clipboard"))
		"bag":
			root.add_child(_mesh_node("box", Vector3(0.22, 0.26, 0.12),
				Vector3(-0.3, torso_top * 0.45, 0.0), "fabric", "Bag"))
		"phone":
			root.add_child(_mesh_node("box", Vector3(0.07, 0.13, 0.02),
				Vector3(0.24, torso_top * 0.5, depth * 0.6), "ink", "Phone"))
		"tools":
			root.add_child(_mesh_node("box", Vector3(0.26, 0.12, 0.12),
				Vector3(-0.3, torso_top * 0.3, 0.0), "stamp", "Toolkit"))
		"hat":
			root.add_child(_mesh_node("prism", Vector3(0.36, 0.1, 0.36),
				Vector3(0.0, torso_top + 0.2, 0.0), "print_yellow", "HardHat"))
		"glasses":
			root.add_child(_mesh_node("box", Vector3(0.2, 0.03, 0.03),
				Vector3(0.0, torso_top + 0.1, depth * 0.55), "ink", "Glasses"))
		"gavel":
			root.add_child(_mesh_node("box", Vector3(0.16, 0.05, 0.05),
				Vector3(0.26, torso_top * 0.5, depth * 0.4), "hair_brown", "Gavel"))
		"watch":
			root.add_child(_mesh_node("box", Vector3(0.05, 0.05, 0.05),
				Vector3(0.24, torso_top * 0.55, depth * 0.5), "gold", "Watch"))
		"folder":
			root.add_child(_mesh_node("box", Vector3(0.22, 0.3, 0.03),
				Vector3(0.28, torso_top * 0.45, depth * 0.4), "print_yellow", "Folder"))
		"charter":
			root.add_child(_mesh_node("box", Vector3(0.24, 0.32, 0.04),
				Vector3(0.27, torso_top * 0.5, depth * 0.4), "print_blue", "Charter"))
		"badge":
			root.add_child(_mesh_node("box", Vector3(0.08, 0.1, 0.02),
				Vector3(-0.12, torso_top * 0.6, depth * 0.6), "gold", "Badge"))
		"parcel":
			root.add_child(_mesh_node("box", Vector3(0.3, 0.22, 0.24),
				Vector3(0.28, torso_top * 0.3, 0.0), "paper", "Parcel"))
		_:
			pass


## Pedestrian appearance generator. Every category is clothing and activity, not
## a demographic claim; all combinations are built from the same shared parts.
static func build_pedestrian(preset: String, seed_value: int) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var root := Node3D.new()
	root.name = "Pedestrian_" + preset
	var palette_names: Array = ["print_red", "print_blue", "print_yellow", "fabric",
		"paint_green", "paint_grey", "paper", "mint"]
	var skin_names: Array = ["skin_light", "skin_mid", "skin_deep"]
	var hair_names: Array = ["hair_ink", "hair_brown", "hair_grey"]
	var top := String(palette_names[rng.randi_range(0, palette_names.size() - 1)])
	var bottom := String(palette_names[rng.randi_range(0, palette_names.size() - 1)])
	var skin := String(skin_names[rng.randi_range(0, skin_names.size() - 1)])
	var hair := String(hair_names[rng.randi_range(0, hair_names.size() - 1)])
	var height := rng.randf_range(1.55, 1.95)
	var build := rng.randf_range(0.88, 1.12)
	match preset:
		"cyclist":
			top = "print_yellow"
		"festival":
			top = "print_red"
		"construction":
			top = "print_yellow"
			hair = "print_yellow"
		"municipal":
			top = "paint_blue"
		"office":
			top = "paint_grey"
		"tourist":
			top = "paper"
		"brewery":
			top = "fabric"
		"resident":
			pass
		_:
			pass
	var leg := height * 0.45
	var torso := height * 0.34
	var head := height * 0.13
	root.add_child(_mesh_node("box", Vector3(0.15, leg, 0.15),
		Vector3(-0.08, leg * 0.5, 0.0), bottom, "LegL"))
	root.add_child(_mesh_node("box", Vector3(0.15, leg, 0.15),
		Vector3(0.08, leg * 0.5, 0.0), bottom, "LegR"))
	root.add_child(_mesh_node("box", Vector3(0.32 * build, torso, 0.2 * build),
		Vector3(0.0, leg + torso * 0.5, 0.0), top, "Torso"))
	root.add_child(_mesh_node("box", Vector3(0.09, torso * 0.85, 0.09),
		Vector3(-0.21 * build, leg + torso * 0.45, 0.0), top, "ArmL"))
	root.add_child(_mesh_node("box", Vector3(0.09, torso * 0.85, 0.09),
		Vector3(0.21 * build, leg + torso * 0.45, 0.0), top, "ArmR"))
	root.add_child(_mesh_node("sphere", Vector3(head * 0.88, head, head * 0.88),
		Vector3(0.0, leg + torso + head * 0.5, 0.0), skin, "Head"))
	root.add_child(_mesh_node("box", Vector3(head * 0.9, head * 0.3, head * 0.9),
		Vector3(0.0, leg + torso + head * 0.92, -0.02), hair, "Hair"))
	root.add_child(_mesh_node("box", Vector3(0.13, 0.07, 0.24),
		Vector3(-0.08, 0.035, 0.03), "ink", "ShoeL"))
	root.add_child(_mesh_node("box", Vector3(0.13, 0.07, 0.24),
		Vector3(0.08, 0.035, 0.03), "ink", "ShoeR"))
	if preset == "festival":
		root.add_child(_mesh_node("box", Vector3(0.3, 0.05, 0.05),
			Vector3(0.0, leg + torso + head * 1.1, 0.0), "print_blue", "FestivalBand"))
	if preset == "cyclist":
		root.add_child(_mesh_node("prism", Vector3(0.34, 0.12, 0.34),
			Vector3(0.0, leg + torso + head * 1.05, 0.0), "paper", "Helmet"))
	if preset == "municipal" or preset == "office":
		root.add_child(_mesh_node("box", Vector3(0.2, 0.26, 0.1),
			Vector3(-0.28, leg + torso * 0.4, 0.0), "fabric", "Bag"))
	if preset == "tourist":
		root.add_child(_mesh_node("box", Vector3(0.18, 0.2, 0.2),
			Vector3(0.26, leg + torso * 0.35, 0.0), "stamp", "Camera"))
	root.set_meta("preset", preset)
	return root


static func _build_skeleton(pose: String) -> Node3D:
	var parts: Array = [
		{"kind": "box", "size": Vector3(0.36, 0.5, 0.22), "at": Vector3(0, 1.5, 0), "tint": "paper"},
		{"kind": "sphere", "size": Vector3(0.32, 0.34, 0.32), "at": Vector3(0, 2.1, 0), "tint": "paper"},
		{"kind": "box", "size": Vector3(0.12, 0.9, 0.12), "at": Vector3(-0.12, 0.8, 0), "tint": "paper"},
		{"kind": "box", "size": Vector3(0.12, 0.9, 0.12), "at": Vector3(0.12, 0.8, 0), "tint": "paper"},
		{"kind": "box", "size": Vector3(0.08, 1.1, 0.08), "at": Vector3(-0.3, 1.4, 0), "tint": "paper"},
		{"kind": "box", "size": Vector3(0.08, 1.1, 0.08), "at": Vector3(0.3, 1.4, 0), "tint": "paper"},
		{"kind": "box", "size": Vector3(0.16, 0.16, 0.16), "at": Vector3(0, 1.72, 0.12), "tint": "paper"},
	]
	if pose == "seated" or pose == "meeting":
		parts[2] = {"kind": "box", "size": Vector3(0.12, 0.5, 0.5), "at": Vector3(-0.12, 0.55, 0.2), "tint": "paper"}
		parts[3] = {"kind": "box", "size": Vector3(0.12, 0.5, 0.5), "at": Vector3(0.12, 0.55, 0.2), "tint": "paper"}
		parts.append({"kind": "box", "size": Vector3(0.5, 0.08, 0.5), "at": Vector3(0, 0.5, 0.3), "tint": "print_blue"})
	if pose == "festival":
		parts.append({"kind": "box", "size": Vector3(0.42, 0.3, 0.1), "at": Vector3(0, 1.62, 0.14), "tint": "print_red"})
		parts.append({"kind": "box", "size": Vector3(0.1, 0.3, 0.1), "at": Vector3(0.3, 1.9, 0), "tint": "print_yellow"})
	var root := _compound("skeleton_" + pose, parts, pose != "standing", Color.WHITE)
	root.set_meta("pose", pose)
	root.set_meta("costumes", SKELETON_COSTUMES)
	return root


static func apply_costume(root: Node3D, costume: String) -> bool:
	if not root.has_meta("costumes"):
		return false
	var options: Array = root.get_meta("costumes")
	if not options.has(costume):
		return false
	if root.has_node("Costume"):
		root.get_node("Costume").queue_free()
	if costume == "plain":
		return true
	var parts: Array = []
	match costume:
		"safety_vest":
			parts = [{"kind": "box", "size": Vector3(0.4, 0.42, 0.26), "at": Vector3(0, 1.5, 0), "tint": "print_yellow"}]
		"rain_gear":
			parts = [{"kind": "box", "size": Vector3(0.42, 0.46, 0.28), "at": Vector3(0, 1.5, 0), "tint": "print_blue"}]
		"office":
			parts = [{"kind": "box", "size": Vector3(0.38, 0.14, 0.24), "at": Vector3(0, 1.62, 0.03), "tint": "fabric"},
				{"kind": "box", "size": Vector3(0.2, 0.26, 0.02), "at": Vector3(0.2, 1.4, 0.16), "tint": "paper"}]
		_:
			return false
	var layer := _compound("Costume", parts, false, Color.WHITE)
	root.add_child(layer)
	return true


static func _build_vegetation(id: String, spec: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = id.to_pascal_case()
	var trunk := float(spec.get("trunk", 0.0))
	var canopy := float(spec.get("canopy", 1.0))
	var tint := String(spec.get("tint", "foliage"))
	if trunk > 0.05:
		root.add_child(_mesh_node("prism", Vector3(0.24, trunk, 0.24),
			Vector3(0.0, trunk * 0.5, 0.0), "hair_brown", "Trunk"))
		root.add_child(_mesh_node("sphere", Vector3(canopy, canopy * 0.85, canopy),
			Vector3(0.0, trunk + canopy * 0.32, 0.0), tint, "Canopy"))
		if canopy >= 3.0:
			root.add_child(_mesh_node("sphere", Vector3(canopy * 0.7, canopy * 0.6, canopy * 0.7),
				Vector3(canopy * 0.28, trunk + canopy * 0.5, 0.0), tint, "CanopyB"))
	else:
		root.add_child(_mesh_node("sphere", Vector3(canopy, canopy * 0.7, canopy),
			Vector3(0.0, canopy * 0.35, 0.0), tint, "Canopy"))
	if bool(spec.get("collision", false)):
		_add_collision(root, Vector3(0.5, trunk if trunk > 0.05 else canopy, 0.5),
			Vector3(0.0, (trunk if trunk > 0.05 else canopy) * 0.5, 0.0))
	root.set_meta("season", String(spec.get("season", "summer")))
	return root


static func _build_material_chart() -> Node3D:
	var root := Node3D.new()
	root.name = "MaterialChart"
	var index := 0
	for tint in palette_ids():
		if index >= 26:
			break
		root.add_child(_mesh_node("box", Vector3(0.6, 0.6, 0.1),
			Vector3(float(index % 6) * 0.66, 0.4, -float(index / 6) * 0.66),
			String(tint), "Swatch_" + String(tint)))
		index += 1
	return root


## Mesh signature used for determinism checks and the catalogue report.
static func signature(root: Node3D) -> Dictionary:
	var triangles := 0
	var vertices := 0
	var materials := {}
	var names: Array = []
	var geometry := ""
	for child in root.get_children():
		if not child is MeshInstance3D:
			continue
		var instance: MeshInstance3D = child
		names.append(String(instance.name))
		if instance.mesh != null:
			geometry += "%s|%s|%s;" % [String(instance.name), str(instance.transform),
				str(instance.mesh.get_aabb().size)]
		var mesh: Mesh = instance.mesh
		if mesh == null:
			continue
		var faces := mesh.get_faces()
		triangles += int(faces.size() / 3)
		vertices += int(faces.size())
		var tint := "none"
		if instance.material_override is StandardMaterial3D:
			var color: Color = (instance.material_override as StandardMaterial3D).albedo_color
			tint = color.to_html(false)
		materials[tint] = true
	names.sort()
	return {"triangles": triangles, "vertices": vertices,
		"materials": materials.size(), "parts": names.size(), "names": names,
		"digest": geometry.hash()}


static func bounds(root: Node3D) -> Vector3:
	var box := AABB()
	var first := true
	for child in root.get_children():
		if not child is MeshInstance3D:
			continue
		var instance: MeshInstance3D = child
		if instance.mesh == null:
			continue
		var local: AABB = instance.transform * instance.mesh.get_aabb()
		box = local if first else box.merge(local)
		first = false
	return box.size
