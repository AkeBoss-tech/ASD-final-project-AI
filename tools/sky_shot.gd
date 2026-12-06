extends SceneTree
## Renders the Harbor Nights sky looking at the black hole -> PNG.
var frames := 0
var out := "/private/tmp/claude-501/s/130889824270/scratchpad/bh.png"
func _init() -> void:
	var root3 := Node3D.new()
	get_root().add_child(root3)
	var def := TrackDefs.get_track("harbor_nights")
	var es := TrackBuilder.make_environment(TrackDefs.theme_of(def), 2, def)
	var we := WorldEnvironment.new()
	we.environment = es[0]
	root3.add_child(we)
	root3.add_child(es[1])
	var cam := Camera3D.new()
	cam.fov = 55
	root3.add_child(cam)
	var mat: ShaderMaterial = (es[0] as Environment).sky.sky_material
	var d := Vector3(0.45, 0.32, -0.83)
	mat = mat
	cam.look_at_from_position(Vector3.ZERO, d.normalized() + Vector3(0, -0.12, 0), Vector3.UP)
	cam.current = true
func _process(_d: float) -> bool:
	frames += 1
	if frames == 12:
		get_root().get_texture().get_image().save_png(out)
		return true
	return false
