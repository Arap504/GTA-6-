class_name LoadingStage
extends SubViewportContainer
## The 3D loading screen: a stretch of Solmare Bay's boulevard built in its own small World3D:
## blocks of buildings with lit windows and shop fronts, neon signs, palms, street lights, traffic
## driving both ways, people walking the sidewalks, a hero vehicle with its owner, and a different
## cinematic shot per card (sunset, neon night, dawn, a helicopter flying over the city).
## Rendered at reduced resolution and only while the loading screen is up.

# per card: hero vehicle, paint, sky top / horizon / ground, neon A / B, sun colour, sun energy, night
const CARDS := [
	["velo", Color(0.85, 0.22, 0.1), Color(0.22, 0.1, 0.36), Color(1.0, 0.5, 0.32), Color(0.12, 0.06, 0.1),
		Color(1.0, 0.35, 0.6), Color(1.0, 0.6, 0.2), Color(1.0, 0.62, 0.42), 1.5, 0.45],
	["kestrel", Color(0.92, 0.92, 0.95), Color(0.02, 0.02, 0.07), Color(0.2, 0.08, 0.3), Color(0.02, 0.02, 0.04),
		Color(1.0, 0.15, 0.65), Color(0.15, 0.8, 1.0), Color(0.55, 0.6, 1.0), 0.25, 1.0],
	["ridge", Color(0.25, 0.4, 0.28), Color(0.45, 0.62, 0.74), Color(1.0, 0.86, 0.64), Color(0.14, 0.16, 0.12),
		Color(1.0, 0.8, 0.45), Color(0.6, 1.0, 0.7), Color(1.0, 0.9, 0.75), 2.0, 0.05],
	["vireo", Color(0.1, 0.12, 0.16), Color(0.08, 0.12, 0.3), Color(0.98, 0.58, 0.36), Color(0.06, 0.06, 0.1),
		Color(0.3, 0.6, 1.0), Color(1.0, 0.4, 0.3), Color(1.0, 0.6, 0.4), 1.2, 0.6],
]
const TRAFFIC := ["vantor", "pico", "terra", "cab", "velo", "police", "cargo", "bus", "ridge", "kestrel"]
const SPAN := 220.0            # traffic wraps around +-SPAN on x

var vp: SubViewport
var cam: Camera3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var city_mat: ShaderMaterial
var ground_mat: ShaderMaterial
var lamp_mat: StandardMaterial3D
var rim_a: OmniLight3D
var rim_b: OmniLight3D
var _street_lights: Array[OmniLight3D] = []
var _hero: Node3D
var _spins: Array = []          # [MeshInstance3D, axis, speed]
var _person: CharModel
var _cars: Array = []           # [Node3D, speed m/s (signed)]
var _walkers: Array = []        # [CharModel, speed]
var _todo: Array[String] = []   # traffic models still to build (one per frame)
var _len := 4.5
var _t := 0.0
var _card := -1
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_rng.seed = 1977
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.scaling_3d_scale = 0.8
	add_child(vp)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_density = 0.004
	env.fog_sky_affect = 0.0
	we.environment = env
	vp.add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 70.0
	sun.rotation = Vector3(deg_to_rad(-24.0), deg_to_rad(-120.0), 0.0)
	vp.add_child(sun)
	cam = Camera3D.new()
	cam.fov = 45.0
	cam.near = 0.2
	cam.far = 900.0
	cam.current = true
	vp.add_child(cam)
	_build_city()
	_todo.assign(TRAFFIC)


# ================================================================== the city
static func _junction_d(x: float) -> float:
	return absf(fposmod(x + 60.0, 120.0) - 60.0)


func _build_city() -> void:
	# ground: boulevard, cross streets, sidewalks
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1200, 1200)
	g.mesh = pm
	ground_mat = ShaderMaterial.new()
	ground_mat.shader = load("res://src/shaders/stage_ground.gdshader")
	g.material_override = ground_mat
	vp.add_child(g)
	# buildings: three rows on each side of the boulevard, one MultiMesh
	city_mat = ShaderMaterial.new()
	city_mat.shader = load("res://src/shaders/stage_city.gdshader")
	var xfs: Array[Transform3D] = []
	var cols: Array[Color] = []
	var palette := [Color(0.82, 0.78, 0.7), Color(0.9, 0.86, 0.78), Color(0.62, 0.66, 0.7), Color(0.85, 0.7, 0.6),
		Color(0.55, 0.6, 0.66), Color(0.95, 0.93, 0.88), Color(0.78, 0.62, 0.55), Color(0.4, 0.45, 0.5)]
	var signs: Array[Transform3D] = []
	var sign_cols: Array[Color] = []
	for side: float in [-1.0, 1.0]:
		for row in 3:
			var x := -480.0
			while x < 480.0:
				var w := _rng.randf_range(12.0, 26.0)
				if _junction_d(x + w * 0.5) < 12.0 + w * 0.5:
					x += 4.0
					continue
				var depth := _rng.randf_range(14.0, 26.0)
				var z0 := 12.0 + row * 34.0
				var h := _rng.randf_range(7.0, 22.0) + row * _rng.randf_range(8.0, 30.0)
				if _rng.randf() < 0.12 + row * 0.12:
					h *= _rng.randf_range(1.8, 3.2)
				var c := Vector3(x + w * 0.5, h * 0.5, side * (z0 + depth * 0.5))
				xfs.append(Transform3D(Basis.from_scale(Vector3(w - 1.0, h, depth)), c))
				var pc: Color = palette[_rng.randi() % palette.size()]
				pc.a = _rng.randf()
				cols.append(pc)
				if row == 0 and _rng.randf() < 0.55:
					# a neon sign over the shop front, facing the street
					var sw := _rng.randf_range(3.0, 7.0)
					var sp := Vector3(x + w * 0.5 + _rng.randf_range(-w * 0.2, w * 0.2), _rng.randf_range(4.0, 6.5), side * (z0 - 0.15))
					var b := Basis(Vector3.UP, 0.0 if side < 0.0 else PI).scaled(Vector3(sw, _rng.randf_range(0.8, 1.4), 1.0))
					signs.append(Transform3D(b, sp))
					sign_cols.append(Color.from_hsv(_rng.randf(), 0.8, 1.0))
				x += w + _rng.randf_range(0.0, 3.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = city_mat
	vp.add_child(mmi)
	# neon signs
	var nmm := MultiMesh.new()
	nmm.transform_format = MultiMesh.TRANSFORM_3D
	nmm.use_colors = true
	nmm.mesh = QuadMesh.new()
	nmm.instance_count = signs.size()
	for i in signs.size():
		nmm.set_instance_transform(i, signs[i])
		nmm.set_instance_color(i, sign_cols[i])
	var nm := StandardMaterial3D.new()
	nm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	nm.vertex_color_use_as_albedo = true
	nm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var nmi := MultiMeshInstance3D.new()
	nmi.multimesh = nmm
	nmi.material_override = nm
	vp.add_child(nmi)
	# palms and street lights along both kerbs
	var trunks: Array[Transform3D] = []
	var fronds: Array[Transform3D] = []
	var poles: Array[Transform3D] = []
	var heads: Array[Transform3D] = []
	var k2 := 0
	var x2 := -472.0
	while x2 < 472.0:
		k2 += 1
		if _junction_d(x2) > 12.0:
			for side: float in [-1.0, 1.0]:
				var base := Vector3(x2 + side * 4.0, 0.0, side * 8.6)
				if k2 % 2 == 0:
					var ph := _rng.randf_range(6.5, 9.5)
					var lean := _rng.randf_range(-0.12, 0.12)
					var tb := Basis(Vector3.FORWARD, lean).scaled(Vector3(0.32, ph, 0.32))
					trunks.append(Transform3D(tb, base + Vector3(-sin(lean) * ph * 0.5, ph * 0.5, 0)))
					var top := base + Vector3(-sin(lean) * ph, ph, 0)
					for k in 7:
						var yaw := k * TAU / 7.0 + _rng.randf() * 0.4
						var fb := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, deg_to_rad(-28.0 - _rng.randf() * 15.0))
						fronds.append(Transform3D(fb.scaled(Vector3(0.55, 0.06, 3.0)), top + fb * Vector3(0, 0, -1.4)))
				else:
					poles.append(Transform3D(Basis.from_scale(Vector3(0.18, 7.0, 0.18)), base + Vector3(0, 3.5, 0)))
					heads.append(Transform3D(Basis.from_scale(Vector3(1.4, 0.2, 0.5)), base + Vector3(0, 7.0, -side * 0.6)))
		x2 += 16.0
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.36, 0.28, 0.2)
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color(0.2, 0.42, 0.18)
	leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.2, 0.21, 0.23)
	metal.metallic = 0.6
	lamp_mat = StandardMaterial3D.new()
	lamp_mat.emission_enabled = true
	lamp_mat.albedo_color = Color(1.0, 0.85, 0.6)
	lamp_mat.emission = Color(1.0, 0.8, 0.55)
	var cyl := CylinderMesh.new()
	cyl.radial_segments = 8
	cyl.height = 1.0
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.6
	_mm(trunks, cyl, bark)
	_mm(fronds, BoxMesh.new(), leaf)
	_mm(poles, cyl, metal)
	_mm(heads, BoxMesh.new(), lamp_mat)
	# a few warm lights along the street, and coloured rim lights for the hero
	for i in 4:
		var l := OmniLight3D.new()
		l.position = Vector3(-60.0 + i * 40.0, 6.0, 8.0 * (1.0 if i % 2 == 0 else -1.0))
		l.light_color = Color(1.0, 0.75, 0.5)
		l.omni_range = 18.0
		vp.add_child(l)
		_street_lights.append(l)
	rim_a = OmniLight3D.new()
	rim_a.omni_range = 12.0
	vp.add_child(rim_a)
	rim_b = OmniLight3D.new()
	rim_b.omni_range = 12.0
	vp.add_child(rim_b)
	# people on the sidewalks
	for i in 10:
		var m := CharModel.new()
		vp.add_child(m)
		m.setup(CharModel.random_look(4000 + i * 31))
		var side := -1.0 if i % 2 == 0 else 1.0
		var dir := 1.0 if _rng.randf() < 0.5 else -1.0
		m.position = Vector3(_rng.randf_range(-60.0, 60.0), 0.05, side * _rng.randf_range(8.0, 10.5))
		m.rotation.y = -PI * 0.5 if dir > 0.0 else PI * 0.5
		m.play("walk", 0.0)
		_walkers.append([m, dir * _rng.randf_range(1.1, 1.6)])


func _mm(xfs: Array[Transform3D], mesh: Mesh, mat: Material) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	vp.add_child(mi)


func _add_traffic(id: String) -> void:
	var m := VehicleMesh.get_model(id)
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = m.proxy_w
	body.position.y = -m.proxy_w.get_aabb().position.y
	var paint := Color.from_hsv(_rng.randf(), _rng.randf_range(0.1, 0.8), _rng.randf_range(0.2, 0.95))
	body.set_instance_shader_parameter("paint_col", paint)
	root.add_child(body)
	vp.add_child(root)
	var dir := 1.0 if _cars.size() % 2 == 0 else -1.0
	var lane := 1.8 + (3.4 if _rng.randf() < 0.4 else 0.0)
	root.position = Vector3(_rng.randf_range(-SPAN, SPAN), 0.0, -lane if dir > 0.0 else lane)
	root.rotation.y = -PI * 0.5 if dir > 0.0 else PI * 0.5
	_cars.append([root, dir * _rng.randf_range(9.0, 15.0)])


## Shows card i: its hero vehicle, sky, lights and shot.
func set_card(i: int) -> void:
	_card = i % CARDS.size()
	_t = 0.0
	var c: Array = CARDS[_card]
	var night := float(c[9])
	sky_mat.sky_top_color = c[2]
	sky_mat.sky_horizon_color = c[3]
	sky_mat.ground_horizon_color = (c[3] as Color).darkened(0.4)
	sky_mat.ground_bottom_color = c[4]
	env.fog_light_color = (c[3] as Color).darkened(0.35)
	env.ambient_light_energy = lerpf(0.9, 0.45, night)
	sun.light_color = c[7]
	sun.light_energy = float(c[8])
	city_mat.set_shader_parameter("night", night)
	ground_mat.set_shader_parameter("night", night)
	lamp_mat.emission_energy_multiplier = 0.3 + night * 4.0
	for l in _street_lights:
		l.light_energy = night * 2.5
	rim_a.light_color = c[5]
	rim_b.light_color = c[6]
	rim_a.light_energy = night * 3.0
	rim_b.light_energy = night * 3.0
	_place_hero(String(c[0]), c[1])


func _place_hero(id: String, paint: Color) -> void:
	if _hero != null:
		_hero.queue_free()
	_spins.clear()
	_hero = Node3D.new()
	vp.add_child(_hero)
	var m := VehicleMesh.get_model(id)
	var body := MeshInstance3D.new()
	body.mesh = m.proxy_w
	body.set_instance_shader_parameter("paint_col", paint)
	body.set_instance_shader_parameter("paint2_col", paint.lightened(0.6))
	body.position.y = -m.proxy_w.get_aabb().position.y
	_hero.add_child(body)
	for sp: Dictionary in m.extra.get("spin", []):
		var mi := MeshInstance3D.new()
		mi.mesh = sp["mesh"]
		mi.position = sp["pos"] + body.position
		_hero.add_child(mi)
		_spins.append([mi, sp.get("axis", Vector3.UP), float(sp.get("speed", 1.0))])
	_len = m.length
	var air := VehicleSpecs.is_aircraft(id)
	# parked at the kerb facing down the boulevard (the helicopter flies over the street)
	_hero.position = Vector3(30.0, 30.0 if air else 0.0, 0.0 if air else 5.3)
	_hero.rotation.y = -PI * 0.5
	if _person == null:
		_person = CharModel.new()
		vp.add_child(_person)
	_person.visible = not air
	if not air:
		_person.setup(CharModel.random_look(randi()))
		_person.position = Vector3(31.2, 0.05, 8.3)
		_person.rotation.y = deg_to_rad(200.0)
		_person.play("phone_talk" if randf() < 0.5 else "idle", 0.0)
	rim_a.position = _hero.position + Vector3(-4.0, 4.0, -3.0)
	rim_b.position = _hero.position + Vector3(5.0, 3.5, 4.0)


func _process(dt: float) -> void:
	if not visible or _card < 0:
		return
	_t += dt
	if not _todo.is_empty():
		_add_traffic(_todo.pop_back())
	for c: Array in _cars:
		var n: Node3D = c[0]
		n.position.x += float(c[1]) * dt
		if absf(n.position.x) > SPAN:
			n.position.x = -signf(n.position.x) * SPAN
	for w: Array in _walkers:
		var m: Node3D = w[0]
		m.position.x += float(w[1]) * dt
		if absf(m.position.x) > 70.0:
			m.position.x = -signf(m.position.x) * 70.0
	for s: Array in _spins:
		(s[0] as Node3D).rotate_object_local(s[1], float(s[2]) * dt * 0.35)
	var hp := _hero.position if _hero != null else Vector3.ZERO
	match _card:
		0:
			# low dolly along the sidewalk past the parked car, sunset down the boulevard
			cam.position = Vector3(hp.x - 14.0 + _t * 1.6, 1.4, 11.5)
			cam.look_at(hp + Vector3(6.0, 1.0, 0), Vector3.UP)
		1:
			# crane shot: rising over the neon street
			var a := 0.5 + _t * 0.04
			cam.position = hp + Vector3(sin(a) * 22.0, 5.0 + _t * 1.2, cos(a) * 22.0)
			cam.look_at(hp + Vector3(0, 1.0, 0), Vector3.UP)
		2:
			# slow orbit around the pickup at street level
			var a2 := 2.2 + _t * 0.08
			cam.position = hp + Vector3(sin(a2) * 9.5, 1.8, cos(a2) * 9.5)
			cam.look_at(hp + Vector3(0, 0.8, 0), Vector3.UP)
		_:
			# the helicopter cruising down the boulevard, camera alongside
			_hero.position.x = -40.0 + _t * 9.0
			_hero.position.y = 30.0 + sin(_t * 0.6) * 1.5
			cam.position = _hero.position + Vector3(-12.0, 3.0, 16.0)
			cam.look_at(_hero.position + Vector3(4.0, -3.0, 0), Vector3.UP)
