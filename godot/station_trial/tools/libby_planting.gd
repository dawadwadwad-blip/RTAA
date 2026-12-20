extends RefCounted
## Low, irregular masses for the planted strip and traffic island.
## Append to the street kit batches instead of spawning foliage nodes.
static func mound(kit, center: Vector3, radii: Vector3, finish: String) -> void:
	var tip := center+Vector3.UP*radii.y
	for i in 9:
		var a := i*TAU/9
		var b := (i+1)*TAU/9
		var p := center+radii*Vector3(cos(a),0,sin(a))
		var q := center+radii*Vector3(cos(b),0,sin(b))
		var u := center+radii*Vector3(0.72*cos(a),0.67+0.11*sin(3*a),0.72*sin(a))
		var v := center+radii*Vector3(0.72*cos(b),0.67+0.11*sin(3*b),0.72*sin(b))
		kit.face([p,q,v],finish)
		kit.face([p,v,u],finish)
		kit.face([u,v,tip],finish)
		kit.face([p,q,center-Vector3.UP*radii.y],finish)
