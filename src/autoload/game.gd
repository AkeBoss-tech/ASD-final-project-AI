extends Node
## Global state: input map, current session, settings, save data.

enum Mode { QUICK_RACE, GRAND_PRIX, TIME_TRIAL, ELIMINATION, SPLIT_SCREEN, PRACTICE, ARCADE_RUSH, ATTRACT, HOT_SEAT }

const MODE_INFO := {
	Mode.QUICK_RACE: {"name": "Quick Race", "desc": "Pick a car and a track. Beat 7 rivals over 3 laps."},
	Mode.GRAND_PRIX: {"name": "Grand Prix", "desc": "Four races, one cup. Score points, win gold, unlock cars."},
	Mode.TIME_TRIAL: {"name": "Time Trial", "desc": "Just you, the clock, and your own ghost. Set records."},
	Mode.ELIMINATION: {"name": "Elimination", "desc": "Every 20 seconds the car in last place is knocked out."},
	Mode.SPLIT_SCREEN: {"name": "2P Versus", "desc": "Head-to-head split-screen duel on one keyboard or two gamepads. Add AI rivals if you like."},
	Mode.HOT_SEAT: {"name": "Pass the Pad", "desc": "Party mode for 2-4 players. Take turns setting the fastest lap against each other's ghost."},
	Mode.PRACTICE: {"name": "Free Practice", "desc": "Unlimited laps, no pressure. Learn the tracks."},
	Mode.ARCADE_RUSH: {"name": "Checkpoint Rush", "desc": "Beat the clock to each checkpoint. How far can you go?"},
}

const DIFFICULTIES := ["Easy", "Normal", "Hard", "Insane"]
const SAVE_PATH := "user://save.cfg"
const POINTS := [15, 12, 10, 8, 6, 4, 2, 1]

# Session
var mode: int = Mode.QUICK_RACE
var track_id := "kenny_raceway"
var car_ids := ["sedan", "hatch"]
var paints := [Color(0.95, 0.75, 0.15), Color(0.2, 0.7, 1.0)]
var difficulty := 1
var laps := 3
var opponents := 7
var cup_id := "rookie"
var cup_race := 0
var cup_points := {} # driver_name -> points
var cup_drivers: Array = [] # [{name, car, paint}]
var players := 1 # 1 or 2 humans (split-screen) for normal modes
var hotseat := {"n": 2, "turn": 0, "best": [], "ghost": PackedFloat32Array(), "ghost_car": "sedan"}

## Race rules - toggles for different styles of play.
const RULE_INFO := [
	{"id": "handling", "name": "HANDLING", "opts": ["Arcade", "Balanced", "Sim"], "desc": "Arcade: sticky grip, big boosts. Sim: real braking distances, tyres that slide at the limit, no mini-turbos."},
	{"id": "slipstream", "name": "SLIPSTREAM", "opts": ["Off", "On"], "desc": "Tuck in behind a car for extra top speed and nitro."},
	{"id": "catchup", "name": "CATCH-UP", "opts": ["Off", "AI only", "Everyone"], "desc": "AI only keeps rivals near you. Everyone also helps any car far behind the leader."},
	{"id": "nitro", "name": "NITRO", "opts": ["Off", "On"], "desc": "Nitro meter that fills from drifts, air and slipstream."},
	{"id": "drift_boost", "name": "DRIFT TURBO", "opts": ["Off", "On"], "desc": "Mini-turbo boost when you release a long drift."},
	{"id": "collisions", "name": "CAR CONTACT", "opts": ["Ghost", "On"], "desc": "Ghost lets cars pass through each other."},
]
var rules := {"handling": 1, "slipstream": 1, "catchup": 2, "nitro": 1, "drift_boost": 1, "collisions": 1}

# Settings
var master_volume := 0.8
var music_volume := 0.6
var sfx_volume := 0.8
var quality := 1 # 0 low, 1 medium, 2 high
var camera_shake := true
var show_touch := false

# Save data
var records := {}   # track_id -> {lap: float, race: float}
var cups := {}      # cup_id -> best place (1..3) for each difficulty-agnostic
var unlocked_all := false
var credits := 0
var owned: Array = ["sedan", "taxi", "van", "delivery", "truck", "suv"]
var upgrades := {} # car_id -> upgrade levels
var last_award := 0
var stats := {"races": 0, "wins": 0, "drifts": 0, "airtime": 0.0}

var autotest := {}
var perf_log := false
var dbg_off := {}
var _perf_t := 0.0
var _perf_n := 0
var _perf_worst := 0.0

# Touch input (written by TouchControls)
var touch_active := false
var touch_steer := 0.0
var touch_throttle := 0.0
var touch_brake := 0.0
var touch_drift := false
var touch_boost := false

# --- mobile -------------------------------------------------------------------
enum TouchScheme { TILT, STICK, BUTTONS }
const TOUCH_SCHEMES := ["Tilt", "Joystick", "Buttons"]
var is_mobile := false
var touch_scheme := TouchScheme.STICK
var auto_gas := true
var tilt_sens := 1.0
var touch_pref := -1 # -1 auto (on for touch devices), 0 off, 1 on
var _rotate_layer: CanvasLayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_audio_buses()
	is_mobile = OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.has_feature("mobile")
	if is_mobile:
		quality = 0
	load_save()
	if is_mobile:
		players = 1
	configure_inputs(false)
	show_touch = DisplayServer.is_touchscreen_available() if touch_pref < 0 else touch_pref == 1
	if OS.has_feature("web"):
		_install_web_helpers()
	if is_mobile:
		_build_rotate_hint()
	apply_settings()
	var args := Array(OS.get_cmdline_user_args())
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in String(q).trim_prefix("?").split("&", false):
				args.append("--" + kv)
	for a: String in args:
		if a.begins_with("--perf"):
			perf_log = true
		if a.begins_with("--off="):
			for k in a.substr(6).split(",", false):
				dbg_off[k] = true
		if a.begins_with("--touch="):
			show_touch = true
			touch_scheme = maxi(0, ["tilt", "stick", "buttons"].find(a.substr(8)))
			# Let a mouse act as a finger so the controls can be tried on desktop.
			Input.emulate_touch_from_mouse = true
		if a == "--mobile":
			is_mobile = true
			players = 1
		if a.begins_with("--q="):
			quality = int(a.substr(4))
			apply_settings()
	for a: String in args:
		if a.begins_with("--autotest="):
			var parts := a.substr(11).split(",")
			autotest = {"track": parts[0], "shots": parts.size() > 1 and parts[1] == "shots", "time": 0.0}
			mode = Mode.QUICK_RACE
			track_id = parts[0]
			laps = 2
			difficulty = 2
			car_ids[0] = "sport"
			for pt in parts:
				if pt.begins_with("car="):
					car_ids[0] = pt.substr(4)
			if "sim" in parts:
				rules["handling"] = 2
			elif "arcade" in parts:
				rules["handling"] = 0
			else:
				rules["handling"] = 1
			call_deferred("start_race")

func _process(delta: float) -> void:
	if _rotate_layer:
		var ws := DisplayServer.window_get_size()
		_rotate_layer.visible = ws.y > ws.x
	if not perf_log:
		return
	_perf_t += delta
	_perf_n += 1
	_perf_worst = maxf(_perf_worst, delta)
	if _perf_t >= 3.0:
		print("PERF scale=%.2f win=%s fps=%.1f worst=%.0fms proc=%.1fms phys=%.1fms draws=%d prims=%dk objs=%d nodes=%d" % [
			get_viewport().scaling_3d_scale, str(DisplayServer.window_get_size()), _perf_n / _perf_t, _perf_worst * 1000.0,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
		_perf_t = 0.0
		_perf_n = 0
		_perf_worst = 0.0

# --- mobile helpers ---------------------------------------------------------

const WEB_HELPERS := '''
(function(){
  if (window.__kt) return;
  var kt = window.__kt = {s:0, ok:false, asked:false, want:false, sens:1, t:0};
  function angle(){
    if (screen.orientation && typeof screen.orientation.angle === 'number') return screen.orientation.angle;
    return typeof window.orientation === 'number' ? window.orientation : 0;
  }
  function onOri(e){
    if (e.beta === null || e.gamma === null) return;
    var b = e.beta * Math.PI / 180, g = e.gamma * Math.PI / 180;
    // Earth "up" in device coordinates; steering follows the long axis dipping.
    var ux = -Math.cos(b) * Math.sin(g), uy = Math.sin(b);
    var a = angle(), v;
    if (a === 90) v = uy; else if (a === 270 || a === -90) v = -uy;
    else if (a === 180) v = ux; else v = -ux;
    var deg = Math.asin(Math.max(-1, Math.min(1, v))) * 180 / Math.PI;
    var max = 26 / kt.sens, dz = 1.5;
    var m = Math.max(0, Math.abs(deg) - dz) / (max - dz);
    kt.s = Math.sign(deg) * Math.min(1, m);
    kt.ok = true; kt.t = Date.now();
  }
  function listen(){ window.addEventListener('deviceorientation', onOri); }
  kt.request = function(){
    if (kt.asked) return; kt.asked = true;
    var D = window.DeviceOrientationEvent;
    if (D && typeof D.requestPermission === 'function') {
      D.requestPermission().then(function(r){ if (r === 'granted') listen(); }).catch(function(){ kt.asked = false; });
    } else listen();
  };
  // iOS only grants motion access from inside a real touch handler.
  document.addEventListener('touchend', function(){ if (kt.want && !kt.ok) kt.request(); }, {passive:true});
  kt.fullscreen = function(){
    var el = document.documentElement;
    var rq = el.requestFullscreen || el.webkitRequestFullscreen;
    if (!rq || document.fullscreenElement) return;
    try {
      var p = rq.call(el, {navigationUI: 'hide'});
      if (p && p.then) p.then(function(){
        if (screen.orientation && screen.orientation.lock) screen.orientation.lock('landscape').catch(function(){});
      }).catch(function(){});
    } catch (e) {}
  };
  document.addEventListener('touchend', function(){ if (kt.wantFs) { kt.wantFs = false; kt.fullscreen(); } }, {passive:true});
})();
'''

func _install_web_helpers() -> void:
	JavaScriptBridge.eval(WEB_HELPERS, true)

## Ask for motion-sensor access (on iOS the prompt appears on the next tap).
func want_tilt() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("window.__kt.want=true; window.__kt.sens=%f; window.__kt.request();" % tilt_sens, true)

## Current tilt steering in -1..1, or NAN when no sensor data has arrived.
func tilt_steer() -> float:
	if OS.has_feature("ios") or OS.has_feature("android"):
		return _native_tilt()
	if not OS.has_feature("web"):
		return NAN
	var v = JavaScriptBridge.eval("window.__kt.ok ? window.__kt.s : null", true)
	if v == null:
		return NAN
	return float(v)

## Native builds: the engine reports gravity in the device's portrait frame
## (x to the right of a portrait screen, y to its top), even when the game is
## landscape. The game is held sideways like a wheel, so steering is how far the
## gravity vector has rotated, within the screen plane, away from the long axis.
## The result doesn't change if every axis is negated, so either sign convention works.
var _tilt_side := 0.0 # +1 / -1: which end of the long axis points down

func _native_tilt() -> float:
	var g := Input.get_gravity()
	var n := Vector2(g.x, g.y).length()
	if n < 2.0:
		# Phone lying flat: no usable wheel angle.
		return NAN if _tilt_side == 0.0 else 0.0
	# Lock which landscape the phone is in once it's clearly sideways; keep it
	# while steering so a big turn never flips sides.
	if absf(g.x) > 0.7 * n:
		_tilt_side = signf(g.x)
	if _tilt_side == 0.0:
		return NAN
	var deg := rad_to_deg(atan2(_tilt_side * g.y, _tilt_side * g.x))
	var mx := 26.0 / tilt_sens
	var dz := 1.5
	var m := maxf(0.0, absf(deg) - dz) / (mx - dz)
	return signf(deg) * minf(1.0, m)

## Margins (in canvas units) that keep UI clear of the notch / home indicator.
func safe_margins() -> Rect2:
	if not OS.has_feature("mobile"):
		return Rect2()
	var win := Vector2(DisplayServer.window_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var vp := get_viewport()
	if win.x < 1.0 or win.y < 1.0 or safe.size.x < 1.0 or vp == null:
		return Rect2()
	var k := vp.get_visible_rect().size / win
	var l := safe.position.x * k.x
	var t := safe.position.y * k.y
	var r := (win.x - safe.end.x) * k.x
	var b := (win.y - safe.end.y) * k.y
	# Rect2 used as (left, top, right, bottom).
	return Rect2(l, t, r, b)

## Inset a full-rect control by the safe-area margins.
func apply_safe_area(c: Control) -> void:
	var m := safe_margins()
	c.offset_left = m.position.x
	c.offset_top = m.position.y
	c.offset_right = -m.size.x
	c.offset_bottom = -m.size.y * 0.6

## Go fullscreen and lock to landscape where the browser allows it (Android).
func request_fullscreen() -> void:
	if not (OS.has_feature("web") and is_mobile):
		return
	JavaScriptBridge.eval("window.__kt.wantFs=true; window.__kt.fullscreen();", true)

func _build_rotate_hint() -> void:
	_rotate_layer = CanvasLayer.new()
	_rotate_layer.layer = 100
	_rotate_layer.visible = false
	add_child(_rotate_layer)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.07, 0.94)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rotate_layer.add_child(bg)
	var l := Label.new()
	l.text = "Turn your phone sideways\nto race"
	l.add_theme_font_size_override("font_size", 64)
	l.add_theme_color_override("font_color", Color(1.0, 0.75, 0.15))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rotate_layer.add_child(l)

# --- inputs -------------------------------------------------------------------

func _key(code: Key, physical := true) -> InputEventKey:
	var e := InputEventKey.new()
	if physical:
		e.physical_keycode = code
	else:
		e.keycode = code
	return e

func _joy_btn(btn: JoyButton, dev: int) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = btn
	e.device = dev
	return e

func _joy_axis(axis: JoyAxis, val: float, dev: int) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = val
	e.device = dev
	return e

func _set_action(name: String, events: Array, deadzone := 0.2) -> void:
	if InputMap.has_action(name):
		InputMap.erase_action(name)
	InputMap.add_action(name, deadzone)
	for e in events:
		InputMap.action_add_event(name, e)

## split = true gives player 2 the arrow keys; otherwise player 1 gets both.
func configure_inputs(split: bool) -> void:
	var p1_dev := 0
	var p2_dev := 1
	var p1 := {
		"accel": [_key(KEY_W), _joy_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0, p1_dev), _joy_btn(JOY_BUTTON_A, p1_dev)],
		"brake": [_key(KEY_S), _joy_axis(JOY_AXIS_TRIGGER_LEFT, 1.0, p1_dev), _joy_btn(JOY_BUTTON_X, p1_dev)],
		"left": [_key(KEY_A), _joy_axis(JOY_AXIS_LEFT_X, -1.0, p1_dev), _joy_btn(JOY_BUTTON_DPAD_LEFT, p1_dev)],
		"right": [_key(KEY_D), _joy_axis(JOY_AXIS_LEFT_X, 1.0, p1_dev), _joy_btn(JOY_BUTTON_DPAD_RIGHT, p1_dev)],
		"drift": [_key(KEY_SPACE), _joy_btn(JOY_BUTTON_RIGHT_SHOULDER, p1_dev), _joy_btn(JOY_BUTTON_B, p1_dev)],
		"boost": [_key(KEY_SHIFT), _joy_btn(JOY_BUTTON_LEFT_SHOULDER, p1_dev), _joy_btn(JOY_BUTTON_Y, p1_dev)],
		"reset": [_key(KEY_R), _joy_btn(JOY_BUTTON_BACK, p1_dev)],
		"camera": [_key(KEY_C), _joy_btn(JOY_BUTTON_RIGHT_STICK, p1_dev)],
		"lookback": [_key(KEY_Q), _joy_btn(JOY_BUTTON_LEFT_STICK, p1_dev)],
	}
	var p2 := {
		"accel": [_key(KEY_UP), _joy_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0, p2_dev), _joy_btn(JOY_BUTTON_A, p2_dev)],
		"brake": [_key(KEY_DOWN), _joy_axis(JOY_AXIS_TRIGGER_LEFT, 1.0, p2_dev), _joy_btn(JOY_BUTTON_X, p2_dev)],
		"left": [_key(KEY_LEFT), _joy_axis(JOY_AXIS_LEFT_X, -1.0, p2_dev), _joy_btn(JOY_BUTTON_DPAD_LEFT, p2_dev)],
		"right": [_key(KEY_RIGHT), _joy_axis(JOY_AXIS_LEFT_X, 1.0, p2_dev), _joy_btn(JOY_BUTTON_DPAD_RIGHT, p2_dev)],
		"drift": [_key(KEY_SLASH), _joy_btn(JOY_BUTTON_RIGHT_SHOULDER, p2_dev), _joy_btn(JOY_BUTTON_B, p2_dev)],
		"boost": [_key(KEY_PERIOD), _joy_btn(JOY_BUTTON_LEFT_SHOULDER, p2_dev), _joy_btn(JOY_BUTTON_Y, p2_dev)],
		"reset": [_key(KEY_COMMA), _joy_btn(JOY_BUTTON_BACK, p2_dev)],
		"camera": [_key(KEY_M), _joy_btn(JOY_BUTTON_RIGHT_STICK, p2_dev)],
		"lookback": [_key(KEY_N), _joy_btn(JOY_BUTTON_LEFT_STICK, p2_dev)],
	}
	if not split:
		# Single player: arrows + J/K/L style extras also drive player 1,
		# and any connected gamepad works.
		p1.accel.append(_key(KEY_UP))
		p1.brake.append(_key(KEY_DOWN))
		p1.left.append(_key(KEY_LEFT))
		p1.right.append(_key(KEY_RIGHT))
		p1.drift.append(_key(KEY_SLASH))
		p1.boost.append(_key(KEY_PERIOD))
		for k in ["accel", "brake", "left", "right", "drift", "boost", "reset", "camera", "lookback"]:
			for e in p2[k]:
				if not (e is InputEventKey):
					p1[k].append(e)
	for k in p1:
		_set_action("p1_" + k, p1[k], 0.25)
	for k in p2:
		var evs: Array = []
		for e in p2[k]:
			if split or not (e is InputEventKey):
				evs.append(e)
		_set_action("p2_" + k, evs if split else [], 0.25)
	_set_action("pause", [_key(KEY_ESCAPE), _key(KEY_P), _joy_btn(JOY_BUTTON_START, -1)])
	_set_action("restart", [_key(KEY_F5)])

# --- audio --------------------------------------------------------------------

func _setup_audio_buses() -> void:
	if AudioServer.get_bus_index("Music") == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, "Music")
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	if AudioServer.get_bus_index("SFX") == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, "SFX")
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")

func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(maxf(music_volume, 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(maxf(sfx_volume, 0.0001)))
	var vp := get_viewport()
	if vp:
		vp.msaa_3d = Viewport.MSAA_2X if quality >= 2 and not OS.has_feature("web") else Viewport.MSAA_DISABLED
		vp.scaling_3d_scale = render_scale(Vector2(DisplayServer.window_get_size()))
		if not vp.size_changed.is_connected(_on_resized):
			vp.size_changed.connect(_on_resized)

func _on_resized() -> void:
	var vp := get_viewport()
	if vp:
		vp.scaling_3d_scale = render_scale(Vector2(DisplayServer.window_get_size()))

## 3D render scale for a view of `px` real pixels. On the web the canvas runs at
## the screen's device pixel ratio (2x on Retina), so cap the 3D pixel count and
## let the UI stay sharp.
func render_scale(px: Vector2) -> float:
	var base := 1.0 if quality >= 1 else 0.75
	# Web canvases and native phones both run at the full Retina pixel count.
	if not (OS.has_feature("web") or OS.has_feature("mobile")):
		return base
	var budget: float = [0.75, 1.2, 2.0][clampi(quality, 0, 2)] * 1000000.0
	var area := maxf(px.x * px.y, 1.0)
	return clampf(minf(1.0, sqrt(budget / area)), 0.35, 1.0)

# --- save ---------------------------------------------------------------------

func load_save() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return
	records = cf.get_value("save", "records", {})
	cups = cf.get_value("save", "cups", {})
	unlocked_all = cf.get_value("save", "unlocked_all", false)
	stats = cf.get_value("save", "stats", stats)
	credits = cf.get_value("save", "credits", credits)
	owned = cf.get_value("save", "owned", owned)
	upgrades = cf.get_value("save", "upgrades", upgrades)
	var r: Dictionary = cf.get_value("settings", "rules", {})
	for k in r:
		rules[k] = r[k]
	players = cf.get_value("settings", "players", players)
	master_volume = cf.get_value("settings", "master", master_volume)
	music_volume = cf.get_value("settings", "music", music_volume)
	sfx_volume = cf.get_value("settings", "sfx", sfx_volume)
	quality = cf.get_value("settings", "quality", quality)
	camera_shake = cf.get_value("settings", "shake", camera_shake)
	touch_scheme = cf.get_value("settings", "touch_scheme", touch_scheme)
	auto_gas = cf.get_value("settings", "auto_gas", auto_gas)
	tilt_sens = cf.get_value("settings", "tilt_sens", tilt_sens)
	touch_pref = cf.get_value("settings", "touch_pref", touch_pref)
	difficulty = cf.get_value("settings", "difficulty", difficulty)
	car_ids[0] = cf.get_value("settings", "car", car_ids[0])
	paints[0] = cf.get_value("settings", "paint", paints[0])

func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("save", "records", records)
	cf.set_value("save", "cups", cups)
	cf.set_value("save", "unlocked_all", unlocked_all)
	cf.set_value("save", "stats", stats)
	cf.set_value("save", "credits", credits)
	cf.set_value("save", "owned", owned)
	cf.set_value("save", "upgrades", upgrades)
	cf.set_value("settings", "master", master_volume)
	cf.set_value("settings", "music", music_volume)
	cf.set_value("settings", "sfx", sfx_volume)
	cf.set_value("settings", "quality", quality)
	cf.set_value("settings", "shake", camera_shake)
	cf.set_value("settings", "touch_scheme", touch_scheme)
	cf.set_value("settings", "auto_gas", auto_gas)
	cf.set_value("settings", "tilt_sens", tilt_sens)
	cf.set_value("settings", "touch_pref", touch_pref)
	cf.set_value("settings", "difficulty", difficulty)
	cf.set_value("settings", "car", car_ids[0])
	cf.set_value("settings", "paint", paints[0])
	cf.set_value("settings", "rules", rules)
	cf.set_value("settings", "players", players)
	cf.save(SAVE_PATH)

func is_car_unlocked(car: Dictionary) -> bool:
	if unlocked_all or car.id in owned or car.get("price", 0) == 0:
		return true
	return car.has("unlock") and cups.get(car.unlock, 99) <= 1

func buy_car(car: Dictionary) -> bool:
	if is_car_unlocked(car) or credits < car.price:
		return false
	credits -= car.price
	owned.append(car.id)
	save()
	return true

func car_upgrades(id: String) -> Dictionary:
	return upgrades.get(id, {})

func upgrade_level(id: String, kind: String) -> int:
	return car_upgrades(id).get(kind, 0)

func buy_upgrade(id: String, kind: String) -> bool:
	var lvl := upgrade_level(id, kind)
	if lvl >= 3 or credits < CarDB.UPGRADE_COST[lvl]:
		return false
	credits -= CarDB.UPGRADE_COST[lvl]
	var u: Dictionary = upgrades.get(id, {})
	u[kind] = lvl + 1
	upgrades[id] = u
	save()
	return true

## Credits for a finishing position (1-based).
func award_place(place: int) -> int:
	var base := [1200, 900, 700, 550, 420, 320, 240, 180]
	var amt: int = base[clampi(place - 1, 0, 7)]
	amt = int(amt * [0.7, 1.0, 1.3, 1.6][difficulty])
	credits += amt
	last_award = amt
	return amt

func award(amt: int) -> int:
	credits += amt
	last_award = amt
	return amt

func unlock_hint(car: Dictionary) -> String:
	var hint := "%d CR" % car.get("price", 0)
	for c in TrackDefs.CUPS:
		if c.id == car.get("unlock", ""):
			hint += "  or win the %s" % c.name
	return hint

func is_cup_unlocked(cup_index: int) -> bool:
	if unlocked_all or cup_index <= 1 or TrackDefs.CUPS[cup_index].id == "horizon":
		return true
	# Champion needs a podium in Turbo; Legend needs a podium in Champion.
	var prev: String = TrackDefs.CUPS[cup_index - 1].id
	return cups.get(prev, 99) <= 3

func record_for(track: String) -> Dictionary:
	return records.get(track, {})

func submit_lap(track: String, t: float) -> bool:
	var r: Dictionary = records.get(track, {})
	if t < r.get("lap", INF):
		r["lap"] = t
		records[track] = r
		return true
	return false

func submit_race(track: String, t: float) -> bool:
	var r: Dictionary = records.get(track, {})
	if t < r.get("race", INF):
		r["race"] = t
		records[track] = r
		return true
	return false

func submit_rush(track: String, dist_m: float) -> bool:
	var r: Dictionary = records.get(track, {})
	if dist_m > r.get("rush", 0.0):
		r["rush"] = dist_m
		records[track] = r
		return true
	return false

# --- ghosts -------------------------------------------------------------------

func ghost_path(track: String) -> String:
	return "user://ghost_%s.bin" % track

func save_ghost(track: String, frames: PackedFloat32Array, car_id: String) -> void:
	var f := FileAccess.open(ghost_path(track), FileAccess.WRITE)
	if f:
		f.store_var({"car": car_id, "frames": frames})

func load_ghost(track: String) -> Dictionary:
	if not FileAccess.file_exists(ghost_path(track)):
		return {}
	var f := FileAccess.open(ghost_path(track), FileAccess.READ)
	if f == null:
		return {}
	var d = f.get_var()
	return d if d is Dictionary else {}

# --- helpers -------------------------------------------------------------------

func rule(id: String) -> int:
	if mode == Mode.ATTRACT:
		return {"handling": 1, "slipstream": 1, "catchup": 1, "nitro": 1, "drift_boost": 1, "collisions": 1}.get(id, 1)
	return int(rules.get(id, 1))

func supports_two_players(m: int) -> bool:
	return m in [Mode.QUICK_RACE, Mode.GRAND_PRIX, Mode.TIME_TRIAL, Mode.ELIMINATION, Mode.PRACTICE, Mode.ARCADE_RUSH]

func is_split() -> bool:
	return human_count() == 2

func human_count() -> int:
	if mode == Mode.ATTRACT:
		return 0
	if mode == Mode.SPLIT_SCREEN:
		return 2
	if mode == Mode.HOT_SEAT:
		return 1
	return 2 if players == 2 and supports_two_players(mode) else 1

static func fmt_time(t: float) -> String:
	if t == INF or t >= 5999.0 or t < 0.0:
		return "--:--.--"
	var m := int(t / 60.0)
	var s := fmod(t, 60.0)
	return "%d:%05.2f" % [m, s]

static func ordinal(n: int) -> String:
	match n:
		1: return "1st"
		2: return "2nd"
		3: return "3rd"
	return "%dth" % n

func start_race() -> void:
	configure_inputs(is_split())
	get_tree().paused = false
	get_tree().change_scene_to_file("res://src/race/race.tscn")

func go_to_menu() -> void:
	get_tree().paused = false
	configure_inputs(false)
	get_tree().change_scene_to_file("res://src/ui/main_menu.tscn")
