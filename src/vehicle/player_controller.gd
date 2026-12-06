class_name PlayerController
extends RefCounted
## Reads keyboard / gamepad / touch input for one human player.

var prefix := "p1_"
var touch := false
var _steer := 0.0

func _init(player_index: int) -> void:
	prefix = "p%d_" % (player_index + 1)
	touch = player_index == 0

func drive(car: Car, delta: float) -> void:
	var s := Input.get_axis(prefix + "left", prefix + "right")
	var thr := Input.get_action_strength(prefix + "accel")
	var brk := Input.get_action_strength(prefix + "brake")
	var drift := Input.is_action_pressed(prefix + "drift")
	var boost := Input.is_action_pressed(prefix + "boost")
	if touch and Game.touch_active:
		s = clampf(s + Game.touch_steer, -1.0, 1.0)
		thr = maxf(thr, Game.touch_throttle)
		brk = maxf(brk, Game.touch_brake)
		drift = drift or Game.touch_drift
		boost = boost or Game.touch_boost
	# Keyboard steering is digital - ease it in so the car doesn't twitch.
	var rate := 5.5 if absf(s) > absf(_steer) else 10.0
	if touch and Game.touch_active and Game.touch_scheme != Game.TouchScheme.BUTTONS and absf(Game.touch_steer) > 0.0:
		rate = 16.0 # analog stick / tilt: already smooth, keep it responsive
	if signf(s) != signf(_steer) and s != 0.0:
		rate = 14.0
	_steer = move_toward(_steer, s, delta * rate)
	car.in_steer = _steer
	car.in_throttle = thr
	car.in_brake = brk
	car.in_drift = drift
	car.in_boost = boost
