extends SceneTree
## Compiles every GDScript file with the project's autoloads registered.
## Usage: godot --headless -s tools/check_all.gd

func _initialize() -> void:
	var files: PackedStringArray = []
	for root: String in ["res://src", "res://tests", "res://tools"]:
		_scan(root, files)
	var bad := 0
	for f: String in files:
		var s: Script = ResourceLoader.load(f, "", ResourceLoader.CACHE_MODE_REUSE)
		if s == null or not s.can_instantiate():
			bad += 1
			print("FAILED: ", f)
	print("checked %d scripts, %d failed" % [files.size(), bad])
	quit(1 if bad > 0 else 0)

func _scan(dir: String, out: PackedStringArray) -> void:
	for d: String in DirAccess.get_directories_at(dir):
		_scan(dir.path_join(d), out)
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
