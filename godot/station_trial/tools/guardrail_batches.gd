extends RefCounted

# The hit handler hides a segment's Visual. Keep that contract while sharing
# the draw across nearby segments of the same material.
const CELL := 192.0
var _tiles := {}

func piece(visual: Node3D, pose: Transform3D, material: Material, size: Vector3, height: float) -> void:
	var cell := Vector2i(floori(pose.origin.x / CELL), floori(pose.origin.z / CELL))
	if not _tiles.has(cell):
		_tiles[cell] = {}
	var groups: Dictionary = _tiles[cell]
	if not groups.has(material):
		groups[material] = []
	var xform := pose * Transform3D(Basis.from_scale(size), Vector3.UP * height)
	groups[material].append([visual, xform])

func mount(parent: Node3D) -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	for groups: Dictionary in _tiles.values():
		for material: Material in groups:
			var entries: Array = groups[material]
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = box
			batch.instance_count = entries.size()
			for slot in entries.size():
				var visual: Node3D = entries[slot][0]
				var pose: Transform3D = entries[slot][1]
				batch.set_instance_transform(slot, pose)
				visual.visibility_changed.connect(func(): _sync_piece(visual, batch, slot, pose))
			var node := MultiMeshInstance3D.new()
			node.multimesh = batch
			node.material_override = material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(node)

static func _sync_piece(visual: Node3D, batch: MultiMesh, slot: int, pose: Transform3D) -> void:
	if not visual.visible:
		pose.basis = Basis.from_scale(Vector3.ZERO)
	batch.set_instance_transform(slot, pose)
