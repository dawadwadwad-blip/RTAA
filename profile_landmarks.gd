extends "res://tools/verify_combined_river_landmarks.gd"
var rows:Array=[]
var last:=0
var section:=""
func _process(_dt:float)->bool:
	if section!="":
		var t:=Time.get_ticks_usec()
		if last:
			rows.append([(t-last)/1000.0,section,OS.get_static_memory_usage(),Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
		last=t
	return false
func _walk_wilson_to(fd:Node,walker:CharacterBody3D,target:Vector3,limit:int=480,dist:float=0.75)->Dictionary:
	section="Monumental" if target.distance_to(WICKHAM_ORIGIN)>100 else "Wickham"
	last=0
	var res:=await super._walk_wilson_to(fd,walker,target,limit,dist)
	section=""
	print("WALK ",root.size," ",res)
	var f:=FileAccess.open(OS.get_environment("APPDATA").path_join("walk.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(rows))
	f.close()
	return res
var campus_checked:=false
func _move_player_for_stream(fd:Node,truck:Node3D,pos:Vector3,n:int=60)->void:
	print("PREPOSITION ready=",fd.deferred_ready)
	for frame in 1800:
		if fd.deferred_ready:break
		await process_frame
	_check(fd.deferred_ready,"City ready before scripted positioning","city")
	if not campus_checked:
		campus_checked=true
		for part in ["VCUAdultOutpatientPavilion","VCUChildrensCampus","VCUMainHospitalCampus","AOPCollision","ChildrensCampusCollision","MainHospitalCampusCollision"]:
			var copies:=fd.get_parent().find_children(part,"",true,false)
			_check(copies.size()==1,part+" count="+str(copies.size()),"campus")
	await super._move_player_for_stream(fd,truck,pos,n)
