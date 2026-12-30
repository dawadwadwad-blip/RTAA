extends RefCounted

static var reviews: Dictionary = {}
static var loaded := false

static func verified(b:Dictionary, s:Dictionary) -> bool:
	if not loaded:
		loaded=true
		var path=ProjectSettings.globalize_path("res://").path_join("../../data/ch_exterior_review.json").simplify_path()
		if FileAccess.file_exists(path):
			var records=JSON.parse_string(FileAccess.get_file_as_string(path))
			if records is Dictionary:reviews=records
	var id=b.get("id","")
	var r=reviews.get(id,{})
	if not r is Dictionary or r.get("status")!="verified_exterior" or str(r.get("match","")).strip_edges().is_empty():return false
	if r.get("address")!=s.get("address",id) or r.get("edge")!=s.get("edge"):return false
	var source=str(r.get("source",""))
	if source.begins_with("https://"):return source==s.get("reference_url") and r.get("house")==s.get("north26_house")
	if source.is_empty() or source!=source.get_file() or not source in s.get("photos",[]):return false
	var path=OS.get_environment("USERPROFILE").path_join("rva_streetview/church_hill").path_join(source)
	return FileAccess.file_exists(path) and FileAccess.get_sha256(path)==r.get("sha256")

static func shell(b:Dictionary,s:Dictionary) -> Dictionary:
	var result={"shell_only":true,"extension":s.get("extension",false),"edge":0,
		"eave":b.eave_height_m,"wall":"#989b99","door":"#989b99","trim":"#989b99",
		"material":"stucco","roof":"flat","rise":0.0,"cornice":"none","openings":[]}
	for key in ["min_grade","courtyard","roof_triangles"]:
		if s.has(key):result[key]=s[key]
	return result
