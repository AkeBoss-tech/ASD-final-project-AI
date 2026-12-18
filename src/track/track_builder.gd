class_name TrackBuilder
extends RefCounted
## Turns a TrackData into a 3D scene: road ribbon, curbs, run-off, walls,
## embankments, ramps, boost pads, start gantry, scenery and environment.

const KIT := "res://assets/kenney_racing_kit/"
const WALL_H := 1.1
const WALL_COLLIDE_H := 10.0

var data: TrackData
var theme: Dictionary
var root: Node3D
var start_lights: Array[StandardMaterial3D] = []
var rng := RandomNumberGenerator.new()
var quality := 1
var has_ground := true

func build(track: TrackData, parent: Node3D, q: int = 1) -> Node3D:
	data = track
	theme = track.theme
	quality = q
	rng.seed = hash(track.def.id)
	has_ground = theme.hazard != "clouds"
	root = Node3D.new()
	root.name = "Track"
	parent.add_child(root)
	_ribbon()
	_ramps()
	_boost_pads()
	if not data.def.has("mesh"):
		_start_gantry()
	_ground()
	if data.def.has("mesh"):
		_backdrop()
	else:
		_scenery()
	return root

# --- road ribbon -------------------------------------------------------------

func _ribbon() -> void:
	var st_road := SurfaceTool.new()
	var st_curb := SurfaceTool.new()
	var st_run := SurfaceTool.new()
	var st_wall := SurfaceTool.new()
	var st_skirt := SurfaceTool.new()
	for st in [st_road, st_curb, st_run, st_wall, st_skirt]:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_floor_faces = PackedVector3Array()
	var wall_faces := PackedVector3Array()
	var n := data.count
	var edge := TrackData.CURB
	var run := TrackData.RUNOFF
	for i in n:
		var j := (i + 1) % n
		if data.in_gap[i] or data.in_gap[j]:
			continue
		var vi := float(i) * TrackData.SPACING
		var vj := vi + TrackData.SPACING
		var ci := data.pos[i]
		var cj := data.pos[j]
		var ri := data.right[i]
		var rj := data.right[j]
		var ui := data.up[i]
		var uj := data.up[j]
		var wi := data.half_w[i]
		var wj := data.half_w[j]
		# Road
		_quad(st_road, ci - ri * wi, ci + ri * wi, cj - rj * wj, cj + rj * wj, ui, uj, Vector2(0, vi), Vector2(1, vj), true)
		for side: float in [-1.0, 1.0]:
			var a_i := ci + ri * wi * side
			var b_i := ci + ri * (wi + edge) * side
			var a_j := cj + rj * wj * side
			var b_j := cj + rj * (wj + edge) * side
			var c_i := ci + ri * (wi + edge + run) * side
			var c_j := cj + rj * (wj + edge + run) * side
			if side < 0:
				_quad(st_curb, b_i, a_i, b_j, a_j, ui, uj, Vector2(0, vi), Vector2(1, vj), true)
				_quad(st_run, c_i, b_i, c_j, b_j, ui, uj, Vector2(0, vi), Vector2(1, vj), true)
			else:
				_quad(st_curb, a_i, b_i, a_j, b_j, ui, uj, Vector2(0, vi), Vector2(1, vj), true)
				_quad(st_run, b_i, c_i, b_j, c_j, ui, uj, Vector2(0, vi), Vector2(1, vj), true)
			# Wall (vertical)
			var top_i := c_i + Vector3.UP * WALL_H
			var top_j := c_j + Vector3.UP * WALL_H
			var wn := -ri * side
			_quad(st_wall, c_i, top_i, c_j, top_j, wn, wn, Vector2(0, vi), Vector2(1, vj))
			# Wall cap (a little thickness on top)
			var out_i := top_i + ri * side * 0.4
			var out_j := top_j + rj * side * 0.4
			_quad(st_wall, top_i, out_i, top_j, out_j, Vector3.UP, Vector3.UP, Vector2(0, vi), Vector2(1, vj))
			var hi_i := c_i + Vector3.UP * WALL_COLLIDE_H
			var hi_j := c_j + Vector3.UP * WALL_COLLIDE_H
			wall_faces.append_array([c_i, hi_i, c_j, hi_i, hi_j, c_j])
			# Embankment / skirt down to the ground.
			if false:
				var base_i := out_i - Vector3.UP * WALL_H
				var base_j := out_j - Vector3.UP * WALL_H
				if base_i.y > 0.25 or base_j.y > 0.25:
					var hor_i := Vector3(ri.x, 0, ri.z).normalized() * side
					var hor_j := Vector3(rj.x, 0, rj.z).normalized() * side
					var g_i := Vector3(base_i.x, -0.05, base_i.z) + hor_i * (base_i.y * 1.3 + 0.5)
					var g_j := Vector3(base_j.x, -0.05, base_j.z) + hor_j * (base_j.y * 1.3 + 0.5)
					var sn := (Vector3.UP + hor_i).normalized()
					# outer wall face down to ground then slope
					_quad(st_skirt, out_i, g_i, out_j, g_j, sn, sn, Vector2(0, vi), Vector2(1, vj))
	var night: float = 1.0 if theme.get("night", false) else 0.0
	if data.def.has("mesh"):
		_og_mesh(wall_faces)
		return
	_add_mesh(st_road, TrackMaterials.shader_mat(TrackMaterials.ROAD, {"base": theme.road, "night": night}), "Road")
	_add_mesh(st_curb, TrackMaterials.shader_mat(TrackMaterials.STRIPES, {"col_a": Color(0.9, 0.1, 0.1) if theme.wall2 != Color(0.9, 0.1, 0.1) else theme.wall2, "col_b": Color(0.95, 0.95, 0.95), "period": 3.0, "glow": 0.9 * night}), "Curbs")
	_add_mesh(st_run, TrackMaterials.shader_mat(TrackMaterials.GROUND, {"col_a": theme.runoff, "col_b": theme.runoff.darkened(0.12)}), "Runoff")
	_add_mesh(st_wall, TrackMaterials.shader_mat(TrackMaterials.STRIPES, {"col_a": theme.wall, "col_b": theme.wall2, "period": 6.0, "glow": 0.8 * night}), "Walls")
	_add_mesh(st_skirt, TrackMaterials.shader_mat(TrackMaterials.GROUND, {"col_a": theme.ground2.darkened(0.1), "col_b": theme.ground.darkened(0.2)}), "Embankment", false)
	# Collision
	var body := StaticBody3D.new()
	body.name = "TrackBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.0
	pm.bounce = 0.0
	body.physics_material_override = pm
	root.add_child(body)
	var fs := ConcavePolygonShape3D.new()
	fs.backface_collision = true
	fs.set_faces(_floor_faces)
	var c1 := CollisionShape3D.new()
	c1.shape = fs
	body.add_child(c1)
	var ws := ConcavePolygonShape3D.new()
	ws.backface_collision = true
	ws.set_faces(wall_faces)
	var c2 := CollisionShape3D.new()
	c2.shape = ws
	body.add_child(c2)

var _floor_faces := PackedVector3Array()

## Tracks built from an authored model (the original game's circuit): the
## model is the road and scenery; we only add invisible safety walls.
func _og_mesh(wall_faces: PackedVector3Array) -> void:
	var ps: PackedScene = load(data.def.mesh)
	var inst: Node3D = ps.instantiate()
	var sc: Array = data.def.get("mesh_scale", [1.0, 1.0, 1.0])
	inst.scale = Vector3(sc[0], sc[1], sc[2])
	inst.position.y = data.def.get("mesh_y", 0.0)
	root.add_child(inst)
	var body := StaticBody3D.new()
	body.name = "TrackBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.0
	pm.bounce = 0.0
	body.physics_material_override = pm
	root.add_child(body)
	for mi in inst.find_children("*", "MeshInstance3D"):
		var m: MeshInstance3D = mi
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality > 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var xf := inst.transform * _rel_to(m, inst)
		var faces := m.mesh.get_faces()
		for k in faces.size():
			faces[k] = xf * faces[k]
		var cs := ConcavePolygonShape3D.new()
		cs.backface_collision = true
		cs.set_faces(faces)
		var col := CollisionShape3D.new()
		col.shape = cs
		body.add_child(col)
	# No extra walls: the original model's own layout defines the track.

func _rel_to(n: Node3D, top: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != top:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n0: Vector3, n1: Vector3, uv0: Vector2, uv1: Vector2, collide: bool = false) -> void:
	# a = near-left, b = near-right, c = far-left, d = far-right (seen from the front side).
	st.set_normal(n0); st.set_uv(Vector2(uv0.x, uv0.y)); st.add_vertex(a)
	st.set_normal(n1); st.set_uv(Vector2(uv0.x, uv1.y)); st.add_vertex(c)
	st.set_normal(n0); st.set_uv(Vector2(uv1.x, uv0.y)); st.add_vertex(b)
	st.set_normal(n0); st.set_uv(Vector2(uv1.x, uv0.y)); st.add_vertex(b)
	st.set_normal(n1); st.set_uv(Vector2(uv0.x, uv1.y)); st.add_vertex(c)
	st.set_normal(n1); st.set_uv(Vector2(uv1.x, uv1.y)); st.add_vertex(d)
	if collide:
		_floor_faces.append_array([a, c, b, b, c, d])

func _add_mesh(st: SurfaceTool, mat: Material, nm: String, shadows: bool = true) -> MeshInstance3D:
	var mesh := st.commit()
	if mesh.get_surface_count() == 0:
		return null
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and quality > 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi

# --- ramps & pads ------------------------------------------------------------

func _ramps() -> void:
	var stripe := TrackMaterials.shader_mat(TrackMaterials.STRIPES, {"col_a": Color(1.0, 0.8, 0.0), "col_b": Color(0.1, 0.1, 0.1), "period": 1.6, "glow": 0.3})
	for r in data.ramps:
		var xf := data.xform_at(r.d, r.lat, 0.0)
		var hw: float = r.w * 0.5
		var hl: float = r.len * 0.5
		var h: float = r.h
		var lip := -0.08
		# Local wedge: rises from z=+hl (entry) to z=-hl (exit).
		var p := [
			Vector3(-hw, lip, hl), Vector3(hw, lip, hl),
			Vector3(-hw, h, -hl), Vector3(hw, h, -hl),
			Vector3(-hw, -0.4, -hl), Vector3(hw, -0.4, -hl),
			Vector3(-hw, -0.4, hl), Vector3(hw, -0.4, hl),
		]
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.transform = xf
		root.add_child(body)
		var shape := ConvexPolygonShape3D.new()
		shape.points = PackedVector3Array(p)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var slope_n := Vector3(0, 2 * hl, h).normalized()
		_quad(st, p[0], p[1], p[2], p[3], slope_n, slope_n, Vector2(0, 0), Vector2(1, r.len))
		# back face
		_quad(st, p[3], p[2], p[5], p[4], Vector3.BACK * -1, Vector3.BACK * -1, Vector2(0, 0), Vector2(1, 1))
		# sides
		_tri(st, p[0], p[2], p[4], Vector3.LEFT)
		_tri(st, p[1], p[5], p[3], Vector3.RIGHT)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = stripe
		body.add_child(mi)

func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, nrm: Vector3) -> void:
	for v in [a, b, c]:
		st.set_normal(nrm)
		st.set_uv(Vector2(v.x, v.z))
		st.add_vertex(v)

func _boost_pads() -> void:
	var mat := TrackMaterials.shader_mat(TrackMaterials.BOOST)
	for b in data.boosts:
		var xf := data.xform_at(b.d, b.lat, 0.05)
		var pm := PlaneMesh.new()
		pm.size = Vector2(b.hw * 2.0, b.hl * 2.0)
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.material_override = mat
		mi.transform = xf
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)

# --- start line ---------------------------------------------------------------

func _start_gantry() -> void:
	var xf := data.xform_at(0.0, 0.0, 0.03)
	var hw := data.half_w[0] + TrackData.CURB
	var pm := PlaneMesh.new()
	pm.size = Vector2(hw * 2.0, 3.0)
	var chk := MeshInstance3D.new()
	chk.mesh = pm
	var cm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = "shader_type spatial; render_mode unshaded; void fragment(){ vec2 g = floor(UV * vec2(16.0, 3.0)); ALBEDO = vec3(mod(g.x + g.y, 2.0) * 0.9 + 0.05); }"
	cm.shader = sh
	chk.material_override = cm
	chk.transform = xf
	root.add_child(chk)
	# Gantry
	var g := Node3D.new()
	g.transform = data.xform_at(0.0, 0.0, 0.0)
	root.add_child(g)
	var span := hw + TrackData.RUNOFF + 0.6
	var dark := TrackMaterials.flat(Color(0.15, 0.15, 0.18))
	for s in [-1.0, 1.0]:
		var pillar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.8, 8.0, 0.8)
		pillar.mesh = bm
		pillar.material_override = dark
		pillar.position = Vector3(span * s, 4.0, 0)
		g.add_child(pillar)
	var beam := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(span * 2.0 + 0.8, 1.6, 0.6)
	beam.mesh = bb
	var bmat := ShaderMaterial.new()
	var bsh := Shader.new()
	bsh.code = "shader_type spatial; void fragment(){ vec2 g = floor(UV * vec2(48.0, 4.0)); ALBEDO = vec3(mod(g.x + g.y, 2.0) * 0.9 + 0.05); }"
	bmat.shader = bsh
	beam.material_override = bmat
	beam.position = Vector3(0, 8.0, 0)
	g.add_child(beam)
	start_lights.clear()
	for k in 5:
		var lm := TrackMaterials.flat(Color(0.2, 0.02, 0.02), 0.0, 0.4)
		lm.emission_enabled = true
		lm.emission = Color(0, 0, 0)
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.45
		sm.height = 0.9
		sm.radial_segments = 12
		sm.rings = 6
		s.mesh = sm
		s.material_override = lm
		s.position = Vector3((k - 2) * 1.3, 6.7, 0.35)
		g.add_child(s)
		start_lights.append(lm)

func set_start_lights(red_count: int, green: bool) -> void:
	for k in start_lights.size():
		var m := start_lights[k]
		if green:
			m.albedo_color = Color(0.1, 1.0, 0.2)
			m.emission = Color(0.1, 1.0, 0.2)
			m.emission_energy_multiplier = 4.0
		elif k < red_count:
			m.albedo_color = Color(1.0, 0.1, 0.05)
			m.emission = Color(1.0, 0.1, 0.05)
			m.emission_energy_multiplier = 4.0
		else:
			m.albedo_color = Color(0.2, 0.02, 0.02)
			m.emission = Color(0, 0, 0)
			m.emission_energy_multiplier = 0.0

# --- ground & environment -------------------------------------------------------

func _ground() -> void:
	var b := data.bounds().grow(900.0)
	var center := b.get_center()
	if has_ground:
		_terrain(b)
		_bridges()
		if theme.hazard == "sea":
			var ocean := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = b.size
			ocean.mesh = plane
			ocean.position = Vector3(center.x, -1.8, center.y)
			ocean.material_override = TrackMaterials.shader_mat(TrackMaterials.WATER, {"col": Color("029fae")})
			ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(ocean)
	else:
		var pm2 := PlaneMesh.new()
		pm2.size = b.size * 2.0
		var sea := MeshInstance3D.new()
		sea.mesh = pm2
		sea.position = Vector3(center.x, data.min_y - 30.0, center.y)
		sea.material_override = TrackMaterials.shader_mat(TrackMaterials.CLOUDS)
		sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(sea)
	if has_ground and theme.hazard in ["river", "lava"]:
		for g in _ravines:
			var xf := data.xform_at(g.d, 0.0, 0.0)
			var pm3 := PlaneMesh.new()
			pm3.size = Vector2(260, g.len + 30.0)
			var w := MeshInstance3D.new()
			w.mesh = pm3
			var flat_b := Basis(Vector3.UP, atan2(-xf.basis.z.x, -xf.basis.z.z) + PI)
			w.transform = Transform3D(flat_b, Vector3(xf.origin.x, g.y + 2.5, xf.origin.z))
			if theme.hazard == "river":
				w.material_override = TrackMaterials.shader_mat(TrackMaterials.WATER)
			else:
				w.material_override = TrackMaterials.shader_mat(TrackMaterials.GROUND, {"col_a": Color(1.0, 0.35, 0.05), "col_b": Color(0.5, 0.08, 0.02), "lava": 1.0})
			w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(w)

# --- terrain ----------------------------------------------------------------------
# A heightfield that rises to meet raised roads (no floating ribbons), dips
# into canyons under jumps, and rolls into hills away from the circuit.

var _t_origin := Vector2.ZERO
var _t_cell := 5.0
var _t_nx := 0
var _t_nz := 0
var _t_h := PackedFloat32Array()
var _ravines: Array = []
# Packed arrays are values, so the splat lambdas write to members.
var support := PackedFloat32Array()
var cap := PackedFloat32Array()
var cut := PackedFloat32Array()

func height_at(x: float, z: float) -> float:
	if _t_nx == 0:
		return 0.0
	var fx := (x - _t_origin.x) / _t_cell
	var fz := (z - _t_origin.y) / _t_cell
	if fx < 0 or fz < 0 or fx >= _t_nx - 1 or fz >= _t_nz - 1:
		return -0.8
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var h00 := _t_h[iz * _t_nx + ix]
	var h10 := _t_h[iz * _t_nx + ix + 1]
	var h01 := _t_h[(iz + 1) * _t_nx + ix]
	var h11 := _t_h[(iz + 1) * _t_nx + ix + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

func _terrain(_outer: Rect2) -> void:
	var b := data.bounds().grow(260.0)
	_t_cell = 5.0 if quality > 0 else 8.0
	_t_origin = b.position
	_t_nx = int(b.size.x / _t_cell) + 2
	_t_nz = int(b.size.y / _t_cell) + 2
	var n := _t_nx * _t_nz
	support = PackedFloat32Array()
	cap = PackedFloat32Array()
	cut = PackedFloat32Array()
	support.resize(n)
	cap.resize(n)
	cut.resize(n)
	support.fill(-1000.0)
	cap.fill(1000.0)
	cut.fill(1000.0)
	var edge_extra := TrackData.CURB + TrackData.RUNOFF + 0.8
	# Hold a sandy shelf beyond the walls, then slope into the bay.
	var beach := 12.0 if theme.hazard == "sea" else 0.0
	# Ravines under gaps.
	_ravines.clear()
	for g in data.gaps:
		var y0 := data.pos[data.idx_of_dist(g.d0 - 2.0)].y
		var y1 := data.pos[data.idx_of_dist(g.d1 + 2.0)].y
		var glen: float = fposmod(g.d1 - g.d0, data.length)
		_ravines.append({"d": g.d0 + glen * 0.5, "len": glen, "y": minf(y0, y1) - 13.0})
	for i in range(0, data.count):
		var p := data.pos[i]
		var r := data.right[i]
		var hw := data.half_w[i]
		var edge := hw + edge_extra
		var low_y := p.y - absf(r.y) * edge - 0.35
		if data.in_gap[i]:
			var ry := low_y - 13.0
			for rv in _ravines:
				if absf(data.delta_dist(i * TrackData.SPACING, rv.d)) < rv.len * 0.5 + 2.0:
					ry = rv.y
			var f := data.fwd[i]
			var fh := Vector2(f.x, f.z).normalized()
			var rh := Vector2(-fh.y, fh.x)
			_splat(p, 140.0, func(k: int, dx: float, dz: float) -> void:
				var along := absf(dx * fh.x + dz * fh.y)
				if along > 3.2:
					return
				var lat := absf(dx * rh.x + dz * rh.y)
				var c := ry + maxf(0.0, lat - (hw + 14.0)) * 0.3
				cap[k] = minf(cap[k], c))
			continue
		if i % 2 == 1:
			continue
		var reach := edge + clampf((p.y + 5.0) * 1.8, 30.0, 90.0)
		var is_bridge := data.bridge[i] == 1
		_splat(p, reach, func(k: int, dx: float, dz: float) -> void:
			var d := sqrt(dx * dx + dz * dz)
			if d < edge + _t_cell * 1.3:
				cap[k] = minf(cap[k], low_y)
			if not is_bridge:
				support[k] = maxf(support[k], low_y - maxf(0.0, d - edge - beach) / 1.6)
				cut[k] = minf(cut[k], low_y + maxf(0.0, d - edge - 4.0) * 0.7))
	# Combine with rolling hills.
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.004
	noise.fractal_octaves = 4
	var amp: float = {"snow": 34.0, "forest": 22.0, "meadow": 12.0, "desert": 14.0, "volcano": 22.0, "stadium": 4.0, "night": 2.0}.get(String(data.def.theme), 10.0)
	if theme.get("night", false):
		amp = 2.0
	_t_h.resize(n)
	var ox := _t_origin.x
	var oz := _t_origin.y
	for iz in _t_nz:
		for ix in _t_nx:
			var k := iz * _t_nx + ix
			var x := ox + ix * _t_cell
			var z := oz + iz * _t_cell
			var h := (noise.get_noise_2d(x, z) * 0.5 + 0.5) * amp - 0.5
			if theme.hazard == "sea":
				h -= 9.0
			h = minf(h, cut[k])
			h = maxf(h, support[k])
			h = minf(h, cap[k])
			# Fade to the outer ring at the edge of the grid.
			var border := mini(mini(ix, _t_nx - 1 - ix), mini(iz, _t_nz - 1 - iz))
			if border < 8:
				h = lerpf(-0.8, h, border / 8.0)
			_t_h[k] = h
	# Mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in _t_nz:
		for ix in _t_nx:
			st.set_uv(Vector2(ix, iz))
			st.add_vertex(Vector3(ox + ix * _t_cell, _t_h[iz * _t_nx + ix], oz + iz * _t_cell))
	var faces := PackedVector3Array()
	for iz in _t_nz - 1:
		for ix in _t_nx - 1:
			var a := iz * _t_nx + ix
			var b2 := a + 1
			var c := a + _t_nx
			var d := c + 1
			st.add_index(a); st.add_index(b2); st.add_index(c)
			st.add_index(b2); st.add_index(d); st.add_index(c)
	st.generate_normals()
	var mesh := st.commit()
	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	faces.resize(idx.size())
	for t in idx.size():
		faces[t] = verts[idx[t]]
	var mat := TrackMaterials.shader_mat(TrackMaterials.GROUND, {"col_a": theme.ground, "col_b": theme.ground2, "lava": 1.0 if theme.hazard == "lava" else 0.0, "lava_top": -3.0})
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	# Outer ring out to the horizon.
	var big := 2600.0
	var gx0 := ox
	var gz0 := oz
	var gx1 := ox + (_t_nx - 1) * _t_cell
	var gz1 := oz + (_t_nz - 1) * _t_cell
	var rs := SurfaceTool.new()
	rs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y := -0.8
	for rect in [Rect2(gx0 - big, gz0 - big, (gx1 - gx0) + big * 2, big), Rect2(gx0 - big, gz1, (gx1 - gx0) + big * 2, big), Rect2(gx0 - big, gz0, big, gz1 - gz0), Rect2(gx1, gz0, big, gz1 - gz0)]:
		var p0 := Vector3(rect.position.x, y, rect.position.y)
		var p1 := Vector3(rect.end.x, y, rect.position.y)
		var p2 := Vector3(rect.position.x, y, rect.end.y)
		var p3 := Vector3(rect.end.x, y, rect.end.y)
		for v in [p0, p1, p2, p1, p3, p2]:
			rs.set_normal(Vector3.UP)
			rs.add_vertex(v)
	var ring := MeshInstance3D.new()
	ring.mesh = rs.commit()
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	var cs := ConcavePolygonShape3D.new()
	cs.backface_collision = true
	cs.set_faces(faces)
	var col := CollisionShape3D.new()
	col.shape = cs
	body.add_child(col)
	var floor_col := CollisionShape3D.new()
	floor_col.shape = WorldBoundaryShape3D.new()
	floor_col.position = Vector3(0, -40.0, 0)
	body.add_child(floor_col)

func _splat(p: Vector3, radius: float, fn: Callable) -> void:
	var x0 := maxi(int((p.x - radius - _t_origin.x) / _t_cell), 0)
	var x1 := mini(int((p.x + radius - _t_origin.x) / _t_cell) + 1, _t_nx - 1)
	var z0 := maxi(int((p.z - radius - _t_origin.y) / _t_cell), 0)
	var z1 := mini(int((p.z + radius - _t_origin.y) / _t_cell) + 1, _t_nz - 1)
	var r2 := radius * radius
	for iz in range(z0, z1 + 1):
		var dz := _t_origin.y + iz * _t_cell - p.z
		for ix in range(x0, x1 + 1):
			var dx := _t_origin.x + ix * _t_cell - p.x
			if dx * dx + dz * dz > r2:
				continue
			fn.call(iz * _t_nx + ix, dx, dz)

## Bridge decks get a thick fascia and pillars down to the terrain.
func _bridges() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pillars: Array[Transform3D] = []
	var n := data.count
	var edge := TrackData.CURB + TrackData.RUNOFF + 0.4
	for i in n:
		var j := (i + 1) % n
		var raised := data.bridge[i] == 1 or data.pos[i].y - height_at(data.pos[i].x, data.pos[i].z) > 2.5
		if not raised or data.in_gap[i] or data.in_gap[j]:
			continue
		var vi := float(i) * TrackData.SPACING
		var vj := vi + TrackData.SPACING
		for side: float in [-1.0, 1.0]:
			var a_i := data.pos[i] + data.right[i] * (data.half_w[i] + edge) * side
			var a_j := data.pos[j] + data.right[j] * (data.half_w[j] + edge) * side
			var b_i := a_i - Vector3.UP * 1.6
			var b_j := a_j - Vector3.UP * 1.6
			var nrm := data.right[i] * side
			if side > 0:
				_quad(st, b_i, a_i, b_j, a_j, nrm, nrm, Vector2(0, vi), Vector2(1, vj))
			else:
				_quad(st, a_i, b_i, a_j, b_j, nrm, nrm, Vector2(0, vi), Vector2(1, vj))
		# Underside
		var l_i := data.pos[i] - data.right[i] * (data.half_w[i] + edge) - Vector3.UP * 1.6
		var r_i := data.pos[i] + data.right[i] * (data.half_w[i] + edge) - Vector3.UP * 1.6
		var l_j := data.pos[j] - data.right[j] * (data.half_w[j] + edge) - Vector3.UP * 1.6
		var r_j := data.pos[j] + data.right[j] * (data.half_w[j] + edge) - Vector3.UP * 1.6
		_quad(st, r_i, l_i, r_j, l_j, Vector3.DOWN, Vector3.DOWN, Vector2(0, vi), Vector2(1, vj))
		if i % 12 == 0:
			for side2: float in [-0.6, 0.6]:
				var top := data.pos[i] + data.right[i] * data.half_w[i] * side2 - Vector3.UP * 1.5
				var g := height_at(top.x, top.z) - 1.0
				var h := top.y - g
				if h > 1.0:
					pillars.append(Transform3D(Basis().scaled(Vector3(1, h, 1)), Vector3(top.x, g + h * 0.5, top.z)))
	_add_mesh(st, TrackMaterials.flat(theme.wall.darkened(0.35).lerp(Color(0.55, 0.55, 0.58), 0.6)), "BridgeDeck")
	if pillars.is_empty():
		return
	var cm := BoxMesh.new()
	cm.size = Vector3(1.6, 1.0, 1.6)
	cm.material = TrackMaterials.flat(Color(0.6, 0.6, 0.62))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cm
	mm.instance_count = pillars.size()
	for k in pillars.size():
		mm.set_instance_transform(k, pillars[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	root.add_child(mmi)

# --- scenery -------------------------------------------------------------------

var _grid := {}
const CELL := 20.0

func _build_grid() -> void:
	_grid.clear()
	for i in data.count:
		var k := Vector2i(floor(data.pos[i].x / CELL), floor(data.pos[i].z / CELL))
		if not _grid.has(k):
			_grid[k] = []
		_grid[k].append(i)

func _clearance(i: int) -> float:
	var y := maxf(data.pos[i].y, 0.0)
	return data.half_w[i] + TrackData.CURB + TrackData.RUNOFF + 3.0 + (y * 0.4 if has_ground and not data.bridge[i] else 0.0)

func _free_spot(p: Vector3, extra: float) -> bool:
	var k := Vector2i(floor(p.x / CELL), floor(p.z / CELL))
	var reach := 4
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			var kk := k + Vector2i(dx, dz)
			if not _grid.has(kk):
				continue
			for i in _grid[kk]:
				var q := data.pos[i]
				if Vector2(q.x - p.x, q.z - p.z).length() < _clearance(i) + extra:
					return false
	return true

func _scenery() -> void:
	_build_grid()
	var props: Array = theme.props
	var buckets := {} # type -> Array[Transform3D]
	var density := 1.5 if quality > 0 else 0.85
	# Mark the outside of tight bends. Local +Z faces the approaching driver.
	if not data.def.has("mesh"):
		buckets["chevron"] = []
		for i in range(0, data.count, 8):
			if absf(data.curv[i]) < 0.014 or data.in_gap[i]:
				continue
			var turn := signf(data.curv[i])
			var right := data.right[i]
			var outward := -right * turn
			var at := data.pos[i] + outward * (data.half_w[i] + TrackData.CURB + TrackData.RUNOFF + 0.6)
			var face := (-data.fwd[i] - outward * 0.85).normalized()
			var frame := Basis.looking_at(-face, Vector3.UP)
			frame.x *= turn
			frame.y *= turn
			buckets.chevron.append(Transform3D(frame, at + Vector3.UP * 1.98))
	if not props.is_empty():
		var step := 5
		for i in range(0, data.count, step):
			for side: float in [-1.0, 1.0]:
				if rng.randf() > 0.55 * density:
					continue
				var type: String = props[rng.randi() % props.size()]
				var near := type in ["palm", "bloom", "flag", "tent", "light", "lamp", "billboard", "stand"]
				var dist := _clearance(i) + (rng.randf_range(1.0, 10.0) if near else rng.randf_range(3.0, 70.0))
				var r := data.right[i]
				var hor := Vector3(r.x, 0, r.z).normalized() * side
				var p := Vector3(data.pos[i].x, 0.0, data.pos[i].z) + hor * dist
				# Spread landmarks out over the lap instead of clustering at the grid.
				if type in ["beacon", "pagoda", "balloon"] and buckets.has(type) and buckets[type].size() > 5.0 * i / data.count:
					continue
				if not _free_spot(p, 14.0 if type == "building" else 1.5):
					continue
				p.y = height_at(p.x, p.z) - 0.15
				if type == "balloon":
					p.y += rng.randf_range(38, 95)
				if theme.hazard == "sea" and p.y < -1.6 and type != "beacon":
					continue
				var face := atan2(-hor.x, -hor.z) # face the track
				var yaw := face if near else rng.randf() * TAU
				var s := rng.randf_range(0.8, 1.3)
				if not buckets.has(type):
					buckets[type] = []
				var dims := Vector3.ONE * s
				if type == "building":
					dims = Vector3(12, rng.randf_range(12, 65), 12) * s
				buckets[type].append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(dims), p))
	# Grandstands near the start for every themed circuit with ground.
	if has_ground and theme.hazard not in ["lava", "sea"]:
		for k in range(-3, 4):
			var d := k * 22.0 + 30.0
			var i := data.idx_of_dist(d)
			for side: float in [-1.0, 1.0]:
				if (k + int(side)) % 2 == 0 and side > 0:
					continue
				var r := data.right[i]
				var hor := Vector3(r.x, 0, r.z).normalized() * side
				var p := Vector3(data.pos[i].x, 0.0, data.pos[i].z) + hor * (_clearance(i) + 14.0)
				if not _free_spot(p, 4.0):
					continue
				p.y = height_at(p.x, p.z) - 0.2
				if not buckets.has("stand"):
					buckets["stand"] = []
				buckets["stand"].append(Transform3D(Basis(Vector3.UP, atan2(-hor.x, -hor.z)), p))
	for type in buckets:
		if buckets[type].is_empty():
			continue
		var mesh := PropLib.mesh_for(type)
		if mesh == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		var list: Array = buckets[type]
		mm.instance_count = list.size()
		var pre := PropLib.pre_xform(type)
		for k in list.size():
			mm.set_instance_transform(k, list[k] * pre)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality > 0 and type != "building" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)
	_backdrop()
	if theme.hazard == "clouds":
		_sky_pillars_and_clouds()

func _backdrop() -> void:
	var b := data.bounds()
	var c := b.get_center()
	var radius := maxf(b.size.x, b.size.y) * 0.5 + 420.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var type := "mountain"
	if theme.get("night", false):
		type = "tower"
	elif theme.hazard == "clouds":
		type = "cloudpuff"
	mm.mesh = PropLib.mesh_for(type, theme)
	var count := 40
	mm.instance_count = count
	for k in count:
		var a := TAU * k / count + rng.randf() * 0.1
		var rr := radius + rng.randf_range(0, 250)
		var p := Vector3(c.x + cos(a) * rr, 0, c.y + sin(a) * rr)
		var s := Vector3.ONE
		if type == "mountain":
			var h := rng.randf_range(48, 155) if theme.hazard != "sea" else rng.randf_range(15, 55)
			s = Vector3(rng.randf_range(90, 170), h, rng.randf_range(90, 170))
		elif type == "tower":
			s = Vector3(rng.randf_range(25, 50), rng.randf_range(60, 200), rng.randf_range(25, 50))
		else:
			p.y = data.min_y - rng.randf_range(10, 25)
			s = Vector3(rng.randf_range(60, 120), rng.randf_range(12, 25), rng.randf_range(60, 120))
		mm.set_instance_transform(k, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(s), p))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)

func _sky_pillars_and_clouds() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var cm := CylinderMesh.new()
	cm.top_radius = 1.2
	cm.bottom_radius = 1.6
	cm.height = 1.0
	cm.radial_segments = 8
	cm.rings = 1
	cm.material = TrackMaterials.flat(Color(0.75, 0.75, 0.8))
	mm.mesh = cm
	var xs: Array[Transform3D] = []
	for i in range(0, data.count, 18):
		if data.in_gap[i]:
			continue
		var p := data.pos[i] - data.up[i] * 0.3
		var h := p.y - (data.min_y - 30.0)
		xs.append(Transform3D(Basis().scaled(Vector3(1, h, 1)), Vector3(p.x, p.y - h * 0.5, p.z)))
	mm.instance_count = xs.size()
	for k in xs.size():
		mm.set_instance_transform(k, xs[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	root.add_child(mmi)
	# Puffy clouds near the road
	var mm2 := MultiMesh.new()
	mm2.transform_format = MultiMesh.TRANSFORM_3D
	mm2.mesh = PropLib.mesh_for("cloudpuff", theme)
	var n := 70
	mm2.instance_count = n
	var b := data.bounds().grow(250)
	for k in n:
		var p := Vector3(rng.randf_range(b.position.x, b.end.x), data.min_y - rng.randf_range(8, 28), rng.randf_range(b.position.y, b.end.y))
		var s := Vector3(rng.randf_range(15, 45), rng.randf_range(4, 9), rng.randf_range(15, 45))
		mm2.set_instance_transform(k, Transform3D(Basis().scaled(s), p))
	var mmi2 := MultiMeshInstance3D.new()
	mmi2.multimesh = mm2
	mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi2)

# --- environment -------------------------------------------------------------------

## Sky look per theme: clouds by day, deep space at night. The forward
## Harbor Nights layout has a black hole; its reverse has a ringed giant.
const SKY_FX := {
	"ion": {"clouds": 0.0, "stars": 1.0, "planet": 1.0, "nebula": 0.85, "sun_size": 0.0},
	"harvest": {"clouds": 0.38, "sun_size": 0.095, "cloud_col": Color("ffddac"), "cloud_shade": Color("cc7084")},
	"grove": {"clouds": 0.48, "cloud_col": Color("ffd6e0"), "cloud_shade": Color("ba7fb1")},
	"meadow": {"clouds": 0.55},
	"forest": {"clouds": 0.7, "cloud_shade": Color(0.62, 0.68, 0.72)},
	"stadium": {"clouds": 0.45},
	"desert": {"clouds": 0.18, "cloud_col": Color(1.0, 0.92, 0.82), "cloud_shade": Color(0.9, 0.7, 0.6)},
	"snow": {"clouds": 0.8, "cloud_col": Color(0.95, 0.97, 1.0), "cloud_shade": Color(0.7, 0.75, 0.82)},
	"volcano": {"clouds": 0.75, "cloud_col": Color(0.45, 0.2, 0.15), "cloud_shade": Color(0.18, 0.08, 0.07), "sun_size": 0.0},
	"sky": {"clouds": 0.5},
	"night": {"clouds": 0.0, "stars": 1.0, "nebula": 0.7, "sun_size": 0.0},
}

static func make_environment(theme: Dictionary, quality: int, track_def: Dictionary = {}) -> Array:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = TrackMaterials.SKY
	sm.shader = sh
	sm.set_shader_parameter("top_col", theme.sky_top)
	sm.set_shader_parameter("hor_col", theme.sky_horizon)
	sm.set_shader_parameter("ground_col", theme.sky_horizon.darkened(0.4))
	var fx: Dictionary = SKY_FX.get(String(track_def.get("theme", "")), {"clouds": 0.4}).duplicate()
	var tid: String = track_def.get("id", "")
	if tid == "harbor_nights":
		fx["blackhole"] = 1.0
		fx["bh_size"] = 0.12
		fx["nebula"] = 0.45
	elif tid == "harbor_nights_r":
		fx["planet"] = 1.0
	for k in fx:
		sm.set_shader_parameter(k, fx[k])
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# Flat ambient so the animated sky never forces radiance re-bakes.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = theme.sky_horizon.lerp(theme.sky_top, 0.35).lerp(Color.WHITE, 0.25)
	env.ambient_light_energy = theme.ambient
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = theme.fog
	env.fog_density = theme.fog_density * 0.43
	env.fog_sky_affect = 0.0 if theme.get("night", false) else 0.14
	env.glow_enabled = quality > (1 if OS.has_feature("web") else 0)
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	var sun := DirectionalLight3D.new()
	sun.light_color = theme.sun
	sun.light_energy = theme.sun_energy
	sun.rotation_degrees = Vector3(theme.sun_pitch, theme.sun_yaw, 0)
	sun.shadow_enabled = quality > 0
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if quality < 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_bias = 0.08
	var off: Dictionary = Game.dbg_off
	if off.has("sky"):
		env.background_mode = Environment.BG_COLOR
		env.background_color = theme.sky_horizon
	if off.has("shadow"):
		sun.shadow_enabled = false
	if off.has("glow"):
		env.glow_enabled = false
	if off.has("fog"):
		env.fog_enabled = false
	if off.has("tonemap"):
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	return [env, sun]
