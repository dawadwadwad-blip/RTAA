extends SceneTree
## Builds one side-by-side PNG review sheet and frame-time summary from two capture_route_compare.gd runs.
## Pure GDScript (no Python dependency required).

func _initialize() -> void:
	run.call_deferred()


func _fail(message: String, code: int = 1) -> void:
	printerr("ROUTE_COMPARE_SHEET_ERROR: ", message)
	quit(code)


func _arr_close(a: Array, b: Array, tol: float = 0.001) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		if absf(float(a[i]) - float(b[i])) > tol:
			return false
	return true


func _compute_diff(img_a: Image, img_b: Image, threshold: int) -> Dictionary:
	var w := img_a.get_width()
	var h := img_a.get_height()
	var a_bytes := img_a.get_data()
	var b_bytes := img_b.get_data()
	var diff_bytes := PackedByteArray()
	diff_bytes.resize(w * h * 3)

	var total_pixels := w * h
	var changed_pixels := 0
	var sum_abs_diff := 0
	var max_abs_diff := 0

	for i in range(total_pixels):
		var p := i * 3
		var dr := absi(int(a_bytes[p]) - int(b_bytes[p]))
		var dg := absi(int(a_bytes[p + 1]) - int(b_bytes[p + 1]))
		var db := absi(int(a_bytes[p + 2]) - int(b_bytes[p + 2]))
		var m := maxi(dr, maxi(dg, db))
		if m >= threshold:
			changed_pixels += 1
		if m > max_abs_diff:
			max_abs_diff = m
		sum_abs_diff += dr + dg + db
		diff_bytes[p] = mini(255, dr * 4)
		diff_bytes[p + 1] = mini(255, dg * 4)
		diff_bytes[p + 2] = mini(255, db * 4)

	var diff_img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, diff_bytes)
	var changed_fraction := float(changed_pixels) / float(maxi(1, total_pixels))
	var mean_abs_diff := float(sum_abs_diff) / float(maxi(1, total_pixels * 3))
	return {
		"diff_image": diff_img,
		"changed_fraction": changed_fraction,
		"changed_pixels": changed_pixels,
		"total_pixels": total_pixels,
		"mean_abs_diff": mean_abs_diff,
		"max_abs_diff": max_abs_diff,
		"exact_match": max_abs_diff == 0
	}


func _make_label(text: String, font_size: int, color: Color, pos: Vector2, sz: Vector2, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.size = sz
	lbl.horizontal_alignment = align
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.clip_text = true
	return lbl


func _make_panel(color: Color, pos: Vector2, sz: Vector2) -> ColorRect:
	var rect := ColorRect.new()
	rect.color = color
	rect.position = pos
	rect.size = sz
	return rect


func _make_tex(img: Image, pos: Vector2, sz: Vector2) -> TextureRect:
	var tex := ImageTexture.create_from_image(img)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.position = pos
	tr.size = sz
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return tr


func run() -> void:
	var base_dir := OS.get_environment("RVA_COMPARE_BASELINE")
	var cand_dir := OS.get_environment("RVA_COMPARE_CANDIDATE")
	var out_dir := OS.get_environment("RVA_COMPARE_OUT")
	var base_label_override := OS.get_environment("RVA_COMPARE_BASELINE_LABEL")
	var cand_label_override := OS.get_environment("RVA_COMPARE_CANDIDATE_LABEL")
	var threshold := int(OS.get_environment("RVA_COMPARE_THRESHOLD"))
	if threshold <= 0:
		threshold = 16
	var max_changed_str := OS.get_environment("RVA_COMPARE_MAX_CHANGED")
	var max_changed := float(max_changed_str) if not max_changed_str.is_empty() else -1.0

	var base_report_path := base_dir.path_join("capture-report.json")
	var cand_report_path := cand_dir.path_join("capture-report.json")
	if not FileAccess.file_exists(base_report_path):
		_fail("Missing baseline capture-report.json: " + base_report_path, 2)
		return
	if not FileAccess.file_exists(cand_report_path):
		_fail("Missing candidate capture-report.json: " + cand_report_path, 2)
		return

	var base_rep: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base_report_path))
	var cand_rep: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cand_report_path))

	var base_label := base_label_override if not base_label_override.is_empty() else str(base_rep.get("label", "Baseline"))
	var cand_label := cand_label_override if not cand_label_override.is_empty() else str(cand_rep.get("label", "Candidate"))
	var route_name := str(base_rep.get("route_name", "route"))

	var base_by_name := {}
	for item in base_rep.get("captures", []):
		base_by_name[str(item.name)] = item
	var cand_by_name := {}
	for item in cand_rep.get("captures", []):
		cand_by_name[str(item.name)] = item

	var env_issues: Array[String] = []
	if str(base_rep.get("rendering_method", "")) != str(cand_rep.get("rendering_method", "")):
		env_issues.append("rendering_method_mismatch")
	if not _arr_close(base_rep.get("viewport_px", []), cand_rep.get("viewport_px", []), 0.01):
		env_issues.append("viewport_mismatch")

	DirAccess.make_dir_recursive_absolute(out_dir)

	var rows_data: Array = []
	var incomparable_count := 0
	var exceeded_count := 0

	var cell_w := 560
	var cell_h := 315
	var margin := 20
	var gap := 12
	var header_h := 118
	var col_head_h := 32
	var row_footer_h := 46
	var sheet_w := margin * 2 + cell_w * 3 + gap * 2

	for item_var in base_rep.get("captures", []):
		var b_item: Dictionary = item_var
		var pt_name := str(b_item.name)
		var c_item: Dictionary = cand_by_name.get(pt_name, {})
		if c_item.is_empty():
			incomparable_count += 1
			rows_data.append({"name": pt_name, "status": "incomparable", "reasons": ["missing_candidate_capture"]})
			continue

		var reasons: Array[String] = []
		reasons.append_array(env_issues)
		if not _arr_close(b_item.position, c_item.position, 0.001):
			reasons.append("camera_position_changed")
		if not _arr_close(b_item.target, c_item.target, 0.001):
			reasons.append("camera_target_changed")
		if absf(float(b_item.fov) - float(c_item.fov)) > 0.001:
			reasons.append("fov_changed")
		if not _arr_close(b_item.light_from, c_item.light_from, 0.001):
			reasons.append("light_direction_changed")
		if absf(float(b_item.sun_energy) - float(c_item.sun_energy)) > 0.001:
			reasons.append("sun_energy_changed")

		var a_path := base_dir.path_join(str(b_item.file))
		var b_path := cand_dir.path_join(str(c_item.file))
		if not FileAccess.file_exists(a_path) or not FileAccess.file_exists(b_path):
			incomparable_count += 1
			rows_data.append({"name": pt_name, "status": "incomparable", "reasons": ["missing_png_file"]})
			continue

		var img_a := Image.load_from_file(a_path)
		var img_b := Image.load_from_file(b_path)
		if img_a == null or img_b == null:
			incomparable_count += 1
			rows_data.append({"name": pt_name, "status": "incomparable", "reasons": ["png_load_failed"]})
			continue
		img_a.convert(Image.FORMAT_RGB8)
		img_b.convert(Image.FORMAT_RGB8)
		if img_a.get_size() != img_b.get_size():
			incomparable_count += 1
			rows_data.append({"name": pt_name, "status": "incomparable", "reasons": ["image_size_mismatch"]})
			continue

		var diff := _compute_diff(img_a, img_b, threshold)
		var status := "ok"
		if not reasons.is_empty():
			status = "incomparable"
			incomparable_count += 1
		elif max_changed >= 0.0 and float(diff.changed_fraction) > max_changed:
			status = "threshold_exceeded"
			exceeded_count += 1

		rows_data.append({
			"name": pt_name,
			"label": str(b_item.get("label", pt_name)),
			"status": status,
			"reasons": reasons,
			"changed_fraction": snappedf(float(diff.changed_fraction), 0.000001),
			"changed_pct": snappedf(float(diff.changed_fraction) * 100.0, 0.001),
			"mean_abs_diff": snappedf(float(diff.mean_abs_diff), 0.001),
			"max_abs_diff": int(diff.max_abs_diff),
			"exact_match": bool(diff.exact_match),
			"base_p50_ms": float(b_item.p50_ms),
			"cand_p50_ms": float(c_item.p50_ms),
			"delta_p50_ms": snappedf(float(c_item.p50_ms) - float(b_item.p50_ms), 0.01),
			"base_p95_ms": float(b_item.p95_ms),
			"cand_p95_ms": float(c_item.p95_ms),
			"delta_p95_ms": snappedf(float(c_item.p95_ms) - float(b_item.p95_ms), 0.01),
			"base_draws": int(b_item.median_draw_calls),
			"cand_draws": int(c_item.median_draw_calls),
			"delta_draws": int(c_item.median_draw_calls) - int(b_item.median_draw_calls),
			"base_vram_mb": snappedf(float(b_item.video_memory_bytes) / 1048576.0, 0.1),
			"cand_vram_mb": snappedf(float(c_item.video_memory_bytes) / 1048576.0, 0.1),
			"img_a": img_a,
			"img_b": img_b,
			"img_diff": diff.diff_image
		})

	var sheet_h := header_h + col_head_h + maxi(1, rows_data.size()) * (cell_h + row_footer_h) + margin

	# Render the contact sheet via a crisp SubViewport UI.
	var vp := SubViewport.new()
	vp.size = Vector2i(sheet_w, sheet_h)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	root.add_child(vp)

	var bg := _make_panel(Color(0.08, 0.09, 0.11), Vector2.ZERO, Vector2(sheet_w, sheet_h))
	vp.add_child(bg)

	# Header band
	vp.add_child(_make_panel(Color(0.12, 0.14, 0.18), Vector2.ZERO, Vector2(sheet_w, header_h - 6)))
	var title := "RTAA Route Visual Compare  |  " + route_name
	vp.add_child(_make_label(title, 26, Color.WHITE, Vector2(margin, 14), Vector2(sheet_w - margin * 2, 34)))

	var sub := "%s vs %s   |   Renderer: %s (%s)   |   Adapter: %s   |   Viewport: %sx%s   |   Diff thresh: %d/255" % [
		base_label, cand_label,
		str(base_rep.get("rendering_method", "?")),
		str(base_rep.get("rendering_driver", "?")),
		str(base_rep.get("adapter", "?")),
		str(base_rep.get("viewport_px", [0, 0])[0]),
		str(base_rep.get("viewport_px", [0, 0])[1]),
		threshold
	]
	vp.add_child(_make_label(sub, 15, Color(0.80, 0.85, 0.92), Vector2(margin, 50), Vector2(sheet_w - margin * 2, 24)))

	# Compute route-wide frame-time summary
	var b_p50_sum := 0.0
	var c_p50_sum := 0.0
	var b_p95_max := 0.0
	var c_p95_max := 0.0
	var valid_rows := 0
	for r in rows_data:
		if r.has("base_p50_ms"):
			b_p50_sum += float(r.base_p50_ms)
			c_p50_sum += float(r.cand_p50_ms)
			b_p95_max = maxf(b_p95_max, float(r.base_p95_ms))
			c_p95_max = maxf(c_p95_max, float(r.cand_p95_ms))
			valid_rows += 1
	var b_p50_avg := snappedf(b_p50_sum / float(maxi(1, valid_rows)), 0.01)
	var c_p50_avg := snappedf(c_p50_sum / float(maxi(1, valid_rows)), 0.01)
	var status_word := "PASS" if (incomparable_count == 0 and exceeded_count == 0) else "CHECK"
	var status_color := Color(0.45, 0.92, 0.62) if status_word == "PASS" else Color(1.0, 0.65, 0.35)
	var summary_line := "Status: %s   |   Avg p50: %.2f -> %.2f ms (%+.2f ms)   |   Peak p95: %.2f -> %.2f ms (%+.2f ms)   |   Incomparable: %d   |   Over threshold: %d" % [
		status_word, b_p50_avg, c_p50_avg, c_p50_avg - b_p50_avg,
		b_p95_max, c_p95_max, c_p95_max - b_p95_max,
		incomparable_count, exceeded_count
	]
	vp.add_child(_make_label(summary_line, 16, status_color, Vector2(margin, 80), Vector2(sheet_w - margin * 2, 26)))

	# Column headers
	var col_y := header_h
	var x0 := margin
	var x1 := margin + cell_w + gap
	var x2 := margin + (cell_w + gap) * 2
	vp.add_child(_make_label("BASELINE  —  " + base_label, 16, Color(0.85, 0.90, 1.0), Vector2(x0, col_y), Vector2(cell_w, col_head_h)))
	vp.add_child(_make_label("CANDIDATE  —  " + cand_label, 16, Color(0.85, 0.90, 1.0), Vector2(x1, col_y), Vector2(cell_w, col_head_h)))
	vp.add_child(_make_label("PIXEL DIFF (x4 amplified)", 16, Color(1.0, 0.85, 0.65), Vector2(x2, col_y), Vector2(cell_w, col_head_h)))

	var y := header_h + col_head_h
	for r in rows_data:
		if r.has("img_a"):
			vp.add_child(_make_panel(Color.BLACK, Vector2(x0, y), Vector2(cell_w, cell_h)))
			vp.add_child(_make_panel(Color.BLACK, Vector2(x1, y), Vector2(cell_w, cell_h)))
			vp.add_child(_make_panel(Color.BLACK, Vector2(x2, y), Vector2(cell_w, cell_h)))
			vp.add_child(_make_tex(r.img_a, Vector2(x0, y), Vector2(cell_w, cell_h)))
			vp.add_child(_make_tex(r.img_b, Vector2(x1, y), Vector2(cell_w, cell_h)))
			vp.add_child(_make_tex(r.img_diff, Vector2(x2, y), Vector2(cell_w, cell_h)))
			var fy := y + cell_h + 4
			var left_txt := "%s  (%s)" % [str(r.label), str(r.name)]
			var mid_txt := "p50 %.2f->%.2f ms (%+.2f) | p95 %.2f->%.2f ms | draws %d->%d" % [
				float(r.base_p50_ms), float(r.cand_p50_ms), float(r.delta_p50_ms),
				float(r.base_p95_ms), float(r.cand_p95_ms),
				int(r.base_draws), int(r.cand_draws)
			]
			var right_txt := "Changed %.3f%% | mean %.3f | max %d/255 [%s]" % [
				float(r.changed_pct), float(r.mean_abs_diff), int(r.max_abs_diff),
				"EXACT" if bool(r.exact_match) else str(r.status).to_upper()
			]
			var rc := Color(0.55, 0.95, 0.65) if str(r.status) == "ok" else Color(1.0, 0.55, 0.45)
			vp.add_child(_make_label(left_txt, 14, Color.WHITE, Vector2(x0, fy), Vector2(cell_w, 20)))
			vp.add_child(_make_label(mid_txt, 13, Color(0.78, 0.84, 0.92), Vector2(x1, fy), Vector2(cell_w, 20)))
			vp.add_child(_make_label(right_txt, 13, rc, Vector2(x2, fy), Vector2(cell_w, 20)))
		else:
			vp.add_child(_make_label(str(r.name) + " — INCOMPARABLE: " + ", ".join(r.reasons), 16, Color(1.0, 0.45, 0.45), Vector2(x0, y + 40), Vector2(sheet_w - margin * 2, 30)))
		y += cell_h + row_footer_h

	# Wait a few frames for SubViewport to render completely.
	for _i in range(6):
		await RenderingServer.frame_post_draw

	var sheet_path := out_dir.path_join("compare_sheet.png")
	var sheet_img := vp.get_texture().get_image()
	if sheet_img == null or sheet_img.save_png(sheet_path) != OK:
		_fail("Failed to save review sheet PNG: " + sheet_path, 4)
		return

	# Build clean JSON summary without Image objects.
	var json_rows: Array = []
	for r in rows_data:
		var clean: Dictionary = (r as Dictionary).duplicate()
		clean.erase("img_a")
		clean.erase("img_b")
		clean.erase("img_diff")
		json_rows.append(clean)

	var summary := {
		"schema": "rva-route-compare-summary/1",
		"pass": incomparable_count == 0 and exceeded_count == 0,
		"route_name": route_name,
		"baseline_label": base_label,
		"candidate_label": cand_label,
		"rendering_method": str(base_rep.get("rendering_method", "")),
		"rendering_driver": str(base_rep.get("rendering_driver", "")),
		"adapter": str(base_rep.get("adapter", "")),
		"viewport_px": base_rep.get("viewport_px", []),
		"pixel_diff_threshold": threshold,
		"max_changed_fraction_limit": max_changed,
		"incomparable_count": incomparable_count,
		"threshold_exceeded_count": exceeded_count,
		"avg_p50_baseline_ms": b_p50_avg,
		"avg_p50_candidate_ms": c_p50_avg,
		"peak_p95_baseline_ms": b_p95_max,
		"peak_p95_candidate_ms": c_p95_max,
		"review_sheet": sheet_path,
		"points": json_rows
	}

	var sum_json_path := out_dir.path_join("compare-summary.json")
	var jf := FileAccess.open(sum_json_path, FileAccess.WRITE)
	jf.store_string(JSON.stringify(summary, "  "))
	jf.close()

	# Short Markdown frame-time summary
	var md_lines: Array[String] = [
		"# Route Compare Summary: " + route_name,
		"",
		"- Baseline: `" + base_label + "`",
		"- Candidate: `" + cand_label + "`",
		"- Renderer: `" + str(base_rep.get("rendering_method", "")) + "` (" + str(base_rep.get("rendering_driver", "")) + ") on " + str(base_rep.get("adapter", "")),
		"- Viewport: " + str(base_rep.get("viewport_px", [0, 0])[0]) + "x" + str(base_rep.get("viewport_px", [0, 0])[1]),
		"- Status: **" + status_word + "** (incomparable=" + str(incomparable_count) + ", over_threshold=" + str(exceeded_count) + ")",
		"- Avg p50 frame time: %.2f ms -> %.2f ms (%+.2f ms)" % [b_p50_avg, c_p50_avg, c_p50_avg - b_p50_avg],
		"- Peak p95 frame time: %.2f ms -> %.2f ms (%+.2f ms)" % [b_p95_max, c_p95_max, c_p95_max - b_p95_max],
		"",
		"| Capture Point | Status | Changed % | Max Diff | Baseline p50/p95 (ms) | Candidate p50/p95 (ms) | Draws (B->C) |",
		"|---|---|---:|---:|---:|---:|---:|"
	]
	for r in json_rows:
		if r.has("base_p50_ms"):
			md_lines.append("| %s | %s | %.3f%% | %d | %.2f / %.2f | %.2f / %.2f | %d -> %d |" % [
				str(r.name), str(r.status), float(r.changed_pct), int(r.max_abs_diff),
				float(r.base_p50_ms), float(r.base_p95_ms),
				float(r.cand_p50_ms), float(r.cand_p95_ms),
				int(r.base_draws), int(r.cand_draws)
			])
		else:
			md_lines.append("| %s | incomparable | — | — | — | — | — |" % [str(r.name)])

	var sum_md_path := out_dir.path_join("compare-summary.md")
	var mf := FileAccess.open(sum_md_path, FileAccess.WRITE)
	mf.store_string("\n".join(md_lines) + "\n")
	mf.close()

	print("PASS: Review sheet saved to ", sheet_path)
	print("SUMMARY: ", summary_line)
	quit(0 if (incomparable_count == 0 and exceeded_count == 0) else 1)
