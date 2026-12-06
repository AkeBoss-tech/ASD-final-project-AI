class_name PropLib
extends RefCounted
## Scenery meshes: Kenney racing-kit pieces plus procedural low-poly props.

const KIT := "res://assets/kenney_racing_kit/"
const KIT_PROPS := {
	"tree": ["treeLarge.glb", 7.0],
	"stand": ["grandStand.glb", 9.0],
	"flag": ["flagCheckers.glb", 6.0],
	"tent": ["tent.glb", 7.0],
	"light": ["lightPostLarge.glb", 9.0],
	"billboard": ["billboard.glb", 10.0],
}

static var _meshes := {}
static var _pre := {}

static func mesh_for(type: String, theme: Dictionary = {}) -> Mesh:
	var key := type + str(theme.get("ground", ""))
	if _meshes.has(key):
		return _meshes[key]
	var m: Mesh = null
	if KIT_PROPS.has(type):
		m = _kit_mesh(type)
	else:
		match type:
			"pine": m = _pine(false)
			"snowpine": m = _pine(true)
			"cactus": m = _cactus()
			"rock": m = _rock(Color(0.45, 0.4, 0.38))
			"spire": m = _spire()
			"building": m = _building()
			"lamp": m = _lamp()
			"mountain": m = _mountain(theme)
			"tower": m = _building()
			"cloudpuff": m = _cloud()
	_meshes[key] = m
	return m

static func pre_xform(type: String) -> Transform3D:
	if _pre.has(type):
		return _pre[type]
	return Transform3D.IDENTITY

static func _kit_mesh(type: String) -> Mesh:
	var info: Array = KIT_PROPS[type]
	var ps: PackedScene = load(KIT + info[0])
	if ps == null:
		return null
	var inst := ps.instantiate()
	var mesh: Mesh = null
	var stack := [inst]
	var combined := ArrayMesh.new()
	# Merge every MeshInstance3D in the piece (some have sub-meshes like flag poles).
	var found := []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			found.append(n)
		for c in n.get_children():
			stack.append(c)
	if found.size() == 1:
		mesh = found[0].mesh
	else:
		var base: MeshInstance3D = found[0]
		var inv := base.global_transform.affine_inverse() if base.is_inside_tree() else Transform3D.IDENTITY
		for mi in found:
			var rel := _rel_xform(mi, inst)
			for s in mi.mesh.get_surface_count():
				var st := SurfaceTool.new()
				st.create_from(mi.mesh, s)
				var arr := st.commit_to_arrays()
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var nrms = arr[Mesh.ARRAY_NORMAL]
				for v in verts.size():
					verts[v] = rel * verts[v]
				arr[Mesh.ARRAY_VERTEX] = verts
				if nrms is PackedVector3Array:
					for v in nrms.size():
						nrms[v] = (rel.basis * nrms[v]).normalized()
					arr[Mesh.ARRAY_NORMAL] = nrms
				combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				combined.surface_set_material(combined.get_surface_count() - 1, mi.mesh.surface_get_material(s))
		mesh = combined
		inv = inv
	# Centre the footprint on the origin and scale to world size.
	var aabb := mesh.get_aabb()
	if found.size() == 1:
		aabb = aabb
	var sc: float = info[1]
	var off := Vector3(-(aabb.position.x + aabb.size.x * 0.5), -aabb.position.y, -(aabb.position.z + aabb.size.z * 0.5))
	_pre[type] = Transform3D(Basis().scaled(Vector3.ONE * sc), off * sc)
	inst.free()
	return mesh

static func _rel_xform(n: Node3D, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t

static func _append(st: SurfaceTool, m: Mesh, xf: Transform3D) -> void:
	st.append_from(m, 0, xf)

static func _surf(meshes: Array) -> ArrayMesh:
	# meshes: [[PrimitiveMesh, Transform3D, Material], ...] grouped by material into surfaces.
	var am := ArrayMesh.new()
	var groups := {}
	for e in meshes:
		var key = e[2]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(e)
	for mat in groups:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for e in groups[mat]:
			st.append_from(e[0], 0, e[1])
		var arr := st.commit_to_arrays()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, mat)
	return am

static func _cone(r: float, h: float, seg: int = 7) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c

static func _cyl(r: float, h: float, seg: int = 6) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c

static func _pine(snow: bool) -> Mesh:
	var trunk := TrackMaterials.flat(Color(0.4, 0.26, 0.15))
	var leaf := TrackMaterials.flat(Color(0.12, 0.38, 0.2) if not snow else Color(0.15, 0.35, 0.25))
	var white := TrackMaterials.flat(Color(0.95, 0.97, 1.0))
	var parts := [[_cyl(0.35, 2.0), Transform3D(Basis(), Vector3(0, 1, 0)), trunk]]
	parts.append([_cone(3.2, 5.0), Transform3D(Basis(), Vector3(0, 4.0, 0)), leaf])
	parts.append([_cone(2.5, 4.0), Transform3D(Basis(), Vector3(0, 6.2, 0)), leaf])
	parts.append([_cone(1.7, 3.2), Transform3D(Basis(), Vector3(0, 8.2, 0)), white if snow else leaf])
	return _surf(parts)

static func _cactus() -> Mesh:
	var g := TrackMaterials.flat(Color(0.3, 0.55, 0.25))
	var parts := [[_cyl(0.5, 6.0, 8), Transform3D(Basis(), Vector3(0, 3, 0)), g]]
	parts.append([_cyl(0.35, 2.2, 8), Transform3D(Basis(), Vector3(1.0, 3.6, 0)), g])
	parts.append([_cyl(0.3, 1.0, 8), Transform3D(Basis(Vector3.FORWARD, PI / 2), Vector3(0.6, 2.6, 0)), g])
	parts.append([_cyl(0.3, 1.8, 8), Transform3D(Basis(), Vector3(-0.9, 4.2, 0)), g])
	parts.append([_cyl(0.28, 0.9, 8), Transform3D(Basis(Vector3.FORWARD, PI / 2), Vector3(-0.5, 3.4, 0)), g])
	return _surf(parts)

static func _rock(c: Color) -> Mesh:
	var s := SphereMesh.new()
	s.radius = 2.0
	s.height = 2.6
	s.radial_segments = 7
	s.rings = 4
	var m := TrackMaterials.flat(c)
	return _surf([[s, Transform3D(Basis().scaled(Vector3(1.4, 1.0, 1.1)), Vector3(0, 0.6, 0)), m]])

static func _spire() -> Mesh:
	var dark := TrackMaterials.flat(Color(0.16, 0.12, 0.12))
	var hot := TrackMaterials.flat(Color(1.0, 0.4, 0.05), 3.0)
	return _surf([[_cone(4.0, 18.0, 6), Transform3D(Basis(), Vector3(0, 9, 0)), dark], [_cone(1.1, 3.0, 6), Transform3D(Basis(), Vector3(0, 17.5, 0)), hot]])

static func _building() -> Mesh:
	var b := BoxMesh.new()
	b.size = Vector3(1, 1, 1)
	var m := TrackMaterials.shader_mat(TrackMaterials.WINDOWS)
	return _surf([[b, Transform3D(Basis(), Vector3(0, 0.5, 0)), m]])

static func _lamp() -> Mesh:
	var pole := TrackMaterials.flat(Color(0.2, 0.2, 0.25))
	var glow := TrackMaterials.flat(Color(1.0, 0.85, 0.5), 4.0)
	var head := BoxMesh.new()
	head.size = Vector3(0.6, 0.3, 2.2)
	return _surf([[_cyl(0.15, 7.0), Transform3D(Basis(), Vector3(0, 3.5, 0)), pole], [head, Transform3D(Basis(), Vector3(0, 7.0, -1.0)), glow]])

static func _mountain(theme: Dictionary) -> Mesh:
	var col: Color = theme.get("ground2", Color(0.4, 0.5, 0.4)).darkened(0.25)
	col = col.lerp(theme.get("fog", Color.WHITE), 0.35)
	var snow_cap: bool = theme.get("ground", Color.BLACK).v > 0.85 or theme.get("hazard", "") == ""
	var m := TrackMaterials.flat(col)
	var parts := [[_cone(1.0, 1.0, 6), Transform3D(Basis(), Vector3(0, 0.5, 0)), m]]
	if snow_cap:
		# Snow cap sits slightly proud of the rock so the surfaces never z-fight.
		parts.append([_cone(0.36, 0.37, 6), Transform3D(Basis(), Vector3(0, 0.83, 0)), TrackMaterials.flat(Color(0.95, 0.96, 1.0))])
	return _surf(parts)

static func _cloud() -> Mesh:
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.radial_segments = 10
	s.rings = 5
	var m := TrackMaterials.flat(Color(1, 1, 1), 0.4)
	return _surf([[s, Transform3D(), m]])
