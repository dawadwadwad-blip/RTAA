class_name RVASetPieceCraving
extends RefCounted

## The Craving — vending-machine pursuit with restaurant aroma hazards.
##
## A fictional cartoon curse meter rises with time and with restaurant
## proximity, and it is not medical information. Gladys is pulled toward aroma
## ribbons; the player steers to resist and still has to reach a machine that is
## actually still there. The hospital machine is the guaranteed fallback.

const Core := preload("res://setpieces/rva_setpiece_core.gd")

const FAILURE_TITLE := "YOU HAVE BEEN SEATED."
const FAILURE_BODY := [
	"PARTY OF ONE — Chef's counter, no substitutions.",
	"Your server tonight: the Craving.",
	"Tasting menu: eleven courses of regret, paired with a bread service you did not order.",
]

var core: RVASetPiece
var machines: Array = []
var hazards: Array = []
var protests: Array = []
var meter := 0.0
var route_s := 0.0
var lateral := 0.0
var speed := 0.0
var removed: Array = []
var treated := false
var decision := ""
var seated := false
var last_event := ""
var elapsed := 0.0
var receipt_data := {}

var _config := {}


func configure(options: Dictionary = {}) -> bool:
	_config = options.duplicate(true)
	core = Core.new()
	var world := {
		"id": String(options.get("id", "setpiece_craving")),
		"title": String(options.get("title", "The Craving")),
		"difficulty": String(options.get("difficulty", "normal")),
		"seed": int(options.get("seed", 7)),
		"objectives": [
			{"id": "reach_machine", "kind": "reach", "required": true},
			{"id": "treat", "kind": "interact", "required": true},
			{"id": "decide_machines", "kind": "decision", "required": false},
		],
	}
	if not core.configure(world):
		return false
	machines = []
	for entry in options.get("machines", default_machines()):
		if not entry is Dictionary:
			continue
		var machine: Dictionary = entry.duplicate(true)
		machine["available"] = bool(machine.get("available", true))
		machine["removed"] = false
		machines.append(machine)
	hazards = []
	for entry in options.get("hazards", default_hazards()):
		if entry is Dictionary:
			hazards.append(entry.duplicate(true))
	protests = []
	for entry in options.get("protests", default_protests()):
		if entry is Dictionary:
			protests.append(entry.duplicate(true))
	reset()
	return true


func reset() -> void:
	core.restart()
	meter = 0.0
	route_s = 0.0
	lateral = 0.0
	speed = float(_config.get("start_speed", 7.0))
	treated = false
	decision = ""
	seated = false
	last_event = ""
	elapsed = 0.0
	removed = []
	for machine in machines:
		machine["removed"] = false
		machine["available"] = bool(machine.get("org_available", machine.get("available", true)))


func route_length() -> float:
	return float(_config.get("route_length", 900.0))


func hospital() -> Dictionary:
	for machine in machines:
		if bool(machine.get("hospital", false)):
			return machine
	return {}


## Nearest available machine ahead of the player, with the hospital as fallback.
func target_machine() -> Dictionary:
	var best := {}
	var best_distance := INF
	for machine in machines:
		if not bool(machine["available"]):
			continue
		var gap := float(machine.get("s", 0.0)) - route_s
		if gap < -6.0:
			continue
		if gap < best_distance:
			best_distance = gap
			best = machine
	if best.is_empty():
		return hospital()
	return best


func meter_rate() -> float:
	var base := float(_config.get("meter_rate", 0.7))
	var pull := 0.0
	for hazard in hazards:
		if bool(hazard.get("active", true)):
			pull += float(hazard.get("intensity", 1.0)) * 0.15
	return (base + pull) * core.difficulty_value("hazard")


func aroma_pull() -> float:
	var pull := 0.0
	for hazard in hazards:
		if not bool(hazard.get("active", true)):
			continue
		var gap := absf(route_s - float(hazard.get("s", 0.0)))
		var reach := float(hazard.get("reach", 70.0))
		if gap > reach:
			continue
		var strength := float(hazard.get("intensity", 1.0)) * (1.0 - gap / reach)
		pull += signf(float(hazard.get("lateral", 0.0)) - lateral) * strength * 6.0
	return pull * core.difficulty_value("hazard")


func step(dt: float, steer: float, thrust: float, interact: bool = false) -> String:
	last_event = ""
	if core.status == "completed" or core.status == "failed":
		return last_event
	if core.status == "ready":
		core.start()
	core.advance(1)
	elapsed += dt
	var top := float(_config.get("max_speed", 16.0)) * core.difficulty_value("speed")
	speed = clampf(speed + (clampf(thrust, 0.0, 1.0) * 6.0 - 0.42 * speed) * dt, 0.0, top)

	for protest in protests:
		if bool(protest.get("cleared", false)):
			continue
		if absf(route_s - float(protest.get("s", 0.0))) <= float(protest.get("radius", 14.0)):
			speed = maxf(0.0, speed - 7.5 * dt)
			if last_event.is_empty():
				last_event = "protest"
			if bool(protest.get("removes_machine", false)):
				_take_machine(String(protest.get("machine", "")))
				protest["cleared"] = true

	route_s += speed * dt
	lateral += clampf(steer, -1.0, 1.0) * 5.0 * dt + aroma_pull() * dt
	lateral = clampf(lateral, -3.5, 3.5)
	meter = clampf(meter + meter_rate() * dt, 0.0, 100.0)

	if meter >= 100.0 and not treated:
		seated = true
		core.fail("seated")
		last_event = "seated"
		return last_event

	var target := target_machine()
	if not target.is_empty() and route_s >= float(target.get("s", INF)) - 4.0:
		core.complete("reach_machine")
		if last_event.is_empty():
			last_event = "machine_in_range"

	if interact:
		_try_treat()
	if last_event.is_empty() and target.is_empty() and route_s > route_length():
		last_event = "no_machine"
	return last_event


func _take_machine(machine_id: String) -> void:
	for machine in machines:
		if String(machine["id"]) != machine_id:
			continue
		if bool(machine.get("hospital", false)):
			return
		if bool(machine["available"]):
			machine["available"] = false
			removed.append(machine_id)
		return


func _try_treat() -> void:
	var target := nearest_in_range()
	if target.is_empty():
		core.count_input(false)
		last_event = "nothing_nearby"
		return
	if not bool(target["available"]):
		core.count_input(false)
		last_event = "machine_removed"
		return
	if treated:
		core.count_input(false)
		last_event = "already_treated"
		return
	treated = true
	meter = maxf(0.0, meter - float(_config.get("treatment_relief", 85.0)))
	core.count_input(true)
	core.complete("reach_machine")
	core.complete("treat")
	last_event = "treated"


func nearest_in_range() -> Dictionary:
	var best := {}
	var best_distance := INF
	for machine in machines:
		var gap := absf(route_s - float(machine.get("s", 0.0)))
		if gap > float(_config.get("interact_range", 7.0)):
			continue
		if gap < best_distance:
			best_distance = gap
			best = machine
	return best


## Restock, protect or negotiate. Recorded once; the campaign reads the effects.
func decide(choice: String) -> bool:
	if not treated or core.status != "active":
		core.count_input(false)
		return false
	if decision != "":
		core.count_input(false)
		return false
	if not ["restock", "protect", "negotiate"].has(choice):
		core.count_input(false)
		return false
	decision = choice
	core.count_input(true)
	core.complete("decide_machines")
	var effects := {
		"trust": {"VCU and Monroe Park": 4 if choice == "restock" else 2,
			"Downtown": 2 if choice == "protect" else 0},
		"scandal": 1 if choice == "negotiate" else 0,
		"calendar": 1,
		"project": {"glp1_access": choice},
	}
	receipt_data = core.finish("treated_" + choice, effects)
	return true


func failure_screen() -> Dictionary:
	return {"title": FAILURE_TITLE, "body": FAILURE_BODY, "tone": "bloodless_cartoon",
		"restart_hint": "Press R to be reseated somewhere with a shorter wait."}


func machine_states() -> Dictionary:
	var states := {}
	for machine in machines:
		states[String(machine["id"])] = {
			"available": bool(machine["available"]),
			"hospital": bool(machine.get("hospital", false)),
			"neighborhood": String(machine.get("neighborhood", "")),
		}
	return states


func save_state() -> Dictionary:
	var states := {}
	for machine in machines:
		states[String(machine["id"])] = bool(machine["available"])
	var cleared := {}
	for protest in protests:
		cleared[String(protest["id"])] = bool(protest.get("cleared", false))
	return {
		"schema": "rva-setpiece-craving-state/1",
		"core": core.save(),
		"meter": meter,
		"route_s": route_s,
		"lateral": lateral,
		"speed": speed,
		"treated": treated,
		"decision": decision,
		"seated": seated,
		"removed": removed.duplicate(),
		"elapsed": elapsed,
		"machines": states,
		"protests": cleared,
	}


func restore_state(data: Dictionary) -> bool:
	if String(data.get("schema", "")) != "rva-setpiece-craving-state/1":
		return false
	if not core.restore(data.get("core", {})):
		return false
	meter = float(data.get("meter", 0.0))
	route_s = float(data.get("route_s", 0.0))
	lateral = float(data.get("lateral", 0.0))
	speed = float(data.get("speed", 0.0))
	treated = bool(data.get("treated", false))
	decision = String(data.get("decision", ""))
	seated = bool(data.get("seated", false))
	var saved_removed: Variant = data.get("removed", [])
	removed = (saved_removed as Array).duplicate() if saved_removed is Array else []
	elapsed = float(data.get("elapsed", 0.0))
	var states: Dictionary = {}
	if data.get("machines", {}) is Dictionary:
		states = data.get("machines")
	for machine in machines:
		if states.has(String(machine["id"])):
			machine["available"] = bool(states[String(machine["id"])])
	var cleared: Dictionary = {}
	if data.get("protests", {}) is Dictionary:
		cleared = data.get("protests")
	for protest in protests:
		if cleared.has(String(protest["id"])):
			protest["cleared"] = bool(cleared[String(protest["id"])])
	return true


func checkpoint() -> Dictionary:
	return save_state()


func state_hash() -> int:
	var payload := {
		"core": core.save(),
		"meter": snappedf(meter, 0.001),
		"route_s": snappedf(route_s, 0.001),
		"lateral": snappedf(lateral, 0.001),
		"speed": snappedf(speed, 0.001),
		"treated": treated,
		"decision": decision,
		"seated": seated,
		"removed": removed.duplicate(),
		"machines": machine_states(),
	}
	return int(JSON.stringify(payload).hash())


func summary() -> Dictionary:
	var summary := core.summary()
	summary["meter"] = snappedf(meter, 0.01)
	summary["route_m"] = snappedf(route_s, 0.01)
	summary["treated"] = treated
	summary["decision"] = decision
	summary["seated"] = seated
	summary["removed"] = removed.duplicate()
	summary["target"] = String(target_machine().get("id", ""))
	return summary


static func default_machines() -> Array:
	return [
		{"id": "vm_carytown", "s": 180.0, "neighborhood": "Carytown", "available": true},
		{"id": "vm_vcu", "s": 380.0, "neighborhood": "VCU and Monroe Park", "available": true},
		{"id": "vm_fan", "s": 560.0, "neighborhood": "The Fan", "available": false},
		{"id": "vm_hospital", "s": 780.0, "neighborhood": "Downtown", "available": true,
			"hospital": true},
	]


static func default_hazards() -> Array:
	return [
		{"id": "small_plates", "s": 120.0, "lateral": -2.8, "reach": 60.0, "intensity": 1.1},
		{"id": "tasting_menu", "s": 300.0, "lateral": 3.0, "reach": 70.0, "intensity": 1.3},
		{"id": "butter_flight", "s": 470.0, "lateral": -3.0, "reach": 55.0, "intensity": 1.0},
		{"id": "chefs_counter", "s": 650.0, "lateral": 2.6, "reach": 65.0, "intensity": 1.2},
		{"id": "waiting_list", "s": 730.0, "lateral": -2.2, "reach": 45.0, "intensity": 0.8},
	]


static func default_protests() -> Array:
	return [
		{"id": "cpr_carytown", "s": 240.0, "radius": 16.0, "removes_machine": true,
			"machine": "vm_vcu"},
	]
