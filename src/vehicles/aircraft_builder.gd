class_name AircraftBuilder
extends RefCounted
## Procedural aircraft: a light utility helicopter (bubble cockpit, front doors that open, sliding
## cabin windows, engine cowling, tail boom with stabiliser and fin, skids, four-blade main rotor
## and tail rotor), a high-wing single-engine light plane (strutted wing, wheel spats, two-blade
## propeller, doors) and a twin-engine business jet (swept low wing with winglets, T-tail, rear
## engine pods, oval cabin windows, airstair door, retracting gear). Fuselages are lofted through
## half sections like the hulls; wings and blades through airfoil sections.
## Origin: on the ground under the aircraft (y = 0 where the gear or skids touch); forward = -z.
## model.extra: "spin" = rotors / propellers [{mesh, blur, pos, axis, speed}], "air" = flight data.

const SL := VMesh.Slot

static var _blur_mat: StandardMaterial3D


static func build(s: Dictionary) -> VehicleMesh.Model:
	if int(s["body"]) == VehicleSpecs.Body.HELI:
		return _Heli.new(s).build()
	if bool(s.get("jet", false)):
		return _Jet.new(s).build()
	return _Prop.new(s).build()


## See-through material of the spinning-blade discs.
static func blur_material() -> StandardMaterial3D:
	if _blur_mat == null:
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.disable_receive_shadows = true
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_blur_mat = m
	return _blur_mat


## Motion-blur disc of blades of radius r: a ring fading out towards the hub, in the plane
## perpendicular to `axis` (through the origin).
static func blur_disc(r: float, axis: Vector3, col: Color, r_in := 0.25) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var w := axis.cross(u).normalized()
	var seg := 32
	var rr := [r_in * r, 0.55 * r, 0.93 * r, r]
	var aa := [0.0, 0.07, 0.13, 0.0]
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := u * cos(a0) + w * sin(a0)
		var d1 := u * cos(a1) + w * sin(a1)
		for k in 3:
			var c0 := Color(col.r, col.g, col.b, aa[k])
			var c1 := Color(col.r, col.g, col.b, aa[k + 1])
			var p00: Vector3 = d0 * float(rr[k])
			var p01: Vector3 = d1 * float(rr[k])
			var p10: Vector3 = d0 * float(rr[k + 1])
			var p11: Vector3 = d1 * float(rr[k + 1])
			for vv: Array in [[p00, c0], [p10, c1], [p11, c1], [p00, c0], [p11, c1], [p01, c0]]:
				st.set_color(vv[1])
				st.set_normal(axis)
				st.add_vertex(vv[0])
	var mesh := st.commit()
	mesh.surface_set_material(0, blur_material())
	return mesh


# ====================================================================== shared tools
class _A:
	extends RefCounted
	var s: Dictionary
	var vm := VMesh.new()          # paint, trim, interior ...
	var gl := VMesh.new()          # glazing (vehicle_glass.gdshader)
	var inner := VMesh.new()       # cabin shell seen from inside (turned into an inner skin)
	var dvm: Array[VMesh] = []     # per door: panel
	var dgl: Array[VMesh] = []     # per door: window
	var din: Array[VMesh] = []     # per door: inner skin source
	var m := VehicleMesh.Model.new()

	func _init(p_s: Dictionary) -> void:
		s = p_s
		m.spec = s

	static func mx(v: Vector3, sd: float) -> Vector3:
		return Vector3(v.x * sd, v.y, v.z)

	## Flat quad with the normal from its diagonals, turned to face `hint`.
	func q(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, slot: int, hint: Vector3, ao := 1.0, mesh: VMesh = null) -> void:
		var n := (p2 - p0).cross(p3 - p1)
		if n.length_squared() < 1e-12:
			n = hint
		n = n.normalized()
		if n.dot(hint) < 0.0:
			n = -n
		(mesh if mesh != null else vm).quad(p0, p1, p2, p3, n, slot, ao)

	func q2(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, slot: int, hint: Vector3, ao := 1.0, mesh: VMesh = null) -> void:
		q(p0, p1, p2, p3, slot, hint, ao, mesh)
		q(mx(p0, -1), mx(p1, -1), mx(p2, -1), mx(p3, -1), slot, mx(hint, -1), ao, mesh)

	func new_door() -> int:
		dvm.append(VMesh.new())
		dgl.append(VMesh.new())
		din.append(VMesh.new())
		return dvm.size() - 1

	## Fuselage loft through half sections (x >= 0 from the bottom centre line round to the top
	## centre line, same point count each, rings in order of z), mirrored. Normals are smooth both
	## ways. route.call(band, z_mid, y_mid, side) -> [target VMesh, slot, inner VMesh or null], or
	## [] to leave the quad out.
	func loft(rings: Array, route: Callable, ao := 0.95) -> void:
		var nr := rings.size()
		var np: int = (rings[0] as PackedVector3Array).size()
		var nrm: Array = []
		for i in nr:
			var a: PackedVector3Array = rings[i]
			var ip: PackedVector3Array = rings[maxi(i - 1, 0)]
			var inn: PackedVector3Array = rings[mini(i + 1, nr - 1)]
			var row := PackedVector3Array()
			for j in np:
				var around := a[mini(j + 1, np - 1)] - a[maxi(j - 1, 0)]
				var along := inn[j] - ip[j]
				var n := around.cross(along)
				if n.length_squared() < 1e-12:
					n = Vector3(a[j].x, a[j].y - 1.4, 0.0)
				if j == 0 or j == np - 1 or a[j].x < 0.002:
					n.x = 0.0
				row.append(n.normalized() if n.length_squared() > 1e-12 else Vector3.UP)
			nrm.append(row)
		var zero := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
		for i in nr - 1:
			var a: PackedVector3Array = rings[i]
			var b: PackedVector3Array = rings[i + 1]
			var na: PackedVector3Array = nrm[i]
			var nb: PackedVector3Array = nrm[i + 1]
			for j in np - 1:
				var zm := (a[j].z + b[j + 1].z) * 0.5
				var ym := (a[j].y + a[j + 1].y + b[j].y + b[j + 1].y) * 0.25
				for sd: float in [1.0, -1.0]:
					var r: Array = route.call(j, zm, ym, sd)
					if r.is_empty():
						continue
					var tgt: VMesh = r[0]
					var slot: int = r[1]
					var pts := [mx(a[j], sd), mx(b[j], sd), mx(b[j + 1], sd), mx(a[j + 1], sd)]
					var ns := [mx(na[j], sd), mx(nb[j], sd), mx(nb[j + 1], sd), mx(na[j + 1], sd)]
					tgt.quad_n(pts, ns, slot, zero, ao)
					if r.size() > 2 and r[2] != null:
						(r[2] as VMesh).quad_n(pts, ns, slot, zero, ao)

	## Closed cap from a half outline (x >= 0) and its mirror.
	func cap(half: PackedVector3Array, nr: Vector3, slot: int, mesh: VMesh = null) -> void:
		var pts := PackedVector3Array()
		for p in half:
			pts.append(p)
		for k in range(half.size() - 1, -1, -1):
			if half[k].x > 0.002:
				pts.append(mx(half[k], -1))
		(mesh if mesh != null else vm).polygon(pts, nr, slot, 0.9)

	## Airfoil (chord 1, thickness t, camber c) as a closed loop: trailing edge, over the top to
	## the nose and back underneath. Returns [points (x along chord, y up), normals].
	static func airfoil(t: float, c := 0.0, n := 9) -> Array:
		var up := PackedVector2Array()
		var lo := PackedVector2Array()
		for i in n + 1:
			var x := 0.5 * (1.0 - cos(PI * float(i) / n))
			var yt := 5.0 * t * (0.2969 * sqrt(x) - 0.126 * x - 0.3516 * x * x + 0.2843 * x * x * x - 0.1036 * x * x * x * x)
			var yc := (c / 0.16 * (0.8 * x - x * x)) if x < 0.4 else (c / 0.36 * (0.2 + 0.8 * x - x * x))
			up.append(Vector2(x, yc + yt))
			lo.append(Vector2(x, yc - yt))
		var pts := PackedVector2Array()
		for i in range(n, -1, -1):
			pts.append(up[i])
		for i in range(1, n + 1):
			pts.append(lo[i])
		var nrm := PackedVector2Array()
		var k := pts.size()
		for i in k:
			var d := pts[mini(i + 1, k - 1)] - pts[maxi(i - 1, 0)]
			var nn := Vector2(-d.y, d.x)
			if i == 0 or i == k - 1:
				nn = Vector2(1.0, 0.0)
			nrm.append(nn.normalized() if nn.length_squared() > 1e-12 else Vector2.UP)
		# the loop runs top (TE -> LE) then bottom (LE -> TE): (-dy, dx) points outward on both
		return [pts, nrm]

	## Lifting surface lofted through stations [leading edge point, chord, thickness, up vector]
	## (chord runs along +z, aft). Right-hand panel, mirrored when `mirror`. Caps the last station.
	func wing(stations: Array, slot: int, mirror := true, camber := 0.0, mesh: VMesh = null, ao := 1.0) -> void:
		var tgt := mesh if mesh != null else vm
		var secs: Array = []
		for st: Array in stations:
			var af := airfoil(float(st[2]), camber)
			var le: Vector3 = st[0]
			var ch: float = st[1]
			var upv: Vector3 = (st[3] as Vector3).normalized()
			var aft := Vector3.BACK
			aft = (aft - upv * aft.dot(upv)).normalized()
			var pts := PackedVector3Array()
			var nrs := PackedVector3Array()
			var p2: PackedVector2Array = af[0]
			var n2: PackedVector2Array = af[1]
			for i in p2.size():
				pts.append(le + aft * (p2[i].x * ch) + upv * (p2[i].y * ch))
				nrs.append((aft * n2[i].x + upv * n2[i].y).normalized())
			secs.append([pts, nrs])
		var zero := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
		for sd: float in ([1.0, -1.0] if mirror else [1.0]):
			for k in secs.size() - 1:
				var pa: PackedVector3Array = secs[k][0]
				var pb: PackedVector3Array = secs[k + 1][0]
				var na: PackedVector3Array = secs[k][1]
				var nb: PackedVector3Array = secs[k + 1][1]
				for i in pa.size() - 1:
					tgt.quad_n([mx(pa[i], sd), mx(pb[i], sd), mx(pb[i + 1], sd), mx(pa[i + 1], sd)],
						[mx(na[i], sd), mx(nb[i], sd), mx(nb[i + 1], sd), mx(na[i + 1], sd)], slot, zero, ao)
			var tip: PackedVector3Array = secs[secs.size() - 1][0]
			var tp := PackedVector3Array()
			for p in tip:
				tp.append(mx(p, sd))
			var side_n := (tip[tip.size() / 2] - (secs[secs.size() - 2][0] as PackedVector3Array)[tip.size() / 2]).normalized()
			tgt.polygon(tp, mx(side_n, sd), slot, ao)

	## Tube bent through points (open ends).
	func pipe(pts: Array, r: float, slot: int, seg := 6, mesh: VMesh = null) -> void:
		var tgt := mesh if mesh != null else vm
		for k in pts.size() - 1:
			tgt.cylinder(pts[k], pts[k + 1], r, slot, seg, -1.0, false)
		for k in range(1, pts.size() - 1):
			tgt.sbox(pts[k], Vector3(r, r, r), slot, Basis(), 1.0, seg, 4)

	## Box basis with y along `dir` and x as close to `side` as it can be.
	static func axis_basis(dir: Vector3, side: Vector3) -> Basis:
		var y := dir.normalized()
		var x := (side - y * side.dot(y)).normalized()
		return Basis(x, y, x.cross(y))

	## Blades round an axis (rotor or propeller), as their own mesh: n blades from r0 to r1,
	## chord at the root / tip, pitched by `twist` (radians), plus a hub.
	static func rotor_mesh(n: int, r0: float, r1: float, c0: float, c1: float, axis: Vector3, twist: float,
			hub_r: float, slot: int, hub_slot: int, droop := 0.0) -> ArrayMesh:
		var v := VMesh.new()
		axis = axis.normalized()
		var u := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
		var w := axis.cross(u)
		for b in n:
			var a := TAU * b / n
			var span := u * cos(a) + w * sin(a)
			var chord := axis.cross(span).normalized()
			var segs := 4
			for k in segs:
				var f0 := float(k) / segs
				var f1 := float(k + 1) / segs
				var ra := lerpf(r0, r1, f0)
				var rb := lerpf(r0, r1, f1)
				var ca := lerpf(c0, c1, f0)
				var cb := lerpf(c0, c1, f1)
				var ta := twist * (1.0 - f0 * 0.6)
				var tb := twist * (1.0 - f1 * 0.6)
				var cha := chord.rotated(span, ta)
				var chb := chord.rotated(span, tb)
				var tha := axis.rotated(span, ta) * 0.022 * ca / 0.3
				var thb := axis.rotated(span, tb) * 0.022 * cb / 0.3
				var pa := span * ra - axis * (droop * f0 * f0)
				var pb := span * rb - axis * (droop * f1 * f1)
				var a0 := pa - cha * ca * 0.3
				var a1 := pa + cha * ca * 0.7
				var b0 := pb - chb * cb * 0.3
				var b1 := pb + chb * cb * 0.7
				v.quad(a0 + tha, b0 + thb, b1 + thb, a1 + tha, axis, slot)
				v.quad(a0 - tha, a1 - tha, b1 - thb, b0 - thb, -axis, slot)
				v.quad(a0 - tha, b0 - thb, b0 + thb, a0 + tha, -cha, slot)
				v.quad(a1 + tha, b1 + thb, b1 - thb, a1 - tha, cha, slot)
			# tip
			var tp := span * r1 - axis * droop
			var cht := chord.rotated(span, twist * 0.4)
			var tht := axis.rotated(span, twist * 0.4) * 0.022 * c1 / 0.3
			v.quad(tp - cht * c1 * 0.3 - tht, tp + cht * c1 * 0.7 - tht, tp + cht * c1 * 0.7 + tht, tp - cht * c1 * 0.3 + tht, span, slot)
		v.sbox(Vector3.ZERO, Vector3(hub_r, hub_r, hub_r) + axis.abs() * (hub_r * 0.2 - hub_r), hub_slot, Basis(), 0.4, 12, 6)
		var mesh := ArrayMesh.new()
		v.commit(mesh, null, "body")
		return mesh

	## Commits body, glass and doors into the model.
	func finish(door_defs: Array) -> void:
		vm.append_inner(inner, 0, SL.HEADLINER, 0.025, 0.55)
		m.body = ArrayMesh.new()
		vm.commit(m.body, null, "body")
		gl.commit(m.body, null, "glass")
		for k in dvm.size():
			dvm[k].append_inner(din[k], 0, SL.INTERIOR, 0.03, 0.6)
			var dm := ArrayMesh.new()
			dvm[k].commit(dm, null, "body")
			dgl[k].commit(dm, null, "glass")
			var dd: Dictionary = door_defs[k]
			dd["mesh"] = dm
			m.doors.append(dd)

	## Convex hull of every `step`-th ring (both halves).
	static func hull_of(rings: Array, i0: int, i1: int, step := 1) -> PackedVector3Array:
		var out := PackedVector3Array()
		var i := i0
		while i <= i1:
			for p: Vector3 in rings[mini(i, rings.size() - 1)]:
				out.append(p)
				if p.x > 0.002:
					out.append(Vector3(-p.x, p.y, p.z))
			if i == i1:
				break
			i = mini(i + step, i1)
		return out


# ====================================================================== helicopter
class _Heli:
	extends _A
	const Z_N := -2.78        # nose tip
	const Z_CAB := 1.02       # cabin back wall
	const Z_END := 7.15       # tail end
	const DOOR := [-1.16, -0.1]
	const REAR := [0.06, 0.94]

	func w_of(z: float) -> float:
		if z < -1.5:
			var t := clampf((z - Z_N) / (-1.5 - Z_N), 0.0, 1.0)
			return maxf(0.93 * sqrt(1.0 - (1.0 - t) * (1.0 - t)), 0.03)
		if z < 0.75:
			return 0.93
		if z < 2.5:
			return lerpf(0.93, 0.25, smoothstep(0.75, 2.5, z))
		return lerpf(0.25, 0.13, clampf((z - 2.5) / (Z_END - 0.3 - 2.5), 0.0, 1.0)) * (1.0 if z < Z_END - 0.25 else 0.5)

	func yb_of(z: float) -> float:
		if z < -1.6:
			var t := clampf((z - Z_N) / (-1.6 - Z_N), 0.0, 1.0)
			return 0.62 + 0.4 * pow(1.0 - t, 2.0)
		if z < 0.55:
			return 0.62
		if z < 2.7:
			return lerpf(0.62, 1.42, smoothstep(0.55, 2.7, z))
		return lerpf(1.42, 1.55, (z - 2.7) / (Z_END - 2.7))

	func yt_of(z: float) -> float:
		if z < -1.1:
			var t := clampf((z - Z_N) / (-1.1 - Z_N), 0.0, 1.0)
			return 1.1 + 1.18 * sqrt(1.0 - (1.0 - t) * (1.0 - t))
		if z < 1.15:
			return 2.28
		if z < 2.9:
			return lerpf(2.28, 1.86, smoothstep(1.15, 2.9, z))
		return lerpf(1.86, 1.75, (z - 2.9) / (Z_END - 2.9))

	func hsec(z: float) -> PackedVector3Array:
		var w := w_of(z)
		var yb := yb_of(z)
		var yt := yt_of(z)
		var h := yt - yb
		var p := PackedVector3Array()
		for f: Array in [[0.0, 0.0], [0.5, 0.015], [0.86, 0.07], [0.985, 0.2], [1.0, 0.36], [0.975, 0.62], [0.9, 0.84], [0.62, 0.97], [0.0, 1.0]]:
			p.append(Vector3(w * float(f[0]), yb + h * float(f[1]), z))
		return p

	func build() -> VehicleMesh.Model:
		var zs: Array[float] = [Z_N, -2.76, -2.71, -2.63, -2.52, -2.38, -2.2, -2.0, -1.8, -1.6, -1.38, DOOR[0], -0.8, -0.45,
			DOOR[1], REAR[0], 0.4, 0.7, REAR[1], Z_CAB + 0.15, 1.45, 1.8, 2.2, 2.7, 3.3, 4.2, 5.2, 6.1, 6.8, 7.0, Z_END]
		var rings: Array = []
		for z in zs:
			rings.append(hsec(z))
		var d_r := new_door()
		var d_l := new_door()
		loft(rings, func(band: int, zm: float, ym: float, sd: float) -> Array:
			var cabin := zm < Z_CAB
			var inn: VMesh = inner if cabin else null
			# windscreen bubble and chin windows
			if zm < -1.3 and band >= 3:
				return [gl, 0]
			if zm < -1.75 and zm > -2.6 and band == 2:
				return [gl, 0]
			# front doors (window in the upper half)
			if zm > DOOR[0] and zm < DOOR[1] and band >= 2 and band <= 5:
				var k := d_r if sd > 0.0 else d_l
				if band >= 4:
					return [dgl[k], 0]
				return [dvm[k], SL.PAINT, din[k]]
			# rear cabin windows
			if zm > REAR[0] and zm < REAR[1] and (band == 4 or band == 5):
				return [gl, 0]
			if band <= 1:
				return [vm, SL.PAINT2, inn]
			# a contrasting stripe along the boom
			if zm > 2.6 and band == 3:
				return [vm, SL.PAINT2, null]
			return [vm, SL.PAINT, inn])
		var tail: PackedVector3Array = rings[rings.size() - 1]
		cap(tail, Vector3.BACK, SL.PAINT2)
		_frames()
		_cabin()
		_cowling()
		_tail()
		_skids()
		_lights()
		_rotors()
		var hinge_y := 1.2
		finish([
			{"hinge": Vector3(w_of(DOOR[0]), hinge_y, DOOR[0]), "open": 1.2, "side": 1},
			{"hinge": Vector3(-w_of(DOOR[0]), hinge_y, DOOR[0]), "open": -1.2, "side": -1}])
		# seats: the pilot flies from the right-hand seat
		m.seats.append({"hip": Vector3(0.42, 1.2, -0.6), "door": d_r, "exit": Vector3(1.75, 0.0, -0.55), "anim": "drive"})
		m.seats.append({"hip": Vector3(-0.42, 1.2, -0.6), "door": d_l, "exit": Vector3(-1.75, 0.0, -0.55), "anim": "sit"})
		m.eye = Vector3(0.42, 1.98, -0.62)
		m.com = Vector3(0.0, 1.35, 0.25)
		m.length = Z_END - Z_N
		m.half_ext = Vector3(1.15, 1.6, m.length * 0.5)
		m.seat_col = Color(0.16, 0.16, 0.17)
		m.interior_col = Color(0.24, 0.25, 0.27)
		# collision: cabin, boom, skids (the skids carry it on the ground through the wheel rays)
		m.hulls.append(hull_of(rings, 0, 19, 2))
		m.hulls.append(hull_of(rings, 19, rings.size() - 1, 3))
		# skid contact points: four "wheels" that never roll (brakes always on)
		for sd: float in [1.0, -1.0]:
			for zz: float in [-1.35, 1.25]:
				m.wheels.append({"pos": Vector3(sd * 1.06, 0.12, zz), "r": 0.12, "steer": false, "drive": false, "side": int(sd), "rear": zz > 0.0})
		m.head_pos.append(Vector3(0.0, 0.66, -2.2))
		m.extra["air"] = {"hub": Vector3(0, 3.12, 0.0), "rotor_r": 5.35}
		return m

	# ------------------------------------------------------------ details
	func _frames() -> void:
		# window frames: a centre post in the windscreen, door frame edges, B-pillar
		for z: float in [DOOR[0], DOOR[1]]:
			var p := hsec(z)
			for j in range(2, 6):
				var a := p[j]
				var b := p[j + 1]
				var o := Vector3(0.012, 0, 0)
				q2(a + o + Vector3(0, 0, -0.03), b + o + Vector3(0, 0, -0.03), b + o + Vector3(0, 0, 0.03), a + o + Vector3(0, 0, 0.03), SL.TRIM, Vector3.RIGHT)
		# windscreen centre bar, from the roof down to the chin
		var pts: Array[Vector3] = []
		for z: float in [-2.7, -2.5, -2.25, -2.0, -1.75, -1.5, -1.3]:
			pts.append(Vector3(0.0, yt_of(z) + 0.012, z))
		for k in pts.size() - 1:
			vm.box((pts[k] + pts[k + 1]) * 0.5, Vector3(0.05, 0.03, pts[k].distance_to(pts[k + 1]) + 0.02), SL.TRIM,
				Basis.looking_at(pts[k + 1] - pts[k], Vector3.UP))
		# door handles and the sliding-door rails
		for sd: float in [1.0, -1.0]:
			vm.box(Vector3(sd * (w_of(-0.3) + 0.01), 1.18, -0.3), Vector3(0.02, 0.03, 0.16), SL.CHROME)
			vm.box(Vector3(sd * (w_of(0.5) + 0.012), 2.1, 0.5), Vector3(0.025, 0.035, 1.3), SL.TRIM)
			vm.box(Vector3(sd * (w_of(0.5) + 0.012), 0.78, 0.5), Vector3(0.025, 0.035, 1.3), SL.TRIM)

	func _cabin() -> void:
		# floor, instrument panel with glare shield, consoles, seats, sticks, back wall, roof lining
		vm.box(Vector3(0, 0.7, -0.75), Vector3(1.72, 0.06, 3.4), SL.INTERIOR, Basis(), 0.6)
		var pz := -1.72
		q(Vector3(-0.78, 1.05, pz), Vector3(0.78, 1.05, pz), Vector3(0.78, 1.38, pz - 0.1), Vector3(-0.78, 1.38, pz - 0.1), SL.INTERIOR, Vector3(0, 0.3, 1), 0.7)
		vm.quad(Vector3(-0.72, 1.1, pz + 0.01), Vector3(0.72, 1.1, pz + 0.01), Vector3(0.72, 1.34, pz - 0.085), Vector3(-0.72, 1.34, pz - 0.085),
			Vector3(0, 0.38, 0.92).normalized(), SL.GAUGES, 1.0, Vector2(0.5, 0.25), Vector2(1.0, 0.25), Vector2(1.0, 0.0), Vector2(0.5, 0.0))
		vm.box(Vector3(0, 1.4, pz - 0.05), Vector3(1.6, 0.05, 0.32), SL.INTERIOR, Basis(), 0.6)
		vm.box(Vector3(0, 0.88, -1.4), Vector3(0.3, 0.32, 0.55), SL.INTERIOR, Basis(), 0.7)
		var seat := VehicleMesh.cell(6)
		for sd: float in [1.0, -1.0]:
			var x := sd * 0.42
			vm.sbox(Vector3(x, 1.1, -0.55), Vector3(0.25, 0.08, 0.26), SL.SEAT, Basis(), 0.3, 10, 6, 0.9, seat)
			vm.sbox(Vector3(x, 1.5, -0.3), Vector3(0.25, 0.36, 0.07), SL.SEAT, Basis(Vector3.RIGHT, 0.18), 0.3, 10, 6, 0.9, seat)
			vm.box(Vector3(x, 0.88, -0.55), Vector3(0.36, 0.34, 0.4), SL.TRIM, Basis(), 0.6)
			# cyclic stick between the knees, pedals
			vm.cylinder(Vector3(x, 0.74, -1.0), Vector3(x, 1.25, -0.95), 0.016, SL.TRIM, 6)
			vm.sbox(Vector3(x, 1.27, -0.95), Vector3(0.025, 0.05, 0.025), SL.RUBBER, Basis(), 0.5, 6, 4)
			for px: float in [-0.1, 0.1]:
				vm.box(Vector3(x + px, 0.8, -1.55), Vector3(0.07, 0.12, 0.04), SL.TRIM, Basis(Vector3.RIGHT, 0.6))
		# collective lever left of the pilot
		vm.cylinder(Vector3(0.12, 0.85, -0.45), Vector3(0.14, 1.02, -0.85), 0.02, SL.TRIM, 6)
		# rear bench and back wall
		vm.sbox(Vector3(0, 1.06, 0.62), Vector3(0.78, 0.08, 0.26), SL.SEAT, Basis(), 0.3, 12, 6, 0.9, seat)
		vm.sbox(Vector3(0, 1.48, 0.88), Vector3(0.78, 0.36, 0.07), SL.SEAT, Basis(Vector3.RIGHT, 0.12), 0.3, 12, 6, 0.9, seat)
		vm.box(Vector3(0, 0.86, 0.62), Vector3(1.5, 0.3, 0.5), SL.TRIM, Basis(), 0.6)
		q(Vector3(-0.9, 0.66, Z_CAB), Vector3(0.9, 0.66, Z_CAB), Vector3(0.9, 2.24, Z_CAB), Vector3(-0.9, 2.24, Z_CAB), SL.INTERIOR, Vector3.FORWARD, 0.55)

	func _cowling() -> void:
		# engine and gearbox cowling ("doghouse") on the cabin roof, intakes, exhaust, mast
		vm.sbox(Vector3(0, 2.45, 0.55), Vector3(0.5, 0.24, 1.55), SL.PAINT, Basis(), 0.3, 14, 8)
		vm.sbox(Vector3(0, 2.36, -0.65), Vector3(0.42, 0.12, 0.5), SL.PAINT, Basis(), 0.4, 12, 6)
		for sd: float in [1.0, -1.0]:
			q(Vector3(sd * 0.49, 2.36, 0.1), Vector3(sd * 0.49, 2.36, 0.62), Vector3(sd * 0.47, 2.6, 0.62), Vector3(sd * 0.47, 2.6, 0.1), SL.GRILLE, Vector3(sd, 0, 0), 0.8)
		vm.cylinder(Vector3(0.18, 2.5, 1.85), Vector3(0.28, 2.62, 2.35), 0.13, SL.TRIM, 10, 0.15)
		vm.cylinder(Vector3(0.28, 2.62, 2.35), Vector3(0.3, 2.64, 2.4), 0.15, SL.UNDER, 10)
		vm.cylinder(Vector3(0, 2.6, 0), Vector3(0, 3.06, 0), 0.085, SL.TRIM, 10)
		# antenna and step
		vm.box(Vector3(0, 2.4, 2.25), Vector3(0.02, 0.35, 0.08), SL.TRIM, Basis(Vector3.RIGHT, -0.4))

	func _tail() -> void:
		var y := yt_of(5.6) - 0.08
		# horizontal stabiliser with end-plate fins
		wing([[Vector3(0.12, y, 5.35), 0.5, 0.12, Vector3.UP], [Vector3(1.12, y, 5.42), 0.42, 0.1, Vector3.UP]], SL.PAINT)
		for sd: float in [1.0, -1.0]:
			var x := sd * 1.13
			wing([[Vector3(x, y - 0.22, 5.4), 0.44, 0.1, Vector3.RIGHT], [Vector3(x, y + 0.3, 5.52), 0.34, 0.09, Vector3.RIGHT]], SL.PAINT2, false)
			vm.box(Vector3(x - sd * 0.0, y + 0.1, 5.62), Vector3(0.03, 0.05, 0.05), SL.LAMP)
		# vertical fin: up and down from the boom end, swept back
		var yb := yb_of(6.4)
		var yt := yt_of(6.4)
		wing([[Vector3(0.0, yt - 0.05, 6.25), 0.85, 0.12, Vector3.RIGHT], [Vector3(0.0, yt + 1.05, 6.85), 0.45, 0.1, Vector3.RIGHT]], SL.PAINT, false)
		wing([[Vector3(0.0, yb + 0.05, 6.45), 0.6, 0.12, Vector3.LEFT], [Vector3(0.0, yb - 0.45, 6.75), 0.38, 0.1, Vector3.LEFT]], SL.PAINT, false)
		# tail rotor gearbox and guard skid
		vm.sbox(Vector3(-0.08, yt + 0.62, 6.98), Vector3(0.12, 0.1, 0.12), SL.TRIM, Basis(), 0.4, 8, 6)
		vm.cylinder(Vector3(0, yb - 0.42, 6.75), Vector3(0, yb - 0.6, 7.35), 0.02, SL.TRIM, 5)

	func _skids() -> void:
		for sd: float in [1.0, -1.0]:
			var x := sd * 1.06
			var pts: Array = [Vector3(x, 0.06, 1.55), Vector3(x, 0.06, -1.6), Vector3(x, 0.1, -1.92), Vector3(x, 0.24, -2.1), Vector3(x, 0.4, -2.16)]
			pipe(pts, 0.045, SL.TRIM, 8)
			# steps
			vm.box(Vector3(sd * 0.98, 0.42, -0.6), Vector3(0.22, 0.03, 0.34), SL.TRIM)
			for zz: float in [-1.0, 0.92]:
				pipe([Vector3(x, 0.06, zz), Vector3(sd * 0.95, 0.42, zz), Vector3(sd * 0.7, 0.6, zz), Vector3(0.0, 0.62, zz)], 0.04, SL.TRIM, 6)

	func _lights() -> void:
		# landing light under the nose, anti-collision beacons (red), position lights on the tail
		vm.sbox(Vector3(0, 0.66, -2.2), Vector3(0.08, 0.04, 0.08), SL.HEADLIGHT, Basis(), 0.5, 8, 4)
		vm.sbox(Vector3(0, 2.72, 1.35), Vector3(0.05, 0.05, 0.08), SL.TAILLIGHT, Basis(), 0.5, 8, 4)
		vm.sbox(Vector3(0, yb_of(0.0) - 0.02, 0.2), Vector3(0.05, 0.04, 0.07), SL.TAILLIGHT, Basis(), 0.5, 8, 4)
		vm.box(Vector3(0, yt_of(6.9) + 1.0, 7.08), Vector3(0.04, 0.05, 0.04), SL.LAMP)

	func _rotors() -> void:
		var hub := Vector3(0, 3.12, 0.0)
		var dark := SL.TRIM
		var main := rotor_mesh(4, 0.32, 5.35, 0.3, 0.26, Vector3.UP, 0.12, 0.2, dark, SL.CHROME, 0.18)
		var tail := rotor_mesh(2, 0.08, 0.82, 0.16, 0.12, Vector3.RIGHT, 0.2, 0.07, dark, SL.TRIM)
		var yt := yt_of(6.9)
		m.extra["spin"] = [
			{"mesh": main, "blur": AircraftBuilder.blur_disc(5.35, Vector3.UP, Color(0.05, 0.05, 0.06), 0.2), "pos": hub, "axis": Vector3.UP, "speed": 41.0},
			{"mesh": tail, "blur": AircraftBuilder.blur_disc(0.82, Vector3.RIGHT, Color(0.05, 0.05, 0.06), 0.15), "pos": Vector3(-0.24, yt + 0.62, 6.98), "axis": Vector3.RIGHT, "speed": 210.0}]
		# rotor head pitch links (fixed under the spinning hub)
		vm.cylinder(hub - Vector3(0, 0.12, 0), hub - Vector3(0, 0.02, 0), 0.16, SL.CHROME, 12)


# ====================================================================== light plane
class _Prop:
	extends _A
	const Z_N := -3.62        # cowling front
	const Z_END := 4.42
	const WS := [-2.45, -1.62]
	const DOOR := [-1.62, -0.45]
	const REAR := [-0.36, 0.42]
	const SEC := [[0.0, 0.0], [0.55, 0.02], [0.88, 0.1], [0.99, 0.28], [1.0, 0.45], [0.97, 0.66], [0.88, 0.85], [0.55, 0.98], [0.0, 1.0]]

	func w_of(z: float) -> float:
		if z < -2.4:
			return lerpf(0.4, 0.56, smoothstep(Z_N, -2.4, z))
		if z < -0.2:
			return 0.58
		return lerpf(0.58, 0.1, smoothstep(-0.2, Z_END + 0.2, z)) if z < Z_END - 0.05 else 0.06

	func yb_of(z: float) -> float:
		if z < -2.4:
			return lerpf(0.98, 0.8, smoothstep(Z_N, -2.4, z))
		if z < -0.3:
			return 0.8
		return lerpf(0.8, 1.42, smoothstep(-0.3, Z_END, z))

	func yt_of(z: float) -> float:
		if z < WS[0]:
			return lerpf(1.5, 1.6, smoothstep(Z_N, WS[0], z))
		if z < WS[1]:
			var t := (z - WS[0]) / (WS[1] - WS[0])
			return lerpf(1.6, 2.08, sin(t * PI * 0.5))
		if z < REAR[1]:
			return 2.08
		if z < 1.6:
			return lerpf(2.08, 1.68, smoothstep(REAR[1], 1.6, z))
		return lerpf(1.68, 1.56, clampf((z - 1.6) / (Z_END - 1.6), 0.0, 1.0))

	func hsec(z: float) -> PackedVector3Array:
		var w := w_of(z)
		var yb := yb_of(z)
		var h := yt_of(z) - yb
		var p := PackedVector3Array()
		for f: Array in SEC:
			p.append(Vector3(w * float(f[0]), yb + h * float(f[1]), z))
		return p

	func build() -> VehicleMesh.Model:
		var zs: Array[float] = [Z_N, -3.35, -3.0, -2.7, WS[0], -2.2, -1.9, WS[1], -1.3, -0.9, DOOR[1], REAR[0], 0.0, REAR[1],
			0.9, 1.6, 2.3, 3.0, 3.6, 4.1, Z_END]
		var rings: Array = []
		for z in zs:
			rings.append(hsec(z))
		var d_l := new_door()
		var d_r := new_door()
		loft(rings, func(band: int, zm: float, ym: float, sd: float) -> Array:
			var inn: VMesh = inner if zm > WS[0] and zm < 1.0 else null
			if zm > WS[0] and zm < WS[1] and band >= 4:
				return [gl, 0]
			if zm > DOOR[0] and zm < DOOR[1] and band >= 2 and band <= 5:
				var k := d_l if sd < 0.0 else d_r
				if band >= 4:
					return [dgl[k], 0]
				return [dvm[k], SL.PAINT, din[k]]
			if zm > REAR[0] and zm < REAR[1] and (band == 4 or band == 5):
				return [gl, 0]
			# rear window behind the wing
			if zm > REAR[1] and zm < 1.5 and band >= 6:
				return [gl, 0]
			if band == 3 and zm > -2.5:
				return [vm, SL.PAINT2, inn]
			return [vm, SL.PAINT, inn])
		cap(rings[rings.size() - 1], Vector3.BACK, SL.PAINT)
		_nose(rings[0])
		_cabin()
		_wings()
		_tail()
		_gear()
		_details()
		finish([
			{"hinge": Vector3(-w_of(DOOR[0]), 1.4, DOOR[0]), "open": -1.25, "side": -1},
			{"hinge": Vector3(w_of(DOOR[0]), 1.4, DOOR[0]), "open": 1.25, "side": 1}])
		m.seats.append({"hip": Vector3(-0.29, 1.17, -0.92), "door": d_l, "exit": Vector3(-1.35, 0.0, -1.35), "anim": "drive"})
		m.seats.append({"hip": Vector3(0.29, 1.17, -0.92), "door": d_r, "exit": Vector3(1.35, 0.0, -1.35), "anim": "sit"})
		m.eye = Vector3(-0.29, 1.93, -0.95)
		m.com = Vector3(0.0, 1.32, -0.95)
		m.length = Z_END - Z_N + 0.25
		m.half_ext = Vector3(5.6, 1.45, m.length * 0.5)
		m.seat_col = Color(0.42, 0.37, 0.31)
		m.interior_col = Color(0.62, 0.6, 0.56)
		m.hulls.append(hull_of(rings, 0, rings.size() - 1, 2))
		# wing and tailplane slabs
		var wy := 2.16
		m.hulls.append(PackedVector3Array([Vector3(-5.5, wy - 0.08, -1.45), Vector3(5.5, wy - 0.08, -1.45), Vector3(-5.5, wy - 0.08, -0.15),
			Vector3(5.5, wy - 0.08, -0.15), Vector3(-5.5, wy + 0.2, -1.4), Vector3(5.5, wy + 0.2, -1.4), Vector3(-5.5, wy + 0.12, -0.2), Vector3(5.5, wy + 0.12, -0.2)]))
		m.hulls.append(PackedVector3Array([Vector3(-1.75, 1.45, 3.5), Vector3(1.75, 1.45, 3.5), Vector3(-1.75, 1.45, 4.42), Vector3(1.75, 1.45, 4.42),
			Vector3(0, 2.9, 4.45), Vector3(0, 2.9, 3.9), Vector3(0, 1.6, 3.0)]))
		m.extra["air"] = {"prop": Vector3(0, 1.26, Z_N - 0.3)}
		return m

	func _nose(front: PackedVector3Array) -> void:
		# cowling face with the spinner (the propeller spins in front of it), air intakes, exhaust
		cap(front, Vector3.FORWARD, SL.PAINT)
		var c := Vector3(0, 1.26, Z_N - 0.005)
		vm.lathe(c, Vector3.FORWARD, PackedVector2Array([Vector2(0.17, 0.0), Vector2(0.16, 0.12), Vector2(0.11, 0.24), Vector2(0.0, 0.33)]),
			PackedInt32Array([SL.PAINT2, SL.PAINT2, SL.PAINT2]), 16)
		for sd: float in [1.0, -1.0]:
			vm.sbox(Vector3(sd * 0.22, 1.02, Z_N - 0.01), Vector3(0.12, 0.07, 0.02), SL.GRILLE, Basis(), 0.4, 8, 4)
		vm.cylinder(Vector3(0.2, 0.9, -2.75), Vector3(0.22, 0.84, -2.55), 0.04, SL.CHROME, 8)
		m.extra["spin"] = [{"mesh": rotor_mesh(2, 0.14, 0.95, 0.17, 0.09, Vector3.FORWARD, 0.45, 0.0, SL.TRIM, SL.TRIM),
			"blur": AircraftBuilder.blur_disc(0.95, Vector3.FORWARD, Color(0.08, 0.08, 0.09), 0.15), "pos": Vector3(0, 1.26, Z_N - 0.2),
			"axis": Vector3.FORWARD, "speed": 260.0}]

	func _cabin() -> void:
		vm.box(Vector3(0, 0.86, -0.6), Vector3(1.05, 0.05, 2.8), SL.INTERIOR, Basis(), 0.6)
		var pz := -1.75
		q(Vector3(-0.56, 1.12, pz), Vector3(0.56, 1.12, pz), Vector3(0.56, 1.5, pz - 0.12), Vector3(-0.56, 1.5, pz - 0.12), SL.INTERIOR, Vector3(0, 0.3, 1), 0.7)
		vm.quad(Vector3(-0.52, 1.18, pz + 0.01), Vector3(0.52, 1.18, pz + 0.01), Vector3(0.52, 1.46, pz - 0.11), Vector3(-0.52, 1.46, pz - 0.11),
			Vector3(0, 0.4, 0.92).normalized(), SL.GAUGES, 1.0, Vector2(0.5, 0.25), Vector2(1.0, 0.25), Vector2(1.0, 0.0), Vector2(0.5, 0.0))
		vm.box(Vector3(0, 1.53, pz - 0.08), Vector3(1.1, 0.05, 0.28), SL.INTERIOR, Basis(), 0.6)
		var seat := VehicleMesh.cell(6)
		for sd: float in [-1.0, 1.0]:
			var x := sd * 0.29
			vm.sbox(Vector3(x, 1.09, -0.88), Vector3(0.22, 0.07, 0.24), SL.SEAT, Basis(), 0.3, 10, 6, 0.9, seat)
			vm.sbox(Vector3(x, 1.45, -0.63), Vector3(0.22, 0.32, 0.07), SL.SEAT, Basis(Vector3.RIGHT, 0.2), 0.3, 10, 6, 0.9, seat)
			vm.box(Vector3(x, 0.96, -0.88), Vector3(0.3, 0.2, 0.36), SL.TRIM, Basis(), 0.6)
			# yoke shaft for the right seat (the pilot's yoke turns: steer mesh)
			if sd > 0.0:
				vm.cylinder(Vector3(x, 1.3, pz - 0.05), Vector3(x, 1.3, pz + 0.3), 0.02, SL.TRIM, 6)
				vm.box(Vector3(x, 1.3, pz + 0.32), Vector3(0.3, 0.03, 0.03), SL.RUBBER)
		vm.sbox(Vector3(0, 1.06, 0.05), Vector3(0.5, 0.07, 0.24), SL.SEAT, Basis(), 0.3, 12, 6, 0.9, seat)
		vm.sbox(Vector3(0, 1.42, 0.3), Vector3(0.5, 0.3, 0.07), SL.SEAT, Basis(Vector3.RIGHT, 0.15), 0.3, 12, 6, 0.9, seat)
		# throttle knob in the middle of the panel
		vm.cylinder(Vector3(0, 1.22, pz + 0.02), Vector3(0, 1.22, pz + 0.12), 0.012, SL.CHROME, 6)
		vm.sbox(Vector3(0, 1.22, pz + 0.13), Vector3(0.025, 0.025, 0.025), SL.RUBBER, Basis(), 0.5, 6, 4)
		# the pilot's yoke (left seat), turned by the roll input
		var yv := VMesh.new()
		yv.cylinder(Vector3(0, 0, -0.32), Vector3(0, 0, 0.0), 0.02, SL.TRIM, 6)
		yv.box(Vector3(0, 0.0, 0.01), Vector3(0.28, 0.035, 0.035), SL.RUBBER)
		for sd: float in [-1.0, 1.0]:
			yv.box(Vector3(sd * 0.14, 0.05, 0.01), Vector3(0.035, 0.12, 0.04), SL.RUBBER)
		m.steer_mesh = ArrayMesh.new()
		yv.commit(m.steer_mesh, null, "body")
		m.steer_xf = Transform3D(Basis(), Vector3(-0.29, 1.3, pz + 0.3))
		m.steer_axis = Vector3.BACK
		m.steer_ratio = 1.0
		q(Vector3(-0.58, 0.82, 0.62), Vector3(0.58, 0.82, 0.62), Vector3(0.5, 2.04, 0.62), Vector3(-0.5, 2.04, 0.62), SL.INTERIOR, Vector3.FORWARD, 0.55)

	func _wings() -> void:
		var wy := 2.12
		wing([[Vector3(0.0, wy, -1.45), 1.55, 0.15, Vector3.UP], [Vector3(2.7, wy + 0.08, -1.45), 1.55, 0.15, Vector3(0, 1, 0).rotated(Vector3.BACK, -0.03)],
			[Vector3(5.45, wy + 0.17, -1.33), 1.2, 0.12, Vector3(0, 1, 0).rotated(Vector3.BACK, -0.03)]], SL.PAINT, true, 0.025)
		# aileron and flap hinge lines, lights in the tips
		for sd: float in [1.0, -1.0]:
			vm.box(Vector3(sd * 1.6, wy + 0.06, -0.15), Vector3(2.4, 0.012, 0.03), SL.TRIM)
			vm.box(Vector3(sd * 4.1, wy + 0.13, -0.2), Vector3(2.4, 0.012, 0.03), SL.TRIM)
			vm.box(Vector3(sd * 5.47, wy + 0.18, -1.05), Vector3(0.04, 0.05, 0.12), SL.LAMP)
			# strut from the lower fuselage side up to the wing
			var a := Vector3(sd * 0.56, 0.98, -0.62)
			var b := Vector3(sd * 2.75, wy - 0.02, -0.92)
			vm.box((a + b) * 0.5, Vector3(0.1, a.distance_to(b), 0.035), SL.PAINT, axis_basis(b - a, Vector3.BACK))
		vm.sbox(Vector3(-1.7, wy - 0.01, -1.42), Vector3(0.1, 0.03, 0.04), SL.HEADLIGHT, Basis(), 0.5, 8, 4)
		m.head_pos.append(Vector3(-1.7, wy - 0.01, -1.42))

	func _tail() -> void:
		var y := 1.5
		wing([[Vector3(0.05, y, 3.5), 0.92, 0.1, Vector3.UP], [Vector3(1.75, y, 3.7), 0.66, 0.09, Vector3.UP]], SL.PAINT)
		vm.box(Vector3(0, y + 0.03, 4.12), Vector3(3.3, 0.012, 0.03), SL.TRIM)
		wing([[Vector3(0.0, 1.62, 3.0), 1.45, 0.1, Vector3.RIGHT], [Vector3(0.0, 2.9, 3.95), 0.62, 0.09, Vector3.RIGHT]], SL.PAINT, false)
		vm.box(Vector3(0, 2.25, 4.15), Vector3(0.03, 1.2, 0.03), SL.TRIM, Basis(Vector3.RIGHT, -0.3))
		vm.box(Vector3(0, 2.94, 4.38), Vector3(0.05, 0.06, 0.06), SL.TAILLIGHT)
		vm.box(Vector3(0, 1.52, Z_END + 0.01), Vector3(0.04, 0.04, 0.03), SL.LAMP)

	func _gear() -> void:
		# fixed tricycle gear with wheel spats
		for sd: float in [1.0, -1.0]:
			var w := Vector3(sd * 1.2, 0.27, -0.35)
			var top := Vector3(sd * 0.5, 0.86, -0.4)
			vm.box((top + w) * 0.5 + Vector3(0, 0.05, 0), Vector3(0.12, top.distance_to(w), 0.04), SL.TRIM, axis_basis(top - w, Vector3.BACK))
			vm.sbox(w + Vector3(-sd * 0.0, 0.06, 0.05), Vector3(0.12, 0.2, 0.42), SL.PAINT, Basis(), 0.35, 12, 6)
			m.wheels.append({"pos": w, "r": 0.27, "steer": false, "drive": false, "side": int(sd), "rear": true})
		var nw := Vector3(0, 0.22, -2.6)
		vm.cylinder(Vector3(0, 0.98, -2.62), nw + Vector3(0, 0.12, 0.0), 0.035, SL.CHROME, 8)
		vm.sbox(nw + Vector3(0, 0.07, 0.03), Vector3(0.1, 0.17, 0.34), SL.PAINT, Basis(), 0.35, 10, 6)
		m.wheels.append({"pos": nw, "r": 0.22, "steer": true, "drive": false, "side": 0, "rear": false})
		m.wheel_mesh = VehicleMesh.wheel_mesh(0.27, 0.14, 0.08, 0)
		m.wheel_mesh_rear = m.wheel_mesh

	func _details() -> void:
		vm.box(Vector3(0, 2.32, 0.2), Vector3(0.02, 0.26, 0.1), SL.TRIM, Basis(Vector3.RIGHT, -0.35))
		vm.box(Vector3(0, 0.79, 0.6), Vector3(0.02, 0.16, 0.08), SL.TRIM, Basis(Vector3.RIGHT, 0.4))
		vm.sbox(Vector3(0, 2.24, -1.0), Vector3(0.06, 0.04, 0.1), SL.TAILLIGHT, Basis(), 0.5, 8, 4)
		# step below each door and door handles
		for sd: float in [1.0, -1.0]:
			vm.box(Vector3(sd * 0.72, 0.62, -0.55), Vector3(0.14, 0.03, 0.1), SL.TRIM)
			vm.box(Vector3(sd * 0.6, 1.25, -0.62), Vector3(0.02, 0.03, 0.12), SL.CHROME)


# ====================================================================== business jet
class _Jet:
	extends _A
	const Z_N := -8.25
	const Z_END := 8.3
	const WS := [-6.2, -5.3]
	const DOOR := [-4.75, -3.95]
	const SEC := [[0.0, 0.0], [0.55, 0.025], [0.86, 0.13], [0.99, 0.33], [1.0, 0.5], [0.98, 0.62], [0.88, 0.8], [0.52, 0.96], [0.0, 1.0]]

	func w_of(z: float) -> float:
		if z < -5.0:
			var t := clampf((z - Z_N) / (-5.0 - Z_N), 0.0, 1.0)
			return maxf(0.98 * pow(1.0 - pow(1.0 - t, 2.2), 0.62), 0.02)
		if z < 2.4:
			return 0.98
		return lerpf(0.98, 0.16, smoothstep(2.4, Z_END + 0.2, z)) if z < Z_END - 0.05 else 0.08

	func yb_of(z: float) -> float:
		if z < -5.0:
			var t := clampf((z - Z_N) / (-5.0 - Z_N), 0.0, 1.0)
			return lerpf(1.62, 0.88, pow(t, 0.55))
		if z < 2.2:
			return 0.88
		return lerpf(0.88, 2.28, smoothstep(2.2, Z_END, z))

	func yt_of(z: float) -> float:
		if z < -5.0:
			var t := clampf((z - Z_N) / (-5.0 - Z_N), 0.0, 1.0)
			return lerpf(1.7, 2.86, pow(t, 0.7))
		if z < 3.4:
			return 2.86
		return lerpf(2.86, 2.5, smoothstep(3.4, Z_END, z))

	func hsec(z: float) -> PackedVector3Array:
		var w := w_of(z)
		var yb := yb_of(z)
		var h := yt_of(z) - yb
		var p := PackedVector3Array()
		for f: Array in SEC:
			p.append(Vector3(w * float(f[0]), yb + h * float(f[1]), z))
		return p

	func build() -> VehicleMesh.Model:
		var zs: Array[float] = [Z_N, -8.15, -7.95, -7.65, -7.25, -6.8, WS[0], -5.75, WS[1], -5.0, DOOR[0], DOOR[1], -3.0, -1.5, 0.0,
			1.4, 2.4, 3.4, 4.4, 5.4, 6.4, 7.2, 7.9, Z_END]
		var rings: Array = []
		for z in zs:
			rings.append(hsec(z))
		var d_l := new_door()
		loft(rings, func(band: int, zm: float, ym: float, sd: float) -> Array:
			var inn: VMesh = inner if zm > -6.6 and zm < 2.6 else null
			# cockpit windscreen and side windows
			if zm > WS[0] and zm < WS[1] and band >= 5 and band <= 6:
				return [gl, 0]
			if sd < 0.0 and zm > DOOR[0] and zm < DOOR[1] and band >= 2 and band <= 5:
				return [dvm[d_l], SL.PAINT, din[d_l]]
			if band <= 2:
				return [vm, SL.PAINT2 if band <= 1 else SL.PAINT, inn]
			return [vm, SL.PAINT, inn])
		cap(rings[rings.size() - 1], Vector3.BACK, SL.UNDER)
		_windows()
		_cabin()
		_wings()
		_engines()
		_tail()
		_gear()
		_details()
		m.seats.append({"hip": Vector3(-0.4, 1.42, -5.0), "door": d_l, "exit": Vector3(-2.2, 0.0, -4.35), "anim": "drive"})
		m.seats.append({"hip": Vector3(0.4, 1.42, -5.0), "door": d_l, "exit": Vector3(-2.2, 0.0, -4.35), "anim": "sit"})
		# airstair: the door folds down from its lower edge, steps on its inner face
		var hz := (DOOR[0] + DOOR[1]) * 0.5
		var hp := hsec(hz)
		var hinge := Vector3(-hp[2].x, hp[2].y, hz)
		var open_a := 2.3
		var sb := Basis(Vector3.BACK, -open_a)
		for k in 5:
			var hk := 0.16 + k * 0.26
			dvm[d_l].box(hinge + Vector3(0.1, hk, 0.0), Vector3(0.26, 0.03, 0.66), SL.TRIM, sb)
		for zz: float in [DOOR[0] + 0.04, DOOR[1] - 0.04]:
			dvm[d_l].box(hinge + Vector3(0.18, 0.7, zz - hz), Vector3(0.03, 1.3, 0.03), SL.CHROME, sb)
		finish([{"hinge": hinge, "open": open_a, "axis": Vector3.BACK, "side": -1}])
		# up the stair, along the aisle to the cockpit
		var top := Vector3(-0.15, 1.12, hz)
		var foot := Vector3(-0.84 - 1.3, 0.0, hz)
		m.seats[0]["via"] = [Vector3(-1.75, 0.35, hz), top, Vector3(-0.15, 1.1, -4.9)]
		m.seats[1]["via"] = [Vector3(-1.75, 0.35, hz), top, Vector3(0.15, 1.1, -4.9)]
		m.seats[0]["exit"] = foot
		m.seats[1]["exit"] = foot
		m.eye = Vector3(-0.4, 2.2, -5.05)
		m.com = Vector3(0.0, 1.7, 0.45)
		m.length = Z_END - Z_N
		m.half_ext = Vector3(7.8, 2.3, m.length * 0.5)
		m.seat_col = Color(0.8, 0.74, 0.64)
		m.interior_col = Color(0.55, 0.5, 0.45)
		m.hulls.append(hull_of(rings, 0, 16, 2))
		m.hulls.append(hull_of(rings, 16, rings.size() - 1, 2))
		var wy := 1.12
		m.hulls.append(PackedVector3Array([Vector3(-7.6, wy + 0.3, 1.9), Vector3(7.6, wy + 0.3, 1.9), Vector3(-7.6, wy + 0.3, 3.2), Vector3(7.6, wy + 0.3, 3.2),
			Vector3(-1.0, wy, -1.2), Vector3(1.0, wy, -1.2), Vector3(-1.0, wy, 2.4), Vector3(1.0, wy, 2.4), Vector3(0, wy + 0.35, 0.6)]))
		m.extra["air"] = {"engines": [Vector3(1.55, 2.38, 6.7), Vector3(-1.55, 2.38, 6.7)]}
		m.extra["gear_retract"] = true
		return m

	func _windows() -> void:
		# oval cabin windows, frames round the windscreen
		for sd: float in [1.0, -1.0]:
			var z := -3.4
			while z < 2.2:
				var p := Vector3(sd * (w_of(z) + 0.004), 2.02, z)
				vm.sbox(p, Vector3(0.02, 0.2, 0.14), SL.WINDOW, Basis(), 0.5, 10, 6)
				z += 0.92
		for z: float in [WS[0], WS[1], -5.75]:
			var p := hsec(z)
			for j in range(5, 7):
				q2(p[j] + Vector3(0.01, 0, -0.025), p[j + 1] + Vector3(0.01, 0, -0.025), p[j + 1] + Vector3(0.01, 0, 0.025), p[j] + Vector3(0.01, 0, 0.025), SL.TRIM, Vector3(1, 0.3, 0))

	func _cabin() -> void:
		vm.box(Vector3(0, 1.05, -2.0), Vector3(1.6, 0.05, 8.5), SL.INTERIOR, Basis(), 0.6)
		var pz := -5.7
		q(Vector3(-0.8, 1.35, pz), Vector3(0.8, 1.35, pz), Vector3(0.8, 1.72, pz - 0.1), Vector3(-0.8, 1.72, pz - 0.1), SL.INTERIOR, Vector3(0, 0.3, 1), 0.7)
		vm.quad(Vector3(-0.74, 1.4, pz + 0.01), Vector3(0.74, 1.4, pz + 0.01), Vector3(0.74, 1.68, pz - 0.09), Vector3(-0.74, 1.68, pz - 0.09),
			Vector3(0, 0.35, 0.94).normalized(), SL.GAUGES, 1.0, Vector2(0.5, 0.25), Vector2(1.0, 0.25), Vector2(1.0, 0.0), Vector2(0.5, 0.0))
		vm.box(Vector3(0, 1.75, pz - 0.05), Vector3(1.55, 0.05, 0.3), SL.INTERIOR, Basis(), 0.6)
		var seat := VehicleMesh.cell(6)
		for sd: float in [-1.0, 1.0]:
			var x := sd * 0.4
			vm.sbox(Vector3(x, 1.34, -4.95), Vector3(0.24, 0.07, 0.25), SL.SEAT, Basis(), 0.3, 10, 6, 0.9, seat)
			vm.sbox(Vector3(x, 1.72, -4.7), Vector3(0.24, 0.34, 0.08), SL.SEAT, Basis(Vector3.RIGHT, 0.18), 0.3, 10, 6, 0.9, seat)
			vm.box(Vector3(x, 1.18, -4.95), Vector3(0.34, 0.24, 0.4), SL.TRIM, Basis(), 0.6)
			if sd > 0.0:
				vm.cylinder(Vector3(x, 1.55, pz + 0.05), Vector3(x, 1.55, pz + 0.3), 0.02, SL.TRIM, 6)
				vm.box(Vector3(x, 1.55, pz + 0.32), Vector3(0.28, 0.035, 0.035), SL.RUBBER)
			# club seats in the cabin
			for zz: float in [-2.6, -1.1, 0.9]:
				vm.sbox(Vector3(sd * 0.52, 1.32, zz), Vector3(0.27, 0.09, 0.28), SL.SEAT, Basis(), 0.3, 10, 6, 0.9, seat)
				vm.sbox(Vector3(sd * 0.52, 1.72, zz + (0.3 if zz < 0.0 else -0.3)), Vector3(0.27, 0.34, 0.08), SL.SEAT, Basis(), 0.3, 10, 6, 0.9, seat)
		# throttles and the left yoke (steer mesh)
		vm.box(Vector3(0, 1.42, -5.2), Vector3(0.24, 0.16, 0.5), SL.TRIM, Basis(), 0.6)
		for sd: float in [-1.0, 1.0]:
			vm.cylinder(Vector3(sd * 0.05, 1.5, -5.25), Vector3(sd * 0.05, 1.62, -5.18), 0.012, SL.CHROME, 6)
		var yv := VMesh.new()
		yv.cylinder(Vector3(0, 0, -0.26), Vector3(0, 0, 0.0), 0.02, SL.TRIM, 6)
		yv.box(Vector3(0, 0.0, 0.01), Vector3(0.28, 0.035, 0.035), SL.RUBBER)
		for sd: float in [-1.0, 1.0]:
			yv.box(Vector3(sd * 0.14, 0.05, 0.01), Vector3(0.035, 0.12, 0.04), SL.RUBBER)
		m.steer_mesh = ArrayMesh.new()
		yv.commit(m.steer_mesh, null, "body")
		m.steer_xf = Transform3D(Basis(), Vector3(-0.4, 1.55, pz + 0.3))
		m.steer_axis = Vector3.BACK
		m.steer_ratio = 1.0

	func _wings() -> void:
		var wy := 1.1
		var up := Vector3(0, 1, 0).rotated(Vector3.BACK, -0.045)
		wing([[Vector3(0.7, wy, -1.25), 3.7, 0.13, Vector3.UP], [Vector3(2.4, wy + 0.08, -0.35), 2.75, 0.12, up],
			[Vector3(7.5, wy + 0.42, 1.95), 1.25, 0.1, up]], SL.PAINT, true, 0.02)
		# winglets
		for sd: float in [1.0, -1.0]:
			wing([[Vector3(sd * 7.52, wy + 0.44, 1.98), 1.18, 0.09, Vector3(sd, 0.12, 0)], [Vector3(sd * 7.78, wy + 1.55, 2.65), 0.55, 0.08, Vector3(sd, 0.12, 0)]], SL.PAINT2, false)
			vm.box(Vector3(sd * 7.55, wy + 0.46, 2.0), Vector3(0.05, 0.05, 0.12), SL.LAMP)
			vm.box(Vector3(sd * 4.6, wy + 0.32, 2.45), Vector3(3.6, 0.012, 0.04), SL.TRIM)
		# wing-to-body fairing
		vm.sbox(Vector3(0, 0.98, 0.6), Vector3(1.05, 0.26, 2.6), SL.PAINT2, Basis(), 0.45, 14, 8)

	func _engines() -> void:
		for sd: float in [1.0, -1.0]:
			var c := Vector3(sd * 1.55, 2.38, 3.4)
			vm.lathe(c, Vector3.BACK, PackedVector2Array([Vector2(0.38, 0.0), Vector2(0.46, 0.06), Vector2(0.52, 0.45), Vector2(0.53, 1.6),
				Vector2(0.46, 2.6), Vector2(0.36, 3.2)]), PackedInt32Array([SL.CHROME, SL.PAINT, SL.PAINT, SL.PAINT, SL.PAINT2]), 18)
			vm.lathe(c + Vector3(0, 0, 0.05), Vector3.FORWARD, PackedVector2Array([Vector2(0.37, 0.0), Vector2(0.0, 0.08)]), PackedInt32Array([SL.UNDER]), 16)
			vm.lathe(c + Vector3(0, 0, 3.15), Vector3.BACK, PackedVector2Array([Vector2(0.3, 0.0), Vector2(0.14, 0.35), Vector2(0.0, 0.4)]),
				PackedInt32Array([SL.UNDER, SL.UNDER]), 14)
			# pylon
			wing([[Vector3(sd * 0.7, 2.38, 4.2), 1.7, 0.14, Vector3.UP], [Vector3(sd * 1.15, 2.38, 4.3), 1.5, 0.14, Vector3.UP]], SL.PAINT, false)

	func _tail() -> void:
		wing([[Vector3(0.0, 2.45, 5.55), 2.6, 0.11, Vector3.RIGHT], [Vector3(0.0, 4.55, 7.35), 1.55, 0.1, Vector3.RIGHT]], SL.PAINT, false)
		wing([[Vector3(0.0, 4.6, 7.4), 1.45, 0.09, Vector3.UP], [Vector3(3.0, 4.72, 8.35), 0.8, 0.08, Vector3.UP]], SL.PAINT)
		vm.sbox(Vector3(0, 4.62, 8.1), Vector3(0.14, 0.12, 0.8), SL.PAINT, Basis(), 0.4, 10, 6)
		vm.box(Vector3(0, 2.5, Z_END + 0.02), Vector3(0.05, 0.05, 0.04), SL.LAMP)
		vm.box(Vector3(0, 4.78, 8.1), Vector3(0.06, 0.05, 0.08), SL.TAILLIGHT)

	func _gear() -> void:
		var g := VMesh.new()
		for sd: float in [1.0, -1.0]:
			var w := Vector3(sd * 1.55, 0.38, 1.1)
			g.cylinder(Vector3(sd * 1.5, 1.1, 1.0), w + Vector3(-sd * 0.12, 0.08, 0.0), 0.07, SL.CHROME, 8)
			g.box(Vector3(sd * 1.5, 0.75, 1.35), Vector3(0.05, 0.7, 0.05), SL.TRIM, Basis(Vector3.RIGHT, 0.5))
			m.wheels.append({"pos": w, "r": 0.38, "steer": false, "drive": false, "side": int(sd), "rear": true})
		var nw := Vector3(0, 0.3, -5.25)
		g.cylinder(Vector3(0, 1.0, -5.3), nw + Vector3(0, 0.1, 0), 0.05, SL.CHROME, 8)
		g.box(Vector3(0, 0.65, -5.0), Vector3(0.04, 0.6, 0.04), SL.TRIM, Basis(Vector3.RIGHT, -0.6))
		m.wheels.append({"pos": nw, "r": 0.3, "steer": true, "drive": false, "side": 0, "rear": false})
		m.wheel_mesh = VehicleMesh.wheel_mesh(0.3, 0.2, 0.1, 0)
		m.wheel_mesh_rear = VehicleMesh.wheel_mesh(0.38, 0.24, 0.12, 0)
		var gm := ArrayMesh.new()
		g.commit(gm, null, "body")
		m.extra["gear_mesh"] = gm

	func _details() -> void:
		vm.box(Vector3(0, 2.9, -1.5), Vector3(0.02, 0.22, 0.12), SL.TRIM, Basis(Vector3.RIGHT, -0.4))
		vm.sbox(Vector3(0, 2.88, 0.5), Vector3(0.05, 0.04, 0.09), SL.TAILLIGHT, Basis(), 0.5, 8, 4)
		vm.sbox(Vector3(0, 0.86, -0.5), Vector3(0.05, 0.04, 0.09), SL.TAILLIGHT, Basis(), 0.5, 8, 4)
		vm.sbox(Vector3(0, 0.95, -5.7), Vector3(0.09, 0.05, 0.09), SL.HEADLIGHT, Basis(), 0.5, 8, 4)
		m.head_pos.append(Vector3(0, 0.95, -5.7))
		# stripe along the fuselage below the windows
		for sd: float in [1.0, -1.0]:
			vm.box(Vector3(sd * (w_of(-1.0) + 0.006), 1.68, -1.0), Vector3(0.01, 0.07, 6.8), SL.PAINT2)
