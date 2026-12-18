class_name Car
extends RigidBody3D
## Arcade raycast-suspension car. Controllers (player or AI) write the
## in_* inputs; this script turns them into forces, drifts, boosts, jumps,
## and visual/audio juice.

signal drift_boost(tier: int)
signal landed(air_time: float)
signal crashed(impact: float)
signal boost_started

const SUSP_LEN := 0.42
const REST_COMP := 0.14
const WHEEL_R := 0.3
const GRAVITY := 9.8
const BOOST_SPEED := 1.12
const DRIFT_TIERS := [0.0, 1.0, 2.0, 3.2]
const DRIFT_BOOST_TIME := [0.0, 0.35, 0.6, 0.9]
const TIER_COLORS := [Color(1, 1, 1), Color(0.3, 0.7, 1.0), Color(1.0, 0.55, 0.1), Color(0.85, 0.3, 1.0)]

# --- identity ---
var def: Dictionary
var driver_name := "CPU"
var paint := Color.WHITE
var player_index := -1
var controller: Object = null
var is_ghost := false

# --- inputs ---
var in_throttle := 0.0
var in_brake := 0.0
var in_steer := 0.0
var in_drift := false
var in_boost := false

# --- tuned stats ---
var top_speed := 42.0
var accel := 18.0
var turn_rate := 2.0
var grip := 8.0
var drift_skill := 0.5
var weight := 5.0
var ai_speed_mult := 1.0  # rubber-banding / difficulty

# --- physics state ---
var wheels: Array = []
var grounded := 0
var ground_n := Vector3.UP
var speed := 0.0
var lat_speed := 0.0
var air_time := 0.0
var drifting := false
var drift_dir := 0
var drift_charge := 0.0
var drift_tier := 0
var boost_time := 0.0
var nitro := 0.2
var nitro_active := false
var offroad := false
var surface_grip := 1.0
var drafting := 0.0
var controls_enabled := false
var ghost_time := 0.0
var _last_vel := Vector3.ZERO
var _crash_cool := 0.0
var _k := 0.0
var _c := 0.0
var _hop := 0.0

# --- race state (owned by Race) ---
var idx := 0
var dist := 0.0
var lap := 0
var race_dist := 0.0
var max_dist := 0.0
var finished := false
var finish_time := 0.0
var lap_start := 0.0
var lap_times: Array = []
var best_lap := INF
var place := 1
var eliminated := false
var wrong_way := 0.0
var stuck_time := 0.0
var fall_time := 0.0
var last_good_dist := 0.0
var lateral := 0.0
var points := 0

# --- visuals ---
var model: Node3D
var body_pivot: Node3D
var wheel_pivots: Array = []
var smoke: Array[CPUParticles3D] = []
var sparks: Array[CPUParticles3D] = []
var flames: Array[CPUParticles3D] = []
var engine_player: AudioStreamPlayer3D
var skid_player: AudioStreamPlayer3D
var brake_mats: Array[StandardMaterial3D] = []
var headlight: SpotLight3D
var _wheel_spin := 0.0
var _roll := 0.0
var _pitch := 0.0
var _rev := 0.0
var _rev_in := 0.0
var _yaw_vis := 0.0
var _fade := 0.0
var _fade_meshes: Array[MeshInstance3D] = []

func set_fade(a: float) -> void:
	if is_equal_approx(a, _fade) or model == null:
		return
	_fade = a
	if _fade_meshes.is_empty():
		_collect_meshes(model, _fade_meshes)
	for mi in _fade_meshes:
		mi.transparency = a
var _dusty := false
var _skid_last: Array = [null, null]

func _skid_marks(on: bool, _delta: float) -> void:
	var sm := SkidMarks.current
	if sm == null or wheels.size() < 4:
		return
	for k in 2:
		var w: Dictionary = wheels[2 + k]
		if not on or not w.hit:
			_skid_last[k] = null
			continue
		var p: Vector3 = global_transform * (w.top - Vector3.UP * (w.x + WHEEL_R))
		var last = _skid_last[k]
		if last == null:
			_skid_last[k] = p
		elif p.distance_to(last) > 0.45:
			sm.add(last, p, ground_n, 0.9 if drifting else 0.55)
			_skid_last[k] = p

var upg: Dictionary = {}
var profile: Dictionary = {}
var nitro_fill := 1.0
## 0 arcade, 1 balanced, 2 sim
var hmode := 1
var brake_decel := 30.0
var lat_g := 30.0        # max lateral acceleration (sim limits cornering by this)
var power_band := 2.0    # >2 pulls hard near top speed, <2 strong low-end torque
var catchup := 1.0       # race-director catch-up multiplier
var nitro_on := true
var drift_boost_on := true
var car_contact := true

func setup(car_def: Dictionary, color: Color, driver: String, pidx: int = -1, upgrades: Dictionary = {}) -> void:
	def = car_def
	upg = upgrades
	paint = color
	driver_name = driver
	player_index = pidx
	_apply_stats()
	_build_body()
	_build_model()
	_build_effects()
	_build_audio()

func _apply_stats() -> void:
	hmode = Game.rule("handling")
	nitro_on = Game.rule("nitro") == 1
	drift_boost_on = Game.rule("drift_boost") == 1 and hmode != 2
	var st := CarDB.physics(def, upg)
	top_speed = st.top
	accel = st.accel
	turn_rate = st.turn
	grip = st.grip
	brake_decel = st.brake
	lat_g = st.lat_g
	power_band = st.band
	nitro_fill = 1.0 + 0.25 * upg.get("nitro", 0)
	drift_skill = def.drift / 10.0
	weight = def.weight
	mass = 700.0 + def.weight * 160.0
	match hmode:
		0:
			grip *= 1.3
			turn_rate *= 1.12
			brake_decel = maxf(brake_decel, 34.0)
			nitro_fill *= 1.5
		2:
			accel *= 0.85
			turn_rate *= 1.05
	brake_decel *= 1.0 + 0.06 * upg.get("brakes", 0)
	if not nitro_on:
		nitro = 0.0
	_k = mass * GRAVITY / (4.0 * REST_COMP)
	_c = 2.0 * 0.55 * sqrt(_k * mass / 4.0)

## Yaw rate (rad/s) the car can hold at speed v - used by the AI planner.
func max_yaw_rate(v: float) -> float:
	var hi := lerpf(1.0, 0.58, clampf(absf(v) / top_speed, 0.0, 1.0))
	var y := turn_rate * hi
	if hmode == 2:
		y = minf(y, lat_g * surface_grip / maxf(absf(v), 1.0) * 1.08)
	return y

## Fastest speed this car can take a corner of curvature kap (1/m).
func corner_speed(kap: float) -> float:
	var vc := turn_rate / (kap + turn_rate * 0.42 / top_speed)
	if hmode == 2:
		vc = minf(vc, sqrt(lat_g * surface_grip / maxf(kap, 0.0001)))
	return vc

func _build_body() -> void:
	collision_layer = 2
	collision_mask = 1 | 2
	gravity_scale = 1.0
	can_sleep = false
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 1.2
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.25, 0)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.0
	pm.bounce = 0.0
	physics_material_override = pm
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.3, 0.6, 2.6)
	cs.shape = box
	cs.position = Vector3(0, 0.62, 0)
	add_child(cs)

func _build_model() -> void:
	body_pivot = Node3D.new()
	add_child(body_pivot)
	if def.has("body"):
		model = preload("res://src/vehicle/special_models.gd").make(def.body == "prototype")
	else:
		var ps: PackedScene = load(def.model)
		model = ps.instantiate()
	body_pivot.add_child(model)
	var yaw: float = def.get("yaw", 0.0)
	model.rotation_degrees.y = yaw
	# Normalise non-Kenney models (scale + ground them).
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(model, meshes)
	if def.has("length"):
		var aabb := _model_aabb(meshes)
		var long_side := maxf(aabb.size.z, aabb.size.x)
		var s: float = def.length / long_side
		model.scale = Vector3.ONE * s
		aabb = _model_aabb(meshes)
		model.position = Vector3(-aabb.get_center().x, -aabb.position.y, -aabb.get_center().z)
	# Paint + light materials.
	for mi in meshes:
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			var mname := mat.resource_name.to_lower() if mat else ""
			if mname.begins_with("paint") or (def.has("paint_mat") and mname == def.paint_mat):
				var pm := StandardMaterial3D.new()
				pm.albedo_color = paint
				pm.roughness = 0.35
				pm.metallic = 0.25
				mi.set_surface_override_material(s, pm)
			elif mname.contains("lightback"):
				var bm := StandardMaterial3D.new()
				bm.albedo_color = Color(0.5, 0.05, 0.05)
				bm.emission_enabled = true
				bm.emission = Color(1, 0.1, 0.05)
				bm.emission_energy_multiplier = 0.3
				mi.set_surface_override_material(s, bm)
				brake_mats.append(bm)
			elif mname.contains("lightfront"):
				var fm := StandardMaterial3D.new()
				fm.albedo_color = Color(1, 1, 0.9)
				fm.emission_enabled = true
				fm.emission = Color(1, 0.95, 0.8)
				fm.emission_energy_multiplier = 1.5
				mi.set_surface_override_material(s, fm)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# Wheels: find meshes named like wheels and put each under a pivot at its centre.
	var found := []
	for mi in meshes:
		var nm := String(mi.name).to_lower()
		# The Kenney SUV's wheel_back is a tailgate spare. Leave it attached
		# to the body and out of both the spin pivots and axle averages.
		if nm == "wheel_back":
			continue
		if nm.contains("wheel") or nm.begins_with("circle"):
			found.append(mi)
	var wheel_pos := []
	for mi: MeshInstance3D in found:
		var parent: Node3D = mi.get_parent()
		var c_p: Vector3 = mi.transform * mi.get_aabb().get_center()
		var piv := Node3D.new()
		parent.add_child(piv)
		piv.position = c_p
		var mt: Transform3D = mi.transform
		mi.owner = null
		parent.remove_child(mi)
		piv.add_child(mi)
		mi.transform = Transform3D(Basis(), -c_p) * mt
		var car_space: Vector3 = model.transform * (_rel(parent, model) * c_p)
		wheel_pivots.append({"pivot": piv, "front": car_space.z < 0.0, "base": piv.transform})
		wheel_pos.append(car_space)
	# Physics wheels: four corners. Use model wheel positions when available.
	var xs := 0.62
	var zf := -0.8
	var zb := 0.8
	if wheel_pos.size() >= 4:
		xs = 0.0
		zf = 0.0
		zb = 0.0
		var nf := 0
		var nb := 0
		for p in wheel_pos:
			xs += absf(p.x)
			if p.z < 0:
				zf += p.z; nf += 1
			else:
				zb += p.z; nb += 1
		xs = maxf(xs / wheel_pos.size() + 0.15, 0.55)
		zf = zf / maxi(nf, 1)
		zb = zb / maxi(nb, 1)
	var top_y := WHEEL_R + SUSP_LEN - REST_COMP
	for p in [Vector3(-xs, top_y, zf), Vector3(xs, top_y, zf), Vector3(-xs, top_y, zb), Vector3(xs, top_y, zb)]:
		wheels.append({"top": p, "comp": 0.0, "hit": false, "x": SUSP_LEN - REST_COMP, "front": p.z < 0})
	# Size collision box to the model.
	var ab := _model_aabb(meshes)
	var cs: CollisionShape3D = get_child(0)
	var box: BoxShape3D = cs.shape
	box.size = Vector3(clampf(ab.size.x * 0.92, 1.0, 1.8), clampf(ab.size.y * 0.55, 0.45, 1.0), clampf(ab.size.z * 0.95, 2.0, 3.4))
	cs.position = Vector3(0, 0.3 + box.size.y * 0.5, ab.get_center().z)

func _collect_meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)

func _rel(n: Node, root_node: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root_node:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t

func _model_aabb(meshes: Array[MeshInstance3D]) -> AABB:
	var first := true
	var out := AABB()
	for mi in meshes:
		if mi.mesh == null:
			continue
		var a: AABB = (model.transform * _rel(mi, model)) * mi.get_aabb()
		if first:
			out = a
			first = false
		else:
			out = out.merge(a)
	return out

static var _soft_tex: Texture2D
const SMOKE_COL := Color(0.9, 0.9, 0.92, 0.16)

static func soft_puff() -> Texture2D:
	if _soft_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.add_point(0.45, Color(1, 1, 1, 0.55))
		g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_soft_tex = t
	return _soft_tex

func _build_effects() -> void:
	var smoke_tex := soft_puff()
	for k in 2:
		var w: Dictionary = wheels[2 + k]
		var p := CPUParticles3D.new()
		p.emitting = false
		p.amount = 30
		p.lifetime = 1.05
		p.local_coords = false
		p.direction = Vector3(0, 0.6, 1.0)
		p.spread = 35.0
		p.initial_velocity_min = 1.5
		p.initial_velocity_max = 3.5
		p.gravity = Vector3(0, 0.8, 0)
		p.damping_min = 1.5
		p.damping_max = 2.5
		p.angle_min = -180.0
		p.angle_max = 180.0
		p.angular_velocity_min = -40.0
		p.angular_velocity_max = 40.0
		p.scale_amount_min = 0.9
		p.scale_amount_max = 1.5
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.2))
		curve.add_point(Vector2(0.4, 1.15))
		curve.add_point(Vector2(0.8, 1.9))
		curve.add_point(Vector2(1, 0.2))
		p.scale_amount_curve = curve
		var qm := QuadMesh.new()
		qm.size = Vector2(1.1, 1.1)
		var sm := StandardMaterial3D.new()
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		# Particle vertex colours come through black on the Compatibility
		# renderer (web), so colour lives on the material instead.
		sm.albedo_color = SMOKE_COL
		if smoke_tex:
			sm.albedo_texture = smoke_tex
		qm.material = sm
		p.mesh = qm
		var grad := Gradient.new()
		grad.set_color(0, Color(0.95, 0.95, 0.95, 0.0))
		grad.add_point(0.08, Color(0.95, 0.95, 0.95, 0.5))
		grad.add_point(0.5, Color(0.85, 0.85, 0.88, 0.28))
		grad.set_color(grad.get_point_count() - 1, Color(0.8, 0.8, 0.85, 0.0))
		p.color_ramp = grad
		p.position = Vector3(w.top.x, 0.4, w.top.z + 0.2)
		add_child(p)
		smoke.append(p)
		# Sparks for drift tiers
		var s := CPUParticles3D.new()
		s.emitting = false
		s.amount = 28
		s.lifetime = 0.28
		s.local_coords = false
		s.direction = Vector3(0, 0.7, 1)
		s.spread = 50.0
		s.initial_velocity_min = 3.0
		s.initial_velocity_max = 7.0
		s.gravity = Vector3(0, -16, 0)
		s.scale_amount_min = 0.5
		s.scale_amount_max = 1.0
		var sq := QuadMesh.new()
		sq.size = Vector2(0.14, 0.14)
		var ssm := StandardMaterial3D.new()
		ssm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ssm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		ssm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ssm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ssm.albedo_texture = soft_puff()
		ssm.albedo_color = TIER_COLORS[1]
		sq.material = ssm
		s.mesh = sq
		s.position = Vector3(w.top.x * 1.1, 0.1, w.top.z + 0.1)
		add_child(s)
		sparks.append(s)
		# Exhaust flames for boosting
		var f := CPUParticles3D.new()
		f.emitting = false
		f.amount = 22
		f.lifetime = 0.22
		f.local_coords = false
		f.direction = Vector3(0, 0.1, 1)
		f.spread = 8.0
		f.initial_velocity_min = 6.0
		f.initial_velocity_max = 9.0
		f.gravity = Vector3.ZERO
		f.scale_amount_min = 0.6
		f.scale_amount_max = 1.0
		var fq := QuadMesh.new()
		fq.size = Vector2(0.45, 0.45)
		var fm := StandardMaterial3D.new()
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		fm.albedo_color = Color(1.0, 0.55, 0.15, 0.9)
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		if smoke_tex:
			fm.albedo_texture = smoke_tex
		fq.material = fm
		f.mesh = fq
		var fg := Gradient.new()
		fg.set_color(0, Color(0.6, 0.85, 1.0, 1.0))
		fg.add_point(0.35, Color(1.0, 0.55, 0.1, 0.9))
		fg.set_color(fg.get_point_count() - 1, Color(1.0, 0.2, 0.0, 0.0))
		f.color_ramp = fg
		f.position = Vector3((k - 0.5) * 0.5, 0.45, wheels[2].top.z + 0.55)
		add_child(f)
		flames.append(f)

func _build_audio() -> void:
	engine_player = AudioStreamPlayer3D.new()
	engine_player.stream = Sfx.engine_stream()
	engine_player.bus = "SFX"
	engine_player.unit_size = 6.0 if player_index >= 0 else 3.0
	engine_player.max_db = 0.0 if player_index >= 0 else -6.0
	engine_player.volume_db = -6.0 if player_index >= 0 else -14.0
	engine_player.max_distance = 90.0
	engine_player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	# Web "sample" playback ignores loop points and pitch changes; mix these
	# looping, pitch-bent sounds in Godot's own mixer instead.
	engine_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(engine_player)
	skid_player = AudioStreamPlayer3D.new()
	skid_player.stream = Sfx.skid_stream()
	skid_player.bus = "SFX"
	skid_player.volume_db = -80.0
	skid_player.unit_size = 5.0
	skid_player.max_distance = 60.0
	skid_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(skid_player)

func add_headlight() -> void:
	headlight = SpotLight3D.new()
	headlight.light_energy = 6.0
	headlight.spot_range = 45.0
	headlight.spot_angle = 32.0
	headlight.light_color = Color(1, 0.95, 0.85)
	headlight.position = Vector3(0, 0.8, -1.6)
	headlight.rotation_degrees = Vector3(-6, 0, 0)
	headlight.shadow_enabled = false
	add_child(headlight)

func start_engine() -> void:
	if engine_player and not engine_player.playing:
		engine_player.play()
	if skid_player and not skid_player.playing:
		skid_player.play()

# --- physics -----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if eliminated:
		return
	if controller and controller.has_method("drive"):
		controller.drive(self, delta)
	_rev_in = in_throttle
	if not controls_enabled:
		in_throttle = 0.0
		in_brake = 0.0
		# Parked: hold the car still (no creeping, no reversing).
		linear_velocity = Vector3(linear_velocity.x * 0.8, linear_velocity.y, linear_velocity.z * 0.8)
		in_steer = 0.0
		in_drift = false
		in_boost = false
	var xf := global_transform
	var up := xf.basis.y
	var fwd := -xf.basis.z
	var space := get_world_3d().direct_space_state
	grounded = 0
	var nsum := Vector3.ZERO
	for w in wheels:
		var origin: Vector3 = xf * w.top
		var q := PhysicsRayQueryParameters3D.create(origin, origin - up * (SUSP_LEN + WHEEL_R + 0.25), 1)
		q.exclude = [get_rid()]
		var hit := space.intersect_ray(q)
		w.hit = false
		if hit:
			var d: float = origin.distance_to(hit.position)
			var x := d - WHEEL_R
			if x < SUSP_LEN:
				w.hit = true
				grounded += 1
				nsum += hit.normal
				var comp := SUSP_LEN - x
				var rel := origin - global_position
				var pv := linear_velocity + angular_velocity.cross(rel)
				var f := _k * comp - _c * pv.dot(up)
				f = clampf(f, 0.0, _k * SUSP_LEN * 2.5)
				apply_force(up * f, rel)
				w.x = x
			else:
				w.x = SUSP_LEN
		else:
			w.x = SUSP_LEN
	var was_air := air_time
	if grounded > 0:
		ground_n = nsum.normalized()
		_ground_drive(delta, fwd)
		if was_air > 0.45:
			_on_land(was_air)
		air_time = 0.0
	else:
		air_time += delta
		_air_control(delta, up)
	_update_boost(delta)
	_detect_crash(delta)
	if ghost_time > 0.0:
		ghost_time -= delta
		if ghost_time <= 0.0:
			collision_mask = (1 | 2) if car_contact else 1
			collision_layer = 2
			if body_pivot: body_pivot.visible = true
		elif body_pivot:
			body_pivot.visible = int(ghost_time * 12.0) % 2 == 0

func _ground_drive(delta: float, fwd: Vector3) -> void:
	var n := ground_n
	var fg := (fwd - n * fwd.dot(n)).normalized()
	var rg := fg.cross(n).normalized()
	var v := linear_velocity
	var vf := v.dot(fg)
	var vs := v.dot(rg)
	speed = vf
	lat_speed = vs
	var boosting := boost_time > 0.0 or nitro_active
	var vmax := top_speed * ai_speed_mult * catchup
	if offroad and not boosting:
		vmax *= 0.62 if hmode != 2 else 0.5
	if boosting:
		vmax *= BOOST_SPEED if hmode != 0 else 1.18
	vmax *= 1.0 + drafting * 0.06
	var a := 0.0
	if in_throttle > 0.05:
		if vf < vmax:
			var frac := clampf(vf / vmax, 0.0, 1.0)
			a = accel * in_throttle * (1.0 - pow(frac, power_band) * 0.85) * ai_speed_mult
		else:
			a = -(vf - vmax) * 1.2
	if in_brake > 0.05:
		if vf > 1.5:
			a = -brake_decel * in_brake
		elif vf > -10.0 and controls_enabled:
			a = -10.0 * in_brake
	if in_throttle <= 0.05 and in_brake <= 0.05:
		a = -signf(vf) * minf(absf(vf) / delta, 3.5 + absf(vf) * 0.04)
	if boosting and vf < vmax:
		a += 7.0 if hmode != 0 else 10.0
	if offroad:
		a -= signf(vf) * minf(absf(vf) * 0.4, 6.0)
	apply_central_force(fg * a * mass)
	# Lateral grip
	var g := grip * surface_grip
	if drifting:
		g *= lerpf(0.45, 0.6, drift_skill)
	if offroad:
		g *= 0.75
	var lat_dv := -vs * clampf(g * delta, 0.0, 1.0)
	if hmode == 2:
		# Tyres saturate: beyond the grip limit the car slides.
		var cap := lat_g * surface_grip * delta * (0.55 if drifting else 1.0) * (0.7 if offroad else 1.0)
		lat_dv = clampf(lat_dv, -cap, cap)
	apply_central_force(rg * lat_dv / delta * mass)
	if drifting and hmode != 2:
		# Feed some of the sideways slide back into forward speed.
		apply_central_force(fg * absf(lat_dv) / delta * mass * 0.15)
	# Steering (direct yaw-rate control)
	var sf := clampf(absf(vf) / 7.0, 0.0, 1.0)
	if in_throttle > 0.1 or in_brake > 0.1:
		sf = maxf(sf, 0.45) # can always wriggle free at low speed
	var target := 0.0
	if drifting:
		var tight := lerpf(0.5, 1.4, (in_steer * drift_dir + 1.0) * 0.5)
		target = -drift_dir * max_yaw_rate(vf) * (0.95 + drift_skill * 0.25) * tight
	else:
		target = -in_steer * max_yaw_rate(vf) * sf * signf(vf if absf(vf) > 0.5 else 1.0)
	var cur := angular_velocity.dot(n)
	var resp := 9.0 if not drifting else 6.0
	var newv := lerpf(cur, target, clampf(resp * delta, 0.0, 1.0))
	angular_velocity += n * (newv - cur)
	# Damp roll/pitch wobble.
	var perp := angular_velocity - n * angular_velocity.dot(n)
	angular_velocity -= perp * clampf(3.0 * delta, 0.0, 1.0)
	# Drift state machine
	_update_drift(delta, vf)

func _update_drift(delta: float, vf: float) -> void:
	_hop = maxf(_hop - delta, 0.0)
	if not drifting:
		if in_drift and vf > 11.0 and absf(in_steer) > 0.25 and controls_enabled:
			drifting = true
			drift_dir = 1 if in_steer > 0 else -1
			drift_charge = 0.0
			drift_tier = 0
			if _hop <= 0.0 and hmode != 2:
				apply_central_impulse(ground_n * mass * 0.8)
				_hop = 0.5
	else:
		var into := maxf(0.0, in_steer * drift_dir)
		drift_charge += delta * (0.75 + 0.6 * into) * (0.85 + drift_skill * 0.3) * (1.0 + 0.08 * upg.get("drift", 0))
		if not drift_boost_on:
			drift_charge = 0.0
		if nitro_on:
			nitro = minf(nitro + delta * 0.03 * nitro_fill, 1.0)
		var t := 0
		for k in DRIFT_TIERS.size():
			if drift_charge >= DRIFT_TIERS[k]:
				t = k
		drift_tier = t
		if not in_drift or vf < 7.0:
			_end_drift(true)

func _end_drift(reward: bool) -> void:
	if reward and drift_tier > 0 and grounded > 0:
		boost_time = maxf(boost_time, DRIFT_BOOST_TIME[drift_tier] * (1.4 if hmode == 0 else 1.0))
		drift_boost.emit(drift_tier)
		boost_started.emit()
	drifting = false
	drift_dir = 0
	drift_charge = 0.0
	drift_tier = 0

func _air_control(delta: float, up: Vector3) -> void:
	apply_central_force(Vector3.DOWN * GRAVITY * 0.7 * mass)
	# Self-level towards upright so landings are clean.
	var axis := up.cross(Vector3.UP)
	apply_torque(axis * mass * 9.0)
	var yaw_axis := Vector3.UP
	var cur := angular_velocity.dot(yaw_axis)
	var target := -in_steer * (1.6 if hmode != 2 else 0.0)
	angular_velocity += yaw_axis * (lerpf(cur, target, clampf(3.0 * delta, 0, 1)) - cur)
	var perp := angular_velocity - yaw_axis * angular_velocity.dot(yaw_axis)
	angular_velocity -= perp * clampf(2.5 * delta, 0.0, 1.0)
	if air_time > 0.3 and nitro_on:
		nitro = minf(nitro + delta * 0.08 * nitro_fill, 1.0)
	if drifting and air_time > 0.8:
		_end_drift(false)

func _on_land(t: float) -> void:
	landed.emit(t)


func _update_boost(delta: float) -> void:
	boost_time = maxf(boost_time - delta, 0.0)
	var want := in_boost and controls_enabled and nitro > 0.02 and nitro_on
	if want and not nitro_active:
		boost_started.emit()
	nitro_active = want
	if nitro_active:
		nitro = maxf(nitro - delta * 0.45, 0.0)
	if drafting > 0.0 and nitro_on:
		nitro = minf(nitro + delta * 0.05 * drafting * nitro_fill, 1.0)

func is_boosting() -> bool:
	return boost_time > 0.0 or nitro_active

func boost_pad() -> void:
	if boost_time < 0.9:
		boost_started.emit()
	boost_time = maxf(boost_time, 0.8)

func _detect_crash(delta: float) -> void:
	_crash_cool = maxf(_crash_cool - delta, 0.0)
	var dv := (linear_velocity - _last_vel)
	# Ignore gravity/suspension (vertical) changes.
	var horiz := Vector3(dv.x, 0, dv.z).length()
	if horiz > 7.0 and _crash_cool <= 0.0 and get_contact_count() > 0:
		_crash_cool = 0.4
		crashed.emit(horiz)
		# Contacts should scrape, not launch.
		if linear_velocity.y > 2.0:
			linear_velocity.y = 2.0
		var n := global_transform.basis.y
		angular_velocity = n * angular_velocity.dot(n)
		if drifting and horiz > 9.0:
			_end_drift(false)
	_last_vel = linear_velocity

func respawn(t: Transform3D) -> void:
	global_transform = t
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_last_vel = Vector3.ZERO
	_end_drift(false)
	boost_time = 0.0
	air_time = 0.0
	ghost_time = 1.6
	collision_layer = 0
	collision_mask = 1
	reset_physics_interpolation()

func set_ghost(on: bool) -> void:
	is_ghost = on

# --- visuals -------------------------------------------------------------------

func _process(delta: float) -> void:
	if body_pivot == null:
		return
	# Body lean
	var lat_acc := lat_speed
	var target_roll := clampf(-in_steer * absf(speed) * 0.004 + (drift_dir * 0.07 if drifting else 0.0), -0.14, 0.14)
	var target_pitch := clampf((in_throttle - in_brake) * 0.025 * (1.0 if grounded > 0 else 0.0), -0.05, 0.05)
	if is_boosting():
		target_pitch += 0.03
	_roll = lerpf(_roll, target_roll, clampf(6.0 * delta, 0, 1))
	_pitch = lerpf(_pitch, target_pitch, clampf(6.0 * delta, 0, 1))
	# Exaggerate the slide angle so drifts read clearly from the chase cam.
	var slip := 0.0
	if drifting:
		slip = -drift_dir * (0.2 + 0.12 * maxf(0.0, in_steer * drift_dir))
	elif grounded > 0 and absf(speed) > 8.0:
		slip = clampf(-lat_speed / maxf(absf(speed), 1.0), -0.25, 0.25) * 0.6
	_yaw_vis = lerpf(_yaw_vis, slip, clampf(5.0 * delta, 0, 1))
	body_pivot.rotation = Vector3(_pitch, _yaw_vis, _roll)
	# Wheels
	_wheel_spin += speed / WHEEL_R * delta
	var steer_vis := -in_steer * 0.45
	if drifting:
		# Opposite lock: front wheels point out of the slide.
		steer_vis = drift_dir * lerpf(0.5, 0.2, clampf(in_steer * drift_dir, 0.0, 1.0))
	for i in wheel_pivots.size():
		var wp: Dictionary = wheel_pivots[i]
		var piv: Node3D = wp.pivot
		var b: Transform3D = wp.base
		var rot := Basis(Vector3.RIGHT, -_wheel_spin)
		if wp.front:
			rot = Basis(Vector3.UP, steer_vis) * rot
		piv.transform = Transform3D(b.basis * rot, b.origin)
	# Particles
	var skid := (drifting or (absf(lat_speed) > 6.0 and grounded > 0)) and absf(speed) > 6.0
	_skid_marks(skid and grounded > 0, delta)
	var dust := offroad or surface_grip < 0.9
	if dust != _dusty:
		_dusty = dust
		for p in smoke:
			var c := Color(0.75, 0.62, 0.45) if offroad else (Color(0.95, 0.97, 1.0) if surface_grip < 0.9 else Color(0.9, 0.9, 0.92))
			((p.mesh as QuadMesh).material as StandardMaterial3D).albedo_color = Color(c, SMOKE_COL.a)
	var spin := in_throttle > 0.5 and absf(speed) < 6.0 and controls_enabled and grounded > 0
	for p in smoke:
		p.emitting = (skid or spin or (offroad and absf(speed) > 8.0)) and grounded > 0
	var tier := drift_tier if drifting else 0
	for s in sparks:
		s.emitting = tier > 0 and grounded > 0
		if tier > 0:
			((s.mesh as QuadMesh).material as StandardMaterial3D).albedo_color = TIER_COLORS[tier]
	var boosting := is_boosting()
	for f in flames:
		f.emitting = boosting
	for bm in brake_mats:
		bm.emission_energy_multiplier = 3.0 if in_brake > 0.1 else 0.4
	# Audio
	if engine_player:
		var frac := clampf(absf(speed) / top_speed, 0.0, 1.2)
		var gears := 5.0
		var g := floorf(minf(frac * gears, gears - 1))
		var in_gear := frac * gears - g
		var target_rev := 0.55 + in_gear * 0.6 + g * 0.08
		if _rev_in > 0.1 and absf(speed) < 3.0:
			target_rev = 0.9 + _rev_in * 0.6 # revving at the line
		if grounded == 0:
			target_rev += 0.25
		if boosting:
			target_rev += 0.15
		_rev = lerpf(_rev, target_rev, clampf(10.0 * delta, 0, 1))
		engine_player.pitch_scale = clampf(_rev, 0.3, 2.5)
	if skid_player:
		var sk := 0.0
		if grounded > 0 and absf(speed) > 6.0:
			if drifting:
				sk = 1.0
			elif absf(lat_speed) > 5.0:
				sk = clampf((absf(lat_speed) - 5.0) / 6.0, 0, 1)
		skid_player.volume_db = lerpf(skid_player.volume_db, linear_to_db(maxf(sk, 0.0001)) - 8.0, clampf(10 * delta, 0, 1))
