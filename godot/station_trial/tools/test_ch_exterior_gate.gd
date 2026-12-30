extends SceneTree

const Gate=preload("res://tools/ch_exterior_gate.gd")
const Builder=preload("res://tools/ch_reconstruct.gd")

func _initialize():
	var root=ProjectSettings.globalize_path("res://").path_join("../../data").simplify_path()
	var specs=JSON.parse_string(FileAccess.get_file_as_string(root.path_join("ch_26_massing.json")))
	var s=specs["CH-755104121"]
	var b=s.b
	if not Gate.verified(b,s):
		push_error("Reviewed house unavailable");quit(1);return
	var invalid=[]
	for field in ["address","reference_url","edge","north26_house"]:
		var changed=s.duplicate(true)
		changed.erase(field)
		invalid.append(changed)
	var other=specs["CH-755104581"].duplicate(true)
	other.photos=["nearby.jpg"]
	other.reference_url=s.reference_url
	other.status="verified_exterior"
	invalid.append(other)
	for candidate in invalid:
		if Gate.verified(candidate.b,candidate):
			push_error("Unverified detail allowed");quit(1);return
		for level in 3:
			var model=Builder.build(candidate.b,candidate,level)
			var names=[]
			for child in model.get_children():names.append(str(child.name))
			model.free()
			if names.size()!=2 or not names.has("Surf_stucco") or not names.has("Surf_roof"):
				push_error("Unexpected shell surfaces "+str(names));quit(1);return
	print("PASS approved exterior and ",invalid.size()," unverified cases across three LODs")
	quit()
