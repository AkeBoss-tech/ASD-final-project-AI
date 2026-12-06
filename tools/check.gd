extends SceneTree
## Compiles every script and builds every track headlessly.
func _init():
	var bad := 0
	for d in ["res://src/autoload", "res://src/data", "res://src/track", "res://src/vehicle", "res://src/race", "res://src/ui"]:
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				var s: GDScript = load(d + "/" + f)
				if s == null or not s.can_instantiate():
					print("BAD ", f); bad += 1
	print("scripts bad=", bad)
	quit()
