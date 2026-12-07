extends Node
## Sound: procedurally synthesised effects + the original music track.

const RATE := 22050

var _cache := {}
var _players: Array[AudioStreamPlayer] = []
var music: AudioStreamPlayer
var _music_target := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	music = AudioStreamPlayer.new()
	music.bus = "Music"
	music.volume_db = -8.0
	add_child(music)
	# The web build plays music as a one-shot sample (loop flags are ignored),
	# so restart it whenever it ends.
	music.finished.connect(func() -> void: music.play())

var _music_key := ""

## Per-track soundtrack. Reverse layouts share their forward track's piece;
## the original OG track keeps the original background song.
func music_path(key: String) -> String:
	key = key.trim_suffix("_r")
	var p := "res://assets/music/%s.ogg" % key
	if ResourceLoader.exists(p):
		return p
	return "res://assets/sounds/background.mp3"

func play_music(key := "menu") -> void:
	var path := music_path(key)
	if path == _music_key and music.playing:
		return
	_music_key = path
	var st: AudioStream = load(path)
	if st is AudioStreamMP3:
		(st as AudioStreamMP3).loop = true
	elif st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	music.stream = st
	music.play()

func set_music_duck(amount: float) -> void:
	music.volume_db = lerpf(-8.0, -20.0, amount)

func play(name: String, vol_db := 0.0, pitch := 1.0) -> void:
	var s := _stream(name)
	if s == null:
		return
	for p in _players:
		if not p.playing:
			p.stream = s
			p.volume_db = vol_db
			p.pitch_scale = pitch
			p.play()
			return
	_players[0].stream = s
	_players[0].volume_db = vol_db
	_players[0].pitch_scale = pitch
	_players[0].play()

func _stream(name: String) -> AudioStream:
	if _cache.has(name):
		return _cache[name]
	var s: AudioStream = null
	match name:
		"beep": s = _tone([[660.0, 0.18]], 0.5, "square")
		"go": s = _tone([[990.0, 0.5]], 0.5, "square")
		"click": s = _tone([[1200.0, 0.03]], 0.25, "square")
		"move": s = _tone([[800.0, 0.025]], 0.15, "sine")
		"back": s = _tone([[500.0, 0.04], [350.0, 0.05]], 0.25, "square")
		"lap": s = _tone([[784.0, 0.1], [988.0, 0.1], [1175.0, 0.22]], 0.35, "square")
		"final": s = _tone([[880.0, 0.12], [880.0, 0.12], [1320.0, 0.3]], 0.35, "square")
		"finish": s = _tone([[523.0, 0.14], [659.0, 0.14], [784.0, 0.14], [1047.0, 0.5]], 0.35, "square")
		"lose": s = _tone([[392.0, 0.2], [330.0, 0.2], [262.0, 0.45]], 0.35, "triangle")
		"turbo1": s = _whoosh(0.35, 0.5, 900.0)
		"turbo2": s = _whoosh(0.5, 0.6, 1100.0)
		"turbo3": s = _whoosh(0.7, 0.7, 1400.0)
		"boost": s = _whoosh(0.6, 0.55, 700.0)
		"pad": s = _tone([[600.0, 0.06], [900.0, 0.06], [1300.0, 0.12]], 0.3, "saw")
		"land": s = _thump(0.25, 0.8)
		"crash":
			s = load("res://assets/sounds/crash.mp3")
		"boom": s = _thump(0.9, 1.0)
		"tick": s = _tone([[1500.0, 0.02]], 0.2, "sine")
		"record": s = _tone([[1047.0, 0.1], [1319.0, 0.1], [1568.0, 0.1], [2093.0, 0.35]], 0.3, "triangle")
		"drift_charge": s = _tone([[1500.0, 0.05], [2000.0, 0.06]], 0.18, "sine")
	_cache[name] = s
	return s

func _wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v := int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		bytes.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w

func _osc(kind: String, ph: float) -> float:
	match kind:
		"square": return 1.0 if fmod(ph, 1.0) < 0.5 else -1.0
		"saw": return fmod(ph, 1.0) * 2.0 - 1.0
		"triangle": return absf(fmod(ph, 1.0) * 4.0 - 2.0) - 1.0
	return sin(ph * TAU)

func _tone(notes: Array, vol: float, kind: String) -> AudioStreamWAV:
	var out := PackedFloat32Array()
	for n in notes:
		var f: float = n[0]
		var dur: float = n[1]
		var count := int(dur * RATE)
		for i in count:
			var t := float(i) / RATE
			var env := minf(1.0, t * 200.0) * minf(1.0, (dur - t) * 30.0)
			out.append(_osc(kind, f * t) * vol * env)
	return _wav(out)

func _whoosh(dur: float, vol: float, f0: float) -> AudioStreamWAV:
	var out := PackedFloat32Array()
	var count := int(dur * RATE)
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var ph := 0.0
	for i in count:
		var t := float(i) / count
		var noise := rng.randf_range(-1, 1)
		var cutoff := lerpf(0.05, 0.5, sin(t * PI))
		lp = lerpf(lp, noise, cutoff)
		ph += lerpf(f0 * 0.3, f0, t) / RATE
		var env := sin(t * PI) * (1.0 - t * 0.3)
		out.append((lp * 0.8 + sin(ph * TAU) * 0.25) * env * vol)
	return _wav(out)

func _thump(dur: float, vol: float) -> AudioStreamWAV:
	var out := PackedFloat32Array()
	var count := int(dur * RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ph := 0.0
	var lp := 0.0
	for i in count:
		var t := float(i) / RATE
		var f := lerpf(120.0, 35.0, minf(t / dur, 1.0))
		ph += f / RATE
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.15)
		var env := exp(-t * 7.0 / dur)
		out.append((sin(ph * TAU) * 0.8 + lp * 0.5) * env * vol)
	return _wav(out)

## Seamless engine loop: a pulse-train "firing" tone with harmonics.
func engine_stream() -> AudioStreamWAV:
	if _cache.has("_engine"):
		return _cache["_engine"]
	var out := PackedFloat32Array()
	var base := 60.0 # Hz; exactly 60 cycles per second -> loops cleanly
	var count := RATE # one second
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lp := 0.0
	for i in count:
		var t := float(i) / RATE
		var ph := fmod(t * base, 1.0)
		var pulse := exp(-ph * 9.0) * 1.2 - 0.25
		var h := sin(t * base * TAU) * 0.5 + sin(t * base * 2.0 * TAU) * 0.3 + sin(t * base * 3.0 * TAU) * 0.18 + sin(t * base * 0.5 * TAU) * 0.25
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.3)
		out.append(clampf((pulse * 0.5 + h * 0.5 + lp * 0.08) * 0.55, -1, 1))
	var w := _wav(out, true)
	_cache["_engine"] = w
	return w

func skid_stream() -> AudioStreamWAV:
	if _cache.has("_skid"):
		return _cache["_skid"]
	var out := PackedFloat32Array()
	var count := RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var lp := 0.0
	var hp := 0.0
	for i in count:
		var t := float(i) / RATE
		var n := rng.randf_range(-1, 1)
		lp = lerpf(lp, n, 0.35)
		hp = n - lp
		var squeal := sin(t * 1400.0 * TAU + sin(t * 9.0 * TAU) * 3.0) * 0.25
		# fade the ends to make the loop seamless
		var edge := minf(1.0, minf(t, 1.0 - t) * 40.0)
		out.append((hp * 0.35 + lp * 0.25 + squeal) * 0.6 * lerpf(1.0, edge, 0.0))
	var w := _wav(out, true)
	_cache["_skid"] = w
	return w
