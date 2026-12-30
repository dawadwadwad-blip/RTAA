extends Control
## Optional truck games. Only local records persist, independently of Pilot profiles.
const Style := preload("res://hud_style.gd")
const LAUNCH := 8.0
const TARGET := 180.0
const LIMIT := 200.0
enum Mode { IDLE, ROLL, COFFEE }
var mode := Mode.IDLE
var launched := false
var metres := 0.0
var seconds := 0.0
var cup := 100.0
var tilt := 0.0
var stop_at := 0.0
var last_pos := Vector3.ZERO
var result := ""
var note := ""
var remaining := 0.0
var records := ConfigFile.new()
var path := "user://suav_records.cfg"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -332
	offset_right = -26
	offset_top = 82
	offset_bottom = 203
	if FileAccess.file_exists(path):
		records.load(path)


func best(game: Mode) -> int:
	return int(records.get_value("best", "roll_m" if game == Mode.ROLL else "coffee_points", 0))


func cancel() -> void:
	mode = Mode.IDLE
	remaining = 0
	queue_redraw()


func toggle(game: Mode, speed: float, pos: Vector3) -> void:
	if game == mode:
		cancel()
		return
	if mode != Mode.IDLE:
		return
	if absf(speed) > 0.1:
		show_result("Stop to start", "Park anywhere and press G or B again.")
		return
	mode = game
	metres = 0
	seconds = 0
	remaining = 0
	launched = false
	cup = 100
	tilt = 0
	last_pos = pos
	queue_redraw()


func coast_speed(speed: float, normal: Vector3, forward: Vector3, delta: float) -> float:
	# Projection of gravity along the road, with rolling and air resistance.
	var grade := clampf(normal.dot(forward), -0.28, 0.28)
	return clampf(speed + (9.81 * grade - 0.43 - 0.004 * speed * speed) * delta, 0, 26.8)


func tick(delta: float, pos: Vector3, speed: float, steering: float, braking: bool, drift: bool, crash: bool) -> void:
	if mode == Mode.IDLE:
		if remaining > 0:
			remaining -= delta
			if remaining <= 0:
				queue_redraw()
		return
	var step := Vector2(pos.x - last_pos.x, pos.z - last_pos.z).length()
	last_pos = pos
	if step > 1.0 + 30.0 * delta or speed < -0.15 or crash:
		show_result("Run interrupted", "Keep moving forward and clear of walls.")
		return
	if not launched:
		if speed < (LAUNCH if mode == Mode.ROLL else 0.1):
			return
		launched = true
		step = 0.0
	metres += step
	seconds += delta
	stop_at = metres + speed * speed / 20.0
	queue_redraw()
	if mode == Mode.ROLL:
		if speed <= 0.1:
			var verdict := "Marcus   “I’ll put ‘mostly downhill’ in the footnote.”"
			if metres < 30:
				verdict = "Wilma   “I’ve pushed Su-Aive farther.”"
			elif metres >= 100:
				verdict = "Dee   “Please don’t say ‘free transit’ on air.”"
			finish_run(floori(metres), "m", verdict)
		return
	# Cornering force and abrupt braking push coffee over the lip.
	var force := steering * speed * speed * (0.32 if drift else 0.19)
	tilt = lerpf(tilt, clampf(force / 10.0, -1.5, 1.5), 1.0 - exp(-8.0 * delta))
	var load_factor := absf(tilt) + (0.95 if braking and speed > 9.0 else 0.0)
	cup = maxf(0, cup - maxf(load_factor - 0.72, 0) * 45.0 * delta)
	if cup <= 0:
		show_result("Empty cup", "Wilma   “Did Su-Aive drink it?”")
	elif metres > LIMIT:
		show_result("Missed the stop", "Brake sooner. Stop between 180 and 200 m.")
	elif metres >= TARGET and speed <= 0.1:
		var score := roundi(cup * 10 + maxf(0, 600 - 25 * seconds) + 20 * (10 - absf(190 - metres)))
		var verdict := "Wilma   “That one’s yours. Mine was full.”"
		if cup > 95:
			verdict = "Wilma   “Good. Now go get yours.”"
		elif cup > 70:
			verdict = "June   “I can expense the missing part.”"
		finish_run(score, "pts", verdict)


func finish_run(score: int, unit: String, detail: String) -> void:
	var record := score > best(mode)
	var tag := "BEST  %d" % best(mode)
	if record:
		records.set_value("best", "roll_m" if mode == Mode.ROLL else "coffee_points", score)
		tag = "NEW BEST" if records.save(path) == OK else "SESSION BEST"
	show_result("%d %s    /    %s" % [score, unit, tag], detail)


func show_result(title: String, detail: String) -> void:
	mode = Mode.IDLE
	remaining = 5
	result = title
	note = detail
	queue_redraw()


func line_at(y: float, value: String, color: Color, large := false) -> void:
	var font := Style.display() if large else Style.body_bold()
	var px := 23 if large else 14
	while px > 10 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > 278:
		px -= 1
	draw_string(font, Vector2(14, y), value, HORIZONTAL_ALIGNMENT_LEFT, 278, px, color)


func _draw() -> void:
	if mode == Mode.IDLE and remaining <= 0:
		draw_rect(Rect2(75,0,231,29), Style.PANEL)
		draw_string(Style.sign(), Vector2(87,20), "G   HILL ROLL     /     B   COFFEE RUN", HORIZONTAL_ALIGNMENT_LEFT, 216, 14, Style.CREAM)
		return
	var accent := Style.TEAL_LIGHT if mode == Mode.ROLL else Style.AMBER_LIGHT
	draw_rect(Rect2(0,0,306,83 if mode == Mode.IDLE else 120), Style.PANEL)
	draw_rect(Rect2(0,0,3,83 if mode == Mode.IDLE else 120), accent)
	if mode == Mode.IDLE:
		line_at(22, "SUAV    /    AFTER HOURS", accent)
		line_at(47, result, Style.CREAM, true)
		line_at(70, note, Style.CREAM_SOFT)
		return
	var roll := mode == Mode.ROLL
	line_at(21, ("HILL ROLL     /     G  CANCEL" if roll else "COFFEE RUN     /     B  CANCEL"), accent)
	if not launched:
		line_at(45, "Marcus   “Fuel budget’s been approved. Zero.”" if roll else "Wilma   “Coffee. No lid. I trust Su-Aive.”", Style.CREAM)
		line_at(66, "Best   %d %s" % [best(mode), "m" if roll else "pts"], accent)
		line_at(87, "Accelerate to 18 mph. Then coast." if roll else "Drive fast. Keep Wilma’s cup full.", Style.CREAM)
		line_at(108, "Find a downhill line. Stop to score." if roll else "Stop at 180–200 m. Aim for 190.", accent)
		return
	if roll:
		line_at(50, "%.1f m    /    Best %d m" % [metres, best(mode)], Style.CREAM, true)
		line_at(76, "Engine off. Steer downhill or brake to finish.", Style.CREAM_SOFT)
		var goal := maxf(75, best(mode) + 1)
		line_at(98, "Target   %d m" % int(goal), accent)
		draw_rect(Rect2(14,105,278,5), Style.RULE)
		draw_rect(Rect2(14,105,278 * minf(1, metres / goal),5), accent)
	else:
		line_at(47, "%.1f m    /    %.1f s    /    %d%% full" % [metres, seconds, ceili(cup)], Style.CREAM, true)
		var cue := "Brake now!" if stop_at >= TARGET else "Aim 190 m"
		line_at(71, "%s   /   S would stop at %.0f m" % [cue, stop_at], accent)
		draw_rect(Rect2(14,80,278,7), Style.RULE)
		draw_rect(Rect2(14+278*0.9,80,27.8,7), Style.TEAL_LIGHT)
		draw_rect(Rect2(12+278*metres/LIMIT,77,4,13), Style.CREAM)
		draw_rect(Rect2(14,99,278,9), Style.RULE)
		draw_rect(Rect2(14,99,278*cup/100,9), Color("ef7458") if absf(tilt)>0.72 else accent)
