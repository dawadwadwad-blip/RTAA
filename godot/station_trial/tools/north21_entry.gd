extends RefCounted
## 214 N 21st. The fitted visual roof leaves original physics untouched.
const Roof := preload("res://tools/short_roofs.gd")
const Entry := preload("res://assets/north21/entry.scn")
const FIT := {"building":{"footprint_xz":{"coordinates":[[[-133.31762616650667,-254.2924065645784],[-139.3942609189544,-246.68717187130824],[-115.98754960799124,-228.13924081623554],[-109.91121156513691,-235.7333951704204],[-133.31762616650667,-254.2924065645784]]],"type":"Polygon"},"height_m":6.8,"height_source":"district_default","id":"osm/way/371544516","roof_m":34.245577119157474,"tags":{"addr:city":"Richmond","addr:housenumber":"214","addr:postcode":"23223","addr:state":"VA","addr:street":"North 21st Street","building":"yes","source":"esri_USDOT_Virgina"},"walls":[{"a_xz":[-133.31762616650667,-254.2924065645784],"b_xz":[-139.3942609189544,-246.68717187130824],"base_m":[24.51323597234036,24.53993102068998],"edge":0,"id":"osm/way/371544516/ring/0/edge/0","length_m":9.73473598277712,"outward_xz":[-0.7812471449380345,-0.6242218343875596],"ring":0,"roof_m":34.245577119157474,"shared":false,"street_facing":true},{"a_xz":[-139.3942609189544,-246.68717187130824],"b_xz":[-115.98754960799124,-228.13924081623554],"base_m":[24.53993102068998,27.22057259197798],"edge":1,"id":"osm/way/371544516/ring/0/edge/1","length_m":29.86469288002976,"outward_xz":[-0.6210655214028845,0.7837586478786458],"ring":0,"roof_m":34.245577119157474,"shared":false,"street_facing":true},{"a_xz":[-115.98754960799124,-228.13924081623554],"b_xz":[-109.91121156513691,-235.7333951704204],"base_m":[27.22057259197798,27.331243685664372],"edge":2,"id":"osm/way/371544516/ring/0/edge/2","length_m":9.725896584183063,"outward_xz":[0.7808179213559615,0.6247586523525347],"ring":0,"roof_m":34.245577119157474,"shared":false,"street_facing":true},{"a_xz":[-109.91121156513691,-235.7333951704204],"b_xz":[-133.31762616650667,-254.2924065645784],"base_m":[27.331243685664372,24.51323597234036],"edge":3,"id":"osm/way/371544516/ring/0/edge/3","length_m":29.871343264401457,"outward_xz":[0.6212981863549242,-0.7835742234352032],"ring":0,"roof_m":34.245577119157474,"shared":false,"street_facing":true}]},"cell_file":"buildings_rva_shockoe_bottom_em001_np000.scn","record":{"allow_raise":false,"area_m2":290.6226438428465,"building_id":"osm/way/371544516","evidence":"registered_lidar_single_band","outline_xz":[[-133.31762616650667,-254.2924065645784],[-139.3942609189544,-246.68717187130824],[-115.98754960799124,-228.13924081623554],[-109.91121156513691,-235.7333951704204]],"prior_roof_m":34.245577119157474,"roof_m":31.864}}

static func attach(path: String,layer: Node3D) -> void:
	var fit: Dictionary = FIT
	if path.get_file()!=fit.cell_file or layer.has_node("Entry214"): return
	var target := Roof.prepare(fit.record,fit.building)
	if target.is_empty(): return
	var edits := []
	for node: MeshInstance3D in layer.find_children("*","MeshInstance3D",true,false):
		if not node.mesh is ArrayMesh or node.find_children("*","CollisionShape3D",true,false).is_empty():
			continue
		var result := Roof.modify(node.mesh,Roof.relative_transform(node,layer),[target],path,false,false)
		if result.has("error"):
			push_warning(str(result.error))
			return
		if result.changed: edits.append([node,result.mesh])
	var area: float = target.record.area_m2
	if absf(target.roof_area-area)>maxf(.04,area*.002) or target.wall_triangles<2*target.edges.size():
		push_warning("214 N 21st shell changed. Recheck roof fit.")
		return
	for edit in edits:
		edit[0].mesh = edit[1]
	var detail := Entry.instantiate() as Node3D
	detail.name = "Entry214"
	layer.add_child(detail)
	detail.global_transform = Transform3D.IDENTITY
