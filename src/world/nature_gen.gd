class_name NatureGen
extends RefCounted
## Trees, bushes and rocks. LOD0 = 3D trunk + layered leaf cards with bent normals,
## LOD1 = crossed impostor cards. Vegetation scattering for the countryside.

const D := CityStyle.D
const GL := CityStyle.GL
enum T { BROAD, PALM, PINE, BUSH, FLOWER, CYPRESS }

const A_BROAD := Rect2(0.0, 0.0, 0.5, 0.5)
const A_FROND := Rect2(0.5, 0.0, 0.5, 0.25)
const A_PINE := Rect2(0.5, 0.25, 0.5, 0.25)
const A_BUSH := Rect2(0.0, 0.5, 0.5, 0.25)
const A_GRASS := Rect2(0.5, 0.5, 0.25, 0.25)
const A_FLOWER := Rect2(0.75, 0.5, 0.25, 0.25)
const A_WEEDS := Rect2(0.0, 0.75, 0.5, 0.25)
const A_BROAD_IMP := Rect2(0.5, 0.75, 0.25, 0.25)
const A_PALM_IMP := Rect2(0.75, 0.75, 0.25, 0.25)
const BARK := Color(0.3, 0.24, 0.19)
const PALM_BARK := Color(0.5, 0.43, 0.33)


static func tree(o: ChunkBuilder.Out, pos: Vector3, type: int, s: float, seed: int) -> void:
	if o.lod == 1:
		_impostor(o, pos, type, s, seed)
		return
	match type:
		T.BROAD:
			_broadleaf(o, pos, s, seed)
		T.PALM:
			_palm(o, pos, s, seed)
		T.PINE:
			_pine(o, pos, s, seed, false)
		T.CYPRESS:
			_pine(o, pos, s, seed, true)
		T.BUSH:
			_bush(o, pos, s, seed, A_BUSH)
		T.FLOWER:
			_bush(o, pos, s, seed, A_FLOWER)


## Leaf card with normals bent away from `centre` (gives a rounded, volumetric canopy).
static func _leaf_card(mb: MeshBuilder, c: Vector3, right: Vector3, up: Vector3, rect: Rect2, centre: Vector3, sway: float) -> void:
	var p0 := c - right - up
	var p1 := c + right - up
	var p2 := c + right + up
	var p3 := c - right + up
	var base := mb.vcount()
	var cc := mb.cur_col
	var pts := [p0, p1, p2, p3]
	var uvs := [Vector2(rect.position.x, rect.end.y), rect.end, Vector2(rect.end.x, rect.position.y), rect.position]
	for k in 4:
		var p: Vector3 = pts[k]
		var nr := (p - centre + Vector3(0, 0.35, 0)).normalized()
		mb.cur_col = Color(cc.r, cc.g, cc.b, sway * (0.4 if k < 2 else 1.0))
		mb.vert(p, nr, uvs[k])
	mb.cur_col = cc
	var fn := right.cross(up)
	mb.tri_idx(base, base + 1, base + 2, fn)
	mb.tri_idx(base, base + 2, base + 3, fn)


static func _broadleaf(o: ChunkBuilder.Out, pos: Vector3, s: float, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var pm := o.g("props")
	PropGen.mat(pm, BARK, 0.9)
	var th := rng.randf_range(2.2, 3.0) * s
	var top := pos + Vector3(rng.randf_range(-0.3, 0.3), th, rng.randf_range(-0.3, 0.3)) * Vector3(s, 1, s)
	pm.tube(pos, top, 0.2 * s, 0.13 * s, 6)
	for k in 3:
		var a := rng.randf() * TAU
		var bt := top + Vector3(cos(a) * 1.3, 1.1, sin(a) * 1.3) * s
		pm.tube(top - Vector3(0, 0.4 * s, 0), bt, 0.09 * s, 0.04 * s, 4)
	var mb := o.g("foliage")
	var hue := rng.randf_range(-0.04, 0.05)
	mb.cur_col = Color(0.95 + hue, 1.0, 0.9 - hue)
	var R := rng.randf_range(2.3, 2.9) * s
	var cen := top + Vector3(0, R * 0.75, 0)
	# three big crossed cards + four smaller tufts around the crown
	for k in 3:
		var a := PI * k / 3.0 + rng.randf() * 0.3
		var right := Vector3(cos(a), 0, sin(a)) * R
		_leaf_card(mb, cen, right, Vector3(0, R * 0.92, 0), A_BROAD, cen, 0.7)
	for k in 4:
		var a := TAU * k / 4.0 + rng.randf() * 0.8
		var off := Vector3(cos(a) * R * 0.55, rng.randf_range(-0.2, 0.5) * R, sin(a) * R * 0.55)
		var ra := a + PI * 0.5
		var right := Vector3(cos(ra), rng.randf_range(-0.25, 0.25), sin(ra)).normalized() * R * 0.62
		var up := Vector3(-cos(a) * 0.3, 1.0, -sin(a) * 0.3).normalized() * R * 0.55
		_leaf_card(mb, cen + off, right, up, A_BROAD, cen, 1.0)
	# horizontal top card
	_leaf_card(mb, cen + Vector3(0, R * 0.45, 0), Vector3(R * 0.8, 0, 0), Vector3(0, 0.15, R * 0.8), A_BROAD, cen - Vector3(0, R, 0), 1.0)
	o.cyl_col(pos, 0.22 * s, th)


static func _palm(o: ChunkBuilder.Out, pos: Vector3, s: float, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var pm := o.g("props")
	PropGen.mat(pm, PALM_BARK, 0.85)
	var h := rng.randf_range(6.5, 9.5) * s
	var lean := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * h * rng.randf_range(0.03, 0.12)
	var prev := pos
	var segs := 4
	for k in segs:
		var t := float(k + 1) / segs
		var p := pos + Vector3(0, h * t, 0) + lean * t * t
		pm.tube(prev, p, lerpf(0.24, 0.16, float(k) / segs) * s, lerpf(0.24, 0.16, t) * s, 6)
		prev = p
	var crown := prev
	PropGen.mat(pm, Color(0.36, 0.34, 0.2), 0.9)
	pm.cylinder(crown - Vector3(0, 0.5 * s, 0), 0.3 * s, 0.7 * s, 6, 0.12 * s)
	var mb := o.g("foliage")
	mb.cur_col = Color(rng.randf_range(0.92, 1.05), 1.0, rng.randf_range(0.85, 0.95))
	var nf := 8
	for k in nf:
		var a := TAU * k / nf + rng.randf() * 0.4
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a))
		var L := rng.randf_range(3.6, 4.6) * s
		var rise := rng.randf_range(0.1, 0.45)
		var m := crown + dir * L * 0.5 + Vector3(0, L * rise * 0.5, 0)
		var tip := crown + dir * L + Vector3(0, -L * rng.randf_range(0.35, 0.6), 0)
		var w0 := 0.3 * s
		var w1 := 0.85 * s
		var w2 := 0.22 * s
		var u0 := A_FROND.position.x
		var um := A_FROND.position.x + A_FROND.size.x * 0.5
		var u1 := A_FROND.end.x
		var vt := A_FROND.position.y
		var vb := A_FROND.end.y
		var pts := [crown - side * w0, crown + side * w0, m - side * w1, m + side * w1, tip - side * w2, tip + side * w2]
		var uvs := [Vector2(u0, vt), Vector2(u0, vb), Vector2(um, vt), Vector2(um, vb), Vector2(u1, vt), Vector2(u1, vb)]
		var sway := [0.3, 0.3, 0.75, 0.75, 1.0, 1.0]
		var cc := mb.cur_col
		var base := mb.vcount()
		for q in 6:
			mb.cur_col = Color(cc.r, cc.g, cc.b, sway[q])
			var sd := -1.0 if q % 2 == 0 else 1.0
			mb.vert(pts[q], (Vector3.UP + side * sd * 0.35).normalized(), uvs[q])
		mb.cur_col = cc
		for q in 2:
			var i := base + q * 2
			mb.tri_idx(i, i + 1, i + 3, Vector3.UP)
			mb.tri_idx(i, i + 3, i + 2, Vector3.UP)
	o.cyl_col(pos, 0.25 * s, h)


static func _pine(o: ChunkBuilder.Out, pos: Vector3, s: float, seed: int, cypress: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var pm := o.g("props")
	var h := rng.randf_range(10.0, 15.0) * s
	var wbase := rng.randf_range(2.6, 3.4) * s
	if cypress:
		h = rng.randf_range(8.0, 11.0) * s
		wbase = 1.25 * s
	PropGen.mat(pm, BARK * 0.9, 0.9)
	pm.tube(pos - Vector3(0, 0.3, 0), pos + Vector3(0, h * 0.97, 0), 0.27 * s, 0.05 * s, 6)
	# dark solid core: hides the gaps between branch sprays and gives the crown mass
	# (cypresses show much more of it, so theirs is a lighter, warmer green)
	PropGen.mat(pm, Color(0.16, 0.24, 0.12) if cypress else Color(0.055, 0.1, 0.065), 0.95)
	var core_y := h * (0.3 if not cypress else 0.1)
	pm.cylinder(pos + Vector3(0, core_y, 0), wbase * (0.42 if not cypress else 0.7), h * 0.95 - core_y, 6, 0.0, false)
	var mb := o.g("foliage")
	mb.cur_col = Color(rng.randf_range(0.82, 1.0), rng.randf_range(0.95, 1.05), rng.randf_range(0.85, 1.0))
	var tiers := 6 if not cypress else 7
	var y0 := 0.28 if not cypress else 0.1
	var droop := 0.42 if not cypress else 1.1
	for t in tiers:
		var f := float(t) / (tiers - 1)
		var y := lerpf(y0, 0.95, f) * h
		var w := lerpf(wbase, wbase * 0.24, f)
		var nb := 4 if t < tiers - 2 else 3
		var a0 := rng.randf() * TAU
		for k in nb:
			var a := a0 + TAU * k / nb + rng.randf_range(-0.25, 0.25)
			var dir := Vector3(cos(a), -droop, sin(a)).normalized()
			var tang := Vector3(-sin(a), 0.0, cos(a))
			var roll := 0.6 if k % 2 == 0 else -0.6
			var up := (tang * cos(roll) + Vector3.UP * sin(roll)) * w * 0.34
			var right := dir * w * 0.52
			var base := pos + Vector3(0, y, 0)
			_leaf_card(mb, base + right * 0.92, right, up, A_PINE, pos + Vector3(0, y - w * 0.9, 0), 0.5 + f * 0.5)
	o.cyl_col(pos, 0.3 * s, h)


static func _bush(o: ChunkBuilder.Out, pos: Vector3, s: float, seed: int, rect: Rect2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var mb := o.g("foliage")
	mb.cur_col = Color(rng.randf_range(0.9, 1.05), 1.0, rng.randf_range(0.85, 1.0))
	var h := rng.randf_range(0.9, 1.5) * s
	var w := h * (1.1 if rect == A_BUSH else 0.7)
	var cen := pos + Vector3(0, h * 0.5, 0)
	for k in 3:
		var a := PI * k / 3.0 + rng.randf() * 0.5
		_leaf_card(mb, cen, Vector3(cos(a), 0, sin(a)) * w, Vector3(0, h * 0.5, 0), rect, pos, 0.5)


static func _impostor(o: ChunkBuilder.Out, pos: Vector3, type: int, s: float, seed: int) -> void:
	var mb := o.g("foliage")
	mb.cur_col = Color(1, 1, 1, 0.0)
	match type:
		T.BROAD:
			var h := 7.2 * s
			for k in 2:
				var a := PI * 0.5 * k + float(seed % 7)
				mb.card(pos, Vector3(cos(a), 0, sin(a)) * h * 0.5, h, A_BROAD_IMP, Vector3(sin(a), 0, -cos(a)))
		T.PALM:
			var h := 10.5 * s
			for k in 2:
				var a := PI * 0.5 * k + float(seed % 5)
				mb.card(pos, Vector3(cos(a), 0, sin(a)) * h * 0.5, h, A_PALM_IMP, Vector3(sin(a), 0, -cos(a)))
		T.PINE, T.CYPRESS:
			var pm := o.g("props")
			var h := 12.5 * s
			var w := 2.9 * s * (0.5 if type == T.CYPRESS else 1.0)
			PropGen.mat(pm, BARK, 0.9)
			pm.cylinder(pos, 0.25 * s, h * 0.3, 4, 0.2 * s, false)
			PropGen.mat(pm, Color(0.07, 0.15, 0.09), 0.95)
			pm.cylinder(pos + Vector3(0, h * 0.25, 0), w, h * 0.5, 6, w * 0.35, false)
			pm.cylinder(pos + Vector3(0, h * 0.6, 0), w * 0.62, h * 0.4, 6, 0.0, false)


static func rock(o: ChunkBuilder.Out, pos: Vector3, s: float, seed: int) -> void:
	if o.lod != 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var mb := o.g("ground")
	mb.cur_uv2 = Vector2(GL.ROCK, 0)
	mb.cur_col = Color(0.86, 0.84, 0.8)
	var size := Vector3(rng.randf_range(1.0, 2.2), rng.randf_range(0.6, 1.3), rng.randf_range(1.0, 2.0)) * s
	var bs := Basis(Vector3.UP, rng.randf() * TAU)
	var seg := 7
	var rings := 4
	var c := pos + Vector3(0, size.y * 0.25, 0)
	var pts: Array[Vector3] = []
	for j in rings + 1:
		var phi := PI * float(j) / rings
		for i in seg:
			var th := TAU * float(i) / seg
			var rr := 1.0 if j == 0 or j == rings else rng.randf_range(0.75, 1.15)
			var d := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th)) * rr
			if d.y < -0.2:
				d.y = -0.2 - (d.y + 0.2) * 0.3
			pts.append(c + bs * (d * size))
	for j in rings:
		for i in seg:
			var i1 := (i + 1) % seg
			var p00 := pts[j * seg + i]
			var p01 := pts[j * seg + i1]
			var p10 := pts[(j + 1) * seg + i]
			var p11 := pts[(j + 1) * seg + i1]
			var nr := (p10 - p00).cross(p01 - p00).normalized()
			if nr.dot((p00 + p11) * 0.5 - c) < 0.0:
				nr = -nr
			if j > 0:
				mb.tri(p00, p01, p11, nr, Vector2(p00.x + p00.y, p00.z) / 2.5, Vector2(p01.x + p01.y, p01.z) / 2.5, Vector2(p11.x + p11.y, p11.z) / 2.5)
			mb.tri(p00, p11, p10, nr, Vector2(p00.x + p00.y, p00.z) / 2.5, Vector2(p11.x + p11.y, p11.z) / 2.5, Vector2(p10.x + p10.y, p10.z) / 2.5)
	o.box_col(c + Vector3(0, size.y * 0.4, 0), Vector3(size.x * 1.8, size.y * 1.2, size.z * 1.8), bs)


## Countryside vegetation for one chunk.
static func scatter(o: ChunkBuilder.Out, cb: ChunkBuilder, mask: PackedByteArray) -> void:
	var city := cb.city
	var org := o.crect.position
	# chunk fully inside the city grid -> nothing to scatter
	var urban := Rect2(cb.ux0, cb.uz0, cb.ux1 - cb.ux0, cb.uz1 - cb.uz0)
	if urban.encloses(o.crect):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = o.c.x * 92821 + o.c.y * 68917 + 17
	var cell := 7.0
	var n := int(CityData.CHUNK / cell)
	for jz in n:
		for ix in n:
			var p := org + Vector2((ix + rng.randf()) * cell, (jz + rng.randf()) * cell)
			var r1 := rng.randf()
			var r2 := rng.randf()
			var r3 := rng.randf()
			if r1 > 0.7:
				continue
			var ci := clampi(int((p.x - org.x) / CityData.CELL), 0, 15)
			var cj := clampi(int((p.y - org.y) / CityData.CELL), 0, 15)
			if mask[cj * 16 + ci] != 0:
				continue
			var h := city.height_at(p.x, p.y)
			if h < 0.9:
				continue
			var dens := 0.0
			var dist := city.district_at(p.x, p.y)
			var t := T.BROAD
			match dist:
				D.NORTHWOOD:
					dens = 0.6 * (1.0 - smoothstep(115.0, 160.0, h))
					t = T.PINE if r2 < 0.78 else (T.BROAD if r2 < 0.9 else T.BUSH)
				D.PALM_MESA:
					dens = 0.2
					t = T.PALM if r2 < 0.35 else (T.BROAD if r2 < 0.55 else (T.CYPRESS if r2 < 0.7 else T.BUSH))
				D.BEACH:
					dens = 0.05 if p.y < 760.0 else 0.0
					t = T.PALM
				D.AIRPORT:
					dens = 0.04
					t = T.BUSH
				D.KEYS:
					# cypress swamp and mangrove thickets, palms by the shore
					dens = 0.55 if h < 2.4 else 0.3
					t = T.CYPRESS if r2 < 0.5 else (T.BUSH if r2 < 0.8 else (T.PALM if r2 < 0.9 else T.BROAD))
				D.VALLE:
					# golden fields with oak clumps; pines up in the Sierra
					dens = 0.09 if p.x < 1500.0 else 0.35
					t = T.BROAD if r2 < 0.45 else (T.BUSH if r2 < 0.7 else (T.CYPRESS if r2 < 0.8 else T.PINE))
					if p.x > 1500.0:
						t = T.PINE if r2 < 0.8 else T.BROAD
				D.OCEAN:
					dens = 0.0
				_:
					dens = 0.22
					t = T.BROAD if r2 < 0.6 else (T.PINE if r2 < 0.75 else T.BUSH)
			if h < 2.2 and t != T.PALM and dist != D.KEYS:
				dens *= 0.3
			if r1 > dens * o.density:
				continue
			var gi := int((p.x + CityData.WORLD_HALF) / CityData.CELL)
			var gj := int((p.y + CityData.WORLD_HALF) / CityData.CELL)
			var hx := city.hm[gj * CityData.HM_N + mini(gi + 1, CityData.HM_N - 1)] - city.hm[gj * CityData.HM_N + gi]
			var hz := city.hm[mini(gj + 1, CityData.HM_N - 1) * CityData.HM_N + gi] - city.hm[gj * CityData.HM_N + gi]
			var slope := sqrt(hx * hx + hz * hz) / CityData.CELL
			if slope > 0.9:
				if slope < 1.6 and r3 < 0.25:
					rock(o, Vector3(p.x, h, p.y), 0.8 + r3 * 2.0, int(r1 * 100000.0))
				continue
			if not cb.clear_of_roads(o.c, p, 1.0):
				continue
			if not cb.clear_of_buildings(p, 3.0):
				continue
			var s := 0.75 + r3 * 0.55
			if t == T.BUSH and o.lod == 1:
				continue
			tree(o, Vector3(p.x, h - 0.1, p.y), t, s, int(r2 * 1000003.0) + ix * 31 + jz)
