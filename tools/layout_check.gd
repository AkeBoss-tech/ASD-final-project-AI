extends SceneTree
## godot --headless --fixed-fps 60 --script tools/layout_check.gd [-- --mobile --touch=stick]
var menu
var errors := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, page: String) -> void:
	if not ok:
		printerr("Failed ", page)
		errors += 1

func _measure(page: String, frames := 24) -> void:
	for frame in frames:
		await process_frame
	var bounds := Rect2()
	for child in menu.content.get_children():
		if child.visible and not child.is_queued_for_deletion():
			bounds = bounds.merge(child.get_rect())
	print(page, " ", bounds.end, " view ", menu.scroller.size)
	_check(bounds.end.x <= menu.scroller.size.x and bounds.end.y <= menu.scroller.size.y, page)
	_check(menu.scroller.scroll_vertical == 0, page + " scroll")

func _check_controls(game: Node) -> void:
	var controls := load("res://src/ui/touch_controls.gd").new() as Control
	controls.size = Vector2(1280, 720)
	var original: bool = game.auto_gas
	for auto in [true, false]:
		game.auto_gas = auto
		for scheme in game.TOUCH_SCHEMES.size():
			controls.scheme = scheme
			controls._build()
			var drift := 0.0
			var other := 0.0
			for pad in controls.pads:
				if pad.id.begins_with("drift"):
					drift = pad.r
				else:
					other = maxf(other, pad.r)
				for i in 16:
					var point: Vector2 = controls._pad_pos(pad) + Vector2.from_angle(i * TAU / 16) * pad.r
					_check(controls._hit(point) == pad.id, "touch boundary " + pad.id)
			_check(drift > other, "drift size")
	game.auto_gas = original
	controls.free()

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var game := root.get_node("Game")
	var sfx := root.get_node("Sfx")
	_check_controls(game)
	menu = load("res://src/ui/main_menu.tscn").instantiate()
	root.add_child(menu)
	await _measure("title")
	menu._show_main()
	await _measure("mode")
	menu._show_cups()
	await _measure("cups")
	menu._show_hotseat_setup()
	await _measure("pass the pad")
	menu._pick_mode(game.Mode.QUICK_RACE)
	await _measure("garage")
	var cars: Array = load("res://src/data/car_db.gd").CARS
	for i in cars.size():
		menu._cycle_car(1)
		await _measure(cars[menu._car_index].name, 4)
		var car = menu._preview_car
		_check(car.wheel_pivots.size() == 4, car.def.id + " rolling wheel count")
		if car.def.has("body"):
			# The painted surface must include both ends of the hull, not just trim.
			var mesh: Mesh = car.model.get_child(0).mesh
			var span := AABB()
			for surface in mesh.get_surface_count():
				if mesh.surface_get_material(surface).resource_name == "paint":
					var arrays := mesh.surface_get_arrays(surface)
					for index in arrays[Mesh.ARRAY_INDEX]:
						span = span.expand(arrays[Mesh.ARRAY_VERTEX][index])
			_check(span.size.z > 2.5, car.def.id + " painted hull")
		_check(menu._preview_car.get_child(0).shape.size.is_finite(), "car bounds")
	menu._show_tracks()
	await _measure("tracks")
	var tracks: Array = []
	for button in menu.content.find_children("*", "Button", true, false):
		if button.button_group:
			tracks.append(button)
		elif button.text == "Preview music":
			button.button_pressed = true
	_check(tracks.size() == menu._track_list.size(), "track count")
	for i in tracks.size():
		tracks[i].grab_focus()
		var track: Dictionary = menu._track_list[i]
		await _measure(track.name, 4)
		_check(menu._track_index == i, track.id)
		_check(sfx.music.stream.resource_path == sfx.music_path(track.id), track.song)
		if track.id != "og_circuit":
			_check(sfx.music.stream is AudioStreamOggVorbis, track.song)
	menu._show_rules(menu._show_main)
	await _measure("rules")
	_check(sfx.music.stream.resource_path == sfx.music_path("menu"), "menu music")
	if not game.is_mobile:
		game.mode = game.Mode.SPLIT_SCREEN
		menu._show_tracks()
		await _measure("split screen")
	menu._show_rivals()
	await _measure("rivals")
	menu._show_records()
	await _measure("records")
	menu._show_help()
	await _measure("help")
	menu._show_settings()
	await _measure("settings")
	print("Layout failures ", errors)
	quit(errors)
