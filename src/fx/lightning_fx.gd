class_name LightningFx
extends MeshInstance3D
## A lightning bolt from the cloud base to the ground: a jagged main channel with a few
## branches, built once per strike as camera-facing ribbons (core + soft glow) and flickered
## through `energy` for a fraction of a second. WorldEnv drives the sky/ambient flash with the
## same envelope (see level()).

# flicker: [time from strike (s), brightness] key points, linear in between
const ENVELOPE := [[0.0, 0.0], [0.02, 1.0], [0.08, 0.85], [0.1, 0.15], [0.15, 0.2], [0.17, 1.0],
	[0.26, 0.7], [0.3, 0.25], [0.36, 0.6], [0.5, 0.0]]

var _mat: ShaderMaterial
var _t := 10.0
var _scale := 1.0
var dir := Vector3.UP        # towards the strike from the camera (for the sky flash)
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform float energy = 0.0;
void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float core = COLOR.a > 0.5 ? smoothstep(1.0, 0.3, x) : pow(1.0 - x, 2.0) * 0.22;
	ALBEDO = COLOR.rgb * core * energy;
}
"""
	_mat.shader = sh
	visible = false


## Envelope value at time t after the strike.
static func envelope(t: float) -> float:
	if t <= 0.0 or t >= ENVELOPE[ENVELOPE.size() - 1][0]:
		return 0.0
	for i in range(1, ENVELOPE.size()):
		var b: Array = ENVELOPE[i]
		if t <= b[0]:
			var a: Array = ENVELOPE[i - 1]
			return lerpf(a[1], b[1], (t - a[0]) / (b[0] - a[0]))
	return 0.0


## Current flash level 0..1 (already scaled by how close the strike was).
func level() -> float:
	return envelope(_t) * _scale


func strike(cam: Camera3D, distance: float, city: CityData) -> void:
	var cp := cam.global_position
	var fwd := -cam.global_basis.z
	var yaw := atan2(fwd.x, fwd.z) + _rng.randf_range(-1.0, 1.0)
	var hd := Vector3(sin(yaw), 0.0, cos(yaw))
	var g := cp + hd * distance
	g.y = maxf(city.height_at(g.x, g.z), 0.0) if city else 0.0
	var top := g + Vector3(_rng.randf_range(-120.0, 120.0), _rng.randf_range(480.0, 720.0), _rng.randf_range(-120.0, 120.0))
	top.y = maxf(top.y, cp.y + 300.0)
	dir = ((g + top) * 0.5 - cp).normalized()
	_scale = clampf(1.5 - distance / 2000.0, 0.35, 1.0)
	_t = 0.0
	mesh = _build(cp, top, g, distance)
	visible = true


func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	var e := envelope(_t)
	_mat.set_shader_parameter("energy", e * 4.0)
	if _t > 0.6:
		visible = false
		mesh = null


func _build(cp: Vector3, top: Vector3, ground: Vector3, distance: float) -> ArrayMesh:
	var main := _channel(top, ground, 7, 0.22)
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var w := maxf(2.5, distance * 0.0028)
	var c_core := Color(0.92, 0.95, 1.0, 1.0)
	var c_glow := Color(0.55, 0.62, 1.0, 0.0)
	_ribbon(main, cp, w, c_core, v, uv, col)
	_ribbon(main, cp, w * 9.0, c_glow, v, uv, col)
	# branches: start on the main channel, head down and away for part of the remaining drop
	for b in _rng.randi_range(2, 4):
		var k := _rng.randi_range(int(main.size() * 0.15), int(main.size() * 0.6))
		var s := main[k]
		var drop := (s.y - ground.y) * _rng.randf_range(0.25, 0.5)
		var away := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized() * drop * _rng.randf_range(0.4, 0.9)
		var br := _channel(s, s + away - Vector3(0.0, drop, 0.0), 5, 0.28)
		_ribbon(br, cp, w * 0.55, c_core, v, uv, col)
		_ribbon(br, cp, w * 4.0, c_glow, v, uv, col)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = col
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, _mat)
	return m


## Jagged path a -> b by midpoint displacement (`levels` subdivisions).
func _channel(a: Vector3, b: Vector3, levels: int, rough: float) -> PackedVector3Array:
	var pts := PackedVector3Array([a, b])
	for l in levels:
		var nxt := PackedVector3Array()
		for i in pts.size() - 1:
			var p := pts[i]
			var q := pts[i + 1]
			var seg := p.distance_to(q)
			var m := (p + q) * 0.5
			m += Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.3, 0.3), _rng.randf_range(-1.0, 1.0)) * seg * rough
			nxt.append(p)
			nxt.append(m)
		nxt.append(pts[pts.size() - 1])
		pts = nxt
	return pts


## Camera-facing triangle strip along `pts`, written as separate triangles.
func _ribbon(pts: PackedVector3Array, cp: Vector3, w: float, c: Color, v: PackedVector3Array, uv: PackedVector2Array, col: PackedColorArray) -> void:
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var d := (b - a).normalized()
		var s := d.cross((a - cp).normalized()).normalized() * w * 0.5
		var taper := 1.0 - 0.5 * float(i) / pts.size()
		var s2 := s * taper
		v.append_array(PackedVector3Array([a - s2, a + s2, b + s2, a - s2, b + s2, b - s2]))
		uv.append_array(PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]))
		for k in 6:
			col.append(c)
