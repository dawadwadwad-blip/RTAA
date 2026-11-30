extends RefCounted
## Authored rules for the two playable neighborhoods.

const DISTRICTS := preload("res://pilot_work_orders_data.gd").DISTRICTS
const STAGES := ["none", "offered", "supplied", "implemented", "reviewed"]


static func fresh() -> Dictionary:
	var districts := {}
	for name in DISTRICTS:
		districts[name] = {"promise": "", "stage": "none", "reviews": [], "signed": false, "returned": false}
	return {"active": "Church Hill", "cargo": "", "pledge": false, "ratified": false,
		"districts": districts, "ledger": []}


static func valid(value: Dictionary) -> bool:
	for key in fresh():
		if not value.has(key) or typeof(value[key]) != typeof(fresh()[key]):
			return false
	if not DISTRICTS.has(value.active) or value.cargo not in ["", "Church Hill", "Shockoe Bottom"]:
		return false
	var supplies := 0
	for name: String in DISTRICTS:
		var row: Variant = value.districts.get(name)
		if not row is Dictionary or not row.get("stage") in STAGES or not row.get("signed") is bool or not row.get("reviews") is Array:
			return false
		if row.stage == "none":
			if row.get("promise") != "":
				return false
		elif not DISTRICTS[name].choices.has(row.get("promise", "")):
			return false
		var unique := {}
		for reviewer: Variant in row.reviews:
			if reviewer not in DISTRICTS[name].reviewers or unique.has(reviewer):
				return false
			unique[reviewer] = true
		if row.stage == "reviewed" and unique.size() != 2:
			return false
		if (row.stage in ["none", "offered", "supplied"] and not unique.is_empty()) or (row.stage == "implemented" and unique.size() > 1):
			return false
		if row.signed and row.stage != "reviewed":
			return false
		if row.stage == "supplied":
			supplies += 1
			if value.cargo != name:
				return false
	if supplies != (0 if value.cargo.is_empty() else 1) or value.ledger.size() > 64:
		return false
	if value.ratified and (not value.pledge or not value.districts["Church Hill"].signed or not value.districts["Shockoe Bottom"].signed):
		return false
	for record: Variant in value.ledger:
		if not record is Dictionary or not record.get("text") is String or not record.get("month") is int:
			return false
		if record.month < 0 or record.month > 11:
			return false
	return true


# P5-01 first post-covenant return visit at an existing site.
static func remaining_cost(data: Dictionary, district: String) -> String:
	if not DISTRICTS.has(district):
		return ""
	var row: Dictionary = data.tour.districts[district]
	var promise: String = row.get("promise", "")
	if promise.is_empty() or not DISTRICTS[district].choices.has(promise):
		return ""
	return DISTRICTS[district].choices[promise].get("cost", "")


static func return_visit_ready(data: Dictionary, district: String) -> bool:
	if not DISTRICTS.has(district) or not data.tour.ratified:
		return false
	var row: Dictionary = data.tour.districts[district]
	return row.get("stage") == "reviewed" and not String(row.get("promise", "")).is_empty()


static func return_response(data: Dictionary, district: String, reviewer: String) -> String:
	if not return_visit_ready(data, district):
		return ""
	var reviewers: Array = DISTRICTS[district].reviewers
	if reviewer not in reviewers:
		return ""
	var promise: String = data.tour.districts[district].get("promise", "")
	var choices: Dictionary = DISTRICTS[district].choices
	if not choices.has(promise):
		return ""
	var responses: Dictionary = choices[promise].get("return_responses", {})
	return responses.get(reviewer, "")


# P5-01 milestone that CAN advance the calendar once verified. The current manual
# `act("month")` rehearsal remains in force; this only reports readiness.
static func calendar_milestone(data: Dictionary) -> Dictionary:
	var returned := PackedStringArray()
	var remaining := PackedStringArray()
	for name: String in DISTRICTS:
		if data.tour.districts[name].get("returned", false):
			returned.append(name)
		else:
			remaining.append(name)
	var districts_done := returned.size() == DISTRICTS.size()
	return {"id": "post_covenant_return", "ready": data.tour.ratified and districts_done,
		"returned": returned, "districts_required": DISTRICTS.keys(), "remaining": remaining}


static func milestone(data: Dictionary, district: String) -> String:
	if not DISTRICTS.has(district):
		return ""
	var rule: Dictionary = DISTRICTS[district].prerequisite
	match rule.kind:
		"first_delivery":
			return "" if data.seen.has("opening_debrief") else rule.message
		"franklin_hearing":
			return "" if not data.hearing.is_empty() and data.seen.has("delivery") and data.seen.has("walking") else rule.message
	return rule.message


static func signature_reasons(data: Dictionary, district: String) -> PackedStringArray:
	var reasons := PackedStringArray()
	if not DISTRICTS.has(district):
		reasons.append("This neighborhood has no authored local signature.")
		return reasons
	var gate := milestone(data, district)
	if not gate.is_empty():
		reasons.append(gate)
	var row: Dictionary = data.tour.districts[district]
	if row.stage != "reviewed":
		reasons.append("Complete the promise and obtain both resident reviews.")
	if data.trust[district] < 60:
		reasons.append("Reach 60 Trust. Current Trust is %d." % data.trust[district])
	if data.scandal >= 10:
		reasons.append("Resolve the press record. Scandal must be below 10.")
	if not data.tour.pledge:
		reasons.append("Publish the protections for shared access and residents.")
	return reasons


static func signatures(data: Dictionary) -> int:
	var count := 0
	for name: String in DISTRICTS:
		if data.tour.districts[name].signed and signature_reasons(data, name).is_empty():
			count += 1
	return count


static func change(data: Dictionary, action: String, district: String, value: String) -> String:
	if action == "pledge":
		if data.tour.pledge:
			return "The protections are already recorded."
		data.tour.pledge = true
	elif action == "ratify":
		if data.tour.ratified:
			return "The local covenant is already recorded."
		if signatures(data) != 2:
			return "Obtain both eligible local signatures before ratifying."
		data.tour.ratified = true
		data.session.checkpoint = "franklin"
	else:
		if not DISTRICTS.has(district):
			return "This neighborhood has no authored tour work."
		var row: Dictionary = data.tour.districts[district]
		if action == "track":
			data.tour.active = district
			return ""
		match action:
			"offer":
				var gate := milestone(data, district)
				if not gate.is_empty():
					return gate
				if row.stage != "none" or not DISTRICTS[district].choices.has(value):
					return "A local promise is already recorded or the choice is unavailable."
				row.promise = value
				row.stage = "offered"
			"collect":
				if row.stage != "offered" or not data.tour.cargo.is_empty() or data.opening.parcel:
					return "Offer a promise and finish carrying any existing parcel first."
				row.stage = "supplied"
				data.tour.cargo = district
			"implement":
				if row.stage != "supplied" or data.tour.cargo != district:
					return "Bring this neighborhood's work kit to its work point."
				row.stage = "implemented"
				data.tour.cargo = ""
				data.trust[district] = mini(100, data.trust[district] + 6)
			"review":
				if row.stage not in ["implemented", "reviewed"] or value not in DISTRICTS[district].reviewers or value in row.reviews:
					return "Complete the work and request each resident's review once."
				row.reviews.append(value)
				if row.reviews.size() == 2:
					row.stage = "reviewed"
			"sign":
				var reasons := signature_reasons(data, district)
				if not reasons.is_empty():
					return "\n".join(reasons)
				if row.signed:
					return "This signature is already recorded."
				row.signed = true
			"return_visit":
				# P5-01 first post-covenant return visit; residents answer remaining cost.
				if not return_visit_ready(data, district):
					return "Return after ratification, completed work and both resident reviews."
				if row.get("returned", false):
					return "The return visit is already recorded."
				row.returned = true
			_:
				return "Unknown local tour action."
		data.tour.active = district
		if action != "offer":
			data.session.checkpoint = "church_hill" if district == "Church Hill" else "franklin"
	var label := action.replace("_", " ").capitalize()
	var text := label + (" · " + district if not district.is_empty() else "")
	if not value.is_empty():
		text += " · " + value.replace("_", " ")
	data.tour.ledger.append({"month": data.month, "text": text})
	return ""
