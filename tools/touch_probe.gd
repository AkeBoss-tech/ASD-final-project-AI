extends SceneTree
# Starts a race with touch controls, drives the joystick with fake touches and
# checks steering, braking and the HUD layout. Run:
#   godot --resolution 1280x720 -s tools/touch_probe.gd
var n := 0
var game
func _initialize() -> void:
	game = root.get_node("Game")
func _touch(idx: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx; e.position = pos; e.pressed = pressed
	Input.parse_input_event(e)
func _drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx; e.position = pos; e.relative = rel
	Input.parse_input_event(e)
func _process(_d: float) -> bool:
	n += 1
	if n == 2:
		game.show_touch = true
		game.touch_scheme = 1
		game.auto_gas = true
		game.mode = game.Mode.QUICK_RACE
		game.track_id = "kenny_raceway"
		game.start_race()
	var vs: Vector2 = root.get_visible_rect().size
	if n == 420:
		_touch(0, Vector2(200, vs.y - 200), true)
	if n == 425:
		_drag(0, Vector2(290, vs.y - 200), Vector2(90, 0))
	if n == 435:
		print("stick right: steer=", game.touch_steer, " thr=", game.touch_throttle)
		_touch(1, Vector2(vs.x - 140, vs.y - 140), true)
	if n == 440:
		print("brake held: brake=", game.touch_brake, " thr=", game.touch_throttle)
		root.get_viewport().get_texture().get_image().save_png("/private/tmp/claude-501/s/130889824270/scratchpad/touch_hud.png")
		_touch(1, Vector2(vs.x - 140, vs.y - 140), false)
		_touch(0, Vector2(290, vs.y - 200), false)
	if n == 450:
		print("released: steer=", game.touch_steer, " brake=", game.touch_brake, " thr=", game.touch_throttle)
		_touch(2, Vector2(vs.x * 0.5 - 165, 52), true)
	if n == 455:
		print("pause tapped: paused=", paused)
		_touch(2, Vector2(vs.x * 0.5 - 165, 52), false)
	if n == 470:
		return true
	return false
