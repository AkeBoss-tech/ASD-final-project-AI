class_name AIController
extends RefCounted
## Spline-following AI with curvature speed planning, racing line,
## overtaking/avoidance, drifting, nitro usage and difficulty tiers.

var track: TrackData
var race: Node
var skill := 1.0          # straight-line pace multiplier
var corner_skill := 1.0   # how hard it pushes in corners
var line_use := 1.0       # how closely it follows the racing line
var drift_use := 0.6      # chance-ish of drifting corners
var wobble := 0.0         # steering noise for easy AIs
var lane_bias := 0.0
var avoid := 0.0
var _avoid_target := 0.0
var _t := 0.0
var _drift_hold := 0.0
var _boost_hold := 0.0
var _slow_t := 0.0
var _reverse_t := 0.0

var style := "consistent"
var brake_dec := 24.0
var pass_gap := 3.2
var nitro_threshold := 0.6
var _mistake_t := 0.0
var _rng: RandomNumberGenerator

func _init(t: TrackData, r: Node, difficulty: int, rng: RandomNumberGenerator, profile: Dictionary = {}) -> void:
	_rng = rng
	track = t
	race = r
	var base_skill: Array = [0.9, 0.95, 0.99, 1.02]
	var base_corner: Array = [0.9, 0.96, 1.0, 1.04]
	skill = base_skill[difficulty] + rng.randf_range(-0.012, 0.012)
	corner_skill = base_corner[difficulty] + rng.randf_range(-0.02, 0.02)
	line_use = [0.5, 0.75, 0.95, 1.0][difficulty]
	drift_use = [0.0, 0.15, 0.3, 0.4][difficulty]
	wobble = [0.12, 0.05, 0.0, 0.0][difficulty]
	lane_bias = rng.randf_range(-1.0, 1.0)
	_t = rng.randf() * 100.0
	if not profile.is_empty():
		style = profile.style
		skill += (float(profile.rating) - 0.6) * 0.04
		corner_skill += (float(profile.rating) - 0.6) * 0.05
		match style:
			"aggressive":
				corner_skill += 0.03
				brake_dec = 28.0
				pass_gap = 2.5
			"consistent":
				wobble = 0.0
				lane_bias = 0.0
				line_use = 1.0
			"drifter":
				drift_use = 0.85
			"nitro":
				nitro_threshold = 0.3
			"rookie":
				wobble += 0.06
				corner_skill -= 0.03
			"defender":
				pass_gap = 3.0

func drive(car: Car, delta: float) -> void:
	_t += delta
	var v := car.speed
	var i := car.idx
	var look := 7.0 + absf(v) * 0.42
	var d_target := car.dist + look
	var ti := track.idx_of_dist(d_target)
	_update_avoid(car, delta)
	var hw := track.half_w[ti] - 1.6
	var lat := clampf(track.line[ti] * line_use + lane_bias * (1.0 - line_use * 0.6) + avoid, -hw, hw)
	if track.is_gap_dist(d_target) or track.is_gap_dist(car.dist + 25.0):
		lat = clampf(lat, -2.0, 2.0)
	var target := track.point_at(d_target, lat)
	var xf := car.global_transform
	var to := target - xf.origin
	var fwd := -xf.basis.z
	var right := xf.basis.x
	var ang := atan2(to.dot(right), to.dot(fwd))
	var steer := clampf(ang * 2.4, -1.0, 1.0)
	if wobble > 0.0:
		steer = clampf(steer + sin(_t * 1.7) * wobble, -1.0, 1.0)
	# --- speed planning ---
	var allowed := INF
	var cs := corner_skill
	if style == "rookie":
		# Occasionally overcooks a corner under pressure.
		_mistake_t -= delta
		if _mistake_t < -12.0 and _rng.randf() < 0.01:
			_mistake_t = 1.6
		if _mistake_t > 0.0:
			cs += 0.18
	var bd := minf(brake_dec, car.brake_decel * 0.85)
	var horizon := clampi(int((v * v / (2.0 * bd) + 30.0) / TrackData.SPACING), 10, 110)
	var max_k_ahead := 0.0
	var grip_f := lerpf(1.0, track.grip, 0.8) if car.hmode != 2 else 1.0
	for k in range(1, horizon, 2):
		var j := (i + k) % track.count
		var kap := absf(track.curv[j])
		if k * TrackData.SPACING < 60.0:
			max_k_ahead = maxf(max_k_ahead, kap)
		if kap < 0.004:
			continue
		var vc := car.corner_speed(kap) * cs * grip_f
		if car.drifting:
			vc *= 1.06
		var vallow := sqrt(vc * vc + 2.0 * bd * k * TrackData.SPACING)
		allowed = minf(allowed, vallow)
	var throttle := 1.0
	var brake := 0.0
	if v > allowed + 2.5:
		throttle = 0.0
		brake = 1.0
	elif v > allowed:
		throttle = 0.25
	car.ai_speed_mult = clampf(skill * race.pace_norm(car) * race.rubber_band(car), 0.7, 1.25)
	# --- drifting ---
	var here_k := track.curv[(i + int(look / TrackData.SPACING)) % track.count]
	if not car.drifting:
		if absf(here_k) > 0.02 and v > 20.0 and drift_use > 0.0 and car.hmode != 2 and signf(here_k) == signf(steer) and absf(steer) > 0.35:
			if fmod(_t * 13.7, 1.0) < drift_use:
				_drift_hold = 1.2
	if _drift_hold > 0.0:
		_drift_hold -= delta
		if absf(here_k) > 0.012:
			_drift_hold = maxf(_drift_hold, 0.15)
		if car.drifting and car.drift_tier >= 3:
			_drift_hold = minf(_drift_hold, 0.05)
	car.in_drift = _drift_hold > 0.0
	# --- nitro on straights ---
	if _boost_hold > 0.0:
		_boost_hold -= delta
	elif car.nitro > nitro_threshold and max_k_ahead < 0.006 and v > 15.0 and not car.drifting:
		_boost_hold = 0.8
	if max_k_ahead > 0.015:
		_boost_hold = 0.0
	car.in_boost = _boost_hold > 0.0
	# Recovery: if pinned against something, back out and turn away.
	if car.controls_enabled and absf(v) < 2.5 and not car.finished:
		_slow_t += delta
	else:
		_slow_t = 0.0
	if _slow_t > 1.0 and _reverse_t <= 0.0:
		_reverse_t = 1.3
		_slow_t = 0.0
	if _reverse_t > 0.0:
		_reverse_t -= delta
		car.in_steer = -steer
		car.in_throttle = 0.0
		car.in_brake = 1.0
		car.in_drift = false
		car.in_boost = false
		return
	car.in_steer = steer
	car.in_throttle = throttle
	car.in_brake = brake

func _update_avoid(car: Car, delta: float) -> void:
	_avoid_target = 0.0
	var my_lat := car.lateral
	for other in race.cars:
		if other == car or other.eliminated:
			continue
		var dd := track.delta_dist(other.dist, car.dist)
		if dd < 1.0 or dd > 22.0:
			continue
		var dl: float = other.lateral - my_lat
		if absf(dl) > 2.6:
			continue
		if other.speed > car.speed + 2.0:
			continue
		var hw := track.half_w[car.idx] - 1.8
		var go_right := dl < 0.0
		if other.lateral > hw - 3.0:
			go_right = false
		elif other.lateral < -hw + 3.0:
			go_right = true
		_avoid_target = (other.lateral + (pass_gap if go_right else -pass_gap)) - (track.line[car.idx] * line_use)
		break
	# Defenders cover the inside when someone is right behind them.
	if style == "defender" and _avoid_target == 0.0:
		for other in race.cars:
			if other == car or other.eliminated:
				continue
			var behind := track.delta_dist(car.dist, other.dist)
			if behind > 2.0 and behind < 14.0 and other.speed > car.speed - 1.0:
				var want: float = clampf(other.lateral - track.line[car.idx] * line_use, -2.5, 2.5)
				_avoid_target = want
				break
	avoid = move_toward(avoid, _avoid_target, delta * 5.0)
