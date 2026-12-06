extends SceneTree
func _init() -> void:
	var td := TrackData.new(TrackDefs.get_track("og_circuit"))
	var ps: PackedScene = load("res://assets/tracks/track_2.glb")
	var mi: MeshInstance3D = ps.instantiate().find_children("*", "MeshInstance3D")[0]
	var sc := Vector3(8, 2, 8)
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx = arr[Mesh.ARRAY_INDEX]
		var hits := 0
		var near := 0
		var ex := []
		var hint := 0
		for t in range(0, idx.size(), 3):
			var c := (v[idx[t]] + v[idx[t+1]] + v[idx[t+2]]) * sc / 3.0
			if c.y < 0.3:
				continue
			hint = td.closest(c, hint, 400)
			var lat := absf(td.lateral(c, hint))
			if lat < td.half_w[hint] + 1.0:
				hits += 1
				if ex.size() < 4: ex.append(Vector3i(c))
			elif lat < td.half_w[hint] + 8.0:
				near += 1
		print(s, " ", mi.mesh.surface_get_material(s).resource_name, " on_track=", hits, " near=", near, " ", ex)
	quit()
