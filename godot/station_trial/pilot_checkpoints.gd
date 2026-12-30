extends RefCounted
## Fixed, sourced anchors avoid restoring a player into unloaded or obstructed space.

static func vehicle(network: Dictionary, checkpoint: String) -> Dictionary:
	if checkpoint == "church_hill" and not network.get("opening", {}).is_empty():
		return {"xz": network.opening.parking_xz, "direction": network.opening.tangent_xz}
	if checkpoint == "franklin":
		# Existing verified desk approach, on North 20th's supported asphalt.
		var at := Vector3(-305.7197, 0, -138.1128) + Vector3(0.778087, 0, 0.628157) * 2.15
		return {"xz": [at.x, at.z], "direction": [0.628157, -0.778087]}
	return {"xz": network.spawn_xz, "direction": network.spawn_direction_xz}


static func pedestrian(driver: Node) -> Vector3:
	if driver.tour != null:
		var at: Vector3 = driver.tour.resume_position(driver.campaign.data.session.checkpoint)
		if at.is_finite():
			return at
	if driver.campaign.data.session.checkpoint != "church_hill" or driver.opening == null:
		return Vector3.INF
	var opening: Node = driver.opening
	if opening.spec.is_empty():
		return Vector3.INF
	var outward := Vector3(opening.spec.outward_xz[0], 0, opening.spec.outward_xz[1])
	match driver.campaign.data.opening.stage:
		"battery", "cables":
			return opening.bonnet() + driver.heading() * 0.9
		"inspected", "chosen":
			return opening.contacts.crate.global_position + outward * 0.8
		"loaded":
			var first: String = driver.campaign.data.opening.first
			return opening.contacts[first].global_position + outward * 0.8
	return opening.contacts.porch.global_position + outward * 0.8
