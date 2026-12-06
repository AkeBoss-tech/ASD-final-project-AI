class_name Minimap
extends Control
## Track outline with live car dots.

var track: TrackData
var cars: Array = []
var focus: Car
var _pts := PackedVector2Array()
var _rect: Rect2
var _scale := 1.0
var _off := Vector2.ZERO

func setup(t: TrackData, c: Array, f: Car) -> void:
	track = t
	cars = c
	focus = f
	_rect = t.bounds()
	_pts.clear()
	for i in range(0, t.count, 3):
		_pts.append(Vector2(t.pos[i].x, t.pos[i].z))
	_pts.append(_pts[0])
	resized.connect(_fit)
	_fit()

func _fit() -> void:
	if track == null:
		return
	var pad := 10.0
	var sx := (size.x - pad * 2) / maxf(_rect.size.x, 1.0)
	var sy := (size.y - pad * 2) / maxf(_rect.size.y, 1.0)
	_scale = minf(sx, sy)
	_off = (size - _rect.size * _scale) * 0.5 - _rect.position * _scale

func _map(p: Vector2) -> Vector2:
	return p * _scale + _off

func _process(_d: float) -> void:
	queue_redraw()

func _draw() -> void:
	if track == null:
		return
	var mapped := PackedVector2Array()
	for p in _pts:
		mapped.append(_map(p))
	draw_polyline(mapped, Color(0, 0, 0, 0.55), 9.0, true)
	draw_polyline(mapped, Color(1, 1, 1, 0.85), 4.0, true)
	# start line
	var s := _map(Vector2(track.pos[0].x, track.pos[0].z))
	draw_circle(s, 4.0, Color(1, 1, 1))
	for g in track.gaps:
		var gp := track.point_at((g.d0 + g.d1) * 0.5)
		draw_circle(_map(Vector2(gp.x, gp.z)), 3.5, Color(1, 0.4, 0.1))
	for c in cars:
		if c.eliminated or c == focus:
			continue
		var p := _map(Vector2(c.global_position.x, c.global_position.z))
		var col: Color = c.paint
		if c.player_index >= 0:
			draw_circle(p, 6.5, Color(1, 1, 1))
		draw_circle(p, 5.0, Color(0, 0, 0))
		draw_circle(p, 4.0, col)
	if focus and not focus.eliminated:
		var fp := _map(Vector2(focus.global_position.x, focus.global_position.z))
		var fwd := -focus.global_transform.basis.z
		var dir := Vector2(fwd.x, fwd.z).normalized()
		var tri := PackedVector2Array([fp + dir * 10.0, fp + dir.rotated(2.4) * 7.0, fp + dir.rotated(-2.4) * 7.0])
		draw_colored_polygon(tri, Color(1, 0.85, 0.1))
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(0, 0, 0), 2.0)
