class_name BuildingGen
extends RefCounted
## Building geometry: tiered footprints (box / chamfered / L), facade modules aligned to
## whole bays and floors, shop bands, baked base AO, flat/gable/hip roofs, parapets,
## rooftop equipment, entrances, signs, awnings and kind-specific extras.

const K := CityStyle.K
const F := CityStyle.F
const GL := CityStyle.GL
const BIG_SIGN := [K.HOSPITAL, K.POLICE, K.HOTEL, K.BANK, K.MALL, K.CLUB, K.TERMINAL, K.TOWER,
	K.SUPERMARKET, K.FIRE, K.DEALER, K.MODSHOP, K.GARAGE, K.PARKING]
const SHOPS := [K.SHOP, K.RESTAURANT, K.CAFE, K.CLOTHING, K.ELECTRONICS, K.SUPERMARKET, K.BANK, K.GAS]


class Frame:
	extends RefCounted
	var cx := 0.0
	var cz := 0.0
	var cs := 1.0
	var sn := 0.0

	func _init(x: float, z: float, yaw: float) -> void:
		cx = x
		cz = z
		cs = cos(yaw)
		sn = sin(yaw)

	func w2(p: Vector2) -> Vector2:
		return Vector2(cx + p.x * cs + p.y * sn, cz - p.x * sn + p.y * cs)

	func w3(x: float, y: float, z: float) -> Vector3:
		return Vector3(cx + x * cs + z * sn, y, cz - x * sn + z * cs)

	func dir(d: Vector2) -> Vector3:
		return Vector3(d.x * cs + d.y * sn, 0.0, -d.x * sn + d.y * cs)

	func basis() -> Basis:
		return Basis(Vector3.UP, atan2(sn, cs))


static func footprint(bd: CityData.Building, sc: float) -> PackedVector2Array:
	var hx := bd.sx * 0.5 * sc
	var hz := bd.sz * 0.5 * sc
	match bd.shape:
		1:
			var c := minf(hx, hz) * 0.32
			return PackedVector2Array([Vector2(-hx + c, -hz), Vector2(hx - c, -hz), Vector2(hx, -hz + c), Vector2(hx, hz - c),
				Vector2(hx - c, hz), Vector2(-hx + c, hz), Vector2(-hx, hz - c), Vector2(-hx, -hz + c)])
		2:
			var cxl := -hx + bd.sx * sc * 0.5
			var czl := -hz + bd.sz * sc * 0.45
			return PackedVector2Array([Vector2(-hx, czl), Vector2(cxl, czl), Vector2(cxl, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)])
	return PackedVector2Array([Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)])


static func build(o: ChunkBuilder.Out, cb: ChunkBuilder, bd: CityData.Building) -> void:
	if bd.kind == K.LIGHTHOUSE:
		_lighthouse(o, bd)
		return
	var fr := Frame.new(bd.cx, bd.cz, bd.yaw)
	var rng := RandomNumberGenerator.new()
	rng.seed = bd.seed
	var seedf := float(bd.seed % 997) / 997.0
	var tiers := clampi(bd.tiers, 1, 3)
	var fracs: Array = [[1.0], [0.62, 1.0], [0.5, 0.8, 1.0]][tiers - 1]
	var h := bd.h
	if bd.kind == K.CONTROL_TOWER:
		h = bd.h - 8.0
	var y0 := bd.base_y
	var yb := y0
	var gh := 0.0
	for t in tiers:
		var sc := 1.0 - 0.17 * t
		var yt := y0 + h * float(fracs[t])
		var pl := footprint(bd, sc)
		if bd.neon >= 0:
			_neon(o, fr, bd, pl, yb, yt, t == 0)
		if t == tiers - 1:
			_billboards(o, fr, bd, sc, y0 + h * float(fracs[0]), yt)
		var band := -1
		if t == 0 and bd.ground_style >= 0:
			band = bd.ground_style
		gh = _walls(o, fr, bd, pl, yb, yt, t == 0, band, seedf + t * 0.137)
		var last := t == tiers - 1
		var pitched := last and bd.shape == 0 and (bd.roof == 1 or bd.roof == 2) and bd.kind != K.CONTROL_TOWER
		if pitched:
			_pitched_roof(o, fr, bd, pl, yt, bd.roof == 2, rng)
		else:
			_flat_roof(o, fr, bd, pl, yt)
			if last and o.lod == 0:
				_parapet(o, fr, bd, pl, yt)
				if bd.roof == 3 or bd.h > 12.0:
					_roof_details(o, fr, bd, pl, yt, rng)
		# collision
		if bd.shape == 2:
			var hx := bd.sx * 0.5 * sc
			var hz := bd.sz * 0.5 * sc
			var czl := -hz + bd.sz * sc * 0.45
			var cxl := -hx + bd.sx * sc * 0.5
			o.box_col(fr.w3(0.0, (yb + yt) * 0.5, (czl + hz) * 0.5), Vector3(hx * 2.0, yt - yb, hz - czl), fr.basis())
			o.box_col(fr.w3((cxl + hx) * 0.5, (yb + yt) * 0.5, (czl - hz) * 0.5), Vector3(hx - cxl, yt - yb, czl + hz), fr.basis())
		else:
			o.box_col(fr.w3(0.0, (yb + yt) * 0.5, 0.0), Vector3(bd.sx * sc, yt - yb, bd.sz * sc), fr.basis())
		yb = yt
	if bd.kind == K.CONTROL_TOWER:
		_control_cab(o, fr, bd, y0 + h)
	if o.lod == 0:
		_entrance(o, cb, fr, bd, gh, rng)
		match bd.kind:
			K.GAS:
				_gas_station(o, bd)
			K.VILLA:
				_villa_extras(o, fr, bd, rng)
			K.HOUSE:
				_house_extras(o, fr, bd, rng)


# --------------------------------------------------------------------- walls
static func _facade(mb: MeshBuilder, wa: Vector2, wb: Vector2, y0: float, y1: float, nrm: Vector3, layer: int, seedv: float, v0: float, v1: float, nb: float, ao_lo: float, tint: Color) -> void:
	mb.cur_uv2 = Vector2(layer, seedv)
	mb.quad_grad(Vector3(wa.x, y0, wa.y), Vector3(wb.x, y0, wb.y), Vector3(wb.x, y1, wb.y), Vector3(wa.x, y1, wa.y), nrm,
		Vector2(0, v0), Vector2(nb, v0), Vector2(nb, v1), Vector2(0, v1),
		Color(tint.r, tint.g, tint.b, ao_lo), Color(tint.r, tint.g, tint.b, 1.0))


## Returns the height of the ground-floor band (0 if none).
static func _walls(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, pl: PackedVector2Array, yb: float, yt: float, ground: bool, band: int, seedf: float) -> float:
	var mb := o.g("building")
	var n := pl.size()
	var style := bd.style
	var tint := bd.tint
	var gh := 0.0
	var span := yt - yb
	var full_band := false
	if band >= 0:
		if span <= 6.5:
			full_band = true
		else:
			gh = CityStyle.facade_floor(band)
	for i in n:
		var a := pl[i]
		var b := pl[(i + 1) % n]
		var d := b - a
		var length := d.length()
		if length < 0.25:
			continue
		var wa := fr.w2(a)
		var wb := fr.w2(b)
		var nrm := fr.dir(Vector2(d.y, -d.x) / length)
		if full_band:
			var nbb := maxf(1.0, round(length / CityStyle.facade_bay(band)))
			_facade(mb, wa, wb, yb, yt, nrm, band, seedf + 2.0, 0.0, -1.0, nbb, 0.62 if ground else 1.0, tint)
			continue
		var y_up := yb
		if gh > 0.0:
			var nbg := maxf(1.0, round(length / CityStyle.facade_bay(band)))
			_facade(mb, wa, wb, yb, yb + gh, nrm, band, seedf + 2.0, 0.0, -1.0, nbg, 0.62, tint)
			y_up = yb + gh
		var fh := CityStyle.facade_floor(style)
		var nb := maxf(1.0, round(length / CityStyle.facade_bay(style)))
		var nf := maxf(1.0, round((yt - y_up) / fh))
		var fh_eff := (yt - y_up) / nf
		if ground and gh == 0.0 and o.lod == 0 and nf > 1.5:
			# separate first floor so the base gets a soft ambient-occlusion gradient
			_facade(mb, wa, wb, y_up, y_up + fh_eff, nrm, style, seedf, 0.0, -1.0, nb, 0.6, tint)
			_facade(mb, wa, wb, y_up + fh_eff, yt, nrm, style, seedf, -1.0, -nf, nb, 1.0, tint)
		else:
			_facade(mb, wa, wb, y_up, yt, nrm, style, seedf, 0.0, -nf, nb, 0.62 if (ground and gh == 0.0) else 1.0, tint)
	return gh


## LED trim: a strip of diodes round the top of each tier (also in the far LOD skyline), plus
## halos and coloured light on the pavement close up.
static func _neon(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, pl: PackedVector2Array, yb: float, yt: float, first: bool) -> void:
	# LED strips: rows of separate diodes (props.gdshader mode 4: UV.y = metres along the strip,
	# UV2.x = 0..1 across). Only the roofline of each tier; hotels and clubs also get a band over
	# the ground floor and lit corners.
	var pm := o.g("props")
	var col: Color = CityStyle.NEON[bd.neon]
	PropGen.mat(pm, col, 0.35, 0.0, 4.0)
	var gb: MeshBuilder = o.g("neonglow") if o.lod == 0 else null
	if gb != null:
		gb.cur_col = col
	var n := pl.size()
	var fancy := bd.kind == CityStyle.K.HOTEL or bd.kind == CityStyle.K.CLUB
	var bands: Array[float] = [yt - 0.45]
	if first and fancy and o.lod == 0 and yt - yb > 10.0:
		bands.append(yb + 4.6)
	var keep_lock := pm.uv_lock
	pm.uv_lock = false
	var along := 0.0
	for i in n:
		var a := pl[i]
		var b := pl[(i + 1) % n]
		var d := b - a
		var length := d.length()
		if length < 1.0:
			continue
		var wa := fr.w2(a)
		var wb := fr.w2(b)
		var nrm := fr.dir(Vector2(d.y, -d.x) / length)
		var off := Vector3(nrm.x, 0.0, nrm.z) * 0.12
		for y in bands:
			var th := 0.32
			_led(pm, Vector3(wa.x, y - th, wa.y) + off, Vector3(wb.x, y - th, wb.y) + off, Vector3(wb.x, y, wb.y) + off, Vector3(wa.x, y, wa.y) + off,
				nrm, along, along + length, bd.seed)
			if gb != null:
				var hh := 1.1
				var o2 := off * 2.0
				gb.quad(Vector3(wa.x, y - th - hh, wa.y) + o2, Vector3(wb.x, y - th - hh, wb.y) + o2, Vector3(wb.x, y + hh, wb.y) + o2, Vector3(wa.x, y + hh, wa.y) + o2,
					nrm, Vector2(0, 0), Vector2(0, 0), Vector2(0, 1), Vector2(0, 1))
		along += length
		if first and o.lod == 0 and length > 5.0:
			# the strip lights the pavement in front of the wall (and streaks on wet ground)
			var mid := (wa + wb) * 0.5
			var g0 := Vector3(mid.x, bd.base_y + 0.12, mid.y)
			PropGen.light_pool(o, g0 + nrm * 3.5, clampf(length * 0.4, 3.5, 8.0), col * 0.8)
		if first and fancy and o.lod == 0 and bd.h > 22.0 and n <= 8:
			# vertical LED column down the corner at a, facing out along the corner's diagonal
			var pa := pl[(i + n - 1) % n]
			var dp := (a - pa).normalized()
			var dn := d / length
			var diag := fr.dir((Vector2(dp.y, -dp.x) + Vector2(dn.y, -dn.x)).normalized())
			var side := Vector3(-diag.z, 0.0, diag.x) * 0.1
			var c := Vector3(wa.x, 0.0, wa.y) + diag * 0.2
			var y0 := yb + minf(5.0, (yt - yb) * 0.2)
			_led(pm, c - side + Vector3(0, y0, 0), c - side + Vector3(0, yt - 0.6, 0), c + side + Vector3(0, yt - 0.6, 0), c + side + Vector3(0, y0, 0),
				diag, y0, yt - 0.6, bd.seed)
			if gb != null:
				var s2 := side * 9.0
				var c2 := c + diag * 0.15
				gb.quad(c2 - s2 + Vector3(0, y0, 0), c2 + s2 + Vector3(0, y0, 0), c2 + s2 + Vector3(0, yt - 0.6, 0), c2 - s2 + Vector3(0, yt - 0.6, 0),
					diag, Vector2(0, 0), Vector2(0, 1), Vector2(0, 1), Vector2(0, 0))
	pm.uv_lock = keep_lock


## One LED strip quad: p0->p1 runs along it (UV.y from s0 to s1 metres); UV2.x goes across it,
## 0 on the p0-p1 edge and 1 on the p3-p2 edge; UV2.y picks the building's animation.
static func _led(pm: MeshBuilder, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, nr: Vector3, s0: float, s1: float, seed: int) -> void:
	var keep := pm.cur_uv2
	var sf := float(absi(seed) % 251) / 251.0      # UV2.y: the building's effect / phase
	pm.cur_uv2 = Vector2(0.0, sf)
	var a := pm.vert(p0, nr, Vector2(4, s0))
	var b := pm.vert(p1, nr, Vector2(4, s1))
	pm.cur_uv2 = Vector2(1.0, sf)
	var c := pm.vert(p2, nr, Vector2(4, s1))
	var d := pm.vert(p3, nr, Vector2(4, s0))
	pm.tri_idx(a, b, c, nr)
	pm.tri_idx(a, c, d, nr)
	pm.cur_uv2 = keep


## Big LED billboards (ads.gdshader): a screen on the front wall of tall buildings and/or one
## on a steel frame on the roof, lit by spot lamps. Neon buildings always get one, others now and then.
static func _billboards(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, sc: float, y_tier0: float, y_top: float) -> void:
	if bd.kind == K.HOUSE or bd.kind == K.VILLA or bd.h < 9.0:
		return
	# only a few landmarks carry one: some LED buildings and a rare tall tower
	if bd.neon >= 0:
		if absi(bd.seed) % 4 != 0:
			return
	elif bd.h < 30.0 or absi(bd.seed) % 19 != 0:
		return
	var d3 := bd.door_dir
	d3.y = 0.0
	if d3.length() < 0.1:
		return
	d3 = d3.normalized()
	var right := Vector3(d3.z, 0, -d3.x)
	var bsd := Basis(right, Vector3.UP, d3)
	var ax := fr.dir(Vector2(1, 0))
	var az := fr.dir(Vector2(0, 1))
	var c := Vector3(bd.cx, 0, bd.cz)
	var pm := o.g("props")
	var ab := o.g("ads")
	var y0 := bd.base_y
	var wall := bd.h >= 18.0 and (bd.seed / 7) % 2 == 0
	var roof := not wall
	if wall:
		var fw := absf(right.dot(ax)) * bd.sx + absf(right.dot(az)) * bd.sz
		var bw := clampf(fw * 0.6, 7.0, 18.0)
		var bh := bw * 0.5
		var depth := (Vector3(bd.door.x, 0, bd.door.z) - c).dot(d3)
		var ytop := y_tier0 - 2.5
		if ytop - bh > y0 + 8.0:
			var p := c + d3 * (depth + 0.45)
			_board(o, pm, ab, p + Vector3(0, ytop - bh, 0), right, d3, bsd, bw, bh, bd.seed)
			PropGen.light_pool(o, Vector3(p.x, y0 + 0.12, p.z) + d3 * 5.0, bw * 0.55, Color(0.85, 0.9, 1.0))
	if roof:
		var tw := (absf(right.dot(ax)) * bd.sx + absf(right.dot(az)) * bd.sz) * sc
		var bw := clampf(tw * 0.8, 5.0, 14.0)
		var bh := bw * 0.5
		var yb := y_top + 2.2
		var p := c
		_board(o, pm, ab, p + Vector3(0, yb, 0), right, d3, bsd, bw, bh, bd.seed + 3)
		# a second screen on the back, facing the other way
		ab.cur_uv2 = Vector2(float((absi(bd.seed) + 4) % 8), 0.5)
		ab.card(p + Vector3(0, yb, 0) - d3 * 0.25, -right * (bw * 0.5), bh, Rect2(0, 0, 1, 1), -d3)
		if o.lod != 0:
			return
		# legs and braces down to the roof
		PropGen.mat(pm, Color(0.2, 0.21, 0.23), 0.5, 0.7)
		for sx: float in [-0.38, 0.0, 0.38]:
			var lp := p + right * (bw * sx) - d3 * 0.3
			pm.box(lp + Vector3(0, y_top + 1.1, 0), Vector3(0.25, 2.3 + bh * 0.6, 0.25), bsd)
			pm.box(lp - d3 * 1.2 + Vector3(0, y_top + 0.9, 0), Vector3(0.18, 1.8, 0.18), bsd)
		pm.box(p - d3 * 0.3 + Vector3(0, yb - 0.1, 0), Vector3(bw, 0.12, 1.4), bsd)


static func _board(o: ChunkBuilder.Out, pm: MeshBuilder, ab: MeshBuilder, base: Vector3, right: Vector3, d3: Vector3, bsd: Basis, bw: float, bh: float, seed: int) -> void:
	# frame and back
	PropGen.mat(pm, Color(0.07, 0.07, 0.08), 0.5, 0.6)
	pm.box(base + Vector3(0, bh * 0.5, 0) - d3 * 0.12, Vector3(bw + 0.4, bh + 0.4, 0.22), bsd)
	# screen
	ab.cur_col = Color.WHITE
	ab.cur_uv2 = Vector2(float(absi(seed) % 8), float(absi(seed / 8) % 97) / 97.0)
	ab.card(base + d3 * 0.01, right * (bw * 0.5), bh, Rect2(0, 0, 1, 1), d3)
	if o.lod != 0:
		return
	# spot lamps on arms over the top edge
	PropGen.mat(pm, Color(1.0, 0.92, 0.8), 0.5, 0.0, 1.0)
	for k in 3:
		var x := (float(k) - 1.0) * bw * 0.33
		pm.box(base + right * x + Vector3(0, bh + 0.35, 0) + d3 * 0.7, Vector3(0.35, 0.18, 0.3), bsd)
	PropGen.mat(pm, Color(0.15, 0.15, 0.16), 0.5, 0.6)
	for k in 3:
		var x := (float(k) - 1.0) * bw * 0.33
		pm.box(base + right * x + Vector3(0, bh + 0.25, 0) + d3 * 0.35, Vector3(0.06, 0.06, 0.8), bsd)


# --------------------------------------------------------------------- roofs
static func _flat_roof(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, pl: PackedVector2Array, yt: float) -> void:
	var mb := o.g("ground")
	mb.cur_uv2 = Vector2(GL.GRAVEL_ROOF, 0)
	mb.cur_col = Color(0.78, 0.77, 0.75) if bd.kind != K.HOUSE else Color(0.6, 0.58, 0.55)
	if bd.shape == 2:
		var hx := absf(pl[3].x)
		var hz := absf(pl[4].y)
		var czl := pl[0].y
		var cxl := pl[1].x
		_roof_rect(mb, fr, Vector2(-hx, czl), Vector2(hx, hz), yt)
		_roof_rect(mb, fr, Vector2(cxl, -hz), Vector2(hx, czl), yt)
		return
	var pts := PackedVector3Array()
	for p in pl:
		var w := fr.w2(p)
		pts.append(Vector3(w.x, yt, w.y))
	mb.poly(pts, Vector3.UP, 4.0)


static func _roof_rect(mb: MeshBuilder, fr: Frame, lo: Vector2, hi: Vector2, y: float) -> void:
	var pts := PackedVector3Array()
	for p in [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]:
		var w := fr.w2(p)
		pts.append(Vector3(w.x, y, w.y))
	mb.poly(pts, Vector3.UP, 4.0)


static func _parapet(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, pl: PackedVector2Array, yt: float) -> void:
	var pm := o.g("props")
	var ph := 1.1 if bd.h > 20.0 else 0.6
	var glassy := bd.style == F.GLASS_TEAL or bd.style == F.GLASS_DARK
	PropGen.mat(pm, Color(0.28, 0.3, 0.32) if glassy else bd.tint * Color(0.78, 0.76, 0.72), 0.6, 0.5 if glassy else 0.0)
	var n := pl.size()
	for i in n:
		var a := pl[i]
		var b := pl[(i + 1) % n]
		var d := b - a
		var length := d.length()
		if length < 0.25:
			continue
		var outw := Vector2(d.y, -d.x) / length
		var mid := (a + b) * 0.5 - outw * 0.15
		var c3 := fr.w3(mid.x, yt + ph * 0.5, mid.y)
		var bs := Basis(fr.dir(d / length), Vector3.UP, fr.dir(outw))
		pm.box(c3, Vector3(length + 0.3, ph, 0.3), bs)


static func _roof_details(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, pl: PackedVector2Array, yt: float, rng: RandomNumberGenerator) -> void:
	var pm := o.g("props")
	var hx := bd.sx * 0.5
	var hz := bd.sz * 0.5
	var tier_sc := 1.0 - 0.17 * (clampi(bd.tiers, 1, 3) - 1)
	hx *= tier_sc
	hz *= tier_sc
	var ix := maxf(hx - 3.0, 0.5)
	var iz := maxf(hz - 3.0, 0.5)
	if bd.shape == 2:
		iz = maxf(hz * 0.4, 0.5)
	var zoff := hz * 0.45 if bd.shape == 2 else 0.0
	# HVAC units
	var n := 1 + rng.randi() % 3
	for k in n:
		var size := Vector3(rng.randf_range(1.8, 3.6), rng.randf_range(1.0, 2.2), rng.randf_range(1.8, 3.2))
		if size.x > ix * 2.0 or size.z > iz * 2.0:
			continue
		var lx := rng.randf_range(-ix + size.x * 0.5, ix - size.x * 0.5)
		var lz := rng.randf_range(-iz + size.z * 0.5, iz - size.z * 0.5) + zoff
		PropGen.mat(pm, Color(0.66, 0.67, 0.68), 0.5, 0.5)
		pm.box(fr.w3(lx, yt + size.y * 0.5, lz), size, fr.basis())
		PropGen.mat(pm, Color(0.2, 0.21, 0.22), 0.5, 0.5)
		pm.cylinder(fr.w3(lx, yt + size.y, lz), minf(size.x, size.z) * 0.3, 0.12, 8)
	# mechanical penthouse on tall buildings
	if bd.h > 45.0 and ix > 4.0 and iz > 4.0:
		var px := minf(ix * 0.55, 9.0)
		var pz := minf(iz * 0.55, 9.0)
		var phh := rng.randf_range(3.5, 6.0)
		var mb := o.g("building")
		_walls_box(mb, fr, Vector2(-px, -pz + zoff), Vector2(px, pz + zoff), yt, yt + phh, F.INDUSTRIAL, bd.tint * Color(0.9, 0.9, 0.9))
		var gb := o.g("ground")
		gb.cur_uv2 = Vector2(GL.GRAVEL_ROOF, 0)
		gb.cur_col = Color(0.7, 0.7, 0.7)
		_roof_rect(gb, fr, Vector2(-px, -pz + zoff), Vector2(px, pz + zoff), yt + phh)
		if bd.h > 120.0:
			PropGen.mat(pm, Color(0.75, 0.76, 0.78), 0.3, 0.8)
			var sp := rng.randf_range(12.0, 28.0)
			var top := fr.w3(0, yt + phh, zoff)
			pm.tube(top, top + Vector3(0, sp, 0), 0.7, 0.08, 6)
			PropGen.mat(pm, Color(1.0, 0.1, 0.05), 0.5, 0.0, 2.0)
			pm.box(top + Vector3(0, sp + 0.2, 0), Vector3(0.45, 0.45, 0.45))
	elif (bd.kind == K.APARTMENT or bd.kind == K.HOTEL) and rng.randf() < 0.55 and ix > 2.5 and iz > 2.5:
		var lx := rng.randf_range(-ix + 2.0, ix - 2.0)
		var lz := rng.randf_range(-iz + 2.0, iz - 2.0) + zoff
		var base := fr.w3(lx, yt, lz)
		PropGen.mat(pm, Color(0.3, 0.3, 0.32), 0.6, 0.6)
		for q in 4:
			pm.box(base + Vector3(-0.9 + (q % 2) * 1.8, 0.8, -0.9 + (q / 2) * 1.8), Vector3(0.12, 1.6, 0.12))
		PropGen.mat(pm, Color(0.5, 0.42, 0.34), 0.8)
		pm.cylinder(base + Vector3(0, 1.6, 0), 1.25, 2.4, 10, 1.25)
		pm.cylinder(base + Vector3(0, 4.0, 0), 1.3, 0.4, 10, 0.2)
	if bd.kind == K.HOSPITAL and ix > 8.0 and iz > 8.0:
		var c := fr.w3(0, yt, zoff)
		PropGen.mat(pm, Color(0.35, 0.37, 0.38), 0.8)
		pm.box(c + Vector3(0, 0.1, 0), Vector3(15, 0.2, 15), fr.basis())
		PropGen.mat(pm, Color(0.92, 0.92, 0.9), 0.7)
		pm.box(c + Vector3(0, 0.22, 0), Vector3(1.0, 0.05, 6.0), fr.basis())
		pm.box(c + fr.dir(Vector2(2.4, 0)) + Vector3(0, 0.22, 0), Vector3(1.0, 0.05, 6.0), fr.basis())
		pm.box(c + fr.dir(Vector2(1.2, 0)) + Vector3(0, 0.22, 0), Vector3(2.4, 0.05, 1.0), fr.basis())


static func _walls_box(mb: MeshBuilder, fr: Frame, lo: Vector2, hi: Vector2, y0: float, y1: float, layer: int, tint: Color) -> void:
	var pts := [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]
	for i in 4:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % 4]
		var d := b - a
		var length := d.length()
		var nb := maxf(1.0, round(length / CityStyle.facade_bay(layer)))
		var nf := maxf(1.0, round((y1 - y0) / CityStyle.facade_floor(layer)))
		_facade(mb, fr.w2(a), fr.w2(b), y0, y1, fr.dir(Vector2(d.y, -d.x) / length), layer, 0.5, 0.0, -nf, nb, 1.0, tint)


static func _pitched_roof(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, pl: PackedVector2Array, yt: float, hip: bool, rng: RandomNumberGenerator) -> void:
	var hx := absf(pl[1].x)
	var hz := absf(pl[2].y)
	var along_x := hx >= hz
	# work in a frame where the ridge runs along local "a" (long) and slopes along "b" (short)
	var la := hx if along_x else hz
	var lb := hz if along_x else hx
	var ov := 0.45
	var rh := lb * 0.62
	var ridge := la - (lb if hip else 0.0)
	var gb := o.g("ground")
	gb.cur_uv2 = Vector2(GL.TILE_ROOF, 0)
	var slate := rng.randf() < 0.3
	gb.cur_col = Color(0.5, 0.52, 0.56) if slate else Color(rng.randf_range(0.9, 1.05), rng.randf_range(0.85, 0.95), 0.9)
	var ye := yt - ov * 0.62
	var yr := yt + rh
	for side in [-1.0, 1.0]:
		var sb: float = side
		# long slope (trapezoid for hip, rectangle for gable)
		var e0 := _lp(fr, along_x, -la - ov, (lb + ov) * sb, ye)
		var e1 := _lp(fr, along_x, la + ov, (lb + ov) * sb, ye)
		var r1 := _lp(fr, along_x, ridge + (0.0 if hip else ov), 0.0, yr)
		var r0 := _lp(fr, along_x, -ridge - (0.0 if hip else ov), 0.0, yr)
		var nrm := (r0 - e0).cross(e1 - e0).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		var sl := Vector2(e0.x, e0.z).distance_to(Vector2(r0.x, r0.z)) / 3.0
		var len_u := (la + ov) * 2.0 / 3.0
		gb.quad(e0, e1, r1, r0, nrm, Vector2(0, sl), Vector2(len_u, sl), Vector2(len_u * 0.5 + ridge / 3.0, 0), Vector2(len_u * 0.5 - ridge / 3.0, 0))
		if hip:
			# triangular end slope
			var t0 := _lp(fr, along_x, (la + ov) * sb, -(lb + ov), ye)
			var t1 := _lp(fr, along_x, (la + ov) * sb, lb + ov, ye)
			var tr := _lp(fr, along_x, ridge * sb, 0.0, yr)
			var n2 := (t1 - t0).cross(tr - t0).normalized()
			if n2.y < 0.0:
				n2 = -n2
			gb.tri(t0, t1, tr, n2, Vector2(0, 1), Vector2(2, 1), Vector2(1, 0))
	if not hip:
		# gable end walls (plaster) at both short ends
		var pm := o.g("props")
		PropGen.mat(pm, bd.tint * Color(0.9, 0.86, 0.78), 0.9)
		for side in [-1.0, 1.0]:
			var sb: float = side
			var a := _lp(fr, along_x, la * sb, -lb, yt)
			var b := _lp(fr, along_x, la * sb, lb, yt)
			var top := _lp(fr, along_x, la * sb, 0.0, yr - 0.05)
			var nrm := fr.dir(Vector2(sb, 0) if along_x else Vector2(0, sb))
			pm.tri(a, b, top, nrm, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	# soffit under the eaves (visible from street level)
	var pm2 := o.g("props")
	PropGen.mat(pm2, Color(0.85, 0.83, 0.8), 0.9)
	var c0 := _lp(fr, along_x, -la - ov, -lb - ov, ye)
	var c1 := _lp(fr, along_x, la + ov, -lb - ov, ye)
	var c2 := _lp(fr, along_x, la + ov, lb + ov, ye)
	var c3 := _lp(fr, along_x, -la - ov, lb + ov, ye)
	pm2.quad(c0, c1, c2, c3, Vector3.DOWN, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)


## Local point where a = long axis coordinate, b = short axis coordinate.
static func _lp(fr: Frame, along_x: bool, a: float, b: float, y: float) -> Vector3:
	if along_x:
		return fr.w3(a, y, b)
	return fr.w3(b, y, a)


# ------------------------------------------------------------------ entrance
static func _entrance(o: ChunkBuilder.Out, cb: ChunkBuilder, fr: Frame, bd: CityData.Building, gh: float, rng: RandomNumberGenerator) -> void:
	var pm := o.g("props")
	var d3 := bd.door_dir.normalized()
	var right := Vector3(d3.z, 0, -d3.x)
	var base := bd.door + d3 * 0.04
	var house := bd.kind == K.HOUSE or bd.kind == K.VILLA
	var bsd := Basis(right, Vector3.UP, d3)
	if house:
		PropGen.mat(pm, Color(0.36, 0.23, 0.15), 0.6)
		pm.box(base + Vector3(0, 1.1, 0), Vector3(1.1, 2.2, 0.06), bsd)
		PropGen.mat(pm, Color(0.7, 0.68, 0.64), 0.85)
		pm.box(base + d3 * 0.6 + Vector3(0, 0.08, 0), Vector3(2.2, 0.16, 1.2), bsd)
		PropGen.mat(pm, Color(1.0, 0.85, 0.6), 0.5, 0.0, 1.0)
		pm.box(base + right * 0.9 + Vector3(0, 2.1, 0), Vector3(0.18, 0.26, 0.1), bsd)
		PropGen.light_pool(o, base + d3 * 1.4 + Vector3(0, 0.12, 0), 2.6)
	else:
		var dw := 2.6 if bd.h > 10.0 else 1.9
		var dh := 2.8
		PropGen.mat(pm, Color(0.07, 0.09, 0.11), 0.08, 0.4)
		pm.box(base + Vector3(0, dh * 0.5, 0), Vector3(dw, dh, 0.06), bsd)
		PropGen.mat(pm, Color(0.55, 0.56, 0.58), 0.35, 0.8)
		pm.box(base + Vector3(0, dh + 0.06, 0), Vector3(dw + 0.24, 0.12, 0.1), bsd)
		pm.box(base + right * (dw * 0.5 + 0.06) + Vector3(0, dh * 0.5, 0), Vector3(0.12, dh, 0.1), bsd)
		pm.box(base - right * (dw * 0.5 + 0.06) + Vector3(0, dh * 0.5, 0), Vector3(0.12, dh, 0.1), bsd)
		pm.box(base + Vector3(0, dh * 0.5, 0.0) + d3 * 0.03, Vector3(0.05, dh, 0.08), bsd)
		if bd.kind in [K.TOWER, K.HOTEL, K.HOSPITAL, K.TERMINAL, K.MALL, K.BANK, K.POLICE, K.OFFICE]:
			# entrance canopy with lights underneath
			PropGen.mat(pm, Color(0.22, 0.23, 0.25), 0.4, 0.7)
			pm.box(base + d3 * 1.9 + Vector3(0, 4.1, 0), Vector3(7.5, 0.3, 3.8), bsd)
			PropGen.mat(pm, Color(1.0, 0.9, 0.75), 0.5, 0.0, 1.0)
			pm.box(base + d3 * 1.9 + Vector3(0, 3.94, 0), Vector3(6.5, 0.03, 3.0), bsd)
			PropGen.mat(pm, Color(0.6, 0.6, 0.62), 0.4, 0.8)
			for s in [-3.4, 3.4]:
				pm.cylinder(base + d3 * 3.5 + right * float(s), 0.1, 4.0, 6)
				o.cyl_col(base + d3 * 3.5 + right * float(s), 0.12, 4.0)
		PropGen.light_pool(o, base + d3 * 2.0 + Vector3(0, 0.12, 0), 3.8, Color(1.0, 0.85, 0.65))
	# shop sign above the door, awnings for cafes and restaurants
	if bd.sign >= 0:
		var sb := o.g("signs")
		var sr := Rect2((bd.sign % 4) * 0.25, (bd.sign / 4) * 0.125, 0.25, 0.125)
		var sy := (gh if gh > 0.0 else minf(bd.h, 4.6)) - 1.55
		var sw := 3.0
		var sc := base + d3 * 0.12 + Vector3(0, sy, 0)
		PropGen.mat(pm, Color(0.12, 0.12, 0.13), 0.5, 0.4)
		pm.box(sc + Vector3(0, 0.75, 0) - d3 * 0.06, Vector3(sw + 0.2, 1.7, 0.1), bsd)
		sb.cur_col = Color.WHITE
		sb.card(sc, right * (sw * 0.5), 1.5, sr, d3)
		if bd.kind in BIG_SIGN and bd.h > 14.0:
			var front := bd.sx if absf(d3.z) > 0.5 else bd.sz
			if bd.yaw != 0.0:
				front = bd.sx
			var bw := clampf(front * 0.42, 6.0, 15.0)
			var top := bd.base_y + bd.h * (0.62 if bd.tiers == 2 else (0.5 if bd.tiers >= 3 else 1.0))
			var c2 := Vector3(bd.door.x, top - bw * 0.25 - 1.0, bd.door.z) + d3 * 0.15
			sb.card(c2 - Vector3(0, bw * 0.25, 0), right * (bw * 0.5), bw * 0.5, sr, d3)
	if bd.kind == K.CAFE or bd.kind == K.RESTAURANT:
		var cols := [Color(0.55, 0.08, 0.08), Color(0.08, 0.3, 0.2), Color(0.1, 0.2, 0.42), Color(0.75, 0.55, 0.15)]
		PropGen.mat(pm, cols[rng.randi() % cols.size()], 0.85)
		var a0 := base + Vector3(0, 3.0, 0) + right * 3.2
		var a1 := base + Vector3(0, 3.0, 0) - right * 3.2
		var b1 := a1 + d3 * 1.9 - Vector3(0, 0.6, 0)
		var b0 := a0 + d3 * 1.9 - Vector3(0, 0.6, 0)
		var nrm := (b0 - a0).cross(a1 - a0).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		pm.quad(a0, a1, b1, b0, nrm, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
		pm.quad(a0, a1, b1, b0, -nrm, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
		pm.quad(b0, b1, b1 - Vector3(0, 0.3, 0), b0 - Vector3(0, 0.3, 0), d3, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)


# -------------------------------------------------------------------- extras
static func _control_cab(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, y: float) -> void:
	var mb := o.g("building")
	var r := bd.sx * 0.95
	_walls_box(mb, fr, Vector2(-r, -r), Vector2(r, r), y, y + 5.5, F.GLASS_DARK, Color(0.8, 0.85, 0.9))
	var pm := o.g("props")
	PropGen.mat(pm, Color(0.85, 0.86, 0.88), 0.5, 0.3)
	pm.box(fr.w3(0, y - 0.3, 0), Vector3(r * 2.2, 0.6, r * 2.2))
	pm.box(fr.w3(0, y + 5.8, 0), Vector3(r * 2.3, 0.6, r * 2.3))
	PropGen.mat(pm, Color(0.7, 0.7, 0.72), 0.4, 0.8)
	pm.tube(fr.w3(0, y + 6.1, 0), fr.w3(0, y + 14.0, 0), 0.25, 0.05, 5)
	PropGen.mat(pm, Color(1.0, 0.1, 0.05), 0.5, 0.0, 2.0)
	pm.box(fr.w3(0, y + 14.1, 0), Vector3(0.4, 0.4, 0.4))


static func _lighthouse(o: ChunkBuilder.Out, bd: CityData.Building) -> void:
	var pm := o.g("props")
	var p := Vector3(bd.cx, bd.base_y - 0.5, bd.cz)
	var h := bd.h
	var bands := 5
	for k in bands:
		var t0 := float(k) / bands
		var t1 := float(k + 1) / bands
		PropGen.mat(pm, Color(0.92, 0.92, 0.9) if k % 2 == 0 else Color(0.72, 0.1, 0.08), 0.7)
		pm.cylinder(p + Vector3(0, h * t0, 0), lerpf(3.8, 2.4, t0), h * (t1 - t0), 14, lerpf(3.8, 2.4, t1), false)
	PropGen.mat(pm, Color(0.2, 0.2, 0.22), 0.5, 0.6)
	pm.cylinder(p + Vector3(0, h, 0), 3.3, 0.35, 14)
	PropGen.mat(pm, Color(1.0, 0.92, 0.6), 0.1, 0.0, 1.0)
	pm.cylinder(p + Vector3(0, h + 0.35, 0), 1.9, 2.8, 12, 1.9, false)
	PropGen.mat(pm, Color(0.55, 0.08, 0.06), 0.6, 0.3)
	pm.cylinder(p + Vector3(0, h + 3.15, 0), 2.3, 1.8, 12, 0.15)
	# keeper's house
	PropGen.mat(pm, Color(0.9, 0.88, 0.84), 0.8)
	pm.box(p + Vector3(7.5, 2.0, 0), Vector3(6.0, 4.0, 5.0))
	PropGen.mat(pm, Color(0.55, 0.1, 0.08), 0.7)
	pm.box(p + Vector3(7.5, 4.15, 0), Vector3(6.6, 0.3, 5.6))
	o.cyl_col(p, 3.8, h + 5.0)
	o.box_col(p + Vector3(7.5, 2.0, 0), Vector3(6.0, 4.0, 5.0))


static func _gas_station(o: ChunkBuilder.Out, bd: CityData.Building) -> void:
	var pm := o.g("props")
	var d3 := bd.door_dir.normalized()
	var right := Vector3(d3.z, 0, -d3.x)
	var bs := Basis(right, Vector3.UP, d3)
	var c := Vector3(bd.cx, bd.base_y, bd.cz) + d3 * (bd.sz * 0.5 + 10.0)
	PropGen.mat(pm, Color(0.92, 0.92, 0.9), 0.5, 0.2)
	pm.box(c + Vector3(0, 5.6, 0), Vector3(18.0, 0.8, 12.0), bs)
	PropGen.mat(pm, Color(0.85, 0.12, 0.1), 0.5, 0.2)
	pm.box(c + Vector3(0, 5.6, 0), Vector3(18.1, 0.35, 12.1), bs)
	PropGen.mat(pm, Color(1.0, 0.95, 0.85), 0.4, 0.0, 1.0)
	pm.box(c + Vector3(0, 5.18, 0), Vector3(16.0, 0.04, 10.0), bs)
	PropGen.mat(pm, Color(0.8, 0.8, 0.82), 0.4, 0.7)
	for q in 4:
		var off := right * (6.0 if q % 2 == 0 else -6.0) + d3 * (3.5 if q < 2 else -3.5)
		pm.box(c + off + Vector3(0, 2.6, 0), Vector3(0.5, 5.2, 0.5), bs)
		o.box_col(c + off + Vector3(0, 2.6, 0), Vector3(0.5, 5.2, 0.5), bs)
	for q in 2:
		var pc := c + right * (3.0 if q == 0 else -3.0)
		PropGen.mat(pm, Color(0.75, 0.75, 0.77), 0.5, 0.3)
		pm.box(pc + Vector3(0, 0.15, 0), Vector3(1.2, 0.3, 5.0), bs)
		PropGen.mat(pm, Color(0.2, 0.22, 0.25), 0.4, 0.4)
		pm.box(pc + Vector3(0, 1.0, 0), Vector3(0.7, 1.6, 1.0), bs)
		PropGen.mat(pm, Color(0.3, 0.8, 0.95), 0.4, 0.0, 2.0)
		pm.box(pc + Vector3(0, 1.4, 0) + d3 * 0.51, Vector3(0.4, 0.25, 0.02), bs)
		o.box_col(pc + Vector3(0, 0.8, 0), Vector3(1.2, 1.6, 1.2), bs)
	PropGen.light_pool(o, c + Vector3(0, 0.12, 0), 11.0, Color(0.9, 0.92, 1.0))
	# price pylon with sign
	var pp := c + right * 10.5 + d3 * 5.0
	PropGen.mat(pm, Color(0.15, 0.16, 0.18), 0.5, 0.5)
	pm.box(pp + Vector3(0, 3.5, 0), Vector3(0.5, 7.0, 0.5), bs)
	var sb := o.g("signs")
	var sr := Rect2((CityStyle.S.FUEL % 4) * 0.25, (CityStyle.S.FUEL / 4) * 0.125, 0.25, 0.125)
	sb.cur_col = Color.WHITE
	sb.card(pp + Vector3(0, 5.2, 0) + d3 * 0.28, right * 1.8, 1.8, sr, d3)
	sb.card(pp + Vector3(0, 5.2, 0) - d3 * 0.28, -right * 1.8, 1.8, sr, -d3)
	o.box_col(pp + Vector3(0, 3.5, 0), Vector3(0.6, 7.0, 0.6), bs)


static func _villa_extras(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, rng: RandomNumberGenerator) -> void:
	var pm := o.g("props")
	var y := bd.base_y
	var hz := bd.sz * 0.5
	# terrace + pool behind the house
	var gb := o.g("ground")
	var tz := -hz - 4.0
	gb.cur_uv2 = Vector2(GL.WOOD, 0)
	gb.cur_col = Color(0.95, 0.9, 0.85)
	gb.box(fr.w3(0, y - 0.25, tz), Vector3(bd.sx * 0.9, 0.6, 8.0), fr.basis(), 3.0)
	o.box_col(fr.w3(0, y - 0.25, tz), Vector3(bd.sx * 0.9, 0.6, 8.0), fr.basis())
	var pz := -hz - 13.0
	PropGen.mat(pm, Color(0.9, 0.88, 0.84), 0.8)
	pm.box(fr.w3(0, y - 0.2, pz), Vector3(11.0, 0.7, 6.5), fr.basis())
	PropGen.mat(pm, Color(0.1, 0.45, 0.55), 0.05, 0.0, 3.0)
	pm.box(fr.w3(0, y + 0.1, pz), Vector3(10.0, 0.12, 5.5), fr.basis())
	o.box_col(fr.w3(0, y - 0.2, pz), Vector3(11.0, 0.7, 6.5), fr.basis())
	PropGen.light_pool(o, fr.w3(0, y + 0.25, pz), 4.5, Color(0.3, 0.75, 0.9))
	for k in 3:
		PropGen.lounger(o, fr.w3(-4.0 + k * 2.5, y + 0.05, pz + 4.5), atan2(fr.sn, fr.cs), Color(0.95, 0.95, 0.92))
	NatureGen.tree(o, fr.w3(bd.sx * 0.5 + 3.0, y, pz), NatureGen.T.PALM, 1.0, bd.seed + 1)
	NatureGen.tree(o, fr.w3(-bd.sx * 0.5 - 3.0, y, pz + 2.0), NatureGen.T.PALM, 0.9, bd.seed + 2)
	NatureGen.tree(o, fr.w3(bd.sx * 0.5 + 2.0, y, hz + 1.5), NatureGen.T.FLOWER, 1.2, bd.seed + 3)
	NatureGen.tree(o, fr.w3(-bd.sx * 0.5 - 1.5, y, hz + 2.0), NatureGen.T.CYPRESS, 0.8, bd.seed + 4)


static func _house_extras(o: ChunkBuilder.Out, fr: Frame, bd: CityData.Building, rng: RandomNumberGenerator) -> void:
	var d3 := bd.door_dir.normalized()
	var right := Vector3(d3.z, 0, -d3.x)
	var base := bd.door + d3 * 2.6
	if rng.randf() < 0.8:
		NatureGen.tree(o, base + right * rng.randf_range(2.5, 4.5), NatureGen.T.BUSH, rng.randf_range(0.8, 1.2), bd.seed + 7)
	if rng.randf() < 0.5:
		NatureGen.tree(o, base - right * rng.randf_range(3.0, 5.0) + d3 * 0.5, NatureGen.T.BROAD, rng.randf_range(0.7, 0.95), bd.seed + 8)
	var pm := o.g("props")
	PropGen.mat(pm, Color(0.15, 0.15, 0.16), 0.5, 0.6)
	var mbx := base + d3 * 1.2 + right * 1.6
	pm.cylinder(mbx, 0.04, 1.1, 4)
	PropGen.mat(pm, Color(0.2, 0.3, 0.5), 0.5, 0.5)
	pm.box(mbx + Vector3(0, 1.2, 0), Vector3(0.25, 0.25, 0.45), Basis(right, Vector3.UP, d3))
