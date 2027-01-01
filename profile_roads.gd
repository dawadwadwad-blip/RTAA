extends "res://tools/verify_integrated_freeways.gd"
var rows:Array=[]
var last:=0
var section:=""
func _process(_dt:float)->bool:
	if section!="":
		var t:=Time.get_ticks_usec()
		if last:
			rows.append([(t-last)/1000.0,section,OS.get_static_memory_usage(),Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),driver.speed,str(driver.body.position)])
		last=t
	return false
func _drive_gladys(label:String, ways:Array, low:float, high:float, limit:int=900)->Dictionary:
	section=label
	last=0
	var res:=await super._drive_gladys(label,ways,low,high,limit)
	section=""
	print("TRACE ",root.size," ",res)
	var f:=FileAccess.open(OS.get_environment("APPDATA").path_join("road.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(rows))
	f.close()
	return res
