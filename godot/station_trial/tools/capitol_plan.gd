extends RefCounted
## Measured against the existing model, all heights relative to the portico floor.
const FLOOR := 2.7
const LEVEL := 6.82
const CENTER := Vector3(-1044.6,51.51,-839.36)
const HALF_WIDTH := 13.5
const HALF_DEPTH := 17.5
const WING := 28.6
const LINK := 16.65

static func basis() -> Basis:
	var right := Vector3(.785,0,.62).normalized()
	return Basis(right,Vector3.UP,right.cross(Vector3.UP))

# (offset along wall, center above floor, opening height)
static func openings(side:int, wing_sign:=0) -> Array[Vector3]:
	var slots:Array[Vector3] = []
	var end_wall := side%2==0
	var count := 2 if end_wall or wing_sign!=0 else 3
	for i in range(-count,count+1):
		if wing_sign!=0:
			if side==2+wing_sign: continue # inner wall faces the connector
			slots.append(Vector3(i*3.65,7.3-FLOOR,4.84))
		else:
			if (end_wall and i!=0) or (not end_wall and absf(i*4.35*(1 if side==3 else -1)-2)>9.):
				slots.append(Vector3(i*4.35,6.42-FLOOR,3.8))
			slots.append(Vector3(i*4.35,13.24-FLOOR,2.88))
	return slots

