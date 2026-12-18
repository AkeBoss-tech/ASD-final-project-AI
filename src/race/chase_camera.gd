class_name ChaseCamera
extends Camera3D
## Speed-reactive chase cam with drift swing, boost FOV kick, shake,
## look-back, and cinematic orbit/TV modes.

enum View { CHASE, FAR, HOOD, TOP }
enum Cine { NONE, ORBIT, TV, GRID }

var target: Car
var view: int = View.CHASE
var cine: int = Cine.NONE
var prefix := "p1_"
var trauma := 0.0
var _dir := Vector3.FORWARD
var _fov := 72.0
var _orbit := 0.0
var _tv_pos := Vector3.ZERO
var _tv_timer := 0.0
var track: TrackData
var cars: Array = []   # other cars to fade out when they block the view

func _ready() -> void:
	near = 0.2
	far = 2500.0
	fov = 72.0

func snap() -> void:
	if target == null:
		return
	_dir = -target.global_transform.basis.z
	_dir.y = 0
	_dir = _dir.normalized()
	fov = _fov
	global_position = _desired()
	look_at(target.global_position + _dir * 5.0 + Vector3.UP, Vector3.UP)

func add_trauma(a: float) -> void:
	if Game.camera_shake:
		trauma = minf(trauma + a, 1.0)

func _desired() -> Vector3:
	var spd := absf(target.speed)
	var frac := clampf(spd / 45.0, 0.0, 1.3)
	var dist := 6.0 + frac * 1.3
	var h := 2.55 + frac * 0.2
	if view == View.FAR:
		dist = 9.0 + frac * 2.0
		h = 3.6
	var d := _dir
	if Input.is_action_pressed(prefix + "lookback") and cine == Cine.NONE:
		d = -d
	return target.global_position - d * dist + Vector3.UP * h

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(prefix + "camera") and cine == Cine.NONE:
		view = (view + 1) % 4

func _physics_process(delta: float) -> void:
	if target == null:
		return
	match cine:
		Cine.GRID:
			# Stay inside the lane boundaries, clear of stands and roadside props.
			_orbit = minf(1.0, _orbit + delta / 2.6)
			var t := smoothstep(0.0, 1.0, _orbit)
			var grid := target.global_transform
			var offset := Vector3(lerpf(3.0, 1.0, t), lerpf(4.0, 2.1, t), lerpf(8.0, 5.5, t))
			global_position = grid * offset
			look_at(grid * Vector3(0, 0.55, -1), Vector3.UP)
			fov = 51.0
			return
		Cine.ORBIT:
			_orbit += delta * 0.45
			var c := target.global_position
			var off := Vector3(cos(_orbit), 0, sin(_orbit)) * 8.5 + Vector3.UP * 3.0
			global_position = global_position.lerp(c + off, clampf(4.0 * delta, 0, 1))
			look_at(c + Vector3.UP * 0.6, Vector3.UP)
			fov = lerpf(fov, 55.0, delta * 2.0)
			return
		Cine.TV:
			_tv_timer -= delta
			var c2 := target.global_position
			if _tv_timer <= 0.0 or _tv_pos.distance_to(c2) > 70.0:
				_tv_timer = 4.0
				if track:
					var ahead := track.dist_of(c2, target.idx) + 40.0
					var side := 1.0 if randf() > 0.5 else -1.0
					_tv_pos = track.point_at(ahead, side * (track.half_w[track.idx_of_dist(ahead)] + 9.0)) + Vector3.UP * randf_range(2.0, 7.0)
				else:
					_tv_pos = c2 + Vector3(15, 6, 15)
			global_position = _tv_pos
			look_at(c2 + Vector3.UP * 0.5, Vector3.UP)
			fov = lerpf(fov, clampf(900.0 / maxf(_tv_pos.distance_to(c2), 1.0), 18.0, 60.0), delta * 3.0)
			return
	var fwd := -target.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var vel := target.linear_velocity
	vel.y = 0
	var want := fwd
	if vel.length() > 6.0 and target.speed > 0.0:
		want = fwd.lerp(vel.normalized(), 0.45 if target.drifting else 0.25).normalized()
	_dir = _dir.slerp(want, clampf(5.0 * delta, 0, 1)).normalized()
	if view == View.TOP:
		# Top-down: high above the car, rotating with it, looking a bit ahead.
		var spd := clampf(absf(target.speed) / 45.0, 0.0, 1.3)
		var height := 26.0 + spd * 8.0
		var ahead := _dir * (4.0 + spd * 6.0)
		var p2 := target.global_position + ahead + Vector3.UP * height - _dir * 3.0
		global_position = global_position.lerp(p2, clampf(10.0 * delta, 0, 1))
		var lb2 := Input.is_action_pressed(prefix + "lookback")
		look_at(target.global_position + ahead, -_dir if lb2 else _dir)
		fov = lerpf(fov, 50.0, clampf(4.0 * delta, 0, 1))
		_fov = fov
		_hide_blockers()
		return
	if view == View.HOOD:
		var xf := target.global_transform
		global_position = xf * Vector3(0, 1.05, -0.4)
		var lb := Input.is_action_pressed(prefix + "lookback")
		look_at(global_position + (-xf.basis.z if not lb else xf.basis.z) * 10.0 + xf.basis.y * 0.2, xf.basis.y)
	else:
		var des := _desired()
		# Rotation lag comes from _dir smoothing; position stays locked on so
		# the car never drifts away from the camera at speed.
		var p := des
		p.y = lerpf(global_position.y, des.y, 1.0 - exp(-8.0 * delta))
		global_position = p
		var look := target.global_position + _dir * 4.0 + Vector3.UP * 1.1
		if Input.is_action_pressed(prefix + "lookback"):
			look = target.global_position - _dir * 4.0 + Vector3.UP * 1.1
		look_at(look, Vector3.UP)
	_hide_blockers()
	# FOV
	var frac := clampf(absf(target.speed) / 45.0, 0.0, 1.4)
	var tf := 68.0 + frac * 9.0 + (8.0 if target.is_boosting() else 0.0)
	_fov = lerpf(_fov, tf, clampf(4.0 * delta, 0, 1))
	fov = _fov
	# Shake
	if trauma > 0.0:
		trauma = maxf(trauma - delta * 1.6, 0.0)
		var s := trauma * trauma
		h_offset = randf_range(-1, 1) * s * 0.35
		v_offset = randf_range(-1, 1) * s * 0.35
	else:
		var hum := 0.0
		if target.is_boosting():
			hum = 0.02
		h_offset = randf_range(-1, 1) * hum
		v_offset = randf_range(-1, 1) * hum

## A car sitting directly between the lens and our car turns see-through
## (never hidden) so it can't blank the screen. Cars beside or behind the
## camera are left alone.
func _hide_blockers() -> void:
	var cp := global_position
	var tp := target.global_position + Vector3.UP * 0.6
	var seg := tp - cp
	var fwd := -global_transform.basis.z
	for c in cars:
		if c == target or not is_instance_valid(c):
			continue
		var p: Vector3 = c.global_position + Vector3.UP * 0.6
		var rel := p - cp
		var fade := 0.0
		if rel.dot(fwd) > 0.5:
			var t := clampf(rel.dot(seg) / maxf(seg.length_squared(), 0.01), 0.0, 1.0)
			var off := p.distance_to(cp + seg * t)
			if t < 0.75 and off < 1.1:
				fade = 0.65
		# A car right beside the lens goes see-through instead of filling the screen.
		var dcam := p.distance_to(cp)
		if dcam < 3.6:
			fade = maxf(fade, lerpf(0.8, 0.0, clampf((dcam - 1.8) / 1.8, 0.0, 1.0)))
		c.set_fade(fade)
