class_name RVASetPieceLedger
extends RefCounted

const Core := preload("rva_setpiece_core.gd")

## Campaign-facing record of set-piece outcomes.
##
## One receipt per set piece, so an outcome cannot be replayed for a second
## reward. Effects are accumulated into plain campaign-shaped buckets that the
## production campaign can read later without importing any set-piece code.

var receipts := {}
var effects := {
	"trust": {},
	"scandal": 0,
	"displacement": 0,
	"flood": {},
	"project": {},
	"calendar": 0,
}


func has_played(set_piece_id: String) -> bool:
	return receipts.has(set_piece_id)


func outcome_of(set_piece_id: String) -> String:
	var receipt: Dictionary = receipts.get(set_piece_id, {})
	return String(receipt.get("outcome", ""))


func record(receipt: Dictionary, mutually_exclusive_ids: Array = []) -> bool:
	var set_piece_id := String(receipt.get("set_piece", ""))
	if set_piece_id.is_empty() or receipts.has(set_piece_id):
		return false
	if String(receipt.get("schema", "")) != Core.RECEIPT_SCHEMA:
		return false
	var outcome := String(receipt.get("outcome", ""))
	if outcome.is_empty():
		return false
	for other in mutually_exclusive_ids:
		if String(other) == set_piece_id:
			continue
		if receipts.has(String(other)):
			return false
	receipts[set_piece_id] = receipt.duplicate(true)
	if outcome != "failed":
		_apply(receipt.get("effects", {}))
	return true


func _apply(entry: Variant) -> void:
	if not entry is Dictionary:
		return
	var data: Dictionary = entry
	var trust: Variant = data.get("trust", {})
	if trust is Dictionary:
		for neighborhood in trust:
			var current := int(effects["trust"].get(String(neighborhood), 0))
			effects["trust"][String(neighborhood)] = current + int(trust[neighborhood])
	effects["scandal"] = int(effects["scandal"]) + int(data.get("scandal", 0))
	effects["displacement"] = int(effects["displacement"]) + int(data.get("displacement", 0))
	effects["calendar"] = int(effects["calendar"]) + int(data.get("calendar", 0))
	var flood: Variant = data.get("flood", {})
	if flood is Dictionary:
		for neighborhood in flood:
			effects["flood"][String(neighborhood)] = bool(flood[neighborhood])
	var project: Variant = data.get("project", {})
	if project is Dictionary:
		for key in project:
			effects["project"][String(key)] = project[key]


func trust_of(neighborhood: String) -> int:
	return int(effects["trust"].get(neighborhood, 0))


func flooded(neighborhood: String) -> bool:
	return bool(effects["flood"].get(neighborhood, false))


func save() -> Dictionary:
	return {
		"schema": "rva-setpiece-ledger/1",
		"receipts": receipts.duplicate(true),
		"effects": effects.duplicate(true),
	}


func restore(data: Dictionary) -> bool:
	if String(data.get("schema", "")) != "rva-setpiece-ledger/1":
		return false
	var saved_receipts: Variant = data.get("receipts", {})
	var saved_effects: Variant = data.get("effects", {})
	if not saved_receipts is Dictionary or not saved_effects is Dictionary:
		return false
	receipts = (saved_receipts as Dictionary).duplicate(true)
	effects = (saved_effects as Dictionary).duplicate(true)
	return true


func summary() -> Dictionary:
	var outcomes := {}
	for key in receipts:
		outcomes[String(key)] = String(receipts[key].get("outcome", ""))
	return {
		"receipts": receipts.size(),
		"outcomes": outcomes,
		"trust": effects["trust"].duplicate(true),
		"scandal": int(effects["scandal"]),
		"displacement": int(effects["displacement"]),
		"calendar": int(effects["calendar"]),
		"flooded": effects["flood"].duplicate(true),
	}
