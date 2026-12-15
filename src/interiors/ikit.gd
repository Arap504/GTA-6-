class_name IKit
extends RefCounted
## Geometry kit for instanced interiors: room shells (floor, ceiling, walls with door and window
## openings, baked corner occlusion), furniture pieces, decor quads, light fixtures and collision.
## Everything opaque goes into ONE mesh using the interior shader (modes in UV2.x); glass is a
## second, transparent mesh. Built on a worker thread; finish() creates the nodes.

const LAYER := 1 << 19          # render layer of everything indoors (the camera shows only this + the player)
const PLAYER_LAYER := 1 << 18
const L_WORLD := 1
const IL := CityStyle.IL

enum M { DECOR = 20, DECOR_LIT = 21, EMIT = 30, WINDOW = 40, PLAIN = 50 }
# decor atlas cells (tools/gen_textures.py DECOR_CELLS)
enum D { PAINT_A, PAINT_B, PHOTO_SEA, PHOTO_CITY, MENU_CAFE, MENU_FOOD, SHELF_BOXES, SHELF_BOTTLES, BOOKS,
	POSTER, STEEL, TV, RUG, MIRROR, EXIT_CLOCK, BANNER }

static var _mat: ShaderMaterial
static var _glass_mat: StandardMaterial3D

var mb := MeshBuilder.new()
var gl := MeshBuilder.new()
var shapes: Array = []              # [center, size, yaw]
var lights: Array = []              # [pos, colour, energy, range]
var view_height := 0.0


static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://src/shaders/interior.gdshader")
		_mat.set_shader_parameter("layers", Mats.tex_interior)
		_mat.set_shader_parameter("decor", load("res://assets/textures/decor.png"))
		_glass_mat = StandardMaterial3D.new()
		_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass_mat.albedo_color = Color(0.78, 0.86, 0.9, 0.16)
		_glass_mat.roughness = 0.04
		_glass_mat.metallic = 0.2
		_glass_mat.metallic_specular = 0.9
		_glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _mat


static func decor_rect(cell: int) -> Rect2:
	var c := Vector2(cell % 4, cell / 4) * 0.25
	return Rect2(c + Vector2(0.004, 0.004), Vector2(0.242, 0.242))


# ------------------------------------------------------------------ state helpers
func _plain(c: Color, rough := 0.6, metal := 0.0, ao := 1.0) -> void:
	mb.uv_lock = true
	mb.cur_uv = Vector2(metal, 0.0)
	mb.cur_uv2 = Vector2(M.PLAIN, rough)
	mb.cur_col = Color(c.r, c.g, c.b, ao)


func _emit(c: Color, strength: float) -> void:
	mb.uv_lock = true
	mb.cur_uv = Vector2.ZERO
	mb.cur_uv2 = Vector2(M.EMIT, strength)
	mb.cur_col = Color(c.r, c.g, c.b, 1.0)


func _layer(l: int, rough: float, tint := Color.WHITE) -> void:
	mb.uv_lock = false
	mb.cur_uv2 = Vector2(l, rough)
	mb.cur_col = Color(tint.r, tint.g, tint.b, 1.0)


func collide(c: Vector3, size: Vector3, yaw := 0.0) -> void:
	shapes.append([c, size, yaw])


## Darkens the bottom vertices of the geometry added since `from` (contact occlusion).
func _ao_bottom(from: int, y0: float, k := 0.7) -> void:
	for i in range(from, mb.v.size()):
		if mb.v[i].y <= y0 + 0.004:
			var c := mb.col[i]
			c.a *= k
			mb.col[i] = c


# ------------------------------------------------------------------ room shell
## Room r (x/z rect) from y0 with height h. Walls (inside faces): 0 front (z = end.y, street side),
## 1 right (x = end.x), 2 back (z = position.y), 3 left (x = position.x).
## openings: {wall_index: [[t0, t1, y0, y1, kind], ...]} with t measured from the wall's start
## corner (front: from x0, right: from z1, back: from x1, left: from z0); kind "door", "open",
## "window", "shop" (shop window down to 0.4 m), "glass" (floor-to-ceiling glazing).
func room(r: Rect2, y0: float, h: float, floor_l: int, wall_l: int, ceil_l: int, openings := {},
		wall_tint := Color.WHITE, floor_rough := 0.6, solid := [true, true, true, true],
		ceil_tint := Color.WHITE, floor_tint := Color.WHITE) -> void:
	var x0 := r.position.x
	var z0 := r.position.y
	var x1 := r.end.x
	var z1 := r.end.y
	floor_patch(r, y0, floor_l, floor_rough, 2.0, 0.5, floor_tint)
	var cen := Vector3((x0 + x1) * 0.5, y0, (z0 + z1) * 0.5)
	collide(cen - Vector3(0, 0.25, 0), Vector3(x1 - x0 + 1.0, 0.5, z1 - z0 + 1.0))
	collide(cen + Vector3(0, h + 0.25, 0), Vector3(x1 - x0 + 1.0, 0.5, z1 - z0 + 1.0))
	# ceiling
	_layer(ceil_l, 0.9, ceil_tint)
	mb.quad(Vector3(x0, y0 + h, z0), Vector3(x1, y0 + h, z0), Vector3(x1, y0 + h, z1), Vector3(x0, y0 + h, z1), Vector3.DOWN,
		Vector2(x0, z0) / 4.0, Vector2(x1, z0) / 4.0, Vector2(x1, z1) / 4.0, Vector2(x0, z1) / 4.0)
	var walls := [[Vector2(x0, z1), Vector2(x1, z1), Vector3(0, 0, -1)], [Vector2(x1, z1), Vector2(x1, z0), Vector3(-1, 0, 0)],
		[Vector2(x1, z0), Vector2(x0, z0), Vector3(0, 0, 1)], [Vector2(x0, z0), Vector2(x0, z1), Vector3(1, 0, 0)]]
	for wi in 4:
		var w: Array = walls[wi]
		var ops: Array = openings.get(wi, [])
		wall(w[0], w[1], y0, h, w[2], wall_l, ops, wall_tint, solid[wi])


## Floor with darker edges along the walls (9-patch, occlusion baked into vertex alpha).
func floor_patch(r: Rect2, y: float, l: int, rough := 0.6, scale := 2.0, edge := 0.5, tint := Color.WHITE) -> void:
	_layer(l, rough, tint)
	var xs := [r.position.x, r.position.x + edge, r.end.x - edge, r.end.x]
	var zs := [r.position.y, r.position.y + edge, r.end.y - edge, r.end.y]
	for i in 3:
		for j in 3:
			var a := Vector3(xs[i], y, zs[j])
			var b := Vector3(xs[i + 1], y, zs[j])
			var c := Vector3(xs[i + 1], y, zs[j + 1])
			var d := Vector3(xs[i], y, zs[j + 1])
			var base := mb.v.size()
			mb.quad(a, b, c, d, Vector3.UP, Vector2(a.x, a.z) / scale, Vector2(b.x, b.z) / scale, Vector2(c.x, c.z) / scale, Vector2(d.x, d.z) / scale)
			for k in 4:
				var p := mb.v[base + k]
				var e := minf(minf(p.x - r.position.x, r.end.x - p.x), minf(p.z - r.position.y, r.end.y - p.z))
				var cc := mb.col[base + k]
				cc.a = 0.66 if e < 0.01 else 1.0
				mb.col[base + k] = cc


## One wall (inside face from a to b, facing nr) with openings; solid parts get collision.
func wall(a: Vector2, b: Vector2, y0: float, h: float, nr: Vector3, l: int, ops: Array, tint := Color.WHITE, solid := true) -> void:
	var L := a.distance_to(b)
	var dir := (b - a) / maxf(L, 0.001)
	ops = ops.duplicate()
	ops.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
	var t := 0.0
	var spans: Array = []           # solid columns [t0, t1, ya, yb]
	for o: Array in ops:
		var o0: float = clampf(o[0], 0.0, L)
		var o1: float = clampf(o[1], 0.0, L)
		var oy0: float = o[2]
		var oy1: float = o[3]
		var kind: String = o[4]
		if o0 > t:
			spans.append([t, o0, 0.0, h])
		if oy0 > 0.0:
			spans.append([o0, o1, 0.0, oy0])
		if oy1 < h:
			spans.append([o0, o1, oy1, h])
		_opening(a, dir, nr, y0, o0, o1, oy0, oy1, kind)
		t = maxf(t, o1)
	if t < L:
		spans.append([t, L, 0.0, h])
	for s: Array in spans:
		_wall_part(a, dir, nr, y0, s[0], s[1], s[2], s[3], h, l, tint)
	if not solid:
		return
	# collision: the wall minus door openings (windows count as solid)
	var cuts: Array = []
	for o: Array in ops:
		if String(o[4]) == "open":
			cuts.append([o[0], o[1]])
	var c0 := 0.0
	cuts.append([L, L])
	for cu: Array in cuts:
		var c1: float = cu[0]
		if c1 - c0 > 0.05:
			var mid := a + dir * ((c0 + c1) * 0.5)
			var out := -Vector2(nr.x, nr.z) * 0.2
			collide(Vector3(mid.x + out.x, y0 + h * 0.5, mid.y + out.y), Vector3(c1 - c0, h, 0.4), atan2(-dir.y, dir.x))
		c0 = cu[1]


func _wall_part(a: Vector2, dir: Vector2, nr: Vector3, y0: float, t0: float, t1: float, ya: float, yb: float, h: float, l: int, tint: Color) -> void:
	if t1 - t0 < 0.005 or yb - ya < 0.005:
		return
	_layer(l, 0.85, tint)
	var pa := a + dir * t0
	var pb := a + dir * t1
	# occlusion bands near the floor and the ceiling
	var bands := [[ya, minf(yb, 0.35)], [maxf(ya, 0.35), minf(yb, h - 0.3)], [maxf(ya, h - 0.3), yb]]
	for bd: Array in bands:
		var b0: float = bd[0]
		var b1: float = bd[1]
		if b1 - b0 < 0.005:
			continue
		var ao0 := _wall_ao(b0, h)
		var ao1 := _wall_ao(b1, h)
		var s := 2.5
		mb.quad_grad(Vector3(pa.x, y0 + b0, pa.y), Vector3(pb.x, y0 + b0, pb.y), Vector3(pb.x, y0 + b1, pb.y), Vector3(pa.x, y0 + b1, pa.y), nr,
			Vector2(t0 / s, -b0 / s), Vector2(t1 / s, -b0 / s), Vector2(t1 / s, -b1 / s), Vector2(t0 / s, -b1 / s),
			Color(tint.r, tint.g, tint.b, ao0), Color(tint.r, tint.g, tint.b, ao1))
	# skirting board along the floor
	if ya <= 0.0:
		_plain(Color(0.93, 0.92, 0.9) if tint.v > 0.6 else Color(0.2, 0.17, 0.14), 0.5)
		var c := (pa + pb) * 0.5 + Vector2(nr.x, nr.z) * 0.01
		var base := mb.v.size()
		mb.box(Vector3(c.x, y0 + 0.05, c.y), Vector3(t1 - t0, 0.1, 0.02), Basis(Vector3.UP, atan2(-dir.y, dir.x)))
		_ao_bottom(base, y0, 0.8)


static func _wall_ao(y: float, h: float) -> float:
	if y < 0.35:
		return lerpf(0.6, 1.0, y / 0.35)
	if y > h - 0.3:
		return lerpf(1.0, 0.82, (y - (h - 0.3)) / 0.3)
	return 1.0


func _opening(a: Vector2, dir: Vector2, nr: Vector3, y0: float, t0: float, t1: float, oy0: float, oy1: float, kind: String) -> void:
	var n2 := Vector2(nr.x, nr.z)
	var yaw := atan2(-dir.y, dir.x)
	var w := t1 - t0
	var mid := a + dir * ((t0 + t1) * 0.5)
	var bas := Basis(Vector3.UP, yaw)
	match kind:
		"window", "shop", "glass":
			# the view outside, set back into the wall, framed
			var back := mid - n2 * 0.14
			var pa := a + dir * t0 - n2 * 0.14
			var pb := a + dir * t1 - n2 * 0.14
			mb.uv_lock = true
			mb.cur_uv = Vector2.ZERO
			mb.cur_uv2 = Vector2(M.WINDOW, 0.05)
			mb.cur_col = Color.WHITE
			mb.quad(Vector3(pa.x, y0 + oy0, pa.y), Vector3(pb.x, y0 + oy0, pb.y), Vector3(pb.x, y0 + oy1, pb.y), Vector3(pa.x, y0 + oy1, pa.y), nr,
				Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
			# reveals (the wall thickness round the opening)
			_layer(IL.PLASTER, 0.9)
			var ra := a + dir * t0
			var rb := a + dir * t1
			for side in 2:
				var p := ra if side == 0 else rb
				var sn := Vector3(dir.x, 0, dir.y) * (1.0 if side == 0 else -1.0)
				mb.quad(Vector3(p.x, y0 + oy0, p.y), Vector3(p.x - n2.x * 0.14, y0 + oy0, p.y - n2.y * 0.14),
					Vector3(p.x - n2.x * 0.14, y0 + oy1, p.y - n2.y * 0.14), Vector3(p.x, y0 + oy1, p.y), sn,
					Vector2.ZERO, Vector2(0.05, 0), Vector2(0.05, 0.5), Vector2(0, 0.5))
			mb.quad(Vector3(ra.x, y0 + oy1, ra.y), Vector3(rb.x, y0 + oy1, rb.y), Vector3(rb.x - n2.x * 0.14, y0 + oy1, rb.y - n2.y * 0.14),
				Vector3(ra.x - n2.x * 0.14, y0 + oy1, ra.y - n2.y * 0.14), Vector3.DOWN, Vector2.ZERO, Vector2(1, 0), Vector2(1, 0.05), Vector2(0, 0.05))
			# frame and mullions
			_plain(Color(0.16, 0.17, 0.18), 0.4, 0.6)
			var fc := back + n2 * 0.02
			mb.box(Vector3(fc.x, y0 + oy0 + 0.025, fc.y), Vector3(w, 0.05, 0.06), bas)
			mb.box(Vector3(fc.x, y0 + oy1 - 0.025, fc.y), Vector3(w, 0.05, 0.06), bas)
			var n_m := maxi(1, int(w / (1.6 if kind != "shop" else 2.4)))
			for k in n_m + 1:
				var p := a + dir * (t0 + w * float(k) / n_m) - n2 * 0.12
				mb.box(Vector3(p.x, y0 + (oy0 + oy1) * 0.5, p.y), Vector3(0.05, oy1 - oy0, 0.06), bas)
			if kind == "window":
				# sill
				_plain(Color(0.92, 0.91, 0.88), 0.35)
				var sc := mid + n2 * 0.03
				mb.box(Vector3(sc.x, y0 + oy0 - 0.02, sc.y), Vector3(w + 0.16, 0.04, 0.24), bas)
		"door":
			# a closed door leaf in its frame (the exit)
			_plain(Color(0.2, 0.15, 0.11), 0.55)
			var dc := mid - n2 * 0.06
			mb.box(Vector3(dc.x, y0 + oy1 * 0.5, dc.y), Vector3(w, oy1, 0.05), bas)
			_plain(Color(0.85, 0.83, 0.8), 0.4)
			for side in 2:
				var p := a + dir * (t0 if side == 0 else t1) + n2 * 0.01
				mb.box(Vector3(p.x, y0 + oy1 * 0.5, p.y), Vector3(0.08, oy1 + 0.08, 0.04), bas)
			var top := mid + n2 * 0.01
			mb.box(Vector3(top.x, y0 + oy1 + 0.04, top.y), Vector3(w + 0.16, 0.08, 0.04), bas)
			_plain(Color(0.75, 0.76, 0.78), 0.25, 1.0)
			var hp := a + dir * (t1 - 0.12) + n2 * 0.02
			mb.box(Vector3(hp.x, y0 + 1.02, hp.y), Vector3(0.14, 0.03, 0.05), bas)
		"roller":
			# closed roller shutter (garages, warehouses)
			_plain(Color(0.56, 0.58, 0.6), 0.55, 0.6)
			var rc := mid - n2 * 0.1
			mb.box(Vector3(rc.x, y0 + oy1 * 0.5, rc.y), Vector3(w, oy1, 0.04), bas)
			_plain(Color(0.42, 0.44, 0.46), 0.5, 0.6)
			var ns := int(oy1 / 0.16)
			for k in ns:
				var sp := mid - n2 * 0.075
				mb.box(Vector3(sp.x, y0 + 0.08 + k * 0.16, sp.y), Vector3(w, 0.02, 0.012), bas)
			_plain(Color(0.2, 0.21, 0.22), 0.5, 0.5)
			for side in 2:
				var p := a + dir * (t0 if side == 0 else t1) + n2 * 0.02
				mb.box(Vector3(p.x, y0 + oy1 * 0.5, p.y), Vector3(0.12, oy1, 0.1), bas)
			mb.box(Vector3(mid.x + n2.x * 0.04, y0 + oy1 + 0.2, mid.y + n2.y * 0.04), Vector3(w + 0.3, 0.4, 0.2), bas)
		"open":
			_plain(Color(0.85, 0.83, 0.8), 0.4)
			for side in 2:
				var p := a + dir * (t0 if side == 0 else t1)
				mb.box(Vector3(p.x, y0 + oy1 * 0.5, p.y), Vector3(0.08, oy1 + 0.08, 0.3), bas)
			mb.box(Vector3(mid.x, y0 + oy1 + 0.04, mid.y), Vector3(w + 0.16, 0.08, 0.3), bas)


# ------------------------------------------------------------------ lights
## Ceiling light: a glowing panel (or round fixture) and a point light under it.
func ceiling_light(p: Vector3, size := Vector2(0.6, 0.6), col := Color(1.0, 0.94, 0.84), energy := 1.0, rng := 7.5, round := false) -> void:
	if round:
		_plain(Color(0.9, 0.9, 0.9), 0.5)
		mb.cylinder(p - Vector3(0, 0.06, 0), size.x * 0.5 + 0.03, 0.06, 12)
		_emit(col, 3.2)
		mb.cylinder(p - Vector3(0, 0.075, 0), size.x * 0.5, 0.016, 12)
	else:
		_plain(Color(0.88, 0.88, 0.88), 0.5)
		mb.box(p - Vector3(0, 0.02, 0), Vector3(size.x + 0.06, 0.04, size.y + 0.06))
		_emit(col, 3.0)
		mb.quad(p + Vector3(-size.x * 0.5, -0.042, -size.y * 0.5), p + Vector3(size.x * 0.5, -0.042, -size.y * 0.5),
			p + Vector3(size.x * 0.5, -0.042, size.y * 0.5), p + Vector3(-size.x * 0.5, -0.042, size.y * 0.5), Vector3.DOWN,
			Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	light(p - Vector3(0, 0.35, 0), col, energy, rng)


func light(p: Vector3, col: Color, energy: float, rng: float) -> void:
	lights.append([p, col, energy, rng])


func pendant(p: Vector3, drop: float, col := Color(1.0, 0.86, 0.62), shade := Color(0.84, 0.8, 0.72)) -> void:
	_plain(Color(0.1, 0.1, 0.1), 0.5)
	mb.cylinder(p - Vector3(0, drop, 0), 0.006, drop, 4, -1.0, false)
	_plain(shade, 0.8, 0.0)
	mb.cylinder(p - Vector3(0, drop + 0.22, 0), 0.2, 0.22, 12, 0.05, false)
	# the open bottom glows (diffuser), the bulb hangs just inside
	_emit(col.lerp(Color.WHITE, 0.3), 1.6)
	mb.cylinder(p - Vector3(0, drop + 0.215, 0), 0.195, 0.004, 12)
	_emit(col, 4.0)
	mb.cylinder(p - Vector3(0, drop + 0.2, 0), 0.06, 0.05, 8)


# ------------------------------------------------------------------ furniture
func box(c: Vector3, size: Vector3, col: Color, rough := 0.6, metal := 0.0, yaw := 0.0, solid := false) -> void:
	_plain(col, rough, metal)
	var base := mb.v.size()
	mb.box(c, size, Basis(Vector3.UP, yaw), 1.0, c.y - size.y * 0.5 > 0.05)
	_ao_bottom(base, c.y - size.y * 0.5, 0.72)
	if solid:
		collide(c, size, yaw)


## Box resting on the floor (c = centre of its footprint at floor level).
func block(c: Vector3, size: Vector3, col: Color, rough := 0.6, metal := 0.0, yaw := 0.0, solid := true) -> void:
	box(c + Vector3(0, size.y * 0.5, 0), size, col, rough, metal, yaw, solid)


## Self-lit cylinder (LED rings, light tubes).
func glow_cyl(base: Vector3, r: float, h: float, col: Color, strength := 2.0, seg := 24) -> void:
	_emit(col, strength)
	mb.cylinder(base, r, h, seg)


func cyl(base: Vector3, r: float, h: float, col: Color, rough := 0.5, metal := 0.0, seg := 10, r_top := -1.0) -> void:
	_plain(col, rough, metal)
	var b := mb.v.size()
	mb.cylinder(base, r, h, seg, r_top)
	_ao_bottom(b, base.y, 0.75)


## Decor atlas quad on a wall: centre c, facing nr, w x h.
func decor(c: Vector3, nr: Vector3, w: float, h: float, cell: int, lit := false, rough := 0.5, uv := Rect2()) -> void:
	var r := decor_rect(cell) if uv.size == Vector2.ZERO else uv
	var right := Vector3.UP.cross(nr).normalized()
	if absf(nr.y) > 0.9:
		right = Vector3.RIGHT
	var up := nr.cross(right).normalized()
	if absf(nr.y) > 0.9:
		up = Vector3(0, 0, -1) if nr.y > 0.0 else Vector3(0, 0, 1)
	mb.uv_lock = false
	mb.cur_uv2 = Vector2(M.DECOR_LIT if lit else M.DECOR, rough)
	mb.cur_col = Color.WHITE
	var hw := right * w * 0.5
	var hh := up * h * 0.5
	mb.quad(c - hw - hh, c + hw - hh, c + hw + hh, c - hw + hh, nr,
		Vector2(r.position.x, r.end.y), r.end, Vector2(r.end.x, r.position.y), r.position)


## Framed picture on a wall.
func picture(c: Vector3, nr: Vector3, w: float, h: float, cell: int, frame := Color(0.12, 0.1, 0.08)) -> void:
	var yaw := atan2(nr.x, nr.z)
	box(c + nr * 0.015, Vector3(w + 0.08, h + 0.08, 0.03), frame, 0.5, 0.0, yaw)
	decor(c + nr * 0.032, nr, w, h, cell, false, 0.35)


func rug(c: Vector3, w: float, d: float, yaw := 0.0, cell: int = D.RUG) -> void:
	var r := decor_rect(cell)
	var ax := Vector3(cos(yaw), 0, -sin(yaw)) * w * 0.5
	var az := Vector3(sin(yaw), 0, cos(yaw)) * d * 0.5
	var p := c + Vector3(0, 0.006, 0)
	mb.uv_lock = false
	mb.cur_uv2 = Vector2(M.DECOR, 0.95)
	mb.cur_col = Color.WHITE
	mb.quad(p - ax - az, p + ax - az, p + ax + az, p - ax + az, Vector3.UP,
		r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y))


func table(c: Vector3, w: float, d: float, h: float, top: Color, leg := Color(0.1, 0.1, 0.11), yaw := 0.0, round := false) -> void:
	if round:
		cyl(c + Vector3(0, h - 0.035, 0), w * 0.5, 0.035, top, 0.35, 0.0, 16)
		cyl(c, 0.04, h - 0.035, leg, 0.4, 0.6, 6)
		cyl(c, 0.22, 0.02, leg, 0.4, 0.6, 10)
		collide(c + Vector3(0, h * 0.5, 0), Vector3(w * 0.7, h, w * 0.7))
		return
	var b := Basis(Vector3.UP, yaw)
	box(c + Vector3(0, h - 0.02, 0), Vector3(w, 0.04, d), top, 0.4, 0.0, yaw)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var lp := b * Vector3(sx * (w * 0.5 - 0.06), 0, sz * (d * 0.5 - 0.06))
			box(c + lp + Vector3(0, (h - 0.04) * 0.5, 0), Vector3(0.045, h - 0.04, 0.045), leg, 0.4, 0.5, yaw)
	collide(c + Vector3(0, h * 0.5, 0), Vector3(w, h, d), yaw)


func chair(c: Vector3, yaw: float, col: Color, leg := Color(0.12, 0.12, 0.13)) -> void:
	var b := Basis(Vector3.UP, yaw)
	box(c + Vector3(0, 0.45, 0), Vector3(0.44, 0.05, 0.44), col, 0.6, 0.0, yaw)
	box(c + b * Vector3(0, 0.72, 0.2), Vector3(0.44, 0.5, 0.04), col, 0.6, 0.0, yaw)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(c + b * Vector3(sx * 0.19, 0.21, sz * 0.19), Vector3(0.035, 0.42, 0.035), leg, 0.4, 0.6, yaw)
	collide(c + Vector3(0, 0.4, 0), Vector3(0.46, 0.8, 0.46), yaw)


func stool(c: Vector3, col: Color, h := 0.75) -> void:
	cyl(c + Vector3(0, h - 0.06, 0), 0.19, 0.06, col, 0.5, 0.0, 12)
	cyl(c, 0.03, h - 0.06, Color(0.7, 0.7, 0.72), 0.25, 1.0, 6)
	cyl(c, 0.2, 0.02, Color(0.7, 0.7, 0.72), 0.25, 1.0, 12)


func sofa(c: Vector3, yaw: float, w: float, col: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	block(c, Vector3(w, 0.3, 0.9), col.darkened(0.1), 0.85, 0.0, yaw)
	box(c + b * Vector3(0, 0.37, -0.03), Vector3(w - 0.34, 0.14, 0.78), col, 0.9, 0.0, yaw)
	box(c + b * Vector3(0, 0.6, 0.35), Vector3(w, 0.6, 0.2), col.darkened(0.05), 0.9, 0.0, yaw)
	for sx: float in [-1.0, 1.0]:
		box(c + b * Vector3(sx * (w * 0.5 - 0.09), 0.45, 0.0), Vector3(0.18, 0.3, 0.9), col.darkened(0.08), 0.9, 0.0, yaw)


func bed(c: Vector3, yaw: float, w: float, sheet: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	block(c, Vector3(w + 0.1, 0.32, 2.1), Color(0.3, 0.22, 0.16), 0.6, 0.0, yaw)
	box(c + b * Vector3(0, 0.43, 0.02), Vector3(w, 0.22, 2.0), Color(0.95, 0.95, 0.93), 0.9, 0.0, yaw)
	box(c + b * Vector3(0, 0.56, 0.25), Vector3(w + 0.02, 0.06, 1.5), sheet, 0.95, 0.0, yaw)
	for sx: float in [-1.0, 1.0]:
		box(c + b * Vector3(sx * w * 0.24, 0.6, -0.78), Vector3(w * 0.4, 0.12, 0.36), Color(0.97, 0.97, 0.95), 0.95, 0.0, yaw)
	box(c + b * Vector3(0, 0.75, -1.07), Vector3(w + 0.14, 1.1, 0.08), Color(0.28, 0.2, 0.15), 0.6, 0.0, yaw)


func counter(c: Vector3, size: Vector3, yaw: float, body: Color, top: Color, top_rough := 0.25) -> void:
	block(c, size, body, 0.6, 0.0, yaw)
	box(c + Vector3(0, size.y + 0.025, 0), Vector3(size.x + 0.06, 0.05, size.z + 0.06), top, top_rough, 0.0, yaw)


## Shelving unit with goods (decor cell on the front of each shelf).
func shelf(c: Vector3, yaw: float, w: float, h: float, d: float, cell: int, frame := Color(0.82, 0.82, 0.84)) -> void:
	var b := Basis(Vector3.UP, yaw)
	var nr := b * Vector3(0, 0, -1)
	box(c + b * Vector3(0, h * 0.5, d * 0.5 - 0.015), Vector3(w, h, 0.03), frame, 0.5, 0.3, yaw)
	for sx: float in [-1.0, 1.0]:
		box(c + b * Vector3(sx * (w * 0.5 - 0.015), h * 0.5, 0), Vector3(0.03, h, d), frame, 0.5, 0.3, yaw)
	var n := 4
	for k in n + 1:
		var y := 0.12 + (h - 0.2) * float(k) / n
		box(c + b * Vector3(0, y, 0), Vector3(w - 0.03, 0.025, d), frame, 0.5, 0.3, yaw)
	# goods: the cell holds 4 shelves of products top to bottom
	var r := decor_rect(cell)
	for k in n:
		var y0 := 0.12 + (h - 0.2) * float(k) / n + 0.013
		var y1 := 0.12 + (h - 0.2) * float(k + 1) / n - 0.03
		var sub := Rect2(r.position.x, r.position.y + r.size.y * float(n - 1 - k) / n, r.size.x, r.size.y / n)
		decor(c + b * Vector3(0, (y0 + y1) * 0.5, -d * 0.2), nr, w - 0.06, y1 - y0, cell, false, 0.5, sub)
	collide(c + Vector3(0, h * 0.5, 0), Vector3(w, h, d), yaw)


## Glass-door fridge with lit drinks.
func fridge(c: Vector3, yaw: float, w: float, h := 2.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	var nr := b * Vector3(0, 0, -1)
	block(c, Vector3(w, h, 0.75), Color(0.18, 0.19, 0.2), 0.4, 0.5, yaw)
	var r := decor_rect(D.SHELF_BOTTLES)
	decor(c + b * Vector3(0, h * 0.52, -0.38), nr, w - 0.12, h - 0.4, D.SHELF_BOTTLES, true, 0.3, r)
	_emit(Color(0.9, 0.95, 1.0), 2.5)
	var tp := c + b * Vector3(0, h - 0.12, -0.385)
	mb.box(tp, Vector3(w - 0.1, 0.06, 0.01), b)
	# glass doors
	gl.box(c + b * Vector3(0, h * 0.52, -0.4), Vector3(w - 0.06, h - 0.34, 0.01), b)


func clothes_rack(c: Vector3, yaw: float, w: float, seed: int) -> void:
	var b := Basis(Vector3.UP, yaw)
	var chrome := Color(0.78, 0.79, 0.8)
	for sx: float in [-1.0, 1.0]:
		box(c + b * Vector3(sx * w * 0.5, 0.72, 0), Vector3(0.03, 1.44, 0.03), chrome, 0.2, 1.0, yaw)
		box(c + b * Vector3(sx * w * 0.5, 0.015, 0), Vector3(0.05, 0.03, 0.5), chrome, 0.2, 1.0, yaw)
	box(c + b * Vector3(0, 1.43, 0), Vector3(w, 0.025, 0.025), chrome, 0.2, 1.0, yaw)
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var n := int(w / 0.09)
	var palette := CharModel.CLOTH_COLS
	var base_col: Color = palette[r.randi() % palette.size()]
	for k in n:
		var x := -w * 0.5 + 0.08 + (w - 0.16) * float(k) / maxf(n - 1, 1)
		var cc: Color = base_col if r.randf() < 0.5 else palette[r.randi() % palette.size()]
		var len := r.randf_range(0.6, 0.95)
		box(c + b * Vector3(x, 1.4 - len * 0.5, 0), Vector3(0.025, len, 0.42), cc, 0.95, 0.0, yaw)
	collide(c + Vector3(0, 0.72, 0), Vector3(w, 1.44, 0.5), yaw)


func plant(c: Vector3, s := 1.0, seed := 0) -> void:
	cyl(c, 0.2 * s, 0.38 * s, Color(0.85, 0.83, 0.8), 0.6, 0.0, 12, 0.16 * s)
	cyl(c + Vector3(0, 0.34 * s, 0), 0.17 * s, 0.03, Color(0.18, 0.12, 0.08), 0.95, 0.0, 10)
	var r := RandomNumberGenerator.new()
	r.seed = seed + 17
	var leaf := Color(0.16, 0.34, 0.14)
	var nl := 11
	for k in nl:
		var ang := TAU * k / nl + r.randf_range(-0.2, 0.2)
		var tilt := r.randf_range(0.35, 1.05)
		var L := r.randf_range(0.5, 0.85) * s
		var d := Vector3(cos(ang) * sin(tilt), cos(tilt), sin(ang) * sin(tilt))
		var root := c + Vector3(0, 0.38 * s, 0)
		var tip := root + d * L
		var side := d.cross(Vector3.UP).normalized() * 0.09 * s
		var mid := root.lerp(tip, 0.55) + Vector3(0, 0.05 * s, 0)
		var nrm := side.cross(tip - root).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		_plain(leaf.lightened(r.randf_range(0.0, 0.15)), 0.55)
		mb.quad(root, mid - side, tip, mid + side, nrm, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
		mb.quad(root, mid + side, tip, mid - side, -nrm, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	collide(c + Vector3(0, 0.4 * s, 0), Vector3(0.45, 0.8, 0.45) * s)


func tv(c: Vector3, nr: Vector3, w: float) -> void:
	var h := w * 0.5625
	var yaw := atan2(nr.x, nr.z)
	box(c + nr * 0.03, Vector3(w + 0.04, h + 0.04, 0.05), Color(0.03, 0.03, 0.035), 0.3, 0.3, yaw)
	decor(c + nr * 0.058, nr, w, h, D.TV, true)


func monitor(c: Vector3, yaw: float, w := 0.55) -> void:
	var b := Basis(Vector3.UP, yaw)
	var nr := b * Vector3(0, 0, -1)
	box(c + Vector3(0, 0.01, 0), Vector3(0.22, 0.02, 0.16), Color(0.1, 0.1, 0.11), 0.4, 0.5, yaw)
	box(c + Vector3(0, 0.14, 0), Vector3(0.04, 0.26, 0.03), Color(0.1, 0.1, 0.11), 0.4, 0.5, yaw)
	box(c + Vector3(0, 0.27 + w * 0.28, 0), Vector3(w, w * 0.6, 0.03), Color(0.05, 0.05, 0.06), 0.3, 0.3, yaw)
	_emit(Color(0.55, 0.7, 0.95), 1.6)
	var sc := c + Vector3(0, 0.27 + w * 0.28, 0) + nr * 0.017
	var hw := b * Vector3(w * 0.46, 0, 0)
	var hh := Vector3(0, w * 0.26, 0)
	mb.quad(sc - hw - hh, sc + hw - hh, sc + hw + hh, sc - hw + hh, nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)


func register(c: Vector3, yaw: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	box(c + Vector3(0, 0.06, 0), Vector3(0.36, 0.12, 0.3), Color(0.12, 0.12, 0.13), 0.4, 0.3, yaw)
	box(c + b * Vector3(0, 0.22, 0.05), Vector3(0.26, 0.18, 0.03), Color(0.08, 0.08, 0.09), 0.3, 0.3, yaw)
	_emit(Color(0.4, 0.9, 0.6), 1.4)
	var nr := b * Vector3(0, 0, -1)
	var sc := c + b * Vector3(0, 0.22, 0.034)
	var hw := b * Vector3(0.11, 0, 0)
	var hh := Vector3(0, 0.07, 0)
	mb.quad(sc - hw - hh, sc + hw - hh, sc + hw + hh, sc - hw + hh, nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)


## Elevator doors in a wall (inside face at the plane through c facing nr): frame, sliding doors
## (returned for animation) and the call panel.
func elevator_front(c: Vector3, nr: Vector3) -> void:
	var yaw := atan2(nr.x, nr.z)
	var b := Basis(Vector3.UP, yaw)
	box(c + nr * 0.02 + Vector3(0, 1.1, 0), Vector3(1.5, 2.3, 0.04), Color(0.55, 0.56, 0.58), 0.3, 1.0, yaw)
	decor(c + nr * 0.045 + b * Vector3(1.05, 1.25, 0), nr, 0.22, 0.34, D.STEEL, false, 0.3)
	_emit(Color(1.0, 0.55, 0.2), 2.0)
	var dp := c + nr * 0.046 + Vector3(0, 2.38, 0)
	mb.box(dp, Vector3(0.3, 0.1, 0.01), b)


func finish(root: Node3D) -> void:
	material()
	var mesh := ArrayMesh.new()
	mb.commit(mesh, _mat)
	if not gl.v.is_empty():
		gl.commit(mesh, _glass_mat)
	var mi := MeshInstance3D.new()
	mi.name = "Shell"
	mi.mesh = mesh
	mi.layers = LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	if view_height != 0.0:
		var m := _mat.duplicate() as ShaderMaterial
		m.set_shader_parameter("view_height", view_height)
		mi.material_override = m
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = L_WORLD
	body.collision_mask = 0
	for s: Array in shapes:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = s[1]
		cs.shape = bs
		cs.transform = Transform3D(Basis(Vector3.UP, s[2]), s[0])
		body.add_child(cs)
	root.add_child(body)
	for l: Array in lights:
		var ol := OmniLight3D.new()
		ol.position = l[0]
		ol.light_color = l[1]
		ol.light_energy = l[2]
		ol.omni_range = l[3]
		ol.omni_attenuation = 1.2
		ol.shadow_enabled = false
		ol.light_specular = 0.6
		ol.layers = LAYER
		ol.light_cull_mask = LAYER | PLAYER_LAYER
		root.add_child(ol)
