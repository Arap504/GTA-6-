class_name YachtBuilder
extends RefCounted
## Procedural motor yachts. With spec "fly": a flybridge yacht (salon with dark glazing on the main
## deck; helm, bench, sunpad and radar arch up on the flybridge; stairs from the aft cockpit).
## Without: an open sport cruiser (low cabin with portlights, windscreen, helm and lounge in the
## cockpit under a hardtop). Shared: planing deep-vee hull with a raked stem, flared topsides,
## spray rails, a stainless rub rail, strip windows and portholes, a boot stripe (Slot.HULL bands by
## height), teak side decks and cockpit sole, swim platform, bow rail, nav lights, exhausts and
## running gear. Origin: middle of the overall length on the design waterline; forward = -z.

const SL := VMesh.Slot


static func build(s: Dictionary) -> VehicleMesh.Model:
	return _Y.new(s).build()


class _Y:
	extends RefCounted
	var s: Dictionary
	var fly := true
	var L := 15.9
	var B := 4.5
	var Lh := 14.95        # hull length (the swim platform hangs off the transom)
	var z0 := -7.95        # stem head
	var z1 := 7.0          # transom
	var dk := 1.0          # depth scale (beam / 4.5)
	var sh_aft := 1.45
	var sh_rise := 1.0
	var z_s0 := 0.0        # superstructure front (deck level)
	var z_s1 := 0.0        # superstructure aft bulkhead
	var ws_len := 1.5      # windscreen run
	var y_r := 3.3         # salon roof / flybridge floor
	var y_ck := 1.0        # cockpit sole
	var vm := VMesh.new()
	var gl := VMesh.new()
	var m := VehicleMesh.Model.new()

	func _init(p_s: Dictionary) -> void:
		s = p_s
		fly = bool(s.get("fly", true))
		L = float(s["L"])
		B = float(s["W"])
		Lh = L - (0.95 if fly else 0.8)
		z0 = -L * 0.5
		z1 = z0 + Lh
		dk = B / 4.5
		if fly:
			z_s0 = z0 + 0.355 * Lh
			z_s1 = z1 - 2.9
			y_ck = 1.0
		else:
			sh_aft = 1.18
			sh_rise = 0.72
			z_s0 = z0 + 0.28 * Lh
			z_s1 = z0 + 0.5 * Lh
			ws_len = 0.0
			y_ck = 0.72

	# ------------------------------------------------------------ hull shape
	func t_of(z: float) -> float:
		return clampf((z - z0) / Lh, 0.0, 1.0)

	func half_wl(t: float) -> float:
		return B * 0.5 * (1.0 - pow(1.0 - clampf(t / 0.55, 0.0, 1.0), 2.3)) * (1.0 - 0.035 * t)

	func half_sh(t: float) -> float:
		return B * 0.5 * (1.0 - pow(1.0 - clampf(t / 0.4, 0.0, 1.0), 2.2)) * (1.0 - 0.02 * t)

	func sheer(t: float) -> float:
		return sh_aft + sh_rise * pow(1.0 - t, 1.7)

	func keel(t: float) -> float:
		return dk * (-0.95 + 1.75 * pow(1.0 - clampf(t / 0.38, 0.0, 1.0), 2.0) + 0.25 * smoothstep(0.7, 1.0, t))

	## Half section (x >= 0) from the keel up to the gunwale: bottom, chine and spray rail, flared
	## topside, rub rail, gunwale edge. Near the bow the low points are sheared aft (raked stem).
	func sec(t: float) -> PackedVector3Array:
		var z := z0 + t * Lh
		var bw := maxf(half_wl(t), 0.004)
		var bs := maxf(half_sh(t), 0.004)
		var k := keel(t)
		var td := tan(deg_to_rad(lerpf(50.0, 17.0, smoothstep(0.0, 0.6, t))))
		var sh := sheer(t)
		var yc := k + 0.88 * bw * td
		var y4 := minf(yc + 0.12 * dk, sh - 0.35)
		yc = minf(yc, y4 - 0.01)
		var p := PackedVector3Array()
		p.append(Vector3(0.0, k, z))
		p.append(Vector3(0.45 * bw, minf(k + 0.45 * bw * td + 0.015, yc), z))
		p.append(Vector3(0.88 * bw, yc, z))
		p.append(Vector3(0.94 * bw, yc + 0.004, z))
		p.append(Vector3(bw, y4, z))
		for f: float in [0.33, 0.66]:
			p.append(Vector3(lerpf(bw, bs, pow(f, 1.5)), lerpf(y4, sh - 0.14, f), z))
		p.append(Vector3(bs, sh - 0.14, z))
		p.append(Vector3(bs + 0.035, sh - 0.1, z))
		p.append(Vector3(bs, sh - 0.05, z))
		p.append(Vector3(maxf(bs - 0.02, 0.0), sh, z))
		var w := pow(1.0 - clampf(t / 0.28, 0.0, 1.0), 2.0)
		if w > 0.0:
			for i in p.size():
				var q := p[i]
				q.z += (sh - q.y) * 0.55 * w
				p[i] = q
		return p

	func gunwale(t: float) -> Vector3:
		var p := sec(t)
		return p[p.size() - 1]

	## Hull surface x at height y (topside between the knuckle and the rub rail), with its normal.
	func side_at(t: float, y: float) -> Array:
		var p := sec(t)
		for i in range(4, 7):
			var a := p[i]
			var b := p[i + 1]
			if y <= b.y or i == 6:
				var f := clampf((y - a.y) / maxf(b.y - a.y, 0.001), 0.0, 1.0)
				var d := b - a
				var n := Vector3(d.y, -d.x, 0.0).normalized()
				return [a.lerp(b, f), n]
		return [p[6], Vector3.RIGHT]

	# ------------------------------------------------------------ helpers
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

	## q() on the right side and its mirror image on the left.
	func q2(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, slot: int, hint: Vector3, ao := 1.0, mesh: VMesh = null) -> void:
		q(p0, p1, p2, p3, slot, hint, ao, mesh)
		q(mx(p0, -1), mx(p1, -1), mx(p2, -1), mx(p3, -1), slot, mx(hint, -1), ao, mesh)

	## Loft of half sections (x >= 0, same point count) mirrored to both sides: smooth along the
	## length, creased between bands. slot_fn(band, z_mid) -> slot.
	func loft(rings: Array, slot_fn: Callable, ao := 0.95) -> void:
		var n_r := rings.size()
		var nb: int = (rings[0] as PackedVector3Array).size() - 1
		var zero := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
		for j in nb:
			var nrm: Array[Vector3] = []
			for i in n_r:
				var a: PackedVector3Array = rings[i]
				var ip: PackedVector3Array = rings[maxi(i - 1, 0)]
				var inn: PackedVector3Array = rings[mini(i + 1, n_r - 1)]
				var along := (inn[j] + inn[j + 1]) - (ip[j] + ip[j + 1])
				var nn := (a[j + 1] - a[j]).cross(along)
				nrm.append(nn.normalized() if nn.length_squared() > 1e-14 else Vector3.RIGHT)
			for i in n_r - 1:
				var a: PackedVector3Array = rings[i]
				var b: PackedVector3Array = rings[i + 1]
				var slot: int = slot_fn.call(j, (a[j].z + b[j].z) * 0.5)
				for sd: float in [1.0, -1.0]:
					var na := mx(nrm[i], sd)
					var nb2 := mx(nrm[i + 1], sd)
					vm.quad_n([mx(a[j], sd), mx(b[j], sd), mx(b[j + 1], sd), mx(a[j + 1], sd)], [na, nb2, nb2, na], slot, zero, ao)

	## Closed polygon from a half outline (x >= 0, ending on the centre line) and its mirror.
	func cap(half: PackedVector3Array, nr: Vector3, slot: int) -> void:
		var pts := PackedVector3Array()
		for p in half:
			pts.append(p)
		for k in range(half.size() - 1, -1, -1):
			if half[k].x > 0.002:
				pts.append(mx(half[k], -1))
		vm.polygon(pts, nr, slot, 0.9)

	## Box basis with y along `dir` and x as close to `side` as it can be.
	static func leg_basis(dir: Vector3, side: Vector3) -> Basis:
		var y := dir.normalized()
		var x := (side - y * side.dot(y)).normalized()
		return Basis(x, y, x.cross(y))

	func rail(pts: Array, r: float, posts_every := 2, post_len := 0.0) -> void:
		for k in pts.size() - 1:
			vm.cylinder(pts[k], pts[k + 1], r, SL.CHROME, 6, -1.0, false)
		if post_len > 0.0:
			for k in range(0, pts.size(), posts_every):
				var p: Vector3 = pts[k]
				vm.cylinder(p, p - Vector3(0, post_len, 0), r * 0.8, SL.CHROME, 5, -1.0, false)

	# ------------------------------------------------------------ build
	func build() -> VehicleMesh.Model:
		m.spec = s
		var rings := _hull()
		_decks()
		if fly:
			_salon()
			_flybridge()
		else:
			_cabin()
			_cockpit_open()
		_cockpit()
		_stern()
		_foredeck()
		_hull_details()
		m.body = ArrayMesh.new()
		vm.commit(m.body, null, "body")
		gl.commit(m.body, null, "glass")
		_collision(rings)
		_physics_points()
		m.seat_col = Color(0.9, 0.88, 0.83)
		m.interior_col = Color(0.75, 0.74, 0.7)
		m.length = L
		m.half_ext = Vector3(B * 0.5, (y_r + 1.7) * 0.5 if fly else (y_ck + 2.1) * 0.5, L * 0.5)
		m.head_pos.append(Vector3(0, sheer(0.0) + 0.1, z0 + 0.8))
		var ex := side_at(0.94, 0.48)
		var exp_: Vector3 = ex[0]
		m.exhaust_pos.append(Vector3(exp_.x, 0.48, z0 + 0.94 * Lh))
		return m

	func _hull() -> Array:
		var N := 34
		var rings: Array = []
		for i in N + 1:
			rings.append(sec(float(i) / N))
		loft(rings, func(j: int, _z: float) -> int: return SL.CHROME if j == 7 or j == 8 else SL.HULL)
		# transom
		var last: PackedVector3Array = rings[N]
		var half := PackedVector3Array()
		for k in range(last.size() - 1, -1, -1):
			half.append(last[k])
		cap(half, Vector3.BACK, SL.HULL)
		return rings

	## Foredeck (gelcoat with a crown), teak side decks along the superstructure.
	func _decks() -> void:
		var ts0 := t_of(z_s0)
		var ts1 := t_of(z_s1)
		var n := 14
		for k in n:
			var ta := ts0 * float(k) / n
			var tb := ts0 * float(k + 1) / n
			var ga := gunwale(ta)
			var gb := gunwale(tb)
			var ca := Vector3(0, ga.y + 0.07 * dk, ga.z)
			var cb := Vector3(0, gb.y + 0.07 * dk, gb.z)
			q2(ga, gb, cb, ca, SL.GELCOAT, Vector3.UP, 1.0)
		n = 10
		for k in n:
			var ta := lerpf(ts0, ts1, float(k) / n)
			var tb := lerpf(ts0, ts1, float(k + 1) / n)
			var ga := gunwale(ta)
			var gb := gunwale(tb)
			var ia := Vector3(house_w(ga.z), ga.y, ga.z)
			var ib := Vector3(house_w(gb.z), gb.y, gb.z)
			q2(ga, gb, ib, ia, SL.WOOD, Vector3.UP, 0.9)

	## Superstructure half width at the deck.
	func house_w(z: float) -> float:
		var w := half_sh(t_of(z)) - 0.5 * dk
		var u := clampf((z - z_s0) / 2.2, 0.0, 1.0)
		return w * (1.0 - 0.16 * pow(1.0 - u, 2.0))

	func salon_top(z: float) -> float:
		var u := clampf((z - z_s0) / ws_len, 0.0, 1.0)
		return lerpf(sheer(t_of(z_s0)) + 0.62, y_r, pow(u, 0.85))

	func salon_sec(z: float) -> PackedVector3Array:
		var yb := sheer(t_of(z))
		var wb := house_w(z)
		var top := salon_top(z)
		var wt := wb - 0.16
		var p := PackedVector3Array()
		p.append(Vector3(wb, yb, z))
		var y1 := minf(yb + 0.5, top - 0.25)
		p.append(Vector3(wb - 0.03, y1, z))
		p.append(Vector3(wt + 0.03, maxf(top - 0.16, y1 + 0.02), z))
		p.append(Vector3(wt, top - 0.04, z))
		p.append(Vector3(wt - 0.15, top, z))
		p.append(Vector3(0.0, top + 0.07, z))
		return p

	func _salon() -> void:
		var zf0 := z_s0 + ws_len
		var zs: Array[float] = []
		for k in 8:
			zs.append(lerpf(z_s0, zf0, pow(float(k) / 7.0, 0.8)))
		var zm := lerpf(zf0, z_s1, 0.55)
		var marks: Array[float] = [zf0 + 0.08, zm - 0.05, zm + 0.05, z_s1 - 0.35]
		var zz := zf0
		while zz < z_s1 - 0.01:
			var nx := minf(zz + 0.7, z_s1)
			for mk in marks:
				if mk > zz + 0.01 and mk < nx - 0.01:
					nx = mk
			zz = nx
			zs.append(zz)
		var rings: Array = []
		for z in zs:
			rings.append(salon_sec(z))
		loft(rings, func(j: int, z: float) -> int:
			if z < zf0 and j >= 2:
				return SL.WINDOW if j >= 3 else SL.GELCOAT
			if j == 1:
				var glass := z > z_s0 + 0.2 and z < z_s1 - 0.35 and absf(z - zm) > 0.05 and absf(z - zf0 - 0.04) > 0.04
				return SL.WINDOW if glass else SL.GELCOAT
			return SL.GELCOAT)
		# front face and aft bulkhead (down to the cockpit sole) with its glass doors
		var f0 := salon_sec(z_s0)
		var half := PackedVector3Array()
		for k in range(f0.size() - 1, -1, -1):
			half.append(f0[k])
		cap(half, Vector3.FORWARD, SL.GELCOAT)
		var a1 := salon_sec(z_s1)
		var ha := PackedVector3Array()
		for k in range(a1.size() - 1, -1, -1):
			ha.append(a1[k])
		ha.append(Vector3(a1[0].x, y_ck, z_s1))
		cap(ha, Vector3.BACK, SL.GELCOAT)
		var wd := a1[0].x - 0.22
		q(Vector3(-wd, y_ck + 0.04, z_s1 + 0.012), Vector3(wd, y_ck + 0.04, z_s1 + 0.012),
			Vector3(wd, salon_top(z_s1) - 0.2, z_s1 + 0.012), Vector3(-wd, salon_top(z_s1) - 0.2, z_s1 + 0.012), SL.WINDOW, Vector3.BACK)
		for k in 3:
			var x := lerpf(-wd, wd, (k + 1) / 4.0)
			vm.box(Vector3(x, (y_ck + salon_top(z_s1)) * 0.5 - 0.08, z_s1 + 0.02), Vector3(0.05, salon_top(z_s1) - y_ck - 0.24, 0.03), SL.CHROME)

	func _flybridge() -> void:
		var zf0 := z_s0 + ws_len
		var zf1 := z1 - 0.55
		var yf := y_r + 0.05
		var wt1 := house_w(z_s1) - 0.16
		# overhang over the cockpit
		vm.box(Vector3(0, y_r - 0.06, (z_s1 - 0.05 + zf1) * 0.5), Vector3(wt1 * 2.0, 0.14, zf1 - z_s1 + 0.05), SL.GELCOAT)
		# coaming: front arc and sides, with a smoked acrylic screen on the front
		var wf := house_w(zf0 + 1.0) - 0.2
		var path: Array[Vector3] = []
		var heights: Array[float] = []
		for k in 9:
			var a := PI * 0.5 * float(k) / 8.0
			path.append(Vector3(sin(a) * wf, y_r, zf0 + 0.08 + (1.0 - cos(a)) * 0.85))
			heights.append(lerpf(0.55, 0.5, float(k) / 8.0))
		for k in 3:
			path.append(Vector3(wf, y_r, zf0 + 0.93 + (k + 1) * 0.5))
			heights.append(lerpf(0.5, 0.42, (k + 1) / 3.0))
		for k in path.size() - 1:
			var a := path[k]
			var b := path[k + 1]
			var d := (b - a).normalized()
			var nrm := Vector3(d.z, 0, -d.x)
			var ha := heights[k]
			var hb := heights[k + 1]
			var ia := a - Vector3(d.z, 0, -d.x) * 0.09
			var ib := b - Vector3(d.z, 0, -d.x) * 0.09
			q2(a - Vector3(0, 0.03, 0), b - Vector3(0, 0.03, 0), b + Vector3(0, hb, 0), a + Vector3(0, ha, 0), SL.GELCOAT, nrm, 1.0)
			q2(a + Vector3(0, ha, 0), b + Vector3(0, hb, 0), ib + Vector3(0, hb, 0), ia + Vector3(0, ha, 0), SL.GELCOAT, Vector3.UP, 1.0)
			q2(ia + Vector3(0, ha, 0), ib + Vector3(0, hb, 0), ib + Vector3(0, 0.05, 0), ia + Vector3(0, 0.05, 0), SL.GELCOAT, -nrm, 0.85)
			if k < 8:
				var lean := Vector3(0, 0.3, 0) - nrm * 0.14
				q2(a + Vector3(0, ha, 0), b + Vector3(0, hb, 0), b + Vector3(0, hb, 0) + lean, a + Vector3(0, ha, 0) + lean, 0, nrm + Vector3.UP * 0.5, 1.0, gl)
		# nav lights on the coaming sides
		for sd: float in [-1.0, 1.0]:
			vm.box(Vector3(sd * (wf + 0.01), y_r + 0.32, zf0 + 1.1), Vector3(0.03, 0.06, 0.12), SL.LAMP)
		# helm console with gauges, wheel and throttles
		var cx := 0.62 * dk
		var cz := zf0 + 0.78
		vm.sbox(Vector3(cx, yf + 0.36, cz), Vector3(0.4, 0.36, 0.26), SL.GELCOAT, Basis(), 0.3, 10, 6)
		q(Vector3(cx - 0.36, yf + 0.74, cz - 0.08), Vector3(cx + 0.36, yf + 0.74, cz - 0.08), Vector3(cx + 0.36, yf + 0.68, cz + 0.2),
			Vector3(cx - 0.36, yf + 0.68, cz + 0.2), SL.GAUGES, Vector3(0, 1, 0.25), 1.0)
		vm.cylinder(Vector3(cx + 0.42, yf + 0.55, cz + 0.05), Vector3(cx + 0.42, yf + 0.78, cz + 0.12), 0.015, SL.CHROME, 5)
		vm.cylinder(Vector3(cx + 0.48, yf + 0.55, cz + 0.05), Vector3(cx + 0.48, yf + 0.78, cz + 0.12), 0.015, SL.CHROME, 5)
		var sw_c := Vector3(cx, yf + 0.84, cz + 0.3)
		var axis := Vector3(0, 0.55, 0.83).normalized()
		var bx := Vector3.UP.cross(axis).normalized()
		m.steer_xf = Transform3D(Basis(bx, axis.cross(bx), axis), sw_c)
		m.steer_mesh = VehicleMesh.steering_wheel_mesh(0.2)
		m.steer_ratio = 4.0
		# helm bench
		var seat := VehicleMesh.cell(6)
		var bz := zf0 + 1.62
		var bx0 := -0.55 * dk
		var bx1 := 1.15 * dk
		var bc := (bx0 + bx1) * 0.5
		var bh := (bx1 - bx0) * 0.5
		vm.box(Vector3(bc, yf + 0.2, bz), Vector3(bh * 2.0 + 0.04, 0.4, 0.55), SL.GELCOAT, Basis(), 0.85)
		vm.sbox(Vector3(bc, yf + 0.47, bz), Vector3(bh, 0.07, 0.27), SL.SEAT, Basis(), 0.3, 12, 6, 0.95, seat)
		vm.sbox(Vector3(bc, yf + 0.78, bz + 0.27), Vector3(bh, 0.25, 0.07), SL.SEAT, Basis(Vector3.RIGHT, 0.18), 0.3, 12, 6, 0.95, seat)
		# radar arch: two raked legs, a crossbar, the radome, masthead light and antennas
		var za := zf0 + 2.55
		var lx := wf - 0.1
		for sd: float in [-1.0, 1.0]:
			var a := Vector3(sd * lx, y_r, za)
			var b := Vector3(sd * (lx - 0.25), y_r + 1.42, za + 0.45)
			vm.box((a + b) * 0.5, Vector3(0.12, (b - a).length(), 0.34), SL.GELCOAT, leg_basis(b - a, Vector3(sd, 0, 0)), 1.0)
			vm.cylinder(b + Vector3(-sd * 0.1, 0.05, 0.1), b + Vector3(-sd * 0.1, 1.05, 0.15), 0.008, SL.GELCOAT, 4, 0.004)
		vm.box(Vector3(0, y_r + 1.47, za + 0.47), Vector3((lx - 0.25) * 2.0 + 0.14, 0.14, 0.42), SL.GELCOAT)
		vm.sbox(Vector3(0, y_r + 1.66, za + 0.47), Vector3(0.34, 0.11, 0.34), SL.GELCOAT, Basis(), 0.8, 12, 6)
		vm.box(Vector3(0, y_r + 1.58, za + 0.22), Vector3(0.05, 0.08, 0.05), SL.LAMP)
		# sunpad aft of the arch and the rail round the overhang
		var sp_z := (za + 0.75 + zf1 - 0.3) * 0.5
		var sp_x0 := -0.15 * dk
		var sp_x1 := wt1 - 0.3
		vm.sbox(Vector3((sp_x0 + sp_x1) * 0.5, yf + 0.16, sp_z), Vector3((sp_x1 - sp_x0) * 0.5, 0.1, (zf1 - 0.3 - za - 0.75) * 0.5), SL.SEAT, Basis(), 0.25, 12, 6, 0.95, seat)
		var rp: Array = [Vector3(wf - 0.02, y_r + 0.85, zf0 + 2.45), Vector3(wt1 - 0.06, y_r + 0.85, zf1 - 0.5),
			Vector3(wt1 - 0.25, y_r + 0.85, zf1 - 0.06), Vector3(0, y_r + 0.85, zf1 - 0.06)]
		for sd: float in [-1.0, 1.0]:
			var pts: Array = []
			for p: Vector3 in rp:
				pts.append(mx(p, sd))
			rail(pts, 0.018, 1, 0.8)
		# stairs from the cockpit up to the flybridge (port side)
		var sx := -(wt1 - 0.45)
		for k in 8:
			var f := (k + 1) / 9.0
			vm.box(Vector3(sx, lerpf(y_ck, y_r, f), z_s1 + 1.95 - f * 1.75), Vector3(0.58, 0.05, 0.26), SL.GELCOAT, Basis(), 0.9)
		var s0 := Vector3(sx - 0.33, y_ck + 0.9, z_s1 + 1.95)
		var s1 := Vector3(sx - 0.33, y_r + 0.9, z_s1 + 0.2)
		vm.cylinder(s0, s1, 0.016, SL.CHROME, 6)
		vm.cylinder(s0, s0 - Vector3(0, 0.9, 0), 0.016, SL.CHROME, 5)
		# seats: helm (driver), bench beside it, cockpit
		var hip := Vector3(cx, yf + 0.6, bz - 0.02)
		m.seats.append({"hip": hip, "door": -1, "exit": Vector3(-B * 0.5 - 0.9, 0.0, 0.0), "anim": "drive"})
		m.seats.append({"hip": Vector3(-0.15 * dk, yf + 0.6, bz - 0.02), "door": -1, "exit": Vector3(-B * 0.5 - 0.9, 0.0, 1.0), "anim": "sit"})
		m.eye = hip + Vector3(0, 0.82, -0.04)
		var zsd := z_s1 - 1.0
		var ysd := sheer(t_of(zsd)) + 0.02
		var xsd := house_w(zsd) + 0.25
		m.extra["board"] = [[Vector3(0.8 * dk, y_ck + 0.02, z1 - 1.05)],
			[Vector3(xsd, ysd, zsd), Vector3(1.55 * dk, y_ck + 0.02, z_s1 + 0.6)],
			[Vector3(-xsd, ysd, zsd), Vector3(-1.55 * dk, y_ck + 0.02, z_s1 + 0.6)]]
		m.extra["route"] = [Vector3(sx + 0.05, y_ck + 0.02, z_s1 + 2.2), Vector3(sx + 0.05, yf + 0.02, z_s1 + 0.05),
			Vector3(sx + 0.05, yf + 0.02, bz - 0.5), Vector3(cx, yf + 0.02, bz - 0.5)]

	## Sport cruiser: low cabin trunk with portlights and a deck hatch.
	func _cabin() -> void:
		var zs: Array[float] = []
		for k in 9:
			zs.append(lerpf(z_s0, z_s1, float(k) / 8.0))
		var rings: Array = []
		for z in zs:
			var yb := sheer(t_of(z))
			var wb := house_w(z)
			var u := (z - z_s0) / (z_s1 - z_s0)
			var top := yb + lerpf(0.32, 0.5, smoothstep(0.0, 0.7, u))
			var p := PackedVector3Array()
			p.append(Vector3(wb, yb, z))
			p.append(Vector3(wb - 0.04, lerpf(yb, top, 0.35), z))
			p.append(Vector3(wb - 0.07, lerpf(yb, top, 0.75), z))
			p.append(Vector3(wb - 0.16, top, z))
			p.append(Vector3(0.0, top + 0.06, z))
			rings.append(p)
		loft(rings, func(j: int, z: float) -> int:
			var u := (z - z_s0) / (z_s1 - z_s0)
			return SL.WINDOW if j == 1 and u > 0.25 and u < 0.85 else SL.GELCOAT)
		var f0: PackedVector3Array = rings[0]
		var half := PackedVector3Array()
		for k in range(f0.size() - 1, -1, -1):
			half.append(f0[k])
		cap(half, Vector3.FORWARD, SL.GELCOAT)
		var last: PackedVector3Array = rings[rings.size() - 1]
		var top_e := last[last.size() - 1].y
		vm.box(Vector3(0, top_e + 0.01, lerpf(z_s0, z_s1, 0.45)), Vector3(0.6, 0.03, 0.6), SL.WINDOW)

	## Sport cruiser: windscreen, helm, lounge and hardtop over the cockpit.
	func _cockpit_open() -> void:
		var yb := sheer(t_of(z_s1))
		var wb := house_w(z_s1)
		var seat := VehicleMesh.cell(6)
		# aft face of the cabin down to the cockpit sole, with the companionway door
		var top_e := yb + 0.5
		var face := PackedVector3Array([Vector3(0, top_e + 0.06, z_s1), Vector3(wb - 0.16, top_e, z_s1), Vector3(wb, yb, z_s1), Vector3(wb, y_ck, z_s1)])
		cap(face, Vector3.BACK, SL.GELCOAT)
		q(Vector3(-0.32, y_ck + 0.05, z_s1 + 0.012), Vector3(0.32, y_ck + 0.05, z_s1 + 0.012), Vector3(0.32, top_e - 0.05, z_s1 + 0.012),
			Vector3(-0.32, top_e - 0.05, z_s1 + 0.012), SL.WINDOW, Vector3.BACK)
		# wrap-around windscreen on the cabin top
		var arc := 12
		for k in arc:
			var a0 := lerpf(-1.3, 1.3, float(k) / arc)
			var a1 := lerpf(-1.3, 1.3, float(k + 1) / arc)
			var r := wb - 0.12
			var p0 := Vector3(sin(a0) * r, top_e + 0.03, z_s1 - 0.1 - cos(a0) * 0.55 + 0.4)
			var p1 := Vector3(sin(a1) * r, top_e + 0.03, z_s1 - 0.1 - cos(a1) * 0.55 + 0.4)
			var up := Vector3(0, 0.5, 0.35)
			gl.quad(p0, p1, p1 + up, p0 + up, (Vector3(sin((a0 + a1) * 0.5), 0.7, -cos((a0 + a1) * 0.5))).normalized(), 0)
			vm.cylinder(p0 + up, p1 + up, 0.018, SL.CHROME, 5, -1.0, false)
		# helm console, wheel, seats
		var cx := 0.6 * dk
		var cz := z_s1 + 0.55
		vm.sbox(Vector3(cx, y_ck + 0.42, cz), Vector3(0.36, 0.42, 0.25), SL.GELCOAT, Basis(), 0.3, 10, 6)
		q(Vector3(cx - 0.32, y_ck + 0.86, cz - 0.05), Vector3(cx + 0.32, y_ck + 0.86, cz - 0.05), Vector3(cx + 0.32, y_ck + 0.8, cz + 0.2),
			Vector3(cx - 0.32, y_ck + 0.8, cz + 0.2), SL.GAUGES, Vector3(0, 1, 0.25), 1.0)
		var sw_c := Vector3(cx, y_ck + 0.95, cz + 0.32)
		var axis := Vector3(0, 0.55, 0.83).normalized()
		var bx := Vector3.UP.cross(axis).normalized()
		m.steer_xf = Transform3D(Basis(bx, axis.cross(bx), axis), sw_c)
		m.steer_mesh = VehicleMesh.steering_wheel_mesh(0.19)
		m.steer_ratio = 3.5
		var hz := z_s1 + 1.35
		for sd: float in [-1.0, 1.0]:
			var x := sd * 0.6 * dk
			vm.box(Vector3(x, y_ck + 0.22, hz), Vector3(0.6, 0.44, 0.5), SL.GELCOAT, Basis(), 0.85)
			vm.sbox(Vector3(x, y_ck + 0.5, hz), Vector3(0.28, 0.07, 0.26), SL.SEAT, Basis(), 0.3, 10, 6, 0.95, seat)
			vm.sbox(Vector3(x, y_ck + 0.82, hz + 0.25), Vector3(0.28, 0.26, 0.07), SL.SEAT, Basis(Vector3.RIGHT, 0.15), 0.3, 10, 6, 0.95, seat)
		# hardtop on raked posts, with a smoked sunroof
		var ht_y := y_ck + 2.05
		var ht0 := z_s1 - 0.35
		var ht1 := z_s1 + 2.25
		var hw := wb - 0.12
		vm.sbox(Vector3(0, ht_y, (ht0 + ht1) * 0.5), Vector3(hw, 0.05, (ht1 - ht0) * 0.5), SL.GELCOAT, Basis(), 0.2, 12, 4)
		vm.box(Vector3(0, ht_y + 0.052, (ht0 + ht1) * 0.5 - 0.1), Vector3(hw * 0.9, 0.01, (ht1 - ht0) * 0.45), SL.WINDOW)
		for sd: float in [-1.0, 1.0]:
			var a := Vector3(sd * (hw - 0.06), top_e + 0.5, z_s1 + 0.05)
			var b := Vector3(sd * (hw - 0.08), ht_y - 0.03, ht0 + 0.15)
			vm.cylinder(a, b, 0.03, SL.CHROME, 6)
			var c := Vector3(sd * (hw - 0.05), yb, ht1 - 0.2)
			var d := Vector3(sd * (hw - 0.08), ht_y - 0.03, ht1 - 0.35)
			vm.box((c + d) * 0.5, Vector3(0.1, (d - c).length(), 0.22), SL.GELCOAT, leg_basis(d - c, Vector3(sd, 0, 0)), 1.0)
			vm.box(Vector3(sd * (hw + 0.01), ht_y - 0.02, ht0 + 0.9), Vector3(0.03, 0.05, 0.1), SL.LAMP)
		vm.box(Vector3(0, ht_y + 0.1, ht1 - 0.3), Vector3(0.05, 0.08, 0.05), SL.LAMP)
		var hip := Vector3(cx, y_ck + 0.62, hz - 0.02)
		m.seats.append({"hip": hip, "door": -1, "exit": Vector3(-B * 0.5 - 0.9, 0.0, hz), "anim": "drive"})
		m.seats.append({"hip": Vector3(-cx, y_ck + 0.62, hz - 0.02), "door": -1, "exit": Vector3(-B * 0.5 - 0.9, 0.0, hz + 0.4), "anim": "sit"})
		m.eye = hip + Vector3(0, 0.82, -0.04)
		var zh := (hz + 0.3 + z1 - 1.65) * 0.5
		var xe := gunwale(t_of(zh)).x - 0.45
		m.extra["board"] = [[Vector3(0, y_ck + 0.02, z1 - 1.8)], [Vector3(xe, y_ck + 0.02, zh)], [Vector3(-xe, y_ck + 0.02, zh)]]
		m.extra["route"] = [Vector3(0, y_ck + 0.02, zh), Vector3(0, y_ck + 0.02, hz - 0.5), Vector3(cx, y_ck + 0.02, hz - 0.5)]

	## Aft cockpit: teak sole between gelcoat bulwarks, transom bench, table.
	func _cockpit() -> void:
		var ts1 := t_of(z_s1)
		var te := t_of(z1 - 0.14)
		var n := 8
		var x_in := func(t: float) -> float: return gunwale(t).x - 0.14
		for k in n:
			var ta := lerpf(ts1, te, float(k) / n)
			var tb := lerpf(ts1, te, float(k + 1) / n)
			var ga := gunwale(ta)
			var gb := gunwale(tb)
			var ia := Vector3(x_in.call(ta), ga.y, ga.z)
			var ib := Vector3(x_in.call(tb), gb.y, gb.z)
			q2(ga, gb, ib, ia, SL.GELCOAT, Vector3.UP)
			q2(ia, ib, Vector3(ib.x, y_ck, ib.z), Vector3(ia.x, y_ck, ia.z), SL.GELCOAT, Vector3.LEFT, 0.85)
			q(Vector3(ia.x, y_ck, ia.z), Vector3(ib.x, y_ck, ib.z), Vector3(-ib.x, y_ck, ib.z), Vector3(-ia.x, y_ck, ia.z), SL.WOOD, Vector3.UP, 0.85)
		# step down from the side decks at the aft end of the superstructure
		var g1 := gunwale(ts1)
		var w1 := house_w(z_s1)
		q2(Vector3(w1, y_ck, z_s1), Vector3(x_in.call(ts1), y_ck, z_s1), Vector3(x_in.call(ts1), g1.y, z_s1), Vector3(w1, g1.y, z_s1), SL.GELCOAT, Vector3.BACK, 0.85)
		# transom bulwark: inner face and cap
		var ge := gunwale(te)
		var gt := gunwale(1.0)
		var xe: float = x_in.call(te)
		q(Vector3(-xe, y_ck, ge.z), Vector3(xe, y_ck, ge.z), Vector3(xe, ge.y, ge.z), Vector3(-xe, ge.y, ge.z), SL.GELCOAT, Vector3.FORWARD, 0.85)
		q2(Vector3(0, ge.y, ge.z), Vector3(ge.x, ge.y, ge.z), Vector3(gt.x, gt.y, gt.z), Vector3(0, gt.y, gt.z), SL.GELCOAT, Vector3.UP)
		var seat := VehicleMesh.cell(6)
		var bz := ge.z - 0.3
		vm.box(Vector3(0, y_ck + 0.2, bz), Vector3(xe * 2.0 - 0.1, 0.4, 0.5), SL.GELCOAT, Basis(), 0.85)
		vm.sbox(Vector3(0, y_ck + 0.47, bz), Vector3(xe - 0.1, 0.07, 0.24), SL.SEAT, Basis(), 0.3, 12, 6, 0.95, seat)
		vm.sbox(Vector3(0, y_ck + 0.72, ge.z - 0.06), Vector3(xe - 0.1, 0.2, 0.06), SL.SEAT, Basis(Vector3.RIGHT, 0.12), 0.3, 12, 6, 0.95, seat)
		if fly:
			vm.box(Vector3(0, y_ck + 0.72, bz - 0.95), Vector3(1.2, 0.04, 0.62), SL.WOOD)
			vm.cylinder(Vector3(0, y_ck, bz - 0.95), Vector3(0, y_ck + 0.7, bz - 0.95), 0.05, SL.CHROME, 8)
			m.seats.append({"hip": Vector3(0.6, y_ck + 0.58, bz + 0.02), "door": -1, "exit": Vector3(-B * 0.5 - 0.9, 0.0, bz), "anim": "sit"})
			m.seats.append({"hip": Vector3(-0.6, y_ck + 0.58, bz + 0.02), "door": -1, "exit": Vector3(-B * 0.5 - 0.9, 0.0, bz), "anim": "sit"})
		else:
			# sunpad over the engine hatch, between the lounge and the transom bench
			vm.sbox(Vector3(0, y_ck + 0.5, bz - 0.75), Vector3(xe - 0.25, 0.08, 0.42), SL.SEAT, Basis(), 0.25, 12, 6, 0.95, seat)
			vm.box(Vector3(0, y_ck + 0.22, bz - 0.75), Vector3(xe * 2.0 - 0.5, 0.44, 0.84), SL.GELCOAT, Basis(), 0.85)

	## Swim platform, steps and ladder, stern light.
	func _stern() -> void:
		var tw := half_sh(1.0) - 0.08
		var pl := L * 0.5 - z1
		var py := 0.4 * dk + 0.05
		vm.box(Vector3(0, py - 0.09, z1 + pl * 0.5), Vector3(tw * 2.0, 0.18, pl), SL.GELCOAT, Basis(), 0.9)
		vm.box(Vector3(0, py + 0.005, z1 + pl * 0.5 + 0.02), Vector3(tw * 2.0 - 0.12, 0.01, pl - 0.1), SL.WOOD, Basis(), 0.9)
		var gt := gunwale(1.0)
		for sd: float in [-1.0, 1.0]:
			for k in 2:
				var y := lerpf(py, gt.y, (k + 1) / 3.0)
				vm.box(Vector3(sd * (tw - 0.35), y, z1 + 0.12), Vector3(0.6, 0.05, 0.24), SL.WOOD, Basis(), 0.9)
		for sd: float in [-1.0, 1.0]:
			vm.cylinder(Vector3(sd * 0.22, py, z1 + pl - 0.05), Vector3(sd * 0.22, py - 0.75, z1 + pl - 0.05), 0.015, SL.CHROME, 5)
		for k in 3:
			vm.cylinder(Vector3(-0.22, py - 0.2 - k * 0.22, z1 + pl - 0.05), Vector3(0.22, py - 0.2 - k * 0.22, z1 + pl - 0.05), 0.013, SL.CHROME, 5)
		vm.box(Vector3(0, gt.y - 0.12, z1 + 0.01), Vector3(0.06, 0.04, 0.02), SL.LAMP)

	## Foredeck: sunpad, hatches, windlass, anchor on the bow roller, cleats and the bow rail.
	func _foredeck() -> void:
		var seat := VehicleMesh.cell(6)
		var ts0 := t_of(z_s0)
		var zc := z_s0 - (1.25 if fly else 1.0)
		var tc := t_of(zc)
		var ga := gunwale(t_of(zc - 0.8))
		var gb := gunwale(t_of(zc + 0.8))
		var pitch := atan2(ga.y - gb.y, gb.z - ga.z)
		var gc := gunwale(tc)
		var w := minf(1.15 * dk, gc.x - 0.55)
		vm.sbox(Vector3(0, gc.y + 0.07 * dk + 0.11, zc), Vector3(w, 0.09, 0.82), SL.SEAT, Basis(Vector3.RIGHT, pitch), 0.25, 12, 6, 0.95, seat)
		var gh := gunwale(t_of(zc - 1.4))
		vm.box(Vector3(0, gh.y + 0.08 * dk, zc - 1.4), Vector3(0.55, 0.03, 0.55), SL.WINDOW, Basis(Vector3.RIGHT, pitch))
		var g0 := gunwale(0.0)
		var gw := gunwale(0.07)
		vm.cylinder(Vector3(0, gw.y + 0.06, gw.z), Vector3(0, gw.y + 0.2, gw.z), 0.1, SL.CHROME, 10)
		vm.box(Vector3(0, g0.y - 0.02, g0.z + 0.12), Vector3(0.14, 0.1, 0.5), SL.CHROME)
		vm.sbox(Vector3(0, g0.y - 0.16, g0.z - 0.05), Vector3(0.12, 0.13, 0.06), SL.CHROME, Basis(), 0.6, 8, 4)
		for tz: float in [0.1, ts0 + 0.12, 0.97]:
			var g := gunwale(tz)
			for sd: float in [-1.0, 1.0]:
				vm.box(Vector3(sd * (g.x - 0.12), g.y + 0.04, g.z), Vector3(0.06, 0.05, 0.26), SL.CHROME)
		# bow rail from the stem along the side decks
		var t_end := t_of(z_s1 - 0.3) if fly else t_of(z_s1 + 0.3)
		for sd: float in [-1.0, 1.0]:
			var pts: Array = []
			var n := 12
			for k in n + 1:
				var t := lerpf(0.012, t_end, pow(float(k) / n, 1.15))
				var g := gunwale(t)
				pts.append(Vector3(sd * maxf(g.x - 0.07, 0.0), g.y + 0.62, g.z - (0.1 if k == 0 else 0.0)))
			rail(pts, 0.016, 2, 0.6)

	## Strip windows and portholes in the topsides, exhaust outlets, shafts, props and rudders.
	func _hull_details() -> void:
		var n := 9
		for k in n:
			var ta := lerpf(0.24, 0.53, float(k) / n)
			var tb := lerpf(0.24, 0.53, float(k + 1) / n)
			var sa := sheer(ta)
			var sb := sheer(tb)
			var ua := float(k) / n
			var ub := float(k + 1) / n
			var la := sa - lerpf(0.7, 0.85, ua) * dk
			var lb := sb - lerpf(0.7, 0.85, ub) * dk
			var ha := sa - 0.48 * dk
			var hb := sb - 0.48 * dk
			var pa0: Array = side_at(ta, la)
			var pb0: Array = side_at(tb, lb)
			var pa1: Array = side_at(ta, ha)
			var pb1: Array = side_at(tb, hb)
			var o := 0.012
			q2((pa0[0] as Vector3) + (pa0[1] as Vector3) * o, (pb0[0] as Vector3) + (pb0[1] as Vector3) * o,
				(pb1[0] as Vector3) + (pb1[1] as Vector3) * o, (pa1[0] as Vector3) + (pa1[1] as Vector3) * o, SL.WINDOW, Vector3.RIGHT, 1.0)
		for tp: float in [0.13, 0.17]:
			var y := sheer(tp) - 0.62 * dk
			var sp: Array = side_at(tp, y)
			var c: Vector3 = sp[0]
			var nrm: Vector3 = sp[1]
			c.z = z0 + tp * Lh + (sheer(tp) - y) * 0.55 * pow(1.0 - clampf(tp / 0.28, 0.0, 1.0), 2.0)
			for sd: float in [-1.0, 1.0]:
				var nn := mx(nrm, sd)
				var bs := Basis(nn.cross(Vector3.UP).normalized(), Vector3.UP, nn).orthonormalized()
				vm.sbox(mx(c, sd) + nn * 0.004, Vector3(0.11, 0.07, 0.012), SL.WINDOW, bs, 0.5, 8, 4)
		var ex: Array = side_at(0.94, 0.48)
		for sd: float in [-1.0, 1.0]:
			var e := mx(ex[0] as Vector3, sd)
			e.z = z0 + 0.94 * Lh
			vm.sbox(e, Vector3(0.03, 0.08, 0.17), SL.TRIM, Basis(), 0.5, 8, 4)
		var px := 0.8 * dk
		for sd: float in [-1.0, 1.0]:
			var a := Vector3(sd * px, -0.62 * dk, z1 - 5.0 * dk)
			var b := Vector3(sd * px, -0.86 * dk, z1 - 1.3 * dk)
			vm.cylinder(a, b, 0.045, SL.DISC, 8)
			vm.box(Vector3(sd * px, -0.7 * dk, z1 - 1.75 * dk), Vector3(0.04, 0.3, 0.12), SL.DISC)
			vm.cylinder(b, b + Vector3(0, -0.01, 0.12), 0.34 * dk, SL.DISC, 12)
			vm.box(Vector3(sd * px, -0.72 * dk, z1 - 0.72 * dk), Vector3(0.05, 0.5 * dk, 0.42 * dk), SL.DISC)

	func _collision(rings: Array) -> void:
		var hull := PackedVector3Array()
		for i in range(0, rings.size(), 2):
			var r: PackedVector3Array = rings[i]
			for k: int in [0, 2, 4, 6, 10]:
				var p := r[k]
				hull.append(p)
				if p.x > 0.002:
					hull.append(mx(p, -1))
		m.hulls.append(hull)
		var top := y_r if fly else y_ck + 2.1
		var a := house_w(z_s0) - 0.1
		var b := house_w(z_s1) - 0.1
		var sup := PackedVector3Array()
		for sd: float in [-1.0, 1.0]:
			sup.append(Vector3(sd * a, sheer(t_of(z_s0)), z_s0))
			sup.append(Vector3(sd * b, sheer(t_of(z_s1)), z_s1))
			sup.append(Vector3(sd * (a - 0.2), top, z_s0 + ws_len))
			sup.append(Vector3(sd * (b - 0.2), top, z_s1))
		m.hulls.append(sup)

	## Buoyancy points, propeller, centre of mass.
	func _physics_points() -> void:
		var d0 := float(s.get("buoy_d", 0.5))
		var buoy: Array[Vector3] = []
		for zz: float in [0.12, 0.27, 0.42, 0.57, 0.72, 0.88]:
			var bw := half_wl(zz)
			for sd: float in [-1.0, 1.0]:
				buoy.append(Vector3(sd * minf(0.3 * B, 0.65 * bw), -d0, z0 + zz * Lh))
		var zc := 0.0
		for p in buoy:
			zc += p.z
		zc /= buoy.size()
		m.com = Vector3(0, -0.15 * dk, zc + 0.25)
		m.extra["buoy"] = buoy
		m.extra["buoy_d"] = d0
		m.extra["prop"] = Vector3(0, -0.86 * dk, z1 - 1.2 * dk)
		m.extra["rudder"] = Vector3(0, -0.72 * dk, z1 - 0.72 * dk)
