extends SceneTree

## Headless tests for slice sequencing and authored road-segment states.
##
##   godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd
##
## All missions here are synthetic fixtures under res://tests/fixtures, never
## campaign content.

const CampaignState := preload("res://core/rva_campaign_state.gd")
const WorkOrder := preload("res://core/rva_work_order.gd")
const Catalog := preload("res://core/rva_mission_catalog.gd")
const SliceDirector := preload("res://core/rva_slice_director.gd")
const RoadState := preload("res://core/rva_road_state.gd")

const FIXTURES := "res://tests/fixtures"

var checks := 0
var failures := 0


func _initialize() -> void:
	slice_tests()
	road_tests()
	print("%d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("PASS: slice sequencing and authored road-state systems.")
	quit(0 if failures == 0 else 1)


func check(label: String, condition: bool) -> void:
	checks += 1
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		print("FAIL: " + label)


func drive(order, from_along: float, to_along: float, lateral: float = 0.0) -> void:
	var samples := maxi(1, int(ceil(absf(to_along - from_along) / 0.5)))
	for index in range(samples + 1):
		order.advance(lerpf(from_along, to_along, float(index) / float(samples)), lateral, 1.0)


func slice_tests() -> void:
	var missions := Catalog.load_missions(FIXTURES)
	check("slice: two fixture missions load", missions.size() == 2)
	if missions.size() != 2:
		return
	var definition = Catalog.load_json(FIXTURES + "/slice_fixture.json")
	var campaign = CampaignState.new()
	var order = WorkOrder.new()
	var director = SliceDirector.new()

	check("slice: unknown jobs are refused",
		not director.configure({"schema_version": 1, "slice_id": "bad", "jobs": ["M99"]}, missions))
	check("slice: configures", director.configure(definition, missions))
	check("slice: starts on the first job", director.current_mission_id() == "M90")
	check("slice: a later job is locked", not director.can_begin("M91", campaign))
	check("slice: the first job can begin", director.can_begin("M90", campaign))

	var completed := [false]
	director.slice_completed.connect(func() -> void: completed[0] = true)

	check("slice: begins the current job", director.begin_current(order, campaign))
	check("slice: method chosen", order.select_method("Kind"))
	drive(order, 12.0, 0.0)
	check("slice: first job completes", order.phase_name() == "COMPLETE" and order.pieces == 20)
	check("slice: outcome files once",
		order.file(campaign, {"helped_households": 1, "harmed_households": 0, "collateral": 0}))
	check("slice: an unfiled job cannot advance the slice", not director.note_filed("M91", campaign))
	check("slice: filing advances the slice", director.note_filed("M90", campaign))
	check("slice: the next job is current", director.current_mission_id() == "M91")
	check("slice: a duplicate filing is refused", not director.note_filed("M90", campaign))

	check("slice: a retry reoffers the current job",
		director.restart_current(order, campaign) and order.phase_name() == "OFFERED")
	check("slice: a retry keeps earned progress", director.completed_count() == 1)
	check("slice: the retried job still offers its method", order.select_method("Kind"))
	drive(order, 8.0, 0.0)
	check("slice: second job completes", order.phase_name() == "COMPLETE" and order.pieces == 12)
	check("slice: second outcome files",
		order.file(campaign, {"helped_households": 1, "harmed_households": 0, "collateral": 0}))
	check("slice: the last filing finishes the slice",
		director.note_filed("M91", campaign) and director.is_complete())
	check("slice: completion signal fired", completed[0])
	check("slice: no current job when complete", director.current_mission_id() == "")
	check("slice: both jobs are in the ledger",
		campaign.is_resolved("M90") and campaign.is_resolved("M91") and campaign.completed_work_orders == 2)

	var skipped = WorkOrder.new()
	check("slice: prerequisites block a skipped job",
		not skipped.begin(missions["M91"], CampaignState.new()))

	var saved = director.snapshot()
	var restored = SliceDirector.new()
	restored.configure(definition, missions)
	check("slice: restores a completed slice", restored.restore(saved, campaign) and restored.is_complete())
	check("slice: restores the filing count", restored.completed_count() == 2)
	check("slice: rejects a foreign slice",
		not restored.restore({"slice_id": "nope", "index": 0, "filed": []}, campaign))
	check("slice: rejects an out-of-range index",
		not restored.restore({"slice_id": "fixture_slice", "index": 9, "filed": []}, campaign))
	check("slice: rejects a filing missing from the ledger",
		not restored.restore({"slice_id": "fixture_slice", "index": 1, "filed": ["M90"]}, CampaignState.new()))

	var fresh = SliceDirector.new()
	fresh.configure(definition, missions)
	var resumed = CampaignState.new()
	resumed.apply_outcome("M90", "Church Hill", {"helped_households": 1})
	check("slice: a resumed save skips an already resolved job",
		fresh.restore({"slice_id": "fixture_slice", "index": 0, "filed": []}, resumed)
			and fresh.current_mission_id() == "M91")


func road_tests() -> void:
	var graph = Catalog.load_json(FIXTURES + "/road_segments.json")
	var road = RoadState.new()
	check("road: configures a fixture block", road.configure(graph) and road.segment_ids().size() == 3)
	check("road: fixture multi-use lane reads as a bike lane", road.state("seg_slave_trail") == "bike_lane")
	check("road: cars cannot use a bike lane", not road.allows("seg_slave_trail", "car"))
	check("road: bikes can", road.allows("seg_slave_trail", "bike"))
	check("road: foot can", road.allows("seg_slave_trail", "foot"))
	check("road: unknown segments are refused", not road.set_state("seg_missing", "closed"))
	check("road: unknown states are refused", not road.set_state("seg_main_east_1", "party_time"))

	check("road: one stroke arms one segment", road.set_state("seg_main_east_1", "closed"))
	check("road: a second stroke waits for the junction",
		not road.set_state("seg_main_east_1", "reversed"))
	check("road: the marking is not applied early", road.state("seg_main_east_1") == "normal")
	check("road: the pending state is visible to authoring",
		road.pending_state("seg_main_east_1") == "closed")
	check("road: the wrong junction applies nothing", road.commit("j_main_18th") == 0)
	check("road: the downstream junction applies it", road.commit("j_main_17th") == 1)
	check("road: the marking is now authoritative", road.state("seg_main_east_1") == "closed")
	check("road: closed blocks every mode",
		not road.allows("seg_main_east_1", "car") and not road.allows("seg_main_east_1", "foot"))
	check("road: closed blocks both directions",
		not road.traversable("seg_main_east_1", true) and not road.traversable("seg_main_east_1", false))
	check("road: the change is auditable", road.history().size() == 1)

	check("road: reversed arms and applies",
		road.set_state("seg_main_east_2", "reversed") and road.commit("j_main_18th") == 1)
	check("road: reversed blocks forward travel",
		not road.traversable("seg_main_east_2", true))
	check("road: reversed allows the reverse", road.traversable("seg_main_east_2", false))
	check("road: reversed still admits cars", road.allows("seg_main_east_2", "car"))
	check("road: no-op changes are refused", not road.set_state("seg_main_east_2", "reversed"))

	var saved = road.snapshot()
	var restored = RoadState.new()
	restored.configure(graph)
	check("road: restores authored states", restored.restore(saved) and restored.state("seg_main_east_1") == "closed")
	check("road: restores the audit trail", restored.history().size() == 2)
	check("road: rejects an unknown segment in a save",
		not restored.restore({"states": {"ghost": "normal"}, "pending": {}}))
	check("road: rejects an unknown state in a save",
		not restored.restore({"states": {"seg_main_east_1": "party_time"}, "pending": {}}))
	check("road: a rejected save keeps the graph",
		restored.state("seg_main_east_1") == "closed")
