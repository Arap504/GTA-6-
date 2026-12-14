extends SceneTree
## Renders every vehicle model in a line-up (and a few close-ups) to PNG for visual checks.
## xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --resolution 1600x900 -s tests/vehicle_shot.gd -- out=dir [ids=a,b] [hour=10]

var out := "user://vshots"
var ids: PackedStringArray = []
var frame := 0
var shots: Array = []
var cam: Camera3D
var hour := 11.0
var nodes := {}
var top := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("ids="):
			ids = a.substr(4).split(",")
		elif a.begins_with("hour="):
			hour = float(a.substr(5))
		elif a == "top":
			top = true
	if ids.is_empty():
		ids = VehicleSpecs.ids()
	DirAccess.make_dir_recursive_absolute(out)
	var root := Node3D.new()
	get_root().add_child(root)
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.25, 0.45, 0.8)
	sm.sky_horizon_color = Color(0.7, 0.78, 0.88)
	sm.ground_horizon_color = Color(0.5, 0.5, 0.5)
	sm.ground_bottom_color = Color(0.25, 0.25, 0.25)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-38.0), deg_to_rad(-35.0), 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.3
	root.add_child(sun)
	RenderingServer.global_shader_parameter_set("night", 0.0 if hour > 7.0 and hour < 18.5 else 1.0)
	RenderingServer.global_shader_parameter_set("wetness", 0.0)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.32, 0.32, 0.33)
	gmat.roughness = 0.85
	ground.material_override = gmat
	root.add_child(ground)
	cam = Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	cam.make_current()
	var x := 0.0
	var t0 := Time.get_ticks_msec()
	for i in ids.size():
		var id := ids[i]
		var tb := Time.get_ticks_msec()
		var m := VehicleMesh.get_model(id)
		var spec := VehicleSpecs.get_spec(id)
		var w: float = spec["W"]
		x += w * 0.5 + 0.8
		var n := _instance(m, spec, i)
		var y := 0.0
		if int(spec["body"]) == VehicleSpecs.Body.BOAT:
			y = 0.45
		n.position = Vector3(x, y, 0)
		root.add_child(n)
		nodes[id] = n
		var vc := 0
		for si in m.body.get_surface_count():
			vc += m.body.surface_get_array_len(si)
		print("%s built in %d ms, body verts %d, doors %d" % [id, Time.get_ticks_msec() - tb, vc, m.doors.size()])
		x += w * 0.5 + 0.8
	print("all models ms ", Time.get_ticks_msec() - t0)
	# shots: overview front 3/4, then per-vehicle close-ups
	var mid := x * 0.5
	shots.append([Vector3(mid - 6.0, 5.5, -16.0), Vector3(mid, 0.8, 0), "lineup_front"])
	shots.append([Vector3(mid + 6.0, 5.0, 16.0), Vector3(mid, 0.8, 0), "lineup_rear"])
	for id in ids:
		var n: Node3D = nodes[id]
		var sp := VehicleSpecs.get_spec(id)
		var L: float = sp["L"]
		var d := L * 0.9 + 2.2
		shots.append([n.position + Vector3(-d * 0.62, 1.5, -d * 0.78), n.position + Vector3(0, 0.75, 0), id + "_f"])
		shots.append([n.position + Vector3(d * 0.7, 1.7, d * 0.7), n.position + Vector3(0, 0.75, 0), id + "_r"])
		if top:
			shots.append([n.position + Vector3(-d * 0.35, d * 0.9, -d * 0.45), n.position + Vector3(0, 0.6, 0), id + "_t"])


func _instance(m: VehicleMesh.Model, spec: Dictionary, i: int) -> Node3D:
	var root := Node3D.new()
	var col: Color = spec.get("paint", VehicleSpecs.COLORS[(i * 5 + 2) % VehicleSpecs.COLORS.size()])
	var col2: Color = spec.get("paint2", Color(0.92, 0.92, 0.93))
	var parts: Array[MeshInstance3D] = []
	var body := MeshInstance3D.new()
	body.mesh = m.body
	root.add_child(body)
	parts.append(body)
	for k in m.doors.size():
		var dm: Dictionary = m.doors[k]
		var mi := MeshInstance3D.new()
		mi.mesh = dm["mesh"]
		var hinge: Vector3 = dm["hinge"]
		var open := 0.0
		if k == 0 and i % 3 == 0:
			open = dm["open"]
		mi.transform = Transform3D(Basis(), hinge) * Transform3D(Basis(Vector3.UP, open), Vector3.ZERO) * Transform3D(Basis(), -hinge)
		root.add_child(mi)
		parts.append(mi)
	if m.steer_mesh:
		var st := MeshInstance3D.new()
		st.mesh = m.steer_mesh
		st.transform = m.steer_xf
		root.add_child(st)
		parts.append(st)
	for w: Dictionary in m.wheels:
		var wm := MeshInstance3D.new()
		wm.mesh = m.wheel_mesh_rear if w["rear"] else m.wheel_mesh
		wm.position = w["pos"]
		if int(w["side"]) < 0:
			wm.rotation.y = PI
		elif int(w["side"]) == 0:
			wm.rotation.y = PI * 0.5
		root.add_child(wm)
		parts.append(wm)
	for p in parts:
		for s in p.mesh.get_surface_count():
			var nm := (p.mesh as ArrayMesh).surface_get_name(s)
			p.set_surface_override_material(s, m.mat_glass if nm == "glass" else m.mat_body)
		p.set_instance_shader_parameter("paint_col", col)
		p.set_instance_shader_parameter("paint2_col", col2)
		p.set_instance_shader_parameter("misc", Vector4(0.0, 0.0, 1.0, 1.0))
		p.set_instance_shader_parameter("lights", Vector4(1.0 if hour < 7.0 or hour > 18.5 else 0.0, 0.0, 0.0, 0.0))
	return root


func _process(_d: float) -> bool:
	frame += 1
	if frame < 5:
		return false
	var k := (frame - 5) / 3
	var sub := (frame - 5) % 3
	if k >= shots.size():
		return true
	var s: Array = shots[k]
	if sub == 0:
		cam.look_at_from_position(s[0], s[1], Vector3.UP)
	elif sub == 2:
		var img := get_root().get_texture().get_image()
		img.save_png("%s/%s.png" % [out, s[2]])
	return false
