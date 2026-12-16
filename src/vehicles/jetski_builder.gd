class_name JetskiBuilder
extends RefCounted
## Procedural jet ski (personal watercraft): short planing hull with a sharp bow, footwells on
## both sides, a raised saddle, a hood over the engine, steering column with handlebars, a jet
## nozzle at the stern and a racing stripe. Origin: hull centre at the waterline (y = 0).

const SL := VMesh.Slot


static func build(s: Dictionary) -> VehicleMesh.Model:
	var m := VehicleMesh.Model.new()
	m.spec = s
	var L: float = s["L"]
	var B: float = s["W"]
	var zb := -L * 0.5
	var vm := VMesh.new()
	var gl := VMesh.new()
	var N := 22
	var rings: Array = []
	for i in N + 1:
		rings.append(_section(float(i) / N, L, B, zb))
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
				var cen := Vector3(0, 0.1, (p0.z + p2.z) * 0.5)
				if nr.dot((p0 + p2) * 0.5 - cen) < 0.0:
					nr = -nr
				# lower hull dark, topsides in the paint, a light stripe along the rail
				var slot := SL.TRIM if j < 2 else (SL.PAINT2 if j == a.size() - 2 else SL.HULL)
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
	vm.polygon(tr, Vector3.BACK, SL.TRIM, 0.9)
	# deck: crowned top over the bow, footwells either side of the saddle further back
	var z_well := zb + L * 0.36
	var foot := 0.2
	for i in N:
		var a: PackedVector3Array = rings[i]
		var b: PackedVector3Array = rings[i + 1]
		var ga := a[a.size() - 1]
		var gb := b[b.size() - 1]
		var zm := (ga.z + gb.z) * 0.5
		if zm < z_well or zm > zb + L - 0.28:
			for sd: int in [1, -1]:
				vm.quad(Vector3(ga.x * sd, ga.y, ga.z), Vector3(gb.x * sd, gb.y, gb.z), Vector3(0, gb.y + 0.08, gb.z), Vector3(0, ga.y + 0.08, ga.z),
					Vector3.UP, SL.GELCOAT, 1.0)
		else:
			for sd: int in [1, -1]:
				var ia := Vector3((ga.x - 0.07) * sd, ga.y, ga.z)
				var ib := Vector3((gb.x - 0.07) * sd, gb.y, gb.z)
				vm.quad(Vector3(ga.x * sd, ga.y, ga.z), Vector3(gb.x * sd, gb.y, gb.z), ib, ia, Vector3.UP, SL.GELCOAT, 1.0)
				vm.quad(ia, ib, Vector3(ib.x, foot, ib.z), Vector3(ia.x, foot, ia.z), Vector3(-sd, 0, 0), SL.RUBBER, 0.7)
				vm.quad(Vector3(0.2 * sd, foot, ga.z), Vector3(ia.x, foot, ga.z), Vector3(ib.x, foot, gb.z), Vector3(0.2 * sd, foot, gb.z), Vector3.UP, SL.RUBBER, 0.75)
	# central tunnel under the saddle
	var z0 := z_well
	var z1 := zb + L - 0.28
	vm.sbox(Vector3(0, 0.33, (z0 + z1) * 0.5), Vector3(0.21, 0.14, (z1 - z0) * 0.5), SL.HULL, Basis(), 0.3, 10, 6, 0.9)
	# saddle
	var seat := VehicleMesh.cell(6)
	vm.sbox(Vector3(0, 0.53, z0 + 0.72), Vector3(0.19, 0.07, 0.6), SL.SEAT, Basis(), 0.45, 12, 8, 0.9, seat)
	vm.sbox(Vector3(0, 0.6, z0 + 1.2), Vector3(0.18, 0.05, 0.14), SL.SEAT, Basis(Vector3.RIGHT, -0.15), 0.45, 10, 6, 0.9, seat)
	# hood over the engine, glovebox lid and a small tinted screen
	vm.sbox(Vector3(0, 0.5, zb + L * 0.24), Vector3(0.36, 0.14, 0.42), SL.HULL, Basis(Vector3.RIGHT, -0.12), 0.5, 12, 8, 1.0)
	vm.sbox(Vector3(0, 0.62, zb + L * 0.3), Vector3(0.24, 0.06, 0.2), SL.PAINT2, Basis(Vector3.RIGHT, -0.18), 0.5, 10, 6, 1.0)
	var sc := zb + L * 0.33
	gl.quad(Vector3(-0.2, 0.68, sc - 0.02), Vector3(0.2, 0.68, sc - 0.02), Vector3(0.17, 0.86, sc + 0.1), Vector3(-0.17, 0.86, sc + 0.1),
		Vector3(0, 0.55, -0.83).normalized(), 0)
	# steering column, gauge pod
	var head := Vector3(0, 0.78, z0 + 0.04)
	vm.cylinder(Vector3(0, 0.58, z0 - 0.08), head, 0.06, SL.TRIM, 10)
	vm.quad(Vector3(-0.08, 0.83, sc + 0.12), Vector3(0.08, 0.83, sc + 0.12), Vector3(0.08, 0.86, sc + 0.2), Vector3(-0.08, 0.86, sc + 0.2),
		Vector3(0, 1, 0.3).normalized(), SL.GAUGES, 1.0, Vector2(0.75, 0.25), Vector2(1.0, 0.25), Vector2(1.0, 0.0), Vector2(0.75, 0.0))
	# handlebars (they turn with the steering)
	var st := VMesh.new()
	st.cylinder(Vector3(-0.36, 0.06, 0.04), Vector3(0.36, 0.06, 0.04), 0.017, SL.CHROME, 8)
	st.box(Vector3(0, 0.03, 0.0), Vector3(0.14, 0.06, 0.1), SL.TRIM)
	for sd: float in [-1.0, 1.0]:
		st.cylinder(Vector3(sd * 0.25, 0.06, 0.04), Vector3(sd * 0.38, 0.06, 0.05), 0.026, SL.RUBBER, 8)
	m.steer_mesh = ArrayMesh.new()
	st.commit(m.steer_mesh)
	m.steer_xf = Transform3D(Basis(), head)
	m.steer_axis = Vector3(0, 1, 0.25).normalized()
	m.steer_ratio = 1.0
	# jet nozzle, reboarding step, grab handle
	var zt := zb + L
	vm.cylinder(Vector3(0, -0.06, zt - 0.1), Vector3(0, -0.06, zt + 0.16), 0.09, SL.CHROME, 10, 0.075)
	vm.box(Vector3(0, 0.05, zt + 0.06), Vector3(0.36, 0.03, 0.16), SL.TRIM)
	vm.cylinder(Vector3(-0.12, 0.62, z0 + 1.38), Vector3(0.12, 0.62, z0 + 1.38), 0.016, SL.CHROME, 6)
	# nav light
	vm.box(Vector3(0, 0.42, zb + 0.12), Vector3(0.05, 0.03, 0.05), SL.LAMP)
	m.body = ArrayMesh.new()
	vm.commit(m.body, null, "body")
	gl.commit(m.body, null, "glass")
	var hip := Vector3(0, float(s["hip"]), z0 + 0.55)
	m.seats.append({"hip": hip, "door": -1, "exit": Vector3(-B * 0.5 - 0.7, 0.0, z0 + 0.5), "anim": "ride"})
	m.seats.append({"hip": hip + Vector3(0, 0.03, 0.5), "door": -1, "exit": Vector3(B * 0.5 + 0.7, 0.0, z0 + 1.0), "anim": "ride"})
	m.eye = hip + Vector3(0, 0.75, -0.25)
	m.com = Vector3(0, 0.05, 0.25)
	m.half_ext = Vector3(B * 0.5, 0.45, L * 0.5)
	m.length = L
	var hull := PackedVector3Array()
	for i in range(0, N + 1, 2):
		for q: Vector3 in rings[i]:
			hull.append(q)
			if q.x > 0.001:
				hull.append(Vector3(-q.x, q.y, q.z))
	m.hulls.append(hull)
	var buoy: Array[Vector3] = []
	for zz: float in [-0.4, -0.15, 0.1, 0.35]:
		for xx: float in [-0.3, 0.3]:
			buoy.append(Vector3(xx * B, -0.12, zz * L))
	m.extra = {"buoy": buoy, "buoy_d": 0.16, "prop": Vector3(0, -0.1, zt - 0.05), "rudder": Vector3(0, -0.1, zt),
		"board": [[Vector3(0.38, foot + 0.02, z0 + 0.7)], [Vector3(-0.38, foot + 0.02, z0 + 0.7)], [Vector3(0.0, 0.1, zt - 0.05)]],
		"route": []}
	m.head_pos.append(Vector3(0, 0.45, zb + 0.15))
	m.seat_col = Color(0.12, 0.12, 0.13)
	m.interior_col = Color(0.2, 0.2, 0.22)
	return m


## Half section at t (0 = bow, 1 = stern): keel, chine, topside, rail.
static func _section(t: float, L: float, B: float, zb: float) -> PackedVector3Array:
	var z := zb + t * L
	var bow := clampf(t / 0.42, 0.0, 1.0)
	var b := B * 0.5 * (1.0 - pow(1.0 - bow, 2.0)) * (1.0 - 0.08 * t)
	b = maxf(b, 0.012)
	var keel := -0.2 + 0.42 * pow(1.0 - clampf(t / 0.3, 0.0, 1.0), 2.0)
	var chine := keel + 0.32 * b
	var sheer := 0.36 + 0.14 * pow(1.0 - t, 2.0)
	var p := PackedVector3Array()
	p.append(Vector3(0, keel, z))
	p.append(Vector3(b * 0.85, chine, z))
	p.append(Vector3(b, chine + 0.06, z))
	p.append(Vector3(b, sheer - 0.06, z))
	p.append(Vector3(b - 0.01, sheer, z))
	return p
