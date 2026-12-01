class_name RVADemoLayout
extends RefCounted

## Data for the synthetic integration neighborhood ("Pilot Demo Block").
##
## This is an **integration test neighborhood**, not Richmond geography. It sits
## on the existing synthetic four-district traffic grid
## (`traffic/synthetic_city.json`) so the demo reuses the real graph, signals and
## sidewalk geometry instead of inventing a second city. Blocks are 60 m apart;
## the usable interior of a block is x/z 10..50 inside each road corridor.
##
## Interaction sites are keyed by the campaign's `node` name, exactly as the
## Autumn trial maps them, so `autumn/autumn_campaign.json` stays the single
## authority for what an interaction is and this file only decides where it
## happens in the sandbox.

const CITY := "res://traffic/synthetic_city.json"

## Where a new session begins: Church Hill block, on the courtyard side of
## Miss Birdie's house (the house collider ends at z = 14, x = 20.5).
const START := Vector3(12.0, 0.0, 17.0)
const START_HEADING := 0.6

## Gladys is parked clear of the house, on the courtyard side of the block.
const GLADYS_START := Vector3(22.0, 0.0, 17.5)
const GLADYS_HEADING := -PI * 0.5

const DISTRICT_ORDER := ["church_hill", "shockoe_bottom", "downtown", "carytown"]

## Campaign interaction node -> world position. Every node the campaign uses is
## here; the integration suite fails if a campaign node has no site so a new
## interaction cannot silently land at the origin.
const SITES := {
	# A1 — Church Hill block, around Miss Birdie's house.
	"birdie": Vector3(15.0, 0.0, 16.0),
	"gladys": Vector3(21.0, 0.0, 16.0),
	"crate": Vector3(25.0, 0.0, 22.0),
	"notice": Vector3(15.0, 0.0, 24.0),
	"porch": Vector3(12.0, 0.0, 20.0),
	# A2 — The Fan stand-in, downtown block's yard.
	"hanover": Vector3(136.0, 0.0, 18.0),
	"skeleton": Vector3(142.0, 0.0, 22.0),
	"calendar": Vector3(146.0, 0.0, 18.0),
	"neighbor": Vector3(150.0, 0.0, 22.0),
	"ordinance": Vector3(154.0, 0.0, 18.0),
	# A3 — listening tour, Church Hill and Shockoe blocks.
	"church_wish": Vector3(16.0, 0.0, 78.0),
	"church_fear": Vector3(22.0, 0.0, 82.0),
	"church_notice": Vector3(28.0, 0.0, 78.0),
	"church_return": Vector3(16.0, 0.0, 86.0),
	"shockoe_wish": Vector3(76.0, 0.0, 78.0),
	"shockoe_fear": Vector3(82.0, 0.0, 82.0),
	"shockoe_notice": Vector3(88.0, 0.0, 78.0),
	"shockoe_return": Vector3(76.0, 0.0, 86.0),
	# A4 — block party permit, Carytown block (north half).
	"cary_request": Vector3(134.0, 0.0, 76.0),
	"cary_resident": Vector3(138.0, 0.0, 80.0),
	"cary_business": Vector3(142.0, 0.0, 76.0),
	"cary_rule": Vector3(146.0, 0.0, 80.0),
	"cary_hearing": Vector3(150.0, 0.0, 76.0),
	"cary_stamp": Vector3(154.0, 0.0, 80.0),
	"cary_return": Vector3(158.0, 0.0, 76.0),
	# A5 — folk festival, Carytown block (south half).
	"fest_stage": Vector3(164.0, 0.0, 96.0),
	"fest_gate": Vector3(158.0, 0.0, 100.0),
	"fest_shed": Vector3(152.0, 0.0, 104.0),
	"fest_vendor": Vector3(158.0, 0.0, 108.0),
	"fest_reception": Vector3(164.0, 0.0, 104.0),
}

## Buildings are integration geometry: block shells dressed with procedural
## props. Production façades are not claimed here.
const BUILDINGS := [
	# Church Hill block.
	{"label": "Miss Birdie's house", "at": Vector3(15.0, 0.0, 10.0), "size": Vector3(11.0, 4.4, 8.0), "tint": "paint_cream", "kind": "residential"},
	{"label": "Church Hill rowhouse", "at": Vector3(34.0, 0.0, 12.0), "size": Vector3(12.0, 5.2, 8.0), "tint": "brick", "kind": "residential"},
	{"label": "Corner store", "at": Vector3(42.0, 0.0, 26.0), "size": Vector3(10.0, 4.0, 10.0), "tint": "siding", "kind": "commercial"},
	{"label": "Church Hill rowhouse", "at": Vector3(30.0, 0.0, 44.0), "size": Vector3(14.0, 5.0, 8.0), "tint": "brick_dark", "kind": "residential"},
	# Shockoe block — municipal field office and loading.
	{"label": "Municipal Field Office", "at": Vector3(88.0, 0.0, 18.0), "size": Vector3(20.0, 6.2, 12.0), "tint": "paint_grey", "kind": "civic"},
	{"label": "Shockoe warehouse", "at": Vector3(76.0, 0.0, 28.0), "size": Vector3(12.0, 5.6, 10.0), "tint": "brick_dark", "kind": "commercial"},
	# Downtown block — The Fan stand-in.
	{"label": "Hanover Street house", "at": Vector3(142.0, 0.0, 12.0), "size": Vector3(14.0, 5.4, 9.0), "tint": "paint_blue", "kind": "residential"},
	{"label": "Downtown office", "at": Vector3(158.0, 0.0, 26.0), "size": Vector3(10.0, 6.8, 10.0), "tint": "concrete", "kind": "commercial"},
	# Church Hill north block — meeting hall.
	{"label": "Neighborhood Meeting Hall", "at": Vector3(32.0, 0.0, 94.0), "size": Vector3(16.0, 6.0, 10.0), "tint": "brick", "kind": "civic"},
	{"label": "Church Hill rowhouse", "at": Vector3(14.0, 0.0, 100.0), "size": Vector3(10.0, 4.6, 8.0), "tint": "siding", "kind": "residential"},
	# Shockoe north block.
	{"label": "Shockoe rowhouse", "at": Vector3(94.0, 0.0, 94.0), "size": Vector3(12.0, 5.0, 9.0), "tint": "paint_cream", "kind": "residential"},
	{"label": "Shockoe corner shop", "at": Vector3(78.0, 0.0, 102.0), "size": Vector3(10.0, 4.2, 8.0), "tint": "paint_red", "kind": "commercial"},
	# Carytown block — shops and the festival lot.
	{"label": "Carytown shop row", "at": Vector3(136.0, 0.0, 86.0), "size": Vector3(12.0, 4.4, 8.0), "tint": "paint_green", "kind": "commercial"},
	{"label": "Carytown cafe", "at": Vector3(146.0, 0.0, 90.0), "size": Vector3(10.0, 4.6, 8.0), "tint": "paint_cream", "kind": "commercial"},
	{"label": "Festival shed", "at": Vector3(148.0, 0.0, 108.0), "size": Vector3(8.0, 3.4, 6.0), "tint": "paint_grey", "kind": "civic"},
]

## Ground areas that read as places rather than streets.
const APRONS := [
	{"label": "PARKING", "at": Vector3(36.0, 0.0, 20.0), "size": Vector3(14.0, 0.05, 10.0), "tint": "asphalt"},
	{"label": "LOADING ZONE", "at": Vector3(100.0, 0.0, 34.0), "size": Vector3(12.0, 0.05, 8.0), "tint": "asphalt"},
	{"label": "FESTIVAL LOT", "at": Vector3(160.0, 0.0, 100.0), "size": Vector3(18.0, 0.05, 16.0), "tint": "concrete"},
	{"label": "CLUE YARD", "at": Vector3(146.0, 0.0, 20.0), "size": Vector3(14.0, 0.05, 10.0), "tint": "grass"},
]

## Landmark labels drawn in the world so the sandbox is legible on foot.
const SIGNS := [
	{"text": "MUNICIPAL FIELD OFFICE", "at": Vector3(88.0, 5.0, 24.6)},
	{"text": "NEIGHBORHOOD MEETING HALL", "at": Vector3(32.0, 5.0, 88.6)},
	{"text": "PARKING", "at": Vector3(36.0, 1.6, 25.4)},
	{"text": "LOADING ZONE", "at": Vector3(100.0, 1.6, 38.6)},
	{"text": "STANDING COMMITTEE YARD", "at": Vector3(146.0, 1.6, 15.4)},
	{"text": "FESTIVAL GROUNDS", "at": Vector3(160.0, 1.6, 92.4)},
	{"text": "INTEGRATION TEST NEIGHBORHOOD - NOT RICHMOND GEOGRAPHY", "at": Vector3(6.0, 4.0, 6.0)},
]

## Parked vehicles reuse the art catalogue's own models.
const PARKED := [
	{"id": "outback_pickup", "at": Vector3(33.0, 0.0, 24.0), "heading": PI * 0.5},
	{"id": "ambient_wagon", "at": Vector3(39.0, 0.0, 18.0), "heading": 0.0},
	{"id": "delivery_truck", "at": Vector3(98.0, 0.0, 33.0), "heading": PI * 0.5},
	{"id": "cargo_bike", "at": Vector3(146.0, 0.0, 36.0), "heading": 1.2},
	{"id": "ambient_hatch", "at": Vector3(162.0, 0.0, 101.0), "heading": 0.0},
]

## Street furniture placed along real sidewalk geometry: the world builder walks
## the graph's edges and drops these on both sidewalks.
const SIDEWALK_PROPS := ["streetlight", "bench", "trash_can", "mailbox", "fire_hydrant", "planter"]
const BLOCK_TREES := ["street_tree_autumn", "residential_tree", "shrub"]

## Campaign mission -> which part of the sandbox it happens in, for the HUD and
## for the test that geographies do not silently overlap.
const MISSION_AREAS := {
	"A1": "Church Hill block",
	"A2": "Downtown/Fan block",
	"A3": "Church Hill and Shockoe blocks",
	"A4": "Carytown block",
	"A5": "Carytown festival lot",
}


static func site(node: String) -> Vector3:
	return SITES.get(node, Vector3.ZERO)


static func site_exists(node: String) -> bool:
	return SITES.has(node)


static func area_for_mission(mission_id: String) -> String:
	return String(MISSION_AREAS.get(mission_id, "the sandbox"))


## The city graph, for callers that only need the grid (the demo world builds it
## once and passes the instance around).
static func load_graph():
	var graph = preload("res://traffic/rva_traffic_graph.gd").new()
	if not graph.load_file(CITY):
		push_error("Integration demo: " + graph.error)
		return null
	return graph
