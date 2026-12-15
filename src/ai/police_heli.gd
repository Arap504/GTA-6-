class_name PoliceHeli
extends Node3D
## Police helicopter (three stars and up). A procedural light utility airframe with spinning
## rotors. Flies in from outside the view, circles the suspect low over the streets (climbing over
## towers in its way), leads a fleeing car and lights the suspect up with a searchlight at night.
## Its height gives it a much longer line of sight than the units on the ground.

const MAX_SPEED := 36.0
const ACCEL := 9.0
const ORBIT_R := 36.0
const ALT := 42.0

static var _body_mesh: ArrayMesh
static var _glass_mesh: ArrayMesh
static var _rotor_mesh: ArrayMesh
static var _tail_mesh: ArrayMesh
static var _beam_mat: StandardMaterial3D
static var _beam_mesh: ArrayMesh
static var _strobe_mat: StandardMaterial3D

var police: Node
var city: CityData
var vel := Vector3.ZERO
var leaving := false
var gone := false
var light: SpotLight3D
var _airframe: Node3D
var _rotor: MeshInstance3D
var _tail_rotor: MeshInstance3D
var _beam: MeshInstance3D
var _strobe: MeshInstance3D
var _orbit := 0.0
var _yaw := 0.0
var _roof := 0.0
var _roof_t := 0.0
var _t := 0.0
var _leave_t := 0.0
var _away := Vector3.FORWARD


func setup(p_police: Node, p_city: CityData, at: Vector3) -> void:
	police = p_police
	city = p_city
	position = at
	_orbit = randf() * TAU
	_yaw = randf() * TAU


func _ready() -> void:
	_build_meshes()
	_airframe = Node3D.new()
	add_child(_airframe)
	for m: ArrayMesh in [_body_mesh, _glass_mesh]:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		_airframe.add_child(mi)
	_rotor = MeshInstance3D.new()
	_rotor.mesh = _rotor_mesh
	_rotor.position = Vector3(0, 1.28, 0.15)
	_rotor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_airframe.add_child(_rotor)
	_tail_rotor = MeshInstance3D.new()
	_tail_rotor.mesh = _tail_mesh
	_tail_rotor.position = Vector3(0.2, 0.55, 6.55)
	_tail_rotor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_airframe.add_child(_tail_rotor)
	_strobe = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.18
	sm.radial_segments = 8
	sm.rings = 4
	sm.material = _strobe_mat
	_strobe.mesh = sm
	_strobe.position = Vector3(0, 1.25, 6.45)
	_strobe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_airframe.add_child(_strobe)
	light = SpotLight3D.new()
	light.light_color = Color(1.0, 0.96, 0.88)
	light.light_energy = 9.0
	light.spot_range = 150.0
	light.spot_angle = 9.0
	light.spot_attenuation = 0.6
	light.shadow_enabled = false
	light.light_specular = 0.2
	light.top_level = true
	add_child(light)
	_beam = MeshInstance3D.new()
	_beam.mesh = _beam_mesh
	_beam.top_level = true
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)


## Where the searchlight sits (world).
func lamp_position() -> Vector3:
	return global_transform * Vector3(0, -0.75, -2.0)


func leave() -> void:
	if leaving:
		return
	leaving = true
	_leave_t = 0.0
	var pl := Game.player as Node3D
	_away = global_position - (pl.global_position if pl else Vector3.ZERO)
	_away.y = 0.0
	_away = _away.normalized() if _away.length() > 1.0 else Vector3.FORWARD


func _process(dt: float) -> void:
	if gone:
		return
	_t += dt
	var pl := Game.player as Node3D
	var focus: Vector3 = police.heli_focus() if police else (pl.global_position if pl else Vector3.ZERO)
	var fvel: Vector3 = police.heli_focus_vel() if police else Vector3.ZERO
	# roofs ahead: climb over towers
	_roof_t -= dt
	if _roof_t <= 0.0:
		_roof_t = 0.4
		_roof = _roof_height(global_position + vel * 2.0, 34.0)
	var want: Vector3
	if leaving:
		_leave_t += dt
		want = global_position + _away * 120.0 + Vector3(0, 25.0, 0)
		if _leave_t > 25.0 or (pl and global_position.distance_to(pl.global_position) > 330.0):
			gone = true
			queue_free()
			return
	else:
		_orbit += dt * (0.13 if fvel.length() < 4.0 else 0.05)
		var r := ORBIT_R + clampf(fvel.length() * 0.6, 0.0, 20.0)
		want = focus + fvel * 1.6 + Vector3(cos(_orbit) * r, 0.0, sin(_orbit) * r)
		var ground := maxf(city.height_at(want.x, want.z), focus.y) if city else focus.y
		want.y = ground + ALT
	want.y = maxf(want.y, _roof + 16.0)
	var to := want - global_position
	var dv := to * 0.45
	if not leaving:
		dv += fvel * 0.9
	dv = dv.limit_length(MAX_SPEED + fvel.length() * 0.25)
	var prev := vel
	vel = vel.move_toward(dv, ACCEL * dt)
	global_position += vel * dt
	# attitude: face the suspect (or the way we fly when far / leaving), bank with the turn
	var look := focus - global_position
	if leaving or Vector2(look.x, look.z).length() > 110.0:
		look = vel
	if Vector2(look.x, look.z).length() > 0.5:
		_yaw = lerp_angle(_yaw, atan2(-look.x, -look.z), minf(1.0, dt * 1.4))
	var b := Basis(Vector3.UP, _yaw)
	var acc := (vel - prev) / maxf(dt, 0.001)
	var lv := b.inverse() * (vel * 0.6 + acc * 1.4)
	var pitch := clampf(-lv.z * 0.012, -0.32, 0.32)
	var roll := clampf(-lv.x * 0.012, -0.35, 0.35)
	_airframe.basis = Basis.from_euler(Vector3(-pitch, 0, roll))
	basis = b
	_rotor.rotate_y(dt * 23.0)
	_tail_rotor.rotate_x(dt * 41.0)
	_strobe.visible = fmod(_t, 1.1) < 0.09
	_update_light(focus, pl)


func _update_light(focus: Vector3, pl: Node3D) -> void:
	var night: float = float(Game.wenv.night) if Game.wenv else 0.0
	var on := night > 0.25 and not leaving and pl != null
	light.visible = on
	_beam.visible = on
	if not on:
		return
	var from := lamp_position()
	var tgt := focus + Vector3(0, 0.5, 0)
	var d := tgt - from
	var dl := d.length()
	if dl < 1.0:
		return
	var dir := d / dl
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
	light.global_transform = Transform3D(Basis.looking_at(dir, up), from)
	light.light_energy = 9.0 * clampf(night * 1.5, 0.0, 1.0)
	# faint visible beam (cylinder along its Y axis, wide end at the ground)
	var reach := minf(dl, 140.0)
	var rad := tan(deg_to_rad(9.0)) * reach
	var yb := -dir
	var xb := yb.cross(Vector3.FORWARD if absf(yb.z) < 0.9 else Vector3.RIGHT).normalized()
	var zb := xb.cross(yb).normalized()
	_beam.global_transform = Transform3D(Basis(xb * rad, yb * reach, zb * rad), from + dir * reach * 0.5)


## Highest roof (world y) of the buildings within r metres of p.
func _roof_height(p: Vector3, r: float) -> float:
	if city == null:
		return 0.0
	var c := CityData.chunk_of(p.x, p.z)
	var top := 0.0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for id: int in city.chunk_buildings.get(c + Vector2i(dx, dz), PackedInt32Array()):
				var bd = city.buildings[id]
				var hr: float = maxf(bd.sx, bd.sz) * 0.72 + r
				var ddx: float = bd.cx - p.x
				var ddz: float = bd.cz - p.z
				if ddx * ddx + ddz * ddz < hr * hr:
					top = maxf(top, float(bd.base_y) + float(bd.h) + 6.0)
	return top


# ------------------------------------------------------------------ model
static func _build_meshes() -> void:
	if _body_mesh != null:
		return
	var navy := Color(0.07, 0.09, 0.17)
	var white := Color(0.9, 0.91, 0.93)
	var stripe := Color(0.16, 0.42, 0.86)
	var dark := Color(0.06, 0.06, 0.07)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# cabin: lower navy tub, white upper body, stripe between
	_ellipsoid(st, Vector3(0, -0.15, -0.1), Vector3(0.82, 0.62, 2.1), navy, 14, 8, -1.0, 0.05)
	_ellipsoid(st, Vector3(0, -0.15, -0.1), Vector3(0.84, 0.95, 2.15), white, 14, 8, 0.05, 1.0)
	_box(st, Vector3(0, 0.02, 0.15), Vector3(1.7, 0.1, 3.0), stripe)
	# engine cowling and rotor mast
	_box(st, Vector3(0, 0.92, 0.55), Vector3(0.9, 0.42, 1.8), white)
	_box(st, Vector3(0, 1.15, 0.15), Vector3(0.18, 0.3, 0.18), dark)
	# tail boom (tapering), fin, stabiliser
	_tube(st, Vector3(0, 0.35, 1.7), Vector3(0, 0.55, 6.6), 0.36, 0.14, white, 8)
	_box(st, Vector3(0, 1.05, 6.45), Vector3(0.08, 1.2, 0.7), navy, Basis(Vector3.RIGHT, -0.35))
	_box(st, Vector3(0, 0.55, 5.6), Vector3(1.6, 0.06, 0.42), navy)
	# skids and struts
	for sd: int in [-1, 1]:
		_tube(st, Vector3(sd * 0.95, -1.22, -1.55), Vector3(sd * 0.95, -1.22, 1.5), 0.05, 0.05, dark, 6)
		_tube(st, Vector3(sd * 0.95, -1.22, -1.75), Vector3(sd * 0.95, -1.05, -2.05), 0.05, 0.05, dark, 6)
		for z: float in [-0.9, 0.9]:
			_tube(st, Vector3(sd * 0.95, -1.22, z), Vector3(sd * 0.55, -0.6, z), 0.045, 0.045, dark, 6)
	# searchlight pod under the nose
	_box(st, Vector3(0, -0.72, -1.95), Vector3(0.3, 0.22, 0.34), dark)
	st.generate_normals()
	_body_mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.38
	mat.metallic = 0.25
	_body_mesh.surface_set_material(0, mat)
	# canopy glass
	var sg := SurfaceTool.new()
	sg.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ellipsoid(sg, Vector3(0, 0.12, -0.85), Vector3(0.78, 0.78, 1.45), Color(0.05, 0.07, 0.09), 12, 6, -0.05, 1.0, true)
	sg.generate_normals()
	_glass_mesh = sg.commit()
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.04, 0.06, 0.08)
	gm.roughness = 0.04
	gm.metallic = 0.5
	gm.metallic_specular = 0.9
	_glass_mesh.surface_set_material(0, gm)
	# main rotor: 4 blades and a faint disc
	var sr := SurfaceTool.new()
	sr.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var b := Basis(Vector3.UP, i * PI * 0.5)
		_box(sr, b * Vector3(0, 0, 2.6), Vector3(0.26, 0.035, 5.1), dark, b)
	_box(sr, Vector3.ZERO, Vector3(0.35, 0.12, 0.35), dark)
	sr.generate_normals()
	_rotor_mesh = sr.commit()
	var rm := StandardMaterial3D.new()
	rm.vertex_color_use_as_albedo = true
	rm.roughness = 0.6
	_rotor_mesh.surface_set_material(0, rm)
	# motion blur of the blades: one see-through ring, fainter towards the hub
	var sd := SurfaceTool.new()
	sd.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := 28
	for i in ring:
		var a0 := TAU * i / ring
		var a1 := TAU * (i + 1) / ring
		var p0 := Vector3(cos(a0), 0.0, sin(a0))
		var p1 := Vector3(cos(a1), 0.0, sin(a1))
		var ci := Color(0.06, 0.06, 0.07, 0.0)
		var cm := Color(0.06, 0.06, 0.07, 0.05)
		var co := Color(0.06, 0.06, 0.07, 0.11)
		var r0 := 0.4
		var r1 := 3.2
		var r2 := 5.1
		for q: Array in [[p0 * r0, p1 * r0, p1 * r1, p0 * r1, ci, cm], [p0 * r1, p1 * r1, p1 * r2, p0 * r2, cm, co]]:
			var c_in: Color = q[4]
			var c_out: Color = q[5]
			sd.set_color(c_in)
			sd.add_vertex(q[0])
			sd.set_color(c_out)
			sd.add_vertex(q[2])
			sd.set_color(c_in)
			sd.add_vertex(q[1])
			sd.set_color(c_in)
			sd.add_vertex(q[0])
			sd.set_color(c_out)
			sd.add_vertex(q[3])
			sd.set_color(c_out)
			sd.add_vertex(q[2])
	var disc_mesh := sd.commit()
	var dm := StandardMaterial3D.new()
	dm.vertex_color_use_as_albedo = true
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.cull_mode = BaseMaterial3D.CULL_DISABLED
	dm.disable_receive_shadows = true
	_rotor_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, disc_mesh.surface_get_arrays(0))
	_rotor_mesh.surface_set_material(1, dm)
	# tail rotor
	var stl := SurfaceTool.new()
	stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 2:
		var b := Basis(Vector3.RIGHT, i * PI)
		_box(stl, b * Vector3(0, 0.38, 0), Vector3(0.03, 0.75, 0.12), dark, b)
	stl.generate_normals()
	_tail_mesh = stl.commit()
	_tail_mesh.surface_set_material(0, rm)
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.vertex_color_use_as_albedo = true
	_beam_mat.albedo_color = Color(1.0, 0.95, 0.82)
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_mat.disable_receive_shadows = true
	# beam: open cone along +Y (narrow end at the lamp, y = +0.5), brightest near the lamp
	var sb := SurfaceTool.new()
	sb.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 14
	var c_top := Color(1, 1, 1, 0.13)
	var c_bot := Color(1, 1, 1, 0.02)
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var t0 := Vector3(cos(a0) * 0.12, 0.5, sin(a0) * 0.12)
		var t1 := Vector3(cos(a1) * 0.12, 0.5, sin(a1) * 0.12)
		var b0 := Vector3(cos(a0), -0.5, sin(a0))
		var b1 := Vector3(cos(a1), -0.5, sin(a1))
		for vv: Array in [[t0, c_top], [b0, c_bot], [b1, c_bot], [t0, c_top], [b1, c_bot], [t1, c_top]]:
			sb.set_color(vv[1])
			sb.add_vertex(vv[0])
	_beam_mesh = sb.commit()
	_beam_mesh.surface_set_material(0, _beam_mat)
	_strobe_mat = StandardMaterial3D.new()
	_strobe_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_strobe_mat.albedo_color = Color(1.0, 0.15, 0.1)


static func _box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color, b := Basis()) -> void:
	var h := s * 0.5
	var faces := [
		[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)], [Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)],
		[Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)], [Vector3(0, -1, 0), Vector3(0, 0, -1), Vector3(1, 0, 0)],
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)], [Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)]]
	for f: Array in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var o := n * h
		var uu := u * h
		var vv := v * h
		var q := [o - uu - vv, o + uu - vv, o + uu + vv, o - uu + vv]
		st.set_color(col)
		for k: int in [0, 2, 1, 0, 3, 2]:
			st.add_vertex(c + b * (q[k] as Vector3))


static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, col: Color, seg: int) -> void:
	var ax := (b - a).normalized()
	var u := ax.cross(Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := ax.cross(u)
	st.set_color(col)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var p0 := a + d0 * ra
		var p1 := a + d1 * ra
		var p2 := b + d1 * rb
		var p3 := b + d0 * rb
		for p: Vector3 in [p0, p2, p1, p0, p3, p2]:
			st.add_vertex(p)


## Part of an ellipsoid between normalised heights y0..y1 (-1 bottom, 1 top).
static func _ellipsoid(st: SurfaceTool, c: Vector3, r: Vector3, col: Color, seg: int, rings: int, y0: float, y1: float, front_only := false) -> void:
	st.set_color(col)
	var t0 := acos(clampf(y1, -1.0, 1.0))
	var t1 := acos(clampf(y0, -1.0, 1.0))
	for j in rings:
		var ta := lerpf(t0, t1, float(j) / rings)
		var tb := lerpf(t0, t1, float(j + 1) / rings)
		for i in seg:
			var pa := TAU * i / seg
			var pb := TAU * (i + 1) / seg
			if front_only and (cos(pa) > 0.25 or cos(pb) > 0.25):
				continue
			var q := [
				Vector3(sin(ta) * sin(pa), cos(ta), sin(ta) * cos(pa)), Vector3(sin(ta) * sin(pb), cos(ta), sin(ta) * cos(pb)),
				Vector3(sin(tb) * sin(pb), cos(tb), sin(tb) * cos(pb)), Vector3(sin(tb) * sin(pa), cos(tb), sin(tb) * cos(pa))]
			for k: int in [0, 1, 2, 0, 2, 3]:
				var n: Vector3 = q[k]
				st.add_vertex(c + n * r)
