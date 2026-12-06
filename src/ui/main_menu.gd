extends Control
## Front end: title, mode select, car showroom, track/cup select, settings.

const RACE_SCENE := preload("res://src/race/race.tscn")

var bg_race: Node
var layer: CanvasLayer
var root: Control
var content: Control
var scroller: ScrollContainer
# Touch drag-to-scroll state.
var _drag_idx := -1
var _drag_y0 := 0.0
var _drag_s0 := 0
var _drag_target := 0.0
var _dragging := false
var title_box: Control
var _back_cb: Callable
var _pick_player := 0
var _car_index := 0
var _paint_index := 0
var _preview_vp: SubViewport
var _preview_pivot: Node3D
var _preview_car: Node3D
var _track_list: Array = []
var _track_index := 0
var _cup_index := 0
var _first_show := true

func _ready() -> void:
	theme = UIStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spawn_background()
	layer = CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	root = Control.new()
	root.theme = UIStyle.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.02, 0.06, 0.35)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)
	# Pages are laid out on a 1280x720 canvas; taller pages scroll.
	scroller = ScrollContainer.new()
	scroller.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.follow_focus = true
	root.add_child(scroller)
	content = Control.new()
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroller.add_child(content)
	Sfx.play_music()
	Sfx.set_music_duck(0.0)
	_show_title()

func _spawn_background() -> void:
	var saved_mode := Game.mode
	var saved_track := Game.track_id
	Game.mode = Game.Mode.ATTRACT
	var pool := ["kenny_raceway", "pine_valley", "harbor_nights", "sunset_canyon", "crossroads", "glacier_pass", "volcano_ridge", "sky_highway"]
	Game.track_id = pool[randi() % pool.size()]
	bg_race = RACE_SCENE.instantiate()
	add_child(bg_race)
	Game.mode = saved_mode
	Game.track_id = saved_track

## Phones: drag anywhere to scroll a page, without the drag also tapping the
## button it started on.
func _input(event: InputEvent) -> void:
	_car_keys(event)
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _drag_idx < 0:
			_drag_idx = t.index
			_drag_y0 = t.position.y
			_drag_s0 = scroller.scroll_vertical
			_dragging = false
		elif not t.pressed and t.index == _drag_idx:
			_drag_idx = -1
			_dragging = false
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index != _drag_idx:
			return
		var dy := d.position.y - _drag_y0
		if not _dragging and absf(dy) > 16.0 and scroller.get_v_scroll_bar().max_value > scroller.size.y + 1.0:
			# Pull the pointer off whatever button the drag started on.
			var away := InputEventMouseMotion.new()
			away.position = Vector2(-9999, -9999)
			away.global_position = away.position
			away.button_mask = MOUSE_BUTTON_MASK_LEFT
			get_viewport().push_input(away)
			_dragging = true
		if _dragging:
			_drag_target = _drag_s0 - dy
	elif event is InputEventMouseMotion and _dragging:
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _back_cb.is_valid():
		Sfx.play("back", -6.0)
		_back_cb.call()
		get_viewport().set_input_as_handled()

## Grow the page to cover everything placed on it so the scroller can reach it.
func _fit_content() -> void:
	if content == null:
		return
	var bottom := 0.0
	for c in content.get_children():
		if c is Control and not c.is_queued_for_deletion() and c.visible and c.anchor_bottom == 0.0:
			bottom = maxf(bottom, c.position.y + c.size.y * c.scale.y + 32.0)
	var want := Vector2(0.0, bottom)
	if not content.custom_minimum_size.is_equal_approx(want):
		content.custom_minimum_size = want

func _clear() -> void:
	for c in content.get_children():
		c.queue_free()
	if scroller:
		scroller.scroll_vertical = 0
	_back_cb = Callable()

func _header(text: String, sub := "") -> VBoxContainer:
	var v := VBoxContainer.new()
	v.position = Vector2(60, 36)
	v.add_child(UIStyle.label(text, 54, UIStyle.ACCENT, true))
	if sub != "":
		v.add_child(UIStyle.label(sub, 22, UIStyle.DIM))
	content.add_child(v)
	return v

func _anim_in(n: Control) -> void:
	n.modulate.a = 0.0
	if n.anchor_left != 0.0 or n.anchor_top != 0.0:
		# Anchored nodes may not be laid out yet; fade only.
		n.create_tween().tween_property(n, "modulate:a", 1.0, 0.25)
		return
	var off := n.position
	n.position = off + Vector2(-40, 0)
	var tw := create_tween().set_parallel()
	tw.tween_property(n, "modulate:a", 1.0, 0.25)
	tw.tween_property(n, "position", off, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

# --- title ---------------------------------------------------------------------

func _show_title() -> void:
	_clear()
	var center := VBoxContainer.new()
	center.set_anchors_preset(Control.PRESET_CENTER)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.offset_left = -500
	center.offset_right = 500
	center.offset_top = -260
	center.offset_bottom = 160
	content.add_child(center)
	var t1 := UIStyle.label("KENNY'S", 64, UIStyle.TEXT, true, HORIZONTAL_ALIGNMENT_CENTER)
	var t2 := UIStyle.label("RACING GAME", 104, UIStyle.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER)
	var t3 := UIStyle.label("T U R B O", 44, UIStyle.ACCENT2, true, HORIZONTAL_ALIGNMENT_CENTER)
	center.add_child(t1)
	center.add_child(t2)
	center.add_child(t3)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 40)
	center.add_child(spacer)
	var press := UIStyle.button("  PRESS START  ", func(): Game.request_fullscreen(); _show_main(), 34)
	press.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	center.add_child(press)
	var foot := UIStyle.label("Originally by Akash Dubey, Bryan Ly & Ani Tiwary  ·  AI remaster", 16, UIStyle.DIM, false, HORIZONTAL_ALIGNMENT_CENTER)
	foot.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	foot.offset_left = -500
	foot.offset_right = 500
	foot.offset_top = -40
	foot.offset_bottom = -16
	content.add_child(foot)
	press.grab_focus()
	var tw := t2.create_tween().set_loops()
	tw.tween_property(t2, "modulate", Color(1.15, 1.15, 1.15), 0.8)
	tw.tween_property(t2, "modulate", Color(1, 1, 1), 0.8)
	_anim_in(center)

# --- main ------------------------------------------------------------------------

func _show_main() -> void:
	_clear()
	_back_cb = _show_title
	_header("CHOOSE A MODE", "Drift for turbo boosts. Fill nitro with drifts, jumps and slipstreams.")
	var h := HBoxContainer.new()
	h.position = Vector2(60, 170)
	h.add_theme_constant_override("separation", 40)
	content.add_child(h)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(380, 0)
	col.add_theme_constant_override("separation", 10)
	h.add_child(col)
	var desc_panel := UIStyle.panel()
	desc_panel.custom_minimum_size = Vector2(520, 200)
	desc_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(desc_panel)
	var dv := VBoxContainer.new()
	desc_panel.add_child(dv)
	var dt := UIStyle.label("", 34, UIStyle.ACCENT, true)
	var dd := UIStyle.label("", 22, UIStyle.TEXT)
	dd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dd.custom_minimum_size = Vector2(480, 0)
	dv.add_child(dt)
	dv.add_child(dd)
	var order := [Game.Mode.GRAND_PRIX, Game.Mode.QUICK_RACE, Game.Mode.TIME_TRIAL, Game.Mode.ELIMINATION, Game.Mode.ARCADE_RUSH, Game.Mode.PRACTICE, Game.Mode.SPLIT_SCREEN, Game.Mode.HOT_SEAT]
	if Game.is_mobile:
		# One screen, one pair of thumbs: no split-screen on phones.
		order.erase(Game.Mode.SPLIT_SCREEN)
		Game.players = 1
	else:
		var pl := _option_row("PLAYERS", ["1P", "2P SPLIT"], Game.players - 1, func(i): Game.players = i + 1; Game.save())
		col.add_child(pl)
	var first: Button
	for m in order:
		var info: Dictionary = Game.MODE_INFO[m]
		var b := UIStyle.button(info.name, _pick_mode.bind(m))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_entered.connect(func():
			dt.text = info.name
			var extra := ""
			if Game.supports_two_players(m) and not Game.is_mobile:
				extra = "\n\nSupports 2-player split-screen (set PLAYERS above)."
			dd.text = info.desc + extra)
		col.add_child(b)
		if first == null:
			first = b
	var sep := Control.new()
	sep.custom_minimum_size = Vector2(0, 8)
	col.add_child(sep)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	for pair in [["Rules", func(): _show_rules(_show_main)], ["Rivals", _show_rivals], ["Settings", _show_settings], ["Records", _show_records], ["How to Play", _show_help]]:
		var b2 := UIStyle.button(pair[0], pair[1], 18)
		b2.focus_entered.connect(func(): dt.text = pair[0]; dd.text = {"Rules": "Slipstream, catch-up, arcade or sim handling, nitro, drift turbos, car contact.", "Rivals": "Meet the AI drivers: their skill and racing style.", "Settings": "Volume, graphics quality, camera shake, touch controls.", "Records": "Your best laps, race times and rush distances.", "How to Play": "Controls, drifting, nitro and tips."}[pair[0]])
		row.add_child(b2)
	first.grab_focus()
	_anim_in(h)

func _pick_mode(m: int) -> void:
	Game.mode = m
	_pick_player = 0
	if m == Game.Mode.HOT_SEAT:
		_show_hotseat_setup()
		return
	if m == Game.Mode.GRAND_PRIX:
		_show_cups()
	else:
		_show_cars()

# --- car select ----------------------------------------------------------------------

func _ensure_preview() -> SubViewportContainer:
	var svc := SubViewportContainer.new()
	svc.stretch = true
	_preview_vp = SubViewport.new()
	_preview_vp.own_world_3d = true
	_preview_vp.transparent_bg = true
	_preview_vp.msaa_3d = Viewport.MSAA_2X
	svc.add_child(_preview_vp)
	var w := Node3D.new()
	_preview_vp.add_child(w)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.8)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	w.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	w.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 200, 0)
	rim.light_energy = 0.6
	rim.light_color = Color(0.5, 0.8, 1.0)
	w.add_child(rim)
	var floor_m := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 3.2
	cyl.bottom_radius = 3.4
	cyl.height = 0.2
	cyl.radial_segments = 48
	floor_m.mesh = cyl
	floor_m.position = Vector3(0, -0.1, 0)
	floor_m.material_override = TrackMaterials.flat(Color(0.12, 0.13, 0.18), 0.0, 0.3)
	w.add_child(floor_m)
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 3.2
	tor.outer_radius = 3.35
	ring.mesh = tor
	ring.material_override = TrackMaterials.flat(UIStyle.ACCENT, 2.0)
	w.add_child(ring)
	_preview_pivot = Node3D.new()
	w.add_child(_preview_pivot)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 2.2, 6.2)
	cam.rotation_degrees = Vector3(-14, 0, 0)
	cam.fov = 40
	w.add_child(cam)
	cam.current = true
	return svc

func _process(delta: float) -> void:
	_fit_content()
	if _dragging:
		scroller.scroll_vertical = int(_drag_target)
	if _preview_pivot and is_instance_valid(_preview_pivot):
		_preview_pivot.rotation.y += delta * 0.6

func _show_cars() -> void:
	_clear()
	_back_cb = _show_main if _pick_player == 0 else func(): _pick_player = 0; _show_cars()
	var who := "" if not Game.is_split() else ("PLAYER %d · " % (_pick_player + 1))
	var hv := _header(who + "CHOOSE YOUR CAR", "‹ › to browse   ·   Buy cars and upgrades with credits earned from racing")
	var credits_l := UIStyle.label("", 28, UIStyle.ACCENT, true)
	hv.add_child(credits_l)
	_car_index = CarDB.index_of(Game.car_ids[_pick_player])
	_paint_index = 0
	var h := HBoxContainer.new()
	h.position = Vector2(60, 160)
	h.add_theme_constant_override("separation", 30)
	content.add_child(h)
	var svc := _ensure_preview()
	svc.custom_minimum_size = Vector2(620, 440)
	h.add_child(svc)
	var info := UIStyle.panel()
	info.custom_minimum_size = Vector2(460, 440)
	h.add_child(info)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	info.add_child(v)
	var class_l := UIStyle.label("", 20, UIStyle.ACCENT2, true)
	v.add_child(class_l)
	var name_l := UIStyle.label("", 40, UIStyle.ACCENT, true)
	var blurb := UIStyle.label("", 20, UIStyle.TEXT)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size = Vector2(420, 50)
	v.add_child(name_l)
	v.add_child(blurb)
	var spec_l := UIStyle.label("", 16, UIStyle.ACCENT2, true)
	v.add_child(spec_l)
	var bars := {}
	for s in ["speed", "accel", "handling", "drift", "weight"]:
		var row := HBoxContainer.new()
		var lab := UIStyle.label(s.to_upper(), 18, UIStyle.DIM, true)
		lab.custom_minimum_size = Vector2(120, 0)
		row.add_child(lab)
		var bar := ProgressBar.new()
		bar.max_value = 10
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(280, 18)
		var fill := StyleBoxFlat.new()
		fill.bg_color = UIStyle.ACCENT if s != "weight" else UIStyle.ACCENT2
		fill.set_corner_radius_all(4)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(1, 1, 1, 0.1)
		bg.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("fill", fill)
		bar.add_theme_stylebox_override("background", bg)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(bar)
		v.add_child(row)
		bars[s] = bar
	var lock_l := UIStyle.label("", 20, UIStyle.HOT, true)
	v.add_child(lock_l)
	var paint_row := HBoxContainer.new()
	paint_row.add_theme_constant_override("separation", 6)
	v.add_child(paint_row)
	var paint_b := UIStyle.button("Paint ›", func(): _paint_index = (_paint_index + 1) % (CarDB.PAINTS.size() + 1); _refresh_car(), 16)
	paint_row.add_child(paint_b)
	var swatches := HBoxContainer.new()
	swatches.add_theme_constant_override("separation", 6)
	paint_row.add_child(swatches)
	var upg_box := VBoxContainer.new()
	upg_box.add_theme_constant_override("separation", 2)
	v.add_child(upg_box)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 10)
	v.add_child(nav)
	var prev := UIStyle.button("‹", func(): _cycle_car(-1))
	var go := UIStyle.button("SELECT", _confirm_car)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var next := UIStyle.button("›", func(): _cycle_car(1))
	nav.add_child(prev)
	nav.add_child(go)
	nav.add_child(next)
	content.set_meta("car_ui", {"name": name_l, "blurb": blurb, "bars": bars, "lock": lock_l, "go": go, "swatches": swatches, "class": class_l, "credits": credits_l, "upg": upg_box, "spec": spec_l})
	_refresh_car()
	go.grab_focus()
	_anim_in(h)

func _car_keys(event: InputEvent) -> void:
	if not content.has_meta("car_ui") or not is_instance_valid(content.get_meta("car_ui").go):
		return
	if event.is_action_pressed("ui_left"):
		_cycle_car(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		_cycle_car(1)
		get_viewport().set_input_as_handled()


func _cycle_car(d: int) -> void:
	_car_index = (_car_index + d + CarDB.CARS.size()) % CarDB.CARS.size()
	_paint_index = 0
	Sfx.play("move", -10.0)
	_refresh_car()

func _paint() -> Color:
	var cd: Dictionary = CarDB.CARS[_car_index]
	return cd.color if _paint_index == 0 else CarDB.PAINTS[_paint_index - 1]

func _refresh_car() -> void:
	var ui: Dictionary = content.get_meta("car_ui")
	var cd: Dictionary = CarDB.CARS[_car_index]
	ui.name.text = cd.name.to_upper()
	ui.blurb.text = cd.blurb
	var ph := CarDB.physics(cd, Game.car_upgrades(cd.id))
	var band := "TOP-END POWER" if ph.band > 2.4 else ("LOW-END TORQUE" if ph.band < 1.7 else "FLAT TORQUE")
	ui.spec.text = "%d KM/H  ·  0-100 %.1fs  ·  %.2fG GRIP  ·  %s" % [int(ph.top * 3.6), CarDB.zero_to_100(cd, Game.car_upgrades(cd.id)), ph.lat_g / 9.8, band]
	for s in ui.bars:
		var bar: ProgressBar = ui.bars[s]
		var tw := create_tween()
		tw.tween_property(bar, "value", float(cd[s]), 0.2)
	var unlocked := Game.is_car_unlocked(cd)
	var cls: Dictionary = CarDB.CLASSES[cd.get("class", "B")]
	ui["class"].text = "CLASS " + cls.name.to_upper()
	ui["class"].add_theme_color_override("font_color", cls.color)
	ui.credits.text = "%d CR" % Game.credits
	ui.lock.text = "" if unlocked else "LOCKED · " + Game.unlock_hint(cd)
	var can_buy: bool = not unlocked and Game.credits >= cd.get("price", 0)
	ui.go.disabled = not unlocked and not can_buy
	ui.go.text = "SELECT" if unlocked else ("BUY  %d CR" % cd.price if can_buy else "LOCKED")
	# Upgrades
	var ub: VBoxContainer = ui.upg
	for ch in ub.get_children():
		ch.queue_free()
	if unlocked:
		for u in CarDB.UPGRADES:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var lvl := Game.upgrade_level(cd.id, u.id)
			var nl := UIStyle.label(u.name.to_upper(), 16, UIStyle.DIM, true)
			nl.custom_minimum_size = Vector2(80, 0)
			row.add_child(nl)
			row.add_child(UIStyle.pips(lvl, 3))
			var cost: int = CarDB.UPGRADE_COST[lvl] if lvl < 3 else 0
			var b := UIStyle.button("MAX" if lvl >= 3 else "+ %d CR" % cost, func():
				if Game.buy_upgrade(cd.id, u.id):
					Sfx.play("record", -8.0)
					_refresh_car(), 15)
			b.disabled = lvl >= 3 or Game.credits < cost
			b.tooltip_text = u.desc
			row.add_child(b)
			ub.add_child(row)
	for c in ui.swatches.get_children():
		c.queue_free()
	for k in CarDB.PAINTS.size() + 1:
		var sw := ColorRect.new()
		sw.custom_minimum_size = Vector2(28, 28) if k == _paint_index else Vector2(20, 20)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sw.color = cd.color if k == 0 else CarDB.PAINTS[k - 1]
		ui.swatches.add_child(sw)
	# Preview model
	if _preview_car:
		_preview_car.queue_free()
	var car: Car = Car.new()
	car.setup(cd, _paint(), "preview", -1)
	car.freeze = true
	car.set_physics_process(false)
	car.collision_layer = 0
	car.collision_mask = 0
	car.set_process(false)
	for list in [car.smoke, car.sparks, car.flames]:
		for e in list:
			e.queue_free()
		list.clear()
	if not unlocked:
		var stack: Array = [car.body_pivot]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is MeshInstance3D:
				(n as MeshInstance3D).material_override = TrackMaterials.flat(Color(0.05, 0.05, 0.07))
			for ch in n.get_children():
				stack.append(ch)
	car.scale = Vector3.ONE * 1.25
	_preview_pivot.add_child(car)
	_preview_car = car

func _confirm_car() -> void:
	var cd: Dictionary = CarDB.CARS[_car_index]
	if not Game.is_car_unlocked(cd):
		if Game.buy_car(cd):
			Sfx.play("record", -6.0)
			_refresh_car()
		return
	Game.car_ids[_pick_player] = cd.id
	Game.paints[_pick_player] = _paint()
	Game.save()
	content.remove_meta("car_ui")
	_preview_pivot = null
	_preview_car = null
	if Game.is_split() and _pick_player == 0:
		_pick_player = 1
		_show_cars()
		return
	if Game.mode == Game.Mode.GRAND_PRIX:
		_start_cup()
	else:
		_show_tracks()

# --- track select -------------------------------------------------------------------------

func _show_tracks() -> void:
	_clear()
	_back_cb = func(): _pick_player = 0; _show_cars()
	_header("CHOOSE A TRACK", Game.MODE_INFO[Game.mode].name)
	_track_list = TrackDefs.all()
	var h := HBoxContainer.new()
	h.position = Vector2(60, 160)
	h.add_theme_constant_override("separation", 30)
	content.add_child(h)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(380, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	h.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 12)
	h.add_child(right)
	var card := UIStyle.panel()
	card.custom_minimum_size = Vector2(640, 330)
	right.add_child(card)
	var cv := HBoxContainer.new()
	cv.add_theme_constant_override("separation", 16)
	card.add_child(cv)
	var mm := TrackPreview.new()
	mm.custom_minimum_size = Vector2(280, 280)
	cv.add_child(mm)
	var tv := VBoxContainer.new()
	tv.custom_minimum_size = Vector2(300, 0)
	cv.add_child(tv)
	var tname := UIStyle.label("", 34, UIStyle.ACCENT, true)
	tname.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tname.custom_minimum_size = Vector2(300, 0)
	var tdesc := UIStyle.label("", 18, UIStyle.TEXT)
	tdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tdesc.custom_minimum_size = Vector2(300, 0)
	var trec := UIStyle.label("", 18, UIStyle.ACCENT2)
	tv.add_child(tname)
	tv.add_child(tdesc)
	tv.add_child(trec)
	# Options
	var opts := UIStyle.panel()
	right.add_child(opts)
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 8)
	opts.add_child(ov)
	var has_ai := Game.mode in [Game.Mode.QUICK_RACE, Game.Mode.ELIMINATION, Game.Mode.SPLIT_SCREEN]
	var has_laps := Game.mode in [Game.Mode.QUICK_RACE, Game.Mode.TIME_TRIAL, Game.Mode.SPLIT_SCREEN, Game.Mode.HOT_SEAT]
	var start_btn := UIStyle.button("START RACE ›", func(): _launch())
	if has_ai:
		ov.add_child(_option_row("AI", Game.DIFFICULTIES, Game.difficulty, func(i): Game.difficulty = i))
	if has_laps:
		ov.add_child(_option_row("LAPS", ["1", "2", "3", "4", "5"], Game.laps - 1, func(i): Game.laps = i + 1))
	if Game.mode == Game.Mode.SPLIT_SCREEN:
		ov.add_child(_option_row("RIVALS", ["0", "2", "4", "6"], [0, 2, 4, 6].find(Game.opponents) if Game.opponents in [0, 2, 4, 6] else 2, func(i): Game.opponents = [0, 2, 4, 6][i]))
	ov.add_child(_rules_summary_row())
	ov.add_child(start_btn)
	var first: Button
	for i in _track_list.size():
		var t: Dictionary = _track_list[i]
		var b := UIStyle.button(t.name, _select_track.bind(i, start_btn), 20)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_entered.connect(func():
			_track_index = i
			mm.set_track(t)
			tname.text = t.name
			tdesc.text = t.desc
			trec.text = _record_text(t.id))
		list.add_child(b)
		if t.id == Game.track_id:
			first = b
	if first == null:
		first = list.get_child(0)
	first.grab_focus()
	_anim_in(h)

func _record_text(id: String) -> String:
	var r := Game.record_for(id)
	var s := "Best lap  %s\nBest race  %s" % [Game.fmt_time(r.get("lap", INF)), Game.fmt_time(r.get("race", INF))]
	if r.has("rush"):
		s += "\nRush  %.2f km" % (r.rush / 1000.0)
	return s

func _select_track(i: int, start_btn: Button) -> void:
	_track_index = i
	Game.track_id = _track_list[i].id
	start_btn.grab_focus()

func _option_row(label_text: String, options: Array, current: int, cb: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var l := UIStyle.label(label_text, 18, UIStyle.DIM, true)
	l.custom_minimum_size = Vector2(90, 0)
	row.add_child(l)
	var buttons: Array[Button] = []
	for i in options.size():
		var b := Button.new()
		b.text = options[i]
		b.toggle_mode = true
		b.button_pressed = i == current
		b.add_theme_font_size_override("font_size", 18)
		b.custom_minimum_size = Vector2(70, 0)
		buttons.append(b)
		row.add_child(b)
	for i in buttons.size():
		buttons[i].pressed.connect(func():
			for k in buttons.size():
				buttons[k].button_pressed = k == i
			Sfx.play("click", -8.0)
			cb.call(i))
		buttons[i].mouse_entered.connect(func(): buttons[i].grab_focus())
	return row

func _launch() -> void:
	Game.track_id = _track_list[_track_index].id
	Game.save()
	Game.start_race()

func _rules_summary_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var parts := []
	for r in Game.RULE_INFO:
		if r.id in ["handling", "slipstream", "catchup"]:
			parts.append("%s %s" % [r.name, r.opts[Game.rules[r.id]]])
	var l := UIStyle.label(" · ".join(parts), 14, UIStyle.DIM, true)
	l.custom_minimum_size = Vector2(440, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(l)
	row.add_child(UIStyle.button("RULES ›", func(): _show_rules(_show_tracks), 16))
	return row

func _show_rules(back: Callable) -> void:
	_clear()
	_back_cb = back
	_header("RACE RULES", "Mix and match for the kind of racing you want. Saved between sessions.")
	var panel := UIStyle.panel()
	panel.position = Vector2(60, 160)
	content.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var desc := UIStyle.label("", 18, UIStyle.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(900, 50)
	var first: Button
	for r in Game.RULE_INFO:
		var row := _option_row(r.name, r.opts, int(Game.rules[r.id]), func(i): Game.rules[r.id] = i; Game.save(); desc.text = r.desc)
		row.get_child(0).custom_minimum_size = Vector2(170, 0)
		v.add_child(row)
		for k in range(1, row.get_child_count()):
			(row.get_child(k) as Button).focus_entered.connect(func(): desc.text = r.desc)
		if first == null:
			first = row.get_child(1)
	var presets := HBoxContainer.new()
	presets.add_theme_constant_override("separation", 10)
	presets.add_child(UIStyle.label("PRESETS", 18, UIStyle.DIM, true))
	for pr in [["Arcade Party", {"handling": 0, "slipstream": 1, "catchup": 2, "nitro": 1, "drift_boost": 1, "collisions": 1}],
			["Balanced", {"handling": 1, "slipstream": 1, "catchup": 2, "nitro": 1, "drift_boost": 1, "collisions": 1}],
			["Pure Sim", {"handling": 2, "slipstream": 1, "catchup": 0, "nitro": 0, "drift_boost": 0, "collisions": 1}],
			["Time Attack", {"handling": 1, "slipstream": 0, "catchup": 0, "nitro": 1, "drift_boost": 1, "collisions": 0}]]:
		presets.add_child(UIStyle.button(pr[0], func():
			Game.rules = pr[1].duplicate()
			Game.save()
			_show_rules(back), 16))
	v.add_child(presets)
	v.add_child(desc)
	v.add_child(UIStyle.button("DONE", back))
	first.grab_focus()
	_anim_in(panel)

func _show_hotseat_setup() -> void:
	_clear()
	_back_cb = _show_main
	_header("PASS THE PAD", "Everyone drives the same car. Each player gets one run; the fastest lap wins. Beat the leader's ghost!")
	var panel := UIStyle.panel()
	panel.position = Vector2(60, 170)
	content.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	var row := _option_row("PLAYERS", ["2", "3", "4"], clampi(int(Game.hotseat.n) - 2, 0, 2), func(i): Game.hotseat.n = i + 2)
	v.add_child(row)
	var go := UIStyle.button("CHOOSE CAR ›", func():
		Game.hotseat.turn = 0
		Game.hotseat.best = []
		for i in Game.hotseat.n:
			Game.hotseat.best.append(INF)
		Game.hotseat.ghost = PackedFloat32Array()
		Game.laps = maxi(Game.laps, 2)
		_show_cars())
	v.add_child(go)
	go.grab_focus()
	_anim_in(panel)

# --- cups ------------------------------------------------------------------------------------

func _show_cups() -> void:
	_clear()
	_back_cb = _show_main
	_header("GRAND PRIX", "Four races. Points for every finish: 15-12-10-8-6-4-2-1. Win gold to unlock cars.")
	var h := HBoxContainer.new()
	h.position = Vector2(60, 170)
	h.add_theme_constant_override("separation", 20)
	content.add_child(h)
	var first: Button
	for i in TrackDefs.CUPS.size():
		var cup: Dictionary = TrackDefs.CUPS[i]
		var p := UIStyle.panel()
		p.custom_minimum_size = Vector2(270, 380)
		h.add_child(p)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		p.add_child(v)
		v.add_child(UIStyle.label(cup.name.to_upper(), 30, cup.color, true))
		var best: int = Game.cups.get(cup.id, 99)
		var trophy: String = ["", "GOLD TROPHY", "SILVER TROPHY", "BRONZE TROPHY"][best] if best <= 3 else "No trophy yet"
		v.add_child(UIStyle.label(trophy, 18, UIStyle.ACCENT2))
		for tid in cup.tracks:
			v.add_child(UIStyle.label("· " + TrackDefs.get_track(tid).name, 18, UIStyle.TEXT))
		var reward := ""
		for cd in CarDB.CARS:
			if cd.get("unlock", "") == cup.id:
				reward = "Gold unlocks: " + cd.name
		if reward != "":
			var rl := UIStyle.label(reward, 16, UIStyle.DIM)
			rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rl.custom_minimum_size = Vector2(230, 0)
			v.add_child(rl)
		var sp := Control.new()
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(sp)
		var unlocked := Game.is_cup_unlocked(i)
		var b := UIStyle.button("RACE" if unlocked else "LOCKED", _choose_cup.bind(i), 22)
		b.disabled = not unlocked
		if not unlocked:
			v.add_child(UIStyle.label("Podium the previous cup", 15, UIStyle.HOT))
		v.add_child(b)
		if first == null and unlocked:
			first = b
	var diff := _option_row("AI", Game.DIFFICULTIES, Game.difficulty, func(i): Game.difficulty = i)
	diff.position = Vector2(60, 580)
	content.add_child(diff)
	first.grab_focus()
	_anim_in(h)

func _choose_cup(i: int) -> void:
	_cup_index = i
	Game.cup_id = TrackDefs.CUPS[i].id
	_show_cars()

func _start_cup() -> void:
	var cup: Dictionary = TrackDefs.CUPS[_cup_index]
	Game.cup_id = cup.id
	Game.cup_race = 0
	Game.cup_points = {}
	Game.cup_drivers = []
	Game.laps = 3
	Game.track_id = cup.tracks[0]
	Game.save()
	Game.start_race()

# --- settings / records / help ---------------------------------------------------------------

func _show_settings() -> void:
	_clear()
	_back_cb = func(): Game.save(); _show_main()
	_header("SETTINGS")
	var p := UIStyle.panel()
	p.position = Vector2(60, 150)
	p.custom_minimum_size = Vector2(700, 0)
	content.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	for s in [["Master volume", "master_volume"], ["Music", "music_volume"], ["Sound effects", "sfx_volume"]]:
		var row := HBoxContainer.new()
		var l := UIStyle.label(s[0], 22)
		l.custom_minimum_size = Vector2(220, 0)
		row.add_child(l)
		var sl := HSlider.new()
		sl.min_value = 0
		sl.max_value = 1
		sl.step = 0.05
		sl.value = Game.get(s[1])
		sl.custom_minimum_size = Vector2(400, 30)
		sl.value_changed.connect(func(val): Game.set(s[1], val); Game.apply_settings())
		row.add_child(sl)
		v.add_child(row)
	v.add_child(_option_row("GRAPHICS", ["Low", "Medium", "High"], Game.quality, func(i): Game.quality = i; Game.apply_settings()))
	v.add_child(_option_row("SHAKE", ["Off", "On"], 1 if Game.camera_shake else 0, func(i): Game.camera_shake = i == 1))
	v.add_child(_option_row("TOUCH", ["Off", "On"], 1 if Game.show_touch else 0, func(i):
		Game.show_touch = i == 1
		Game.touch_pref = i
		_show_settings()))
	if Game.show_touch:
		v.add_child(_option_row("STEERING", Game.TOUCH_SCHEMES, Game.touch_scheme, func(i):
			Game.touch_scheme = i
			if i == Game.TouchScheme.TILT:
				Game.want_tilt()
			Game.save()))
		v.add_child(_option_row("AUTO GAS", ["Off", "On"], 1 if Game.auto_gas else 0, func(i): Game.auto_gas = i == 1; Game.save()))
		var trow := HBoxContainer.new()
		var tl := UIStyle.label("Tilt sensitivity", 22)
		tl.custom_minimum_size = Vector2(220, 0)
		trow.add_child(tl)
		var ts := HSlider.new()
		ts.min_value = 0.5
		ts.max_value = 2.0
		ts.step = 0.1
		ts.value = Game.tilt_sens
		ts.custom_minimum_size = Vector2(400, 30)
		ts.value_changed.connect(func(val): Game.tilt_sens = val; Game.want_tilt())
		trow.add_child(ts)
		v.add_child(trow)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	var unlock := UIStyle.button("Unlock everything", func(): Game.unlocked_all = true; Game.credits += 50000; Game.save(); _show_settings(), 18)
	var reset := UIStyle.button("Erase save data", func():
		Game.records = {}
		Game.cups = {}
		Game.unlocked_all = false
		Game.credits = 0
		Game.upgrades = {}
		Game.owned = ["sedan", "taxi", "van", "delivery", "truck", "suv"]
		Game.save()
		_show_settings(), 18)
	row2.add_child(unlock)
	row2.add_child(reset)
	v.add_child(row2)
	var back := UIStyle.button("Back", func(): Game.save(); _show_main())
	v.add_child(back)
	back.grab_focus()
	_anim_in(p)

func _show_records() -> void:
	_clear()
	_back_cb = _show_main
	_header("RECORDS", "Races: %d   Wins: %d   Turbo drifts: %d   Airtime: %.0fs" % [Game.stats.get("races", 0), Game.stats.get("wins", 0), Game.stats.get("drifts", 0), Game.stats.get("airtime", 0.0)])
	var p := UIStyle.panel()
	p.position = Vector2(60, 160)
	content.add_child(p)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(900, 440)
	p.add_child(scroll)
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 40)
	scroll.add_child(g)
	for hdr in ["TRACK", "BEST LAP", "BEST RACE", "RUSH"]:
		g.add_child(UIStyle.label(hdr, 18, UIStyle.DIM, true))
	for t in TrackDefs.all():
		var r := Game.record_for(t.id)
		g.add_child(UIStyle.label(t.name, 20))
		g.add_child(UIStyle.label(Game.fmt_time(r.get("lap", INF)), 20, UIStyle.ACCENT2))
		g.add_child(UIStyle.label(Game.fmt_time(r.get("race", INF)), 20, UIStyle.ACCENT2))
		g.add_child(UIStyle.label("%.2f km" % (r.rush / 1000.0) if r.has("rush") else "-", 20, UIStyle.ACCENT2))
	var back := UIStyle.button("Back", _show_main)
	back.position = Vector2(60, 620)
	content.add_child(back)
	back.grab_focus()

func _show_rivals() -> void:
	_clear()
	_back_cb = _show_main
	_header("RIVALS", "Higher difficulties bring the top-rated drivers to the grid.")
	var p := UIStyle.panel()
	p.position = Vector2(60, 150)
	content.add_child(p)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 30)
	g.add_theme_constant_override("v_separation", 2)
	p.add_child(g)
	for d in CarDB.DRIVERS:
		var stars := int(round(d.rating * 5.0))
		g.add_child(UIStyle.label(d.name, 20, d.paint.lightened(0.2), true))
		g.add_child(UIStyle.pips(stars, 5))
		g.add_child(UIStyle.label(String(d.style).capitalize() + " · " + CarDB.STYLES[d.style], 17, UIStyle.TEXT))
	var back := UIStyle.button("Back", _show_main)
	back.position = Vector2(60, 640)
	content.add_child(back)
	back.grab_focus()

func _show_help() -> void:
	_clear()
	_back_cb = _show_main
	_header("HOW TO PLAY")
	var p := UIStyle.panel()
	p.position = Vector2(60, 150)
	content.add_child(p)
	if Game.show_touch:
		p.add_child(UIStyle.label("""STEER         Settings › Steering: Tilt (turn the phone like a wheel),
                  Joystick (touch anywhere bottom-left), or ‹ › Buttons.
GAS            Automatic. Hold BRAKE to slow down (Auto gas Off adds a GAS pedal).
DRIFT         Hold DRIFT while turning to charge sparks:
                  blue › orange › purple. Let go for a turbo boost!
NITRO         Hold NITRO. Earn it by drifting, catching air and slipstreaming.
TOP BAR       II pause  ·  CAM camera  ·  BACK look back  ·  R respawn
TIP             Turn your phone sideways. On Android the game goes full screen.""", 21))
		var back_t := UIStyle.button("Back", _show_main)
		back_t.position = Vector2(60, 560)
		content.add_child(back_t)
		back_t.grab_focus()
		return
	var l := UIStyle.label("""DRIVE        W A S D  or  Arrow keys  ·  Gamepad: RT / LT / Left stick
DRIFT         Hold SPACE while turning. Keep holding to charge sparks:
                  blue › orange › purple. Let go for a turbo boost!
NITRO         Hold SHIFT to burn nitro. Earn it by drifting, catching air,
                  and slipstreaming behind other cars.
BOOST PADS   Drive over the glowing chevrons for a free burst.
JUMPS          Hit ramps flat out. Big air gives a landing boost.
ROCKET START   Press gas just as the last red light comes on.
RESPAWN       R   ·   CAMERA  C   ·   LOOK BACK  Q   ·   PAUSE  Esc

2 PLAYER     P1: WASD, Space drift, Shift nitro, R respawn
                  P2: Arrows, / drift, . nitro, , respawn  (or two gamepads)""", 21)
	p.add_child(l)
	var back := UIStyle.button("Back", _show_main)
	back.position = Vector2(60, 620)
	content.add_child(back)
	back.grab_focus()
