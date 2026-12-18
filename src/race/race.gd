extends Node3D
## Race director: builds the track, spawns cars, runs the countdown, tracks
## laps/positions, enforces mode rules, and shows pause/results screens.

const GHOST_HZ := 20.0
const CAR_SCRIPT := preload("res://src/vehicle/car.gd")

var mode: int
var track: TrackData
var builder: TrackBuilder
var cars: Array[Car] = []
var humans: Array[Car] = []
var cams: Array[ChaseCamera] = []
var huds: Array[HUD] = []
var rng := RandomNumberGenerator.new()
var state := "intro"
var state_t := 0.0
var race_time := 0.0
var total_laps := 3
var finish_order: Array[Car] = []
var elim_order: Array[Car] = []
var ui: CanvasLayer
var overlay: Control
var pause_panel: Control
var results_panel: Control
var _results_due := -1.0
var _accel_press_t := {}
var _reset_cool := {}
var _pad_cool := {}
# Elimination
var elim_timer := 0.0
const ELIM_PERIOD := 20.0
# Checkpoint rush
var rush_left := 0.0
var rush_next := 0.0
var rush_cp_len := 0.0
var rush_over := false
# Time trial ghost
var ghost_node: Node3D
var ghost_play: PackedFloat32Array = PackedFloat32Array()
var ghost_rec: PackedFloat32Array = PackedFloat32Array()
var ghost_t := 0.0
var _ghost_acc := 0.0
var _best_lap_ghost := INF
# Attract
var _attract_target := 0
var _attract_t := 5.0

func _ready() -> void:
	mode = Game.mode
	rng.randomize()
	var def := TrackDefs.get_track(Game.track_id)
	track = TrackData.new(def)
	var env_sun := TrackBuilder.make_environment(track.theme, Game.quality, track.def)
	var we := WorldEnvironment.new()
	we.environment = env_sun[0]
	add_child(we)
	add_child(env_sun[1])
	builder = TrackBuilder.new()
	builder.build(track, self, Game.quality)
	add_child(SkidMarks.new())
	total_laps = Game.laps
	if mode in [Game.Mode.ELIMINATION, Game.Mode.PRACTICE, Game.Mode.ARCADE_RUSH, Game.Mode.ATTRACT]:
		total_laps = 999
	ui = CanvasLayer.new()
	ui.layer = 5
	add_child(ui)
	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.theme = UIStyle.theme()
	ui.add_child(overlay)
	_spawn_cars()
	_update_places()
	_setup_views()
	_setup_mode()
	if mode == Game.Mode.ATTRACT:
		state = "racing"
		for c in cars:
			c.controls_enabled = true
			c.start_engine()
			c.engine_player.volume_db -= 12.0
	else:
		state = "intro"
		state_t = 2.6
		for cam in cams:
			cam.cine = ChaseCamera.Cine.GRID
		for hud in huds:
			hud.hide()
		_banner()
		Sfx.play_music(Game.track_id)
		Sfx.set_music_duck(0.0)
	builder.set_start_lights(0, false)
	if not Game.autotest.is_empty():
		_setup_autotest()

# --- setup -----------------------------------------------------------------------

func _spawn_cars() -> void:
	var n_h := Game.human_count()
	var n_ai := 0
	match mode:
		Game.Mode.QUICK_RACE, Game.Mode.GRAND_PRIX, Game.Mode.ELIMINATION:
			n_ai = 7 if n_h == 1 else 6
		Game.Mode.SPLIT_SCREEN:
			n_ai = Game.opponents
		Game.Mode.ATTRACT:
			n_ai = 8
		_:
			n_ai = 0
	var total := n_h + n_ai
	var drivers := _ai_roster(n_ai)
	# Grid order: humans start mid-pack (or by GP standings).
	var slots: Array = []
	for k in total:
		slots.append(k)
	var human_slots := []
	if n_h == 1:
		human_slots = [mini(4, total - 1)]
	elif n_h == 2:
		human_slots = [maxi(total - 2, 0), total - 1] if total > 2 else [0, 1]
	if mode == Game.Mode.GRAND_PRIX and Game.cup_race > 0 and n_h == 1:
		human_slots = [total - 1 - _gp_rank_of("YOU")]
		human_slots[0] = clampi(human_slots[0], 0, total - 1)
	var ai_i := 0
	for slot in total:
		var c: Car = CAR_SCRIPT.new()
		var hidx := human_slots.find(slot)
		if hidx >= 0:
			var cd := CarDB.get_car(Game.car_ids[hidx])
			var hname := "YOU" if n_h == 1 else "P%d" % (hidx + 1)
			if mode == Game.Mode.HOT_SEAT:
				hname = "P%d" % (Game.hotseat.turn + 1)
			c.setup(cd, Game.paints[hidx], hname, hidx, Game.car_upgrades(cd.id))
			c.controller = PlayerController.new(hidx)
			humans.append(c)
			if humans.size() < hidx + 1:
				pass
		else:
			var d: Dictionary = drivers[ai_i]
			ai_i += 1
			c.setup(CarDB.get_car(d.car), d.paint, d.name, -1)
			c.profile = d
			var diff := Game.difficulty if mode != Game.Mode.ATTRACT else 2
			c.controller = AIController.new(track, self, diff, rng, d)
		add_child(c)
		var row := slot / 2
		var col := slot % 2
		var d0 := -9.0 - row * 8.0 - col * 4.0
		var lat := (-1.0 if col == 0 else 1.0) * minf(3.4, track.half_w[0] - 2.0)
		if mode == Game.Mode.ATTRACT:
			d0 = -slot * 30.0
		c.respawn(track.xform_at(d0, lat, 0.35))
		c.ghost_time = 0.0
		c.car_contact = Game.rule("collisions") == 1
		c.collision_layer = 2
		c.collision_mask = 3 if c.car_contact else 1
		c.idx = track.idx_of_dist(d0)
		c.dist = fposmod(d0, track.length)
		c.race_dist = d0
		c.last_good_dist = c.dist
		c.drift_boost.connect(_on_drift_boost.bind(c))
		c.landed.connect(_on_landed.bind(c))
		c.crashed.connect(_on_crashed.bind(c))
		c.boost_started.connect(_on_boost.bind(c))
		cars.append(c)
	# Humans sorted by player index
	humans.sort_custom(func(a, b): return a.player_index < b.player_index)
	if track.theme.get("night", false):
		for h in humans:
			h.add_headlight()

func _ai_roster(n: int) -> Array:
	if mode == Game.Mode.GRAND_PRIX:
		if Game.cup_race == 0 or Game.cup_drivers.size() != n:
			Game.cup_drivers = _make_roster(n)
			Game.cup_points = {}
		return Game.cup_drivers
	return _make_roster(n)

func _event_class() -> String:
	if Game.mode == Game.Mode.ATTRACT:
		return "B"
	return CarDB.get_car(Game.car_ids[0]).get("class", "B")

func _make_roster(n: int) -> Array:
	# Pick drivers whose ratings suit the difficulty, then give them cars
	# from the event's class so the grid looks like a real series.
	var pool: Array = CarDB.DRIVERS.duplicate()
	pool.sort_custom(func(a, b): return a.rating > b.rating)
	var start: int = [8, 5, 2, 0][Game.difficulty]
	var window: Array = pool.slice(start, mini(start + maxi(n + 2, 9), pool.size()))
	if window.size() < n:
		window = pool.slice(0, n)
	window.shuffle()
	var ec := _event_class()
	var class_cars: Array = []
	for cd in CarDB.CARS:
		if cd.get("class", "B") == ec:
			class_cars.append(cd)
	var out := []
	for k in mini(n, window.size()):
		var d: Dictionary = window[k].duplicate()
		var car: Dictionary = class_cars[rng.randi() % class_cars.size()]
		d["car"] = car.id
		out.append(d)
	return out

func _gp_rank_of(name: String) -> int:
	var arr := []
	for k in Game.cup_points:
		arr.append([k, Game.cup_points[k]])
	arr.sort_custom(func(a, b): return a[1] > b[1])
	for i in arr.size():
		if arr[i][0] == name:
			return i
	return 0

func _setup_views() -> void:
	if mode == Game.Mode.ATTRACT:
		var cam := ChaseCamera.new()
		cam.track = track
		cam.cars = cars
		add_child(cam)
		cam.target = cars[0]
		cam.view = ChaseCamera.View.FAR
		cam.current = true
		cam.snap()
		cams.append(cam)
		return
	if humans.size() == 1:
		var cam := ChaseCamera.new()
		cam.track = track
		cam.cars = cars
		add_child(cam)
		cam.target = humans[0]
		cam.prefix = "p1_"
		cam.current = true
		cam.snap()
		cams.append(cam)
		var hud := HUD.new()
		overlay.add_child(hud)
		hud.setup(humans[0], self, false)
		hud.init_minimap(track, cars)
		huds.append(hud)
		if Game.show_touch:
			var tc := TouchControls.new()
			overlay.add_child(tc)
	else:
		var vb := VBoxContainer.new()
		vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vb.add_theme_constant_override("separation", 4)
		var holder := Control.new()
		holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Split-screen panes live under a CanvasLayer below the overlay.
		var layer := CanvasLayer.new()
		layer.layer = 1
		add_child(layer)
		layer.add_child(holder)
		holder.add_child(vb)
		for k in humans.size():
			var pane := Control.new()
			pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
			pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
			vb.add_child(pane)
			var svc := SubViewportContainer.new()
			svc.stretch = true
			svc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pane.add_child(svc)
			var sv := SubViewport.new()
			sv.audio_listener_enable_3d = k == 0
			sv.msaa_3d = Viewport.MSAA_DISABLED
			sv.scaling_3d_scale = 1.0 if Game.quality >= 1 else 0.75  # sub-viewports already render at UI resolution
			svc.add_child(sv)
			var cam := ChaseCamera.new()
			cam.track = track
			cam.prefix = "p%d_" % (k + 1)
			sv.add_child(cam)
			cam.target = humans[k]
			cam.current = true
			cam.snap()
			cams.append(cam)
			var hud := HUD.new()
			hud.theme = UIStyle.theme()
			pane.add_child(hud)
			hud.setup(humans[k], self, true)
			hud.init_minimap(track, cars)
			huds.append(hud)

func _setup_mode() -> void:
	match mode:
		Game.Mode.HOT_SEAT:
			var hs: Dictionary = Game.hotseat
			if hs.ghost.size() >= 14:
				ghost_play = hs.ghost
				_best_lap_ghost = _hotseat_best()
				_make_ghost(hs.ghost_car)
		Game.Mode.TIME_TRIAL:
			var g := Game.load_ghost(Game.track_id)
			if not g.is_empty():
				ghost_play = g.frames
				_best_lap_ghost = Game.record_for(Game.track_id).get("lap", INF)
				_make_ghost(g.get("car", "sedan"))
		Game.Mode.ELIMINATION:
			elim_timer = ELIM_PERIOD + 10.0
		Game.Mode.ARCADE_RUSH:
			rush_cp_len = track.length / 4.0
			rush_left = rush_cp_len / 30.0 + 8.0
			rush_next = rush_cp_len

func _make_ghost(car_id: String) -> void:
	var g: Car = CAR_SCRIPT.new()
	g.setup(CarDB.get_car(car_id), Color(0.6, 0.9, 1.0), "GHOST", -1)
	g.freeze = true
	g.collision_layer = 0
	g.collision_mask = 0
	g.set_physics_process(false)
	g.set_process(false)
	add_child(g)
	for p in [g.smoke, g.sparks, g.flames]:
		for e in p:
			e.queue_free()
	var stack: Array = [g.body_pivot]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is GeometryInstance3D:
			(n as GeometryInstance3D).transparency = 0.6
			(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for ch in n.get_children():
			stack.append(ch)
	ghost_node = g
	ghost_node.visible = false

func _banner() -> void:
	var box := VBoxContainer.new()
	var card := UIStyle.panel()
	card.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	card.offset_left = -365
	card.offset_right = 365
	card.offset_top = -195
	card.offset_bottom = -28
	overlay.add_child(card)
	card.add_child(box)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var t := UIStyle.label(track.def.name.to_upper(), 39, UIStyle.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(t)
	var sub := "%s  ·  %s" % [Game.MODE_INFO[mode].name, ("%d LAPS" % total_laps) if total_laps < 99 else "OPEN TRACK"]
	if mode == Game.Mode.GRAND_PRIX:
		var cup := _cup()
		sub = "%s  ·  RACE %d / 4  ·  %d LAPS" % [cup.name, Game.cup_race + 1, total_laps]
	box.add_child(UIStyle.label(sub, 21, UIStyle.TEXT, true, HORIZONTAL_ALIGNMENT_CENTER))
	var rivals := []
	for c in cars:
		if c.profile.has("rating"):
			rivals.append(c)
	rivals.sort_custom(func(a, b): return a.profile.rating > b.profile.rating)
	var rt := ""
	if not rivals.is_empty():
		rt = "%s AI  ·  CLASS %s  ·  RIVALS: " % [Game.DIFFICULTIES[Game.difficulty].to_upper(), _event_class()]
		var parts := []
		for r in rivals.slice(0, 2):
			parts.append("%s (%s)" % [r.driver_name, String(r.profile.style).capitalize()])
		rt += ", ".join(parts)
	box.add_child(UIStyle.label(rt, 16, UIStyle.DIM, true, HORIZONTAL_ALIGNMENT_CENTER))
	var tw := create_tween()
	card.modulate.a = 0.0
	tw.tween_property(card, "modulate:a", 1.0, 0.4)
	tw.tween_interval(1.8)
	tw.tween_property(card, "modulate:a", 0.0, 0.4)
	tw.tween_callback(card.queue_free)

func _cup() -> Dictionary:
	for c in TrackDefs.CUPS:
		if c.id == Game.cup_id:
			return c
	return TrackDefs.CUPS[0]

# --- main loop ----------------------------------------------------------------------

func _process(delta: float) -> void:
	if Input.is_action_just_pressed("pause") and mode != Game.Mode.ATTRACT and results_panel == null:
		_toggle_pause()
	if get_tree().paused:
		return
	match state:
		"intro":
			state_t -= delta
			if state_t <= 0.0:
				state = "countdown"
				state_t = 3.0
				for cam in cams:
					cam.cine = ChaseCamera.Cine.NONE
					cam.snap()
				for c in cars:
					c.start_engine()
				for hud in huds:
					hud.show()
				_count_tick(3)
		"countdown":
			var before := ceili(state_t)
			state_t -= delta
			var after := ceili(state_t)
			for h in humans:
				var pre := "p%d_" % (h.player_index + 1)
				if Input.is_action_just_pressed(pre + "accel"):
					_accel_press_t[h] = state_t
				if not Input.is_action_pressed(pre + "accel"):
					_accel_press_t.erase(h)
			if after != before and after > 0:
				_count_tick(after)
			if state_t <= 0.0:
				_go()
		"racing", "finished":
			race_time += delta
	if _results_due > 0.0:
		_results_due -= delta
		if _results_due <= 0.0:
			_show_results()
	if mode == Game.Mode.ATTRACT:
		_attract_cam(delta)

func _count_tick(n: int) -> void:
	builder.set_start_lights({3: 2, 2: 4, 1: 5}.get(n, 0), false)
	for h in huds:
		h.big(str(n), Color(1, 0.35, 0.3), 0.9)
	Sfx.play("beep", -4.0)

func _go() -> void:
	state = "racing"
	builder.set_start_lights(0, true)
	for h in huds:
		h.big("GO!", Color(0.3, 1.0, 0.4), 1.0)
	Sfx.play("go", -2.0)
	for c in cars:
		c.controls_enabled = true
		c.lap_start = 0.0
		if c.player_index >= 0:
			if _accel_press_t.has(c) and _accel_press_t[c] < 0.55:
				c.boost_time = 0.6
				c.boost_started.emit()
				_hud_for(c).message("ROCKET START!", UIStyle.ACCENT2)
		elif rng.randf() < [0.1, 0.3, 0.5, 0.7][Game.difficulty]:
			c.boost_time = 0.5

func _physics_process(delta: float) -> void:
	if state == "intro":
		return
	for c in cars:
		if c.eliminated:
			continue
		_track_car(c, delta)
	_update_places()
	_drafting(delta)
	_catchup()
	_autotest_tick(delta)
	match mode:
		Game.Mode.ELIMINATION:
			_elimination(delta)
		Game.Mode.ARCADE_RUSH:
			_rush(delta)
		Game.Mode.TIME_TRIAL, Game.Mode.HOT_SEAT:
			_ghost(delta)

func _track_car(c: Car, delta: float) -> void:
	var p := c.global_position
	var prev := c.dist
	c.idx = track.closest(p, c.idx, 25)
	c.dist = track.dist_of(p, c.idx)
	c.lateral = track.lateral(p, c.idx)
	var hw := track.half_w[c.idx]
	var free_roam := track.def.has("mesh")
	c.offroad = absf(c.lateral) > hw + (TrackData.CURB * 0.7 if not free_roam else 9.0) and c.grounded > 0
	c.surface_grip = track.grip
	if state == "countdown":
		return
	_soft_wall(c, hw)
	var dd := track.delta_dist(c.dist, prev)
	if absf(dd) < 30.0:
		c.race_dist += dd
	c.max_dist = maxf(c.max_dist, c.race_dist)
	# Lap completion
	if not c.finished and c.race_dist >= (c.lap + 1) * track.length:
		_complete_lap(c)
	# Good position memory
	var in_gap := track.is_gap_dist(c.dist)
	if c.grounded >= 3 and not c.offroad and absf(c.lateral) < hw and not in_gap:
		c.last_good_dist = c.dist
	# Gap jumps: make sure every car arriving at a kicker can clear it.
	if c.grounded > 0 and c.controls_enabled:
		for g in track.gaps:
			var ahead := track.delta_dist(g.d0, c.dist)
			if ahead > 0.0 and ahead < 16.0:
				var need := 31.0
				var fw := track.fwd[c.idx]
				var along := c.linear_velocity.dot(fw)
				if along < need:
					c.linear_velocity += fw * (need - along) * minf(1.0, delta * 5.0)
				# Line the car up with the ramp.
				var latv := c.linear_velocity.dot(track.right[c.idx])
				c.linear_velocity -= track.right[c.idx] * latv * minf(1.0, delta * 4.0)
				if absf(c.lateral) > track.half_w[c.idx] - 1.0:
					c.global_position -= track.right[c.idx] * signf(c.lateral) * minf(absf(c.lateral) - track.half_w[c.idx] + 1.0, delta * 6.0)
	# Boost pads
	var pc: float = _pad_cool.get(c, 0.0)
	if pc > 0.0:
		_pad_cool[c] = pc - delta
	elif c.grounded > 0:
		for b in track.boosts:
			if absf(track.delta_dist(c.dist, b.d)) < b.hl and absf(c.lateral - b.lat) < b.hw + 0.3:
				c.boost_pad()
				_pad_cool[c] = 0.6
				if c.player_index >= 0:
					Sfx.play("pad", -6.0)
				break
	# Wrong way
	var along := c.linear_velocity.dot(track.fwd[c.idx])
	if along < -3.0 and c.controls_enabled:
		c.wrong_way += delta
	else:
		c.wrong_way = 0.0
	if c.player_index >= 0 and c.wrong_way > 1.2 and not c.finished:
		_hud_for(c).message("WRONG WAY!", UIStyle.HOT, 0.3)
	# Respawn checks
	var need := false
	if p.y < track.pos[c.idx].y - 4.0:
		c.fall_time += delta
		if c.fall_time > 0.35:
			need = true
	elif absf(c.lateral) > hw + TrackData.CURB + TrackData.RUNOFF + (4.0 if not free_roam else 30.0) and c.grounded > 0:
		c.fall_time += delta
		if c.fall_time > 0.8:
			need = true
	else:
		c.fall_time = 0.0
	if c.global_transform.basis.y.y < 0.25 and absf(c.speed) < 4.0:
		c.stuck_time += delta
	elif c.controls_enabled and c.player_index < 0 and absf(c.speed) < 1.5:
		c.stuck_time += delta * 0.8
	elif c.player_index < 0 and c.wrong_way > 2.5:
		c.stuck_time += delta
	else:
		c.stuck_time = 0.0
	if c.stuck_time > 2.5:
		need = true
	if c.player_index >= 0 and c.controls_enabled and not c.finished:
		if absf(c.speed) < 2.0:
			c.set_meta("slow", c.get_meta("slow", 0.0) + delta)
			if c.get_meta("slow") > 2.0:
				_hud_for(c).sub("Stuck? Press R to respawn", UIStyle.DIM, 0.3)
			if c.get_meta("slow") > 6.0:
				need = true
		else:
			c.set_meta("slow", 0.0)
	if c.player_index >= 0 and c.controls_enabled:
		var pre := "p%d_" % (c.player_index + 1)
		var cool: float = _reset_cool.get(c, 0.0)
		if cool > 0.0:
			_reset_cool[c] = cool - delta
		elif Input.is_action_just_pressed(pre + "reset"):
			need = true
	if need:
		_respawn(c)

## Solid, predictable barriers: cancel outward and upward motion at the edge
## so wall hits scrape instead of launching the car.
func _soft_wall(c: Car, hw: float) -> void:
	if track.in_gap[c.idx] or track.def.has("mesh"):
		return
	var limit := hw + TrackData.CURB + TrackData.RUNOFF - 1.0
	var over := absf(c.lateral) - limit
	if over < 0.0:
		return
	var p := c.global_position
	if p.y > track.pos[c.idx].y + 3.0:
		return
	var side := signf(c.lateral)
	var r := track.right[c.idx]
	var v := c.linear_velocity
	var out := v.dot(r) * side
	if out > 0.0:
		v -= r * side * out * 1.15
	v *= 0.995
	if v.y > 1.0:
		v.y = 1.0
	c.linear_velocity = v
	if over > 0.4:
		c.global_position = p - r * side * (over - 0.4)
	var n := c.global_transform.basis.y
	c.angular_velocity = n * c.angular_velocity.dot(n)

func _respawn(c: Car) -> void:
	_at_resp[c] = _at_resp.get(c, 0) + 1
	if not Game.autotest.is_empty():
		print("  respawn ", c.driver_name, " at d=", int(c.dist), " lat=", snappedf(c.lateral, 0.1), " y=", snappedf(c.global_position.y, 0.1), " roady=", snappedf(track.pos[c.idx].y, 0.1), " spd=", int(c.speed))
	var d := c.last_good_dist - 6.0
	# Never drop a car right in front of a gap: give them the jump.
	for g in track.gaps:
		var ahead := track.delta_dist(g.d0, d)
		if ahead > -2.0 and ahead < 45.0:
			d = g.d1 + 12.0
	var gain := track.delta_dist(d, c.dist)
	c.race_dist += gain
	c.respawn(track.xform_at(d, clampf(c.lateral, -2.0, 2.0) * 0.0, 0.45))
	c.idx = track.idx_of_dist(d)
	c.dist = fposmod(d, track.length)
	c.last_good_dist = c.dist
	c.fall_time = 0.0
	c.stuck_time = 0.0
	c.wrong_way = 0.0
	_reset_cool[c] = 2.0
	c.set_meta("slow", 0.0)
	# Give a little shove so respawned cars aren't sitting ducks.
	c.linear_velocity = -c.global_transform.basis.z * 12.0
	if c.player_index >= 0:
		_hud_for(c).sub("RESPAWN", UIStyle.DIM, 0.8)

func _complete_lap(c: Car) -> void:
	var lt := race_time - c.lap_start
	c.lap += 1
	c.lap_times.append(lt)
	c.lap_start = race_time
	var new_best := lt < c.best_lap
	c.best_lap = minf(c.best_lap, lt)
	var is_h := c.player_index >= 0
	if is_h and mode != Game.Mode.ARCADE_RUSH:
		var rec := Game.submit_lap(Game.track_id, lt)
		if mode == Game.Mode.HOT_SEAT:
			var delta_s := ""
			if _best_lap_ghost < INF:
				var dlt := lt - _best_lap_ghost
				delta_s = "  (%s%.2f)" % ["+" if dlt >= 0 else "-", absf(dlt)]
			_hud_for(c).sub("LAP " + Game.fmt_time(lt) + delta_s, UIStyle.ACCENT2 if lt < _best_lap_ghost else UIStyle.TEXT, 2.2)
			var hs: Dictionary = Game.hotseat
			hs.best[hs.turn] = minf(hs.best[hs.turn], lt)
			if lt < _best_lap_ghost:
				hs.ghost = ghost_rec.duplicate()
				hs.ghost_car = c.def.id
				_best_lap_ghost = lt
				ghost_play = ghost_rec.duplicate()
				if ghost_node == null:
					_make_ghost(c.def.id)
			ghost_rec = PackedFloat32Array()
			ghost_t = 0.0
		if mode == Game.Mode.TIME_TRIAL:
			var delta_s := ""
			if _best_lap_ghost < INF:
				var dlt := lt - _best_lap_ghost
				delta_s = "  (%s%.2f)" % ["+" if dlt >= 0 else "-", absf(dlt)]
			_hud_for(c).sub("LAP " + Game.fmt_time(lt) + delta_s, UIStyle.ACCENT2 if rec else UIStyle.TEXT, 2.2)
			if rec:
				Game.save_ghost(Game.track_id, ghost_rec, c.def.id)
				_best_lap_ghost = lt
				ghost_play = ghost_rec.duplicate()
				if ghost_node == null:
					_make_ghost(c.def.id)
			ghost_rec = PackedFloat32Array()
			ghost_t = 0.0
		if rec:
			_hud_for(c).message("NEW LAP RECORD!", UIStyle.ACCENT, 2.0)
			Sfx.play("record", -4.0)
		elif new_best and c.lap > 1:
			_hud_for(c).sub("BEST LAP " + Game.fmt_time(lt), UIStyle.ACCENT2)
		Game.save()
	if c.lap >= total_laps:
		_finish(c)
		return
	if is_h:
		if c.lap == total_laps - 1:
			_hud_for(c).big("FINAL LAP", UIStyle.HOT, 1.4)
			Sfx.play("final", -4.0)
		elif total_laps < 99:
			_hud_for(c).big("LAP %d" % (c.lap + 1), UIStyle.TEXT, 1.0)
			Sfx.play("lap", -6.0)
		else:
			Sfx.play("lap", -6.0)

func _finish(c: Car) -> void:
	c.finished = true
	c.finish_time = race_time
	finish_order.append(c)
	if c.player_index >= 0:
		var place := finish_order.size()
		var h := _hud_for(c)
		h.big("FINISH!", UIStyle.ACCENT, 2.5)
		h.message(Game.ordinal(place) + " PLACE", UIStyle.ACCENT if place <= 3 else UIStyle.TEXT, 3.0)
		Sfx.play("finish" if place <= 3 else "lose", -2.0)
		if Game.submit_race(Game.track_id, c.finish_time):
			h.sub("NEW RACE RECORD " + Game.fmt_time(c.finish_time), UIStyle.ACCENT2, 3.0)
		var cr := Game.award_place(place) if mode != Game.Mode.PRACTICE else 0
		if cr > 0:
			h.sub("+%d CREDITS" % cr, UIStyle.ACCENT, 3.0)
		Game.stats.races = Game.stats.get("races", 0) + 1
		if place == 1:
			Game.stats.wins = Game.stats.get("wins", 0) + 1
		Game.save()
		# Autopilot takes over for the cool-down lap.
		var ai := AIController.new(track, self, 1, rng)
		ai.skill = 0.8
		c.controller = ai
		_cam_for(c).cine = ChaseCamera.Cine.ORBIT
		_check_all_done()

func _check_all_done() -> void:
	for h in humans:
		if not h.finished and not h.eliminated:
			return
	state = "finished"
	if _results_due < 0.0:
		_results_due = 3.5

func _update_places() -> void:
	var order := standings()
	for i in order.size():
		order[i].place = i + 1

func standings() -> Array:
	var active: Array = []
	for c in cars:
		if not c.finished and not c.eliminated:
			active.append(c)
	active.sort_custom(func(a, b): return a.race_dist > b.race_dist)
	var out: Array = []
	out.append_array(finish_order)
	out.append_array(active)
	var el := elim_order.duplicate()
	el.reverse()
	out.append_array(el)
	return out

func active_count() -> int:
	var n := 0
	for c in cars:
		if not c.eliminated:
			n += 1
	return n

func shows_positions() -> bool:
	return cars.size() > 1

func lap_text(c: Car) -> String:
	if mode == Game.Mode.ARCADE_RUSH:
		return "%.2f KM" % (maxf(c.race_dist, 0.0) / 1000.0)
	if total_laps >= 99:
		return "LAP %d" % (c.lap + 1)
	return "LAP %d/%d" % [mini(c.lap + 1, total_laps), total_laps]

func mode_text(c: Car) -> String:
	match mode:
		Game.Mode.ELIMINATION:
			if state == "racing" and not c.eliminated:
				return "KNOCKOUT IN %d" % ceili(elim_timer)
		Game.Mode.ARCADE_RUSH:
			return "TIME %.1f" % maxf(rush_left, 0.0)
		Game.Mode.GRAND_PRIX:
			return "%d PTS" % Game.cup_points.get(c.driver_name, 0)
	return ""

func rubber_band(c: Car) -> float:
	if humans.is_empty() or state != "racing" or Game.rule("catchup") == 0:
		return 1.0
	var lead_h: Car = null
	for h in humans:
		if lead_h == null or h.race_dist > lead_h.race_dist:
			lead_h = h
	if lead_h.finished:
		return 1.0
	var progress := lead_h.race_dist / (track.length * maxf(total_laps, 1.0))
	var fade := 1.0
	if total_laps < 99:
		fade = clampf((0.92 - progress) / 0.12, 0.0, 1.0)
	var gap := c.race_dist - lead_h.race_dist
	var m := 1.0
	# Keep the pack together: gentle, continuous pull toward the player.
	if gap > 10.0:
		m = 1.0 - clampf((gap - 10.0) / 120.0, 0.0, 1.0) * [0.07, 0.05, 0.04, 0.03][Game.difficulty]
	elif gap < -10.0:
		m = 1.0 + clampf((-gap - 10.0) / 120.0, 0.0, 1.0) * [0.03, 0.04, 0.05, 0.06][Game.difficulty]
	return lerpf(1.0, m, fade)

## Equalises AI cars to the human's car so the field races as a pack.
func pace_norm(c: Car) -> float:
	if humans.is_empty():
		return 1.0
	# AI is matched to the class baseline; player upgrades are a real edge,
	# partly answered by the AI on Hard/Insane.
	var base := CarDB.class_baseline_top(_event_class())
	var h := humans[0]
	var upg_edge: float = 1.0 + 0.025 * h.upg.get("engine", 0)
	var answer: float = [0.0, 0.25, 0.5, 0.75][Game.difficulty]
	# Only partly normalised, so each AI car's character still shows.
	var norm := lerpf(1.0, base / c.top_speed, 0.6)
	return clampf(norm * (1.0 + (upg_edge - 1.0) * answer), 0.8, 1.25)

## "Everyone" catch-up: any car well behind the leader gets a small top-speed
## lift (max +5%), fading out on the final stretch.
func _catchup() -> void:
	var on := Game.rule("catchup") == 2 and state == "racing" and cars.size() > 1 and mode not in [Game.Mode.TIME_TRIAL, Game.Mode.HOT_SEAT, Game.Mode.ARCADE_RUSH]
	var lead := -INF
	for c in cars:
		if not c.eliminated and not c.finished:
			lead = maxf(lead, c.race_dist)
	var fade := 1.0
	if total_laps < 99:
		fade = clampf((0.94 - lead / (track.length * total_laps)) / 0.1, 0.0, 1.0)
	for c in cars:
		var m := 1.0
		if on and not c.finished:
			var gap := lead - c.race_dist
			m = 1.0 + clampf((gap - 30.0) / 150.0, 0.0, 1.0) * 0.05 * fade
		c.catchup = m

func _drafting(delta: float) -> void:
	if Game.rule("slipstream") == 0:
		return
	for c in cars:
		if c.eliminated:
			continue
		var target := 0.0
		if c.speed > 22.0 and c.grounded > 0:
			for o in cars:
				if o == c or o.eliminated:
					continue
				var dd := track.delta_dist(o.dist, c.dist)
				if dd > 4.0 and dd < 18.0 and absf(o.lateral - c.lateral) < 1.8:
					target = 1.0
					break
		var was := c.drafting
		c.drafting = move_toward(c.drafting, target, delta * (0.7 if target > 0 else 2.0))
		if c.player_index >= 0 and was < 0.7 and c.drafting >= 0.7:
			_hud_for(c).sub("SLIPSTREAM", UIStyle.ACCENT2, 1.0)

# --- modes ----------------------------------------------------------------------------

func _elimination(delta: float) -> void:
	if state != "racing":
		return
	elim_timer -= delta
	if elim_timer <= 3.0 and ceili(elim_timer + delta) != ceili(elim_timer) and elim_timer > 0.0:
		Sfx.play("tick", -6.0)
	if elim_timer > 0.0:
		return
	elim_timer = ELIM_PERIOD
	var order := standings()
	var last: Car = null
	for i in range(order.size() - 1, -1, -1):
		if not order[i].eliminated:
			last = order[i]
			break
	if last == null:
		return
	_eliminate(last)
	var alive := []
	for c in cars:
		if not c.eliminated:
			alive.append(c)
	if alive.size() <= 1:
		for c in alive:
			c.finished = true
			c.finish_time = race_time
			finish_order.append(c)
			if c.player_index >= 0:
				_hud_for(c).big("WINNER!", UIStyle.ACCENT, 3.0)
				Sfx.play("finish")
				Game.award_place(1)
				Game.save()
		state = "finished"
		_results_due = 3.0

func _eliminate(c: Car) -> void:
	c.eliminated = true
	elim_order.append(c)
	_explode(c.global_position)
	c.visible = false
	c.freeze = true
	c.collision_layer = 0
	c.collision_mask = 0
	if c.engine_player: c.engine_player.stop()
	if c.skid_player: c.skid_player.stop()
	Sfx.play("boom", -2.0)
	for h in huds:
		h.message("%s ELIMINATED" % c.driver_name.to_upper(), UIStyle.HOT, 2.0)
	if c.player_index >= 0:
		_hud_for(c).big("KNOCKED OUT", UIStyle.HOT, 3.0)
		Game.award_place(active_count() + 1)
		Game.save()
		_check_all_done()

func _explode(at: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 40
	p.lifetime = 1.0
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 16.0
	p.gravity = Vector3(0, -9.8, 0)
	var q := QuadMesh.new()
	q.size = Vector2(0.6, 0.6)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(1, 0.6, 0.15)
	m.albedo_texture = Car.soft_puff()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = m
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(1, 0.9, 0.3))
	g.set_color(1, Color(0.6, 0.1, 0.0))
	p.color_ramp = g
	add_child(p)
	p.global_position = at + Vector3.UP
	p.emitting = true
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)

func _rush(delta: float) -> void:
	if state != "racing" or rush_over or humans.is_empty():
		return
	var h := humans[0]
	for o in humans:
		if o.race_dist > h.race_dist:
			h = o
	rush_left -= delta
	if h.race_dist >= rush_next:
		rush_next += rush_cp_len
		var bonus := rush_cp_len / 31.0 * lerpf(1.0, 0.8, clampf(h.race_dist / 15000.0, 0, 1))
		rush_left += bonus
		_hud_for(h).message("CHECKPOINT  +%.1f" % bonus, UIStyle.ACCENT2, 1.5)
		Sfx.play("lap", -6.0)
	if rush_left <= 5.0 and ceili(rush_left + delta) != ceili(rush_left):
		Sfx.play("tick", -4.0)
	if rush_left <= 0.0:
		rush_over = true
		for o in humans:
			o.controls_enabled = false
			o.finished = true
			o.finish_time = race_time
			finish_order.append(o)
			_hud_for(o).big("TIME UP!", UIStyle.HOT, 3.0)
		Game.award(int(h.race_dist / 1000.0 * 250.0))
		var rec := Game.submit_rush(Game.track_id, h.race_dist)
		if rec:
			_hud_for(h).message("NEW RECORD  %.2f KM" % (h.race_dist / 1000.0), UIStyle.ACCENT, 3.0)
			Sfx.play("record")
		else:
			Sfx.play("lose")
		Game.save()
		state = "finished"
		_results_due = 3.0
		_cam_for(h).cine = ChaseCamera.Cine.ORBIT

func _ghost(delta: float) -> void:
	if humans.is_empty() or state != "racing":
		return
	var h := humans[0]
	_ghost_acc += delta
	ghost_t += delta
	if _ghost_acc >= 1.0 / GHOST_HZ:
		_ghost_acc -= 1.0 / GHOST_HZ
		var xf := h.global_transform
		var q := xf.basis.get_rotation_quaternion()
		ghost_rec.append_array([xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w])
	if ghost_node and ghost_play.size() >= 14:
		var f := ghost_t * GHOST_HZ
		var i := int(f)
		var n := ghost_play.size() / 7
		if i + 1 < n:
			var a := i * 7
			var b := (i + 1) * 7
			var t := f - i
			var pa := Vector3(ghost_play[a], ghost_play[a + 1], ghost_play[a + 2])
			var pb := Vector3(ghost_play[b], ghost_play[b + 1], ghost_play[b + 2])
			var qa := Quaternion(ghost_play[a + 3], ghost_play[a + 4], ghost_play[a + 5], ghost_play[a + 6])
			var qb := Quaternion(ghost_play[b + 3], ghost_play[b + 4], ghost_play[b + 5], ghost_play[b + 6])
			ghost_node.global_transform = Transform3D(Basis(qa.slerp(qb, t)), pa.lerp(pb, t))
			ghost_node.visible = true
		else:
			ghost_node.visible = false

# --- events -------------------------------------------------------------------------------

func _hud_for(c: Car) -> HUD:
	var i := humans.find(c)
	if i >= 0 and i < huds.size():
		return huds[i]
	return huds[0] if not huds.is_empty() else HUD.new()

func _cam_for(c: Car) -> ChaseCamera:
	var i := humans.find(c)
	return cams[i] if i >= 0 and i < cams.size() else cams[0]

func _on_drift_boost(tier: int, c: Car) -> void:
	if c.player_index < 0:
		return
	var names := ["", "MINI TURBO", "SUPER TURBO", "ULTRA TURBO"]
	_hud_for(c).sub(names[tier], Car.TIER_COLORS[tier], 1.0)
	Sfx.play("turbo%d" % tier, -4.0)
	_cam_for(c).add_trauma(0.15 + tier * 0.05)
	Game.stats.drifts = Game.stats.get("drifts", 0) + 1

func _on_landed(t: float, c: Car) -> void:
	if c.player_index < 0:
		return
	_cam_for(c).add_trauma(clampf(t * 0.25, 0.1, 0.45))
	Sfx.play("land", linear_to_db(clampf(t * 0.6, 0.2, 1.0)) - 2.0)
	if t > 0.9:
		var words := "NICE AIR!" if t < 1.6 else ("HUGE AIR!" if t < 2.4 else "SKY HIGH!")
		_hud_for(c).sub("%s  %.1fs" % [words, t], UIStyle.ACCENT, 1.4)
	Game.stats.airtime = Game.stats.get("airtime", 0.0) + t

func _on_crashed(impact: float, c: Car) -> void:
	var near := false
	for h in humans:
		if h.global_position.distance_to(c.global_position) < 25.0:
			near = true
	if near:
		Sfx.play("crash", linear_to_db(clampf(impact / 20.0, 0.15, 1.0)) - 4.0, randf_range(0.9, 1.1))
	if c.player_index >= 0:
		_cam_for(c).add_trauma(clampf(impact / 25.0, 0.15, 0.7))

func _on_boost(c: Car) -> void:
	if c.player_index >= 0 and c.nitro_active:
		Sfx.play("boost", -8.0)

# --- attract mode ----------------------------------------------------------------------

func _attract_cam(delta: float) -> void:
	_attract_t -= delta
	if _attract_t <= 0.0:
		_attract_t = 7.0
		_attract_target = (_attract_target + 1 + rng.randi() % 3) % cars.size()
		cams[0].target = cars[_attract_target]
		cams[0].cine = [ChaseCamera.Cine.TV, ChaseCamera.Cine.TV, ChaseCamera.Cine.NONE][rng.randi() % 3]
		cams[0].view = ChaseCamera.View.FAR
		cams[0]._tv_timer = 0.0
		if cams[0].cine == ChaseCamera.Cine.NONE:
			cams[0].snap()

# --- pause & results -----------------------------------------------------------------------

func _toggle_pause() -> void:
	if pause_panel:
		pause_panel.queue_free()
		pause_panel = null
		get_tree().paused = false
		return
	get_tree().paused = true
	pause_panel = _modal("PAUSED")
	var box: VBoxContainer = pause_panel.get_meta("box")
	var resume := UIStyle.button("Resume", _toggle_pause)
	box.add_child(resume)
	box.add_child(UIStyle.button("Restart", func(): Game.start_race()))
	box.add_child(UIStyle.button("Settings", _show_pause_settings))
	box.add_child(UIStyle.button("Quit to Menu", func(): Game.go_to_menu()))
	if not Game.show_touch:
		box.add_child(UIStyle.label(_controls_text(), 16, UIStyle.DIM))
	resume.grab_focus()

## Settings inside the pause menu; Back returns to PAUSED.
func _show_pause_settings() -> void:
	if pause_panel:
		pause_panel.queue_free()
	pause_panel = _modal("SETTINGS")
	var box: VBoxContainer = pause_panel.get_meta("box")
	SettingsRows.add_all(box, _show_pause_settings, _refresh_touch)
	var back := UIStyle.button("Back", func():
		Game.save()
		pause_panel.queue_free()
		pause_panel = null
		get_tree().paused = false
		_toggle_pause())
	box.add_child(back)
	back.grab_focus()

## Apply touch-control changes made from the pause menu to the running race.
func _refresh_touch() -> void:
	if Game.is_split() or huds.is_empty():
		return
	var existing: TouchControls = null
	for c in overlay.get_children():
		if c is TouchControls and not c.is_queued_for_deletion():
			existing = c
	if not Game.show_touch:
		if existing:
			existing.queue_free()
		return
	if existing == null:
		existing = TouchControls.new()
		overlay.add_child(existing)
		# Keep the pause/settings modal above the pads.
		if pause_panel:
			overlay.move_child(pause_panel, -1)
		return
	existing.scheme = Game.touch_scheme
	if existing.scheme == Game.TouchScheme.TILT:
		Game.want_tilt()
	existing._release_all()
	existing._build()
	existing.queue_redraw()

func _controls_text() -> String:
	if Game.is_split():
		return "P1: WASD  drift SPACE  nitro SHIFT  reset R\nP2: ARROWS  drift /  nitro .  reset ,\nGamepads: RT gas, LT brake, RB drift, LB nitro"
	return "Drive: WASD / Arrows    Drift: SPACE (hold while turning)\nNitro: SHIFT    Respawn: R    Camera: C (chase, far, hood, top-down)    Look back: Q\nGamepad: RT gas, LT brake, RB drift, LB nitro"

func _modal(title: String) -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.process_mode = Node.PROCESS_MODE_ALWAYS
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := UIStyle.panel()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.custom_minimum_size = Vector2(520, 0)
	panel.add_child(box)
	box.add_child(UIStyle.label(title, 48, UIStyle.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER))
	root.set_meta("box", box)
	overlay.add_child(root)
	return root

func _estimate_finish(c: Car) -> float:
	var remaining := total_laps * track.length - c.race_dist
	var avg := maxf(c.race_dist, 50.0) / maxf(race_time, 1.0)
	return race_time + remaining / maxf(avg, 15.0)

func _hotseat_best() -> float:
	var b := INF
	for t in Game.hotseat.best:
		b = minf(b, t)
	return b

func _show_hotseat_results() -> void:
	var hs: Dictionary = Game.hotseat
	var last_turn: bool = hs.turn >= hs.n - 1
	results_panel = _modal("FINAL STANDINGS" if last_turn else "PLAYER %d DONE" % (hs.turn + 1))
	var box: VBoxContainer = results_panel.get_meta("box")
	var order := []
	for i in hs.n:
		order.append(i)
	order.sort_custom(func(a, b): return hs.best[a] < hs.best[b])
	for k in order.size():
		var i: int = order[k]
		var played: bool = i <= hs.turn
		var col := UIStyle.ACCENT if k == 0 and played else UIStyle.TEXT
		var t := Game.fmt_time(hs.best[i]) if played else "waiting..."
		box.add_child(UIStyle.label("%s    PLAYER %d    %s" % [Game.ordinal(k + 1) if played else "  -", i + 1, t], 28, col if played else UIStyle.DIM, true, HORIZONTAL_ALIGNMENT_CENTER))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var first: Button
	if last_turn:
		box.add_child(UIStyle.label("PLAYER %d WINS!" % (order[0] + 1), 40, UIStyle.ACCENT2, true, HORIZONTAL_ALIGNMENT_CENTER))
		Sfx.play("record")
		first = UIStyle.button("Play Again", func():
			Game.hotseat.turn = 0
			Game.hotseat.best = []
			for i in hs.n:
				Game.hotseat.best.append(INF)
			Game.hotseat.ghost = PackedFloat32Array()
			Game.start_race())
	else:
		box.add_child(UIStyle.label("Pass the controller!", 22, UIStyle.DIM, false, HORIZONTAL_ALIGNMENT_CENTER))
		first = UIStyle.button("PLAYER %d · GO ›" % (hs.turn + 2), func():
			Game.hotseat.turn += 1
			Game.start_race())
	row.add_child(first)
	row.add_child(UIStyle.button("Menu", func(): Game.go_to_menu()))
	first.grab_focus()
	get_tree().paused = false

func _show_results() -> void:
	if results_panel:
		return
	if mode == Game.Mode.HOT_SEAT:
		Sfx.set_music_duck(0.6)
		_show_hotseat_results()
		return
	Sfx.set_music_duck(0.6)
	var title := "RESULTS"
	if mode == Game.Mode.GRAND_PRIX:
		title = "%s · RACE %d" % [_cup().name.to_upper(), Game.cup_race + 1]
	results_panel = _modal(title)
	var box: VBoxContainer = results_panel.get_meta("box")
	box.custom_minimum_size = Vector2(760, 0)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	var order := standings()
	var award := mode == Game.Mode.GRAND_PRIX
	for h in ["POS", "DRIVER", "CAR", "TIME" if mode != Game.Mode.ARCADE_RUSH else "DISTANCE", "PTS" if award else "BEST LAP"]:
		grid.add_child(UIStyle.label(h, 16, UIStyle.DIM, true))
	for i in order.size():
		var c: Car = order[i]
		var col := UIStyle.ACCENT if c.player_index >= 0 else UIStyle.TEXT
		var t := ""
		if mode == Game.Mode.ARCADE_RUSH:
			t = "%.2f km" % (maxf(c.race_dist, 0.0) / 1000.0)
		elif mode == Game.Mode.ELIMINATION:
			t = "WINNER" if i == 0 else ("OUT" if c.eliminated else "-")
		elif c.finished:
			t = Game.fmt_time(c.finish_time)
		elif total_laps < 99:
			t = Game.fmt_time(_estimate_finish(c)) + "*"
		else:
			t = Game.fmt_time(c.best_lap)
		var last := ""
		if award:
			var pts: int = Game.POINTS[i] if i < Game.POINTS.size() else 0
			Game.cup_points[c.driver_name] = Game.cup_points.get(c.driver_name, 0) + pts
			last = "+%d" % pts
		else:
			last = Game.fmt_time(c.best_lap)
		grid.add_child(UIStyle.label(Game.ordinal(i + 1), 22, col, true))
		var nm := c.driver_name
		if c.profile.has("style"):
			nm += "  · " + String(c.profile.style).capitalize()
		grid.add_child(UIStyle.label(nm, 20, col))
		grid.add_child(UIStyle.label(c.def.name, 20, UIStyle.DIM))
		grid.add_child(UIStyle.label(t, 22, col))
		grid.add_child(UIStyle.label(last, 22, col))
	if Game.last_award > 0 and not humans.is_empty():
		box.add_child(UIStyle.label("+%d CREDITS   ·   BANK %d CR" % [Game.last_award, Game.credits], 24, UIStyle.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER))
		Game.last_award = 0
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var first: Button
	if award:
		if Game.cup_race < 3:
			first = UIStyle.button("Next Race ›", _next_gp_race)
			row.add_child(first)
		else:
			first = UIStyle.button("Cup Standings ›", _cup_final)
			row.add_child(first)
	else:
		first = UIStyle.button("Race Again", func(): Game.start_race())
		row.add_child(first)
	row.add_child(UIStyle.button("Menu", func(): Game.go_to_menu()))
	first.grab_focus()
	get_tree().paused = false

func _next_gp_race() -> void:
	Game.cup_race += 1
	var cup := _cup()
	Game.track_id = cup.tracks[Game.cup_race]
	Game.start_race()

func _cup_final() -> void:
	results_panel.queue_free()
	var arr := []
	for k in Game.cup_points:
		arr.append([k, Game.cup_points[k]])
	arr.sort_custom(func(a, b): return a[1] > b[1])
	var my_place := 99
	var me := ["YOU", "P1", "P2"]
	for i in arr.size():
		if arr[i][0] in me:
			my_place = mini(my_place, i + 1)
	var cup := _cup()
	var trophy := ["", "GOLD TROPHY!", "SILVER TROPHY!", "BRONZE TROPHY!"]
	var title: String = trophy[my_place] if my_place <= 3 else "CUP COMPLETE"
	results_panel = _modal(title)
	var box: VBoxContainer = results_panel.get_meta("box")
	box.add_child(UIStyle.label(cup.name.to_upper() + "  ·  FINAL STANDINGS", 24, UIStyle.TEXT, true, HORIZONTAL_ALIGNMENT_CENTER))
	var newly := []
	var prev: int = Game.cups.get(cup.id, 99)
	if my_place <= 3:
		var bonus: int = [0, 5000, 3000, 1500][my_place]
		Game.award(bonus)
		box.add_child(UIStyle.label("CUP BONUS  +%d CR" % bonus, 26, UIStyle.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER))
	if my_place < prev:
		Game.cups[cup.id] = my_place
	if my_place == 1 and prev > 1:
		for cd in CarDB.CARS:
			if cd.get("unlock", "") == cup.id:
				newly.append(cd.name)
	Game.save()
	for i in mini(arr.size(), 8):
		var col := UIStyle.ACCENT if arr[i][0] in me else UIStyle.TEXT
		box.add_child(UIStyle.label("%s   %s   %d pts" % [Game.ordinal(i + 1), arr[i][0], arr[i][1]], 24, col, false, HORIZONTAL_ALIGNMENT_CENTER))
	for nm in newly:
		box.add_child(UIStyle.label("UNLOCKED: " + nm.to_upper() + "!", 30, UIStyle.ACCENT2, true, HORIZONTAL_ALIGNMENT_CENTER))
	if my_place <= 3:
		Sfx.play("record")
	var b := UIStyle.button("Back to Menu", func(): Game.go_to_menu())
	box.add_child(b)
	b.grab_focus()

# --- automated playtest ----------------------------------------------------------------

var _at_shot := 0.0
var _at_n := 0
var _at_resp := {}

func _setup_autotest() -> void:
	for h in humans:
		h.controller = AIController.new(track, self, 2, rng)
	print("AUTOTEST track=", track.def.id, " len=", int(track.length), " samples=", track.count, " gaps=", track.gaps.size(), " bridges=", Array(track.bridge).count(1))

func _autotest_tick(delta: float) -> void:
	if Game.autotest.is_empty():
		return
	Game.autotest.time += delta
	_at_shot -= delta
	if Game.autotest.shots and _at_shot <= 0.0 and state != "intro":
		_at_shot = 6.0
		var img := get_viewport().get_texture().get_image()
		var dir := OS.get_environment("SHOT_DIR")
		if dir == "":
			dir = OS.get_user_data_dir()
		var path := dir.path_join("%s_%02d.png" % [track.def.id, _at_n])
		img.save_png(path)
		_at_n += 1
	if state == "finished" or Game.autotest.time > 240.0:
		var out := []
		for c in standings():
			out.append("%s(%s) lap=%d fin=%s best=%s resp=%d" % [c.driver_name, c.def.id, c.lap, Game.fmt_time(c.finish_time) if c.finished else "-", Game.fmt_time(c.best_lap), _at_resp.get(c, 0)])
		print("RESULT ", track.def.id, " t=", int(race_time), "\n  ", "\n  ".join(out))
		get_tree().quit()
