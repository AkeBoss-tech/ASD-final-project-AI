class_name TrackPreview
extends Control
## Draws a track outline (used on the track select screen).

static var _cache := {}
var data: TrackData
var _t := 0.0

func set_track(def: Dictionary) -> void:
	if not _cache.has(def.id):
		_cache[def.id] = TrackData.new(def)
	data = _cache[def.id]
	_t = 0.0
	queue_redraw()

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	if data == null:
		return
	var r := data.bounds()
	var pad := 16.0
	var s := minf((size.x - pad * 2) / r.size.x, (size.y - pad * 2) / r.size.y)
	var off := (size - r.size * s) * 0.5 - r.position * s
	var pts := PackedVector2Array()
	var hmin := data.min_y
	var hmax := maxf(data.max_y, hmin + 1.0)
	for i in range(0, data.count, 2):
		pts.append(Vector2(data.pos[i].x, data.pos[i].z) * s + off)
	pts.append(pts[0])
	draw_polyline(pts, Color(0, 0, 0, 0.6), 12.0, true)
	# colour by elevation
	for i in range(0, pts.size() - 1):
		var k := clampi(i * 2, 0, data.count - 1)
		var h := (data.pos[k].y - hmin) / (hmax - hmin)
		var col := Color(0.3, 0.8, 1.0).lerp(Color(1.0, 0.7, 0.15), h)
		if data.in_gap[k]:
			col = Color(1, 0.25, 0.2)
		draw_line(pts[i], pts[i + 1], col, 6.0, true)
	var sp := Vector2(data.pos[0].x, data.pos[0].z) * s + off
	draw_circle(sp, 7.0, Color(1, 1, 1))
	# Animated dot running the lap
	var d := fmod(_t * 0.12, 1.0) * data.length
	var p := data.point_at(d)
	draw_circle(Vector2(p.x, p.z) * s + off, 6.0, UIStyle.ACCENT)
	for b in data.boosts:
		var bp := data.point_at(b.d, b.lat)
		draw_circle(Vector2(bp.x, bp.z) * s + off, 3.5, Color(0.3, 1, 1))
	var info := "%.2f km  ·  %d m climb" % [data.length / 1000.0, int(data.max_y - data.min_y)]
	draw_string(UIStyle.plain(), Vector2(8, size.y - 4), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UIStyle.DIM)
