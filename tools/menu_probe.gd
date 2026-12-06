extends SceneTree
# Opens the main menu, walks to the car page, checks it fits or scrolls, and times frames.
var m
var step := 0
var t0 := 0
func _initialize() -> void:
	m = load("res://src/ui/main_menu.tscn").instantiate()
	root.add_child(m)
func _wheel(down: bool) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
		e.pressed = pressed
		e.position = Vector2(1000, 500)
		e.global_position = e.position
		Input.parse_input_event(e)
func _process(_d: float) -> bool:
	step += 1
	var now := Time.get_ticks_msec()
	if t0 and now - t0 > 200:
		print("slow frame step=%d %dms" % [step, now - t0])
	t0 = now
	if step == 30:
		print("show_main"); m._show_main()
	if step == 60:
		m._pick_mode(Game.Mode.QUICK_RACE)
	if step == 100:
		print("page=", m.content.custom_minimum_size, " view=", m.scroller.size, " max=", m.scroller.get_v_scroll_bar().max_value)
		for i in 5: _wheel(true)
	if step == 130:
		print("scrolled to ", m.scroller.scroll_vertical)
		root.get_viewport().get_texture().get_image().save_png("/private/tmp/claude-501/s/130889824270/scratchpad/cars.png")
	if step == 140:
		print("done"); return true
	return false
