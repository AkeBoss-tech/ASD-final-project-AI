class_name TouchControls
extends Control
## On-screen racing controls for phones and tablets, modelled on the usual
## mobile racer layouts:
##   Tilt      - steer by turning the device like a wheel (Real Racing / Asphalt).
##   Joystick  - a floating stick that appears under the left thumb.
##   Buttons   - big left/right steering pads.
## Gas is automatic by default (brake to slow down, like most mobile racers);
## turn "Auto gas" off in Settings for a GAS pedal. Drift, nitro, brake on the
## right; pause, camera, look-back and respawn along the top.

const STICK_R := 105.0
const DRIFT_RADIUS := 104.0
const DEAD := 0.08

var scheme: int = Game.TouchScheme.STICK
var pads: Array = []          # {id, label, pos (anchor-relative), anchor, r, action}
var _fingers := {}            # finger index -> pad id or "stick"
var _pressed := {}            # pad id -> true
var _stick_base := Vector2.ZERO
var _stick_knob := Vector2.ZERO
var _stick_finger := -1
var _tilt_wait := 0.0
var _hint := ""
var _hint_t := 0.0
var _font: Font

var _safe_t := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Game.apply_safe_area(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UIStyle.font()
	scheme = Game.touch_scheme
	Game.touch_active = true
	if scheme == Game.TouchScheme.TILT:
		Game.want_tilt()
		_hint = "Tilt to steer · tap once to allow motion access if asked" if OS.has_feature("web") else "Tilt to steer"
		_hint_t = 4.0
	_build()

func _exit_tree() -> void:
	_release_all()
	Game.touch_active = false
	Game.touch_throttle = 0.0

func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED or what == NOTIFICATION_PAUSED:
		_release_all()

func _build() -> void:
	pads.clear()
	var auto: bool = Game.auto_gas
	# Right cluster (bottom-right anchor).
	var br := Vector2(1, 1)
	if auto:
		_pad("drift", "DRIFT", br, Vector2(-140, -140), DRIFT_RADIUS, "")
	else:
		_pad("gas", "GAS", br, Vector2(-140, -140), 80, "")
		_pad("drift", "DRIFT", br, Vector2(-335, -290), DRIFT_RADIUS, "")
	_pad("brake", "BRAKE", br, Vector2(-335, -100), 68, "")
	_pad("nitro", "NITRO", br, Vector2(-140, -330), 62, "")
	# Left side.
	var bl := Vector2(0, 1)
	match scheme:
		Game.TouchScheme.BUTTONS:
			_pad("left", "‹", bl, Vector2(115, -135), 88, "")
			_pad("right", "›", bl, Vector2(315, -135), 88, "")
		Game.TouchScheme.TILT:
			# Both thumbs are free: mirror drift on the left.
			_pad("drift_l", "DRIFT", bl, Vector2(140, -140), DRIFT_RADIUS, "")
	# Top strip (top-centre anchor).
	var tc := Vector2(0.5, 0)
	_pad("pause", "II", tc, Vector2(-165, 52), 36, "pause")
	_pad("camera", "CAM", tc, Vector2(-55, 52), 36, "p1_camera")
	_pad("look", "BACK", tc, Vector2(55, 52), 36, "p1_lookback")
	_pad("reset", "R", tc, Vector2(165, 52), 36, "p1_reset")
	_stick_base = _stick_home()
	_stick_knob = _stick_base

func _pad(id: String, text: String, anchor: Vector2, off: Vector2, r: float, action: String) -> void:
	pads.append({"id": id, "label": text, "anchor": anchor, "off": off, "r": r, "action": action})

func _pad_pos(p: Dictionary) -> Vector2:
	return size * (p.anchor as Vector2) + (p.off as Vector2)

func _stick_home() -> Vector2:
	return Vector2(200, size.y - 190)

func _in_stick_zone(pos: Vector2) -> bool:
	return pos.x < size.x * 0.45 and pos.y > size.y * 0.3

# --- input -------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			_touch_down(e.index, _local(e.position))
		else:
			_touch_up(e.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		var dp := _local(d.position)
		if _fingers.get(d.index, "") == "stick":
			_move_stick(dp)
		elif _fingers.has(d.index):
			# Slide between pads (e.g. thumb rolls from BRAKE onto DRIFT).
			var hit := _hit(dp)
			var cur: String = _fingers[d.index]
			if hit != "" and hit != cur and not _is_top(hit) and not _is_top(cur):
				_set_pad(cur, false)
				_fingers[d.index] = hit
				_set_pad(hit, true)

## Touch events arrive in viewport space; pads live in this control's space,
## which is inset from the screen edges by the safe area.
func _local(pos: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * pos

func _is_top(id: String) -> bool:
	return id in ["pause", "camera", "look", "reset"]

func _hit(pos: Vector2) -> String:
	# Where thumb padding overlaps, prioritize the visible button.
	var best := 1.25
	var hit := ""
	for p in pads:
		var distance := pos.distance_to(_pad_pos(p)) / float(p.r)
		if distance <= best:
			best = distance
			hit = p.id
	return hit

func _touch_down(idx: int, pos: Vector2) -> void:
	var hit := _hit(pos)
	if hit != "":
		_fingers[idx] = hit
		_set_pad(hit, true)
		return
	if scheme == Game.TouchScheme.STICK and _stick_finger < 0 and _in_stick_zone(pos):
		_stick_finger = idx
		_fingers[idx] = "stick"
		_stick_base = pos
		_stick_knob = pos
		queue_redraw()

func _touch_up(idx: int) -> void:
	if not _fingers.has(idx):
		return
	var id: String = _fingers[idx]
	_fingers.erase(idx)
	if id == "stick":
		_stick_finger = -1
		_stick_base = _stick_home()
		_stick_knob = _stick_base
		Game.touch_steer = 0.0
		queue_redraw()
	else:
		# Another finger may still hold the same pad.
		if not _fingers.values().has(id):
			_set_pad(id, false)

func _move_stick(pos: Vector2) -> void:
	var v := pos - _stick_base
	if v.length() > STICK_R:
		# Let the base trail the thumb so it never runs out of travel.
		_stick_base += v - v.normalized() * STICK_R
		v = pos - _stick_base
	_stick_knob = _stick_base + v
	var x := clampf(v.x / STICK_R, -1.0, 1.0)
	x = 0.0 if absf(x) < DEAD else signf(x) * pow((absf(x) - DEAD) / (1.0 - DEAD), 1.25)
	Game.touch_steer = x
	queue_redraw()

func _set_pad(id: String, on: bool) -> void:
	if on == _pressed.has(id):
		return
	if on:
		_pressed[id] = true
	else:
		_pressed.erase(id)
	for p in pads:
		if p.id == id and p.action != "":
			var a := InputEventAction.new()
			a.action = p.action
			a.pressed = on
			Input.parse_input_event(a)
	_apply()
	queue_redraw()

func _apply() -> void:
	Game.touch_brake = 1.0 if _pressed.has("brake") else 0.0
	Game.touch_drift = _pressed.has("drift") or _pressed.has("drift_l")
	Game.touch_boost = _pressed.has("nitro")
	if Game.auto_gas:
		# Braking lifts off the auto-throttle.
		Game.touch_throttle = 0.0 if _pressed.has("brake") else 1.0
	else:
		Game.touch_throttle = 1.0 if _pressed.has("gas") else 0.0
	if scheme == Game.TouchScheme.BUTTONS:
		Game.touch_steer = (1.0 if _pressed.has("right") else 0.0) - (1.0 if _pressed.has("left") else 0.0)

func _release_all() -> void:
	for id in _pressed.keys():
		_set_pad(id, false)
	_fingers.clear()
	_pressed.clear()
	_stick_finger = -1
	Game.touch_steer = 0.0
	Game.touch_brake = 0.0
	Game.touch_drift = false
	Game.touch_boost = false
	if is_inside_tree():
		_stick_base = _stick_home()
		_stick_knob = _stick_base
		_apply()
		queue_redraw()

# --- per frame -----------------------------------------------------------------

func _process(delta: float) -> void:
	# The notch moves sides when the phone flips between the two landscapes.
	_safe_t -= delta
	if _safe_t <= 0.0:
		_safe_t = 0.5
		Game.apply_safe_area(self)
	if _stick_finger < 0 and scheme == Game.TouchScheme.STICK:
		var home := _stick_home()
		if home != _stick_base:
			_stick_base = home
			_stick_knob = home
			queue_redraw()
	if scheme == Game.TouchScheme.TILT:
		var t := Game.tilt_steer()
		if is_nan(t):
			_tilt_wait += delta
			if _tilt_wait > 7.0:
				# No sensor (desktop, or permission refused): fall back to the stick.
				scheme = Game.TouchScheme.STICK
				_hint = "Tilt isn't available here · switched to the joystick"
				_hint_t = 4.0
				_build()
		else:
			Game.touch_steer = t
			queue_redraw()
	if _hint_t > 0.0:
		_hint_t -= delta
		queue_redraw()
	_apply()

func _draw() -> void:
	for p in pads:
		var c := _pad_pos(p)
		var r: float = p.r
		var on := _pressed.has(p.id)
		var fill := Color(1, 1, 1, 0.32) if on else Color(0.05, 0.06, 0.1, 0.32)
		if p.id == "nitro":
			fill = Color(0.2, 0.75, 1.0, 0.55 if on else 0.25)
		elif p.id == "brake" and on:
			fill = Color(1.0, 0.3, 0.25, 0.5)
		var edge := Color.WHITE
		match p.id:
			"brake": edge = UIStyle.HOT
			"drift", "drift_l": edge = UIStyle.ACCENT
			"nitro", "gas": edge = UIStyle.ACCENT2
		draw_circle(c, r, Color("06122670"))
		draw_circle(c, r, fill)
		draw_arc(c, r, 0, TAU, 48, Color(edge, 1.0 if on else 0.78), 6.0 if on else 3.5, true)
		var fs := int(clampf(r * 0.36, 16, 40))
		if p.label in ["‹", "›"]:
			fs = int(r * 0.9)
		var tw := _font.get_string_size(p.label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string_outline(_font, c + Vector2(-tw.x * 0.5, fs * 0.36), p.label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.6))
		draw_string(_font, c + Vector2(-tw.x * 0.5, fs * 0.36), p.label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95))
	if scheme == Game.TouchScheme.STICK:
		var active := _stick_finger >= 0
		draw_circle(_stick_base, STICK_R, Color(0.05, 0.06, 0.1, 0.3 if active else 0.18))
		draw_arc(_stick_base, STICK_R, 0, TAU, 64, Color(1, 1, 1, 0.5 if active else 0.25), 3.0, true)
		draw_circle(_stick_knob, 46, Color(1, 1, 1, 0.55 if active else 0.3))
		if not active:
			var t := "STEER"
			var tw2 := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
			draw_string(_font, _stick_base + Vector2(-tw2.x * 0.5, STICK_R + 28), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.5))
	elif scheme == Game.TouchScheme.TILT:
		# Little steering-wheel indicator under the top strip.
		var c := Vector2(size.x * 0.5, 130)
		draw_arc(c, 34, PI * 1.1, PI * 1.9, 24, Color(1, 1, 1, 0.35), 4.0, true)
		var a := PI * 1.5 + Game.touch_steer * PI * 0.4
		draw_line(c, c + Vector2(cos(a), sin(a)) * 34, Color(1, 0.8, 0.2, 0.9), 5.0, true)
	if _hint_t > 0.0:
		var a2 := clampf(_hint_t, 0.0, 1.0)
		var tw3 := _font.get_string_size(_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
		var pos := Vector2(size.x * 0.5 - tw3.x * 0.5, size.y * 0.3)
		draw_string_outline(_font, pos, _hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, 6, Color(0, 0, 0, 0.8 * a2))
		draw_string(_font, pos, _hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1, 1, 1, a2))
