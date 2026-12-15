class_name RainFx
extends Node3D
## Falling rain and splashes around the camera. Both are single static meshes whose quads are
## placed and animated in the vertex shader, so rain costs no CPU time per drop and one draw
## call per layer. Drop counts follow the graphics preset; the rain amount culls drops.

const STREAKS := [900, 1700, 2600, 3600]     # LOW .. ULTRA
const SPLASHES := [140, 300, 480, 700]
const BEAM_DROPS := [260, 380, 500, 640]    # extra drops that only show in the headlight beams

var streak_mat: ShaderMaterial
var splash_mat: ShaderMaterial
var beam_mat: ShaderMaterial
var _streaks: MeshInstance3D
var _splashes: MeshInstance3D
var _beam_drops: MeshInstance3D
var _quality := -1
var _last_cam := Vector3.INF
var _cam_vel := Vector3.ZERO


func setup(height_tex: Texture2D) -> void:
	streak_mat = ShaderMaterial.new()
	streak_mat.shader = load("res://src/shaders/rain_streaks.gdshader")
	splash_mat = ShaderMaterial.new()
	splash_mat.shader = load("res://src/shaders/rain_splash.gdshader")
	splash_mat.set_shader_parameter("height_tex", height_tex)
	splash_mat.set_shader_parameter("world_half", CityData.WORLD_HALF)
	beam_mat = ShaderMaterial.new()
	beam_mat.shader = streak_mat.shader
	beam_mat.set_shader_parameter("beam_only", true)
	_streaks = _instance()
	_splashes = _instance()
	_beam_drops = _instance()
	_beam_drops.visible = false
	set_quality(1)
	visible = false


func _instance() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)
	return mi


func set_quality(q: int) -> void:
	if q == _quality:
		return
	_quality = q
	_streaks.mesh = _quads(STREAKS[q], Vector2(-1.0, 0.0), Vector2(1.0, 1.0), 7, streak_mat)
	_splashes.mesh = _quads(SPLASHES[q], Vector2(-1.0, -0.25), Vector2(1.0, 1.0), 11, splash_mat)
	_beam_drops.mesh = _quads(BEAM_DROPS[q], Vector2(-1.0, 0.0), Vector2(1.0, 1.0), 13, beam_mat)


## n quads whose corners are given in VERTEX.xy; CUSTOM0 holds four random numbers per quad.
static func _quads(n: int, lo: Vector2, hi: Vector2, seed: int, mat: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var v := PackedVector3Array()
	var c0 := PackedFloat32Array()
	var idx := PackedInt32Array()
	v.resize(n * 4)
	c0.resize(n * 16)
	idx.resize(n * 6)
	var corners := [Vector3(lo.x, lo.y, 0), Vector3(hi.x, lo.y, 0), Vector3(hi.x, hi.y, 0), Vector3(lo.x, hi.y, 0)]
	for i in n:
		# stratified culling value: whatever the rain amount, the drops left are spread evenly
		var r := [rng.randf(), rng.randf(), rng.randf(), (float(i) + rng.randf()) / n]
		for k in 4:
			v[i * 4 + k] = corners[k]
			for j in 4:
				c0[(i * 4 + k) * 4 + j] = r[j]
		var b := i * 4
		idx[i * 6] = b
		idx[i * 6 + 1] = b + 1
		idx[i * 6 + 2] = b + 2
		idx[i * 6 + 3] = b
		idx[i * 6 + 4] = b + 2
		idx[i * 6 + 5] = b + 3
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_CUSTOM0] = c0
	arr[Mesh.ARRAY_INDEX] = idx
	var fmt := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, fmt)
	mesh.surface_set_material(0, mat)
	# the quads are placed in the shader: never cull the mesh
	mesh.custom_aabb = AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))
	return mesh


## Headlights lighting the drops: lamp positions (world), forward direction, strength (0 = off).
## The beam layer fills a box ahead of the lamps with extra drops that are drawn only where lit.
func set_beams(a: Vector3, b: Vector3, fwd: Vector3, strength: float, cos_half: float) -> void:
	for m: ShaderMaterial in [streak_mat, beam_mat]:
		m.set_shader_parameter("beam_a", Vector4(a.x, a.y, a.z, strength))
		m.set_shader_parameter("beam_b", Vector4(b.x, b.y, b.z, 0.0))
		m.set_shader_parameter("beam_dir", Vector4(fwd.x, fwd.y, fwd.z, cos_half))
	_beam_drops.visible = strength > 0.0
	if strength > 0.0:
		beam_mat.set_shader_parameter("beam_center", (a + b) * 0.5 + Vector3(fwd.x, 0.0, fwd.z).normalized() * 10.0)


## Called every frame by WorldEnv while it rains. `amount` 0..1, `tint` = lit colour of water.
func update(cam: Camera3D, amount: float, wind: Vector3, tint: Color, cockpit: bool, dt: float) -> void:
	var cp := cam.global_position
	if _last_cam == Vector3.INF or cp.distance_to(_last_cam) > 60.0 or dt <= 0.0:
		_cam_vel = Vector3.ZERO
	else:
		var v := (cp - _last_cam) / dt
		_cam_vel = _cam_vel.lerp(v.limit_length(70.0), minf(1.0, dt * 8.0))
	_last_cam = cp
	var vp := cam.get_viewport()
	var h := 720.0
	if vp:
		h = maxf(vp.get_visible_rect().size.y * vp.scaling_3d_scale, 240.0)
	var px := 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / h
	for m: ShaderMaterial in ([streak_mat, beam_mat] if _beam_drops.visible else [streak_mat]):
		m.set_shader_parameter("intensity", clampf(amount * 1.15, 0.0, 1.0))
		m.set_shader_parameter("wind_vel", wind)
		m.set_shader_parameter("cam_vel", _cam_vel)
		m.set_shader_parameter("px_k", px)
		m.set_shader_parameter("near_fade", 2.6 if cockpit else 1.3)
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("opacity", 0.55 + 0.4 * amount)
	splash_mat.set_shader_parameter("intensity", clampf(amount * 1.2 - 0.1, 0.0, 1.0))
	splash_mat.set_shader_parameter("tint", tint * 1.15)
	splash_mat.set_shader_parameter("opacity", 0.5 + 0.3 * amount)
