class_name BoatBuilder
extends RefCounted
## Procedural sport boat: deep-vee planing hull with spray rails and a raked stem, foredeck,
## open cockpit with console, wrap-around windscreen, seats, twin outboards and bow rail.
## Origin: hull centre at the waterline (y = 0); the boat floats with ~0.4 m draft.

const SL := VMesh.Slot


static func build(s: Dictionary) -> VehicleMesh.Model:
	var m := VehicleMesh.Model.new()
	m.spec = s
	var L: float = s["L"]
	var B: float = s["W"]
	var zb := -L * 0.5
	var vm := VMesh.new()
	var gl := VMesh.new()
	var N := 26
	var rings: Array = []
	for i in N + 1:
		var t := float(i) / N
		rings.append(_hull_section(t, L, B, zb))
	# loft hull (right side then mirrored)
	for sd: int in [1, -1]:
		for i in N:
			var a: PackedVector3Array = rings[i]
			var b: PackedVector3Array = rings[i + 1]
			for j in a.size() - 1:
				var p0 := a[j]
				var p1 := b[j]
				var p2 := b[j + 1]
				var p3 := a[j + 1]
				if sd < 0:
					p0.x = -p0.x
					p1.x = -p1.x
					p2.x = -p2.x
					p3.x = -p3.x
				var nr := (p3 - p0 + p2 - p1).cross(p1 - p0 + p2 - p3)
				if nr.length_squared() < 1e-10:
					continue
				nr = nr.normalized()
				# orient outward (away from the hull centre line)
				var cen := Vector3(0, 0.2, (p0.z + p2.z) * 0.5)
				if nr.dot((p0 + p2) * 0.5 - cen) < 0.0:
					nr = -nr
				var slot := SL.CHROME if j == a.size() - 2 else SL.HULL
				vm.quad(p0, p1, p2, p3, nr, slot, 0.95)
	# transom
	var last: PackedVector3Array = rings[N]
	var tr := PackedVector3Array()
	for q in last:
		tr.append(q)
	for k in range(last.size() - 1, -1, -1):
		var q := last[k]
		if q.x > 0.001:
			tr.append(Vector3(-q.x, q.y, q.z))
	vm.polygon(tr, Vector3.BACK, SL.HULL, 0.9)
	# deck: foredeck surface and cockpit
	var z_ws := zb + L * 0.36
	var sole := 0.18
	for i in N:
		var a: PackedVector3Array = rings[i]
		var b: PackedVector3Array = rings[i + 1]
		var ga := a[a.size() - 1]
		var gb := b[b.size() - 1]
		var zm := (ga.z + gb.z) * 0.5
		if zm < z_ws:
			var crown_a := ga.y + 0.06
			var crown_b := gb.y + 0.06
			for sd: int in [1, -1]:
				vm.quad(Vector3(ga.x * sd, ga.y, ga.z), Vector3(gb.x * sd, gb.y, gb.z), Vector3(0, crown_b, gb.z), Vector3(0, crown_a, ga.z),
					Vector3(0, 1, 0), SL.GELCOAT, 1.0)
		else:
			for sd: int in [1, -1]:
				# cockpit inner wall and coaming
				var ia := Vector3((ga.x - 0.16) * sd, ga.y, ga.z)
				var ib := Vector3((gb.x - 0.16) * sd, gb.y, gb.z)
				vm.quad(Vector3(ga.x * sd, ga.y, ga.z), Vector3(gb.x * sd, gb.y, gb.z), ib, ia, Vector3.UP, SL.GELCOAT, 1.0)
				vm.quad(ia, ib, Vector3(ib.x, sole, ib.z), Vector3(ia.x, sole, ia.z), Vector3(-sd, 0, 0), SL.INTERIOR, 0.7)
			vm.quad(Vector3(-(ga.x - 0.16), sole, ga.z), Vector3(ga.x - 0.16, sole, ga.z), Vector3(gb.x - 0.16, sole, gb.z),
				Vector3(-(gb.x - 0.16), sole, gb.z), Vector3.UP, SL.WOOD, 0.8)
	# cockpit front bulkhead
	var cw := B * 0.5 - 0.2
	vm.quad(Vector3(-cw, sole, z_ws), Vector3(cw, sole, z_ws), Vector3(cw, 0.78, z_ws), Vector3(-cw, 0.78, z_ws), Vector3.BACK, SL.INTERIOR, 0.7)
	# console, windscreen, seats, rear bench
	vm.sbox(Vector3(0.48, 0.55, z_ws + 0.45), Vector3(0.34, 0.37, 0.3), SL.GELCOAT, Basis(), 0.25, 10, 6)
	vm.quad(Vector3(0.24, 0.9, z_ws + 0.25), Vector3(0.72, 0.9, z_ws + 0.25), Vector3(0.72, 0.94, z_ws + 0.45), Vector3(0.24, 0.94, z_ws + 0.45),
		Vector3(0, 1, 0.3).normalized(), SL.GAUGES, 1.0, Vector2(0.75, 0.25), Vector2(1.0, 0.25), Vector2(1.0, 0.0), Vector2(0.75, 0.0))
	var arc := 14
	for k in arc:
		var a0 := lerpf(-1.25, 1.25, float(k) / arc)
		var a1 := lerpf(-1.25, 1.25, float(k + 1) / arc)
		var r := B * 0.5 - 0.18
		var p0 := Vector3(sin(a0) * r, 0.8, z_ws + 0.05 - cos(a0) * 0.35 + 0.35)
		var p1 := Vector3(sin(a1) * r, 0.8, z_ws + 0.05 - cos(a1) * 0.35 + 0.35)
		gl.quad(p0, p1, p1 + Vector3(0, 0.38, 0.22), p0 + Vector3(0, 0.38, 0.22), (Vector3(sin((a0 + a1) * 0.5), 0.6, -cos((a0 + a1) * 0.5))).normalized(), 0)
	var seat := VehicleMesh.cell(6)
	for sd: int in [-1, 1]:
		vm.sbox(Vector3(sd * 0.48, 0.55, z_ws + 1.25), Vector3(0.26, 0.08, 0.25), SL.SEAT, Basis(), 0.3, 10, 6, 0.9, seat)
		vm.sbox(Vector3(sd * 0.48, 0.85, z_ws + 1.48), Vector3(0.26, 0.28, 0.07), SL.SEAT, Basis(Vector3.RIGHT, 0.2), 0.3, 10, 6, 0.9, seat)
		vm.box(Vector3(sd * 0.48, 0.36, z_ws + 1.25), Vector3(0.3, 0.36, 0.3), SL.GELCOAT, Basis(), 0.8)
	vm.sbox(Vector3(0, 0.45, zb + L - 0.6), Vector3(B * 0.5 - 0.3, 0.1, 0.3), SL.SEAT, Basis(), 0.3, 12, 6, 0.9, seat)
	vm.sbox(Vector3(0, 0.72, zb + L - 0.32), Vector3(B * 0.5 - 0.3, 0.25, 0.08), SL.SEAT, Basis(Vector3.RIGHT, 0.15), 0.3, 12, 6, 0.9, seat)
	# steering wheel on the console
	var sw_c := Vector3(0.48, 0.98, z_ws + 0.82)
	var axis := Vector3(0, 0.6, 0.8).normalized()
	var bx := Vector3.UP.cross(axis).normalized()
	m.steer_xf = Transform3D(Basis(bx, axis.cross(bx), axis), sw_c)
	m.steer_mesh = VehicleMesh.steering_wheel_mesh(0.17)
	m.steer_ratio = 3.0
	# twin outboards
	var zt := zb + L
	for sd: int in [-1, 1]:
		var x := sd * 0.42
		vm.sbox(Vector3(x, 0.62, zt + 0.32), Vector3(0.2, 0.3, 0.26), SL.TRIM, Basis(), 0.35, 10, 6, 1.0)
		vm.box(Vector3(x, 0.1, zt + 0.36), Vector3(0.12, 0.7, 0.16), SL.TRIM, Basis(), 0.8)
		vm.box(Vector3(x, -0.3, zt + 0.36), Vector3(0.1, 0.1, 0.4), SL.TRIM, Basis(), 0.7)
		vm.cylinder(Vector3(x, -0.3, zt + 0.58), Vector3(x, -0.3, zt + 0.64), 0.17, SL.CHROME, 10)
		vm.box(Vector3(x, 0.3, zt + 0.05), Vector3(0.14, 0.12, 0.12), SL.DISC, Basis(), 0.7)
	# bow rail and nav lights
	for sd: int in [-1, 1]:
		var pts: Array[Vector3] = []
		for k in 6:
			var t := 0.03 + k * 0.06
			var sec: PackedVector3Array = _hull_section(t, L, B, zb)
			var g := sec[sec.size() - 1]
			pts.append(Vector3((g.x - 0.07) * sd, g.y + 0.32, g.z))
		for k in pts.size() - 1:
			vm.cylinder(pts[k], pts[k + 1], 0.014, SL.CHROME, 6)
			vm.cylinder(pts[k], pts[k] - Vector3(0, 0.3, 0), 0.012, SL.CHROME, 5)
		var nl := _hull_section(0.08, L, B, zb)
		var gg := nl[nl.size() - 1]
		vm.box(Vector3((gg.x - 0.02) * sd, gg.y + 0.04, gg.z), Vector3(0.04, 0.03, 0.06), SL.LAMP)
	vm.cylinder(Vector3(0, 0.75, zt - 0.2), Vector3(0, 1.75, zt - 0.2), 0.02, SL.CHROME, 6)
	vm.sbox(Vector3(0, 1.78, zt - 0.2), Vector3(0.035, 0.04, 0.035), SL.LAMP, Basis(), 0.5, 6, 4)
	m.body = ArrayMesh.new()
	vm.commit(m.body, null, "body")
	gl.commit(m.body, null, "glass")
	var hip := Vector3(0.48, 0.66, z_ws + 1.22)
	m.seats.append({"hip": hip, "door": -1, "exit": Vector3(-B * 0.5 - 0.9, 0.0, z_ws + 1.2), "anim": "drive"})
	m.seats.append({"hip": Vector3(-0.48, 0.66, z_ws + 1.22), "door": -1, "exit": Vector3(-B * 0.5 - 0.9, 0.0, z_ws + 1.6), "anim": "sit"})
	m.eye = hip + Vector3(0, 0.95, 0.05)
	m.com = Vector3(0, -0.05, 0.6)
	m.half_ext = Vector3(B * 0.5, 0.6, L * 0.5)
	m.length = L
	var hull := PackedVector3Array()
	for i in range(0, N + 1, 2):
		for q: Vector3 in rings[i]:
			hull.append(q)
			if q.x > 0.001:
				hull.append(Vector3(-q.x, q.y, q.z))
	m.hulls.append(hull)
	var buoy: Array[Vector3] = []
	for zz: float in [-0.42, -0.2, 0.05, 0.28, 0.46]:
		for xx: float in [-0.32, 0.32]:
			buoy.append(Vector3(xx * B, -0.25, zz * L))
	m.extra = {"buoy": buoy, "prop": Vector3(0, -0.3, zt + 0.5), "rudder": Vector3(0, -0.2, zt + 0.3),
		"board": [[Vector3(0.0, sole + 0.02, zt - 1.2)], [Vector3(0.75, sole + 0.02, z_ws + 2.3)], [Vector3(-0.75, sole + 0.02, z_ws + 2.3)]],
		"route": [Vector3(0.0, sole + 0.02, z_ws + 2.0), Vector3(0.0, sole + 0.02, z_ws + 0.85), Vector3(0.48, sole + 0.02, z_ws + 0.85)]}
	m.head_pos.append(Vector3(0, 0.95, zb + 0.4))
	m.seat_col = Color(0.85, 0.83, 0.78)
	m.interior_col = Color(0.75, 0.74, 0.7)
	return m


## Half section of the hull at t (0 = bow, 1 = transom): keel, chine, spray rail, topside, gunwale.
static func _hull_section(t: float, L: float, B: float, zb: float) -> PackedVector3Array:
	var z := zb + t * L
	var bow := clampf(t / 0.48, 0.0, 1.0)
	var b := B * 0.5 * (1.0 - pow(1.0 - bow, 2.2)) * (1.0 - 0.04 * t)
	b = maxf(b, 0.015)
	var keel := -0.48 + 0.72 * pow(1.0 - clampf(t / 0.32, 0.0, 1.0), 2.0)
	var dead := tan(deg_to_rad(lerpf(42.0, 19.0, bow)))
	var chine := keel + 0.86 * b * dead
	var sheer := 0.74 + 0.26 * pow(1.0 - t, 2.0)
	var p := PackedVector3Array()
	p.append(Vector3(0, keel, z))
	p.append(Vector3(b * 0.5, keel + 0.5 * b * dead, z))
	p.append(Vector3(b * 0.86, chine, z))
	p.append(Vector3(b * 0.94, chine + 0.015, z))
	p.append(Vector3(b, minf(chine + 0.2, sheer - 0.05), z))
	p.append(Vector3(b, sheer - 0.04, z))
	p.append(Vector3(b - 0.01, sheer, z))
	return p
