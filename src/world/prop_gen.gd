class_name PropGen
extends RefCounted
## Street furniture and small structures (props material: COLOR = albedo, UV2 = roughness/metallic,
## UV.x = shading mode). All functions append to the chunk output.

const POLE := Color(0.16, 0.17, 0.18)
const CONCRETE := Color(0.6, 0.59, 0.56)
const LAMP_WARM := Color(1.0, 0.8, 0.55)
const LAMP_POOL := Color(0.95, 0.72, 0.45)
const POOL_RECT := Rect2(0.0, 0.0, 0.25, 0.25)


static func mat(mb: MeshBuilder, c: Color, rough := 0.6, metal := 0.0, mode := 0.0) -> void:
	mb.cur_col = c
	mb.cur_uv2 = Vector2(rough, metal)
	mb.cur_uv = Vector2(mode, 0.0)


static func yaw_basis(yaw: float) -> Basis:
	return Basis(Vector3.UP, yaw)


static func light_pool(o: ChunkBuilder.Out, p: Vector3, r: float, c := LAMP_POOL, always := false) -> void:
	if o.lod != 0:
		return
	var mb := o.g("lightpool_always" if always else "lightpool")
	mb.cur_col = c
	mb.ground_quad(p, Vector2(r, r), POOL_RECT)


## Reflection streak of a light on wet ground (see wet_reflection.gdshader): four corners at the
## ground point under the light; the shader stretches them towards the camera.
static func wet_reflection(o: ChunkBuilder.Out, ground: Vector3, height: float, c: Color, k := 1.0) -> void:
	if o.lod != 0:
		return
	var mb := o.g("wetrefl")
	mb.cur_col = c
	wet_quad(mb, ground, height, k)


static func wet_quad(mb: MeshBuilder, ground: Vector3, height: float, k: float, facing := Vector3.UP) -> void:
	mb.cur_uv2 = Vector2(height, k)
	var i0 := mb.vert(ground, facing, Vector2(-1, 0))
	var i1 := mb.vert(ground, facing, Vector2(1, 0))
	var i2 := mb.vert(ground, facing, Vector2(1, 1))
	var i3 := mb.vert(ground, facing, Vector2(-1, 1))
	mb.idx.append_array(PackedInt32Array([i0, i1, i2, i0, i2, i3]))


## Street lamp on a sidewalk: pole at base, arm reaching over the road along `out`.
static func street_lamp(o: ChunkBuilder.Out, base: Vector3, out: Vector2, h := 7.6, arm := 2.0, road_y := CityData.BASE_H) -> void:
	var o3 := Vector3(out.x, 0, out.y)
	if o.lod == 1:
		# far LOD: only the glowing head (city lights at night)
		var mb1 := o.g("props")
		mat(mb1, LAMP_WARM, 0.5, 0.0, 1.0)
		mb1.box(base + o3 * arm + Vector3(0, h - 0.1, 0), Vector3(0.7, 0.35, 0.7))
		return
	var mb := o.g("props")
	mat(mb, POLE, 0.45, 0.7)
	mb.cylinder(base, 0.1, h, 6, 0.07, false)
	var top := base + Vector3(0, h, 0)
	mb.beam(top - o3 * 0.1, top + o3 * arm, 0.09, 0.12)
	mat(mb, Color(0.12, 0.12, 0.13), 0.4, 0.6)
	var head := top + o3 * arm + Vector3(0, -0.08, 0)
	mb.box(head, Vector3(0.75, 0.18, 0.36), Basis(Vector3.UP, atan2(out.x, out.y)))
	mat(mb, LAMP_WARM, 0.5, 0.0, 1.0)
	mb.box(head - Vector3(0, 0.1, 0), Vector3(0.6, 0.04, 0.26), Basis(Vector3.UP, atan2(out.x, out.y)))
	light_pool(o, Vector3(head.x, road_y + 0.22, head.z), 8.5)
	wet_reflection(o, Vector3(head.x, road_y + 0.04, head.z), head.y - road_y - 0.2, LAMP_WARM)
	o.lamps.append(head)
	o.cyl_col(base, 0.14, h)


static func bench(o: ChunkBuilder.Out, p: Vector3, yaw: float) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	var bs := yaw_basis(yaw)
	var f := bs.z
	mat(mb, Color(0.42, 0.29, 0.18), 0.7)
	mb.box(p + Vector3(0, 0.45, 0), Vector3(1.8, 0.06, 0.45), bs)
	mb.box(p + Vector3(0, 0.8, 0) - f * 0.24, Vector3(1.8, 0.4, 0.05), bs)
	mat(mb, POLE, 0.5, 0.6)
	for sx in [-0.8, 0.8]:
		var off: Vector3 = bs.x * float(sx)
		mb.box(p + off + Vector3(0, 0.22, 0), Vector3(0.06, 0.44, 0.42), bs)
	o.box_col(p + Vector3(0, 0.4, 0), Vector3(1.8, 0.8, 0.5), bs)


static func bin(o: ChunkBuilder.Out, p: Vector3) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	mat(mb, Color(0.2, 0.26, 0.22), 0.5, 0.4)
	mb.cylinder(p, 0.28, 0.95, 8)
	o.cyl_col(p, 0.3, 1.0)


static func hydrant(o: ChunkBuilder.Out, p: Vector3) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	mat(mb, Color(0.72, 0.12, 0.08), 0.5, 0.3)
	mb.cylinder(p, 0.14, 0.7, 6)
	mb.box(p + Vector3(0, 0.5, 0), Vector3(0.42, 0.1, 0.1))
	o.cyl_col(p, 0.18, 0.75)


static func bollard(o: ChunkBuilder.Out, p: Vector3, c := Color(0.15, 0.15, 0.15)) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	mat(mb, c, 0.5, 0.5)
	mb.cylinder(p, 0.13, 0.9, 6)
	o.cyl_col(p, 0.15, 0.9)


static func bus_stop(o: ChunkBuilder.Out, p: Vector3, yaw: float) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	var bs := yaw_basis(yaw)
	var f := bs.z
	mat(mb, Color(0.75, 0.76, 0.78), 0.35, 0.7)
	for sx in [-1.9, 1.9]:
		mb.box(p + bs.x * float(sx) - f * 0.6 + Vector3(0, 1.25, 0), Vector3(0.08, 2.5, 0.08), bs)
		mb.box(p + bs.x * float(sx) + f * 0.6 + Vector3(0, 1.25, 0), Vector3(0.08, 2.5, 0.08), bs)
	mb.box(p + Vector3(0, 2.55, 0), Vector3(4.2, 0.12, 1.6), bs)
	mat(mb, Color(0.3, 0.38, 0.42), 0.08, 0.2)
	mb.box(p - f * 0.66 + Vector3(0, 1.4, 0), Vector3(3.8, 1.9, 0.04), bs)
	mat(mb, Color(0.35, 0.36, 0.38), 0.6, 0.4)
	mb.box(p - f * 0.3 + Vector3(0, 0.46, 0), Vector3(2.6, 0.08, 0.45), bs)
	# advertising panel (lit at night)
	mat(mb, Color(0.9, 0.85, 0.7), 0.4, 0.0, 1.0)
	mb.box(p + bs.x * 2.05 + Vector3(0, 1.4, 0), Vector3(0.08, 1.6, 1.0), bs)
	# sign pole
	mat(mb, POLE, 0.5, 0.6)
	mb.cylinder(p + bs.x * 2.6 + f * 0.7, 0.05, 2.8, 5)
	mat(mb, Color(0.1, 0.35, 0.7), 0.4, 0.2)
	mb.box(p + bs.x * 2.6 + f * 0.7 + Vector3(0, 2.7, 0), Vector3(0.5, 0.5, 0.05), bs)
	o.box_col(p - f * 0.66 + Vector3(0, 1.3, 0), Vector3(3.8, 2.6, 0.2), bs)
	light_pool(o, p + Vector3(0, 0.2, 0), 3.2, Color(0.75, 0.78, 0.85))


static func cafe_table(o: ChunkBuilder.Out, p: Vector3, yaw: float, rng: RandomNumberGenerator) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	mat(mb, Color(0.85, 0.85, 0.82), 0.4, 0.5)
	mb.cylinder(p, 0.04, 0.72, 5)
	mb.cylinder(p + Vector3(0, 0.72, 0), 0.38, 0.03, 10)
	var bs := yaw_basis(yaw)
	mat(mb, Color(0.25, 0.22, 0.2), 0.6, 0.3)
	for s in [-1.0, 1.0]:
		var cp: Vector3 = p + bs.z * 0.7 * float(s)
		mb.box(cp + Vector3(0, 0.45, 0), Vector3(0.42, 0.05, 0.42), bs)
		mb.box(cp + Vector3(0, 0.22, 0), Vector3(0.04, 0.45, 0.04), bs)
		mb.box(cp + bs.z * 0.2 * float(s) + Vector3(0, 0.7, 0), Vector3(0.42, 0.45, 0.04), bs)
	if rng.randf() < 0.6:
		umbrella(o, p, [Color(0.85, 0.2, 0.15), Color(0.95, 0.95, 0.9), Color(0.1, 0.35, 0.3)][rng.randi() % 3])
	o.cyl_col(p, 0.4, 0.75)


static func umbrella(o: ChunkBuilder.Out, p: Vector3, c: Color, h := 2.3, r := 1.4) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	mat(mb, Color(0.8, 0.8, 0.78), 0.5, 0.3)
	mb.cylinder(p, 0.03, h, 4)
	mat(mb, c, 0.8)
	var top := p + Vector3(0, h + 0.25, 0)
	var seg := 8
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var e0 := p + Vector3(cos(a0) * r, h - 0.15, sin(a0) * r)
		var e1 := p + Vector3(cos(a1) * r, h - 0.15, sin(a1) * r)
		var nr := (e1 - top).cross(e0 - top).normalized()
		if nr.y < 0.0:
			nr = -nr
		mb.tri(top, e0, e1, nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
		mb.tri(top, e1, e0, -nr, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)


static func lounger(o: ChunkBuilder.Out, p: Vector3, yaw: float, c: Color) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	var bs := yaw_basis(yaw)
	mat(mb, c, 0.8)
	mb.box(p + Vector3(0, 0.3, 0), Vector3(0.65, 0.08, 1.4), bs)
	mb.beam(p + bs.z * -0.7 + Vector3(0, 0.32, 0), p + bs.z * -0.95 + Vector3(0, 0.85, 0), 0.6, 0.06)


static func towel(o: ChunkBuilder.Out, p: Vector3, yaw: float, c: Color) -> void:
	if o.lod != 0:
		return
	var mb := o.g("props")
	mat(mb, c, 0.95)
	mb.box(p + Vector3(0, 0.05, 0), Vector3(0.9, 0.02, 1.8), yaw_basis(yaw))


static func planter(o: ChunkBuilder.Out, cb: ChunkBuilder, p: Vector3, palm: bool) -> void:
	if o.lod == 0:
		var mb := o.g("props")
		mat(mb, Color(0.55, 0.53, 0.5), 0.8)
		mb.box(p + Vector3(0, 0.3, 0), Vector3(1.8, 0.6, 1.8))
		o.box_col(p + Vector3(0, 0.3, 0), Vector3(1.8, 0.6, 1.8))
	NatureGen.tree(o, p + Vector3(0, 0.6, 0), NatureGen.T.PALM if palm else NatureGen.T.BROAD, 0.8, int(p.x * 13.0 + p.z * 7.0))


static func fountain(o: ChunkBuilder.Out, p: Vector3, r: float) -> void:
	var mb := o.g("props")
	mat(mb, Color(0.78, 0.76, 0.72), 0.7)
	mb.cylinder(p, r, 0.55, 16)
	if o.lod != 0:
		return
	mat(mb, Color(0.12, 0.28, 0.32), 0.05, 0.0, 3.0)
	mb.cylinder(p + Vector3(0, 0.5, 0), r - 0.3, 0.02, 16)
	mat(mb, Color(0.78, 0.76, 0.72), 0.7)
	mb.cylinder(p + Vector3(0, 0.5, 0), 0.5, 1.6, 8, 0.35)
	mb.cylinder(p + Vector3(0, 2.1, 0), 1.3, 0.2, 12)
	mat(mb, Color(0.85, 0.92, 1.0), 0.1, 0.0, 2.0)
	mb.cylinder(p + Vector3(0, 2.3, 0), 0.08, 0.9, 5, 0.02)
	o.cyl_col(p, r, 0.6)
	light_pool(o, p + Vector3(0, 0.6, 0), r * 1.5, Color(0.5, 0.65, 0.8), false)


static func container(o: ChunkBuilder.Out, p: Vector3, yaw: float, length: float, c: Color) -> void:
	var mb := o.g("props")
	mat(mb, c, 0.65, 0.35)
	mb.box(p + Vector3(0, 1.3, 0), Vector3(2.44, 2.6, length), yaw_basis(yaw))


## Traffic signals for every approach of a signalised grid intersection.
static func signals(o: ChunkBuilder.Out, cb: ChunkBuilder, n: int) -> void:
	var city := cb.city
	var np := city.node_pos[n]
	var y := CityData.BASE_H + CityData.CURB
	var mb := o.g("props")
	for e in city.node_edges[n]:
		var d := cb._edge_dir_from(n, e)
		var cls: int = city.edge_cls[e]
		var hw := CityStyle.road_half_width(cls)
		var trim := cb._trim(n, e)
		var f := -d
		var right := Vector2(-f.y, f.x)
		var p2 := Vector2(np.x, np.z) + d * (trim + 1.1) + right * (hw + 0.75)
		var base := Vector3(p2.x, y, p2.y)
		var axis := 0 if absf(d.y) > absf(d.x) else 1
		var r3 := Vector3(right.x, 0, right.y)
		var face := Vector3(d.x, 0, d.y)
		mat(mb, Color(0.2, 0.21, 0.2), 0.5, 0.6)
		mb.cylinder(base, 0.13, 6.4, 6, 0.1, true)
		var arm_len := hw * 0.85 + 0.8
		var arm_end := base - r3 * arm_len + Vector3(0, 6.1, 0)
		mb.beam(base + Vector3(0, 6.1, 0), arm_end, 0.14, 0.18)
		_signal_head(o, mb, arm_end + Vector3(0, -0.72, 0) + r3 * 0.6, face, r3, n, axis)
		_signal_head(o, mb, base + Vector3(0, 3.0, 0) - r3 * 0.28, face, r3, n, axis)
		# street name blade
		mat(mb, Color(0.1, 0.42, 0.22), 0.5, 0.2)
		mb.box(base - r3 * 1.6 + Vector3(0, 5.6, 0), Vector3(2.4, 0.3, 0.03), Basis(r3, Vector3.UP, face))
		o.cyl_col(base, 0.16, 6.4)


static func _signal_head(o: ChunkBuilder.Out, mb: MeshBuilder, c: Vector3, face: Vector3, right: Vector3, n: int, axis: int) -> void:
	var bs := Basis(right, Vector3.UP, face)
	mat(mb, Color(0.08, 0.09, 0.08), 0.5, 0.3)
	mb.box(c, Vector3(0.38, 1.05, 0.26), bs)
	mat(mb, Color(0.92, 0.78, 0.1), 0.6, 0.0)
	mb.box(c - face * 0.05, Vector3(0.56, 1.2, 0.04), bs)
	for k in 3:
		o.bulbs.append([c + face * 0.135 + Vector3(0, 0.33 - k * 0.33, 0), face, n, axis, k])


## Lamps along roads outside the city (one side, every ~45 m).
static func road_lamps(o: ChunkBuilder.Out, cb: ChunkBuilder, pp: PackedVector3Array, rr: PackedVector3Array, vv: PackedFloat32Array, hw: float) -> void:
	for k in pp.size():
		var v := vv[k]
		if k > 0 and int(vv[k - 1] / 45.0) != int(v / 45.0):
			var side := 1.0 if int(v / 45.0) % 2 == 0 else -1.0
			var r := rr[k] * side
			var base := pp[k] + r * (hw + 1.0) - Vector3(0, CityStyle.RC_LANES[0] * 0.0, 0)
			street_lamp(o, base, Vector2(-r.x, -r.z), 7.2, 1.6, pp[k].y)


## Furniture at pedestrian activity spots (benches, bus stops, cafe tables, beach towels).
static func spots(o: ChunkBuilder.Out, cb: ChunkBuilder) -> void:
	if o.lod != 0:
		return
	var city := cb.city
	var rng := RandomNumberGenerator.new()
	rng.seed = o.c.x * 7349 + o.c.y * 1931
	for si in city.chunk_spots.get(o.c, PackedInt32Array()):
		var sp: Dictionary = city.spots[si]
		var p: Vector3 = sp["pos"]
		var yaw: float = sp.get("yaw", 0.0)
		match sp["type"]:
			"bench":
				bench(o, p, yaw)
			"busstop":
				bus_stop(o, p, yaw)
			"cafe":
				cafe_table(o, p, yaw, rng)
			"beach":
				var c: Color = [Color(0.9, 0.3, 0.3), Color(0.2, 0.5, 0.8), Color(0.95, 0.8, 0.2), Color(0.3, 0.7, 0.5), Color(0.9, 0.9, 0.9)][rng.randi() % 5]
				towel(o, p, yaw, c)
				if rng.randf() < 0.5:
					umbrella(o, p + Vector3(1.0, 0, 0.4), c, 2.2, 1.3)
				elif rng.randf() < 0.5:
					lounger(o, p + Vector3(1.4, 0, 0), yaw, Color(0.95, 0.95, 0.95))
