extends RefCounted
## Production adapter for Miss Birdie's House receipts.
##
## Accepts only the authored Birdie receipt, pays its effects into the Pilot
## campaign state once, and keeps the receipt and accumulated ledger effects in
## the authoritative Pilot save. Duplicate or conflicting outcomes are refused
## without changing campaign state.

const RECEIPT_SCHEMA := "rva-setpiece-receipt/1"
const LEDGER_SCHEMA := "rva-setpiece-ledger/1"
const SET_PIECE_ID := "setpiece_birdie"
const DECISION_OUTCOMES := {"condemn": "condemned", "refuse": "refused", "relocate": "relocated"}


static func fresh_ledger() -> Dictionary:
	return {
		"schema": LEDGER_SCHEMA,
		"receipts": {},
		"effects": {
			"trust": {},
			"scandal": 0,
			"displacement": 0,
			"flood": {},
			"project": {},
			"calendar": 0,
		},
	}


static func receipt_problem(receipt: Variant) -> String:
	if not receipt is Dictionary:
		return "The set piece receipt is not a valid record."
	if String(receipt.get("schema", "")) != RECEIPT_SCHEMA:
		return "The set piece receipt has an unknown format."
	if String(receipt.get("set_piece", "")) != SET_PIECE_ID:
		return "Only Miss Birdie's House is accepted by this adapter."
	var outcome := String(receipt.get("outcome", ""))
	var decision := String(receipt.get("decision", ""))
	if not DECISION_OUTCOMES.has(decision) or String(DECISION_OUTCOMES[decision]) != outcome:
		return "The set piece outcome is not complete or authored."
	var objectives: Variant = receipt.get("objectives", null)
	if not objectives is Array:
		return "The set piece receipt is missing its objectives."
	var decide_done := false
	var resolve_done := false
	for entry: Variant in objectives:
		if not entry is Dictionary:
			return "The set piece receipt has an invalid objective."
		var id := String(entry.get("id", ""))
		var done := bool(entry.get("done", false))
		if id == "decide":
			decide_done = done
		elif id == "resolve":
			resolve_done = done
		if bool(entry.get("required", false)) and not done:
			return "The set piece receipt was completed before its objectives."
	if not (decide_done and resolve_done):
		return "The set piece receipt was completed before its objectives."
	var effects: Variant = receipt.get("effects", null)
	if not effects is Dictionary or not effects.get("trust", null) is Dictionary:
		return "The set piece receipt is missing its authored effects."
	return ""


static func valid_ledger(value: Variant) -> bool:
	if not value is Dictionary or String(value.get("schema", "")) != LEDGER_SCHEMA:
		return false
	var receipts: Variant = value.get("receipts", null)
	var effects: Variant = value.get("effects", null)
	if not receipts is Dictionary or not effects is Dictionary:
		return false
	if not effects.get("trust", null) is Dictionary or not effects.get("flood", null) is Dictionary \
			or not effects.get("project", null) is Dictionary:
		return false
	for key in ["scandal", "displacement", "calendar"]:
		if not effects.get(key) is int:
			return false
	for neighborhood: Variant in effects.trust:
		if not effects.trust[neighborhood] is int:
			return false
	for key: Variant in receipts:
		var entry: Variant = receipts[key]
		if not entry is Dictionary:
			return false
		if String(entry.get("schema", "")) != RECEIPT_SCHEMA or String(entry.get("outcome", "")).is_empty():
			return false
		if String(key) == SET_PIECE_ID and not receipt_problem(entry).is_empty():
			return false
	return true


## Applies a valid receipt to a candidate campaign state. Returns an empty string
## on success, or a reason when the candidate must be rejected untouched by the
## caller. Callers persist the candidate through the Pilot save transaction.
static func record(candidate: Dictionary, receipt: Variant) -> String:
	var problem := receipt_problem(receipt)
	if not problem.is_empty():
		return problem
	if not candidate.get("setpieces") is Dictionary:
		candidate["setpieces"] = fresh_ledger()
	if not valid_ledger(candidate.get("setpieces")):
		return "The saved set piece ledger is not compatible."
	var ledger: Dictionary = candidate["setpieces"]
	var incoming: Dictionary = receipt
	var id := String(incoming.get("set_piece", ""))
	if ledger.receipts.has(id):
		var existing: Dictionary = ledger.receipts[id]
		if String(existing.get("outcome", "")) == String(incoming.get("outcome", "")):
			return "This set piece outcome is already recorded."
		return "A different outcome for this set piece is already recorded."
	ledger.receipts[id] = incoming.duplicate(true)
	var effects: Dictionary = incoming.get("effects", {})
	_apply_ledger(ledger.effects, effects)
	_apply_campaign(candidate, effects)
	return ""


static func _apply_ledger(target: Dictionary, entry: Dictionary) -> void:
	var trust: Variant = entry.get("trust", {})
	if trust is Dictionary:
		for neighborhood: Variant in trust:
			var key := String(neighborhood)
			target["trust"][key] = int(target["trust"].get(key, 0)) + int(trust[neighborhood])
	target["scandal"] = int(target["scandal"]) + int(entry.get("scandal", 0))
	target["displacement"] = int(target["displacement"]) + int(entry.get("displacement", 0))
	target["calendar"] = int(target["calendar"]) + int(entry.get("calendar", 0))
	var flood: Variant = entry.get("flood", {})
	if flood is Dictionary:
		for neighborhood: Variant in flood:
			target["flood"][String(neighborhood)] = bool(flood[neighborhood])
	var project: Variant = entry.get("project", {})
	if project is Dictionary:
		for key: Variant in project:
			target["project"][String(key)] = project[key]


static func _apply_campaign(candidate: Dictionary, entry: Dictionary) -> void:
	var trust: Variant = entry.get("trust", {})
	if trust is Dictionary:
		for neighborhood: Variant in trust:
			var key := String(neighborhood)
			if candidate["trust"].has(key):
				candidate["trust"][key] = clampi(int(candidate["trust"][key]) + int(trust[neighborhood]), 0, 100)
	candidate["scandal"] = clampi(int(candidate["scandal"]) + int(entry.get("scandal", 0)), 0, 100)
	# The prototype calendar ends at August; authored cost saturates at that boundary.
	candidate["month"] = clampi(int(candidate["month"]) + int(entry.get("calendar", 0)), 0, 11)
