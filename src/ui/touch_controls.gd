class_name TouchControls
extends Control
## On-screen buttons for phones/tablets. Auto-accelerates; steer with the
## left buttons, brake/drift/nitro on the right.

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	Game.touch_active = true
	Game.touch_throttle = 1.0
	_btn("◀", "p1_left", Vector2(30, -190), 150, Control.PRESET_BOTTOM_LEFT)
	_btn("▶", "p1_right", Vector2(200, -190), 150, Control.PRESET_BOTTOM_LEFT)
	_btn("BRAKE", "p1_brake", Vector2(-170, -190), 140, Control.PRESET_BOTTOM_RIGHT)
	_btn("DRIFT", "p1_drift", Vector2(-330, -160), 140, Control.PRESET_BOTTOM_RIGHT)
	_btn("NITRO", "p1_boost", Vector2(-170, -350), 140, Control.PRESET_BOTTOM_RIGHT)
	_btn("↺", "p1_reset", Vector2(-110, 150), 80, Control.PRESET_TOP_RIGHT)

func _exit_tree() -> void:
	Game.touch_active = false
	Game.touch_throttle = 0.0

func _btn(text: String, action: String, pos: Vector2, size: float, anchor: int) -> void:
	var holder := Control.new()
	holder.set_anchors_preset(anchor)
	holder.position = pos
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length()
			var a := 0.0
			if d < 30.0:
				a = 0.28
			if d >= 27.0 and d < 31.0:
				a = 0.7
			img.set_pixel(x, y, Color(1, 1, 1, a))
	var tex := ImageTexture.create_from_image(img)
	var b := TouchScreenButton.new()
	b.texture_normal = tex
	b.action = action
	b.scale = Vector2.ONE * (size / 64.0)
	b.passby_press = true
	holder.add_child(b)
	var l := UIStyle.label(text, int(size * 0.2), Color(1, 1, 1, 0.9), true, HORIZONTAL_ALIGNMENT_CENTER)
	l.size = Vector2(size, size)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(l)
