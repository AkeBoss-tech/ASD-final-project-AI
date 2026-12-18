extends RefCounted
## Compact rally coupe and long-tail prototype. Sections run nose to tail.
## Share the meshes between cars, leaving paint and light overrides to Car.

static var _bodies := {}
static var _wheel: ArrayMesh

static func make(prototype: bool) -> Node3D:
	var model := Node3D.new()
	if not _bodies.has(prototype):
		_bodies[prototype] = _body(prototype)
	var shell := MeshInstance3D.new()
	shell.mesh = _bodies[prototype]
	model.add_child(shell)
	if not _wheel:
		_wheel = _make_wheel()
	for side in [-1, 1]:
		for axle in [-1, 1]:
			var tire := MeshInstance3D.new()
			tire.name = "Wheel_%s_%s" % [side, axle]
			tire.mesh = _wheel
			tire.position = Vector3(side * 0.67, 0.3, axle * (0.98 if prototype else 0.85))
			model.add_child(tire)
	return model

static func _make_wheel() -> ArrayMesh:
	var parts := []
	var tire := TrackMaterials.flat(Color("101426"))
	var rim := TrackMaterials.flat(Color("e2ebf2"))
	for spec in [[0.30, 0.25, tire], [0.19, 0.26, rim], [0.135, 0.27, tire]]:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = spec[0]
		cylinder.bottom_radius = spec[0]
		cylinder.height = spec[1]
		cylinder.radial_segments = 16
		cylinder.rings = 0
		parts.append([cylinder, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3.ZERO), spec[2]])
	for i in 3:
		var spoke := BoxMesh.new()
		spoke.size = Vector3(0.28, 0.30, 0.032)
		parts.append([spoke, Transform3D(Basis(Vector3.RIGHT, i * PI / 3), Vector3.ZERO), rim])
	return PropLib.group_surfaces(parts)

# Each cross section gives z, half-width, sill height and roof height.
static func _loft(sections: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var last := PackedVector3Array()
	for s in sections:
		var ring := PackedVector3Array([
			Vector3(-s[1], s[2], s[0]), Vector3(s[1], s[2], s[0]),
			Vector3(s[1] * 0.87, s[3], s[0]), Vector3(-s[1] * 0.87, s[3], s[0])])
		if last.is_empty():
			for i in [0, 1, 2, 0, 2, 3]:
				st.add_vertex(ring[i])
		else:
			for i in 4:
				var j := (i + 1) % 4
				for v in [last[i], ring[i], ring[j], last[i], ring[j], last[j]]:
					st.add_vertex(v)
		last = ring
	for i in [0, 2, 1, 0, 3, 2]:
		st.add_vertex(last[i])
	st.generate_normals()
	# The painted trim uses indexed box meshes. Give the hull indices too
	# so the combined paint surface references its triangles.
	st.index()
	return st.commit()

static func _body(prototype: bool) -> ArrayMesh:
	var paint := TrackMaterials.flat(Color.WHITE)
	paint.resource_name = "paint"
	var glass := TrackMaterials.flat(Color("183450"), 0.0, 0.2)
	var trim := TrackMaterials.flat(Color("111527"))
	var front := TrackMaterials.flat(Color.WHITE)
	front.resource_name = "lightfront"
	var rear := TrackMaterials.flat(Color.RED)
	rear.resource_name = "lightback"
	var hull: Array
	var cabin: Array
	if prototype:
		hull = [[-1.55, 0.67, 0.18, 0.36], [-0.96, 0.78, 0.17, 0.62], [0.45, 0.71, 0.2, 0.65], [1.5, 0.78, 0.26, 0.69]]
		cabin = [[-0.87, 0.48, 0.59, 0.63], [-0.1, 0.42, 0.61, 1.01], [0.38, 0.42, 0.62, 1.02], [1.19, 0.46, 0.65, 0.71]]
	else:
		hull = [[-1.34, 0.69, 0.19, 0.61], [-0.48, 0.74, 0.18, 0.72], [1.3, 0.72, 0.2, 0.76]]
		cabin = [[-0.62, 0.64, 0.67, 0.72], [-0.15, 0.59, 0.70, 1.2], [0.65, 0.59, 0.71, 1.19], [1.05, 0.64, 0.72, 0.76]]
	var parts := [[_loft(hull), Transform3D.IDENTITY, paint], [_loft(cabin), Transform3D.IDENTITY, glass]]
	var box := BoxMesh.new()
	var block := func(at: Vector3, dimensions: Vector3, material: Material):
		parts.append([box, Transform3D(Basis.from_scale(dimensions), at), material])
	var nose: float = hull.front()[0]
	var tail: float = hull.back()[0]
	block.call(Vector3(0, 0.18, nose + 0.08), Vector3(1.52, 0.065, 0.29), trim)
	block.call(Vector3(0, 0.30, tail), Vector3(1.43, 0.12, 0.1), trim)
	if prototype:
		block.call(Vector3(0, 1.02, 1.38), Vector3(1.65, 0.07, 0.29), trim)
		block.call(Vector3(0, 0.57, tail), Vector3(1.19, 0.065, 0.045), rear)
	else:
		block.call(Vector3(0, 1.2, 0.26), Vector3(1.07, 0.06, 0.87), paint)
		block.call(Vector3(0, 0.43, nose), Vector3(0.67, 0.19, 0.04), trim)
		block.call(Vector3(0, 1.25, 0.67), Vector3(1.2, 0.06, 0.18), trim)
	for side in [-1, 1]:
		block.call(Vector3(side * 0.48, 0.3 if prototype else 0.47, nose), Vector3(0.27, 0.1, 0.045), front)
		block.call(Vector3(side * 0.51, 0.55, tail), Vector3(0.26, 0.135, 0.05), rear)
		block.call(Vector3(side * 0.71, 0.22, 0), Vector3(0.12, 0.10, 1.14), trim)
		if prototype:
			block.call(Vector3(side * 0.45, 0.84, 1.38), Vector3(0.065, 0.36, 0.16), trim)
			block.call(Vector3(side * 0.79, 1.02, 1.38), Vector3(0.06, 0.18, 0.35), paint)
		else:
			block.call(Vector3(side * 0.56, 0.95, 0.39), Vector3(0.115, 0.5, 0.09), paint)
	return PropLib.group_surfaces(parts)
