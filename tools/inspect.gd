extends SceneTree
func _init():
	var paths = []
	for f in DirAccess.get_files_at("res://assets/kenney_car_kit"):
		if f.ends_with(".glb"): paths.append("res://assets/kenney_car_kit/" + f)
	paths.append("res://assets/lambo/CAR Model.glb")
	paths.append("res://assets/NISSANGTRFIXED.glb")
	for p in ["raceCarRed","treeLarge","treeSmall","ramp","barrierWhite","grandStand","pylon","lightPostModern","overhead","billboard","tent","flagCheckers","barrierRed","rail","fenceStraight","bannerTowerRed"]:
		paths.append("res://assets/kenney_racing_kit/%s.glb" % p)
	for p in paths:
		var ps = load(p)
		if ps == null: print("FAIL ", p); continue
		var n = ps.instantiate()
		root.add_child(n)
		var lines = []
		_walk(n, n, 0, lines)
		print("== ", p, "\n", "\n".join(lines))
		n.queue_free()
	quit()
func _walk(n, root_n, d, lines):
	var s = "  ".repeat(d) + n.name + " (" + n.get_class() + ")"
	if n is Node3D: s += " pos=" + str(n.position.snapped(Vector3.ONE*0.01)) + " rot=" + str(n.rotation_degrees.snapped(Vector3.ONE)) + " scl=" + str(n.scale.snapped(Vector3.ONE*0.01))
	if n is MeshInstance3D: s += " aabb=" + str(n.get_aabb())
	if d < 4: lines.append(s)
	for c in n.get_children(): _walk(c, root_n, d+1, lines)
