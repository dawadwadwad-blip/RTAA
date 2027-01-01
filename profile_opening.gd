extends "res://tools/profile_ua1.gd"
var normal_pause:=false
func key(code:Key)->void:
	if code==KEY_F10:normal_pause=true
	await super.key(code)
func _process(delta:float)->bool:
	if is_instance_valid(session) and session.mode=="pause" and not normal_pause:
		print("Test resuming external pause")
		session.resume()
	return super._process(delta)
func fail(message:String)->void:
	var f:=FileAccess.open(OS.get_environment("APPDATA").path_join("partial.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(rows))
	f.close()
	super.fail(message)
