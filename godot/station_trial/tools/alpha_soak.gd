extends "res://tools/verify_alpha.gd"
var samples:Array[float]=[]
var memory:Array[int]=[]
var last_us:=0
var spikes:=0
var monitoring:=false

func _process(_delta:float)->bool:
	if monitoring:
		var now:=Time.get_ticks_usec()
		if last_us:
			var ms:float=(now-last_us)/1000.
			samples.append(ms)
			if ms>100:spikes+=1
			if samples.size()%300==0:memory.append(OS.get_static_memory_usage()/1048576)
		last_us=now
	return false

func finish():
	await key(KEY_1)
	if not require(session.mode=="playing","Resume failed"):return
	monitoring=true
	for i in 20:
		await key(KEY_E)
		if not require(driver.on_foot,"Loop exit "+str(i)):return
		var at:Vector3=driver.walker.global_position
		if not await walk_to(at+driver.heading()*1.2) or not await walk_to(at):return
		await ticks(100)
		await key(KEY_E)
		if not require(not driver.on_foot,"Loop reentry "+str(i)+" "+driver.interaction_hint.text+" "+str(driver.walker.global_position)+" "+str(driver.door_position(1.0))):return
		await ticks(120)
		if i%5==0: print("SOAK ",i," ",OS.get_static_memory_usage())
	monitoring=false
	samples.sort()
	evidence.frames=samples.size()
	evidence.memory_mib=memory
	evidence.spikes_over_100=spikes
	evidence.ms=[]
	for pct in [.5,.95,.99,1.]:
		evidence.ms.append(samples[ceili(pct*samples.size())-1])
	print("SOAK_RESULT ",JSON.stringify(evidence))
	quit()
