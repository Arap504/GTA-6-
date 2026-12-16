class_name BikeBuilder
extends RefCounted
## Procedural sport motorcycle: twin-spar frame, faired body, tank, seat, tail, forks and
## clip-on bars on a steering node that rotates about the raked fork axis.

const SL := VMesh.Slot


static func build(s: Dictionary) -> VehicleMesh.Model:
	var m := VehicleMesh.Model.new()
	m.spec = s
	var wb: float = s["wb"]
	var wr: float = s["wr"]
	var zf := -wb * 0.5
	var zr := wb * 0.5
	var rake := deg_to_rad(24.0)
	var fork_dir := Vector3(0, -cos(rake), -sin(rake))
	var fork_len := 0.68
	var axle_f := Vector3(0, wr, zf)
	var head := axle_f - fork_dir * fork_len
	var pivot := Vector3(0, 0.45, 0.1)
	var vm := VMesh.new()
	var gl := VMesh.new()
	# frame spars and swingarm
	for sd: int in [-1, 1]:
		var a := head + Vector3(sd * 0.07, -0.02, 0.05)
		var b := pivot + Vector3(sd * 0.12, 0.08, 0.0)
		vm.cylinder(a, b, 0.035, SL.RIM, 6)
		vm.cylinder(pivot + Vector3(sd * 0.11, 0, 0), Vector3(sd * 0.1, wr, zr), 0.03, SL.RIM, 6)
	vm.cylinder(Vector3(0.14, wr, zr), Vector3(-0.14, wr, zr), 0.022, SL.CHROME, 6)
	# engine block
	vm.sbox(Vector3(0, 0.47, -0.12), Vector3(0.2, 0.17, 0.22), SL.DISC, Basis(Vector3.RIGHT, 0.15), 0.25, 10, 6, 0.7)
	for k in 4:
		vm.cylinder(Vector3(-0.15 + k * 0.1, 0.62, -0.26), Vector3(-0.15 + k * 0.1, 0.76, -0.34), 0.04, SL.DISC, 8, -1.0, true, 0.6)
	# exhaust
	vm.cylinder(Vector3(0.05, 0.32, -0.28), Vector3(0.14, 0.28, 0.25), 0.03, SL.CHROME, 8)
	vm.cylinder(Vector3(0.14, 0.28, 0.25), Vector3(0.17, 0.46, 0.62), 0.055, SL.CHROME, 10, 0.045)
	# fairings
	var paint := SL.PAINT
	vm.sbox(Vector3(0, 0.62, -0.38), Vector3(0.2, 0.19, 0.26), paint, Basis(Vector3.RIGHT, 0.35), 0.45, 14, 8)
	vm.sbox(Vector3(0, 0.88, -0.62), Vector3(0.19, 0.15, 0.2), paint, Basis(Vector3.RIGHT, -0.3), 0.5, 14, 8)
	vm.sbox(Vector3(0, 0.98, -0.14), Vector3(0.17, 0.11, 0.25), paint, Basis(Vector3.RIGHT, 0.12), 0.5, 14, 8)
	vm.sbox(Vector3(0, 0.88, 0.2), Vector3(0.12, 0.04, 0.2), SL.SEAT, Basis(Vector3.RIGHT, -0.06), 0.35, 10, 6, 0.9, VehicleMesh.cell(6))
	vm.sbox(Vector3(0, 0.9, 0.5), Vector3(0.1, 0.07, 0.22), paint, Basis(Vector3.RIGHT, -0.28), 0.4, 12, 6)
	vm.sbox(Vector3(0, 0.62, 0.58), Vector3(0.11, 0.025, 0.2), SL.TRIM, Basis(Vector3.RIGHT, -0.5), 0.4, 8, 4)
	# lights
	vm.sbox(Vector3(0, 0.86, -0.81), Vector3(0.1, 0.045, 0.02), SL.HEADLIGHT, Basis(Vector3.RIGHT, -0.35), 0.4, 10, 4, 1.0, VehicleMesh.cell(4))
	vm.box(Vector3(0, 0.96, 0.72), Vector3(0.12, 0.04, 0.02), SL.TAILLIGHT, Basis(Vector3.RIGHT, -0.28))
	for sd: int in [-1, 1]:
		vm.box(Vector3(sd * 0.13, 0.9, 0.72), Vector3(0.05, 0.025, 0.03), SL.INDICATOR)
		vm.box(Vector3(sd * 0.17, 0.86, -0.72), Vector3(0.05, 0.025, 0.03), SL.INDICATOR)
		vm.sbox(Vector3(sd * 0.2, 1.03, -0.62), Vector3(0.05, 0.03, 0.02), SL.TRIM, Basis(), 0.4, 6, 4)
	vm.box(Vector3(0, 0.78, 0.74), Vector3(0.18, 0.09, 0.01), SL.PLATE, Basis(Vector3.RIGHT, 0.4), 1.0, VehicleMesh.sub(VehicleMesh.cell(2), 0.0, 34.0 / 128.0, 1.0, 94.0 / 128.0))
	# windscreen
	var w0 := Vector3(0, 1.0, -0.66)
	gl.quad(w0 + Vector3(-0.15, 0, 0), w0 + Vector3(0.15, 0, 0), w0 + Vector3(0.12, 0.13, 0.12), w0 + Vector3(-0.12, 0.13, 0.12),
		Vector3(0, 0.7, -0.7).normalized(), 0)
	# steering assembly (pivot at the steering head, rotates about the fork axis)
	var st := VMesh.new()
	for sd: int in [-1, 1]:
		var top := Vector3(sd * 0.1, 0.05, 0.0)
		st.cylinder(top, top + fork_dir * (fork_len - 0.02), 0.028, SL.CHROME, 8)
		st.cylinder(Vector3(sd * 0.09, 0.04, -0.02), Vector3(sd * 0.32, 0.02, 0.07), 0.016, SL.TRIM, 6)
		st.cylinder(Vector3(sd * 0.24, 0.025, 0.04), Vector3(sd * 0.33, 0.02, 0.075), 0.022, SL.RUBBER, 8)
	st.box(Vector3(0, 0.04, 0.0), Vector3(0.26, 0.04, 0.08), SL.RIM)
	var fender_c := fork_dir * fork_len + Vector3(0, wr + 0.05, 0)
	st.sbox(fender_c, Vector3(0.07, 0.03, 0.2), paint, Basis(Vector3.RIGHT, 0.2), 0.4, 8, 4)
	m.body = ArrayMesh.new()
	vm.commit(m.body, null, "body")
	gl.commit(m.body, null, "glass")
	m.steer_mesh = ArrayMesh.new()
	st.commit(m.steer_mesh)
	m.steer_xf = Transform3D(Basis(), head)
	m.steer_axis = fork_dir
	m.steer_ratio = 1.0
	m.wheel_mesh = VehicleMesh.wheel_mesh(wr, 0.12, 0.075, 1)
	m.wheel_mesh_rear = VehicleMesh.wheel_mesh(wr, float(s["tw"]), 0.09, 1)
	m.wheels.append({"pos": Vector3(0, wr, zf), "r": wr, "steer": true, "drive": false, "side": 0, "rear": false})
	m.wheels.append({"pos": Vector3(0, wr, zr), "r": wr, "steer": false, "drive": true, "side": 0, "rear": true})
	var hip := Vector3(0, float(s["hip"]), 0.16)
	m.seats.append({"hip": hip, "door": -1, "exit": Vector3(-0.85, 0, 0.1), "anim": "ride"})
	m.eye = hip + Vector3(0, 0.6, -0.4)
	m.com = Vector3(0, float(s["cog"]), 0.02)
	m.half_ext = Vector3(0.3, 0.55, wb * 0.5 + 0.35)
	m.length = s["L"]
	var hull := PackedVector3Array()
	for zz: float in [zf - 0.3, -0.3, 0.3, zr + 0.25]:
		for yy: float in [0.38, 1.05]:
			for xx: float in [-0.2, 0.2]:
				hull.append(Vector3(xx, yy, zz))
	m.hulls.append(hull)
	m.head_pos.append(Vector3(0, 0.86, -0.83))
	m.tail_pos.append(Vector3(0, 0.96, 0.73))
	m.exhaust_pos.append(Vector3(0.17, 0.46, 0.66))
	m.extra = {"fork_dir": fork_dir, "fork_len": fork_len, "head": head}
	m.rim_col = Color(0.12, 0.12, 0.13)
	m.seat_col = Color(0.08, 0.08, 0.08)
	return m
