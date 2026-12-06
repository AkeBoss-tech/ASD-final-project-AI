class_name SkidMarks
extends MultiMeshInstance3D
## One shared ring buffer of tyre marks for every car (single draw call).

const MAX := 2400
var _next := 0

static var current: SkidMarks

func _ready() -> void:
	current = self
	var q := QuadMesh.new()
	q.size = Vector2(0.32, 1.0)
	q.orientation = PlaneMesh.FACE_Y
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.03, 0.03, 0.03, 0.5)
	m.vertex_color_use_as_albedo = true
	m.render_priority = -1
	q.material = m
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = q
	multimesh.instance_count = MAX
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true

func _exit_tree() -> void:
	if current == self:
		current = null

## Lay a mark segment from a to b (world space) on a surface with normal n.
func add(a: Vector3, b: Vector3, n: Vector3, strength: float) -> void:
	var len := a.distance_to(b)
	if len < 0.05 or len > 3.0:
		return
	var fwd := (b - a) / len
	var right := fwd.cross(n).normalized()
	var basis := Basis(right, n, -fwd).scaled(Vector3(1, 1, len))
	var xf := Transform3D(basis, (a + b) * 0.5 + n * 0.03)
	multimesh.set_instance_transform(_next, xf)
	multimesh.set_instance_color(_next, Color(1, 1, 1, clampf(strength, 0.15, 1.0)))
	_next = (_next + 1) % MAX
	multimesh.visible_instance_count = maxi(multimesh.visible_instance_count, mini(_next if _next > 0 else MAX, MAX))
