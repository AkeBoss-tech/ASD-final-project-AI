class_name TrackData
extends RefCounted
## Sampled representation of a track's centre line. Everything (road mesh,
## AI, lap counting, minimap) is driven from these evenly spaced samples.

const SPACING := 2.0
const CURB := 1.2
const RUNOFF := 5.0

var def: Dictionary
var theme: Dictionary
var count := 0
var length := 0.0
var pos := PackedVector3Array()      # centre line
var fwd := PackedVector3Array()      # tangent
var right := PackedVector3Array()    # banked right vector
var up := PackedVector3Array()       # banked up vector
var half_w := PackedFloat32Array()   # half road width
var curv := PackedFloat32Array()     # signed horizontal curvature (+ = right turn), 1/m
var line := PackedFloat32Array()     # AI racing line, lateral offset in metres
var in_gap := PackedByteArray()      # 1 if sample is over a gap
var bridge := PackedByteArray()      # 1 if another, lower piece of road passes beneath
var point_dist := PackedFloat32Array() # distance of each control point
var boosts: Array = []   # {d, lat, hw, hl}
var ramps: Array = []    # {d, lat, w, h, len}
var gaps: Array = []     # {d0, d1}
var grip := 1.0
var min_y := 0.0
var max_y := 0.0

func _init(track_def: Dictionary) -> void:
	def = track_def
	theme = TrackDefs.theme_of(def)
	grip = def.get("grip", 1.0)
	_sample()
	_frames()
	_features()
	_racing_line()
	_detect_bridges()

# --- construction ---------------------------------------------------------

func _cr(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	# Centripetal Catmull-Rom.
	var a := 0.5
	var t0 := 0.0
	var t1 := t0 + pow(maxf(p0.distance_to(p1), 0.01), a)
	var t2 := t1 + pow(maxf(p1.distance_to(p2), 0.01), a)
	var t3 := t2 + pow(maxf(p2.distance_to(p3), 0.01), a)
	var tt := lerpf(t1, t2, t)
	var a1 := p0 * (t1 - tt) / (t1 - t0) + p1 * (tt - t0) / (t1 - t0)
	var a2 := p1 * (t2 - tt) / (t2 - t1) + p2 * (tt - t1) / (t2 - t1)
	var a3 := p2 * (t3 - tt) / (t3 - t2) + p3 * (tt - t2) / (t3 - t2)
	var b1 := a1 * (t2 - tt) / (t2 - t0) + a2 * (tt - t0) / (t2 - t0)
	var b2 := a2 * (t3 - tt) / (t3 - t1) + a3 * (tt - t1) / (t3 - t1)
	return b1 * (t2 - tt) / (t2 - t1) + b2 * (tt - t1) / (t2 - t1)

func _sample() -> void:
	var cps: Array = []
	for p in def.points:
		cps.append(Vector3(p[0], p[2], p[1]))
	var n := cps.size()
	# Dense polyline.
	var dense := PackedVector3Array()
	var dense_d := PackedFloat32Array()
	var cp_dense_idx := []
	var steps := 60
	var acc := 0.0
	for i in n:
		var p0: Vector3 = cps[(i - 1 + n) % n]
		var p1: Vector3 = cps[i]
		var p2: Vector3 = cps[(i + 1) % n]
		var p3: Vector3 = cps[(i + 2) % n]
		cp_dense_idx.append(dense.size())
		for s in steps:
			var q := _cr(p0, p1, p2, p3, float(s) / steps)
			if dense.size() > 0:
				acc += dense[dense.size() - 1].distance_to(q)
			dense.append(q)
			dense_d.append(acc)
	var total := acc + dense[dense.size() - 1].distance_to(dense[0])
	length = total
	point_dist.resize(n)
	for i in n:
		point_dist[i] = dense_d[cp_dense_idx[i]]
	# Uniform resample.
	count = int(floor(total / SPACING))
	var spacing := total / count
	pos.resize(count)
	var j := 0
	for k in count:
		var d := k * spacing
		while j < dense.size() - 1 and dense_d[j + 1] < d:
			j += 1
		var a := dense[j]
		var b := dense[(j + 1) % dense.size()]
		var da := dense_d[j]
		var db := dense_d[j + 1] if j + 1 < dense.size() else total
		var f := 0.0 if db - da < 0.0001 else (d - da) / (db - da)
		pos[k] = a.lerp(b, f)
	length = spacing * count
	min_y = INF
	max_y = -INF
	for p in pos:
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)

func _frames() -> void:
	fwd.resize(count)
	right.resize(count)
	up.resize(count)
	half_w.resize(count)
	curv.resize(count)
	var w: float = def.get("width", 16.0)
	for i in count:
		var t := (pos[(i + 1) % count] - pos[(i - 1 + count) % count]).normalized()
		fwd[i] = t
		half_w[i] = w * 0.5
	for i in count:
		var tp := fwd[(i - 1 + count) % count]
		var tn := fwd[(i + 1) % count]
		var r := fwd[i].cross(Vector3.UP).normalized()
		curv[i] = (tn - tp).dot(r) / (2.0 * SPACING)
	# Smooth curvature for banking.
	var ks := _smooth(curv, 8)
	var bank_factor: float = def.get("bank", 0.8)
	for i in count:
		var t := fwd[i]
		var r := t.cross(Vector3.UP).normalized()
		var u := r.cross(t).normalized()
		var b := clampf(ks[i] * 9.0 * bank_factor, -0.3, 0.3)
		right[i] = (r * cos(b) - u * sin(b)).normalized()
		up[i] = (u * cos(b) + r * sin(b)).normalized()

func _smooth(arr: PackedFloat32Array, win: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(count)
	for i in count:
		var s := 0.0
		for k in range(-win, win + 1):
			s += arr[(i + k + count) % count]
		out[i] = s / (2 * win + 1)
	return out

func at_to_dist(at: float) -> float:
	var n := point_dist.size()
	var i := int(floor(at)) % n
	var f: float = at - floor(at)
	var d0 := point_dist[i]
	var d1 := point_dist[(i + 1) % n] if i + 1 < n else length
	return fposmod(lerpf(d0, d1, f), length)

func _features() -> void:
	in_gap.resize(count)
	in_gap.fill(0)
	for f in def.features:
		var d := at_to_dist(f.at)
		match f.type:
			"boost":
				boosts.append({"d": d, "lat": float(f.get("lat", 0)), "hw": 2.2, "hl": 3.5})
			"ramp":
				ramps.append({"d": d, "lat": float(f.get("lat", 0)), "w": float(f.get("w", 8)), "h": float(f.get("h", 1.2)), "len": 8.0})
			"gap":
				var gl: float = f.get("len", 14)
				var d0 := d
				var d1 := d + gl
				gaps.append({"d0": d0, "d1": d1})
				ramps.append({"d": d0 - 4.5, "lat": 0.0, "w": def.get("width", 16.0) + CURB * 2, "h": 0.9, "len": 9.0, "kicker": true})
				for i in count:
					var sd := i * SPACING
					if _dist_between(sd, d0, d1):
						in_gap[i] = 1

func _dist_between(d: float, d0: float, d1: float) -> bool:
	d = fposmod(d, length)
	d0 = fposmod(d0, length)
	d1 = fposmod(d1, length)
	if d0 <= d1:
		return d >= d0 and d <= d1
	return d >= d0 or d <= d1

func _racing_line() -> void:
	var ks := _smooth(curv, 6)
	var inside := PackedFloat32Array()
	inside.resize(count)
	for i in count:
		inside[i] = clampf(ks[i] * 45.0, -1.0, 1.0)
	var raw := PackedFloat32Array()
	raw.resize(count)
	var lead := 14
	for i in count:
		var cur := inside[i]
		var ahead := inside[(i + lead) % count]
		var behind := inside[(i - lead + count) % count]
		var v := cur - (ahead + behind) * 0.6 * (1.0 - absf(cur))
		raw[i] = clampf(v, -1.0, 1.0)
	var sm := _smooth(raw, 6)
	line.resize(count)
	for i in count:
		line[i] = sm[i] * maxf(half_w[i] - 2.6, 0.0)
		if in_gap[i] or in_gap[(i + 6) % count] or in_gap[(i - 6 + count) % count]:
			line[i] = 0.0

func _detect_bridges() -> void:
	bridge.resize(count)
	bridge.fill(0)
	# Coarse spatial hash on XZ.
	var cell := 24.0
	var grid := {}
	for i in count:
		var key := Vector2i(floor(pos[i].x / cell), floor(pos[i].z / cell))
		if not grid.has(key):
			grid[key] = []
		grid[key].append(i)
	for i in count:
		var p := pos[i]
		var key := Vector2i(floor(p.x / cell), floor(p.z / cell))
		var found := false
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var k2 := key + Vector2i(dx, dz)
				if not grid.has(k2):
					continue
				for j in grid[k2]:
					if absi(j - i) < 20 or absi(j - i) > count - 20:
						continue
					var q := pos[j]
					if p.y - q.y > 4.0 and Vector2(p.x - q.x, p.z - q.z).length() < 34.0:
						found = true
						break
				if found: break
			if found: break
		bridge[i] = 1 if found else 0

# --- queries ---------------------------------------------------------------

## Finds the sample closest to `p`, searching around `hint` (or globally).
func closest(p: Vector3, hint: int = -1, radius: int = 30) -> int:
	var best := 0
	var best_d := INF
	if hint < 0:
		for i in range(0, count, 2):
			var d := pos[i].distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = i
		hint = best
		radius = 4
	best_d = INF
	for k in range(-radius, radius + 1):
		var i := (hint + k + count) % count
		var d := pos[i].distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best

## Lateral offset of p relative to sample i (positive = right).
func lateral(p: Vector3, i: int) -> float:
	return (p - pos[i]).dot(right[i])

## Precise distance along the track of p near sample i.
func dist_of(p: Vector3, i: int) -> float:
	var along := (p - pos[i]).dot(fwd[i])
	return fposmod(i * SPACING + along, length)

func idx_of_dist(d: float) -> int:
	return int(floor(fposmod(d, length) / SPACING)) % count

func point_at(d: float, lat: float = 0.0) -> Vector3:
	d = fposmod(d, length)
	var i := int(floor(d / SPACING)) % count
	var j := (i + 1) % count
	var f := (d - i * SPACING) / SPACING
	var c := pos[i].lerp(pos[j], f)
	var r := right[i].lerp(right[j], f).normalized()
	return c + r * lat

func xform_at(d: float, lat: float = 0.0, height: float = 0.0) -> Transform3D:
	d = fposmod(d, length)
	var i := int(floor(d / SPACING)) % count
	var j := (i + 1) % count
	var f := (d - i * SPACING) / SPACING
	var t := fwd[i].lerp(fwd[j], f).normalized()
	var u := up[i].lerp(up[j], f).normalized()
	var r := t.cross(u).normalized()
	u = r.cross(t).normalized()
	var b := Basis(r, u, -t)
	return Transform3D(b, point_at(d, lat) + u * height)

func is_gap_dist(d: float) -> bool:
	for g in gaps:
		if _dist_between(d, g.d0 - 1.0, g.d1 + 1.0):
			return true
	return false

## Signed distance difference a - b along the loop, in (-L/2, L/2].
func delta_dist(a: float, b: float) -> float:
	var d := fposmod(a - b, length)
	if d > length * 0.5:
		d -= length
	return d

func bounds() -> Rect2:
	var r := Rect2(Vector2(pos[0].x, pos[0].z), Vector2.ZERO)
	for p in pos:
		r = r.expand(Vector2(p.x, p.z))
	return r
