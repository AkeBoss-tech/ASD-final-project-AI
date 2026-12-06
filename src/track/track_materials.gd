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
render_mode diffuse_lambert, specular_disabled;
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
