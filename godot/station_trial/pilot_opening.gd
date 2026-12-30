extends Node3D
## Day One uses cooked footprint anchors and the player's existing truck.

const TITLES := {"porch": "Miss Wilma · Church Hill", "character": "Mae · Character and views",
	"affordable": "Ellis · Room to stay", "crate": "Wilma's supply crate", "bonnet": "SUAV · Battery"}
const DAY_ONE_PLEDGE := "Nobody loses their home, parking spot or porch this year."
const PLEDGE_RETRY_STAGES := ["started", "chosen", "loaded", "delivered"]
var driver: Node
var campaign: Node
var story: Node
var spec: Dictionary
var contacts := {}
var receipt: Label3D
var battery: MeshInstance3D
var target_marker: MeshInstance3D


func place() -> void:
	spec = driver.network.get("opening", {})
	if spec.is_empty():
		return
	var outward := Vector3(spec.outward_xz[0], 0, spec.outward_xz[1])
	var facing := atan2(outward.x, outward.z)
	for id: String in spec.fixtures:
		var point: Array = spec.fixtures[id]
		var at := Vector3(point[0], point[1], point[2])
		if id == "crate":
			var fixture: Node3D = driver.permit.street_fixture("WilmaSupplies", at, outward)
			fixture.reparent(self)
			driver.permit.fixture_box(fixture, Vector3(0, 0.32, 0), Vector3(0.65, 0.64, 0.5), Color("53634c"))
			driver.permit.add_sign(fixture, "CABLES / PROGRAM PARCEL", Vector3(0, 0.85, 0), Color("fff4d9"), 0.0013)
			contacts[id] = fixture
		else:
			contacts[id] = story.create_contact(self, TITLES[id], at, facing)
	var porch: Node3D = contacts.porch
	driver.permit.fixture_box(porch, Vector3(0, 2.8, -0.3), Vector3(2.4, 0.14, 1.5), Color("4e5c54"))
	for side: float in [-1.05, 1.05]:
		driver.permit.fixture_box(porch, Vector3(side, 1.35, 0.15), Vector3(0.08, 2.7, 0.08), Color("d3c7ab"))
	receipt = driver.permit.add_sign(contacts.crate, "PROGRAM PARCEL\nAWAITING FIRST PORCH", Vector3(0, 1.25, 0), Color("fff4d9"), 0.0015)
	if spec.has("parking_sign"):
		var point: Array = spec.parking_sign
		var signpost: Node3D = driver.permit.street_fixture("WilmaParking", Vector3(point[0], point[1], point[2]), outward)
		signpost.reparent(self)
		driver.permit.fixture_box(signpost, Vector3(0, 0.6, 0), Vector3(0.06, 1.2, 0.06), Color("5b625e"))
		driver.permit.fixture_box(signpost, Vector3(0, 1.4, -0.06), Vector3(0.8, 0.5, 0.08), Color("29484c"))
		driver.permit.add_sign(signpost, "WILMA\nPARK HERE", Vector3(0, 1.4, 0), Color("fff4d9"), 0.0016)
	battery = driver.permit.fixture_box(driver.body, Vector3(0.54, 1.115, 1.807), Vector3(0.18, 0.10, 0.04), Color("91452d"))
	battery.visible = false
	target_marker = MeshInstance3D.new()
	var disk := CylinderMesh.new()
	disk.top_radius = 0.36
	disk.bottom_radius = 0.36
	disk.height = 0.018
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color(0.95, 0.75, 0.35, 0.55)
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disk.material = ink
	target_marker.mesh = disk
	add_child(target_marker)
	target_marker.hide()


func parking() -> Vector3:
	return Vector3(spec.parking_xz[0], 0, spec.parking_xz[1])


func bonnet() -> Vector3:
	return driver.body.global_position + driver.heading() * 2.6


func engine_blocked() -> bool:
	if spec.is_empty():
		return false
	var at: Vector3 = driver.body.global_position
	at.y = 0
	return campaign.data.opening.stage in ["battery", "inspected", "cables"] and at.distance_to(parking()) < 6.0


func nearest() -> String:
	if spec.is_empty() or not driver.on_foot:
		return ""
	var at: Vector3 = driver.walker.global_position
	if campaign.data.opening.stage in ["battery", "inspected", "cables", "started"] and engine_near_site() and at.distance_to(bonnet()) < 1.9:
		return "bonnet"
	var best := ""
	var distance := 1.85
	for id: String in contacts:
		var gap := at.distance_to(contacts[id].global_position)
		if gap < distance and driver.permit.reachable(contacts[id], at, driver.STREET_MASK | driver.TRUCK_LAYER):
			best = id
			distance = gap
	return best


func engine_near_site() -> bool:
	var at: Vector3 = driver.body.global_position
	at.y = 0
	return at.distance_to(parking()) < 6.0 and absf(driver.speed) < 0.15


func in_district() -> bool:
	if spec.is_empty():
		return false
	var anchor: Array = spec.hill_probes[0]
	var at: Vector3 = driver.walker.global_position if driver.on_foot else driver.body.global_position
	var delta := at - Vector3(anchor[0], at.y, anchor[2])
	return delta.dot(driver.permit.NORTH) >= -5 and delta.dot(driver.permit.EAST) >= -5


func _process(_delta: float) -> void:
	if spec.is_empty():
		return
	var origin: Vector3 = contacts.porch.global_position
	var focus: Vector3 = driver.walker.global_position if driver.on_foot else driver.body.global_position
	visible = focus.distance_to(origin) < 180
	battery.visible = campaign.data.opening.stage in ["battery", "inspected", "cables", "started", "chosen", "loaded", "delivered"] and focus.distance_to(origin) < 35
	var material := battery.material_override as StandardMaterial3D
	if material == null:
		material = StandardMaterial3D.new()
		battery.material_override = material
	material.albedo_color = Color("508c55") if campaign.data.opening.stage in ["started", "chosen", "loaded", "delivered"] else Color("d6a346")
	if campaign.data.opening.stage == "delivered":
		receipt.text = "DELIVERED\n" + ("MAE'S PORCH" if campaign.data.opening.first == "character" else "ELLIS'S PORCH")
	var target := nearest()
	target_marker.visible = not target.is_empty() and not story.opened
	if target_marker.visible:
		target_marker.global_position = (bonnet() if target == "bonnet" else contacts[target].global_position) + Vector3.UP * 0.035


func begin() -> void:
	if campaign.data.seen.has("opening_debrief"):
		story.display("Day One · Record", objective())
		return
	if campaign.data.opening.stage == "unstarted":
		if not campaign.act("opening_begin"):
			story.display("Opening record pending", campaign.error)
			return
	story.display("Day One · Route to Wilma",
		"Drive up North 21st from Grace to Broad. Follow Broad east to North 23rd, turn south to Grace, then head west toward 22nd. Park by Wilma's porch and approach on foot. Grace has no prepared driving link between 21st and 22nd.\n\n" + objective())


static func retry_available(stage: String, pledged: bool) -> bool:
	return not pledged and stage in PLEDGE_RETRY_STAGES


func talk(id: String) -> void:
	story.current = "opening_" + id
	match id:
		"porch":
			story.display("Wilma Hitchens · Day One", porch_line(campaign.data.opening.stage))
			match campaign.data.opening.stage:
				"unstarted", "meet":
					story.option("“It’s pronounced suave. Could I borrow your cables?”", meet)
				"started":
					story.option("Visit Mae's character-and-views porch first", choose.bind("porch_character"))
					story.option("Visit Ellis's affordable-homes porch first", choose.bind("porch_affordable"))
				"delivered":
					story.text.text += "\n\n" + objective()
					if not campaign.data.seen.has("opening_debrief"):
						story.option("Debrief the first listening visit", choose.bind("opening_debrief"))
				_:
					story.text.text += "\n\n" + objective()
			if retry_available(campaign.data.opening.stage, campaign.data.day_one_pledge):
				story.option("Make the Day One Pledge on camera", pledge)
		"bonnet":
			story.display("SUAV · Battery inspection", "The battery is weak. Wilma's cables will get SUAV moving. Inspect first, collect the cables at her crate, then return here on foot.")
			if campaign.data.opening.stage == "battery":
				story.option("Inspect the battery", choose.bind("opening_inspect"))
			elif campaign.data.opening.stage == "cables":
				story.option("Connect Wilma's cables and start SUAV", choose.bind("opening_start"))
			else:
				story.text.text += "\n\n" + objective()
		"crate":
			story.display("Wilma's supply crate", "Borrow the jumper cables, then carry one program parcel to the porch you promised first. Supplies stay here until you need them.")
			if campaign.data.opening.stage == "inspected":
				story.option("Borrow the jumper cables", choose.bind("opening_cables"))
			elif campaign.data.opening.stage == "chosen":
				story.option("Collect the program parcel", choose.bind("opening_load"))
			else:
				story.text.text += "\n\n" + objective()
		"character", "affordable":
			var body := ("I want the porches and the view to survive. But keeping a street beautiful means little if only visitors can afford it."
				if id == "character" else "I want neighbors to be able to stay. New money can repair a house and still make the rent impossible. Listen before you decide what saving this block means.")
			story.display(TITLES[id], body)
			if not campaign.listen("church_" + id):
				story.text.text += "\n\nListening note could not save. " + campaign.error
			if campaign.data.opening.stage == "loaded":
				story.option("Deliver the promised program parcel", choose.bind("deliver_" + id))
			else:
				story.text.text += "\n\n" + objective()

	if driver.tour != null:
		driver.tour.append_options(id)
	if id == "porch" and campaign.data.opening.stage == "delivered":
		story.option("Request a correction to the official pronunciation", pronunciation)


func pronunciation() -> void:
	story.display("Wilma Hitchens · Public comment", "Wilson: For the record, it’s one syllable. Suave.\n\nWilma: Who keeps the record?\n\nWilson: Technically, at a meeting of fewer than three people, the host.")
	story.option("Ask the host to read back the minutes", minutes.bind(true))
	story.option("Withdraw the motion and offer a ride", minutes.bind(false))


func minutes(read_back: bool) -> void:
	var reply := "Wilma: The gentleman from Su-Aive spoke at length. No action was taken."
	if not read_back:
		reply = "Wilma: Good. My neighbor has been waiting twenty minutes for a lift. Move that box off Su-Aive’s front seat."
	story.display("Wilma Hitchens · Minutes", reply)
	story.option("Return to the porch", talk.bind("porch"))


func meet() -> void:
	if not engine_near_site():
		story.display("Park SUAV safely nearby", "Stop beside Wilma's curb before asking for a jump-start. The truck must be within six metres of the marked parking approach.")
		return
	if campaign.data.opening.stage == "unstarted" and not campaign.act("opening_begin"):
		story.display("Opening record pending", campaign.error)
		return
	choose("opening_meet")


func pledge() -> void:
	if not driver.on_foot:
		story.display("Step out first", "Use Wilma's porch on foot.")
		return
	if campaign.data.day_one_pledge:
		story.display("Day One · The Pledge", "The Day One Pledge is already recorded.")
		return
	if not campaign.record_day_one_pledge():
		story.display("Pledge pending", campaign.error)
		return
	story.display("Day One · The Pledge",
		"On camera, Wilson makes the Day One Pledge: \"" + DAY_ONE_PLEDGE + "\"\n\n" + objective())


func choose(action: String) -> void:
	# The normal world entry points enforce reach, parking and being on foot.
	if not driver.on_foot:
		story.display("Step out first", "Use the nearby fixture on foot.")
		return
	if action in ["opening_inspect", "opening_start"] and (not engine_near_site() or driver.walker.global_position.distance_to(bonnet()) >= 1.9):
		story.display("Return to SUAV", "Inspect and connect the cables beside the stopped truck's bonnet.")
		return
	if not campaign.act(action):
		story.display("Opening record pending", campaign.error)
		return
	if action == "opening_start" and campaign.data.day_one_pledge:
		story.display("Day One · The Pledge",
			"On camera, Wilson makes the Day One Pledge: \"" + DAY_ONE_PLEDGE + "\"\n\n" + objective())
		driver.sync_cargo()
		return
	var body := objective()
	if action == "opening_meet":
		body = "Wilma: I heard you the first time. Now pop Su-Aive’s bonnet.\n\n" + body
	if campaign.data.opening.stage != "delivered":
		body += "\n\nChurch Hill Trust %d" % campaign.data.trust["Church Hill"]
	story.display("Day One · Progress recorded", body)
	driver.sync_cargo()


func objective() -> String:
	if spec.is_empty():
		return ""
	match campaign.data.opening.stage:
		"unstarted":
			return "J  Day One route to Wilma's Church Hill porch"
		"meet":
			return "Day One · Park by Wilma on East Grace and talk on foot."
		"battery":
			return "Day One · Inspect SUAV's bonnet on foot."
		"inspected":
			return "Day One · Borrow jumper cables from Wilma's crate."
		"cables":
			return "Day One · Return to SUAV's bonnet and connect the cables."
		"started":
			return "Day One · SUAV is running. Ask Wilma which porch to visit first."
		"chosen":
			return "Day One · Collect the program parcel from Wilma's crate."
		"loaded":
			return "Day One · Deliver the parcel to " + ("Mae's porch." if campaign.data.opening.first == "character" else "Ellis's porch.")
		"delivered":
			if campaign.data.seen.has("opening_debrief"):
				return "Day One complete · Drive to the Franklin field office."
			if not campaign.data.seen.has("church_character") or not campaign.data.seen.has("church_affordable"):
				return "Day One · Hear both neighbors, then return to Wilma."
			return "Day One · Return to Wilma for the listening debrief."
	return ""


func target_position() -> Vector3:
	match campaign.data.opening.stage:
		"battery", "cables":
			return bonnet() if engine_near_site() else parking()
		"inspected", "chosen":
			return contacts.crate.global_position
		"loaded":
			return contacts[campaign.data.opening.first].global_position
		"delivered":
			if campaign.data.seen.has("opening_debrief"):
				return driver.permit.desk.global_position
			if not campaign.data.seen.has("church_character"):
				return contacts.character.global_position
			if not campaign.data.seen.has("church_affordable"):
				return contacts.affordable.global_position
	return contacts.porch.global_position


func guidance() -> String:
	if spec.is_empty():
		return ""
	var at: Vector3 = driver.walker.global_position if driver.on_foot else driver.body.global_position
	return objective() + " · %d m" % roundi(at.distance_to(target_position()))


static func porch_line(stage: String) -> String:
	match stage:
		"unstarted", "meet":
			return "Sport Utility Administrative Vehicle? Well, Wilson, that’s a lot of title for a little Su-Aive that won’t start. Park it here and let’s have a look."
		"battery", "inspected", "cables":
			return "Su-Aive can have an opinion about its name when it can start itself. Check the bonnet and borrow the cables from my crate."
		"started":
			return "Hear that? Su-Aive’s got a voice. Now give somebody else a turn. Whose porch are you going to first?"
		"chosen", "loaded":
			return "I put the parcel in the crate. You can take Su-Aive if you like, but I’d walk."
		_:
			return "I heard Su-Aive coming up the hill. Tell me what the neighbors said. Their words, Wilson. Leave the brochure in the truck."
