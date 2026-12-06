class_name TrackMaterials
extends RefCounted
## Procedural shader materials (Compatibility renderer friendly).

const ROAD := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform vec3 base : source_color = vec3(0.22);
uniform float night = 0.0;
varying vec3 wpos;
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
float noise(vec2 p){
	vec2 i = floor(p); vec2 f = fract(p); f = f*f*(3.0-2.0*f);
	return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y);
}
void vertex(){ wpos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment(){
	vec2 uv = UV;
	float n = hash(floor(wpos.xz * 14.0)) * 0.025 + noise(wpos.xz * 0.15) * 0.06;
	vec3 c = base + vec3(n) - 0.03;
	float edge = step(uv.x, 0.025) + step(0.975, uv.x);
	float dash = step(abs(uv.x - 0.5), 0.008) * step(fract(uv.y / 9.0), 0.5);
	float lane = max(edge, dash);
	c = mix(c, vec3(0.95), lane * 0.9);
	ALBEDO = c;
	ROUGHNESS = 0.85;
	EMISSION = vec3(lane) * 0.7 * night + c * 0.12 * night;
}
"""

const STRIPES := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled;
uniform vec3 col_a : source_color = vec3(0.9, 0.1, 0.1);
uniform vec3 col_b : source_color = vec3(0.95);
uniform float period = 2.0;
uniform float glow = 0.0;
void fragment(){
	float s = step(fract(UV.y / period), 0.5);
	vec3 c = mix(col_a, col_b, s);
	ALBEDO = c;
	EMISSION = c * glow;
}
"""

const GROUND := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform vec3 col_a : source_color = vec3(0.3, 0.6, 0.25);
uniform vec3 col_b : source_color = vec3(0.25, 0.5, 0.2);
uniform float lava = 0.0;
uniform float lava_top = 1000.0;
varying vec3 wpos;
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
float noise(vec2 p){
	vec2 i = floor(p); vec2 f = fract(p); f = f*f*(3.0-2.0*f);
	return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y);
}
void vertex(){ wpos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment(){
	float n = noise(wpos.xz * 0.05) * 0.6 + noise(wpos.xz * 0.3) * 0.3 + hash(floor(wpos.xz*3.0)) * 0.1;
	vec3 c = mix(col_a, col_b, n);
	ALBEDO = c;
	if (lava > 0.5) {
		float cr = noise(wpos.xz * 0.12 + vec2(TIME * 0.05, 0.0));
		float glow = smoothstep(0.45, 0.55, cr) * (0.6 + 0.4 * sin(TIME * 2.0 + wpos.x * 0.1));
		glow *= smoothstep(lava_top + 1.5, lava_top - 1.5, wpos.y);
		ALBEDO = mix(c, vec3(1.0, 0.35, 0.05), glow);
		EMISSION = vec3(1.0, 0.3, 0.02) * glow * 2.5;
	}
	ROUGHNESS = 1.0;
}
"""

const BOOST := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add;
void fragment(){
	float v = fract(UV.y * 2.0 - TIME * 2.5);
	float chevron = step(abs(UV.x - 0.5) * 1.2 + v, 0.85) * step(0.45, abs(UV.x - 0.5) * 1.2 + v);
	vec3 c = mix(vec3(0.05, 0.35, 0.6), vec3(0.3, 1.0, 1.0), chevron);
	ALBEDO = c * 1.4;
	ALPHA = 1.0;
}
"""

const WATER := """
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
uniform vec3 col : source_color = vec3(0.1, 0.45, 0.7);
varying vec3 wpos;
void vertex(){ wpos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment(){
	float w = sin(wpos.x * 0.3 + TIME * 2.0) * sin(wpos.z * 0.25 + TIME * 1.3);
	ALBEDO = col + vec3(w * 0.05);
	ROUGHNESS = 0.15;
	METALLIC = 0.1;
}
"""

const CLOUDS := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
varying vec3 wpos;
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
float noise(vec2 p){
	vec2 i = floor(p); vec2 f = fract(p); f = f*f*(3.0-2.0*f);
	return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y);
}
void vertex(){ wpos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment(){
	vec2 p = wpos.xz * 0.01 + vec2(TIME * 0.01, 0.0);
	float n = noise(p) * 0.5 + noise(p * 2.7) * 0.3 + noise(p * 6.0) * 0.2;
	ALBEDO = mix(vec3(0.7, 0.75, 0.9), vec3(1.0), smoothstep(0.3, 0.7, n));
	EMISSION = vec3(0.25) * n;
}
"""

const WINDOWS := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform vec3 wall : source_color = vec3(0.12, 0.12, 0.18);
uniform vec3 lit : source_color = vec3(1.0, 0.8, 0.4);
varying vec3 wpos;
varying vec3 wnorm;
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
void vertex(){ wpos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; wnorm = (MODEL_MATRIX * vec4(NORMAL,0.0)).xyz; }
void fragment(){
	float h = abs(wnorm.x) > abs(wnorm.z) ? wpos.z : wpos.x;
	vec2 cell = vec2(h / 3.0, wpos.y / 3.5);
	vec2 f = fract(cell);
	float win = step(0.25, f.x) * step(f.x, 0.75) * step(0.3, f.y) * step(f.y, 0.8);
	float on = step(0.55, hash(floor(cell) + floor(wpos.xz * 0.01)));
	float side = 1.0 - step(0.9, abs(wnorm.y));
	vec3 tint = mix(lit, vec3(0.4, 0.9, 1.0), step(0.85, hash(floor(cell) * 1.7)));
	ALBEDO = wall;
	EMISSION = tint * win * on * side * 1.6;
}
"""

const SKY := """
shader_type sky;
uniform vec3 top_col : source_color = vec3(0.3, 0.5, 0.9);
uniform vec3 hor_col : source_color = vec3(0.7, 0.8, 0.95);
uniform vec3 ground_col : source_color = vec3(0.4, 0.45, 0.5);
uniform float sun_size = 0.035;
uniform float clouds = 0.5;
uniform vec3 cloud_col : source_color = vec3(1.0);
uniform vec3 cloud_shade : source_color = vec3(0.7, 0.74, 0.82);
uniform float stars = 0.0;
uniform float nebula = 0.0;
uniform vec3 neb_a : source_color = vec3(0.5, 0.1, 0.6);
uniform vec3 neb_b : source_color = vec3(0.05, 0.4, 0.6);
uniform float blackhole = 0.0;
uniform vec3 bh_dir = vec3(0.45, 0.32, -0.83);
uniform float bh_size = 0.075;
uniform float planet = 0.0;
uniform vec3 pl_dir = vec3(-0.5, 0.35, -0.79);
uniform float pl_size = 0.16;
uniform vec3 pl_col : source_color = vec3(0.85, 0.55, 0.35);

float h3(vec3 p){ p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float n3(vec3 x){
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h3(i), h3(i + vec3(1,0,0)), f.x), mix(h3(i + vec3(0,1,0)), h3(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h3(i + vec3(0,0,1)), h3(i + vec3(1,0,1)), f.x), mix(h3(i + vec3(0,1,1)), h3(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p){ float a = 0.5; float r = 0.0; for (int k = 0; k < 5; k++){ r += a * n3(p); p = p * 2.03 + 1.7; a *= 0.5; } return r; }

// Round, twinkling point stars: one candidate per cell at a random spot.
vec3 star_layer(vec3 d, float scale, float density, float radius, float bright){
	vec3 g = d * scale;
	vec3 cell = floor(g);
	float r = h3(cell);
	if (r < density) return vec3(0.0);
	vec3 centre = cell + vec3(h3(cell + 1.3), h3(cell + 2.7), h3(cell + 5.1)) * 0.6 + 0.2;
	float dist = length(g - centre);
	float tw = 0.65 + 0.35 * sin(TIME * (2.0 + r * 3.0) + r * 60.0);
	float core = smoothstep(radius, 0.0, dist);
	return vec3(core * core * bright * stars * tw * (r - density) / (1.0 - density) * 2.0);
}

// Accretion disk emission at disk radius rd (in horizon radii). side > 0 is
// the half rotating towards us (doppler-boosted).
float disk_emit(float rd, float phase, float side){
	float inner = smoothstep(1.35, 1.75, rd);
	float outer = smoothstep(7.5, 2.5, rd);
	float base = inner * outer * pow(1.9 / max(rd, 1.0), 1.6);
	// Differential rotation: inner rings spin faster -> sheared streaks.
	float spin = TIME * 0.35 / pow(max(rd, 1.0), 1.5);
	float a = phase + spin;
	vec2 cs = vec2(cos(a), sin(a));
	float st = n3(vec3(cs * 1.6, rd * 9.0)) * 0.6 + n3(vec3(cs * 4.5 + 3.0, rd * 26.0)) * 0.4;
	float streak = 0.45 + 0.85 * st;
	float doppler = 1.0 + 0.75 * side;
	return base * streak * doppler * 1.7;
}

vec3 temp_col(float i){
	vec3 c = mix(vec3(0.55, 0.08, 0.02), vec3(1.0, 0.42, 0.08), smoothstep(0.0, 0.45, i));
	c = mix(c, vec3(1.0, 0.82, 0.55), smoothstep(0.4, 1.0, i));
	c = mix(c, vec3(1.0, 0.97, 0.92), smoothstep(1.0, 1.8, i));
	return c * i;
}

vec3 space(vec3 d){
	vec3 c = mix(hor_col, top_col, smoothstep(-0.05, 0.6, d.y));
	if (nebula > 0.0) {
		float n = fbm(d * 2.2 + vec3(3.0));
		float m = fbm(d * 4.5 - vec3(1.3));
		c += neb_a * smoothstep(0.45, 0.85, n) * nebula * 0.9;
		c += neb_b * smoothstep(0.5, 0.9, m) * nebula * 0.7;
	}
	if (stars > 0.0) {
		c += star_layer(d, 260.0, 0.93, 0.18, 1.3);
		c += star_layer(d, 110.0, 0.975, 0.16, 2.6) * vec3(0.85, 0.92, 1.0);
		c += star_layer(d, 45.0, 0.992, 0.12, 4.0) * vec3(1.0, 0.9, 0.8);
	}
	return c;
}

void sky(){
	if (AT_CUBEMAP_PASS) {
		vec3 e = normalize(EYEDIR);
		COLOR = e.y < 0.0 ? ground_col : mix(hor_col, top_col, sqrt(clamp(e.y, 0.0, 1.0)));
	} else {
		vec3 d = normalize(EYEDIR);
		vec3 col;
		vec3 look = d;
		float bh_r = 99.0;
		vec2 bh_uv = vec2(0.0);
		if (blackhole > 0.0) {
			vec3 bd = normalize(bh_dir);
			vec3 bu = normalize(cross(bd, vec3(0.0, 1.0, 0.0)));
			vec3 bv = cross(bu, bd);
			vec3 rel = d - bd * dot(d, bd);
			bh_uv = vec2(dot(rel, bu), dot(rel, bv)) / bh_size;
			bh_r = length(bh_uv);
			// Gravitational lensing: bend the background away from the hole.
			if (dot(d, bd) > 0.0) {
				float bend = 1.0 / max(bh_r * bh_r, 0.6);
				look = normalize(d + (bu * bh_uv.x + bv * bh_uv.y) / max(bh_r, 0.001) * bh_size * bend * 1.6);
			}
		}
		col = space(look);
		// Clouds on a flat layer above.
		if (clouds > 0.0 && d.y > 0.0) {
			vec2 uv = d.xz / (d.y + 0.12) * 0.55;
			vec3 q = vec3(uv + vec2(TIME * 0.006, TIME * 0.002), 0.0);
			float n = fbm(q * 2.2);
			float cov = smoothstep(0.64 - clouds * 0.3, 0.74 - clouds * 0.26, n);
			// Self-shadowing: sample a little "below" for darker cloud bellies.
			float n2 = fbm(q * 2.2 + vec3(0.06, 0.04, 0.0));
			float shade = clamp((n - n2) * 6.0 + 0.6, 0.0, 1.0);
			vec3 cc = mix(cloud_shade, cloud_col, shade);
			if (LIGHT0_ENABLED) {
				float toward = max(dot(d, LIGHT0_DIRECTION), 0.0);
				cc += LIGHT0_COLOR * pow(toward, 8.0) * 0.4;
			}
			float fade = smoothstep(0.0, 0.18, d.y);
			col = mix(col, cc, cov * fade * 0.95);
		}
		// Sun / moon disc.
		if (LIGHT0_ENABLED && sun_size > 0.0) {
			float sd = dot(d, LIGHT0_DIRECTION);
			float disc = smoothstep(cos(sun_size), cos(sun_size * 0.8), sd);
			col += LIGHT0_COLOR * (disc * 3.0 + pow(max(sd, 0.0), 300.0) * 0.6);
		}
		// Ringed planet.
		if (planet > 0.0) {
			vec3 pd = normalize(pl_dir);
			vec3 pu = normalize(cross(pd, vec3(0.0, 1.0, 0.0)));
			vec3 pv = cross(pu, pd);
			vec3 rel = d - pd * dot(d, pd);
			vec2 p = vec2(dot(rel, pu), dot(rel, pv)) / pl_size;
			float r = length(p);
			if (dot(d, pd) > 0.0) {
				// Tilted rings drawn behind, then the body, then rings in front.
				vec2 rp = vec2(p.x * 0.95 + p.y * 0.3, (p.y - p.x * 0.3) * 3.6);
				float rr = length(rp);
				float ring = smoothstep(1.35, 1.4, rr) * smoothstep(2.3, 2.2, rr) * (0.55 + 0.45 * sin(rr * 40.0));
				vec3 ring_col = mix(pl_col, vec3(0.95, 0.9, 0.8), 0.5) * ring;
				if (rp.y > 0.0) col = mix(col, ring_col, ring * 0.85);
				if (r < 1.0) {
					float bands = sin(p.y * 14.0 + fbm(vec3(p * 3.0, 1.0)) * 4.0);
					vec3 body = mix(pl_col, pl_col * 0.55 + vec3(0.1, 0.05, 0.1), 0.5 + 0.5 * bands);
					float lit = clamp(dot(normalize(vec3(p, sqrt(max(1.0 - r * r, 0.0)))), normalize(vec3(-0.6, 0.4, 0.7))), 0.0, 1.0);
					col = body * (0.12 + lit * 1.1);
				}
				if (rp.y <= 0.0) col = mix(col, ring_col, ring * 0.85);
				col += pl_col * 0.25 * smoothstep(1.25, 1.0, r) * step(1.0, r);
			}
		}
		// Black hole (Interstellar-style): shadow, photon ring, edge-on disk in
		// front, and the lensed far side of the disk wrapped over and under.
		if (blackhole > 0.0 && dot(d, normalize(bh_dir)) > 0.0) {
			vec2 u = bh_uv;
			float r = bh_r;
			float ang = atan(u.y, u.x);
			// Far side of the disk, bent over the top (primary image) and a thin
			// secondary image tucked under the shadow.
			float upper = smoothstep(-0.25, 0.45, u.y / max(r, 0.001));
			float rd_top = 1.38 + max(r - 1.06, 0.0) * 2.6;
			float lensed = disk_emit(rd_top, ang, -u.x / max(r, 0.001)) * smoothstep(1.04, 1.12, r) * smoothstep(3.2, 1.9, r) * mix(0.2, 1.25, upper);
			float under = disk_emit(1.6 + max(r - 1.1, 0.0) * 9.0, ang + 1.0, -u.x / max(r, 0.001)) * exp(-pow((r - 1.15) / 0.06, 2.0)) * (1.0 - upper) * 1.2;
			// The disk itself, seen almost edge-on (inclination ~6 degrees).
			float incl = 0.13;
			float rd = sqrt(u.x * u.x + pow(u.y / incl, 2.0));
			float face = disk_emit(rd, atan(u.y / incl, u.x), -u.x / max(rd, 0.001));
			float split = smoothstep(-0.015, 0.015, u.y);
			float back = face * split;
			float front = face * (1.0 - split);
			col = col * smoothstep(1.0, 2.0, r) + temp_col(lensed + under + back);
			// Photon ring.
			col += vec3(1.0, 0.93, 0.8) * exp(-pow((r - 1.035) / 0.03, 2.0)) * 2.8;
			// Shadow.
			col = mix(col, vec3(0.0), smoothstep(1.02, 0.98, r));
			// Near half of the disk passes in front of the shadow.
			col += temp_col(front);
			// Soft glow haze around everything.
			col += vec3(1.0, 0.5, 0.18) * exp(-max(r - 1.0, 0.0) * 1.1) * 0.12;
		}
		if (d.y < -0.02) {
			col = mix(hor_col * 0.8, ground_col, smoothstep(-0.02, -0.3, d.y));
		}
		COLOR = col;
	}
}
"""

static var _cache := {}

static func shader_mat(code: String, params: Dictionary = {}) -> ShaderMaterial:
	if not _cache.has(code):
		var s := Shader.new()
		s.code = code
		_cache[code] = s
	var m := ShaderMaterial.new()
	m.shader = _cache[code]
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m

static func flat(c: Color, emission: float = 0.0, rough: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m
