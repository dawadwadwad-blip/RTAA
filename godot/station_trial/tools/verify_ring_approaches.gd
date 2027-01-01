extends SceneTree
## Check the assembled network, including adjustments applied after the GIS bake.
const Network := preload("res://tools/metro_network.gd")
var ways := {}
var failures := 0

func _initialize() -> void:
	Network.load_network()
	for w in Network.ways:
		ways[int(w.id)] = w.pts
	var crossings := 0
	for upper in [38232562,38232563,38232564,38232566,38232567,38232568]:
		for lower in [-64118,-64123,-64124]:
			# The loop descends and returns beneath the flyover.
			if upper == 38232564 and lower == -64123:
				crossings += check_crossings(lower,upper)
			else:
				crossings += check_crossings(upper,lower)
	if crossings != 5:
		push_error("Expected four overpasses and one return beneath the flyover")
		failures += 1
	for id in [38232562,38232563,38232564,38232566,38232567,38232568,1042229492,1494289339]:
		for point in [ways[id][0],ways[id][-1]]:
			var linked := false
			for other in ways:
				if other != id and ways[other].has(point):
					linked = true
					break
			if not linked:
				push_error("Disconnected end %s on %d" % [point,id])
				failures += 1
	print("Ring approaches: ",crossings," crossings, ",failures," failures")
	quit(1 if failures else 0)

func xz(p: Array) -> Vector2:
	return Vector2(p[0],p[2])

func check_crossings(upper: int,lower: int) -> int:
	var count := 0
	for i in range(1,ways[upper].size()):
		var a: Array = ways[upper][i-1]
		var b: Array = ways[upper][i]
		for j in range(1,ways[lower].size()):
			var c: Array = ways[lower][j-1]
			var d: Array = ways[lower][j]
			var hit = Geometry2D.segment_intersects_segment(xz(a),xz(b),xz(c),xz(d))
			if hit == null:
				continue
			var high := lerpf(a[1],b[1],xz(a).distance_to(hit)/xz(a).distance_to(xz(b)))
			var low := lerpf(c[1],d[1],xz(c).distance_to(hit)/xz(c).distance_to(xz(d)))
			var clearance := high-low-(1.12 if upper < 0 else 1.35)
			print(upper," over ",lower," at ",hit," clear ",clearance)
			if clearance < 4.5:
				failures += 1
			count += 1
	return count
