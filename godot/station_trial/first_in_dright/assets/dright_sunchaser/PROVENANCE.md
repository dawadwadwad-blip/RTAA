# Dright Sunchaser import

- Source branch: `art/dright-solar-car`
- Source commit: `9775529f1aa44f61e67d0a86e167800f9d924557`
- Source path: `godot/gameplay_core/art/dright/dright_solar_car.tscn`
- Imported copy: `res://first_in_dright/assets/dright_sunchaser/dright_solar_car.tscn` (byte-identical)
- Licence: project-procedural (no third-party meshes, textures or fonts)
- Engine: Godot 4.7.2, GL Compatibility renderer

The scene is data only (ArrayMesh, StandardMaterial3D, Label3D). It keeps the
15 animation pivots and both LOD groups from the art branch:

- Wheels: `Wheels/Wheel_FL`, `Wheel_FR`, `Wheel_RL`, `Wheel_RR`
- Wings: `Wings/Wing_L`, `Wings/Wing_R`
- Ailerons: `Wings/Wing_L/Aileron_L`, `Wings/Wing_R/Aileron_R`
- Wing propellers: `Wings/Wing_L/Prop_Wing_L`, `Wings/Wing_R/Prop_Wing_R`
- Rear propellers: `Propellers/Prop_Rear_L`, `Propellers/Prop_Rear_R`
- Elevators and rudder: `TailControls/Elevator_L`, `Elevator_R`, `Rudder`

Each pivot has `LOD0` (visible up to 36 m) and `LOD1` (visible from 36 m)
MeshInstance3D children. Do not rename these nodes. The art, builder, audit
and screenshots remain on the same branch under `godot/gameplay_core/art/dright/`.
