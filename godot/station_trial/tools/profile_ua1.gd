extends "res://tools/verify_alpha.gd"
var last:=0
var rows: Array=[]
func _process(_delta:float)->bool:
	if is_instance_valid(driver) and session.mode=="playing":
		var now:=Time.get_ticks_usec()
		if last:
			rows.append([float(now-last)/1000,driver.on_foot,OS.get_static_memory_usage(),Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),driver.speed])
		last=now
	else:
		last=0
	return false

func finish()->void:
	print("DISPLAY ",DisplayServer.get_name()," ",root.size," ",RenderingServer.get_rendering_device())
	var f:=FileAccess.open(OS.get_environment("APPDATA").path_join("frames.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(rows))
	f.close()
	super.finish()
