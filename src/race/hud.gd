class_name HUD
extends Control
## Per-player race HUD.

var car: Car
var race: Node
var compact := false

var pos_label: Label
var pos_of: Label
var lap_label: Label
var time_label: Label
var lap_time_label: Label
var best_label: Label
var speed_label: Label
var kmh_label: Label
var msg_label: Label
var sub_label: Label
var big_label: Label
var mode_label: Label
var board: VBoxContainer
var minimap: Minimap
var gauge: Control
var _msg_t := 0.0
var _big_t := 0.0
var _sub_t := 0.0

func setup(c: Car, r: Node, is_compact: bool) -> void:
	car = c
	race = r
	compact = is_compact
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not compact:
		Game.apply_safe_area(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := 0.75 if compact else 1.0
	# Keep the road visible between the two small instrument panels.
	_plate(Vector2.ZERO, Vector2(14, 12), Vector2(206, 133) * s)
	_plate(Vector2(1, 0), Vector2(-212 * s - 14, 12), Vector2(212, 115) * s)
	# Position (top-left)
	pos_label = UIStyle.label("1st", int(48 * s), UIStyle.ACCENT, true)
	pos_label.position = Vector2(29, 11)
	add_child(pos_label)
	pos_of = UIStyle.label("/ 8", int(26 * s), UIStyle.TEXT, true)
	pos_of.position = Vector2(24 + 118 * s, 34 * s)
	add_child(pos_of)
	lap_label = UIStyle.label("LAP 1/3", int(23 * s), UIStyle.TEXT, true)
	lap_label.position = Vector2(30, 63 * s + 6)
	add_child(lap_label)
	mode_label = UIStyle.label("", int(18 * s), UIStyle.ACCENT2, true)
	mode_label.position = Vector2(30, 95 * s + 6)
	add_child(mode_label)
	# Times (top-right)
	var tr := VBoxContainer.new()
	_place(tr, Vector2(1, 0), Vector2(-260 * s - 28, 14), Vector2(260 * s, 120))
	tr.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(tr)
	time_label = UIStyle.label("0:00.00", int(29 * s), UIStyle.TEXT, true, HORIZONTAL_ALIGNMENT_RIGHT)
	lap_time_label = UIStyle.label("LAP 0:00.00", int(17 * s), UIStyle.DIM, false, HORIZONTAL_ALIGNMENT_RIGHT)
	best_label = UIStyle.label("BEST --:--.--", int(17 * s), UIStyle.DIM, false, HORIZONTAL_ALIGNMENT_RIGHT)
	tr.add_child(time_label)
	tr.add_child(lap_time_label)
	tr.add_child(best_label)
	# Leaderboard (left)
	if not compact:
		board = VBoxContainer.new()
		board.position = Vector2(14, 153)
		board.custom_minimum_size.x = 206
		board.add_theme_constant_override("separation", 2)
		add_child(board)
	# Speed gauge (bottom-right)
	gauge = Control.new()
	var touch_ui := Game.show_touch and not compact
	if touch_ui:
		# Thumbs live in the bottom corners on phones: gauge goes bottom-centre.
		s = 0.8
		_place(gauge, Vector2(0.5, 1), Vector2(-120 * s, -170 * s - 4), Vector2(240, 150) * s)
	else:
		_place(gauge, Vector2(1, 1), Vector2(-250 * s - 10, -160 * s - 6), Vector2(240, 150) * s)
	gauge.draw.connect(_draw_gauge)
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(gauge)
	speed_label = UIStyle.label("0", int(56 * s), UIStyle.TEXT, true, HORIZONTAL_ALIGNMENT_CENTER)
	speed_label.position = Vector2(50, 36) * s
	speed_label.size = Vector2(140, 60) * s
	gauge.add_child(speed_label)
	kmh_label = UIStyle.label("KM/H", int(16 * s), UIStyle.DIM, true, HORIZONTAL_ALIGNMENT_CENTER)
	kmh_label.position = Vector2(50, 106) * s
	kmh_label.size = Vector2(140, 20) * s
	gauge.add_child(kmh_label)
	# Minimap (bottom-left)
	minimap = Minimap.new()
	var ms := 210.0 * s
	if touch_ui:
		ms = 170.0
		_place(minimap, Vector2(1, 0), Vector2(-ms - 14, 130), Vector2(ms, ms))
		s = 1.0
	else:
		_place(minimap, Vector2(0, 1), Vector2(14, -ms - 14), Vector2(ms, ms))
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(minimap)
	# Centre messages
	big_label = UIStyle.label("", int(130 * s), UIStyle.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER)
	_place(big_label, Vector2(0.5, 0.5), Vector2(-400, -145) * s, Vector2(800, 170) * s)
	big_label.pivot_offset = big_label.size * 0.5
	add_child(big_label)
	msg_label = UIStyle.label("", int(44 * s), UIStyle.TEXT, true, HORIZONTAL_ALIGNMENT_CENTER)
	_place(msg_label, Vector2(0.5, 0), Vector2(-450, 150) * s, Vector2(900, 60) * s)
	msg_label.pivot_offset = msg_label.size * 0.5
	add_child(msg_label)
	sub_label = UIStyle.label("", int(28 * s), UIStyle.ACCENT2, true, HORIZONTAL_ALIGNMENT_CENTER)
	_place(sub_label, Vector2(0.5, 1), Vector2(-450, -200) * s, Vector2(900, 40) * s)
	sub_label.pivot_offset = sub_label.size * 0.5
	add_child(sub_label)

func _plate(anchor: Vector2, offset: Vector2, dimensions: Vector2) -> void:
	var plate := Panel.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("061226d6")
	style.set_corner_radius_all(9)
	style.border_width_top = 3
	style.border_color = UIStyle.ACCENT2
	plate.add_theme_stylebox_override("panel", style)
	_place(plate, anchor, offset, dimensions)
	add_child(plate)

func _place(c: Control, anchor: Vector2, offset: Vector2, sz: Vector2) -> void:
	c.anchor_left = anchor.x
	c.anchor_right = anchor.x
	c.anchor_top = anchor.y
	c.anchor_bottom = anchor.y
	c.offset_left = offset.x
	c.offset_top = offset.y
	c.offset_right = offset.x + sz.x
	c.offset_bottom = offset.y + sz.y

func init_minimap(t: TrackData, cars: Array) -> void:
	minimap.setup(t, cars, car)

func big(text: String, color := UIStyle.ACCENT, dur := 0.9) -> void:
	big_label.text = text
	big_label.add_theme_color_override("font_color", color)
	big_label.scale = Vector2(1.6, 1.6)
	big_label.modulate.a = 1.0
	_big_t = dur
	var tw := create_tween()
	tw.tween_property(big_label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func message(text: String, color := UIStyle.TEXT, dur := 1.8) -> void:
	msg_label.text = text
	msg_label.add_theme_color_override("font_color", color)
	msg_label.scale = Vector2(1.3, 1.3)
	msg_label.modulate.a = 1.0
	_msg_t = dur
	var tw := create_tween()
	tw.tween_property(msg_label, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func sub(text: String, color := UIStyle.ACCENT2, dur := 1.2) -> void:
	sub_label.text = text
	sub_label.add_theme_color_override("font_color", color)
	sub_label.scale = Vector2(1.25, 1.25)
	sub_label.modulate.a = 1.0
	_sub_t = dur
	var tw := create_tween()
	tw.tween_property(sub_label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _process(delta: float) -> void:
	if car == null:
		return
	if not compact and Game.is_mobile:
		Game.apply_safe_area(self)
	_big_t -= delta
	_msg_t -= delta
	_sub_t -= delta
	big_label.modulate.a = clampf(_big_t * 3.0, 0.0, 1.0)
	msg_label.modulate.a = clampf(_msg_t * 3.0, 0.0, 1.0)
	sub_label.modulate.a = clampf(_sub_t * 3.0, 0.0, 1.0)
	var n: int = race.active_count()
	pos_label.text = Game.ordinal(car.place)
	pos_label.add_theme_color_override("font_color", [UIStyle.ACCENT, Color(0.85, 0.88, 0.95), Color(0.95, 0.6, 0.3)][car.place - 1] if car.place <= 3 else UIStyle.TEXT)
	pos_of.text = "/ %d" % n
	pos_of.position.x = pos_label.position.x + pos_label.get_minimum_size().x + 4
	var show_pos: bool = race.shows_positions()
	pos_label.visible = show_pos
	pos_of.visible = show_pos
	lap_label.text = race.lap_text(car)
	mode_label.text = race.mode_text(car)
	var now: float = race.race_time
	time_label.text = Game.fmt_time(car.finish_time if car.finished else now)
	lap_time_label.text = "LAP " + Game.fmt_time(now - car.lap_start if not car.finished else 0.0)
	best_label.text = "BEST " + Game.fmt_time(car.best_lap)
	var kmh := int(absf(car.speed) * 3.6)
	speed_label.text = str(kmh)
	gauge.queue_redraw()
	if board:
		board.visible = show_pos
		if show_pos:
			_update_board()

func _update_board() -> void:
	var order: Array = race.standings()
	var want := mini(order.size(), 3)
	var first := clampi(order.find(car) - 1, 0, order.size() - want)
	while board.get_child_count() < want:
		var l := UIStyle.label("", 18, UIStyle.TEXT)
		var style := StyleBoxFlat.new()
		style.bg_color = Color("061226ba")
		style.set_corner_radius_all(5)
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		l.add_theme_stylebox_override("normal", style)
		board.add_child(l)
	while board.get_child_count() > want:
		var c := board.get_child(board.get_child_count() - 1)
		board.remove_child(c)
		c.queue_free()
	for k in want:
		var c: Car = order[first + k]
		var l: Label = board.get_child(k)
		var tag := ""
		if c.finished:
			tag = "  · FIN"
		l.text = "  %02d     %s%s" % [first + k + 1, c.driver_name, tag]
		var col := UIStyle.TEXT
		if c == car:
			col = UIStyle.ACCENT
		elif c.player_index >= 0:
			col = UIStyle.ACCENT2
		elif c.eliminated:
			col = Color(0.5, 0.5, 0.5)
		l.add_theme_color_override("font_color", col)

func _draw_gauge() -> void:
	var s := gauge.size.x / 240.0
	var c := Vector2(120, 88) * s
	var r := 78.0 * s
	var a0 := PI * 0.8
	var a1 := PI * 2.2
	gauge.draw_circle(c, r, Color("061226d9"), true, -1, true)
	var frac := clampf(absf(car.speed) / (car.top_speed * Car.BOOST_SPEED), 0.0, 1.0)
	var col := UIStyle.ACCENT
	if car.is_boosting():
		col = Color(0.3, 0.9, 1.0)
	for i in 28:
		var start := lerpf(a0, a1, i / 28.0)
		var end := lerpf(a0, a1, (i + 0.83) / 28.0)
		gauge.draw_arc(c, r, start, end, 5, col if i < frac * 28 else Color("354964"), 10 * s, true)
	# Nitro bar
	var bw := 190.0 * s
	var bx := c.x - bw * 0.5
	var by := 134.0 * s
	if car.nitro_on:
		gauge.draw_rect(Rect2(bx - 2, by - 2, bw + 4, 14 * s + 4), Color(0, 0, 0, 0.6))
		var ncol := Color(0.2, 0.7, 1.0) if not car.nitro_active else Color(1.0, 1.0, 1.0)
		gauge.draw_rect(Rect2(bx, by, bw * car.nitro, 14 * s), ncol)
		gauge.draw_string(UIStyle.font(), Vector2(bx, by - 4), "NITRO", HORIZONTAL_ALIGNMENT_LEFT, -1, int(14 * s), UIStyle.DIM)
	if car.drafting > 0.3 and not car.drifting:
		gauge.draw_string(UIStyle.font(), Vector2(bx + bw * 0.62, by - 4), "SLIPSTREAM", HORIZONTAL_ALIGNMENT_LEFT, -1, int(13 * s), Color(0.5, 0.9, 1.0, car.drafting))
	# Drift charge pips
	if car.drifting:
		for k in 3:
			var lit := car.drift_tier > k
			var pc: Color = Car.TIER_COLORS[k + 1] if lit else Color(0.2, 0.2, 0.25, 0.8)
			gauge.draw_circle(Vector2(bx + bw - 10 * s - (2 - k) * 22 * s, by - 12 * s), 7 * s, pc)
