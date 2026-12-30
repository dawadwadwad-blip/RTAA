class_name RVACampaignState
extends RefCounted

## Engine-independent v2 Work Order ledger.
##
## Ports RVA::Campaign (Plugins/RVACivic/Source/RVACivic/Private/CivicCampaignRules.h)
## and the once-only bookkeeping of UCivicWorkOrderSubsystem to plain GDScript, so the
## Godot build and the headless case runner share one authority. Nothing in this file
## may depend on a Node, the scene tree, input or rendering.

signal work_order_filed(mission_id: String, progress: Dictionary)

const MAX_TOTAL := 9223372036854775807
const MAX_DELTA := 2147483647
const STRAIN_MIN := 0
const STRAIN_MAX := 3
const COMPLIANCE_MIN := 0
const COMPLIANCE_MAX := 4
const UNCONFIGURED_THRESHOLD := -1

## Integer household counts recorded once per resolved Work Order.
var helped_households: int = 0
var harmed_households: int = 0
## Damaged property, distinct from households harmed.
var collateral: int = 0
## 0 none, 1 citation, 2 tow, 3 code enforcement, 4 police. The city-county
## handoff is a separate geographic rule and is not a fifth tier.
var compliance_tier: int = 0
var completed_work_orders: int = 0

var _resolved := PackedStringArray()
var _strain := {}
var _believers := PackedStringArray()
var _means := PackedStringArray()
var _committee_procedure := false


## Returns a whole int for JSON numbers and real ints, or null when the value is
## not an exact integer (Godot parses every JSON number as a float).
static func whole_number(value: Variant) -> Variant:
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT and is_finite(value) and value == floorf(value) \
			and absf(value) <= float(MAX_TOTAL):
		return int(value)
	return null


static func clamp_strain(current: int, delta: int) -> int:
	return clampi(current + delta, STRAIN_MIN, STRAIN_MAX)


static func clamp_compliance(current: int, delta: int) -> int:
	return clampi(current + delta, COMPLIANCE_MIN, COMPLIANCE_MAX)


## Applies one authored outcome. Every value is validated before any field
## changes, so a rejected outcome leaves the ledger exactly as it was.
func apply_outcome(mission_id: String, district: String, outcome: Dictionary) -> bool:
	if mission_id.is_empty() or district.is_empty() or _resolved.has(mission_id):
		return false
	if completed_work_orders >= MAX_TOTAL:
		return false
	# Fields default to zero exactly like FCivicWorkOrderOutcome in the plugin.
	var helped = whole_number(outcome.get("helped_households", 0))
	var harmed = whole_number(outcome.get("harmed_households", 0))
	var damage = whole_number(outcome.get("collateral", 0))
	var compliance_delta = whole_number(outcome.get("compliance_tier_delta", 0))
	var strain_delta = whole_number(outcome.get("district_strain_delta", 0))
	if helped == null or harmed == null or damage == null:
		return false
	if compliance_delta == null or strain_delta == null:
		return false
	if helped < STRAIN_MIN or harmed < STRAIN_MIN or damage < STRAIN_MIN:
		return false
	if helped > MAX_DELTA or harmed > MAX_DELTA or damage > MAX_DELTA:
		return false
	if absi(compliance_delta) > MAX_DELTA or absi(strain_delta) > MAX_DELTA:
		return false
	if helped_households > MAX_TOTAL - int(helped) \
			or harmed_households > MAX_TOTAL - int(harmed) \
			or collateral > MAX_TOTAL - int(damage):
		return false

	# Every check passed: apply the whole result together.
	helped_households += int(helped)
	harmed_households += int(harmed)
	collateral += int(damage)
	compliance_tier = clamp_compliance(compliance_tier, int(compliance_delta))
	_strain[district] = clamp_strain(strain(district), int(strain_delta))
	completed_work_orders += 1
	_resolved.append(mission_id)

	work_order_filed.emit(mission_id, to_dict())
	return true


func is_resolved(mission_id: String) -> bool:
	return not mission_id.is_empty() and _resolved.has(mission_id)


func strain(district: String) -> int:
	return int(_strain.get(district, STRAIN_MIN))


func unlock_contact(contact_id: String, means_wing: bool) -> bool:
	if contact_id.is_empty():
		return false
	var roster: PackedStringArray = _means if means_wing else _believers
	if roster.has(contact_id):
		return true
	roster.append(contact_id)
	return true


func unlock_committee_procedure() -> bool:
	_committee_procedure = true
	return true


## Thresholds arrive from tuning data. An unconfigured (-1) threshold keeps the
## restricted ending locked rather than inventing a default.
func is_ending_eligible(ending: String, thresholds: Dictionary = {}) -> bool:
	var third_max = whole_number(thresholds.get("third_alignment_max_collateral", UNCONFIGURED_THRESHOLD))
	var fixer_min = whole_number(thresholds.get("fixer_min_collateral", UNCONFIGURED_THRESHOLD))
	match ending:
		"Built":
			return true
		"Frozen":
			return _committee_procedure
		"Third Alignment":
			return third_max != null and third_max >= 0 \
				and collateral <= int(third_max) and not _believers.is_empty()
		"The Fixer":
			return fixer_min != null and fixer_min >= 0 \
				and collateral >= int(fixer_min) and not _means.is_empty()
	return false


func to_dict() -> Dictionary:
	var resolved: Array[String] = []
	for mission_id in _resolved:
		resolved.append(mission_id)
	var believers: Array[String] = []
	for contact_id in _believers:
		believers.append(contact_id)
	var means: Array[String] = []
	for contact_id in _means:
		means.append(contact_id)
	return {
		"helped_households": helped_households,
		"harmed_households": harmed_households,
		"collateral": collateral,
		"compliance_tier": compliance_tier,
		"completed_work_orders": completed_work_orders,
		"strain": _strain.duplicate(true),
		"resolved": resolved,
		"believers": believers,
		"means": means,
		"committee_procedure": _committee_procedure,
	}


## Restores a saved ledger. Invalid input is rejected without changing the
## current state, so a corrupt save cannot half-apply.
func restore(data: Dictionary) -> bool:
	var helped = whole_number(data.get("helped_households"))
	var harmed = whole_number(data.get("harmed_households"))
	var damage = whole_number(data.get("collateral"))
	var tier = whole_number(data.get("compliance_tier"))
	var completed = whole_number(data.get("completed_work_orders"))
	if helped == null or harmed == null or damage == null or tier == null or completed == null:
		return false
	if helped < 0 or harmed < 0 or damage < 0 or completed < 0:
		return false
	if tier < COMPLIANCE_MIN or tier > COMPLIANCE_MAX:
		return false
	var resolved = _string_list(data.get("resolved"))
	var believers = _string_list(data.get("believers"))
	var means = _string_list(data.get("means"))
	var strain_table = _strain_table(data.get("strain"))
	var committee = data.get("committee_procedure")
	if resolved == null or believers == null or means == null or strain_table == null:
		return false
	if typeof(committee) != TYPE_BOOL:
		return false
	if int(completed) != resolved.size():
		return false

	helped_households = int(helped)
	harmed_households = int(harmed)
	collateral = int(damage)
	compliance_tier = int(tier)
	completed_work_orders = int(completed)
	_resolved = resolved
	_believers = believers
	_means = means
	_strain = strain_table
	_committee_procedure = committee
	return true


static func _string_list(value: Variant) -> Variant:
	if typeof(value) != TYPE_ARRAY:
		return null
	var result := PackedStringArray()
	for item in value:
		if typeof(item) != TYPE_STRING:
			return null
		if item.is_empty() or result.has(item):
			return null
		result.append(item)
	return result


static func _strain_table(value: Variant) -> Variant:
	if typeof(value) != TYPE_DICTIONARY:
		return null
	var result := {}
	for district in value:
		if typeof(district) != TYPE_STRING or district.is_empty():
			return null
		var tier = whole_number(value[district])
		if tier == null or tier < STRAIN_MIN or tier > STRAIN_MAX:
			return null
		result[district] = int(tier)
	return result
