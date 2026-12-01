extends SceneTree
## Fixed-camera art-style gauntlet over the representative Church Hill block.
##
## Run on a machine with a window and the native renderer:
##   Godot_v4.7.2 --path godot/station_trial --script res://art_style/art_style_gauntlet.gd
## Set RVA_ART_GAUNTLET_OUT to an existing directory. Writes one PNG per variant
## and view plus report.json with frame times, draw calls, texture memory and the
## exact material parameters used. Image similarity is recorded as evidence of
## change only; it says nothing about whether the result looks right.

const BLOCK := preload("res://art_style/gauntlet_block.gd")
const STYLE := preload("res://art_style/art_style.gd")
const VIEWS := ["WalkView", "DriveView"]
const SAMPLE_FRAMES := 96
const WARMUP_FRAMES := 12

var style: Node
var block: Node3D
var report := {
	"schema": "rva-art-style-gauntlet/1",
	"godot": Engine.get_version_info().string,
	"renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method"),
	"gpu": RenderingServer.get_video_adapter_name(),
	"window_px": [1280, 720],
	"variants": [],
	"reversibility": {},
	"notes": [
		"Frame times are wall-clock intervals between frame_post_draw signals with VSync disabled and the engine cap removed.",
		"These numbers compare variants on one machine and are not a hardware benchmark.",
		"Mean absolute pixel difference only proves an image changed; artistic review is separate.",
	],
}


func _initialize() -> void:
	run.call_deferred()


func _frames(count: int) -> void:
	for _index: int in range(count):
		await process_frame


func run() -> void:
	var output := OS.get_environment("RVA_ART_GAUNTLET_OUT")
	if DisplayServer.get_name() == "headless" or output.is_empty() or not DirAccess.dir_exists_absolute(output):
		printerr("Use the rendered engine and set RVA_ART_GAUNTLET_OUT to an existing directory.")
		quit(2)
		return

	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)

	style = STYLE.new()
	root.add_child(style)
	if not style.load_profiles():
		quit(3)
		return

	block = BLOCK.new()
	block.name = "GauntletBlock"
	root.add_child(block)
	var cameras: Array[Camera3D] = block.build()
	var stylized_walls: int = block.stylize_all(block.PALETTE.sash, block.PALETTE.trim,
		Color(0.96, 0.93, 0.86))
	report["stylized_wall_textures"] = stylized_walls

	await _frames(6)
	var baseline := {}
	for view_name: String in VIEWS:
		_activate(cameras, view_name)
		await _frames(WARMUP_FRAMES)
		baseline[view_name] = await _capture(output, "A_" + view_name)

	for variant: String in STYLE.VARIANTS:
		print("ART_STYLE start " + variant)
		var applied: int = style.apply(block, variant, "default")
		print("ART_STYLE applied " + variant + " meshes=" + str(applied))
		var entry: Dictionary = style.variant_entry(variant)
		var record := {
			"variant": variant,
			"label": entry.get("label", variant),
			"meshes_stylized": applied,
			"meshes_outlined": style.outlined_count,
			"surfaces_skipped": style.skipped_count,
			"outline": entry.get("outline", false),
			"uniforms": style.uniforms_for(variant, "default"),
			"views": {},
		}
		for view_name: String in VIEWS:
			_activate(cameras, view_name)
			var switch_start := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			var switch_ms := float(Time.get_ticks_usec() - switch_start) / 1000.0
			await _frames(WARMUP_FRAMES)
			var label := variant + "_" + view_name
			var image := await _capture(output, label)
			print("ART_STYLE captured " + label)
			var samples := await _sample_frames()
			var gpu := await _sample_gpu()
			record.views[view_name] = {
				"image": label + ".png",
				"switch_first_frame_ms": snappedf(switch_ms, 0.01),
				"median_ms": snappedf(_percentile(samples, 0.5), 0.01),
				"p95_ms": snappedf(_percentile(samples, 0.95), 0.01),
				"max_ms": snappedf(_max_of(samples), 0.01),
				"samples": samples.size(),
				"gpu_median_ms": snappedf(_percentile(gpu, 0.5), 0.001),
				"gpu_p95_ms": snappedf(_percentile(gpu, 0.95), 0.001),
				"gpu_max_ms": snappedf(_max_of(gpu), 0.001),
				"draw_calls": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
				"primitives": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)),
				"texture_mem_mb": snappedf(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)) / 1048576.0, 0.01),
				"video_mem_mb": snappedf(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / 1048576.0, 0.01),
				"mean_abs_diff_vs_A": snappedf(_mean_abs_diff(image, baseline[view_name]), 0.001),
			}
		report.variants.append(record)
		style.revert()

	# Variant C with the restrained palette, for the sincere-neighborhood comparison.
	style.apply(block, "C", "jackson_ward_sincere")
	_activate(cameras, "WalkView")
	await _frames(WARMUP_FRAMES)
	var restrained := await _capture(output, "C_restrained_WalkView")
	report["restraint_capture"] = {
		"image": "C_restrained_WalkView.png",
		"palette": "jackson_ward_sincere",
		"outline_scale": 0.35,
		"mean_abs_diff_vs_A": snappedf(_mean_abs_diff(restrained, baseline["WalkView"]), 0.001),
	}
	style.revert()

	# Reversibility: the block must return to its exact original pixels.
	_activate(cameras, "WalkView")
	await _frames(WARMUP_FRAMES)
	var restored := await _capture(output, "revert_WalkView")
	var restore_diff := _mean_abs_diff(restored, baseline["WalkView"])
	report.reversibility = {
		"image": "revert_WalkView.png",
		"mean_abs_diff_vs_A": snappedf(restore_diff, 0.000001),
		"identical": restore_diff == 0.0,
		"meshes_restored": block.find_children("*", "MeshInstance3D", true, false).size(),
	}

	var file := output.path_join("report.json")
	var handle := FileAccess.open(file, FileAccess.WRITE)
	if handle == null:
		printerr("Could not write " + file)
		quit(4)
		return
	handle.store_string(JSON.stringify(report, "  "))
	handle.close()
	var summary := []
	for record: Dictionary in report.variants:
		var walk: Dictionary = record.views["WalkView"]
		summary.append({
			"variant": record.variant,
			"draws": walk.draw_calls,
			"median": walk.median_ms,
			"p95": walk.p95_ms,
			"diff": walk.mean_abs_diff_vs_A,
		})
	print("ART_STYLE_GAUNTLET " + file)
	print(JSON.stringify({"reversible": report.reversibility.get("identical", false), "variants": summary}))
	quit(0)


func _activate(cameras: Array[Camera3D], view_name: String) -> void:
	for camera: Camera3D in cameras:
		camera.current = camera.name == view_name


func _capture(output: String, label: String) -> Image:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(output.path_join(label + ".png"))
	return image


func _sample_frames() -> PackedFloat64Array:
	var samples := PackedFloat64Array()
	for _index: int in range(SAMPLE_FRAMES):
		var start := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		samples.append(float(Time.get_ticks_usec() - start) / 1000.0)
	return samples


## Instrumented GPU render time, which is far less sensitive to scheduler noise
## than wall-clock frame deltas on an idle desktop.
func _sample_gpu() -> PackedFloat64Array:
	var samples := PackedFloat64Array()
	var rid := root.get_viewport_rid()
	for _index: int in range(SAMPLE_FRAMES):
		await RenderingServer.frame_post_draw
		var value := RenderingServer.viewport_get_measured_render_time_gpu(rid)
		if value >= 0.0:
			samples.append(value)
	if samples.is_empty():
		samples.append(-1.0)
	return samples


func _max_of(samples: PackedFloat64Array) -> float:
	var highest := 0.0
	for value: float in samples:
		highest = maxf(highest, value)
	return highest


func _percentile(samples: PackedFloat64Array, fraction: float) -> float:
	var sorted := samples.duplicate()
	sorted.sort()
	var index := clampi(int(round((sorted.size() - 1) * fraction)), 0, sorted.size() - 1)
	return sorted[index]


func _mean_abs_diff(a: Image, b: Image) -> float:
	if a.get_width() != b.get_width() or a.get_height() != b.get_height():
		return -1.0
	var left := a.duplicate()
	var right := b.duplicate()
	left.convert(Image.FORMAT_RGB8)
	right.convert(Image.FORMAT_RGB8)
	var left_data: PackedByteArray = left.get_data()
	var right_data: PackedByteArray = right.get_data()
	if left_data.size() != right_data.size() or left_data.is_empty():
		return -1.0
	# Every 7th byte keeps the comparison cheap; the stride is coprime with a row length.
	var total := 0.0
	var counted := 0
	for index: int in range(0, left_data.size(), 7):
		total += absf(float(left_data[index]) - float(right_data[index]))
		counted += 1
	return total / float(maxi(counted, 1)) / 255.0
