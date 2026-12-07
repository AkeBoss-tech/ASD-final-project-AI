class_name SettingsRows
## Settings rows shared by the main menu's Settings page and the in-race pause menu.


static func option_row(label_text: String, options: Array, current: int, cb: Callable) -> HBoxContainer:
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


static func slider_row(label_text: String, lo: float, hi: float, step: float, value: float, cb: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := UIStyle.label(label_text, 22)
	l.custom_minimum_size = Vector2(220, 0)
	row.add_child(l)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.value = value
	sl.custom_minimum_size = Vector2(400, 30)
	sl.value_changed.connect(cb)
	row.add_child(sl)
	return row


## Volume, graphics, shake and touch-control rows. `rebuild` is called when a
## change adds or removes rows (turning touch controls on or off); `changed` is
## called after any touch-control change so a live race can refresh its pads.
static func add_all(v: VBoxContainer, rebuild: Callable, changed: Callable = Callable()) -> void:
	for s in [["Master volume", "master_volume"], ["Music", "music_volume"], ["Sound effects", "sfx_volume"]]:
		var key: String = s[1]
		v.add_child(slider_row(s[0], 0.0, 1.0, 0.05, Game.get(key), func(val): Game.set(key, val); Game.apply_settings()))
	v.add_child(option_row("GRAPHICS", ["Low", "Medium", "High"], Game.quality, func(i): Game.quality = i; Game.apply_settings()))
	v.add_child(option_row("SHAKE", ["Off", "On"], 1 if Game.camera_shake else 0, func(i): Game.camera_shake = i == 1))
	var notify := func():
		Game.save()
		if changed.is_valid():
			changed.call()
	v.add_child(option_row("TOUCH", ["Off", "On"], 1 if Game.show_touch else 0, func(i):
		Game.show_touch = i == 1
		Game.touch_pref = i
		notify.call()
		rebuild.call()))
	if not Game.show_touch:
		return
	v.add_child(option_row("STEERING", Game.TOUCH_SCHEMES, Game.touch_scheme, func(i):
		Game.touch_scheme = i
		if i == Game.TouchScheme.TILT:
			Game.want_tilt()
		notify.call()))
	v.add_child(option_row("AUTO GAS", ["Off", "On"], 1 if Game.auto_gas else 0, func(i):
		Game.auto_gas = i == 1
		notify.call()))
	v.add_child(slider_row("Tilt sensitivity", 0.5, 2.0, 0.1, Game.tilt_sens, func(val): Game.tilt_sens = val; Game.want_tilt()))
