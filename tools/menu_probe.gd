extends SceneTree
# Opens the main menu, presses Start, and walks a few screens, timing each frame.
var m
var step := 0
var t0 := 0
func _initialize() -> void:
	m = load("res://src/ui/main_menu.tscn").instantiate()
	root.add_child(m)
func _process(_d: float) -> bool:
	step += 1
	var now := Time.get_ticks_msec()
	if t0 and now - t0 > 200:
		print("slow frame step=%d %dms" % [step, now - t0])
	t0 = now
	if step == 30:
		print("show_main"); m._show_main()
	if step == 120:
		print("done"); return true
	return false
