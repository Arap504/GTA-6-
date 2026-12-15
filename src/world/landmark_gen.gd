class_name LandmarkGen
extends RefCounted
## Unique structures: Solmare Bay Bridge, Alba Tunnel, Iron Harbor (quay, cranes, containers,
## container ship), Marisol Beach (palms, lifeguard towers, pier), marina, airport and the
## Monte Alba radio mast. Each element belongs to exactly one chunk (by its anchor point).

const GL := CityStyle.GL
const RC := CityStyle.RC
const CONCRETE := Color(0.62, 0.61, 0.58)


static func build(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	_bridge(o, cb)
	_tunnel(o, cb)
	_harbor(o, cb)
	_beach(o, cb)
	_marina(o, cb)
	_airport(o, cb)
	_mast(o, cb)


static func _beam_basis(a: Vector3, b: Vector3) -> Basis:
	var fwd := (b - a).normalized()
	var up := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(fwd).normalized()
	return Basis(x, fwd.cross(x).normalized(), fwd)


# --------------------------------------------------------------------- bridge
static func _ground_under(city: CityData, x: float) -> float:
	if x < CityData.QUAY_X:
		return CityData.BASE_H
	return maxf(city.height_at(x, CityData.BRIDGE_Z), -3.0)


static func _bridge(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	if not o.crect.intersects(Rect2(1170.0, 640.0, 420.0, 120.0)):
		return
	var city := cb.city
	var hw := CityStyle.road_half_width(RC.BRIDGE)
	var z0 := CityData.BRIDGE_Z
	var x0 := CityData.BRIDGE_X0 + 6.6
	var x1 := CityData.BRIDGE_X1 - 4.0
	var pm := o.g("props")
	var x := x0
	while x < x1 - 0.01:
		var xa := x
		var xb := minf(x + 10.0, x1)
		x = xb
		var mid := (xa + xb) * 0.5
		if not o.has_p(Vector2(mid, z0)):
			continue
		var ya := city.bridge_height(xa)
		var yb := city.bridge_height(xb)
		var ga := _ground_under(city, xa)
		var gb := _ground_under(city, xb)
		var bot_a := maxf(ya - 1.9, ga - 0.3) if ya - 1.9 > ga + 0.5 else ga - 0.3
		var bot_b := maxf(yb - 1.9, gb - 0.3) if yb - 1.9 > gb + 0.5 else gb - 0.3
		for sd: float in [-1.0, 1.0]:
			var zb := z0 + sd * (hw + 0.3)
			PropGen.mat(pm, CONCRETE * 1.05, 0.8)
			pm.beam(Vector3(xa, ya + 0.5, zb), Vector3(xb, yb + 0.5, zb), 0.55, 1.0)
			o.box_col(Vector3(mid, (ya + yb) * 0.5 + 0.5, zb), Vector3(xb - xa, 1.0, 0.55), Basis(Vector3(0, 0, 1), atan2(yb - ya, xb - xa)))
			# fascia (deck side or embankment wall)
			var zf := z0 + sd * (hw + 0.6)
			PropGen.mat(pm, CONCRETE * 0.9, 0.85)
			pm.quad(Vector3(xa, ya, zf), Vector3(xb, yb, zf), Vector3(xb, bot_b, zf), Vector3(xa, bot_a, zf), Vector3(0, 0, sd),
				Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
			# deck edge between road and barrier
			pm.quad(Vector3(xa, ya, z0 + sd * hw), Vector3(xb, yb, z0 + sd * hw), Vector3(xb, yb, zf), Vector3(xa, ya, zf), Vector3.UP,
				Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
			if int(xa / 30.0) != int(xb / 30.0) and o.lod == 0:
				var side := 1.0 if int(xb / 30.0) % 2 == 0 else -1.0
				if side == sd:
					PropGen.street_lamp(o, Vector3(xb, city.bridge_height(xb) + 1.0, z0 + sd * (hw + 0.3)), Vector2(0, -sd), 8.0, 2.4, city.bridge_height(xb))
		if bot_a > ga and bot_b > gb:
			PropGen.mat(pm, CONCRETE * 0.6, 0.9)
			pm.quad(Vector3(xa, bot_a, z0 - hw - 0.6), Vector3(xb, bot_b, z0 - hw - 0.6), Vector3(xb, bot_b, z0 + hw + 0.6), Vector3(xa, bot_a, z0 + hw + 0.6),
				Vector3.DOWN, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
		# deck collision (oriented slab)
		var ang := atan2(yb - ya, xb - xa)
		o.box_col(Vector3(mid, (ya + yb) * 0.5 - 0.5, z0), Vector3((xb - xa) / cos(ang) + 0.2, 1.0, hw * 2.0 + 1.2), Basis(Vector3(0, 0, 1), ang))
	# pillars
	for px: float in [1285.0, 1375.0, 1470.0]:
		if not o.has_p(Vector2(px, z0)):
			continue
		var y := city.bridge_height(px) - 1.9
		PropGen.mat(pm, CONCRETE * 0.85, 0.85)
		for sd: float in [-1.0, 1.0]:
			pm.cylinder(Vector3(px, -10.0, z0 + sd * 5.0), 1.5, y + 10.0, 10)
			o.cyl_col(Vector3(px, -10.0, z0 + sd * 5.0), 1.5, y + 10.0)
		pm.box(Vector3(px, y - 0.8, z0), Vector3(3.2, 1.6, hw * 2.0 + 1.0))
	# cable-stayed pylons
	for px: float in [1330.0, 1420.0]:
		if not o.has_p(Vector2(px, z0)):
			continue
		var deck := city.bridge_height(px)
		PropGen.mat(pm, Color(0.8, 0.79, 0.76), 0.7)
		var tops: Array[Vector3] = []
		for sd: float in [-1.0, 1.0]:
			var a := Vector3(px, -8.0, z0 + sd * 12.5)
			var b := Vector3(px, 74.0, z0 + sd * 3.6)
			pm.beam(a, b, 2.6, 2.6)
			tops.append(b)
			o.box_col((a + b) * 0.5, Vector3(2.6, 2.6, a.distance_to(b)), _beam_basis(a, b))
		# cross beams
		var leg_z := func(y: float) -> float: return lerpf(12.5, 3.6, (y + 8.0) / 82.0)
		var yc := deck - 2.6
		pm.box(Vector3(px, yc, z0), Vector3(2.4, 2.2, leg_z.call(yc) * 2.0))
		pm.box(Vector3(px, 62.0, z0), Vector3(2.2, 2.0, leg_z.call(62.0) * 2.0))
		pm.box(Vector3(px, 73.0, z0), Vector3(2.2, 2.0, leg_z.call(73.0) * 2.0 + 2.0))
		# stay cables
		PropGen.mat(pm, Color(0.92, 0.92, 0.9), 0.3, 0.6)
		for sd: float in [-1.0, 1.0]:
			for k in range(1, 8):
				for dirx: float in [-1.0, 1.0]:
					var ax := px + dirx * (k * 6.5 + 4.0)
					var anchor := Vector3(ax, city.bridge_height(ax) + 0.6, z0 + sd * (hw + 0.45))
					var ya := 70.0 - k * 2.2
					var top := Vector3(px + dirx * 1.0, ya, z0 + sd * leg_z.call(ya))
					pm.beam(anchor, top, 0.16)
		PropGen.mat(pm, Color(1.0, 0.1, 0.05), 0.5, 0.0, 2.0)
		for t in tops:
			pm.box(t + Vector3(0, 1.6, 0), Vector3(0.6, 0.6, 0.6))


# --------------------------------------------------------------------- tunnel
static func _tunnel_edge(city: CityData) -> int:
	for e in city.edge_cls.size():
		if city.edge_cls[e] == RC.TUNNEL:
			return e
	return -1


static func _tunnel(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	var X := CityData.TUNNEL_X
	if not o.crect.intersects(Rect2(X - 40.0, CityData.TUNNEL_Z_N - 30.0, 80.0, CityData.TUNNEL_Z_S - CityData.TUNNEL_Z_N + 60.0)):
		return
	var city := cb.city
	var e := _tunnel_edge(city)
	if e < 0:
		return
	var pts: PackedVector3Array = city.edge_pts[e]
	var ys := pts[0].y
	var yn := pts[pts.size() - 1].y
	var W := 9.6
	var Ht := 7.0
	var hw := CityStyle.road_half_width(RC.TUNNEL)
	var pm := o.g("props")
	var nseg := 24
	var seg := (CityData.TUNNEL_Z_S - CityData.TUNNEL_Z_N) / nseg
	if o.lod == 0:
		for k in nseg:
			var za := CityData.TUNNEL_Z_S - k * seg
			var zb := za - seg
			var zm := (za + zb) * 0.5
			if not o.has_p(Vector2(X, zm)):
				continue
			var ya := lerpf(ys, yn, float(k) / nseg)
			var yb := lerpf(ys, yn, float(k + 1) / nseg)
			for sd: float in [-1.0, 1.0]:
				var xw := X + sd * W
				var nr := Vector3(-sd, 0, 0)
				PropGen.mat(pm, Color(0.3, 0.3, 0.3), 0.6)
				pm.quad(Vector3(xw, ya, za), Vector3(xw, yb, zb), Vector3(xw, yb + 1.4, zb), Vector3(xw, ya + 1.4, za), nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
				PropGen.mat(pm, Color(0.72, 0.71, 0.66), 0.35)
				pm.quad(Vector3(xw, ya + 1.4, za), Vector3(xw, yb + 1.4, zb), Vector3(xw, yb + Ht, zb), Vector3(xw, ya + Ht, za), nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
				# walkway
				var xi := X + sd * hw
				PropGen.mat(pm, Color(0.5, 0.5, 0.48), 0.8)
				pm.quad(Vector3(xi, ya + 0.3, za), Vector3(xi, yb + 0.3, zb), Vector3(xw, yb + 0.3, zb), Vector3(xw, ya + 0.3, za), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
				pm.quad(Vector3(xi, ya, za), Vector3(xi, yb, zb), Vector3(xi, yb + 0.3, zb), Vector3(xi, ya + 0.3, za), nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
				o.box_col(Vector3(xw + sd * 0.5, (ya + yb) * 0.5 + Ht * 0.5, zm), Vector3(1.0, Ht + 1.0, seg + 0.2))
				o.box_col(Vector3((xi + xw) * 0.5, (ya + yb) * 0.5 + 0.15, zm), Vector3(W - hw, 0.3, seg + 0.2))
				# ceiling light strip + pool
				var lx := X + sd * 3.6
				PropGen.mat(pm, Color(1.0, 0.78, 0.45), 0.5, 0.0, 2.0)
				pm.box(Vector3(lx, (ya + yb) * 0.5 + Ht - 0.12, zm), Vector3(0.35, 0.1, 2.6))
				PropGen.light_pool(o, Vector3(lx, (ya + yb) * 0.5 + 0.06, zm), 5.0, Color(0.85, 0.6, 0.32), true)
			PropGen.mat(pm, Color(0.22, 0.22, 0.23), 0.8)
			pm.quad(Vector3(X - W, ya + Ht, za), Vector3(X + W, ya + Ht, za), Vector3(X + W, yb + Ht, zb), Vector3(X - W, yb + Ht, zb), Vector3.DOWN, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
			var ang := atan2(ya - yb, za - zb)
			o.box_col(Vector3(X, (ya + yb) * 0.5 + Ht + 0.5, zm), Vector3(W * 2.0, 1.0, seg + 0.2), Basis(Vector3(1, 0, 0), -ang))
			o.box_col(Vector3(X, (ya + yb) * 0.5 - 0.5, zm), Vector3(W * 2.0, 1.0, seg + 0.2), Basis(Vector3(1, 0, 0), -ang))
	# portals
	for pd in [[CityData.TUNNEL_Z_S, 1.0, ys], [CityData.TUNNEL_Z_N, -1.0, yn]]:
		var zp: float = pd[0]
		var s: float = pd[1]
		var yr: float = pd[2]
		if not o.has_p(Vector2(X, zp - s * 4.0)):
			continue
		var top := yr + CityData.PORTAL_H
		var zback := zp - s * 8.0
		var yl := yr - 1.0
		var gm := o.g("ground")
		gm.cur_uv2 = Vector2(GL.CONCRETE, 0)
		gm.cur_col = Color(0.82, 0.81, 0.78)
		var fn := Vector3(0, 0, s)
		gm.wall(Vector2(X - 18.0, zp), Vector2(X - W, zp), yl, top, fn, 2.0)
		gm.wall(Vector2(X + W, zp), Vector2(X + 18.0, zp), yl, top, fn, 2.0)
		gm.wall(Vector2(X - W, zp), Vector2(X + W, zp), yr + Ht, top, fn, 2.0)
		gm.wall(Vector2(X - 18.0, zp), Vector2(X - 18.0, zback), yl, top, Vector3(-1, 0, 0), 2.0)
		gm.wall(Vector2(X + 18.0, zp), Vector2(X + 18.0, zback), yl, top, Vector3(1, 0, 0), 2.0)
		gm.wall(Vector2(X - 18.0, zback), Vector2(X + 18.0, zback), yl, top, -fn, 2.0)
		gm.flat(X - 18.0, minf(zp, zback), X + 18.0, maxf(zp, zback), top, 2.0)
		# protruding portal frame
		PropGen.mat(pm, Color(0.45, 0.45, 0.44), 0.8)
		pm.box(Vector3(X - W - 0.7, (yr + yr + Ht) * 0.5, zp + s * 0.4), Vector3(1.4, Ht + 0.4, 0.8))
		pm.box(Vector3(X + W + 0.7, (yr + yr + Ht) * 0.5, zp + s * 0.4), Vector3(1.4, Ht + 0.4, 0.8))
		pm.box(Vector3(X, yr + Ht + 0.7, zp + s * 0.4), Vector3(W * 2.0 + 2.8, 1.4, 0.8))
		PropGen.mat(pm, Color(1.0, 0.8, 0.5), 0.5, 0.0, 1.0)
		pm.box(Vector3(X, yr + Ht + 0.7, zp + s * 0.82), Vector3(6.0, 0.5, 0.05))
		var cz := zp - s * 4.0
		o.box_col(Vector3(X - (18.0 + W) * 0.5, (yl + top) * 0.5, cz), Vector3(18.0 - W, top - yl, 8.0))
		o.box_col(Vector3(X + (18.0 + W) * 0.5, (yl + top) * 0.5, cz), Vector3(18.0 - W, top - yl, 8.0))
		o.box_col(Vector3(X, (yr + Ht + top) * 0.5, cz), Vector3(W * 2.0, top - yr - Ht, 8.0))


# --------------------------------------------------------------------- harbor
static func _harbor(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	if not o.crect.intersects(Rect2(1180.0, -780.0, 260.0, 1440.0)):
		return
	var pm := o.g("props")
	var qx := CityData.QUAY_X
	# quay wall, kerb and bollards
	var z := cb.uz0
	while z < 640.0 - 0.01:
		var za := z
		var zb := minf(z + 32.0, 640.0)
		z = zb
		var zm := (za + zb) * 0.5
		if not o.has_p(Vector2(qx - 2.0, zm)):
			continue
		var gm := o.g("ground")
		gm.cur_uv2 = Vector2(GL.CONCRETE, 0)
		gm.cur_col = Color(0.7, 0.68, 0.64)
		gm.wall(Vector2(qx, za), Vector2(qx, zb), -9.0, CityData.BASE_H, Vector3(1, 0, 0), 2.5)
		PropGen.mat(pm, Color(0.85, 0.7, 0.12), 0.7)
		pm.box(Vector3(qx - 0.35, CityData.BASE_H + 0.12, zm), Vector3(0.7, 0.24, zb - za))
		o.box_col(Vector3(qx - 0.35, CityData.BASE_H + 0.12, zm), Vector3(0.7, 0.24, zb - za))
		var bz := za + 8.0
		while bz < zb:
			PropGen.bollard(o, Vector3(qx - 1.2, CityData.BASE_H, bz), Color(0.12, 0.12, 0.13))
			bz += 16.0
		if o.lod == 0 and int(za / 64.0) != int(zb / 64.0):
			PropGen.street_lamp(o, Vector3(qx - 2.0, CityData.BASE_H, zm), Vector2(-1, 0), 12.0, 0.6, CityData.BASE_H)
	for cz: float in [-430.0, -262.0, 150.0, 215.0]:
		_crane(o, Vector3(1245.0, CityData.BASE_H, cz), Color(0.8, 0.28, 0.08) if int(cz) % 2 == 0 else Color(0.15, 0.35, 0.6))
	# container stacks
	var regions := [Rect2(1200.0, -700.0, 38.0, 230.0), Rect2(1200.0, -150.0, 38.0, 260.0), Rect2(1200.0, 262.0, 38.0, 330.0)]
	var cols := [Color(0.55, 0.12, 0.1), Color(0.1, 0.3, 0.55), Color(0.12, 0.4, 0.25), Color(0.75, 0.5, 0.12), Color(0.6, 0.6, 0.62),
		Color(0.85, 0.85, 0.85), Color(0.35, 0.2, 0.45), Color(0.8, 0.35, 0.1)]
	for ri in regions.size():
		var r: Rect2 = regions[ri]
		if not o.crect.intersects(r.grow(8.0)):
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = 911 + ri
		var zz := r.position.y
		while zz < r.end.y - 12.0:
			var xx := r.position.x
			var col_i := 0
			while xx < r.end.x - 2.4:
				var n := rng.randi_range(0, 3)
				var c0 := rng.randi() % cols.size()
				var p := Vector3(xx + 1.22, CityData.BASE_H, zz + 6.1)
				if n > 0 and o.has_p(Vector2(p.x, p.z)):
					for k in n:
						PropGen.container(o, p + Vector3(0, k * 2.6, 0), 0.0, 12.2, cols[(c0 + k * 3) % cols.size()])
					o.box_col(p + Vector3(0, n * 1.3, 0), Vector3(2.44, n * 2.6, 12.2))
				xx += 2.6
				col_i += 1
				if col_i % 4 == 0:
					xx += 3.5
			zz += 15.0
	_ship(o, Vector3(1300.0, 0.0, -275.0), 172.0, 30.0)


static func _crane(o: ChunkBuilder.Out, base: Vector3, col: Color) -> void:
	if not o.has_p(Vector2(base.x, base.z)):
		return
	var pm := o.g("props")
	PropGen.mat(pm, col, 0.6, 0.3)
	var top := base.y + 31.0
	for lx: float in [-9.0, 11.0]:
		for lz: float in [-8.0, 8.0]:
			pm.box(Vector3(base.x + lx, (base.y + top) * 0.5, base.z + lz), Vector3(1.3, top - base.y, 1.3))
			o.box_col(Vector3(base.x + lx, (base.y + top) * 0.5, base.z + lz), Vector3(1.3, top - base.y, 1.3))
		pm.box(Vector3(base.x + lx, base.y + 1.2, base.z), Vector3(1.6, 1.4, 17.0))
		pm.box(Vector3(base.x + lx, top, base.z), Vector3(1.4, 1.6, 17.0))
	for gz: float in [-3.0, 3.0]:
		pm.box(Vector3(base.x + 15.0, top + 2.0, base.z + gz), Vector3(82.0, 2.2, 1.4))
	pm.box(Vector3(base.x - 2.0, top + 5.0, base.z), Vector3(9.0, 5.0, 8.0))
	pm.beam(Vector3(base.x + 11.0, top + 12.0, base.z), Vector3(base.x + 54.0, top + 3.0, base.z), 0.5)
	pm.beam(Vector3(base.x + 11.0, top + 12.0, base.z), Vector3(base.x - 24.0, top + 3.0, base.z), 0.5)
	pm.box(Vector3(base.x + 11.0, top + 7.5, base.z), Vector3(1.2, 9.0, 1.2))
	PropGen.mat(pm, Color(0.85, 0.85, 0.82), 0.5, 0.2)
	pm.box(Vector3(base.x + 32.0, top - 0.5, base.z), Vector3(4.0, 3.0, 5.0))
	PropGen.mat(pm, Color(1.0, 0.1, 0.05), 0.5, 0.0, 2.0)
	pm.box(Vector3(base.x + 11.0, top + 12.3, base.z), Vector3(0.4, 0.4, 0.4))
	PropGen.light_pool(o, Vector3(base.x + 2.0, base.y + 0.15, base.z), 12.0, Color(0.9, 0.85, 0.7))


static func _ship(o: ChunkBuilder.Out, c: Vector3, length: float, beam: float) -> void:
	if not o.has_p(Vector2(c.x, c.z)):
		return
	var pm := o.g("props")
	var hl := length * 0.5
	var hb := beam * 0.5
	var bow := c.z + hl
	var body_end := bow - 18.0
	# hull: red boot-top + dark blue topsides, pointed bow
	PropGen.mat(pm, Color(0.55, 0.1, 0.08), 0.6)
	pm.box(Vector3(c.x, -2.0, c.z - 9.0), Vector3(beam, 5.0, length - 18.0))
	PropGen.mat(pm, Color(0.08, 0.12, 0.22), 0.5, 0.2)
	pm.box(Vector3(c.x, 5.0, c.z - 9.0), Vector3(beam, 9.0, length - 18.0))
	for sd: float in [-1.0, 1.0]:
		var a := Vector3(c.x + sd * hb, -4.5, body_end)
		var b := Vector3(c.x + sd * hb, 9.5, body_end)
		var t0 := Vector3(c.x, -4.5, bow)
		var t1 := Vector3(c.x, 9.5, bow + 3.0)
		var nr := (t0 - a).cross(b - a).normalized() * -sd
		if nr.x * sd < 0.0:
			nr = -nr
		pm.quad(a, t0, t1, b, nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	PropGen.mat(pm, Color(0.32, 0.3, 0.28), 0.8)
	pm.tri(Vector3(c.x - hb, 9.5, body_end), Vector3(c.x + hb, 9.5, body_end), Vector3(c.x, 9.5, bow + 3.0), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	pm.box(Vector3(c.x, 9.6, c.z - 9.0), Vector3(beam - 0.4, 0.2, length - 18.0))
	# superstructure (accommodation block) at the stern with windows
	var stern := c.z - hl
	var fr := BuildingGen.Frame.new(c.x, stern + 12.0, 0.0)
	BuildingGen._walls_box(o.g("building"), fr, Vector2(-hb + 2.0, -8.0), Vector2(hb - 2.0, 8.0), 9.7, 26.0, CityStyle.F.HOSPITAL, Color(0.95, 0.95, 0.95))
	PropGen.mat(pm, Color(0.9, 0.9, 0.9), 0.6)
	pm.box(Vector3(c.x, 26.3, stern + 12.0), Vector3(beam + 4.0, 0.6, 18.0))
	PropGen.mat(pm, Color(0.75, 0.2, 0.1), 0.6)
	pm.box(Vector3(c.x, 30.0, stern + 4.0), Vector3(4.5, 8.0, 5.0))
	PropGen.mat(pm, Color(1.0, 0.95, 0.8), 0.5, 0.0, 1.0)
	pm.box(Vector3(c.x, 36.0, stern + 12.0), Vector3(0.3, 0.3, 0.3))
	# container cargo
	var cols := [Color(0.55, 0.12, 0.1), Color(0.1, 0.3, 0.55), Color(0.12, 0.4, 0.25), Color(0.75, 0.5, 0.12), Color(0.6, 0.6, 0.62), Color(0.85, 0.85, 0.85)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var zrow := stern + 26.0
	while zrow < body_end - 6.0:
		var nh := rng.randi_range(2, 4)
		if o.lod == 1:
			PropGen.mat(pm, cols[rng.randi() % cols.size()] * 0.9, 0.7)
			pm.box(Vector3(c.x, 9.7 + nh * 1.3, zrow + 6.1), Vector3(beam - 3.0, nh * 2.6, 12.2))
		else:
			for col in 11:
				var h2 := clampi(nh + rng.randi_range(-1, 1), 1, 4)
				for k in h2:
					PropGen.container(o, Vector3(c.x - hb + 2.0 + col * 2.5 + 1.25, 9.7 + k * 2.6, zrow + 6.1), 0.0, 12.2, cols[rng.randi() % cols.size()])
		zrow += 12.8
	o.box_col(Vector3(c.x, 2.5, c.z - 9.0), Vector3(beam, 14.0, length - 18.0))
	o.box_col(Vector3(c.x, 17.8, stern + 12.0), Vector3(beam - 4.0, 16.3, 16.0))


# ---------------------------------------------------------------------- beach
static func _beach(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	if not o.crect.intersects(Rect2(-1250.0, 715.0, 2400.0, 280.0)):
		return
	var city := cb.city
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var x := -1180.0
	while x < 1100.0:
		var jit := rng.randf_range(-4.0, 4.0)
		var sc := rng.randf_range(0.85, 1.25)
		var roll := rng.randf()
		var zj := rng.randf_range(0.0, 2.5)
		var p := Vector2(x + jit, 731.5 + zj)
		x += 22.0
		if roll < 0.12 or not o.has_p(p) or absf(p.x + 150.0) < 8.0:
			continue
		NatureGen.tree(o, Vector3(p.x, city.height_at(p.x, p.y) - 0.1, p.y), NatureGen.T.PALM, sc, int(p.x * 7.0) + 100000)
	if o.lod == 0:
		x = -1170.0
		while x < 1110.0:
			var p := Vector2(x, 727.3)
			if o.has_p(p):
				PropGen.street_lamp(o, Vector3(p.x, CityData.BASE_H + CityData.CURB, p.y), Vector2(0, -1), 4.6, 0.35, CityData.BASE_H + CityData.CURB)
			x += 36.0
	for k in 9:
		var p := Vector2(-1050.0 + k * 262.0, 795.0)
		if o.has_p(p):
			_lifeguard(o, Vector3(p.x, city.height_at(p.x, p.y), p.y), k)
	_pier(o, cb)


static func _lifeguard(o: ChunkBuilder.Out, p: Vector3, k: int) -> void:
	var pm := o.g("props")
	PropGen.mat(pm, Color(0.85, 0.82, 0.75), 0.8)
	for q in 4:
		var off := Vector3(-1.3 + (q % 2) * 2.6, 0, -1.3 + (q / 2) * 2.6)
		pm.box(p + off + Vector3(0, 1.3, 0), Vector3(0.2, 2.6, 0.2))
	pm.box(p + Vector3(0, 2.65, 0), Vector3(3.6, 0.15, 3.6))
	PropGen.mat(pm, [Color(0.3, 0.6, 0.85), Color(0.95, 0.8, 0.25), Color(0.9, 0.45, 0.6)][k % 3], 0.7)
	pm.box(p + Vector3(0, 3.8, -0.3), Vector3(3.0, 2.2, 2.4))
	PropGen.mat(pm, Color(0.9, 0.2, 0.15), 0.7)
	pm.box(p + Vector3(0, 5.05, -0.3), Vector3(3.6, 0.25, 3.2))
	PropGen.mat(pm, Color(0.85, 0.82, 0.75), 0.8)
	pm.beam(p + Vector3(0, 0.1, 4.5), p + Vector3(0, 2.6, 1.7), 1.0, 0.12)
	o.box_col(p + Vector3(0, 3.2, 0), Vector3(3.6, 3.6, 3.6))


static func _pier(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	var x := -150.0
	var w := 9.0
	var y := CityData.BASE_H + CityData.CURB
	var z := 728.0
	var z_end := 980.0
	var pm := o.g("props")
	while z < z_end - 0.01:
		var za := z
		var zb := minf(z + 32.0, z_end)
		z = zb
		var zm := (za + zb) * 0.5
		if not o.has_p(Vector2(x, zm)):
			continue
		var gm := o.g("ground")
		gm.cur_uv2 = Vector2(GL.WOOD, 0)
		gm.cur_col = Color(0.9, 0.82, 0.72)
		gm.box(Vector3(x, y - 0.25, zm), Vector3(w, 0.5, zb - za), Basis.IDENTITY, 3.0, true)
		o.box_col(Vector3(x, y - 0.25, zm), Vector3(w, 0.5, zb - za))
		PropGen.mat(pm, Color(0.45, 0.36, 0.28), 0.9)
		var pz := za + 4.0
		while pz < zb:
			for sd: float in [-1.0, 1.0]:
				pm.cylinder(Vector3(x + sd * (w * 0.5 - 0.3), -6.0, pz), 0.25, 6.0 + y - 0.5, 6)
			pz += 8.0
		for sd: float in [-1.0, 1.0]:
			PropGen.mat(pm, Color(0.92, 0.92, 0.9), 0.6, 0.2)
			pm.box(Vector3(x + sd * (w * 0.5 - 0.1), y + 1.0, zm), Vector3(0.1, 0.08, zb - za))
			pm.box(Vector3(x + sd * (w * 0.5 - 0.1), y + 0.5, zm), Vector3(0.06, 0.05, zb - za))
			var qz := za
			while qz < zb:
				pm.box(Vector3(x + sd * (w * 0.5 - 0.1), y + 0.5, qz), Vector3(0.1, 1.0, 0.1))
				qz += 2.0
			o.box_col(Vector3(x + sd * (w * 0.5 - 0.1), y + 0.6, zm), Vector3(0.2, 1.2, zb - za))
			if o.lod == 0 and za >= 760.0:
				PropGen.street_lamp(o, Vector3(x + sd * (w * 0.5 - 0.4), y, zm), Vector2(-sd, 0), 4.2, 0.3, y)


# --------------------------------------------------------------------- marina
static func _marina(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	var x := 880.0
	if not o.crect.intersects(Rect2(820.0, 820.0, 120.0, 180.0)):
		return
	var y := 1.1
	var pm := o.g("props")
	var gm := o.g("ground")
	var z := 846.0
	while z < 990.0:
		var za := z
		var zb := z + 16.0
		z = zb
		var zm := (za + zb) * 0.5
		if not o.has_p(Vector2(x, zm)):
			continue
		gm.cur_uv2 = Vector2(GL.WOOD, 0)
		gm.cur_col = Color(0.85, 0.8, 0.72)
		gm.box(Vector3(x, y - 0.2, zm), Vector3(4.0, 0.4, 16.0), Basis.IDENTITY, 3.0, true)
		o.box_col(Vector3(x, y - 0.2, zm), Vector3(4.0, 0.4, 16.0))
		if za >= 862.0:
			for sd: float in [-1.0, 1.0]:
				var fx := x + sd * 8.0
				gm.box(Vector3(fx, y - 0.25, zm), Vector3(12.0, 0.3, 1.6), Basis.IDENTITY, 3.0, true)
				o.box_col(Vector3(fx, y - 0.25, zm), Vector3(12.0, 0.3, 1.6))
				PropGen.mat(pm, Color(0.4, 0.33, 0.27), 0.9)
				pm.cylinder(Vector3(x + sd * 13.8, -3.0, zm), 0.18, 3.0 + y + 0.8, 6)
				var bi := int(zm) % 3
				if bi != 0:
					_yacht(o, Vector3(x + sd * 8.0, 0.0, zm + sd * 4.2), PI * 0.5 * sd, 9.0 + bi * 2.5)
		if o.lod == 0 and int(za) % 32 == 14:
			PropGen.street_lamp(o, Vector3(x + 1.6, y, zm), Vector2(-1, 0), 3.8, 0.3, y)
	if o.has_p(Vector2(x, 840.0)):
		var a := Vector3(x, 0.55, 834.0)
		var b := Vector3(x, y, 846.0)
		gm.cur_uv2 = Vector2(GL.WOOD, 0)
		gm.box((a + b) * 0.5 - Vector3(0, 0.2, 0), Vector3(4.0, 0.4, a.distance_to(b)), _beam_basis(a, b), 3.0, true)
		o.box_col((a + b) * 0.5 - Vector3(0, 0.2, 0), Vector3(4.0, 0.4, a.distance_to(b)), _beam_basis(a, b))


static func _yacht(o: ChunkBuilder.Out, p: Vector3, yaw: float, length: float) -> void:
	var pm := o.g("props")
	var bs := Basis(Vector3.UP, yaw)
	var f := bs.z
	var r := bs.x
	var hw := length * 0.17
	PropGen.mat(pm, Color(0.95, 0.95, 0.96), 0.25, 0.1)
	var hb := p + Vector3(0, 0.55, 0)
	pm.box(hb - f * length * 0.1, Vector3(hw * 2.0, 1.3, length * 0.8), bs)
	var bow := hb + f * length * 0.5
	var sa := hb + f * length * 0.3 - r * hw
	var sb := hb + f * length * 0.3 + r * hw
	for sd: float in [-1.0, 1.0]:
		var e := sa if sd < 0.0 else sb
		var nr := (r * sd + f * 0.6).normalized()
		pm.quad(e - Vector3(0, 0.65, 0), bow - Vector3(0, 0.65, 0), bow + Vector3(0, 0.65, 0), e + Vector3(0, 0.65, 0), nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	pm.tri(sa + Vector3(0, 0.65, 0), sb + Vector3(0, 0.65, 0), bow + Vector3(0, 0.65, 0), Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	PropGen.mat(pm, Color(0.92, 0.92, 0.93), 0.3, 0.1)
	pm.box(hb + Vector3(0, 1.3, 0) - f * length * 0.12, Vector3(hw * 1.5, 0.9, length * 0.38), bs)
	PropGen.mat(pm, Color(0.1, 0.13, 0.16), 0.05, 0.3)
	pm.box(hb + Vector3(0, 1.35, 0) - f * length * 0.12, Vector3(hw * 1.52, 0.45, length * 0.34), bs)
	PropGen.mat(pm, Color(0.12, 0.18, 0.35), 0.4)
	pm.box(hb + Vector3(0, -0.2, 0) - f * length * 0.1, Vector3(hw * 2.02, 0.25, length * 0.8), bs)


# -------------------------------------------------------------------- airport
static func _airport(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	if not o.crect.intersects(Rect2(1470.0, 500.0, 560.0, 900.0)):
		return
	_airliner(o, Vector3(1772.0, CityData.BASE_H, 846.0), PI * 0.5, Color(0.1, 0.25, 0.55))
	_airliner(o, Vector3(1776.0, CityData.BASE_H, 916.0), PI * 0.5, Color(0.7, 0.12, 0.1))
	var pm := o.g("props")
	var z := 606.0
	while z < 1300.0:
		for lx: float in [1841.0, 1887.0]:
			if o.has_p(Vector2(lx, z)):
				PropGen.mat(pm, Color(1.0, 0.95, 0.75), 0.5, 0.0, 1.0)
				pm.box(Vector3(lx, CityData.BASE_H + 0.2, z), Vector3(0.35, 0.4, 0.35))
		z += 50.0
	for fp in [Vector2(1708.0, 805.0), Vector2(1708.0, 955.0)]:
		if o.has_p(fp):
			PropGen.street_lamp(o, Vector3(fp.x, CityData.BASE_H, fp.y), Vector2(1, 0), 18.0, 2.0, CityData.BASE_H)


static func _airliner(o: ChunkBuilder.Out, p: Vector3, yaw: float, livery: Color) -> void:
	if not o.has_p(Vector2(p.x, p.z)):
		return
	var pm := o.g("props")
	var bs := Basis(Vector3.UP, yaw)
	var f := bs.z
	var r := bs.x
	var y := p.y + 3.4
	var c := Vector3(p.x, y, p.z)
	var L := 38.0
	PropGen.mat(pm, Color(0.94, 0.94, 0.95), 0.3, 0.2)
	pm.tube(c - f * L * 0.42, c + f * L * 0.38, 2.0, 2.0, 12)
	pm.tube(c + f * L * 0.38, c + f * L * 0.5 - Vector3(0, 0.4, 0), 2.0, 0.35, 12)
	pm.tube(c - f * L * 0.42, c - f * L * 0.58 + Vector3(0, 0.9, 0), 2.0, 0.3, 12)
	PropGen.mat(pm, Color(0.08, 0.1, 0.12), 0.1, 0.3)
	pm.box(c + f * L * 0.43 + Vector3(0, 0.5, 0), Vector3(2.2, 0.5, 1.2), bs)
	PropGen.mat(pm, Color(0.75, 0.76, 0.78), 0.4, 0.5)
	for sd: float in [-1.0, 1.0]:
		var root := c - Vector3(0, 0.9, 0) + f * 1.0
		var tip := root + r * sd * 17.0 - f * 7.0 + Vector3(0, 1.2, 0)
		pm.beam(root, tip, 5.0 if false else 4.5, 0.35)
		var eng := root + r * sd * 6.0 - f * 1.5 - Vector3(0, 1.2, 0)
		PropGen.mat(pm, Color(0.85, 0.86, 0.88), 0.3, 0.6)
		pm.tube(eng - f * 2.0, eng + f * 2.4, 1.1, 1.15, 10)
		PropGen.mat(pm, Color(0.75, 0.76, 0.78), 0.4, 0.5)
		var st := c - f * L * 0.5 + Vector3(0, 0.6, 0)
		pm.beam(st, st + r * sd * 6.5 - f * 2.5, 3.0, 0.25)
	PropGen.mat(pm, livery, 0.4, 0.2)
	pm.beam(c - f * L * 0.46 + Vector3(0, 1.2, 0), c - f * L * 0.56 + Vector3(0, 7.5, 0), 4.0, 0.4)
	pm.box(c + Vector3(0, -0.2, 0) - f * 2.0 + r * 2.02, Vector3(0.05, 0.5, L * 0.7), bs)
	pm.box(c + Vector3(0, -0.2, 0) - f * 2.0 - r * 2.02, Vector3(0.05, 0.5, L * 0.7), bs)
	PropGen.mat(pm, Color(0.15, 0.15, 0.15), 0.6, 0.3)
	for gp in [c + f * L * 0.32, c - f * 2.0 + r * 3.0, c - f * 2.0 - r * 3.0]:
		var g: Vector3 = gp
		pm.cylinder(Vector3(g.x, p.y, g.z), 0.5, 1.6, 8)
	o.box_col(c, Vector3(4.0, 4.0, L), bs)
	o.box_col(c - Vector3(0, 0.9, 0) - f * 2.5, Vector3(34.0, 0.6, 6.0), bs)


static func _mast(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	var m := cb.mast
	if not o.has_p(Vector2(m.x, m.z)):
		return
	var pm := o.g("props")
	PropGen.mat(pm, Color(0.75, 0.2, 0.12), 0.6, 0.5)
	pm.tube(m - Vector3(0, 1, 0), m + Vector3(0, 22, 0), 1.2, 0.8, 4)
	PropGen.mat(pm, Color(0.92, 0.92, 0.9), 0.6, 0.5)
	pm.tube(m + Vector3(0, 22, 0), m + Vector3(0, 44, 0), 0.8, 0.3, 4)
	PropGen.mat(pm, Color(0.8, 0.8, 0.82), 0.5, 0.2)
	pm.box(m + Vector3(5.0, 1.5, 0), Vector3(5.0, 3.0, 4.0))
	PropGen.mat(pm, Color(1.0, 0.08, 0.04), 0.5, 0.0, 2.0)
	pm.box(m + Vector3(0, 44.5, 0), Vector3(0.7, 0.7, 0.7))
	pm.box(m + Vector3(0, 22.5, 0), Vector3(1.9, 0.4, 1.9))
	o.cyl_col(m - Vector3(0, 1, 0), 1.2, 45.0)
