class_name LoadingStage
extends SubViewportContainer
## The 3D loading screen: one of the game's own vehicles on a slowly turning platform, with a
## character beside it, on a glossy floor under a coloured sky, neon light bars and a skyline
## silhouette behind, filmed by a slow cinematic camera. Lives in its own small World3D, rendered
## at reduced resolution, and only while the loading screen is up.

# per card: vehicle, paint, sky top / horizon / ground, neon colour A / B, sun colour, sun energy, glow
const CARDS := [
	["velo", Color(0.85, 0.22, 0.1), Color(0.22, 0.1, 0.36), Color(1.0, 0.5, 0.32), Color(0.12, 0.06, 0.1),
		Color(1.0, 0.45, 0.25), Color(1.0, 0.25, 0.55), Color(1.0, 0.72, 0.5), 1.6, 0.6],
	["kestrel", Color(0.92, 0.92, 0.95), Color(0.02, 0.02, 0.07), Color(0.22, 0.06, 0.3), Color(0.02, 0.02, 0.04),
		Color(1.0, 0.15, 0.65), Color(0.15, 0.8, 1.0), Color(0.75, 0.75, 1.0), 1.0, 1.2],
	["ridge", Color(0.25, 0.4, 0.28), Color(0.5, 0.66, 0.74), Color(1.0, 0.86, 0.64), Color(0.14, 0.16, 0.12),
		Color(1.0, 0.8, 0.45), Color(0.6, 1.0, 0.7), Color(1.0, 0.88, 0.7), 1.8, 0.35],
	["vireo", Color(0.1, 0.12, 0.16), Color(0.08, 0.12, 0.3), Color(0.98, 0.58, 0.36), Color(0.06, 0.06, 0.1),
		Color(1.0, 0.6, 0.2), Color(0.3, 0.6, 1.0), Color(1.0, 0.65, 0.45), 1.3, 0.7],
]

var vp: SubViewport
var cam: Camera3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var turntable: Node3D
var ring_mat: StandardMaterial3D
var neon_a: StandardMaterial3D
var neon_b: StandardMaterial3D
var rim_a: OmniLight3D
var rim_b: OmniLight3D
var _car: Node3D
var _spins: Array = []          # [MeshInstance3D, axis, speed]
var _person: CharModel
var _len := 4.5
var _t := 0.0
var _card := -1


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.scaling_3d_scale = 0.8
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sun_angle_max = 30.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_density = 0.0035
	env.fog_sky_affect = 0.0
	we.environment = env
	vp.add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 30.0
	sun.rotation = Vector3(deg_to_rad(-28.0), deg_to_rad(-140.0), 0.0)
	vp.add_child(sun)
	cam = Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.1
	cam.far = 600.0
	cam.current = true
	vp.add_child(cam)
	_build_set()


func _build_set() -> void:
	# glossy floor that mirrors the sky
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(160, 160)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.05, 0.05, 0.06)
	fm.metallic = 0.45
	fm.roughness = 0.38
	floor_mi.material_override = fm
	vp.add_child(floor_mi)
	# turning platform with a glowing rim
	turntable = Node3D.new()
	vp.add_child(turntable)
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 4.2
	cm.bottom_radius = 4.3
	cm.height = 0.12
	cm.radial_segments = 64
	disc.mesh = cm
	disc.position.y = 0.06
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.08, 0.08, 0.09)
	dm.metallic = 0.85
	dm.roughness = 0.15
	disc.material_override = dm
	vp.add_child(disc)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 4.22
	tm.outer_radius = 4.32
	tm.rings = 64
	tm.ring_segments = 6
	ring.mesh = tm
	ring.position.y = 0.11
	ring.scale = Vector3(1, 0.5, 1)
	ring_mat = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.emission_enabled = true
	ring.material_override = ring_mat
	vp.add_child(ring)
	# neon light bars standing in an arc behind
	neon_a = _neon_mat()
	neon_b = _neon_mat()
	for i in 9:
		if i == 4:
			continue      # nothing right behind the car: its reflection would sit under it
		var a := deg_to_rad(-70.0 + i * 17.5)
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var h := 3.5 + 2.5 * absf(sin(i * 1.7))
		bm.size = Vector3(0.12, h, 0.12)
		bar.mesh = bm
		bar.position = Vector3(sin(a) * 13.0, h * 0.5, -cos(a) * 13.0)
		bar.material_override = neon_a if i % 2 == 0 else neon_b
		vp.add_child(bar)
	var beam := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(30.0, 0.08, 0.08)
	beam.mesh = bb
	beam.position = Vector3(0, 7.2, -14.0)
	beam.material_override = neon_b
	vp.add_child(beam)
	# skyline silhouette far away, with a few lit windows
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.015, 0.015, 0.025)
	dark.roughness = 0.9
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_color = Color(1.0, 0.85, 0.55)
	for i in 34:
		var a := deg_to_rad(-100.0 + i * 6.0 + rng.randf() * 3.0)
		var r := rng.randf_range(120.0, 160.0)
		var h := rng.randf_range(14.0, 60.0) * (1.6 if rng.randf() < 0.15 else 1.0)
		var w := rng.randf_range(8.0, 16.0)
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, h, w)
		b.mesh = bm
		b.position = Vector3(sin(a) * r, h * 0.5, -cos(a) * r)
		b.rotation.y = -a
		b.material_override = dark
		vp.add_child(b)
		for j in rng.randi_range(2, 6):
			var wm := MeshInstance3D.new()
			var q := QuadMesh.new()
			q.size = Vector2(1.4, 0.9)
			wm.mesh = q
			wm.material_override = lit
			var lp := Vector3(rng.randf_range(-w * 0.4, w * 0.4), rng.randf_range(2.0, h - 1.0), w * 0.5 + 0.05)
			wm.position = b.position + Basis(Vector3.UP, -a) * lp
			wm.rotation.y = -a
			vp.add_child(wm)
	# coloured rim lights
	rim_a = OmniLight3D.new()
	rim_a.position = Vector3(-6.0, 4.5, -5.0)
	rim_a.omni_range = 14.0
	rim_a.light_energy = 2.5
	vp.add_child(rim_a)
	rim_b = OmniLight3D.new()
	rim_b.position = Vector3(6.5, 4.5, -4.0)
	rim_b.omni_range = 14.0
	rim_b.light_energy = 2.5
	vp.add_child(rim_b)


static func _neon_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission_energy_multiplier = 3.0
	return m


## Shows card i: its vehicle, paint, sky and light colours.
func set_card(i: int) -> void:
	_card = i
	var c: Array = CARDS[i % CARDS.size()]
	sky_mat.sky_top_color = c[2]
	sky_mat.sky_horizon_color = c[3]
	sky_mat.ground_horizon_color = (c[3] as Color).darkened(0.4)
	sky_mat.ground_bottom_color = c[4]
	sky_mat.sun_angle_max = 20.0
	env.fog_light_color = (c[3] as Color).darkened(0.3)
	env.glow_intensity = float(c[9]) + 0.3
	sun.light_color = c[7]
	sun.light_energy = float(c[8])
	for m: StandardMaterial3D in [neon_a, ring_mat]:
		m.albedo_color = c[5]
		m.emission = c[5]
	neon_b.albedo_color = c[6]
	neon_b.emission = c[6]
	rim_a.light_color = c[5]
	rim_b.light_color = c[6]
	_place_vehicle(String(c[0]), c[1])


func _place_vehicle(id: String, paint: Color) -> void:
	if _car != null:
		_car.queue_free()
	_spins.clear()
	_car = Node3D.new()
	turntable.add_child(_car)
	var m := VehicleMesh.get_model(id)
	var body := MeshInstance3D.new()
	body.mesh = m.proxy_w
	body.set_instance_shader_parameter("paint_col", paint)
	body.set_instance_shader_parameter("paint2_col", paint.lightened(0.6))
	_car.add_child(body)
	for sp: Dictionary in m.extra.get("spin", []):
		var mi := MeshInstance3D.new()
		mi.mesh = sp["mesh"]
		mi.position = sp["pos"]
		_car.add_child(mi)
		_spins.append([mi, sp.get("axis", Vector3.UP), float(sp.get("speed", 1.0))])
	_len = m.length
	# lift so the wheels (or skids) stand on the platform
	var aabb := m.proxy_w.get_aabb()
	_car.position = Vector3(0, 0.12 - aabb.position.y, 0) - Vector3(m.com.x, 0, 0) * 0.0
	# someone standing next to it
	if _person == null:
		_person = CharModel.new()
		turntable.add_child(_person)
	_person.setup(CharModel.random_look(randi()))
	var side := maxf(m.half_ext.x, 0.9) + 1.1
	_person.position = Vector3(side, 0.12, m.half_ext.z * 0.25)
	_person.rotation.y = deg_to_rad(65.0)
	_person.play("idle" if randf() < 0.5 else "phone_text", 0.0)


func _process(dt: float) -> void:
	if not visible or _card < 0:
		return
	_t += dt
	turntable.rotation.y = _t * 0.22
	for s: Array in _spins:
		(s[0] as Node3D).rotate_object_local(s[1], float(s[2]) * dt * 0.35)
	# slow orbit the other way, low and close, gently rising
	var d := clampf(_len * 1.7, 7.5, 17.0)
	var a := -0.6 + _t * -0.05
	var h := 1.4 + 0.5 * sin(_t * 0.2) + _len * 0.08
	cam.position = Vector3(sin(a) * d, h, cos(a) * d)
	cam.look_at(Vector3(0, 0.4 + _len * 0.04, 0), Vector3.UP)
