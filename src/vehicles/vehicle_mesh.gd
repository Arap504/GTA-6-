class_name VehicleMesh
extends RefCounted
## Procedural vehicle models. A car body is a loft of cross sections along the length (wheel
## arches, shoulder line, hood/deck profile) plus a greenhouse loft (windshield, roof, pillars,
## side glass). Doors are cut out of both lofts as separate meshes hinged at their front edge.
## Interior (dash, gauges, seats, steering wheel), lights, grille, plates and liveries are added
## as patches that follow the body surface. Models are cached per vehicle id.
## Local frame: x right, y up (0 = ground with wheels at rest), forward = -z, origin mid-wheelbase.

const SL := VMesh.Slot
const WIPER_DROP := 0.035   # wiper pivots sit this far below the windshield (matches the shader)


class Model:
	extends RefCounted
	var spec: Dictionary
	var body: ArrayMesh
	var doors: Array[Dictionary] = []     # {mesh, hinge: Vector3, open: float, side: int}
	var steer_mesh: ArrayMesh
	var steer_xf := Transform3D()
	var steer_axis := Vector3.BACK        # rotation axis in steer_xf local space
	var steer_ratio := 1.0                # visual wheel rotation per radian of road-wheel steer
	var wheel_mesh: ArrayMesh
	var wheel_mesh_rear: ArrayMesh
	var wheels: Array[Dictionary] = []    # {pos: Vector3, r: float, steer: bool, drive: bool, side: int, rear: bool}
	var seats: Array[Dictionary] = []     # {hip: Vector3, door: int, exit: Vector3, anim: String}
	var eye := Vector3(-0.37, 1.2, 0.0)
	var hulls: Array[PackedVector3Array] = []
	var boxes: Array = []                 # [center, size]
	var head_pos: Array[Vector3] = []
	var tail_pos: Array[Vector3] = []
	var exhaust_pos: Array[Vector3] = []  # exhaust outlets (smoke)
	var livery_a := Vector4.ZERO
	var livery_b := Vector4.ZERO
	var ws_base := Vector4(0.0, 1.0, -0.8, 0.6)     # windshield frame + wipers (vehicle_dent.gdshaderinc)
	var ws_up := Vector4(0.0, 0.53, 0.85, 0.9)
	var wiper_geo := Vector4.ZERO                 # zero = no wipers
	var interior_col := Color(0.15, 0.15, 0.155)
	var seat_col := Color(0.13, 0.12, 0.115)
	var rim_col := Color(0.72, 0.73, 0.75)
	var com := Vector3.ZERO
	var half_ext := Vector3.ONE
	var length := 4.5
	var mat_body: ShaderMaterial
	var mat_glass: ShaderMaterial
	var extra: Dictionary = {}            # bike / boat specific data
	var proxy: ArrayMesh                  # body + closed doors + steering wheel in one mesh (traffic)
	var proxy_w: ArrayMesh                # same with the wheels baked in (distant / parked traffic)


static var _models := {}
static var _mutex := Mutex.new()
static var _shader: Shader
static var _glass_shader: Shader
static var _atlas: Texture2D
static var _noise: Texture2D


static func get_model(id: String) -> Model:
	_mutex.lock()
	var m: Model = _models.get(id)
	_mutex.unlock()
	if m:
		return m
	var s := VehicleSpecs.get_spec(id)
	match int(s["body"]):
		VehicleSpecs.Body.BIKE:
			m = BikeBuilder.build(s)
		VehicleSpecs.Body.BOAT:
			m = JetskiBuilder.build(s) if s.has("jet") else (YachtBuilder.build(s) if s.has("fly") else BoatBuilder.build(s))
		VehicleSpecs.Body.HELI, VehicleSpecs.Body.PLANE:
			m = AircraftBuilder.build(s)
		_:
			m = _Car.new(s).build()
	_make_materials(m)
	m.proxy = _make_proxy(m, false)
	m.proxy_w = _make_proxy(m, true)
	var meshes := _all_meshes(m)
	for am in meshes:
		if am:
			for k in am.get_surface_count():
				am.remove_meta("arr%d" % k)
	_mutex.lock()
	if _models.has(id):
		m = _models[id]
	else:
		_models[id] = m
	_mutex.unlock()
	return m


## Loads the shared shaders / textures (main thread) so worker threads never race on them.
static func _load_shared() -> void:
	if _shader == null:
		_shader = load("res://src/shaders/vehicle.gdshader")
		_glass_shader = load("res://src/shaders/vehicle_glass.gdshader")
		_atlas = load("res://assets/textures/vehicle.png")
		_noise = load("res://assets/textures/noise.png")


## Builds the given models on the worker pool (used behind the loading screen so the first
## spawn of each vehicle never hitches). Returns the group task id (-1 when nothing to do).
static func prewarm(ids: Array) -> int:
	_load_shared()
	var todo: Array[String] = []
	_mutex.lock()
	for id: String in ids:
		if not _models.has(id) and not todo.has(id):
			todo.append(id)
	_mutex.unlock()
	if todo.is_empty():
		return -1
	return WorkerThreadPool.add_group_task(func(i: int) -> void: get_model(todo[i]), todo.size(), -1, false, "vehicle models")


static func _make_materials(m: Model) -> void:
	_load_shared()
	m.mat_body = ShaderMaterial.new()
	m.mat_body.shader = _shader
	m.mat_body.set_shader_parameter("atlas", _atlas)
	m.mat_body.set_shader_parameter("noise_tex", _noise)
	m.mat_body.set_shader_parameter("interior_col", m.interior_col)
	m.mat_body.set_shader_parameter("seat_col", m.seat_col)
	m.mat_body.set_shader_parameter("rim_col", m.rim_col)
	m.mat_body.set_shader_parameter("livery_a", m.livery_a)
	m.mat_body.set_shader_parameter("livery_b", m.livery_b)
	m.mat_glass = ShaderMaterial.new()
	m.mat_glass.shader = _glass_shader
	m.mat_glass.render_priority = 1
	for mat: ShaderMaterial in [m.mat_body, m.mat_glass]:
		mat.set_shader_parameter("ws_base", m.ws_base)
		mat.set_shader_parameter("ws_up", m.ws_up)
		mat.set_shader_parameter("wiper_geo", m.wiper_geo)
	# bake the materials into every surface so instances need no overrides
	for am in _all_meshes(m):
		if am == null:
			continue
		for si in am.get_surface_count():
			am.surface_set_material(si, m.mat_glass if am.surface_get_name(si) == "glass" else m.mat_body)


## Every mesh of the model drawn with the body / glass materials.
static func _all_meshes(m: Model) -> Array[ArrayMesh]:
	var meshes: Array[ArrayMesh] = [m.body, m.steer_mesh, m.wheel_mesh, m.wheel_mesh_rear]
	for d: Dictionary in m.doors:
		meshes.append(d["mesh"])
	for sp: Dictionary in m.extra.get("spin", []):
		meshes.append(sp["mesh"])
	if m.extra.has("gear_mesh"):
		meshes.append(m.extra["gear_mesh"])
	return meshes


## Single mesh for traffic cars that never open their doors: the body, every door in its closed
## position and the steering wheel merged per material (2 surfaces: paint/trim, glass).
static func _make_proxy(m: Model, wheels: bool) -> ArrayMesh:
	var parts: Array = [[m.body, Transform3D.IDENTITY]]
	for d: Dictionary in m.doors:
		parts.append([d["mesh"], Transform3D.IDENTITY])
	if m.steer_mesh:
		parts.append([m.steer_mesh, m.steer_xf])
	if wheels:
		var flip := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))
		for w: Dictionary in m.wheels:
			var wm: ArrayMesh = m.wheel_mesh_rear if bool(w["rear"]) else m.wheel_mesh
			if wm == null:
				continue
			parts.append([wm, Transform3D(flip if int(w["side"]) < 0 else Basis(), w["pos"])])
	var out := ArrayMesh.new()
	for want_glass: bool in [false, true]:
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var uv := PackedVector2Array()
		var uv2 := PackedVector2Array()
		var idx := PackedInt32Array()
		for pr: Array in parts:
			var am: ArrayMesh = pr[0]
			var xf: Transform3D = pr[1]
			for si in am.get_surface_count():
				if (am.surface_get_name(si) == "glass") != want_glass:
					continue
				var key := "arr%d" % si
				var arr: Array = am.get_meta(key) if am.has_meta(key) else am.surface_get_arrays(si)
				var base := v.size()
				var sv: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
				var sn: PackedVector3Array = (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).duplicate()
				if xf != Transform3D.IDENTITY:
					for k in sv.size():
						sv[k] = xf * sv[k]
						sn[k] = (xf.basis * sn[k]).normalized()
				v.append_array(sv)
				n.append_array(sn)
				uv.append_array(arr[Mesh.ARRAY_TEX_UV])
				uv2.append_array(arr[Mesh.ARRAY_TEX_UV2])
				var si_idx: PackedInt32Array = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).duplicate()
				for k in si_idx.size():
					si_idx[k] += base
				idx.append_array(si_idx)
		if idx.is_empty():
			continue
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_TEX_UV2] = uv2
		a[Mesh.ARRAY_INDEX] = idx
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var s := out.get_surface_count() - 1
		out.surface_set_name(s, "glass" if want_glass else "body")
		out.surface_set_material(s, m.mat_glass if want_glass else m.mat_body)
	return out


# ------------------------------------------------------------------ math helpers
static func _curve(xs: PackedFloat32Array, ys: PackedFloat32Array, x: float) -> float:
	var n := xs.size()
	if x <= xs[0]:
		return ys[0]
	if x >= xs[n - 1]:
		return ys[n - 1]
	var i := 0
	while x > xs[i + 1]:
		i += 1
	var h := xs[i + 1] - xs[i]
	var t := (x - xs[i]) / h
	var m0 := _tan(xs, ys, i)
	var m1 := _tan(xs, ys, i + 1)
	var t2 := t * t
	var t3 := t2 * t
	return (2.0 * t3 - 3.0 * t2 + 1.0) * ys[i] + (t3 - 2.0 * t2 + t) * h * m0 + (-2.0 * t3 + 3.0 * t2) * ys[i + 1] + (t3 - t2) * h * m1


static func _tan(xs: PackedFloat32Array, ys: PackedFloat32Array, i: int) -> float:
	var n := xs.size()
	if i == 0:
		return 0.0
	if i == n - 1:
		return 0.0
	var d0 := (ys[i] - ys[i - 1]) / (xs[i] - xs[i - 1])
	var d1 := (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i])
	if d0 * d1 <= 0.0:
		return 0.0
	return 2.0 / (1.0 / d0 + 1.0 / d1)


static func _smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)


static func cell(i: int) -> Rect2:
	return Rect2((i % 4) * 0.25, (i / 4) * 0.25, 0.25, 0.25)


static func sub(r: Rect2, x0: float, y0: float, x1: float, y1: float) -> Rect2:
	return Rect2(r.position + r.size * Vector2(x0, y0), r.size * Vector2(x1 - x0, y1 - y0))


# ------------------------------------------------------------------ wheels
## Tyre + alloy rim + brake disc, outer face toward +x, centred at the origin.
static func wheel_mesh(radius: float, width: float, sidewall: float, style: int, dual := false) -> ArrayMesh:
	var vm := VMesh.new()
	var R := radius
	var hw := width * 0.5
	var rr := R - sidewall
	var tread := cell(1)
	var prof := PackedVector2Array([
		Vector2(rr + 0.004, -hw * 0.86), Vector2(rr + sidewall * 0.45, -hw), Vector2(R - sidewall * 0.18, -hw * 0.98),
		Vector2(R - 0.01, -hw * 0.86), Vector2(R, -hw * 0.6), Vector2(R, hw * 0.6), Vector2(R - 0.01, hw * 0.86),
		Vector2(R - sidewall * 0.18, hw * 0.98), Vector2(rr + sidewall * 0.45, hw), Vector2(rr + 0.004, hw * 0.86)])
	var slots := PackedInt32Array()
	var rects: Array = []
	for k in prof.size() - 1:
		slots.append(SL.RUBBER)
		rects.append(sub(tread, 0.0, 0.25, 1.0, 0.75) if k == 4 else sub(tread, 0.0, 0.0, 1.0, 0.2))
	vm.lathe(Vector3.ZERO, Vector3.RIGHT, prof, slots, 28, rects, 0.8)
	# rim barrel (inside of the rim, darker)
	var barrel := PackedVector2Array([Vector2(rr + 0.004, hw * 0.86), Vector2(rr - 0.006, hw * 0.8),
		Vector2(rr - 0.012, -hw * 0.75), Vector2(rr * 0.55, -hw * 0.7)])
	vm.lathe(Vector3.ZERO, Vector3.RIGHT, barrel, PackedInt32Array([SL.RIM, SL.RIM, SL.DISC]), 24, [], 0.45)
	# brake disc
	vm.cylinder(Vector3(-hw * 0.15, 0, 0), Vector3(-hw * 0.32, 0, 0), rr * 0.8, SL.DISC, 20, -1.0, true, 0.6)
	# spokes
	var face_x := hw * 0.78
	var hub_x := hw * 0.55
	var n_sp: int = [5, 10, 5, 6][style % 4]
	var sp_w: float = [0.07, 0.035, 0.05, 0.06][style % 4]
	for k in n_sp:
		var a := TAU * k / n_sp
		var dir := Vector3(0, cos(a), sin(a))
		var tan := Vector3(0, -sin(a), cos(a))
		var r0 := 0.075
		var r1 := rr - 0.01
		var w0 := sp_w * 1.25
		var w1 := sp_w * (0.75 if style % 4 != 1 else 1.0)
		var p0 := Vector3(hub_x + 0.01, 0, 0) + dir * r0
		var p1 := Vector3(face_x, 0, 0) + dir * r1
		var sx := Vector3(0.012, 0, 0)
		# front face of the spoke
		vm.quad(p0 - tan * w0 + sx, p1 - tan * w1 + sx, p1 + tan * w1 + sx, p0 + tan * w0 + sx,
			(Vector3(1, 0, 0) + dir * 0.1).normalized(), SL.RIM, 1.0)
		# sides
		vm.quad(p0 - tan * w0 + sx, p1 - tan * w1 + sx, p1 - tan * w1 - sx * 3.0, p0 - tan * w0 - sx * 3.0, -tan, SL.RIM, 0.7)
		vm.quad(p0 + tan * w0 + sx, p1 + tan * w1 + sx, p1 + tan * w1 - sx * 3.0, p0 + tan * w0 - sx * 3.0, tan, SL.RIM, 0.7)
		if style % 4 == 3:
			var a2 := a + PI / n_sp
			var d2 := Vector3(0, cos(a2), sin(a2))
			vm.quad(Vector3(face_x - 0.004, 0, 0) + dir * r1 * 0.55, Vector3(face_x, 0, 0) + d2 * r1,
				Vector3(face_x, 0, 0) + d2 * (r1 - 0.012), Vector3(face_x - 0.004, 0, 0) + dir * (r1 * 0.55 - 0.012),
				Vector3.RIGHT, SL.RIM, 0.9)
	# rim lip and hub
	vm.lathe(Vector3.ZERO, Vector3.RIGHT, PackedVector2Array([Vector2(rr - 0.02, face_x + 0.004), Vector2(rr + 0.006, face_x + 0.006)]),
		PackedInt32Array([SL.RIM]), 28, [], 1.0)
	vm.cylinder(Vector3(hub_x, 0, 0), Vector3(hub_x + 0.03, 0, 0), 0.085, SL.RIM, 12, 0.07, true, 0.9)
	vm.cylinder(Vector3(hub_x + 0.03, 0, 0), Vector3(hub_x + 0.04, 0, 0), 0.035, SL.CHROME, 8, 0.03, true, 1.0)
	var mesh := ArrayMesh.new()
	if dual:
		var vm2 := VMesh.new()
		vm2.append(vm, Transform3D(Basis(), Vector3(-width * 0.5, 0, 0)))
		vm2.append(vm, Transform3D(Basis(Vector3.UP, PI), Vector3(-width * 1.5 - 0.02, 0, 0)))
		vm2.commit(mesh)
	else:
		vm.commit(mesh)
	return mesh


## Steering wheel in local space: rim around +z (toward the driver), column along -z.
static func steering_wheel_mesh(r: float) -> ArrayMesh:
	var vm := VMesh.new()
	vm.torus(Vector3.ZERO, Vector3.BACK, r, 0.017, SL.TRIM, 22, 6)
	vm.cylinder(Vector3(0, 0, -0.03), Vector3(0, 0, 0.025), 0.055, SL.TRIM, 12)
	vm.cylinder(Vector3(0, 0, 0.024), Vector3(0, 0, 0.03), 0.03, SL.CHROME, 10)
	for a: float in [0.0, PI, PI * 1.5]:
		var dir := Vector3(cos(a), sin(a), 0)
		vm.box(dir * (r * 0.5 + 0.02), Vector3(r * 0.85, 0.03, 0.016), SL.TRIM, Basis(Vector3.BACK, a))
	vm.cylinder(Vector3(0, 0, -0.03), Vector3(0, 0, -0.3), 0.03, SL.TRIM, 8)
	var mesh := ArrayMesh.new()
	vm.commit(mesh)
	return mesh


# ================================================================== car / bus / truck body
class _Car:
	extends RefCounted
	var s: Dictionary
	var m: Model
	var L := 4.6
	var L_full := 4.6
	var hw := 0.9
	var zf := -2.3
	var wb := 2.7
	var fo := 0.95
	var wr := 0.33
	var track := 1.56
	var tw := 0.22
	var flare := 0.0
	var axle_d := PackedFloat32Array()
	var arch_r := 0.38
	var xin := 0.6
	var tx := PackedFloat32Array()
	var ty := PackedFloat32Array()
	var ws0 := 1.5
	var ws1 := 2.25
	var r1 := 3.4
	var bk := 3.95
	var belt_f := 0.98
	var belt_r := 1.02
	var roof_f := 1.45
	var roof_r := 1.42
	var glass_end := 3.7
	var bp := 2.8
	var tumble := 0.8
	var gh_in := 0.9
	var crown := 0.035
	var bed: Array = []
	var is_bus := false
	var is_truck := false
	var gh_k := 0.1
	var doors_d: Array = []        # [d0, d1, side]
	var ring_d := PackedFloat32Array()
	var body := VMesh.new()
	var glass := VMesh.new()
	var door_vm: Array = []
	var door_gl: Array = []
	var hip_d := 2.6
	var hip_y := 0.52
	var seat_x := 0.37
	var floor_y := 0.3
	var mullion := 0.0

	func _init(spec: Dictionary) -> void:
		s = spec
		m = Model.new()
		m.spec = s
		is_bus = int(s["body"]) == VehicleSpecs.Body.BUS
		is_truck = int(s["body"]) == VehicleSpecs.Body.TRUCK
		L_full = s["L"]
		L = s["cab_end"] if float(s["cab_end"]) > 0.0 else L_full
		flare = s["flare"]
		hw = float(s["W"]) * 0.5 - flare
		wb = s["wb"]
		fo = s["fo"]
		zf = -(wb * 0.5 + fo)
		wr = s["wr"]
		track = s["track"]
		tw = s["tw"]
		for a: float in [fo, fo + wb]:
			if a < L - 0.1:
				axle_d.append(a)
		arch_r = wr + float(s["arch_gap"])
		xin = track * 0.5 - tw * 0.5 - 0.05
		var belt: Array = s["belt"]
		belt_f = belt[0]
		belt_r = belt[1]
		ws0 = s["ws0"]
		ws1 = s["ws1"]
		r1 = s["r1"]
		bk = s["bk"]
		roof_f = s["roof_f"]
		roof_r = s["roof_r"]
		glass_end = s["glass_end"]
		bp = s["bpillar"]
		tumble = s["tumble"]
		gh_in = s["gh_inset"]
		crown = s["crown"]
		bed = s["bed"]
		gh_k = 0.03 if (is_bus or is_truck) else 0.1
		hip_y = s["hip"]
		seat_x = s["seat_x"]
		if is_bus:
			mullion = 1.42
		_profile()
		_doors()

	func z(d: float) -> float:
		return zf + d

	# ---------------------------------------------------------- profiles
	func _profile() -> void:
		var hood: float = s["hood"]
		var nose: float = s["nose"]
		var pts: Array = []
		for p: Vector2 in [Vector2(0.0, hood - nose), Vector2(0.1, hood - nose * 0.35), Vector2(0.26, hood)]:
			if p.x < ws0 - 0.08:
				pts.append(p)
		if ws0 - 0.06 > 0.27:
			pts.append(Vector2(ws0 - 0.06, belt_f - 0.012))
		pts.append(Vector2(ws0, belt_f))
		pts.append(Vector2(bk, belt_r))
		var deck: float = s["deck"]
		var tail: float = s["tail"]
		if not bed.is_empty():
			pts.append(Vector2(bed[0] - 0.02, belt_r + 0.005))
			pts.append(Vector2(L - 0.04, float(bed[1])))
			pts.append(Vector2(L, float(bed[1]) - 0.02))
		elif bk < L - 0.3:
			pts.append(Vector2(bk + 0.07, deck))
			pts.append(Vector2(L - 0.22, deck - 0.008))
			pts.append(Vector2(L - 0.06, tail))
			pts.append(Vector2(L, tail - 0.07))
		else:
			if bk < L - 0.05:
				pts.append(Vector2(L - 0.05, tail))
			pts.append(Vector2(L, tail - 0.06))
		tx = PackedFloat32Array()
		ty = PackedFloat32Array()
		for p: Vector2 in pts:
			if tx.is_empty() or p.x > tx[tx.size() - 1] + 0.005:
				tx.append(p.x)
				ty.append(p.y)

	func _doors() -> void:
		var nd: int = s["doors"]
		doors_d = []
		if is_bus:
			doors_d.append([0.34, 1.42, 1])
			var mid := fo + wb - arch_r - 1.55
			doors_d.append([mid, mid + 1.2, 1])
			return
		if nd <= 0:
			return
		var rear_arch := fo + wb - arch_r - 0.04
		var f0 := ws0 + 0.05
		var f1 := bp - 0.012
		for sd: int in [-1, 1]:
			doors_d.append([f0, f1, sd])
		if nd >= 4:
			var r0 := bp + 0.012
			var r_end := minf(glass_end - 0.02, rear_arch) if rear_arch > r0 + 0.4 else glass_end - 0.05
			for sd: int in [-1, 1]:
				doors_d.append([r0, r_end, sd])

	func half_w(d: float) -> float:
		var w := hw
		var cf: Array = s["corner_f"]
		var rz: float = cf[0]
		var rx: float = cf[1]
		if d < rz:
			var t := (rz - d) / rz
			w -= rx * (1.0 - sqrt(maxf(0.0, 1.0 - t * t)))
		var cr: Array = s["corner_r"]
		var rz2: float = cr[0]
		var rx2: float = cr[1]
		var dr := L - d
		if dr < rz2:
			var t2 := (rz2 - dr) / rz2
			w -= rx2 * (1.0 - sqrt(maxf(0.0, 1.0 - t2 * t2)))
		if flare > 0.0:
			for a in axle_d:
				w += flare * exp(-pow((d - a) / 0.62, 2.0))
		return w

	func y_bot(d: float) -> float:
		var y: float = float(s["clear"]) + 0.02
		var lf := 0.06 if s["class"] in ["Sports", "Super"] else 0.1
		var fz := clampf(1.0 - d / 0.45, 0.0, 1.0)
		var rz := 0.0 if is_truck else clampf(1.0 - (L - d) / 0.55, 0.0, 1.0)
		return y + lf * fz * fz + 0.11 * rz * rz

	func y_top(d: float) -> float:
		return VehicleMesh._curve(tx, ty, d)

	func y_arch(d: float) -> float:
		for a in axle_d:
			var dz := d - a
			if absf(dz) < arch_r:
				return wr + sqrt(arch_r * arch_r - dz * dz)
		return -100.0

	func bed_at(d: float) -> bool:
		return not bed.is_empty() and d >= float(bed[0])

	func section(d: float, arches := true) -> PackedVector3Array:
		var w := half_w(d)
		var yb := y_bot(d)
		var yt := y_top(d)
		var hh := maxf(yt - yb, 0.05)
		var ya := minf(y_arch(d), yb + hh * 0.8) if arches else -100.0
		var zz := zf + d
		var xi := minf(xin, w * 0.86)
		var p := PackedVector3Array()
		p.resize(13)
		p[0] = Vector3(0, yb, zz)
		p[1] = Vector3(xi, yb, zz)
		p[2] = Vector3(xi, maxf(yb, ya), zz)
		p[3] = Vector3(w * 0.94, maxf(yb + 0.02, ya), zz)
		p[4] = Vector3(w * 0.985, maxf(yb + hh * 0.1, ya), zz)
		p[5] = Vector3(w, maxf(yb + hh * 0.34, ya), zz)
		p[6] = Vector3(w * 0.996, maxf(yb + hh * 0.62, ya), zz)
		p[7] = Vector3(w * 0.975, maxf(yb + hh * 0.84, ya), zz)
		p[8] = Vector3(w * 0.93, yb + hh * 0.955, zz)
		if bed_at(d):
			var bf: float = bed[2]
			p[9] = Vector3(w * 0.88, yt, zz)
			p[10] = Vector3(w * 0.88 - 0.07, yt, zz)
			p[11] = Vector3(w * 0.88 - 0.07, bf, zz)
			p[12] = Vector3(0, bf, zz)
		else:
			p[9] = Vector3(w * 0.84, yt + crown * 0.3, zz)
			p[10] = Vector3(w * 0.56, yt + crown * 0.72, zz)
			p[11] = Vector3(w * 0.27, yt + crown * 0.94, zz)
			p[12] = Vector3(0, yt + crown, zz)
		return p

	func gh_lines(d: float) -> Vector3:
		var l1 := belt_f + (roof_f - belt_f) * (d - ws0) / maxf(ws1 - ws0, 0.01)
		var mid := (ws1 + r1) * 0.5
		var half := maxf((r1 - ws1) * 0.5, 0.01)
		var arc := 0.018 if not (is_bus or is_truck) else 0.0
		var l2 := roof_f + (roof_r - roof_f) * (d - ws1) / maxf(r1 - ws1, 0.01) + arc * (1.0 - pow((d - mid) / half, 2.0))
		var yb_end := y_top(bk)
		var l3 := roof_r + (yb_end - roof_r) * (d - r1) / maxf(bk - r1, 0.01)
		return Vector3(l1, l2, l3)

	func y_g(d: float) -> float:
		var l := gh_lines(d)
		return maxf(y_top(d), VehicleMesh._smin(VehicleMesh._smin(l.x, l.y, gh_k), l.z, gh_k))

	func gh_section(d: float) -> PackedVector3Array:
		var w0 := half_w(d) * gh_in
		var wt := w0 * tumble
		var y0 := y_top(d)
		var y1 := y_g(d)
		var h := maxf(y1 - y0, 0.0)
		var zz := zf + d
		var f1 := clampf(0.035 / maxf(h, 0.001), 0.0, 0.3)
		var rc := minf(0.07, h * 0.3)
		var cr := 0.025 * clampf(h / 0.3, 0.0, 1.0)
		var p := PackedVector3Array()
		p.resize(7)
		p[0] = Vector3(w0, y0, zz)
		p[1] = Vector3(lerpf(w0, wt, f1), y0 + h * f1, zz)
		var f2 := 1.0 - rc / maxf(h, 0.001)
		p[2] = Vector3(lerpf(w0, wt, f2), y1 - rc, zz)
		p[3] = Vector3(wt - rc * 0.25, y1 - rc * 0.22, zz)
		p[4] = Vector3(wt - rc * 0.95, y1, zz)
		p[5] = Vector3(wt * 0.5, y1 + cr * 0.75, zz)
		p[6] = Vector3(0, y1 + cr, zz)
		return p

	## Outer side surface x at height y (right side).
	func surf_x(d: float, y: float) -> float:
		var p := section(d)
		for k in range(3, 9):
			var a := p[k]
			var b := p[k + 1]
			if y >= a.y and y <= b.y and b.y - a.y > 1e-5:
				return lerpf(a.x, b.x, (y - a.y) / (b.y - a.y))
		if y < p[3].y:
			return p[3].x
		return p[9].x

	# ---------------------------------------------------------- build
	func build() -> Model:
		_rings()
		_emit_lower()
		_emit_greenhouse()
		_caps()
		_lights_and_details()
		_interior()
		if is_truck:
			_truck_box()
		_livery()
		_wheels()
		_seats()
		_hulls()
		# assemble meshes
		m.body = ArrayMesh.new()
		body.commit(m.body, null, "body")
		glass.commit(m.body, null, "glass")
		for k in doors_d.size():
			var dm := ArrayMesh.new()
			(door_vm[k] as VMesh).commit(dm, null, "body")
			(door_gl[k] as VMesh).commit(dm, null, "glass")
			var d0: float = doors_d[k][0]
			var sd: int = doors_d[k][2]
			var hinge := Vector3(half_w(d0) * sd, 0.0, zf + d0)
			var ang := deg_to_rad(68.0 if not is_bus else 85.0)
			# forward is -Z and the hinge is the door's front edge: a positive turn about +Y swings the
			# rear edge of a right-hand door (+X) outwards, so the angle takes the side's sign
			m.doors.append({"mesh": dm, "hinge": hinge, "open": ang * sd, "side": sd})
		m.length = L_full
		m.half_ext = Vector3(hw + flare, float(s["H"]) * 0.5, L_full * 0.5)
		return m

	func _rings() -> void:
		var arr: Array[float] = []
		var step := 0.14 if L < 6.0 else 0.32
		var nst := int(ceil(L / step))
		for k in nst + 1:
			arr.append(L * k / nst)
		for x: float in [0.012, 0.035, 0.07, 0.16, L - 0.012, L - 0.035, L - 0.07, L - 0.16, ws0 - 0.07, ws0 - 0.02, ws0, ws1, r1, bk, bk + 0.07, glass_end]:
			if x > 0.0 and x < L:
				arr.append(x)
		if not bed.is_empty():
			arr.append(float(bed[0]) - 0.0004)
			arr.append(float(bed[0]) + 0.0004)
		for dr: Array in doors_d:
			for x: float in [dr[0] - 0.012, dr[0], dr[1], dr[1] + 0.012]:
				arr.append(x)
		if bp > 0.0 and int(s["doors"]) >= 2:
			arr.append(bp - 0.045)
			arr.append(bp + 0.045)
		if mullion > 0.0:
			var k := 1
			while k * mullion < L - 0.5:
				arr.append(k * mullion - 0.05)
				arr.append(k * mullion + 0.05)
				k += 1
		for a in axle_d:
			for x: float in [a - arch_r - 0.0004, a - arch_r + 0.0004, a + arch_r - 0.0004, a + arch_r + 0.0004]:
				arr.append(x)
			for k in range(1, 14):
				arr.append(a - arch_r * cos(PI * k / 14.0))
		arr.sort()
		ring_d = PackedFloat32Array()
		for x in arr:
			x = clampf(x, 0.0, L)
			if ring_d.is_empty() or x - ring_d[ring_d.size() - 1] > 0.0002:
				ring_d.append(x)

	func _door_at(dm: float, sd: int) -> int:
		for k in doors_d.size():
			var dr: Array = doors_d[k]
			if int(dr[2]) == sd and dm > float(dr[0]) and dm < float(dr[1]):
				return k
		return -1

	func _shut_line(dm: float, sd: int) -> bool:
		for dr: Array in doors_d:
			if int(dr[2]) != sd:
				continue
			if (dm > float(dr[0]) - 0.012 and dm < float(dr[0])) or (dm > float(dr[1]) and dm < float(dr[1]) + 0.012):
				return true
		return false

	func _ensure_door_meshes() -> void:
		while door_vm.size() < doors_d.size():
			door_vm.append(VMesh.new())
			door_gl.append(VMesh.new())

	func _cabin(dm: float) -> bool:
		return dm > ws0 and dm < bk

	## Lower body routing: [mesh, slot, inner_mesh, inner_slot]
	func _route_lower(dm: float, j: int, sd: int) -> Array:
		var cab := _cabin(dm)
		if j <= 2:
			return [body, SL.UNDER, null, 0]
		if j >= 9:
			if bed_at(dm):
				return [body, SL.TRIM if j >= 10 else SL.PAINT, null, 0]
			if cab:
				return [null, 0, null, 0]
			return [body, SL.PAINT, null, 0]
		var slot := SL.PAINT
		if j == 3 and s["cladding"]:
			slot = SL.TRIM
		if _shut_line(dm, sd) and j >= 4:
			return [body, SL.TRIM, null, 0]
		var dk := _door_at(dm, sd)
		if dk >= 0 and j >= 4:
			_ensure_door_meshes()
			return [door_vm[dk], slot, door_vm[dk], SL.INTERIOR]
		if cab and j >= 4:
			return [body, slot, body, SL.INTERIOR]
		return [body, slot, null, 0]

	func _top_kind(dm: float) -> int:
		var l := gh_lines(dm)
		if l.x < minf(l.y, l.z) - 0.004:
			return 1
		if l.z < minf(l.x, l.y) - 0.004:
			return 2
		return 0

	func _route_gh(dm: float, j: int, sd: int) -> Array:
		var dk := _door_at(dm, sd)
		if j == 0:
			if dk >= 0:
				_ensure_door_meshes()
				return [door_vm[dk], SL.TRIM, null, 0]
			return [body, SL.TRIM, null, 0]
		if j == 1:
			var is_glass := dm > ws0 + 0.02 and dm < glass_end
			var pillar := false
			if int(s["doors"]) >= 4 or is_bus:
				pillar = absf(dm - bp) < 0.045 and not is_bus
			if mullion > 0.0:
				var fr := fposmod(dm, mullion)
				pillar = pillar or fr < 0.05 or fr > mullion - 0.05
			if dk >= 0 and is_glass and not pillar:
				_ensure_door_meshes()
				return [door_gl[dk], 0, null, 0]
			if is_glass and not pillar:
				return [glass, 0, null, 0]
			if pillar and s["black_pillars"]:
				return [body, SL.TRIM, body, SL.HEADLINER]
			return [body, SL.PAINT, body, SL.HEADLINER]
		if j <= 3:
			return [body, SL.PAINT, body, SL.HEADLINER]
		var tk := _top_kind(dm)
		if tk == 1 or (tk == 2 and dm > r1 - 0.01):
			return [glass, 0, null, 0]
		return [body, SL.PAINT, body, SL.HEADLINER]

	func _emit_lower() -> void:
		var P: Array = []
		for d in ring_d:
			P.append(section(d))
		_emit_grid(P, ring_d, true)

	func _emit_greenhouse() -> void:
		var P: Array = []
		var ds := PackedFloat32Array()
		for d in ring_d:
			if d >= ws0 - 0.0001 and d <= bk + 0.0001:
				ds.append(d)
				P.append(gh_section(d))
		if ds.size() >= 2:
			_emit_grid(P, ds, false)

	func _emit_grid(P: Array, ds: PackedFloat32Array, lower: bool) -> void:
		var R := P.size()
		var J: int = (P[0] as PackedVector3Array).size()
		var fn: Array = []
		for i in R - 1:
			var row := PackedVector3Array()
			row.resize(J - 1)
			var a: PackedVector3Array = P[i]
			var b: PackedVector3Array = P[i + 1]
			for j in J - 1:
				var d1: Vector3 = (b[j] - a[j]) + (b[j + 1] - a[j + 1])
				var d2: Vector3 = (a[j + 1] - a[j]) + (b[j + 1] - b[j])
				row[j] = d2.cross(d1)
			fn.append(row)
		var ymin := y_bot(L * 0.5)
		for sd: int in [1, -1]:
			var caches := {}
			for i in R - 1:
				var dm := (ds[i] + ds[i + 1]) * 0.5
				for j in J - 1:
					var f: Vector3 = (fn[i] as PackedVector3Array)[j]
					if f.length_squared() < 1e-12:
						continue
					var rt: Array = _route_lower(dm, j, sd) if lower else _route_gh(dm, j, sd)
					var mesh: VMesh = rt[0]
					var inner: VMesh = rt[2]
					if mesh == null and inner == null:
						continue
					var fnn := f.normalized()
					var ci := [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]
					var pos: Array = []
					var nrm: Array = []
					for c: Vector2i in ci:
						var p: Vector3 = (P[c.x] as PackedVector3Array)[c.y]
						var nr := _corner_n(fn, c.x, c.y, fnn, R, J)
						if p.x < 0.0005:
							nr.x = 0.0
							nr = nr.normalized()
						if sd < 0:
							p.x = -p.x
							nr.x = -nr.x
						pos.append(p)
						nrm.append(nr)
					var slot: int = rt[1]
					if mesh != null:
						_emit_quad(mesh, caches, ci, pos, nrm, slot, sd, false, ymin)
					if inner != null:
						var ipos: Array = []
						var inrm: Array = []
						for k in 4:
							ipos.append((pos[k] as Vector3) - (nrm[k] as Vector3) * 0.035)
							inrm.append(-(nrm[k] as Vector3))
						_emit_quad(inner, caches, ci, ipos, inrm, int(rt[3]), sd, true, ymin)

	func _corner_n(fn: Array, a: int, b: int, fself: Vector3, R: int, J: int) -> Vector3:
		var acc := Vector3.ZERO
		for di: int in [-1, 0]:
			var ii := a + di
			if ii < 0 or ii >= R - 1:
				continue
			for dj: int in [-1, 0]:
				var jj := b + dj
				if jj < 0 or jj >= J - 1:
					continue
				var f: Vector3 = (fn[ii] as PackedVector3Array)[jj]
				if f.length_squared() < 1e-12:
					continue
				if f.normalized().dot(fself) > 0.55:
					acc += f
		if acc.length_squared() < 1e-12:
			return fself
		return acc.normalized()

	func _emit_quad(mesh: VMesh, caches: Dictionary, ci: Array, pos: Array, nrm: Array, slot: int, sd: int, inner: bool, ymin: float) -> void:
		if not caches.has(mesh):
			caches[mesh] = {}
		var cache: Dictionary = caches[mesh]
		var ids := PackedInt32Array()
		for k in 4:
			var c: Vector2i = ci[k]
			var nr: Vector3 = nrm[k]
			var nh := int((nr.x + 1.0) * 15.5) * 1024 + int((nr.y + 1.0) * 15.5) * 32 + int((nr.z + 1.0) * 15.5)
			var key := ((((c.x * 64 + c.y) * 32 + slot) * 2 + (1 if inner else 0)) * 2 + (1 if sd > 0 else 0)) * 32768 + nh
			if cache.has(key):
				ids.append(cache[key])
			else:
				var p: Vector3 = pos[k]
				var ao := 0.55 if inner else _ao(p, slot, ymin)
				var id := mesh.vert(p, nr, slot, Vector2(p.z, p.y), ao)
				cache[key] = id
				ids.append(id)
		var avg: Vector3 = (nrm[0] as Vector3) + (nrm[1] as Vector3) + (nrm[2] as Vector3) + (nrm[3] as Vector3)
		mesh.tri(ids[0], ids[1], ids[2], avg)
		mesh.tri(ids[0], ids[2], ids[3], avg)

	func _ao(p: Vector3, slot: int, ymin: float) -> float:
		if slot == SL.UNDER:
			return 0.3
		var a := clampf((p.y - ymin) / 0.45, 0.0, 1.0)
		return lerpf(0.55, 1.0, a * a * (3.0 - 2.0 * a))

	func _caps() -> void:
		for e in 2:
			var d := 0.0 if e == 0 else L
			var half := section(d)
			var ring := PackedVector3Array()
			for k in half.size():
				ring.append(half[k])
			for k in range(half.size() - 2, 0, -1):
				var q := half[k]
				ring.append(Vector3(-q.x, q.y, q.z))
			var clean := PackedVector3Array()
			for q in ring:
				if clean.is_empty() or clean[clean.size() - 1].distance_to(q) > 0.002:
					clean.append(q)
			if clean.size() > 2 and clean[0].distance_to(clean[clean.size() - 1]) < 0.002:
				clean.remove_at(clean.size() - 1)
			body.polygon(clean, Vector3(0, 0, -1 if e == 0 else 1), SL.PAINT, 0.85)

	# ---------------------------------------------------------- patches
	## Patch following the side surface between d0..d1, heights given relative to y_top (if rel) or absolute.
	func side_patch(vm: VMesh, d0: float, d1: float, ya: float, yb: float, slot: int, rect: Rect2, sd: int, rel := true, nu := 6, nv := 2, off := 0.004) -> void:
		var grid: Array = []
		for u in nu + 1:
			var d := lerpf(d0, d1, float(u) / nu)
			var row := PackedVector3Array()
			var base := y_top(d) if rel else 0.0
			for vv in nv + 1:
				var y := base + lerpf(ya, yb, float(vv) / nv)
				row.append(Vector3(surf_x(d, y), y, zf + d))
			grid.append(row)
		for u in nu:
			for vv in nv:
				var p: Array = [grid[u][vv], grid[u + 1][vv], grid[u + 1][vv + 1], grid[u][vv + 1]]
				var tu := (p[1] as Vector3) - (p[0] as Vector3)
				var tv := (p[3] as Vector3) - (p[0] as Vector3)
				var nr := tu.cross(tv).normalized()
				if nr.x < 0.0:
					nr = -nr
				var q: Array = []
				var nn: Array = []
				for k in 4:
					var pp: Vector3 = p[k] + nr * off
					if sd < 0:
						pp.x = -pp.x
					q.append(pp)
					nn.append(Vector3(nr.x * sd, nr.y, nr.z))
				var u0 := float(u) / nu
				var u1 := float(u + 1) / nu
				if sd < 0:
					u0 = 1.0 - u0
					u1 = 1.0 - u1
				var v0 := 1.0 - float(vv) / nv
				var v1 := 1.0 - float(vv + 1) / nv
				var t: Array = [rect.position + rect.size * Vector2(u0, v0), rect.position + rect.size * Vector2(u1, v0),
					rect.position + rect.size * Vector2(u1, v1), rect.position + rect.size * Vector2(u0, v1)]
				vm.quad_n(q, nn, slot, t, 1.0)

	## Flat rectangle on the front (front=true) or rear cap plane.
	func cap_patch(vm: VMesh, x0: float, x1: float, y0: float, y1: float, slot: int, rect: Rect2, front: bool, off := 0.004) -> void:
		var zz := zf - off if front else zf + L + off
		var nr := Vector3(0, 0, -1 if front else 1)
		var ua := 1.0 if front else 0.0
		var ub := 0.0 if front else 1.0
		vm.quad(Vector3(x0, y0, zz), Vector3(x1, y0, zz), Vector3(x1, y1, zz), Vector3(x0, y1, zz), nr, slot, 1.0,
			rect.position + rect.size * Vector2(ua, 1), rect.position + rect.size * Vector2(ub, 1),
			rect.position + rect.size * Vector2(ub, 0), rect.position + rect.size * Vector2(ua, 0))

	## Windshield frame + tandem wiper arms (left-hand drive: both blades park along the cowl pointing
	## left and sweep up together). The arms use the WIPER_D / WIPER_P slots so the body shader swings
	## them about their pivots; the glass shader clears beads with the same geometry
	## (vehicle_dent.gdshaderinc: ws_base, ws_up, wiper_geo, WIPER_DROP).
	func _wipers() -> void:
		var b := gh_section(ws0 + 0.02)[6]
		var t := gh_section(ws1 - 0.02)[6]
		var up := t - b
		var slant := maxf(up.length(), 0.05)
		up /= slant
		var hw_ws := maxf(half_w(ws0 + 0.1) * gh_in * tumble - 0.065, 0.25)
		var off_d := 0.2 * hw_ws
		var off_p := 0.88 * hw_ws
		var reach_d := minf(1.2 * hw_ws, 0.9 * slant)
		var reach_p := minf(0.92 * hw_ws, 0.75 * slant)
		m.ws_base = Vector4(b.x, b.y, b.z, hw_ws)
		m.ws_up = Vector4(up.x, up.y, up.z, slant)
		m.wiper_geo = Vector4(off_d, off_p, reach_d, reach_p)
		var nrm := Vector3(0.0, up.z, -up.y)
		var along := Vector3.LEFT
		var bs := Basis(along, nrm, along.cross(nrm))
		for k in 2:
			var slot := SL.WIPER_D if k == 0 else SL.WIPER_P
			var reach := reach_d if k == 0 else reach_p
			var piv := b + Vector3(off_d if k == 0 else off_p, 0.0, 0.0) - up * WIPER_DROP
			# spindle cap, arm out to the blade's middle, then the blade with its rubber edge
			body.cylinder(piv - nrm * 0.01, piv + nrm * 0.028, 0.017, slot, 8)
			var arm_len := reach * 0.62
			body.box(piv + along * arm_len * 0.5 + nrm * 0.03, Vector3(arm_len, 0.012, 0.016), slot, bs)
			var r0 := reach * 0.3
			var bl := reach - r0
			var bc := piv + along * (r0 + bl * 0.5)
			body.box(bc + nrm * 0.019, Vector3(bl, 0.012, 0.02), slot, bs)
			body.box(bc + nrm * 0.008, Vector3(bl, 0.012, 0.006), slot, bs)

	func _lights_and_details() -> void:
		var hl := VehicleMesh.cell(4)
		var tl := VehicleMesh.cell(5)
		var plate := VehicleMesh.sub(VehicleMesh.cell(2), 0.0, 34.0 / 128.0, 1.0, 94.0 / 128.0)
		var yb0 := y_bot(0.0)
		var yt0 := y_top(0.0)
		var w0 := half_w(0.0)
		var ybL := y_bot(L)
		var ytL := y_top(L)
		var wL := half_w(L)
		var sporty: bool = s["class"] in ["Sports", "Super"]
		# --- headlights: wrap from the front face around the nose corner
		var hl_len := 0.42 if not (is_bus or is_truck) else 0.08
		var hl_h := 0.12 if sporty else 0.15
		if is_bus or is_truck:
			for sd: int in [-1, 1]:
				cap_patch(body, sd * (w0 - 0.42), sd * (w0 - 0.08), yb0 + 0.3, yb0 + 0.48, SL.HEADLIGHT, hl, true)
				cap_patch(body, sd * (w0 - 0.52), sd * (w0 - 0.43), yb0 + 0.3, yb0 + 0.48, SL.INDICATOR, hl, true)
				m.head_pos.append(Vector3(sd * (w0 - 0.25), yb0 + 0.4, zf))
		else:
			for sd: int in [-1, 1]:
				side_patch(body, 0.03, hl_len, -hl_h - 0.04, -0.04, SL.HEADLIGHT, VehicleMesh.sub(hl, 0.5, 0.0, 1.0, 1.0), sd, true, 5, 2)
				var hx := w0 - 0.02
				cap_patch(body, sd * (hx - 0.26), sd * hx, yt0 - hl_h - 0.03, yt0 - 0.04, SL.HEADLIGHT, VehicleMesh.sub(hl, 0.0, 0.0, 0.5, 1.0), true)
				cap_patch(body, sd * (hx - 0.3), sd * (hx - 0.05), yb0 + 0.06, yb0 + 0.1, SL.INDICATOR, hl, true)
				m.head_pos.append(Vector3(sd * (w0 - 0.12), yt0 - hl_h * 0.5 - 0.04, zf + 0.05))
				# side repeater on the front fender
				var dr := fo + arch_r + 0.12
				if dr < ws0:
					side_patch(body, dr, dr + 0.07, -0.26, -0.22, SL.INDICATOR, hl, sd, true, 1, 1)
		# --- grille, intake, plate, badge
		var gw := w0 * (0.42 if not (s["class"] in ["Pickup", "SUV"]) else 0.6)
		if is_bus:
			gw = 0.0
		var hh0 := yt0 - yb0
		if gw > 0.0:
			var gy0 := yb0 + hh0 * (0.5 if not sporty else 0.32)
			var gy1 := yt0 - 0.05
			cap_patch(body, -gw, gw, gy0, gy1, SL.GRILLE, VehicleMesh.cell(0), true)
			cap_patch(body, -0.035, 0.035, (gy0 + gy1) * 0.5 - 0.03, (gy0 + gy1) * 0.5 + 0.03, SL.CHROME, VehicleMesh.cell(0), true, 0.008)
		cap_patch(body, -w0 * 0.62, w0 * 0.62, yb0 + 0.04, yb0 + 0.14, SL.GRILLE if sporty else SL.TRIM, VehicleMesh.cell(0), true)
		cap_patch(body, -0.26, 0.26, yb0 + 0.16, yb0 + 0.27, SL.PLATE, plate, true, 0.007)
		# --- taillights
		var tl_h := 0.12 if sporty else 0.16
		if is_bus or is_truck:
			if not is_truck:
				for sd: int in [-1, 1]:
					cap_patch(body, sd * (wL - 0.3), sd * (wL - 0.06), ybL + 0.45, ybL + 0.75, SL.TAILLIGHT, tl, false)
					cap_patch(body, sd * (wL - 0.3), sd * (wL - 0.06), ybL + 0.35, ybL + 0.44, SL.INDICATOR, hl, false)
				cap_patch(body, -0.26, 0.26, ybL + 0.2, ybL + 0.31, SL.PLATE, plate, false, 0.007)
		else:
			for sd: int in [-1, 1]:
				var td0 := L - 0.36
				side_patch(body, td0, L - 0.02, -tl_h - 0.03, -0.03, SL.TAILLIGHT, VehicleMesh.sub(tl, 0.5, 0.0, 1.0, 1.0), sd, true, 4, 2)
				var tx0 := wL - 0.02
				cap_patch(body, sd * (tx0 - 0.34), sd * tx0, ytL - tl_h - 0.02, ytL - 0.03, SL.TAILLIGHT, VehicleMesh.sub(tl, 0.0, 0.0, 0.5, 1.0), false)
				cap_patch(body, sd * (tx0 - 0.36), sd * (tx0 - 0.26), ytL - tl_h - 0.02, ytL - tl_h * 0.45, SL.INDICATOR, hl, false, 0.006)
				cap_patch(body, sd * 0.3, sd * 0.42, ybL + 0.1, ybL + 0.15, SL.REVERSE, hl, false)
				m.tail_pos.append(Vector3(sd * (wL - 0.15), ytL - tl_h * 0.5, zf + L))
			var py := clampf(ybL + (ytL - ybL) * 0.42, ybL + 0.18, ytL - tl_h - 0.14)
			cap_patch(body, -0.26, 0.26, py, py + 0.11, SL.PLATE, plate, false, 0.007)
			cap_patch(body, -wL * 0.7, wL * 0.7, ybL + 0.01, ybL + 0.08, SL.TRIM, VehicleMesh.cell(0), false)
			# third brake light at the top of the rear glass / tailgate
			var d3 := bk - 0.03 if bk < L - 0.3 else r1 + 0.02
			var y3 := y_g(d3) - 0.02
			body.box(Vector3(0, y3, zf + d3 + 0.02), Vector3(0.32, 0.025, 0.02), SL.TAILLIGHT)
		# --- exhaust tips
		var nx: int = s["exhausts"]
		if not (is_bus or is_truck):
			for k in nx:
				var ex := (0.42 if nx == 1 else (-0.45 if k == 0 else 0.45)) * minf(1.0, wL / 0.8)
				var ey := ybL + 0.05
				body.cylinder(Vector3(ex, ey, zf + L - 0.12), Vector3(ex, ey, zf + L + 0.03), 0.04 if not sporty else 0.05, SL.CHROME, 10, -1.0, false)
				body.cylinder(Vector3(ex, ey, zf + L + 0.028), Vector3(ex, ey, zf + L - 0.05), 0.03, SL.UNDER, 10, -1.0, true, 0.2)
				m.exhaust_pos.append(Vector3(ex, ey, zf + L + 0.06))
		else:
			# buses and trucks exhaust under the rear corner
			m.exhaust_pos.append(Vector3(-wL * 0.7, ybL + 0.1, zf + L - 0.25))
		# --- wipers
		_wipers()
		# --- spoilers
		var sp: int = s["spoiler"]
		if sp == 1:
			var dsp := L - 0.12
			body.sbox(Vector3(0, y_top(dsp) + 0.025, zf + dsp), Vector3(half_w(dsp) - 0.12, 0.022, 0.1), SL.PAINT, Basis(Vector3.RIGHT, -0.12), 0.25, 10, 4)
		elif sp == 2:
			var dsp := L - 0.24
			var yw := y_top(dsp) + 0.24
			for sd: int in [-1, 1]:
				body.box(Vector3(sd * 0.45, yw - 0.12, zf + dsp), Vector3(0.025, 0.24, 0.12), SL.CARBON)
			body.sbox(Vector3(0, yw, zf + dsp + 0.02), Vector3(half_w(dsp) - 0.1, 0.018, 0.16), SL.CARBON, Basis(Vector3.RIGHT, -0.1), 0.2, 10, 4)
		# --- side mirrors (on the front doors) and door handles
		for k in doors_d.size():
			var dr: Array = doors_d[k]
			var sd: int = dr[2]
			_ensure_door_meshes()
			var dvm: VMesh = door_vm[k]
			var d0: float = dr[0]
			var d1: float = dr[1]
			if absf(d0 - (ws0 + 0.05)) < 0.01 and not is_bus:
				var dmir := d0 + 0.12
				var ym := y_top(dmir) + 0.07
				var xm := half_w(dmir) * gh_in + 0.13
				dvm.sbox(Vector3(sd * xm, ym, zf + dmir), Vector3(0.11, 0.06, 0.05), SL.PAINT, Basis(), 0.35, 10, 6)
				dvm.quad(Vector3(sd * (xm - 0.1), ym - 0.045, zf + dmir + 0.052), Vector3(sd * (xm + 0.1), ym - 0.045, zf + dmir + 0.052),
					Vector3(sd * (xm + 0.1), ym + 0.045, zf + dmir + 0.052), Vector3(sd * (xm - 0.1), ym + 0.045, zf + dmir + 0.052),
					Vector3.BACK, SL.MIRROR)
				dvm.box(Vector3(sd * (xm - 0.1), ym - 0.03, zf + dmir), Vector3(0.12, 0.03, 0.06), SL.TRIM)
			var dh := d1 - 0.2
			var yh := y_top(dh) - 0.1
			if is_truck:
				yh = y_top(dh) - 0.25
			var xh := surf_x(dh, yh) + 0.008
			dvm.box(Vector3(sd * xh, yh, zf + dh), Vector3(0.022, 0.028, 0.15), SL.CHROME if not sporty else SL.PAINT)
		# --- roof equipment
		var dl := (ws1 + r1) * 0.5
		if is_truck:
			dl = (ws1 + bk) * 0.5
		var yr := y_g(dl)
		match String(s["lightbar"]):
			"police", "fire", "ambulance":
				var lw := minf(1.2, hw * 1.3)
				body.box(Vector3(0, yr + 0.04, zf + dl), Vector3(lw, 0.05, 0.26), SL.TRIM)
				body.sbox(Vector3(0, yr + 0.095, zf + dl), Vector3(lw * 0.5 - 0.02, 0.04, 0.11), SL.SIREN, Basis(), 0.3, 12, 4)
				for sd: int in [-1, 1]:
					body.box(Vector3(sd * 0.3, yr + 0.02, zf + dl), Vector3(0.05, 0.04, 0.3), SL.TRIM)
		if s["taxi"]:
			body.box(Vector3(0, yr + 0.09, zf + dl), Vector3(0.44, 0.15, 0.16), SL.SIGN, Basis(), 1.0, VehicleMesh.sub(VehicleMesh.cell(10), 0.0, 0.2, 1.0, 0.8))
			body.box(Vector3(0, yr + 0.012, zf + dl), Vector3(0.3, 0.025, 0.1), SL.TRIM)
		if s["pushbar"]:
			for sd: int in [-1, 1]:
				body.cylinder(Vector3(sd * 0.3, yb0 + 0.12, zf - 0.1), Vector3(sd * 0.3, yt0 + 0.02, zf - 0.1), 0.025, SL.TRIM, 8)
			for yy: float in [yb0 + 0.25, yt0 - 0.05]:
				body.box(Vector3(0, yy, zf - 0.1), Vector3(0.68, 0.05, 0.05), SL.TRIM)
		if is_bus:
			# destination sign above the windshield
			var ds := ws1 + 0.02
			body.quad(Vector3(-hw * 0.7, roof_f - 0.32, zf + ds - 0.04), Vector3(hw * 0.7, roof_f - 0.32, zf + ds - 0.04),
				Vector3(hw * 0.7, roof_f - 0.08, zf + ds - 0.1), Vector3(-hw * 0.7, roof_f - 0.08, zf + ds - 0.1),
				Vector3(0, 0.3, -1).normalized(), SL.SIGN, 1.0, Vector2(0.5, 1.0), Vector2(0.75, 1.0), Vector2(0.75, 0.75), Vector2(0.5, 0.75))

	# ---------------------------------------------------------- interior
	func _interior() -> void:
		var sporty: bool = s["class"] in ["Sports", "Super"]
		if is_bus:
			hip_d = 1.15
		elif int(s["doors"]) >= 4 and not is_truck:
			hip_d = bp - 0.3
		elif is_truck:
			hip_d = bp - 0.42
		else:
			hip_d = bp - 0.26
		floor_y = maxf(hip_y - (0.27 if not (is_truck or is_bus) else 0.45), y_bot(hip_d) + 0.06)
		if is_bus:
			floor_y = float(s["clear"]) + 0.14
		var wi := hw - 0.07
		var bl := y_top(ws0)
		# floor & bulkhead
		var fz0 := zf + ws0 - 0.15
		var fz1 := zf + (float(bed[0]) - 0.02 if not bed.is_empty() else bk)
		body.quad(Vector3(-wi, floor_y, fz0), Vector3(wi, floor_y, fz0), Vector3(wi, floor_y, fz1), Vector3(-wi, floor_y, fz1), Vector3.UP, SL.INTERIOR, 0.5)
		body.quad(Vector3(-wi, floor_y, fz1 - 0.01), Vector3(wi, floor_y, fz1 - 0.01), Vector3(wi, y_top(bk) - 0.01, fz1 - 0.01),
			Vector3(-wi, y_top(bk) - 0.01, fz1 - 0.01), Vector3.FORWARD, SL.INTERIOR, 0.45)
		# dashboard: extruded side profile
		var dx := hw * gh_in - 0.03
		if is_bus:
			dx = hw - 0.1
		var dprof := [Vector2(ws0 - 0.12, bl - 0.02), Vector2(ws0 + 0.36, bl + 0.06), Vector2(ws0 + 0.46, bl - 0.03),
			Vector2(ws0 + 0.42, bl - 0.3), Vector2(ws0 - 0.12, bl - 0.32)]
		if is_bus or is_truck:
			dprof = [Vector2(ws0 - 0.05, bl - 0.03), Vector2(ws0 + 0.4, bl + 0.02), Vector2(ws0 + 0.5, bl - 0.06),
				Vector2(ws0 + 0.45, bl - 0.4), Vector2(ws0 - 0.05, bl - 0.42)]
		for k in dprof.size():
			var a: Vector2 = dprof[k]
			var b: Vector2 = dprof[(k + 1) % dprof.size()]
			var dd := b - a
			var nr := Vector3(0, dd.x, -dd.y).normalized()
			body.quad(Vector3(-dx, a.y, zf + a.x), Vector3(dx, a.y, zf + a.x), Vector3(dx, b.y, zf + b.x), Vector3(-dx, b.y, zf + b.x),
				nr, SL.INTERIOR, 0.6)
		for sd: int in [-1, 1]:
			var poly := PackedVector3Array()
			for a: Vector2 in dprof:
				poly.append(Vector3(sd * dx, a.y, zf + a.x))
			body.polygon(poly, Vector3(sd, 0, 0), SL.INTERIOR, 0.5)
		# gauge cluster facing the driver + centre screen
		var gz := zf + ws0 + 0.41
		var gy := bl - 0.02
		var gx := -seat_x
		body.quad(Vector3(gx - 0.15, gy - 0.07, gz + 0.02), Vector3(gx + 0.15, gy - 0.07, gz + 0.02), Vector3(gx + 0.15, gy + 0.06, gz - 0.02),
			Vector3(gx - 0.15, gy + 0.06, gz - 0.02), Vector3(0, 0.3, 1).normalized(), SL.GAUGES, 1.0,
			Vector2(0.75, 0.25), Vector2(1.0, 0.25), Vector2(1.0, 0.0), Vector2(0.75, 0.0))
		body.sbox(Vector3(gx, gy + 0.075, gz - 0.05), Vector3(0.17, 0.03, 0.08), SL.INTERIOR, Basis(), 0.4, 8, 4, 0.7)
		if not is_bus:
			body.quad(Vector3(-0.11, gy - 0.2, gz + 0.045), Vector3(0.11, gy - 0.2, gz + 0.045), Vector3(0.11, gy - 0.06, gz + 0.03),
				Vector3(-0.11, gy - 0.06, gz + 0.03), Vector3(0, 0.1, 1).normalized(), SL.GAUGES, 1.0,
				Vector2(0.75, 0.25), Vector2(1.0, 0.25), Vector2(1.0, 0.0), Vector2(0.75, 0.0))
			# centre console + gear selector
			var cz0 := zf + ws0 + 0.4
			var cz1 := zf + hip_d + 0.25
			body.sbox(Vector3(0, floor_y + 0.12, (cz0 + cz1) * 0.5), Vector3(0.11, 0.13, (cz1 - cz0) * 0.5), SL.INTERIOR, Basis(), 0.3, 8, 4, 0.6)
			body.cylinder(Vector3(0, floor_y + 0.24, zf + hip_d - 0.3), Vector3(0, floor_y + 0.33, zf + hip_d - 0.33), 0.012, SL.CHROME, 6)
			body.sbox(Vector3(0, floor_y + 0.34, zf + hip_d - 0.335), Vector3(0.025, 0.02, 0.03), SL.TRIM, Basis(), 0.5, 6, 4)
		# rear-view mirror
		var dmr := ws1 + 0.06
		if dmr < r1:
			body.box(Vector3(0, y_g(dmr) - 0.1, zf + dmr), Vector3(0.24, 0.06, 0.02), SL.TRIM)
		# seats
		var seat_slot := SL.SEAT
		var leather := VehicleMesh.cell(6)
		var rows: Array = [hip_d]
		if int(s["seats"]) >= 4:
			rows.append(hip_d + 0.86)
		if is_bus:
			_seat(Vector3(-seat_x, hip_y, zf + hip_d), 0.5, seat_slot, leather)
			var d := 3.3
			while d < L - 1.2:
				if absf(d - (doors_d[1][0] + 0.6)) > 0.9:
					for sd: int in [-1, 1]:
						_seat(Vector3(sd * (hw - 0.52), floor_y + 0.45, zf + d), 0.86, seat_slot, leather)
				d += 0.82
			return
		for r in rows.size():
			var dd: float = rows[r]
			if r == 0:
				for sd: int in [-1, 1]:
					if int(s["seats"]) >= 2 or sd < 0:
						_seat(Vector3(sd * seat_x, hip_y, zf + dd), 0.5 if not sporty else 0.48, seat_slot, leather)
			else:
				_seat(Vector3(0, hip_y + 0.03, zf + dd), (hw - 0.18) * 2.0, seat_slot, leather)
		# parcel shelf
		if s["sedan_c"] and bk < L - 0.3:
			var ds0 := rows[rows.size() - 1] as float + 0.28
			if ds0 < bk:
				var yy := y_top(bk) - 0.03
				body.quad(Vector3(-wi, yy, zf + ds0), Vector3(wi, yy, zf + ds0), Vector3(wi, yy, zf + bk), Vector3(-wi, yy, zf + bk), Vector3.UP, SL.INTERIOR, 0.5)
		# steering wheel
		var hip := Vector3(-seat_x, hip_y, zf + hip_d)
		var tilt := deg_to_rad(25.0 if not (is_truck or is_bus) else 52.0)
		var axis := Vector3(0, sin(tilt), cos(tilt))
		var sc := hip + Vector3(0, 0.22, -0.36)
		var bz := axis
		var bx := Vector3.UP.cross(bz).normalized()
		var by := bz.cross(bx)
		m.steer_xf = Transform3D(Basis(bx, by, bz), sc)
		m.steer_mesh = VehicleMesh.steering_wheel_mesh(0.185 if not (is_truck or is_bus) else 0.23)
		m.steer_ratio = 6.0 if not is_bus else 9.0

	func _seat(hip: Vector3, width: float, slot: int, rect: Rect2) -> void:
		var hw2 := width * 0.5
		body.sbox(hip + Vector3(0, -0.11, 0.02), Vector3(hw2, 0.065, 0.26), slot, Basis(), 0.28, 10, 6, 0.8, rect)
		var bb := Basis(Vector3.RIGHT, deg_to_rad(14.0))
		body.sbox(hip + Vector3(0, 0.25, 0.24), Vector3(hw2, 0.33, 0.07), slot, bb, 0.28, 10, 6, 0.8, rect)
		if width < 0.7:
			body.sbox(hip + Vector3(0, 0.66, 0.34), Vector3(0.13, 0.085, 0.05), slot, bb, 0.35, 8, 4, 0.8, rect)
		body.box(hip + Vector3(0, -0.25, 0.05), Vector3(width * 0.6, 0.18, 0.3), SL.TRIM, Basis(), 0.4)

	# ---------------------------------------------------------- truck box module
	func _truck_box() -> void:
		var bx: Array = s["box"]
		if bx.is_empty():
			return
		var d0: float = bx[0]
		var d1: float = bx[1]
		var top: float = bx[2]
		var wd: float = bx[3]
		var bot := 2.0 * wr + 0.08
		var c := Vector3(0, (top + bot) * 0.5, zf + (d0 + d1) * 0.5)
		var half := Vector3(wd * 0.5, (top - bot) * 0.5, (d1 - d0) * 0.5)
		body.sbox(c, half, SL.PAINT, Basis(), 0.08, 24, 12, 1.0)
		m.boxes.append([c, half * 2.0])
		var zb := zf + d1
		# rear doors seam, handles, lights, bumper
		body.box(Vector3(0, c.y, zb + 0.004), Vector3(0.015, half.y * 1.9, 0.01), SL.TRIM)
		for sd: int in [-1, 1]:
			body.box(Vector3(sd * 0.1, c.y, zb + 0.012), Vector3(0.03, 0.4, 0.02), SL.CHROME)
			body.box(Vector3(sd * (wd * 0.5 - 0.12), bot + 0.12, zb + 0.01), Vector3(0.16, 0.2, 0.03), SL.TAILLIGHT)
			body.box(Vector3(sd * (wd * 0.5 - 0.12), bot + 0.3, zb + 0.01), Vector3(0.16, 0.1, 0.03), SL.INDICATOR)
			m.tail_pos.append(Vector3(sd * (wd * 0.5 - 0.12), bot + 0.12, zb))
			# side marker lights
			for k in 3:
				body.box(Vector3(sd * (wd * 0.5 + 0.005), bot + 0.08, zf + lerpf(d0 + 0.3, d1 - 0.3, k / 2.0)), Vector3(0.012, 0.04, 0.08), SL.INDICATOR)
		body.box(Vector3(0, bot - 0.22, zb - 0.05), Vector3(wd * 0.9, 0.12, 0.12), SL.TRIM)
		body.box(Vector3(0, bot - 0.08, zb - 0.02), Vector3(0.5, 0.11, 0.01), SL.PLATE, Basis(), 1.0, VehicleMesh.sub(VehicleMesh.cell(2), 0.0, 34.0 / 128.0, 1.0, 94.0 / 128.0))
		# chassis rails, tank, mudguards
		var rz0 := zf + L - 0.2
		for sd: int in [-1, 1]:
			body.box(Vector3(sd * 0.45, wr + 0.22, (rz0 + zb) * 0.5), Vector3(0.12, 0.25, zb - rz0), SL.UNDER, Basis(), 0.4)
			var za := zf + fo + wb
			body.box(Vector3(sd * (track * 0.5 + 0.02), 2.0 * wr + 0.04, za), Vector3(tw * 2.2, 0.03, wr * 2.6), SL.TRIM, Basis(), 0.5)
		body.box(Vector3(-wd * 0.32, wr + 0.18, zf + L + 0.4), Vector3(0.45, 0.4, 0.9), SL.CHROME, Basis(), 0.6)
		var cab_back := zf + L
		body.box(Vector3(0, bot - 0.02, (cab_back + zf + d0) * 0.5), Vector3(wd * 0.85, 0.1, maxf(0.05, d0 - L)), SL.UNDER, Basis(), 0.4)
		# livery panels
		match String(s["livery"]):
			"fire":
				for sd: int in [-1, 1]:
					for k in 4:
						var zz := zf + lerpf(d0 + 0.4, d1 - 0.6, k / 3.0)
						body.box(Vector3(sd * (wd * 0.5 + 0.006), c.y - 0.1, zz), Vector3(0.01, half.y * 1.5, 1.1), SL.CHROME, Basis(), 0.9)
				# ladder on the roof
				for sd: int in [-1, 1]:
					body.box(Vector3(sd * 0.32, top + 0.12, c.z), Vector3(0.06, 0.1, half.z * 2.0 - 0.3), SL.CHROME)
				var k2 := 0
				while k2 * 0.35 < half.z * 2.0 - 0.4:
					body.box(Vector3(0, top + 0.12, c.z - half.z + 0.3 + k2 * 0.35), Vector3(0.64, 0.025, 0.025), SL.CHROME)
					k2 += 1
			"ambulance":
				for sd: int in [-1, 1]:
					body.box(Vector3(sd * (wd * 0.5 + 0.004), top - 0.5, c.z), Vector3(0.01, 0.55, 0.55), SL.DECAL, Basis(), 1.0, VehicleMesh.cell(11))
					body.box(Vector3(sd * (wd * 0.5 - 0.15), top + 0.05, zf + d1 - 0.1), Vector3(0.18, 0.08, 0.1), SL.SIREN)
					body.box(Vector3(sd * (wd * 0.5 - 0.15), top + 0.05, zf + d0 + 0.1), Vector3(0.18, 0.08, 0.1), SL.SIREN)
				body.box(Vector3(0, top - 0.5, zb + 0.006), Vector3(0.5, 0.5, 0.01), SL.DECAL, Basis(), 1.0, VehicleMesh.cell(11))
				# rear door windows
				for sd: int in [-1, 1]:
					glass.quad(Vector3(sd * 0.15, top - 0.35, zb + 0.006), Vector3(sd * 0.7, top - 0.35, zb + 0.006),
						Vector3(sd * 0.7, top - 0.75, zb + 0.006), Vector3(sd * 0.15, top - 0.75, zb + 0.006), Vector3.BACK, 0)

	func _livery() -> void:
		var lv: String = s["livery"]
		match lv:
			"police":
				var d_end := 0.0
				for dr: Array in doors_d:
					d_end = maxf(d_end, float(dr[1]))
				m.livery_a = Vector4(zf + ws0 + 0.04, zf + d_end + 0.02, y_bot(hip_d) + 0.06, belt_f - 0.03)
				m.livery_b = Vector4(zf + ws1 - 0.05, zf + r1 + 0.05, belt_f + 0.25, 9.0)
				for k in doors_d.size():
					var dr: Array = doors_d[k]
					var sd: int = dr[2]
					var d0: float = dr[0]
					var d1: float = dr[1]
					if absf(d0 - (ws0 + 0.05)) < 0.01:
						side_patch(door_vm[k], d0 + 0.08, d1 - 0.06, -0.33, -0.15, SL.DECAL, VehicleMesh.sub(VehicleMesh.cell(13), 0.0, 0.25, 1.0, 0.72), sd, true, 4, 1, 0.006)
					else:
						var dc := (d0 + d1) * 0.5
						side_patch(door_vm[k], dc - 0.14, dc + 0.14, -0.4, -0.12, SL.DECAL, VehicleMesh.cell(9), sd, true, 2, 1, 0.006)
			"ambulance":
				m.livery_a = Vector4(-99.0, 99.0, 0.98, 1.16)
				m.livery_b = Vector4(-99.0, 99.0, 1.24, 1.3)
			"fire":
				m.livery_a = Vector4(-99.0, 99.0, 1.2, 1.3)
				for k in doors_d.size():
					var dr: Array = doors_d[k]
					var dc := (float(dr[0]) + float(dr[1])) * 0.5
					side_patch(door_vm[k], dc - 0.2, dc + 0.2, -0.75, -0.35, SL.DECAL, VehicleMesh.cell(12), int(dr[2]), true, 2, 1, 0.006)
			"bus":
				m.livery_a = Vector4(-99.0, 99.0, -1.0, 0.82)
				m.livery_b = Vector4(-99.0, 99.0, 1.13, 1.2)
		var cls: String = s["class"]
		var id: String = s["id"]
		match id:
			"velo":
				m.seat_col = Color(0.32, 0.05, 0.04)
				m.rim_col = Color(0.1, 0.1, 0.11)
			"kestrel":
				m.seat_col = Color(0.42, 0.3, 0.2)
				m.rim_col = Color(0.2, 0.2, 0.22)
			"terra":
				m.seat_col = Color(0.36, 0.3, 0.24)
			"police", "police_suv":
				m.rim_col = Color(0.12, 0.12, 0.13)
		if cls == "Truck" or cls == "Bus" or cls == "Van":
			m.rim_col = Color(0.6, 0.6, 0.62)

	# ---------------------------------------------------------- wheels, seats, physics data
	func _wheels() -> void:
		var sidewall := tw * (0.4 if s["class"] in ["Sports", "Super"] else (0.62 if s["class"] in ["SUV", "Pickup"] else 0.52))
		if is_bus or is_truck:
			sidewall = tw * 0.75
		var style: int = s["rims"]
		if s["class"] in ["Sports", "Super"]:
			style = 1 if s["id"] == "velo" else 3
		m.wheel_mesh = VehicleMesh.wheel_mesh(wr, tw, sidewall, style)
		var dual := is_bus or is_truck
		m.wheel_mesh_rear = VehicleMesh.wheel_mesh(wr, tw, sidewall, style, dual) if dual else m.wheel_mesh
		var dr: int = s["drive"]
		for ax in 2:
			var zz := zf + fo + (0.0 if ax == 0 else wb)
			for sd: int in [-1, 1]:
				var x := track * 0.5 * sd
				if dual and ax == 1:
					x = (track * 0.5 + tw * 0.5) * sd
				var drive := (dr == VehicleSpecs.Drive.AWD) or (dr == VehicleSpecs.Drive.FWD and ax == 0) or (dr == VehicleSpecs.Drive.RWD and ax == 1)
				m.wheels.append({"pos": Vector3(x, wr, zz), "r": wr, "steer": ax == 0, "drive": drive, "side": sd, "rear": ax == 1})

	func _seats() -> void:
		var front_door := {-1: -1, 1: -1}
		var rear_door := {-1: -1, 1: -1}
		for k in doors_d.size():
			var dr: Array = doors_d[k]
			if absf(float(dr[0]) - (ws0 + 0.05)) < 0.01 or (is_bus and k == 0):
				front_door[int(dr[2])] = k
			else:
				rear_door[int(dr[2])] = k
		var anim := "drive"
		var hip := Vector3(-seat_x, hip_y, zf + hip_d)
		var exit_side := -1
		var exit_d := hip_d - 0.05
		if is_bus:
			exit_side = 1
			exit_d = 0.85
		var ex := Vector3(exit_side * (hw + flare + 0.55), 0.0, zf + exit_d)
		m.seats.append({"hip": hip, "door": front_door[exit_side if is_bus else -1], "exit": ex, "anim": anim})
		if int(s["seats"]) >= 2 and not is_bus:
			m.seats.append({"hip": Vector3(seat_x, hip_y, zf + hip_d), "door": front_door[1], "exit": Vector3(hw + flare + 0.55, 0.0, zf + exit_d), "anim": "sit"})
		if int(s["seats"]) >= 4:
			for sd: int in [-1, 1]:
				m.seats.append({"hip": Vector3(sd * seat_x, hip_y + 0.03, zf + hip_d + 0.86), "door": rear_door[sd],
					"exit": Vector3(sd * (hw + flare + 0.55), 0.0, zf + hip_d + 0.8), "anim": "sit"})
		m.eye = hip + Vector3(0.0, 0.7, 0.02)
		var front_share := 0.56
		match String(s["class"]):
			"Super":
				front_share = 0.42
			"Sports":
				front_share = 0.5
			"Bus":
				front_share = 0.36
			"Truck", "Emergency":
				front_share = 0.5 if is_truck else 0.55
		m.com = Vector3(0.0, float(s["cog"]), zf + fo + wb * (1.0 - front_share))

	func _hulls() -> void:
		var lower := PackedVector3Array()
		var nseg := 10
		for k in nseg + 1:
			var d := L * k / nseg
			var p := section(d, false)
			for j: int in [0, 3, 5, 7, 9, 12]:
				var q := p[j]
				if j == 0 or j == 3:
					q.y += 0.03
				lower.append(q)
				if q.x > 0.001:
					lower.append(Vector3(-q.x, q.y, q.z))
		m.hulls.append(lower)
		var gh := PackedVector3Array()
		for k in 7:
			var d := lerpf(ws0, bk, k / 6.0)
			var p := gh_section(d)
			for j: int in [0, 2, 4, 6]:
				var q := p[j]
				gh.append(q)
				if q.x > 0.001:
					gh.append(Vector3(-q.x, q.y, q.z))
		m.hulls.append(gh)
