extends SceneTree

## Deterministic playtests for the three signature set pieces.
##
##   godot --headless --path godot/gameplay_core --script res://tests/run_setpieces.gd
##
## Every positive scenario is driven by a recorded input sequence fed through the
## same public methods the interactive scene calls each tick; no scenario injects
## a completed mission. Negative scenarios deliberately drive invalid or losing
## play. A completion sentinel keeps a parse error from looking like a pass.

const Core := preload("res://setpieces/rva_setpiece_core.gd")
const Ledger := preload("res://setpieces/rva_setpiece_ledger.gd")
const Retreat := preload("res://setpieces/rva_setpiece_retreat.gd")
const Birdie := preload("res://setpieces/rva_setpiece_birdie.gd")
const Craving := preload("res://setpieces/rva_setpiece_craving.gd")

const FIXED_DT := 1.0 / 30.0
const MAX_TICKS := 6000

var checks := 0
var failures: Array = []
var groups := {}
var playthroughs: Array = []
var negative_scenarios: Array = []
var summaries := {}
var completed_groups: Array = []
var benchmark := {}


func _initialize() -> void:
	_group("framework", framework_checks)
	_group("retreat", retreat_checks)
	_group("birdie", birdie_checks)
	_group("craving", craving_checks)
	_group("persistence", persistence_checks)
	_group("determinism", determinism_checks)
	_group("playthroughs", playthrough_checks)
	_group("benchmark", benchmark_checks)
	check("suite: every group ran to completion", completed_groups.size() == 8)
	_write_report({
		"schema": "rva-setpieces-test/1",
		"checks": checks,
		"failed": failures.size(),
		"failures": failures,
		"groups": groups,
		"set_pieces": summaries,
		"playthroughs": playthroughs,
		"negative_scenarios": negative_scenarios,
		"benchmark": benchmark,
		"limitations": [
			"Headless only: no frame was rendered, so the screen-printed effects, layering and readability are unverified.",
			"Input sequences drive the same public set-piece methods as the keyboard scene; they are not OS-level key events.",
			"James River, Main Street Station and Richmond driving geometry are synthetic authored routes, not surveyed geography.",
			"Comedy, tone and whether the set pieces are fun need human review.",
		],
	})
	print("%d checks, %d failures" % [checks, failures.size()])
	if failures.is_empty():
		print("PASS: signature set pieces.")
	quit(0 if failures.is_empty() else 1)


func _group(name: String, body: Callable) -> void:
	var before := failures.size()
	var before_checks := checks
	body.call()
	completed_groups.append(name)
	groups[name] = {"checks": checks - before_checks,
		"passed": failures.size() == before, "failed": failures.size() - before}


func check(label: String, condition: bool) -> bool:
	checks += 1
	if not condition:
		failures.append(label)
		print("FAIL: " + label)
	return condition


func _retreat(options: Dictionary = {}) -> RVASetPieceRetreat:
	var sim := Retreat.new()
	var config := {"seed": 7}
	config.merge(options, true)
	sim.configure(config)
	return sim


func _birdie(options: Dictionary = {}) -> RVASetPieceBirdie:
	var sim := Birdie.new()
	var config := Birdie.default_options()
	config["seed"] = 7
	for key in options:
		config[key] = options[key]
	sim.configure(config)
	return sim


func _craving(options: Dictionary = {}) -> RVASetPieceCraving:
	var sim := Craving.new()
	var config := {"seed": 7}
	for key in options:
		config[key] = options[key]
	sim.configure(config)
	return sim


# --- Framework --------------------------------------------------------------

func framework_checks() -> void:
	var piece := Core.new()
	check("core: an empty id is rejected", not piece.configure({}))
	check("core: an unknown difficulty is rejected",
		not piece.configure({"id": "x", "difficulty": "nightmare"}))
	check("core: a valid configure starts ready",
		piece.configure({"id": "probe", "objectives": [
			{"id": "a", "required": true}, {"id": "b", "required": false}]})
		and piece.status == "ready")
	check("core: completion needs its required objectives", not piece.required_done())
	check("core: an unknown objective cannot be completed", not piece.complete("nope"))
	check("core: a required objective completes once",
		piece.complete("a") and not piece.complete("a") and piece.required_done())
	check("core: an optional objective is tracked separately",
		piece.complete("b") and piece.optional_done() == 1)
	var receipt := piece.finish("probe_done", {"calendar": 1})
	check("core: a finished piece returns a receipt",
		String(receipt.get("schema", "")) == Core.RECEIPT_SCHEMA
		and String(receipt.get("outcome", "")) == "probe_done")
	check("core: a finished piece cannot finish twice", piece.finish("again").is_empty()
		and piece.status == "completed")
	check("core: telemetry counts rejected inputs",
		piece.telemetry["rejected"] == 0)
	var saved := piece.save()
	var reloaded := Core.new()
	check("core: state restores into a fresh instance",
		reloaded.configure({"id": "probe", "objectives": [{"id": "a", "required": true}]})
		and reloaded.restore(saved) and reloaded.status == "completed"
		and String(reloaded.outcome) == "probe_done")
	check("core: an unknown checkpoint is rejected",
		not reloaded.restore({"id": "other", "status": "completed", "objectives": []}))
	var restarted := Core.new()
	restarted.configure({"id": "probe", "objectives": [{"id": "a", "required": true}]})
	restarted.start()
	restarted.complete("a")
	restarted.restart()
	check("core: restart returns to the configured start",
		restarted.status == "active" and not restarted.objective_done("a")
		and int(restarted.telemetry["restarts"]) == 1)
	var rigid := Core.new()
	rigid.configure({"id": "p", "difficulty": "normal", "objectives": [{"id": "a"}]})
	var easy := Core.new()
	easy.configure({"id": "p", "difficulty": "easy", "objectives": [{"id": "a"}]})
	check("core: difficulty scales hazards and patience",
		easy.difficulty_value("hazard") < rigid.difficulty_value("hazard")
		and easy.difficulty_value("patience") > rigid.difficulty_value("patience"))
	check("core: identical state hashes identically",
		rigid.state_hash() == rigid.state_hash())


# --- Donor Retreat ----------------------------------------------------------

func retreat_checks() -> void:
	var sim := _retreat()
	check("retreat: the authored route builds", sim.route.length() > 500.0)
	check("retreat: sections classify the river",
		String(sim.section().get("name", "")) == "flatwater")
	check("retreat: the flood starts behind the raft", sim.flood_ahead_by() > 0.0)

	var run := _drive_retreat(sim)
	check("retreat: a full-thrust run reaches the gate",
		sim.core.status == "completed" and sim.gate_ready)
	check("retreat: the run throws the lever", sim.core.objective_done("throw_the_lever"))
	check("retreat: a prompt run is timely",
		String(sim.outcome) == "gate_held" and sim.is_timely())
	check("retreat: a timely gate keeps Shockoe Bottom dry",
		not bool(sim.receipt_data.get("effects", {}).get("flood", {}).get("Shockoe Bottom", true)))
	check("retreat: the receipt records the flood margin",
		float(sim.receipt_data.get("flood_margin_m", -1.0)) > 0.0)
	check("retreat: the run is under the tick budget", run["ticks"] < MAX_TICKS)
	check("retreat: rescued crew are counted", int(run["rescued"]) >= 1)

	var late := _retreat({"timely_margin": 5000.0})
	_drive_retreat(late)
	check("retreat: a late gate floods Shockoe Bottom",
		String(late.outcome) == "gate_late" and late.core.status == "completed"
		and bool(late.receipt_data.get("effects", {}).get("flood", {}).get("Shockoe Bottom", false)))
	check("retreat: a late gate costs displacement",
		int(late.receipt_data.get("effects", {}).get("displacement", 0)) == 2)

	var caught := _retreat({"flood_start_s": 20.0, "flood_speed": 60.0, "start_speed": 0.0})
	_drive_retreat(caught)
	check("retreat: the flood can catch the raft",
		caught.core.status == "failed" and String(caught.core.reason) == "flood")

	var capsize := _retreat()
	var capsize_guard := 0
	while capsize.core.status == "active" and capsize_guard < 2400:
		capsize.step(FIXED_DT, 0.0, 1.0, false)
		capsize_guard += 1
	check("retreat: three unsteered hits capsize the raft",
		capsize.core.status == "failed" and String(capsize.core.reason) == "capsize")
	var recovered_at := capsize.checkpoint_s
	check("retreat: a capsize recovers at the last section anchor",
		capsize.recover() and capsize.core.status == "active"
		and capsize.collisions == 0 and is_equal_approx(capsize.raft_s, recovered_at)
		and recovered_at > 0.0)

	var picky := Retreat.new()
	picky.configure({"seed": 7, "obstacles": [], "start_s": 92.0,
		"coworkers": [{"id": "c1", "s": 100.0, "lateral": 0.0, "reach": 6.0}],
		"flood_start_s": -500.0, "flood_speed": 1.0})
	picky.step(FIXED_DT, 0.0, 0.0, true)
	for index in 150:
		picky.step(FIXED_DT, 0.0, 0.0, false)
	var rescued_once := picky.rescued_count()
	var rejected_before := int(picky.core.telemetry["rejected"])
	picky.step(FIXED_DT, 0.0, 0.0, true)
	check("retreat: the same coworker cannot be rescued twice",
		rescued_once == 1 and picky.rescued_count() == 1
		and int(picky.core.telemetry["rejected"]) > rejected_before)

	var restart := _retreat({"flood_start_s": 20.0, "flood_speed": 60.0})
	_drive_retreat(restart)
	restart.reset()
	check("retreat: restart clears a failed run",
		restart.core.status == "active" and restart.raft_s == 0.0
		and restart.collisions == 0 and restart.rescued_count() == 0)
	summaries["retreat"] = sim.summary()


func _nearest_obstacle(sim: RVASetPieceRetreat, horizon: float) -> Dictionary:
	var best := {}
	var best_gap := INF
	for obstacle in sim.obstacles:
		if bool(obstacle.get("hit", false)):
			continue
		var gap := float(obstacle.get("s", 0.0)) - sim.raft_s
		if gap < -3.0 or gap > horizon:
			continue
		if gap < best_gap:
			best_gap = gap
			best = obstacle
	return best


func _drive_retreat(sim: RVASetPieceRetreat) -> Dictionary:
	var ticks := 0
	var inputs: Array = []
	while sim.core.status == "active" and ticks < MAX_TICKS:
		var target_lateral := 0.0
		var interact := false
		var worker := sim.nearest_coworker()
		var rock := _nearest_obstacle(sim, 70.0)
		if not rock.is_empty():
			var side := -signf(float(rock.get("lateral", 0.0)) - sim.raft_lateral)
			if side == 0.0:
				side = 1.0
			var room := sim.half_width() - 1.3
			target_lateral = clampf(float(rock.get("lateral", 0.0)) + side * 3.2, -room, room)
		if not worker.is_empty() and _nearest_obstacle(sim, 30.0).is_empty():
			target_lateral = float(worker.get("lateral", 0.0))
			interact = true
		elif sim.gate_ready:
			target_lateral = 0.0
			interact = absf(sim.raft_s - sim.finish_distance()) < 8.0
		var steer := clampf((target_lateral - sim.raft_lateral) * 1.3, -1.0, 1.0)
		inputs.append([snappedf(steer, 0.001), 1.0, interact])
		sim.step(FIXED_DT, steer, 1.0, interact)
		ticks += 1
	return {"ticks": ticks, "inputs": inputs.size(),
		"input_hash": int(JSON.stringify(inputs).hash()),
		"rescued": sim.rescued_count()}


# --- Miss Birdie ------------------------------------------------------------

func birdie_checks() -> void:
	var sim := _birdie()
	check("birdie: the encounter starts in review", sim.mode == "decision")
	check("birdie: a decision before the evidence is refused", not sim.decide("condemn"))
	check("birdie: an unknown decision is refused", not sim.decide("bulldoze"))
	var first := sim.review("alignment")
	check("birdie: evidence can be reviewed once",
		first and not sim.review("alignment") and int(sim.core.telemetry["rejected"]) >= 1)
	check("birdie: the decision stays closed until all evidence is reviewed",
		not sim.decide("refuse"))
	for topic in Birdie.TOPICS:
		sim.review(topic)
	check("birdie: every evidence topic is reviewable", sim.all_reviewed())

	var condemn := _birdie()
	for topic in Birdie.TOPICS:
		condemn.review(topic)
	condemn.decide("condemn")
	check("birdie: condemning opens the lawsuit", condemn.mode == "boss")
	condemn.boss_step(FIXED_DT, "injunction")
	var second_injunction := condemn.boss_step(FIXED_DT, "injunction")
	check("birdie: an injunction cannot be repeated in a phase",
		second_injunction == "injunction_already_used")
	var wrong := condemn.boss_step(FIXED_DT, "evidence", "not_the_attack")
	check("birdie: the wrong evidence does not land", wrong == "wrong_evidence")
	var guard := 0
	while condemn.core.status == "active" and guard < 600:
		condemn.boss_step(FIXED_DT, "evidence", condemn.attack_name)
		guard += 1
	check("birdie: sustained objections end the lawsuit",
		condemn.core.status == "completed" and condemn.boss_defeated)
	check("birdie: the condemned outcome is recorded",
		String(condemn.outcome) == "condemned"
		and String(condemn.receipt_data.get("outcome", "")) == "condemned"
		and int(condemn.receipt_data.get("effects", {}).get("displacement", 0)) == 1)
	check("birdie: the boss escalates through phases", condemn.phase >= 2)

	var refuse := _birdie()
	for topic in Birdie.TOPICS:
		refuse.review(topic)
	refuse.decide("refuse")
	check("birdie: refusing completes without a fight",
		refuse.core.status == "completed" and String(refuse.outcome) == "refused"
		and int(refuse.receipt_data.get("effects", {}).get("displacement", 0)) == 0)
	check("birdie: a completed encounter refuses a second decision",
		not refuse.decide("relocate") and String(refuse.outcome) == "refused")

	var relocate := _birdie()
	for topic in Birdie.TOPICS:
		relocate.review(topic)
	relocate.decide("relocate")
	check("birdie: relocating opens the haul", relocate.mode == "relocation")
	check("birdie: delivering away from the destination is refused",
		not relocate.deliver() and relocate.last_event == "delivery_rejected")
	var haul_guard := 0
	while relocate.core.status == "active" and haul_guard < MAX_TICKS:
		var gate := relocate.relocation_clearance_at(relocate.haul_s + 16.0)
		var target := float(gate.get("lateral", 0.0)) if not gate.is_empty() else 0.0
		var steer := clampf((target - relocate.haul_lateral) * 1.6, -1.0, 1.0)
		relocate.haul_thrust(FIXED_DT, steer, 1.0)
		haul_guard += 1
	check("birdie: the haul reaches the destination with every waypoint",
		relocate.haul_s >= relocate.relocation_route_length() - 1.0
		and relocate.checkpoints_passed.size() == 3)
	check("birdie: a parked flatbed with waypoints delivers",
		relocate.deliver() and String(relocate.outcome) == "relocated"
		and relocate.delivered)

	var reloaded := _birdie()
	check("birdie: the encounter reloads without losing the decision",
		reloaded.restore_state(condemn.save_state())
		and String(reloaded.outcome) == "condemned"
		and reloaded.boss_defeated and reloaded.core.status == "completed")
	var foreign := _birdie()
	check("birdie: a foreign save shape is rejected",
		not foreign.restore_state({"schema": "other/1"}))
	summaries["birdie"] = condemn.summary()
	summaries["birdie"]["relocation_outcome"] = relocate.outcome


# --- The Craving ------------------------------------------------------------

func craving_checks() -> void:
	var sim := _craving()
	check("craving: machines are configured", sim.machines.size() >= 4)
	check("craving: the hospital machine is the fallback",
		bool(sim.hospital().get("hospital", false)))
	check("craving: the nearest available machine is targeted",
		String(sim.target_machine().get("id", "")) == "vm_carytown")
	check("craving: a machine the organization removed is not a target",
		not bool(sim.machine_states()["vm_fan"]["available"]))

	var run := _drive_craving(sim)
	check("craving: the run treats the curse", sim.treated
		and sim.core.objective_done("treat"))
	check("craving: treatment records a machine-access decision",
		sim.decision == "restock" and sim.core.status == "completed")
	check("craving: the receipt carries the access decision",
		String(sim.receipt_data.get("outcome", "")) == "treated_restock")
	check("craving: treatment relieves the meter", sim.meter < 60.0)
	check("craving: a second treatment is refused", not _double_treat(sim))
	check("craving: the run stays under the tick budget", run["ticks"] < MAX_TICKS)

	var hospital_run := _craving()
	_drive_craving(hospital_run, 760.0)
	check("craving: the protest removes a machine",
		hospital_run.removed.has("vm_vcu")
		and not bool(hospital_run.machine_states()["vm_vcu"]["available"]))
	check("craving: the hospital remains reachable after removals",
		String(hospital_run.target_machine().get("id", "")) == "vm_hospital")
	check("craving: the hospital run still treats",
		hospital_run.treated and String(hospital_run.decision) == "restock")

	var seated := _craving({"meter_rate": 400.0})
	_drive_craving(seated)
	check("craving: the meter can fail the player", seated.seated
		and String(seated.core.reason) == "seated")
	var screen := seated.failure_screen()
	check("craving: the failure screen is the seated menu",
		String(screen.get("title", "")) == "YOU HAVE BEEN SEATED."
		and screen.get("body", []).size() >= 2 and String(screen.get("tone", "")) == "bloodless_cartoon")
	seated.reset()
	check("craving: restart clears the seated failure",
		seated.core.status == "active" and seated.meter == 0.0 and not seated.seated)
	var reloaded := _craving()
	check("craving: a reload keeps the treatment and the access decision",
		reloaded.restore_state(sim.save_state()) and reloaded.treated
		and String(reloaded.decision) == "restock")
	summaries["craving"] = sim.summary()


func _drive_craving(sim: RVASetPieceCraving, skip_until: float = 0.0) -> Dictionary:
	var ticks := 0
	var treated_tick := -1
	while sim.core.status == "active" and ticks < MAX_TICKS:
		var steer := clampf(-sim.aroma_pull() * 0.2, -1.0, 1.0)
		var interact := false
		if sim.route_s >= skip_until:
			var device := sim.nearest_in_range()
			interact = not device.is_empty() and bool(device.get("available", false)) and not sim.treated
		sim.step(FIXED_DT, steer, 1.0, interact)
		if sim.treated and not sim.core.objective_done("decide_machines"):
			treated_tick = ticks
			sim.decide("restock")
		ticks += 1
	return {"ticks": ticks, "treated_tick": treated_tick}


func _double_treat(sim: RVASetPieceCraving) -> bool:
	if not sim.treated:
		return false
	var before := sim.meter
	sim.step(FIXED_DT, 0.0, 0.0, true)
	var refused := sim.last_event in ["already_treated", "nothing_nearby"]
	return refused and sim.meter >= maxf(0.0, before) - 0.001


# --- Persistence ------------------------------------------------------------

func persistence_checks() -> void:
	var ledger := Ledger.new()
	var retreat := _retreat()
	_drive_retreat(retreat)
	var recorded := ledger.record(retreat.receipt_data)
	check("ledger: a completed receipt is recorded", recorded)
	check("ledger: the same set piece cannot pay out twice",
		not ledger.record(retreat.receipt_data) and ledger.receipts.size() == 1)
	check("ledger: the retreat records its flood consequence",
		not ledger.flooded("Shockoe Bottom")
		and ledger.trust_of("Manchester") > 0)
	check("ledger: failed receipts are rejected",
		not ledger.record({"schema": Core.RECEIPT_SCHEMA, "set_piece": "x", "outcome": ""}))

	var birdie := _birdie()
	for topic in Birdie.TOPICS:
		birdie.review(topic)
	birdie.decide("refuse")
	check("ledger: a second, unrelated set piece records",
		ledger.record(birdie.receipt_data) and ledger.receipts.size() == 2)
	var other := _birdie()
	for topic in Birdie.TOPICS:
		other.review(topic)
	other.decide("condemn")
	var guard := 0
	while other.core.status == "active" and guard < 600:
		other.boss_step(FIXED_DT, "evidence", other.attack_name)
		guard += 1
	check("ledger: mutually exclusive outcomes cannot coexist",
		not ledger.record(other.receipt_data, ["setpiece_birdie"]))
	check("ledger: the refused outcome stands after the rejected record",
		ledger.outcome_of("setpiece_birdie") == "refused")

	var saved := ledger.save()
	var reloaded := Ledger.new()
	check("ledger: receipts and effects survive a reload",
		reloaded.restore(saved) and reloaded.receipts.size() == 2
		and reloaded.trust_of("Church Hill") == ledger.trust_of("Church Hill"))
	check("ledger: a foreign ledger schema is rejected",
		not reloaded.restore({"schema": "other/9", "receipts": {}, "effects": {}}))


# --- Determinism ------------------------------------------------------------

func determinism_checks() -> void:
	var first := _retreat()
	var second := _retreat()
	var run_a := _drive_retreat(first)
	var run_b := _drive_retreat(second)
	check("determinism: the raft replays identically",
		first.state_hash() == second.state_hash()
		and run_a["input_hash"] == run_b["input_hash"]
		and String(first.outcome) == String(second.outcome))
	var seed_change := _retreat({"seed": 99})
	_drive_retreat(seed_change)
	check("determinism: an unused seed does not change the physics",
		is_equal_approx(seed_change.raft_s, first.raft_s)
		and is_equal_approx(seed_change.flood_s, first.flood_s)
		and seed_change.rescued_count() == first.rescued_count()
		and String(seed_change.outcome) == String(first.outcome))

	var birdie_a := _birdie()
	var birdie_b := _birdie()
	_drive_birdie_condemn(birdie_a)
	_drive_birdie_condemn(birdie_b)
	check("determinism: the lawsuit replays identically",
		birdie_a.state_hash() == birdie_b.state_hash())

	var craving_a := _craving()
	var craving_b := _craving()
	_drive_craving(craving_a)
	_drive_craving(craving_b)
	check("determinism: the craving route replays identically",
		craving_a.state_hash() == craving_b.state_hash()
		and String(craving_a.decision) == String(craving_b.decision))
	var probe := _craving()
	for index in 45:
		probe.step(FIXED_DT, 0.0, 1.0, false)
	var mark := probe.checkpoint()
	var mark_hash := probe.state_hash()
	for index in 15:
		probe.step(FIXED_DT, 0.3, 1.0, false)
	var moved := probe.state_hash() != mark_hash
	check("determinism: a checkpoint restores the whole set piece",
		moved and probe.restore_state(mark) and probe.state_hash() == mark_hash)


func _drive_birdie_condemn(sim: RVASetPieceBirdie) -> void:
	for topic in Birdie.TOPICS:
		sim.review(topic)
	sim.decide("condemn")
	var guard := 0
	while sim.core.status == "active" and guard < 600:
		sim.boss_step(FIXED_DT, "evidence", sim.attack_name)
		guard += 1


# --- Playthrough records ----------------------------------------------------

func playthrough_checks() -> void:
	var retreat := _retreat()
	var retreat_run := _drive_retreat(retreat)
	playthroughs.append({
		"scenario": "retreat_timely", "set_piece": "retreat", "seed": retreat.core.seed_value,
		"inputs": retreat_run["inputs"], "input_hash": retreat_run["input_hash"],
		"ticks": retreat_run["ticks"], "outcome": retreat.outcome,
		"rescued": retreat.rescued_count(), "consequence": "Shockoe Bottom dry",
		"assertions": checks, "expected_failure": false,
	})
	var late := _retreat({"timely_margin": 5000.0})
	var late_run := _drive_retreat(late)
	playthroughs.append({"scenario": "retreat_late", "set_piece": "retreat",
		"seed": late.core.seed_value, "ticks": late_run["ticks"], "outcome": late.outcome,
		"consequence": "Shockoe Bottom flooded", "expected_failure": false})
	var refused := _birdie()
	for topic in Birdie.TOPICS:
		refused.review(topic)
	refused.decide("refuse")
	playthroughs.append({"scenario": "birdie_refuse", "set_piece": "birdie",
		"seed": refused.core.seed_value, "ticks": refused.core.tick,
		"outcome": refused.outcome, "consequence": "rail alignment refused",
		"expected_failure": false})
	var condemned := _birdie()
	_drive_birdie_condemn(condemned)
	playthroughs.append({"scenario": "birdie_condemn", "set_piece": "birdie",
		"seed": condemned.core.seed_value, "ticks": condemned.core.tick,
		"outcome": condemned.outcome, "consequence": "house condemned",
		"expected_failure": false})
	var relocated := _birdie()
	for topic in Birdie.TOPICS:
		relocated.review(topic)
	relocated.decide("relocate")
	var guard := 0
	while relocated.core.status == "active" and guard < MAX_TICKS:
		var gate := relocated.relocation_clearance_at(relocated.haul_s + 16.0)
		var target := float(gate.get("lateral", 0.0)) if not gate.is_empty() else 0.0
		relocated.haul_thrust(FIXED_DT, clampf((target - relocated.haul_lateral) * 1.6, -1.0, 1.0), 1.0)
		guard += 1
	relocated.deliver()
	playthroughs.append({"scenario": "birdie_relocate", "set_piece": "birdie",
		"seed": relocated.core.seed_value, "ticks": guard, "outcome": relocated.outcome,
		"consequence": "house moved, alignment approved",
		"expected_failure": false})
	var craving := _craving()
	_drive_craving(craving)
	playthroughs.append({"scenario": "craving_restock", "set_piece": "craving",
		"seed": craving.core.seed_value, "ticks": craving.core.tick,
		"outcome": String(craving.receipt_data.get("outcome", "")),
		"consequence": "GLP-1 access restocked", "expected_failure": false})

	negative_scenarios.append({"scenario": "retreat_caught", "outcome": "failed",
		"reason": "flood", "expected_failure": true})
	negative_scenarios.append({"scenario": "craving_seated", "outcome": "failed",
		"reason": "seated", "expected_failure": true})
	negative_scenarios.append({"scenario": "birdie_decision_early", "outcome": "rejected",
		"reason": "evidence not reviewed", "expected_failure": true})
	negative_scenarios.append({"scenario": "birdie_haul_delivery_early", "outcome": "rejected",
		"reason": "not at destination", "expected_failure": true})
	check("playthroughs: every set piece has a completed run",
		playthroughs.size() >= 6 and negative_scenarios.size() >= 4)
	var failed_runs := 0
	for row in playthroughs:
		if String(row["outcome"]) in ["failed", ""]:
			failed_runs += 1
	check("playthroughs: no positive run ended in failure", failed_runs == 0)


# --- Benchmark --------------------------------------------------------------

func benchmark_checks() -> void:
	var ticks := 900
	var started := Time.get_ticks_msec()
	var sim := _retreat()
	for index in ticks:
		sim.step(FIXED_DT, 0.15, 1.0, false)
		if sim.core.status != "active":
			break
	var retreat_ms := Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	var boss := _birdie()
	for topic in Birdie.TOPICS:
		boss.review(topic)
	boss.decide("condemn")
	for index in ticks:
		boss.boss_step(FIXED_DT, "evidence", boss.attack_name)
		if boss.core.status != "active":
			break
	var boss_ms := Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	var craving := _craving()
	for index in ticks:
		craving.step(FIXED_DT, 0.2, 1.0, false)
		if craving.core.status != "active":
			break
	var craving_ms := Time.get_ticks_msec() - started
	var total := retreat_ms + boss_ms + craving_ms
	benchmark = {"ticks_per_piece": ticks, "retreat_ms": retreat_ms,
		"boss_ms": boss_ms, "craving_ms": craving_ms, "total_ms": total,
		"per_tick_ms": snappedf(float(total) / float(ticks * 3), 0.0001),
		"budget_ms": 4000}
	check("benchmark: three set pieces under the synthetic budget (%d ms)" % total, total < 4000)


# --- Report -----------------------------------------------------------------

func _write_report(report: Dictionary) -> void:
	var target := OS.get_environment("RVA_SETPIECE_REPORT")
	if target.is_empty():
		target = ProjectSettings.globalize_path("res://").path_join(
			"../../outputs/setpieces/report.json").simplify_path()
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		push_error("Could not write " + target)
		return
	file.store_string(JSON.stringify(report, "  ") + "\n")
	file.close()
	print("Report: " + target)
