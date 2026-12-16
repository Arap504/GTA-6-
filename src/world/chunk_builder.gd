class_name ChunkBuilder
extends RefCounted
## Builds the render meshes and collision data of one 128 m chunk.
## LOD0 = full detail near the player; LOD1 = simplified far representation that is
## merged into 512 m super-chunk meshes (hidden per chunk through the near_mask texture).
## Thread-safe: only reads CityData and the data prepared in _init().

const K := CityStyle.K
const F := CityStyle.F
const GL := CityStyle.GL
const RC := CityStyle.RC
const D := CityStyle.D
const CELLS := 16
const FLAT_KEYS := ["ground", "road", "lightpool", "lightpool_always", "wetrefl", "neonglow"]
const SOLID_KEYS := ["building", "props", "foliage", "signs", "ads"]
const FAR_KEYS := ["ground", "road", "building", "props", "foliage", "ads"]
# metres per texture repeat for each ground layer
const GL_SCALE := [4.0, 5.0, 6.0, 4.0, 3.0, 2.5, 6.0, 4.0, 3.0, 3.0]
const VIS_LOWER := 0.3   # visual terrain is lowered under road corridors (no z-fighting)


class Out:
	extends RefCounted
	var c := Vector2i.ZERO
	var lod := 0
	var mb := {}
	var boxes: Array = []      # [Transform3D, Vector3 half extents]
	var cyls: Array = []       # [Vector3 base, float radius, float height]
	var heights := PackedFloat32Array()
	var tri_faces := PackedVector3Array()
	var bulbs: Array = []      # [Vector3 pos, Vector3 facing, int node, int axis, int lamp]
	var lamps := PackedVector3Array()
	var mesh_flat: ArrayMesh = null
	var mesh_solid: ArrayMesh = null
	var crect := Rect2()
	var density := 1.0
	var detail := 1

	func g(key: String) -> MeshBuilder:
		return mb[key]

	func has_p(p: Vector2) -> bool:
		return p.x >= crect.position.x and p.x < crect.end.x and p.y >= crect.position.y and p.y < crect.end.y

	func box_col(center: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
		if lod == 0:
			boxes.append([Transform3D(basis, center), size * 0.5])

	func cyl_col(base: Vector3, r: float, h: float) -> void:
		if lod == 0:
			cyls.append([base, r, h])


var city: CityData
var ux0 := 0.0
var ux1 := 0.0
var uz0 := 0.0
var uz1 := 0.0
var skip_rects: Array[Rect2] = []
var paved: Array = []          # [Rect2, int layer, float y, String kind]
var verge_rects: Array[Rect2] = []
var curbs: Array = []          # [Vector2 a, Vector2 b, Vector2 outward, float y_low]
var pieces := {}               # Vector2i -> Array[Dictionary]
var segs := {}                 # Vector2i -> Array [Vector2 a, Vector2 b, float clearance]
var trim_hx := PackedFloat32Array()
var trim_hz := PackedFloat32Array()
var patch_nodes := {}          # node -> true (non-grid junctions that need an asphalt patch)
var mast := Vector3.ZERO       # radio mast on the Monte Alba summit
var density := 1.0             # vegetation density multiplier (graphics preset)
var detail := 1                # 0 LOW .. 3 ULTRA


func _init(p_city: CityData) -> void:
	city = p_city
	_prep_areas()
	_prep_roads()
	var best := -1e9
	for j in range(-12, 13):
		for i in range(-16, 17):
			var x := CityData.TUNNEL_X + i * 8.0
			var z := (CityData.TUNNEL_Z_S + CityData.TUNNEL_Z_N) * 0.5 + j * 8.0
			var h := city.height_at(x, z)
			if h > best:
				best = h
				mast = Vector3(x, h, z)


static func align_down(v: float) -> float:
	return floor((v + CityData.WORLD_HALF) / CityData.CELL) * CityData.CELL - CityData.WORLD_HALF


static func align_up(v: float) -> float:
	return ceil((v + CityData.WORLD_HALF) / CityData.CELL) * CityData.CELL - CityData.WORLD_HALF


static func chunk_rect(c: Vector2i) -> Rect2:
	return Rect2(CityData.chunk_origin(c), Vector2(CityData.CHUNK, CityData.CHUNK))


# ---------------------------------------------------------------- preparation
func _prep_areas() -> void:
	ux0 = align_down(city.urban_x0)
	ux1 = align_up(city.urban_x1)
	uz0 = align_down(city.urban_z0)
	uz1 = align_up(city.urban_z1)
	skip_rects.append(Rect2(ux0, uz0, ux1 - ux0, uz1 - uz0))
	# harbour apron between the grid and the quay wall
	paved.append([Rect2(ux1, uz0, CityData.QUAY_X - ux1, 640.0 - uz0), GL.CONCRETE, CityData.BASE_H, "apron"])
	skip_rects.append(Rect2(ux1, uz0, 1264.0 - ux1, 640.0 - uz0))
	# beach boardwalk
	paved.append([Rect2(-1200.0, uz1, 2320.0, 8.0), GL.WOOD, CityData.BASE_H + CityData.CURB, "boardwalk"])
	skip_rects.append(Rect2(-1200.0, uz1, 2320.0, 8.0))
	# airport: runway, apron, terminal parking (every skip rect lies on the 8 m terrain grid:
	# a cell is either drawn whole or left to the paved surface, so no strip is left bare)
	paved.append([Rect2(1840.0, 600.0, 48.0, 704.0), -1, CityData.BASE_H, "runway"])
	skip_rects.append(Rect2(1840.0, 600.0, 48.0, 704.0))
	paved.append([Rect2(1712.0, 800.0, 128.0, 160.0), GL.CONCRETE, CityData.BASE_H, "apron_air"])
	skip_rects.append(Rect2(1712.0, 800.0, 128.0, 160.0))
	paved.append([Rect2(1568.0, 816.0, 40.0, 128.0), -2, CityData.BASE_H, "parking"])
	skip_rects.append(Rect2(1568.0, 816.0, 40.0, 128.0))
	for r in skip_rects:
		assert(align_down(r.position.x) == r.position.x and align_down(r.position.y) == r.position.y
			and align_down(r.end.x) == r.end.x and align_down(r.end.y) == r.end.y, "skip rect off the terrain grid: %s" % r)

	# outer sidewalks ("verges") around the street grid, with gaps for roads leaving the grid
	var ns := city.streets.size()
	var na := city.avenues.size()
	var z_n := city.streets[0] - CityStyle.road_half_width(city.street_cls[0])
	var z_s := city.streets[ns - 1] + CityStyle.road_half_width(city.street_cls[ns - 1])
	var x_w := city.avenues[0] - CityStyle.road_half_width(city.avenue_cls[0])
	var x_e := city.avenues[na - 1] + CityStyle.road_half_width(city.avenue_cls[na - 1])
	var gaps_n: Array = []
	var gaps_s: Array = []
	var gaps_w: Array = []
	var gaps_e: Array = []
	for e in city.edge_pts.size():
		var cls: int = city.edge_cls[e]
		if cls != RC.HILL and cls != RC.BRIDGE and cls != RC.SERVICE:
			continue
		for end in 2:
			var n: int = city.edge_a[e] if end == 0 else city.edge_b[e]
			if city.node_grid[n] == 0:
				continue
			var d := _edge_dir_from(n, e)
			var hw := CityStyle.road_half_width(cls)
			var p := city.node_pos[n]
			if absf(d.y) > absf(d.x):
				if d.y < 0.0:
					gaps_n.append(Vector2(p.x - hw, p.x + hw))
				else:
					gaps_s.append(Vector2(p.x - hw, p.x + hw))
			else:
				if d.x < 0.0:
					gaps_w.append(Vector2(p.z - hw, p.z + hw))
				else:
					gaps_e.append(Vector2(p.z - hw, p.z + hw))
	var low := CityData.BASE_H - 0.6
	# north / south strips span the full width (corners included)
	for r in _split_range(ux0, ux1, gaps_n):
		verge_rects.append(Rect2(r.x, uz0, r.y - r.x, z_n - uz0))
		curbs.append([Vector2(r.x, uz0), Vector2(r.y, uz0), Vector2(0, -1), low])
	for r in _split_range(x_w, x_e, gaps_n):
		curbs.append([Vector2(r.x, z_n), Vector2(r.y, z_n), Vector2(0, 1), CityData.BASE_H])
	for r in _split_range(ux0, ux1, gaps_s):
		verge_rects.append(Rect2(r.x, z_s, r.y - r.x, uz1 - z_s))
		# no outer curb where the boardwalk continues the pavement
		for r2 in _split_range(r.x, r.y, [Vector2(-1200.0, 1120.0)]):
			curbs.append([Vector2(r2.x, uz1), Vector2(r2.y, uz1), Vector2(0, 1), low])
	for r in _split_range(x_w, x_e, gaps_s):
		curbs.append([Vector2(r.x, z_s), Vector2(r.y, z_s), Vector2(0, -1), CityData.BASE_H])
	for r in _split_range(z_n, z_s, gaps_w):
		verge_rects.append(Rect2(ux0, r.x, x_w - ux0, r.y - r.x))
		curbs.append([Vector2(ux0, r.x), Vector2(ux0, r.y), Vector2(-1, 0), low])
		curbs.append([Vector2(x_w, r.x), Vector2(x_w, r.y), Vector2(1, 0), CityData.BASE_H])
	for r in _split_range(z_n, z_s, gaps_e):
		verge_rects.append(Rect2(x_e, r.x, ux1 - x_e, r.y - r.x))
		curbs.append([Vector2(x_e, r.x), Vector2(x_e, r.y), Vector2(-1, 0), CityData.BASE_H])
		curbs.append([Vector2(ux1, r.x), Vector2(ux1, r.y), Vector2(1, 0), low])
	# gap side faces
	for gp in gaps_n:
		curbs.append([Vector2(gp.x, uz0), Vector2(gp.x, z_n), Vector2(1, 0), CityData.BASE_H])
		curbs.append([Vector2(gp.y, uz0), Vector2(gp.y, z_n), Vector2(-1, 0), CityData.BASE_H])
	for gp in gaps_s:
		curbs.append([Vector2(gp.x, z_s), Vector2(gp.x, uz1), Vector2(1, 0), CityData.BASE_H])
		curbs.append([Vector2(gp.y, z_s), Vector2(gp.y, uz1), Vector2(-1, 0), CityData.BASE_H])
	for gp in gaps_w:
		curbs.append([Vector2(ux0, gp.x), Vector2(x_w, gp.x), Vector2(0, 1), CityData.BASE_H])
		curbs.append([Vector2(ux0, gp.y), Vector2(x_w, gp.y), Vector2(0, -1), CityData.BASE_H])
	for gp in gaps_e:
		curbs.append([Vector2(x_e, gp.x), Vector2(ux1, gp.x), Vector2(0, 1), CityData.BASE_H])
		curbs.append([Vector2(x_e, gp.y), Vector2(ux1, gp.y), Vector2(0, -1), CityData.BASE_H])


## Splits [a, b] by the gap intervals, returning the remaining sub-ranges.
static func _split_range(a: float, b: float, gaps: Array) -> Array[Vector2]:
	var out: Array[Vector2] = [Vector2(a, b)]
	for gp in gaps:
		var g: Vector2 = gp
		var nxt: Array[Vector2] = []
		for r in out:
			if g.y <= r.x or g.x >= r.y:
				nxt.append(r)
				continue
			if g.x > r.x:
				nxt.append(Vector2(r.x, g.x))
			if g.y < r.y:
				nxt.append(Vector2(g.y, r.y))
		out = nxt
	return out


func _edge_dir_from(n: int, e: int) -> Vector2:
	var pts: PackedVector3Array = city.edge_pts[e]
	var other := pts[1] if city.edge_a[e] == n else pts[pts.size() - 2]
	var d := Vector2(other.x - city.node_pos[n].x, other.z - city.node_pos[n].z)
	return d.normalized() if d.length() > 0.001 else Vector2(1, 0)


func _trim(n: int, e: int) -> float:
	var d := _edge_dir_from(n, e)
	return trim_hx[n] if absf(d.x) > absf(d.y) else trim_hz[n]


func _prep_roads() -> void:
	var nn := city.node_pos.size()
	trim_hx.resize(nn)
	trim_hz.resize(nn)
	for n in nn:
		if city.node_grid[n] == 1:
			trim_hx[n] = city.node_hx[n]
			trim_hz[n] = city.node_hz[n]
			continue
		var es: PackedInt32Array = city.node_edges[n]
		if es.size() < 2:
			continue
		var bend := false
		var d0 := _edge_dir_from(n, es[0])
		for k in range(1, es.size()):
			if d0.dot(_edge_dir_from(n, es[k])) > -0.9:
				bend = true
		if not bend:
			continue
		var hx := 0.0
		var hz := 0.0
		for e in es:
			var d := _edge_dir_from(n, e)
			var hw := CityStyle.road_half_width(city.edge_cls[e])
			if absf(d.x) > absf(d.y):
				hz = maxf(hz, hw)
			else:
				hx = maxf(hx, hw)
		trim_hx[n] = hx
		trim_hz[n] = hz
		patch_nodes[n] = true
	for e in city.edge_pts.size():
		_split_edge(e)
		var pts: PackedVector3Array = city.edge_pts[e]
		var clr: float = CityStyle.road_half_width(city.edge_cls[e]) + CityStyle.RC_SIDEWALK[city.edge_cls[e]] + 3.0
		for k in pts.size() - 1:
			_add_seg(Vector2(pts[k].x, pts[k].z), Vector2(pts[k + 1].x, pts[k + 1].z), clr)
	for dw in city.driveways:
		_add_seg(Vector2(dw[0].x, dw[0].z), Vector2(dw[1].x, dw[1].z), 4.5)


func _add_seg(a: Vector2, b: Vector2, clr: float) -> void:
	var c0 := CityData.chunk_of(minf(a.x, b.x) - clr, minf(a.y, b.y) - clr)
	var c1 := CityData.chunk_of(maxf(a.x, b.x) + clr, maxf(a.y, b.y) + clr)
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var key := Vector2i(cx, cz)
			if not segs.has(key):
				segs[key] = []
			segs[key].append([a, b, clr])


static func _poly_at(pts: PackedVector3Array, dist: PackedFloat32Array, s: float) -> Vector3:
	var n := pts.size()
	if s <= 0.0:
		return pts[0]
	for k in range(1, n):
		if dist[k] >= s:
			var t := (s - dist[k - 1]) / maxf(dist[k] - dist[k - 1], 0.0001)
			return pts[k - 1].lerp(pts[k], t)
	return pts[n - 1]


static func _tangent_at(pts: PackedVector3Array, dist: PackedFloat32Array, s: float) -> Vector3:
	var n := pts.size()
	for k in range(1, n):
		if dist[k] >= s - 0.001:
			var t := (pts[k] - pts[k - 1]).normalized()
			if absf(dist[k] - s) < 0.01 and k < n - 1:
				t = (t + (pts[k + 1] - pts[k]).normalized()).normalized()
			elif absf(dist[k - 1] - s) < 0.01 and k > 1:
				t = (t + (pts[k - 1] - pts[k - 2]).normalized()).normalized()
			return t
	return (pts[n - 1] - pts[n - 2]).normalized()


func _split_edge(e: int) -> void:
	var pts: PackedVector3Array = city.edge_pts[e]
	var n := pts.size()
	var dist := PackedFloat32Array()
	dist.resize(n)
	for k in range(1, n):
		dist[k] = dist[k - 1] + pts[k].distance_to(pts[k - 1])
	var total := dist[n - 1]
	var a: int = city.edge_a[e]
	var b: int = city.edge_b[e]
	var s0 := _trim(a, e)
	var s1 := total - _trim(b, e)
	if s1 - s0 < 1.0:
		return
	var za: bool = city.node_signal[a] == 1 and s1 - s0 > 14.0
	var zb: bool = city.node_signal[b] == 1 and s1 - s0 > 14.0
	var lo := s0 + (4.6 if za else 0.0)
	var hi := s1 - (4.6 if zb else 0.0)
	var spans: Array = []
	if za:
		spans.append([s0, lo, 0.25])
	var np := maxi(1, int(ceil((hi - lo) / 24.0)))
	for k in np:
		spans.append([lo + (hi - lo) * k / np, lo + (hi - lo) * (k + 1) / np, 0.0])
	if zb:
		spans.append([hi, s1, 0.75])
	var cls: int = city.edge_cls[e]
	for sp in spans:
		var sa: float = sp[0]
		var sb: float = sp[1]
		var mode: float = sp[2]
		var ss := PackedFloat32Array([sa])
		for k in n:
			if dist[k] > sa + 0.05 and dist[k] < sb - 0.05:
				ss.append(dist[k])
		ss.append(sb)
		var pp := PackedVector3Array()
		var rr := PackedVector3Array()
		var vv := PackedFloat32Array()
		for s in ss:
			pp.append(_poly_at(pts, dist, s))
			var t := _tangent_at(pts, dist, s)
			rr.append(Vector3(-t.z, 0, t.x).normalized())
			if mode == 0.25:
				vv.append(s - s0)
			elif mode == 0.75:
				vv.append(s1 - s)
			else:
				vv.append(s)
		var mid := _poly_at(pts, dist, (sa + sb) * 0.5)
		var key := CityData.chunk_of(mid.x, mid.z)
		if not pieces.has(key):
			pieces[key] = []
		pieces[key].append({"e": e, "cls": cls, "p": pp, "r": rr, "v": vv, "mode": mode})


# ---------------------------------------------------------------------- build
func new_builders(custom0: bool) -> Dictionary:
	var d := {}
	for k in FLAT_KEYS + SOLID_KEYS:
		var m := MeshBuilder.new(custom0)
		if k == "props":
			m.uv_lock = true
		d[k] = m
	return d


func build(c: Vector2i, lod: int, shared := {}) -> Out:
	var o := Out.new()
	o.c = c
	o.lod = lod
	o.crect = chunk_rect(c)
	o.density = density
	o.detail = detail
	o.mb = new_builders(false) if shared.is_empty() else shared
	for k in o.mb:
		(o.mb[k] as MeshBuilder).cur_c0 = c
	var mask := _skip_mask(c)
	_terrain(o, mask)
	_areas(o)
	_blocks(o)
	_roads(o)
	for id in city.chunk_buildings.get(c, PackedInt32Array()):
		BuildingGen.build(o, self, city.buildings[id])
	NatureGen.scatter(o, self, mask)
	PropGen.spots(o, self)
	LandmarkGen.build(o, self)
	if shared.is_empty():
		commit(o)
	return o


func commit(o: Out) -> void:
	var flat := ArrayMesh.new()
	for k in FLAT_KEYS:
		o.g(k).commit(flat, mat_for(k, false))
	var solid := ArrayMesh.new()
	for k in SOLID_KEYS:
		o.g(k).commit(solid, mat_for(k, false))
	o.mesh_flat = flat if flat.get_surface_count() > 0 else null
	o.mesh_solid = solid if solid.get_surface_count() > 0 else null


static func mat_for(key: String, far: bool) -> Material:
	match key:
		"ground":
			return Mats.ground_far if far else Mats.ground
		"road":
			return Mats.road_far if far else Mats.road
		"building":
			return Mats.building_far if far else Mats.building
		"props":
			return Mats.props_far if far else Mats.props
		"foliage":
			return Mats.foliage_far if far else Mats.foliage
		"signs":
			return Mats.signs
		"ads":
			return Mats.ads_far if far else Mats.ads
		"neonglow":
			return Mats.neonglow
		"lightpool":
			return Mats.lightpool
		"lightpool_always":
			return Mats.lightpool_always
		"wetrefl":
			return Mats.wetrefl
	return null


## Far LOD for a 4x4 block of chunks (one mesh, per-chunk hiding via CUSTOM0).
func build_far(sc: Vector2i) -> ArrayMesh:
	var shared := new_builders(true)
	for dz in 4:
		for dx in 4:
			var c := Vector2i(sc.x * 4 + dx, sc.y * 4 + dz)
			if c.x < CityData.CHUNKS and c.y < CityData.CHUNKS:
				build(c, 1, shared)
	var mesh := ArrayMesh.new()
	for k in FAR_KEYS:
		(shared[k] as MeshBuilder).commit(mesh, mat_for(k, true))
	return mesh if mesh.get_surface_count() > 0 else null


# -------------------------------------------------------------------- terrain
func _skip_mask(c: Vector2i) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(CELLS * CELLS)
	m.fill(0)
	var cr := chunk_rect(c)
	for r in skip_rects:
		if not r.intersects(cr):
			continue
		var a := r.intersection(cr)
		var ci0 := int(round((a.position.x - cr.position.x) / CityData.CELL))
		var ci1 := int(round((a.end.x - cr.position.x) / CityData.CELL))
		var cj0 := int(round((a.position.y - cr.position.y) / CityData.CELL))
		var cj1 := int(round((a.end.y - cr.position.y) / CityData.CELL))
		for cj in range(cj0, cj1):
			for ci in range(ci0, ci1):
				m[cj * CELLS + ci] = 1
	var i0 := c.x * CELLS
	var j0 := c.y * CELLS
	for cj in CELLS:
		for ci in CELLS:
			if city.hm_hole[(j0 + cj) * (CityData.HM_N - 1) + i0 + ci] == 1:
				m[cj * CELLS + ci] = 2
	return m


func vis_h(gi: int, gj: int) -> float:
	var k := gj * CityData.HM_N + gi
	return city.hm[k] - (VIS_LOWER if city.hm_core[k] == 1 else 0.0)


func _terrain(o: Out, mask: PackedByteArray) -> void:
	var c := o.c
	var i0 := c.x * CELLS
	var j0 := c.y * CELLS
	var nhm := CityData.HM_N
	if o.lod == 0:
		var holes := false
		for k in mask:
			if k == 2:
				holes = true
				break
		if holes:
			for cj in CELLS:
				for ci in CELLS:
					if mask[cj * CELLS + ci] == 2:
						continue
					var p00 := _hp(i0 + ci, j0 + cj)
					var p10 := _hp(i0 + ci + 1, j0 + cj)
					var p11 := _hp(i0 + ci + 1, j0 + cj + 1)
					var p01 := _hp(i0 + ci, j0 + cj + 1)
					o.tri_faces.append_array(PackedVector3Array([p00, p10, p11, p00, p11, p01]))
		else:
			o.heights.resize(17 * 17)
			for j in 17:
				for i in 17:
					o.heights[j * 17 + i] = city.hm[(j0 + j) * nhm + i0 + i]
	var mb := o.g("ground")
	mb.cur_uv2 = Vector2(-1, 0)
	var vmap := {}
	var nstep := 1 if o.lod == 0 else 2
	if o.lod == 0:
		for cj in CELLS:
			for ci in CELLS:
				if mask[cj * CELLS + ci] != 0:
					continue
				_tcell(o, mb, vmap, i0 + ci, j0 + cj, 1, nstep)
	else:
		for cj in range(0, CELLS, 2):
			for ci in range(0, CELLS, 2):
				var m0 := mask[cj * CELLS + ci]
				var m1 := mask[cj * CELLS + ci + 1]
				var m2 := mask[(cj + 1) * CELLS + ci]
				var m3 := mask[(cj + 1) * CELLS + ci + 1]
				if m0 == 0 and m1 == 0 and m2 == 0 and m3 == 0:
					_tcell(o, mb, vmap, i0 + ci, j0 + cj, 2, nstep)
				else:
					for d in 4:
						var sci := ci + (d % 2)
						var scj := cj + (d / 2)
						if mask[scj * CELLS + sci] == 0:
							_tcell(o, mb, vmap, i0 + sci, j0 + scj, 1, nstep)
	# skirts along the chunk border (hide cracks between LOD0 and LOD1 neighbours)
	var depth := 3.0 if o.lod == 0 else 7.0
	var st := 1 if o.lod == 0 else 2
	for k in range(0, CELLS, st):
		# north edge (j = j0), cells (k, 0)
		if _cell_drawn(mask, k, 0, st):
			_skirt(o, mb, vmap, i0 + k, j0, i0 + k + st, j0, Vector3(0, 0, -1), depth, nstep)
		if _cell_drawn(mask, k, CELLS - st, st):
			_skirt(o, mb, vmap, i0 + k, j0 + CELLS, i0 + k + st, j0 + CELLS, Vector3(0, 0, 1), depth, nstep)
		if _cell_drawn(mask, 0, k, st):
			_skirt(o, mb, vmap, i0, j0 + k, i0, j0 + k + st, Vector3(-1, 0, 0), depth, nstep)
		if _cell_drawn(mask, CELLS - st, k, st):
			_skirt(o, mb, vmap, i0 + CELLS, j0 + k, i0 + CELLS, j0 + k + st, Vector3(1, 0, 0), depth, nstep)
	mb.cur_col = Color.WHITE
	mb.cur_uv2 = Vector2.ZERO


func _cell_drawn(mask: PackedByteArray, ci: int, cj: int, st: int) -> bool:
	for dj in st:
		for di in st:
			if mask[(cj + dj) * CELLS + ci + di] != 0:
				return false
	return true


func _hp(gi: int, gj: int) -> Vector3:
	return Vector3(-CityData.WORLD_HALF + gi * CityData.CELL, city.hm[gj * CityData.HM_N + gi], -CityData.WORLD_HALF + gj * CityData.CELL)


func _tvert(o: Out, mb: MeshBuilder, vmap: Dictionary, gi: int, gj: int, nstep: int) -> int:
	var key := gj * 1024 + gi
	if vmap.has(key):
		return vmap[key]
	var h := vis_h(gi, gj)
	var x := -CityData.WORLD_HALF + gi * CityData.CELL
	var z := -CityData.WORLD_HALF + gj * CityData.CELL
	var gl := clampi(gi - nstep, 0, CityData.HM_N - 1)
	var gr := clampi(gi + nstep, 0, CityData.HM_N - 1)
	var gu := clampi(gj - nstep, 0, CityData.HM_N - 1)
	var gd := clampi(gj + nstep, 0, CityData.HM_N - 1)
	var dx := (city.hm[gj * CityData.HM_N + gr] - city.hm[gj * CityData.HM_N + gl]) / ((gr - gl) * CityData.CELL)
	var dz := (city.hm[gd * CityData.HM_N + gi] - city.hm[gu * CityData.HM_N + gi]) / ((gd - gu) * CityData.CELL)
	var nrm := Vector3(-dx, 1.0, -dz).normalized()
	mb.cur_col = splat(x, z, h, nrm.y, city.hm_core[gj * CityData.HM_N + gi] == 1)
	var id := mb.vert(Vector3(x, h, z), nrm, Vector2.ZERO)
	vmap[key] = id
	return id


func _tcell(o: Out, mb: MeshBuilder, vmap: Dictionary, gi: int, gj: int, s: int, nstep: int) -> void:
	# skip cells that are entirely under water (the opaque water surface hides them)
	if vis_h(gi, gj) < -0.35 and vis_h(gi + s, gj) < -0.35 and vis_h(gi, gj + s) < -0.35 and vis_h(gi + s, gj + s) < -0.35:
		return
	var a := _tvert(o, mb, vmap, gi, gj, nstep)
	var b := _tvert(o, mb, vmap, gi + s, gj, nstep)
	var cc := _tvert(o, mb, vmap, gi + s, gj + s, nstep)
	var d := _tvert(o, mb, vmap, gi, gj + s, nstep)
	mb.tri_idx(a, b, cc, Vector3.UP)
	mb.tri_idx(a, cc, d, Vector3.UP)


func _skirt(o: Out, mb: MeshBuilder, vmap: Dictionary, gi0: int, gj0: int, gi1: int, gj1: int, out: Vector3, depth: float, nstep: int) -> void:
	var ia := _tvert(o, mb, vmap, gi0, gj0, nstep)
	var ib := _tvert(o, mb, vmap, gi1, gj1, nstep)
	var pa := mb.v[ia]
	var pb := mb.v[ib]
	if pa.y < -0.35 and pb.y < -0.35:
		return
	mb.cur_col = mb.col[ia]
	mb.quad(pa, pb, pb - Vector3(0, depth, 0), pa - Vector3(0, depth, 0), out, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)


## Terrain splat weights: r grass, g sand, b rock, a dirt.
func splat(x: float, z: float, h: float, ny: float, core: bool) -> Color:
	var nz := city.noise2.get_noise_2d(x * 1.9, z * 1.9)
	var sand := clampf((2.3 + nz * 0.7 - h) / 0.9, 0.0, 1.0)
	if z > 712.0 and z < 980.0 and x > -1750.0 and x < 1300.0:
		sand = maxf(sand, smoothstep(732.0, 752.0, z))
	elif z > 980.0 and x < -150.0:
		# Cypress Keys: grass and swamp mud, a thin sandy rim at the water
		sand = clampf((0.75 + nz * 0.4 - h) / 0.5, 0.0, 1.0)
	if x > 1460.0 and z > 480.0:
		sand = clampf((1.6 + nz * 0.5 - h) / 0.8, 0.0, 1.0)
	var rock := smoothstep(0.86, 0.72, ny) + smoothstep(105.0, 150.0, h) * 0.7
	var dirt := clampf(nz * 1.4 - 0.25, 0.0, 0.6)
	if x < -300.0 and z < -735.0:
		dirt += 0.25
	if z > 980.0 and x < -150.0:
		dirt += 0.3 * (1.0 - smoothstep(1.2, 2.2, h))
	if z < -1880.0 and x > -1520.0 and x < 1500.0:
		dirt += 0.35  # Valle Dorado: dry golden fields
	if core:
		dirt += 0.8
	rock = clampf(rock, 0.0, 1.0) * (1.0 - sand)
	dirt *= (1.0 - sand) * (1.0 - rock)
	var grass := maxf(0.0, 1.0 - sand - rock - dirt * 0.6)
	var t := grass + sand + rock + dirt
	return Color(grass / t, sand / t, rock / t, dirt / t)


# ---------------------------------------------------------------------- areas
func _flat_layer(mb: MeshBuilder, r: Rect2, y: float, layer: int, tint := Color.WHITE) -> void:
	mb.cur_uv2 = Vector2(layer, 0)
	mb.cur_col = tint
	mb.flat(r.position.x, r.position.y, r.end.x, r.end.y, y, GL_SCALE[layer])


func _curb(o: Out, a: Vector2, b: Vector2, out: Vector2, y0: float, y1: float) -> void:
	# clip the segment to the chunk (half-open on the far side)
	var cr := o.crect
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y))
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
	if a.x == b.x:
		if a.x < cr.position.x or a.x >= cr.end.x:
			return
		lo.y = maxf(lo.y, cr.position.y)
		hi.y = minf(hi.y, cr.end.y)
		if hi.y - lo.y < 0.01:
			return
		lo.x = a.x
		hi.x = a.x
	else:
		if a.y < cr.position.y or a.y >= cr.end.y:
			return
		lo.x = maxf(lo.x, cr.position.x)
		hi.x = minf(hi.x, cr.end.x)
		if hi.x - lo.x < 0.01:
			return
		lo.y = a.y
		hi.y = a.y
	var mb := o.g("ground")
	mb.cur_uv2 = Vector2(GL.CONCRETE, 0)
	mb.cur_col = Color(0.92, 0.92, 0.9)
	mb.wall(lo, hi, y0, y1, Vector3(out.x, 0, out.y), 1.5)


func _areas(o: Out) -> void:
	var cr := o.crect
	var mb := o.g("ground")
	var y_walk := CityData.BASE_H + CityData.CURB
	for r in verge_rects:
		var a := r.intersection(cr)
		if not a.has_area():
			continue
		_flat_layer(mb, a, y_walk, GL.SIDEWALK)
		o.box_col(Vector3(a.get_center().x, y_walk - 0.6, a.get_center().y), Vector3(a.size.x, 1.2, a.size.y))
	if o.lod == 0:
		for cb in curbs:
			_curb(o, cb[0], cb[1], cb[2], cb[3], y_walk)
	for pv in paved:
		var r: Rect2 = pv[0]
		var a := r.intersection(cr)
		if not a.has_area():
			continue
		var layer: int = pv[1]
		var y: float = pv[2]
		var kind: String = pv[3]
		if layer >= 0:
			_flat_layer(mb, a, y, layer, Color(0.95, 0.95, 0.95) if kind != "boardwalk" else Color(0.9, 0.82, 0.72))
		else:
			var rb := o.g("road")
			if kind == "runway":
				rb.cur_uv2 = Vector2(r.size.x * 0.5, r.size.y)
				rb.cur_col = Color(0, 1, 0.5, 1)
				var cx := r.get_center().x
				rb.quad(Vector3(a.position.x, y, a.position.y), Vector3(a.end.x, y, a.position.y), Vector3(a.end.x, y, a.end.y), Vector3(a.position.x, y, a.end.y), Vector3.UP,
					Vector2(a.position.x - cx, a.position.y - r.position.y), Vector2(a.end.x - cx, a.position.y - r.position.y),
					Vector2(a.end.x - cx, a.end.y - r.position.y), Vector2(a.position.x - cx, a.end.y - r.position.y))
			else:
				rb.cur_uv2 = Vector2(1, 3)
				rb.cur_col = Color(0, 0, 1, 1)
				rb.flat(a.position.x, a.position.y, a.end.x, a.end.y, y)
		if kind == "boardwalk":
			o.box_col(Vector3(a.get_center().x, y - 0.6, a.get_center().y), Vector3(a.size.x, 1.2, a.size.y))
			if o.lod == 0:
				_curb(o, Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.end.y), Vector2(0, 1), y - 0.5, y)
		elif kind == "apron":
			o.box_col(Vector3(a.get_center().x, y - 1.0, a.get_center().y), Vector3(a.size.x, 2.0, a.size.y))


# --------------------------------------------------------------------- blocks
func _blocks(o: Out) -> void:
	var cr := o.crect
	var mb := o.g("ground")
	var y := CityData.BASE_H + CityData.CURB
	for bi in city.chunk_blocks.get(o.c, PackedInt32Array()):
		var b: CityData.Block = city.blocks[bi]
		var outer := Rect2(b.ox0, b.oz0, b.ox1 - b.ox0, b.oz1 - b.oz0)
		var oc := outer.intersection(cr)
		if not oc.has_area():
			continue
		if o.lod == 1:
			_flat_layer(mb, oc, y, GL.GRASS if b.kind == 1 else GL.SIDEWALK, Color(0.9, 0.9, 0.88))
			BlockGen.items(o, self, b)
			continue
		var parts := [Rect2(b.ox0, b.oz0, b.ox1 - b.ox0, b.z0 - b.oz0), Rect2(b.ox0, b.z1, b.ox1 - b.ox0, b.oz1 - b.z1),
			Rect2(b.ox0, b.z0, b.x0 - b.ox0, b.z1 - b.z0), Rect2(b.x1, b.z0, b.ox1 - b.x1, b.z1 - b.z0)]
		for p in parts:
			var pc: Rect2 = (p as Rect2).intersection(cr)
			if pc.has_area():
				_flat_layer(mb, pc, y, GL.SIDEWALK)
		BlockGen.lot(o, self, b, Rect2(b.x0, b.z0, b.x1 - b.x0, b.z1 - b.z0))
		_curb(o, Vector2(b.ox0, b.oz0), Vector2(b.ox1, b.oz0), Vector2(0, -1), CityData.BASE_H, y)
		_curb(o, Vector2(b.ox0, b.oz1), Vector2(b.ox1, b.oz1), Vector2(0, 1), CityData.BASE_H, y)
		_curb(o, Vector2(b.ox0, b.oz0), Vector2(b.ox0, b.oz1), Vector2(-1, 0), CityData.BASE_H, y)
		_curb(o, Vector2(b.ox1, b.oz0), Vector2(b.ox1, b.oz1), Vector2(1, 0), CityData.BASE_H, y)
		o.box_col(Vector3(oc.get_center().x, y - 0.6, oc.get_center().y), Vector3(oc.size.x, 1.2, oc.size.y))
		BlockGen.items(o, self, b)


# ---------------------------------------------------------------------- roads
func _roads(o: Out) -> void:
	var rb := o.g("road")
	for pc in pieces.get(o.c, []):
		_road_piece(o, rb, pc)
	# intersection squares and junction patches
	for n in city.chunk_nodes.get(o.c, PackedInt32Array()):
		var is_grid: bool = city.node_grid[n] == 1
		if not is_grid and not patch_nodes.has(n):
			continue
		var p := city.node_pos[n]
		var hx := trim_hx[n]
		var hz := trim_hz[n]
		rb.cur_uv2 = Vector2(1, 3)
		rb.cur_col = Color(0, 0, 1, 1)
		rb.quad(Vector3(p.x - hx, p.y, p.z - hz), Vector3(p.x + hx, p.y, p.z - hz), Vector3(p.x + hx, p.y, p.z + hz), Vector3(p.x - hx, p.y, p.z + hz), Vector3.UP,
			Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz))
		if o.lod == 0 and city.node_signal[n] == 1:
			PropGen.signals(o, self, n)


func _road_piece(o: Out, rb: MeshBuilder, pc: Dictionary) -> void:
	var cls: int = pc["cls"]
	var pp: PackedVector3Array = pc["p"]
	var rr: PackedVector3Array = pc["r"]
	var vv: PackedFloat32Array = pc["v"]
	var mode: float = pc["mode"]
	var hw := CityStyle.road_half_width(cls)
	var urban := cls <= RC.BOULEVARD
	var light := 0.42 if cls == RC.TUNNEL else 1.0
	if o.lod == 1:
		mode = 1.0
	rb.cur_uv2 = Vector2(CityStyle.RC_LANES[cls], CityStyle.RC_LANE_W[cls])
	rb.cur_col = Color(CityStyle.RC_MEDIAN[cls] / 10.0, 0.0 if urban else 1.0, mode, light)
	var n := pp.size()
	var base := rb.vcount()
	for k in n:
		var t := (pp[mini(k + 1, n - 1)] - pp[maxi(k - 1, 0)]).normalized()
		var nr := rr[k].cross(t).normalized()
		if nr.y < 0.0:
			nr = -nr
		rb.vert(pp[k] - rr[k] * hw, nr, Vector2(-hw, vv[k]))
		rb.vert(pp[k] + rr[k] * hw, nr, Vector2(hw, vv[k]))
	for k in n - 1:
		var i := base + k * 2
		rb.tri_idx(i, i + 1, i + 3, Vector3.UP)
		rb.tri_idx(i, i + 3, i + 2, Vector3.UP)
	# gravel shoulders on roads outside the city (they cover the lowered terrain edge)
	if not urban and cls != RC.BRIDGE and cls != RC.TUNNEL:
		var gb := o.g("ground")
		gb.cur_uv2 = Vector2(GL.DIRT, 0)
		gb.cur_col = Color(0.85, 0.82, 0.76)
		for side: float in [-1.0, 1.0]:
			var sbase := gb.vcount()
			for k in n:
				var e0 := pp[k] + rr[k] * hw * side
				var e1 := pp[k] + rr[k] * (hw + 1.7) * side - Vector3(0, VIS_LOWER + 0.08, 0)
				gb.vert(e0, Vector3.UP, Vector2(e0.x, e0.z) / 3.0)
				gb.vert(e1, Vector3.UP, Vector2(e1.x, e1.z) / 3.0)
			for k in n - 1:
				var i := sbase + k * 2
				gb.tri_idx(i, i + 1, i + 3, Vector3.UP)
				gb.tri_idx(i, i + 3, i + 2, Vector3.UP)
	if o.lod == 0 and cls != RC.TUNNEL and cls != RC.BRIDGE and not urban and mode == 0.0:
		PropGen.road_lamps(o, self, pp, rr, vv, hw)


## Clearance test used when scattering vegetation: true if p is clear of roads/driveways.
func clear_of_roads(c: Vector2i, p: Vector2, extra := 0.0) -> bool:
	for sg in segs.get(c, []):
		var a: Vector2 = sg[0]
		var b: Vector2 = sg[1]
		var r: float = sg[2] + extra
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		if (a + ab * t).distance_squared_to(p) < r * r:
			return false
	return true


func in_skip(p: Vector2) -> bool:
	for r in skip_rects:
		if r.has_point(p):
			return true
	return false


func clear_of_buildings(p: Vector2, margin: float) -> bool:
	var c := CityData.chunk_of(p.x, p.y)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for id in city.chunk_buildings.get(Vector2i(c.x + dx, c.y + dz), PackedInt32Array()):
				var bd: CityData.Building = city.buildings[id]
				var r := bd.aabb_xz().grow(margin + (10.0 if bd.kind == K.VILLA or bd.kind == K.GAS else 0.0))
				if r.has_point(p):
					return false
	return true
