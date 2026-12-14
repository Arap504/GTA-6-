extends SceneTree
## Renders a line-up of procedural characters in different animations (visual check).
## xvfb-run godot -s tests/char_shot.gd -- out=path.png

var frames := 0
var out := "user://chars.png"
var models: Array = []

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
	Mats.init()
	var root3d := Node3D.new()
	root.add_child(root3d)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.62, 0.7)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.75)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new()
	we.environment = env
	root3d.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -30, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.3
	root3d.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.5, 0.5, 0.48)
	ground.material_override = gm
	root3d.add_child(ground)
	var clips := ["idle", "walk", "jog", "run", "phone_talk", "wave", "sit", "talk", "phone_text", "hands_up"]
	for i in clips.size():
		var m := CharModel.new()
		root3d.add_child(m)
		m.setup(CharModel.random_look(100 + i * 7))
		m.position = Vector3((i - (clips.size() - 1) * 0.5) * 0.9, 0, 0)
		m.rotation.y = PI + 0.5 if i % 2 == 0 else PI - 0.3
		m.play(clips[i], 0.0)
		m.anim.seek(0.3, true)
		models.append(m)
	var cam := Camera3D.new()
	root3d.add_child(cam)
	cam.position = Vector3(0, 1.3, 6.2)
	cam.rotation_degrees = Vector3(-6, 0, 0)
	cam.fov = 55
	cam.make_current()

func _process(_d: float) -> bool:
	frames += 1
	if frames == 3:
		for m in models:
			m.anim.pause()
	if frames == 12:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(out)
		printerr("saved ", out)
		return true
	return false
