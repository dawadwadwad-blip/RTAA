extends Node3D
## Physical local promises and the map share one saved campaign record.

const RULES := preload("res://pilot_tour_rules.gd")
const MAP := preload("res://pilot_map.gd")
const TITLES := {"register": "Neighborhood register", "church_work": "Church Hill work point",
	"shockoe_work": "Shockoe work point"}
var driver: Node
var campaign: Node
var story: Node
var fixtures := {}
var receipts := {}
var marks := {}
var church_outcome_cues := {}
var notice: Label3D
var map: Node
var available := false


func place() -> void:
	if not driver.opening.spec.has("tour_fixtures"):
		return
	for id: String in driver.opening.spec.tour_fixtures:
		var point: Array = driver.opening.spec.tour_fixtures[id]
		var fixture := Node3D.new()
		add_child(fixture)
		fixture.global_position = Vector3(point[0], point[1], point[2])
		var facing := outward("Church Hill" if id == "church_work" else "Shockoe Bottom")
		fixture.rotation.y = atan2(facing.x, facing.z)
		driver.permit.fixture_box(fixture, Vector3(0, 0.55, 0), Vector3(0.06, 1.1, 0.06), Color("5b625e"))
		driver.permit.fixture_box(fixture, Vector3(0, 1.15, -0.05), Vector3(1.1, 0.5, 0.08), Color("29484c"))
		driver.permit.add_sign(fixture, TITLES[id], Vector3(0, 1.2, 0.01), Color("fff4d9"), 0.0013)
		receipts[id] = driver.permit.add_sign(fixture, "", Vector3(0, 0.99, 0.01), Color("e2c48d"), 0.0011)
		fixtures[id] = fixture
		if id != "register":
			var mark: MeshInstance3D = driver.permit.fixture_box(fixture, Vector3(0, 0.04, 0.3), Vector3(1.6, 0.035, 0.12), Color("b78e47"))
			marks[id] = mark
		if id == "church_work":
			receipts[id].position.z = 0.042
			driver.permit.fixture_box(fixture, Vector3(0, 0.81, -0.033),
				Vector3(1.1, 0.17, 0.066), Color("29484c"))
			var porch_notice: Label3D = driver.permit.add_sign(fixture, "PORCH CARE\nREPAIR LOG POSTED",
				Vector3(0, 0.81, 0.042), Color("efd5a0"), 0.001)
			var access_notice: Label3D = driver.permit.add_sign(fixture, "SHARED APPROACH\nKEEP THIS WAY CLEAR",
				Vector3(0, 0.81, 0.042), Color("b6e3d7"), 0.001)
			church_outcome_cues = {"porch_care": porch_notice, "clear_forecourt": access_notice}
			for cue: Label3D in church_outcome_cues.values():
				cue.hide()
	notice = driver.permit.add_sign(fixtures.register, "LOCAL COVENANT\nAWAITING SIGNATURES", Vector3(0, 1.8, 0.01), Color("fff4d9"), 0.0014)
	map = MAP.new()
	map.tour = self
	add_child(map)
	available = true


func outward(district: String) -> Vector3:
	if district == "Church Hill":
		return Vector3(driver.opening.spec.outward_xz[0], 0, driver.opening.spec.outward_xz[1])
	return -driver.permit.EAST


func work_id(district: String) -> String:
	return "church_work" if district == "Church Hill" else "shockoe_work"


func nearest() -> String:
	if not available or not driver.on_foot:
		return ""
	var at: Vector3 = driver.walker.global_position
	var best := ""
	var distance := 1.85
	for id: String in fixtures:
		if id != "register":
			var district := "Church Hill" if id == "church_work" else "Shockoe Bottom"
			if campaign.data.tour.districts[district].stage not in ["supplied", "implemented", "reviewed"]:
				continue
		var gap := at.distance_to(fixtures[id].global_position)
		if gap < distance and driver.permit.reachable(fixtures[id], at, driver.STREET_MASK | driver.TRUCK_LAYER):
			best = id
			distance = gap
	return best


func _process(_delta: float) -> void:
	if not available:
		return
	var at: Vector3 = driver.walker.global_position if driver.on_foot else driver.body.global_position
	for id: String in fixtures:
		fixtures[id].visible = at.distance_to(fixtures[id].global_position) < 100
	for district: String in RULES.DISTRICTS:
		var row: Dictionary = campaign.data.tour.districts[district]
		var id := work_id(district)
		var completed: bool = row.stage in ["implemented", "reviewed"]
		marks[id].visible = completed
		if id == "church_work":
			for choice: String in church_outcome_cues:
				church_outcome_cues[choice].visible = completed and row.promise == choice
		var receipt := "M  Offer a local promise"
		if not row.promise.is_empty():
			receipt = RULES.DISTRICTS[district].choices[row.promise].receipt if completed else "BRING THE WORK KIT"
		if district == "Shockoe Bottom" and completed:
			receipt += "\n" + ("LOADING BAY OPEN" if campaign.data.outcome == "keep" else "USE ALTERNATE CURB")
		receipts[id].text = receipt
	var count := RULES.signatures(campaign.data)
	notice.text = "LOCAL COVENANT\n%d / 2 SIGNATURES" % count
	if campaign.data.tour.ratified:
		notice.text += "\n" + ("RECORDED" if count == 2 else "FOLLOW-UP REQUIRED")


func talk(id: String) -> void:
	story.current = "tour_" + id
	if id == "register":
		story.display("Neighborhood register", "Record protections, complete a local promise and ask both residents to review it. Signatures require 60 Trust and Scandal below 10.")
		var row: Dictionary = campaign.data.tour.districts["Shockoe Bottom"]
		if row.stage == "offered":
			story.option("Collect the Shockoe work kit", commit.bind("collect", "Shockoe Bottom", ""))
		else:
			story.option("Review the Shockoe signature", signature_dialog.bind("Shockoe Bottom"))
		story.option("Read / publish protections", pledge_dialog)
		story.option("Ratify the local covenant", ratify_dialog)
	else:
		var district := "Church Hill" if id == "church_work" else "Shockoe Bottom"
		var row: Dictionary = campaign.data.tour.districts[district]
		story.display(TITLES[id], "Bring the borrowed kit and complete the promise written in the Compromise Map.\n\n" + receipts[id].text)
		if not row.promise.is_empty():
			var choice: Dictionary = RULES.DISTRICTS[district].choices[row.promise]
			story.text.text += "\n\n" + choice.benefit + "\nRemaining cost · " + choice.cost
		if row.stage == "supplied":
			story.option("Complete the local work · Trust +6", commit.bind("implement", district, ""))


func offer_dialog(district: String, choice: String) -> void:
	map.close()
	var spec: Dictionary = RULES.DISTRICTS[district].choices[choice]
	story.display(spec.title, spec.benefit + "\n\nCost · " + spec.cost + "\n\nComplete the work for 6 Trust, then obtain both resident reviews. A signature also requires 60 Trust, Scandal below 10 and published protections.")
	story.option("Record this promise", commit.bind("offer", district, choice))


func pledge_dialog() -> void:
	if map.is_open:
		map.close()
	story.display("Local protections", "Keep shared approaches clear. Displace no household through these two local promises. Record who benefits and who bears the remaining cost.")
	if not campaign.data.tour.pledge:
		story.option("Publish these protections", commit.bind("pledge", "", ""))
	else:
		story.text.text += "\n\nThese protections are already recorded."


func signature_dialog(district: String) -> void:
	var reasons := RULES.signature_reasons(campaign.data, district)
	story.display(district + " · Local signature", "\n".join(reasons) if not reasons.is_empty() else "Both residents reviewed the completed work. The local signature is eligible.")
	if campaign.data.tour.districts[district].signed:
		story.text.text += "\n\nThe signature is already recorded."
	elif reasons.is_empty():
		story.option("Request the local signature", commit.bind("sign", district, ""))


func ratify_dialog() -> void:
	story.display("Local covenant", "Record the Church Hill and Shockoe commitments together at this register. Both eligible signatures and the published protections are required. This completes the local Listening Tour chapter.")
	if not campaign.data.tour.ratified:
		story.option("Ratify the two-neighborhood covenant", commit.bind("ratify", "", ""))
	else:
		story.text.text += "\n\nThe local covenant is recorded."


func append_options(context: String) -> void:
	if not available:
		return
	var church: Dictionary = campaign.data.tour.districts["Church Hill"]
	if context == "crate" and church.stage == "offered":
		story.option("Collect the Church Hill work kit", commit.bind("collect", "Church Hill", ""))
	elif context == "porch" and campaign.data.seen.has("opening_debrief"):
		story.option("Review the Church Hill signature", signature_dialog.bind("Church Hill"))
	elif context in ["character", "affordable"] and church.stage in ["implemented", "reviewed"] and context not in church.reviews:
		story.option("Review the completed local promise", commit.bind("review", "Church Hill", context))
	elif context in ["delivery", "walking"]:
		var shockoe: Dictionary = campaign.data.tour.districts["Shockoe Bottom"]
		if shockoe.stage in ["implemented", "reviewed"] and context not in shockoe.reviews:
			story.option("Review the completed local promise", commit.bind("review", "Shockoe Bottom", context))
	# P5-01 first post-covenant return visit at an existing site.
	var return_district := ""
	if context in ["character", "affordable"]:
		return_district = "Church Hill"
	elif context in ["delivery", "walking"]:
		return_district = "Shockoe Bottom"
	if not return_district.is_empty() and RULES.return_visit_ready(campaign.data, return_district):
		story.option("Post-covenant return · remaining cost", return_visit_dialog.bind(return_district, context))


func return_visit_dialog(district: String, context: String) -> void:
	var reviewers: Array = RULES.DISTRICTS[district].reviewers
	var reviewer: String = context if context in reviewers else reviewers[0]
	var cost := RULES.remaining_cost(campaign.data, district)
	var response := RULES.return_response(campaign.data, district, reviewer)
	story.display("Post-covenant return · " + district,
		"Remaining cost · " + cost + "\n\n" + response)
	if campaign.data.tour.districts[district].get("returned", false):
		story.text.text += "\n\nThe return visit is already recorded."
	elif RULES.return_visit_ready(campaign.data, district):
		story.option("Record the return visit", commit.bind("return_visit", district, ""))


func action_fixture(action: String, district: String, reviewer: String) -> Node3D:
	if action == "ratify":
		return fixtures.register
	if action == "collect":
		return driver.opening.contacts.crate if district == "Church Hill" else fixtures.register
	if action == "implement":
		return fixtures[work_id(district)]
	if action == "sign":
		return driver.opening.contacts.porch if district == "Church Hill" else fixtures.register
	if action == "review":
		return driver.opening.contacts[reviewer] if district == "Church Hill" else story.people[reviewer]
	return null


func commit(action: String, district: String, value: String) -> void:
	var fixture := action_fixture(action, district, value)
	if fixture != null and (not driver.on_foot or not driver.permit.reachable(fixture, driver.walker.global_position, driver.STREET_MASK | driver.TRUCK_LAYER)):
		story.display("Return to the local fixture", "Use this action on foot beside its register, resident or work point.")
		return
	if not campaign.tour_action(action, district, value):
		story.display("Local record pending", campaign.error)
		story.option("Try again", commit.bind(action, district, value))
		return
	driver.sync_cargo()
	var detail := "The Church Hill and Shockoe commitments are recorded together. Their costs, work and resident reviews remain in the ledger." if action == "ratify" else guidance()
	if action == "review":
		var comments := {"character": "Mae · The existing porch still has a use. Keep its neighbors in the next plan too.",
			"affordable": "Ellis · I can see the work. A repaired approach still leaves the question of who can afford to stay.",
			"delivery": "Inez · The notice records the delivery arrangement. Crews still carry the remaining burden.",
			"walking": "Owen · Keep the shared approach clear after the sign goes up. We will be the people using it."}
		detail = comments[value] + "\n\n" + guidance()
	story.display("Local record saved", summary() + "\n\n" + detail)


func summary() -> String:
	return "Compromise Map · %d / 2 local signatures · %s" % [RULES.signatures(campaign.data),
		"covenant recorded" if campaign.data.tour.ratified else "covenant pending"]


func show_ledger() -> void:
	if map.is_open:
		map.close()
	var lines: Array[String] = []
	for record: Dictionary in campaign.data.tour.ledger:
		lines.append(campaign.MONTHS[record.month] + " · " + record.text)
	story.display("Local promise ledger", "\n".join(lines) if not lines.is_empty() else "No local commitments recorded.")
	story.text.add_theme_font_size_override("font_size", 15)


func next_fixture(district: String) -> Node3D:
	var row: Dictionary = campaign.data.tour.districts[district]
	if row.stage == "offered":
		return driver.opening.contacts.crate if district == "Church Hill" else fixtures.register
	if row.stage == "supplied":
		return fixtures[work_id(district)]
	if row.stage == "implemented":
		for reviewer: String in RULES.DISTRICTS[district].reviewers:
			if reviewer not in row.reviews:
				return driver.opening.contacts[reviewer] if district == "Church Hill" else story.people[reviewer]
	return driver.opening.contacts.porch if district == "Church Hill" else fixtures.register


func guidance() -> String:
	if not available:
		return ""
	var district: String = campaign.data.tour.active
	var row: Dictionary = campaign.data.tour.districts[district]
	if campaign.data.tour.ratified:
		return summary() + (" · Resolve the press record for eligible signatures." if RULES.signatures(campaign.data) < 2 else "")
	if RULES.signatures(campaign.data) == 2:
		var at: Vector3 = driver.walker.global_position if driver.on_foot else driver.body.global_position
		return "Local covenant · Ratify at the Franklin register · %d m" % roundi(at.distance_to(fixtures.register.global_position))
	if row.signed:
		return "Local tour · Track the other neighborhood on M, then return to the register."
	if row.stage == "none":
		return "M  Compromise Map · Choose a local promise"
	var action: String = {"offered": "collect the kit", "supplied": "complete the work",
		"implemented": "obtain resident reviews", "reviewed": "request the signature"}[row.stage]
	if district == "Church Hill":
		if row.stage == "offered":
			action = "Collect the kit at Birdie's crate"
		elif row.stage == "supplied":
			action = "Complete the work at the East Grace work point"
	var at: Vector3 = driver.walker.global_position if driver.on_foot else driver.body.global_position
	return "%s · %s · %d m" % [district, action, roundi(at.distance_to(next_fixture(district).global_position))]


func resume_position(checkpoint: String) -> Vector3:
	if not available:
		return Vector3.INF
	var district := "Church Hill" if checkpoint == "church_hill" else "Shockoe Bottom"
	if checkpoint not in ["church_hill", "franklin"] or campaign.data.tour.districts[district].stage == "none":
		return Vector3.INF
	return next_fixture(district).global_position + outward(district) * 0.8
