extends SceneTree
func _init(): run.call_deferred()
func run():
 var world=load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
 world.get_node("FreeDrive").network.spawn_xz=[55.89,154.46]
 world.get_node("FreeDrive").network.spawn_direction_xz=[0.78,0.63]
 root.add_child(world)
 var driver=world.get_node("FreeDrive")
 await driver.session_ready
 var stream=world.get_node("GISLayers")
 print("HERE ",driver.body.global_position)
 stream.load_now(Vector3(52,31,179))
 for path in stream.loaded_paths():
  if not path.contains("buildings"):continue
  var layer=stream.resident_layer(path)
  var list=[]
  for child in layer.find_children("*","MeshInstance3D",true,false):
   if child.mesh==null:continue
   var box=child.global_transform*child.get_aabb()
   if box.grow(0.5).intersects(AABB(Vector3(34,30,155),Vector3(40,16,48))):list.append([layer.get_path_to(child),box])
  if list:print(path," ",list.size())
  if not path.contains("church_hill_ep000_nm001"): continue
  var n=layer.get_child(0).get_child(0)
  for ch in n.find_children("*","CollisionShape3D",true,false):print(ch.name," ",ch.transform," ",ch.get_parent().transform," ",ch.shape," ",ch.get_parent().collision_layer)
  for m in layer.find_children("*","MeshInstance3D",true,false):print(m.name," ",m.mesh.get_surface_count() if m.mesh else -1)
  print(n.name," ",n.global_transform," ",n.get_child_count())
  for i in n.mesh.get_surface_count():
   var a=n.mesh.surface_get_arrays(i)
   var hits={}
   for v in a[0]:
    var p=n.global_transform *v
    if Vector2(p.x,p.z).distance_to(Vector2(42.44,155.4))<1.0:hits[p]=1
   print(i," ",a[0].size()," ",hits.keys().slice(0,8))
  for m in layer.find_children("*","MultiMeshInstance3D",true,false):
   print(m.name," ",m.multimesh.instance_count)
 print("loaded ",stream.loaded_paths().size())
 world.queue_free()
 await process_frame
 quit()


