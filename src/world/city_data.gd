class_name CityData
extends RefCounted
## Deterministic generator + container for the whole city of Solmare Bay.
## Generates coastline, terrain heightmap, road graph (grid, hill roads, bridge,
## tunnel), blocks, lots, buildings, points of interest and pedestrian spots.
## Pure data: no nodes are created here, so it can run on a worker thread.

const WORLD_HALF := 3072.0
const CELL := 8.0
const HM_N := 769
const CHUNK := 128.0
const CHUNKS := 48
const BASE_H := 3.0
const CURB := 0.15
const GRID_X0 := -1300.0
const GRID_X1 := 1180.0
const GRID_Z0 := -720.0
const GRID_Z1 := 700.0
const QUAY_X := 1262.0
const BRIDGE_X0 := 1180.0
const BRIDGE_X1 := 1560.0
const BRIDGE_Z := 700.0
const BRIDGE_TOP := 14.0
const TUNNEL_X := 296.0
const TUNNEL_Z_S := -1072.0
const TUNNEL_Z_N := -1264.0
const GEN_VERSION := 14
const PORTAL_H := 12.0
const KEYS_X := -880.0           # Keys Causeway: from the beach boulevard south to Cypress Keys
const KEYS_Z := 1120.0           # where the causeway lands on the keys
const VALLE_X := 350.0           # Valle Dorado: farm town in the golden valley north of the hills
const VALLE_Z := -2400.0
const VALLE_H := 12.0

const RC := CityStyle.RC
const K := CityStyle.K
const D := CityStyle.D
const F := CityStyle.F

class Building:
	extends RefCounted
	var id := 0
	var cx := 0.0
	var cz := 0.0
	var sx := 10.0
	var sz := 10.0
	var yaw := 0.0
	var base_y := 3.15
	var h := 10.0
	var style := 0
	var ground_style := -1
	var roof := 0          # 0 flat, 1 gable, 2 hip, 3 flat with penthouse/details
	var kind := 0
	var tiers := 1
	var shape := 0         # 0 box, 1 chamfered tower, 2 L-shape
	var seed := 0
	var name := ""
	var sign := -1
	var door := Vector3.ZERO
	var door_dir := Vector3.FORWARD
	var enterable := false
	var tint := Color.WHITE
	var district := 0
	var poi := ""
	var price := 0
	var prop_id := ""
	var floors := 1
	var neon := -1        # neon trim colour (CityStyle.NEON) or -1

	func aabb_xz() -> Rect2:
		var hx := sx * 0.5
		var hz := sz * 0.5
		if absf(sin(yaw)) > 0.01:
			var r := maxf(hx, hz) * 1.42
			return Rect2(cx - r, cz - r, r * 2, r * 2)
		return Rect2(cx - hx, cz - hz, sx, sz)

class Block:
	extends RefCounted
	var x0 := 0.0   # lot area (inside sidewalks)
	var z0 := 0.0
	var x1 := 0.0
	var z1 := 0.0
	var ox0 := 0.0  # outer area incl. sidewalks (curb line)
	var oz0 := 0.0
	var ox1 := 0.0
	var oz1 := 0.0
	var kind := 0   # 0 buildings, 1 park, 2 plaza, 3 parking lot, 4 yard, 5 special
	var district := 0
	var ground := CityStyle.GL.GRASS
	var special := ""
	var seed := 0

var seed := 1977
var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var noise2 := FastNoiseLite.new()

# heightmap
var hm := PackedFloat32Array()
var hm_hole := PackedByteArray()     # per cell (HM_N-1)^2
var hm_core := PackedByteArray()     # per vertex: 1 = under a stamped road corridor (visual terrain is lowered)
var driveways: Array[PackedVector3Array] = []
var urban_x0 := 0.0
var urban_x1 := 0.0
var urban_z0 := 0.0
var urban_z1 := 0.0

# road graph
var node_pos := PackedVector3Array()
var node_edges: Array[PackedInt32Array] = []
var node_signal := PackedByteArray()
var node_grid := PackedByteArray()
var node_hx := PackedFloat32Array()   # intersection half size along x
var node_hz := PackedFloat32Array()   # along z
var edge_a := PackedInt32Array()
var edge_b := PackedInt32Array()
var edge_cls := PackedByteArray()
var edge_pts: Array[PackedVector3Array] = []
var edge_name := PackedStringArray()
var avenues := PackedFloat32Array()
var streets := PackedFloat32Array()
var avenue_cls := PackedByteArray()
var street_cls := PackedByteArray()
var grid_node := {}    # Vector2i(ai, si) -> node id

var blocks: Array[Block] = []
var buildings: Array[Building] = []
var pois: Array[Dictionary] = []
var spots: Array[Dictionary] = []     # pedestrian activity spots {type,pos,yaw}
var specials := {}                    # name -> building id

var chunk_buildings := {}
var chunk_edges := {}
var chunk_nodes := {}
var chunk_blocks := {}
var chunk_spots := {}

var _avenue_names := ["Pacific", "Westbrook", "Laurel", "Cypress", "Mesa", "Granada", "Alameda", "Crown",
	"Liberty", "Union", "Market", "Mercado", "Sierra", "Vista", "Marina", "Harbor", "Coral", "Pier", "Dock", "Quay"]
var _street_names := ["Mesa Road", "Hillcrest", "Juniper", "Oakmont", "Aurora", "Pine", "Maple", "Central",
	"Sunset", "Bayview", "Palm", "Seaside", "Ocean"]


func generate(p_seed: int = 1977) -> void:
	seed = p_seed
	rng.seed = seed
	noise.seed = seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.0035
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise2.seed = seed + 7
	noise2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise2.frequency = 0.012
	noise2.fractal_octaves = 3
	_gen_grid()
	_gen_grid_roads()
	_gen_heightmap_base()
	_gen_special_roads()
	_gen_blocks()
	_gen_specials()
	_gen_buildings()
	_gen_airport_harbor()
	_gen_spots()
	_compute_intersections()
	_index_chunks()


# ------------------------------------------------------------------ helpers
static func chunk_of(x: float, z: float) -> Vector2i:
	return Vector2i(clampi(int(floor((x + WORLD_HALF) / CHUNK)), 0, CHUNKS - 1), clampi(int(floor((z + WORLD_HALF) / CHUNK)), 0, CHUNKS - 1))

static func chunk_origin(c: Vector2i) -> Vector2:
	return Vector2(-WORLD_HALF + c.x * CHUNK, -WORLD_HALF + c.y * CHUNK)

func district_at(x: float, z: float) -> int:
	if x > 1400.0 and z > 450.0 and z < 1450.0:
		return D.AIRPORT
	if z > 930.0 and x < -150.0 and _poly_sdf(x, z, _KEYS) > -60.0:
		return D.KEYS
	if land_sdf(x, z) < 0.0:
		return D.OCEAN
	if z < -1880.0 and x > -1520.0:
		return D.VALLE
	if z > 640.0:
		return D.BEACH
	if z < GRID_Z0 - 20.0:
		return D.PALM_MESA if x < -300.0 else D.NORTHWOOD
	if x > 950.0:
		return D.HARBOR
	if x < -300.0:
		return D.WESTBROOK
	if z < -150.0:
		return D.NORTHSIDE
	return D.DOWNTOWN if x < 450.0 else D.MIDTOWN

func hm_index(i: int, j: int) -> int:
	return clampi(j, 0, HM_N - 1) * HM_N + clampi(i, 0, HM_N - 1)

func height_at(x: float, z: float) -> float:
	var fx := (x + WORLD_HALF) / CELL
	var fz := (z + WORLD_HALF) / CELL
	var i := clampi(int(floor(fx)), 0, HM_N - 2)
	var j := clampi(int(floor(fz)), 0, HM_N - 2)
	var tx := clampf(fx - i, 0.0, 1.0)
	var tz := clampf(fz - j, 0.0, 1.0)
	var a := hm[j * HM_N + i]
	var b := hm[j * HM_N + i + 1]
	var c := hm[(j + 1) * HM_N + i]
	var d := hm[(j + 1) * HM_N + i + 1]
	# match the triangulation used by the terrain mesh (diagonal from (i,j) to (i+1,j+1))
	if tx >= tz:
		return a + (b - a) * tx + (d - b) * tz
	return a + (d - c) * tx + (c - a) * tz

func is_urban(x: float, z: float) -> bool:
	return x > urban_x0 and x < urban_x1 and z > urban_z0 and z < urban_z1

func bridge_height(x: float) -> float:
	var t := clampf((x - BRIDGE_X0) / (BRIDGE_X1 - BRIDGE_X0), 0.0, 1.0)
	var up := smoothstep(0.0, 0.33, t)
	var down := 1.0 - smoothstep(0.67, 1.0, t)
	return BASE_H + (BRIDGE_TOP - BASE_H) * minf(up, down)

func on_bridge(x: float, z: float) -> bool:
	return x > BRIDGE_X0 + 30.0 and x < BRIDGE_X1 - 30.0 and absf(z - BRIDGE_Z) < 9.0

## Surface height for walking/driving AI (roads, ground, bridge deck).
func surface_y(x: float, z: float) -> float:
	if on_bridge(x, z):
		return bridge_height(x)
	if is_urban(x, z):
		return BASE_H
	return maxf(height_at(x, z), -40.0)

# Signed distance to the land (positive inside land), coarse but smooth.
func land_sdf(x: float, z: float) -> float:
	var d := _poly_sdf(x, z, _MAINLAND)
	d = maxf(d, _poly_sdf(x, z, _ISLAND))
	d = maxf(d, _poly_sdf(x, z, _KEYS))
	d = maxf(d, _poly_sdf(x, z, _NORTH))
	d = maxf(d, 45.0 - Vector2(x + 1640.0, z + 1960.0).length())  # lighthouse islet (north-west)
	return d

const _MAINLAND := [Vector2(-1760, -1890), Vector2(1310, -1890), Vector2(1310, -790), Vector2(QUAY_X, -760),
	Vector2(QUAY_X, 640), Vector2(1225, 770), Vector2(1150, 868), Vector2(400, 858), Vector2(-500, 872),
	Vector2(-1300, 866), Vector2(-1620, 810), Vector2(-1770, 640), Vector2(-1790, -600)]
# Cypress Keys: low wetland island south-west of Marisol Beach (mangroves, cypress swamp, lagoons)
const _KEYS := [Vector2(-1660, 1110), Vector2(-1260, 1040), Vector2(-900, 1035), Vector2(-560, 1080),
	Vector2(-300, 1200), Vector2(-280, 1460), Vector2(-520, 1720), Vector2(-960, 1850), Vector2(-1380, 1800),
	Vector2(-1700, 1580), Vector2(-1790, 1320)]
# Valle Dorado and the Sierra: the wide country north of the hills, up to the north coast
const _NORTH := [Vector2(-1300, -1860), Vector2(-1460, -2250), Vector2(-1320, -2620), Vector2(-800, -2800),
	Vector2(100, -2850), Vector2(1000, -2830), Vector2(1800, -2680), Vector2(2350, -2300), Vector2(2450, -1800),
	Vector2(2200, -1350), Vector2(1700, -1150), Vector2(1330, -1250), Vector2(1250, -1860)]
const _ISLAND := [Vector2(1500, 520), Vector2(1990, 520), Vector2(2010, 1350), Vector2(1510, 1370), Vector2(1475, 900)]

static func _poly_sdf(x: float, z: float, poly: Array) -> float:
	var p := Vector2(x, z)
	var dmin := 1e20
	var inside := false
	var n := poly.size()
	var j := n - 1
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[j]
		var e := b - a
		var w := p - a
		var t := clampf(w.dot(e) / e.length_squared(), 0.0, 1.0)
		dmin = minf(dmin, (w - e * t).length_squared())
		if (a.y > z) != (b.y > z) and x < (b.x - a.x) * (z - a.y) / (b.y - a.y) + a.x:
			inside = not inside
		j = i
	var d := sqrt(dmin)
	return d if inside else -d

# ------------------------------------------------------------------ grid
func _gen_grid() -> void:
	avenues.clear()
	streets.clear()
	var x := GRID_X0
	while x < GRID_X1 - 60.0:
		avenues.append(x)
		var step := 140.0
		if x < -300.0:
			step = rng.randf_range(128.0, 150.0)
		elif x < 450.0:
			step = rng.randf_range(104.0, 118.0)
		elif x < 950.0:
			step = rng.randf_range(118.0, 136.0)
		else:
			step = rng.randf_range(150.0, 175.0)
		x += step
	if GRID_X1 - avenues[avenues.size() - 1] < 90.0:
		avenues.remove_at(avenues.size() - 1)
	avenues.append(GRID_X1)
	var z := GRID_Z0
	while z < GRID_Z1 - 60.0:
		streets.append(z)
		z += rng.randf_range(108.0, 132.0)
	if GRID_Z1 - streets[streets.size() - 1] < 85.0:
		streets.remove_at(streets.size() - 1)
	streets.append(GRID_Z1)
	# road classes: a few big avenues/streets
	avenue_cls.resize(avenues.size())
	for i in avenues.size():
		var ax := avenues[i]
		var c := RC.LOCAL
		if i == 0 or i == avenues.size() - 1 or i % 3 == 1:
			c = RC.AVENUE
		if absf(ax - 80.0) < 60.0:
			c = RC.BOULEVARD
		avenue_cls[i] = c
	street_cls.resize(streets.size())
	for j in streets.size():
		var c := RC.LOCAL
		if j == 0 or j % 3 == 2:
			c = RC.AVENUE
		if j == streets.size() - 1:
			c = RC.BOULEVARD
		street_cls[j] = c
	# make sure the tunnel avenue exists exactly at TUNNEL_X
	var best := 0
	for i in avenues.size():
		if absf(avenues[i] - TUNNEL_X) < absf(avenues[best] - TUNNEL_X):
			best = i
	avenues[best] = TUNNEL_X

func add_node(p: Vector3, grid: bool) -> int:
	node_pos.append(p)
	node_edges.append(PackedInt32Array())
	node_signal.append(0)
	node_grid.append(1 if grid else 0)
	node_hx.append(0.0)
	node_hz.append(0.0)
	return node_pos.size() - 1

func add_edge(a: int, b: int, cls: int, pts: PackedVector3Array, nm: String) -> int:
	var e := edge_a.size()
	edge_a.append(a)
	edge_b.append(b)
	edge_cls.append(cls)
	edge_pts.append(pts)
	edge_name.append(nm)
	node_edges[a].append(e)
	node_edges[b].append(e)
	return e

func _gen_grid_roads() -> void:
	for j in streets.size():
		for i in avenues.size():
			grid_node[Vector2i(i, j)] = add_node(Vector3(avenues[i], BASE_H, streets[j]), true)
	for j in streets.size():
		for i in avenues.size():
			var a: int = grid_node[Vector2i(i, j)]
			if i < avenues.size() - 1:
				var b: int = grid_node[Vector2i(i + 1, j)]
				add_edge(a, b, street_cls[j], PackedVector3Array([node_pos[a], node_pos[b]]), _street_names[j % _street_names.size()] + " " + CityStyle.RC_NAMES[street_cls[j]])
			if j < streets.size() - 1:
				var b2: int = grid_node[Vector2i(i, j + 1)]
				add_edge(a, b2, avenue_cls[i], PackedVector3Array([node_pos[a], node_pos[b2]]), _avenue_names[i % _avenue_names.size()] + " " + CityStyle.RC_NAMES[avenue_cls[i]])
	urban_x0 = GRID_X0 - road_outer(avenue_cls[0])
	urban_x1 = GRID_X1 + road_outer(avenue_cls[avenue_cls.size() - 1])
	urban_z0 = GRID_Z0 - road_outer(street_cls[0])
	urban_z1 = GRID_Z1 + road_outer(street_cls[street_cls.size() - 1])

func road_outer(cls: int) -> float:
	return CityStyle.road_half_width(cls) + CityStyle.RC_SIDEWALK[cls]

# ------------------------------------------------------------------ terrain
func _hills(x: float, z: float) -> float:
	if z > GRID_Z0 - 15.0:
		return 0.0
	var t := smoothstep(GRID_Z0 - 15.0, GRID_Z0 - 300.0, z)
	var n := noise.get_noise_2d(x, z) * 0.5 + 0.5
	if z > TUNNEL_Z_S:  # keep the tunnel approach valley gentle
		n *= 1.0 - 0.75 * exp(-pow((x - TUNNEL_X) / 160.0, 2.0))
	var h := t * (14.0 + n * n * 95.0)
	if x < -300.0:
		h = t * (22.0 + n * 70.0)  # Palm Mesa: rounder plateau hills
	# Monte Alba ridge (the tunnel goes through it)
	var rx := (x - TUNNEL_X) / 420.0
	var rz := (z - (TUNNEL_Z_S + TUNNEL_Z_N) * 0.5) / 95.0
	h += 105.0 * exp(-(rx * rx + rz * rz)) * smoothstep(GRID_Z0 - 120.0, GRID_Z0 - 330.0, z)
	# Valle Dorado: the hills roll down into a wide, gentle valley; the Sierra rises in the east
	var v := smoothstep(-1700.0, -2050.0, z)
	if v > 0.0:
		var hv := 7.0 + n * 22.0 + smoothstep(1500.0, 2200.0, x) * (30.0 + n * 70.0)
		h = lerpf(h, hv, v)
		# the town sits on a level shelf
		var dt := maxf(maxf(absf(x - VALLE_X) - 300.0, absf(z - VALLE_Z) - 210.0), 0.0)
		h = lerpf(h, VALLE_H - BASE_H, smoothstep(140.0, 0.0, dt) * v)
	return h

func _gen_heightmap_base() -> void:
	hm.resize(HM_N * HM_N)
	hm_hole.resize((HM_N - 1) * (HM_N - 1))
	hm_hole.fill(0)
	hm_core.resize(HM_N * HM_N)
	hm_core.fill(0)
	var cs := 32.0
	var cn := int(2.0 * WORLD_HALF / cs) + 1
	var sdf := PackedFloat32Array()
	sdf.resize(cn * cn)
	for j in cn:
		for i in cn:
			sdf[j * cn + i] = land_sdf(-WORLD_HALF + i * cs, -WORLD_HALF + j * cs)
	for j in HM_N:
		var z := -WORLD_HALF + j * CELL
		var fz := (z + WORLD_HALF) / cs
		var cj := mini(int(fz), cn - 2)
		var tz := fz - cj
		for i in HM_N:
			var x := -WORLD_HALF + i * CELL
			var h := BASE_H
			if not (x > urban_x0 + 40.0 and x < urban_x1 - 40.0 and z > urban_z0 + 40.0 and z < urban_z1 - 40.0):
				var fx := (x + WORLD_HALF) / cs
				var ci := mini(int(fx), cn - 2)
				var tx := fx - ci
				var d := lerpf(lerpf(sdf[cj * cn + ci], sdf[cj * cn + ci + 1], tx), lerpf(sdf[(cj + 1) * cn + ci], sdf[(cj + 1) * cn + ci + 1], tx), tz)
				var quay := x > 1150.0 and x < 1330.0 and z > -800.0 and z < 640.0
				if absf(d) < 140.0 and not quay:
					d += noise2.get_noise_2d(x, z) * 14.0
				if d < 0.0:
					if quay:
						h = -9.0
					else:
						h = maxf(-0.6 + d * 0.07, -22.0)
				else:
					if quay:
						h = BASE_H
					elif z > 930.0 and x < -150.0:
						# the keys: low, flat swamp ground broken by lagoons and channels
						h = lerpf(0.3, 1.7, smoothstep(0.0, 70.0, d))
						var wet := noise2.get_noise_2d(x * 0.6, z * 0.6) + noise.get_noise_2d(x * 2.0, z * 2.0) * 0.3
						if d > 45.0 and wet < -0.22:
							h = lerpf(h, -1.2, smoothstep(-0.22, -0.34, wet))
					else:
						h = lerpf(0.25, BASE_H, smoothstep(0.0, 130.0, d))
					h += _hills(x, z) * smoothstep(0.0, 90.0, d)
					if is_urban(x, z):
						h = BASE_H
			hm[j * HM_N + i] = h

## Stamp a road corridor into the heightmap. pts carry the road surface heights.
func _stamp_corridor(pts: PackedVector3Array, half_w: float, falloff: float, zmin := -1e9, zmax := 1e9) -> void:
	var w_buf := {}
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var minx := minf(a.x, b.x) - half_w - falloff
		var maxx := maxf(a.x, b.x) + half_w + falloff
		var minz := minf(a.z, b.z) - half_w - falloff
		var maxz := maxf(a.z, b.z) + half_w + falloff
		var i0 := int(floor((minx + WORLD_HALF) / CELL))
		var i1 := int(ceil((maxx + WORLD_HALF) / CELL))
		var j0 := int(floor((minz + WORLD_HALF) / CELL))
		var j1 := int(ceil((maxz + WORLD_HALF) / CELL))
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var l2 := maxf(ab.length_squared(), 0.001)
		for j in range(maxi(j0, 0), mini(j1, HM_N - 1) + 1):
			for i in range(maxi(i0, 0), mini(i1, HM_N - 1) + 1):
				var px := -WORLD_HALF + i * CELL
				var pz := -WORLD_HALF + j * CELL
				if pz < zmin - 0.01 or pz > zmax + 0.01:
					continue
				var ap := Vector2(px - a.x, pz - a.z)
				var t := clampf(ap.dot(ab) / l2, 0.0, 1.0)
				var dist := (ap - ab * t).length()
				var w := 1.0 - smoothstep(half_w + 1.5, half_w + falloff, dist)
				if w <= 0.0:
					continue
				var idx := j * HM_N + i
				if w >= 0.999:
					hm_core[idx] = 1
				var prev: float = w_buf.get(idx, 0.0)
				if w > prev:
					if prev == 0.0:
						w_buf[idx] = w
						w_buf[-idx - 1] = hm[idx]
					else:
						w_buf[idx] = w
					var orig: float = w_buf[-idx - 1]
					var ry := lerpf(a.y, b.y, t) - 0.05
					hm[idx] = lerpf(orig, ry, w)

func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

func _spline(ctrl: Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := ctrl.size()
	for k in n - 1:
		var p0: Vector2 = ctrl[maxi(k - 1, 0)]
		var p1: Vector2 = ctrl[k]
		var p2: Vector2 = ctrl[k + 1]
		var p3: Vector2 = ctrl[mini(k + 2, n - 1)]
		var seg := int(ceil(p1.distance_to(p2) / step))
		for s in seg:
			out.append(_catmull(p0, p1, p2, p3, float(s) / seg))
	out.append(ctrl[n - 1])
	return out

## Terrain-following road profile with grade limit and optional pinned ends.
func _profile(path: PackedVector2Array, y0: float, y1: float, max_grade: float, pin0: bool, pin1: bool, cap_end: float = 1e9) -> PackedVector3Array:
	var n := path.size()
	var ys := PackedFloat32Array()
	ys.resize(n)
	var dist := PackedFloat32Array()
	dist.resize(n)
	for k in n:
		ys[k] = height_at(path[k].x, path[k].y)
		dist[k] = 0.0 if k == 0 else dist[k - 1] + path[k].distance_to(path[k - 1])
	if pin0:
		ys[0] = y0
	if pin1:
		ys[n - 1] = y1
	ys[n - 1] = minf(ys[n - 1], cap_end)
	for _pass in 3:
		for k in range(1, n):
			var ds := dist[k] - dist[k - 1]
			ys[k] = clampf(ys[k], ys[k - 1] - max_grade * ds, ys[k - 1] + max_grade * ds)
		for k in range(n - 2, -1, -1):
			var ds := dist[k + 1] - dist[k]
			ys[k] = clampf(ys[k], ys[k + 1] - max_grade * ds, ys[k + 1] + max_grade * ds)
		if pin0:
			ys[0] = y0
		if pin1:
			ys[n - 1] = y1
		var sm := ys.duplicate()
		for k in range(1, n - 1):
			sm[k] = (ys[k - 1] + ys[k] * 2.0 + ys[k + 1]) * 0.25
		ys = sm
	var out := PackedVector3Array()
	out.resize(n)
	for k in n:
		out[k] = Vector3(path[k].x, ys[k], path[k].y)
	return out

func _north_node(x: float) -> int:
	var best := 0
	for i in avenues.size():
		if absf(avenues[i] - x) < absf(avenues[best] - x):
			best = i
	return grid_node[Vector2i(best, 0)]

func _gen_special_roads() -> void:
	# --- Tunnel road through Monte Alba ---
	var n_city := _north_node(TUNNEL_X)
	var p_city := node_pos[n_city]
	var south_path := PackedVector2Array()
	var z := p_city.z
	while z > TUNNEL_Z_S + 0.1:
		south_path.append(Vector2(TUNNEL_X, z))
		z -= 8.0
	south_path.append(Vector2(TUNNEL_X, TUNNEL_Z_S))
	var portal_s_ground := height_at(TUNNEL_X, TUNNEL_Z_S - 10.0)
	var south := _profile(south_path, BASE_H, 0.0, 0.085, true, false, portal_s_ground - 15.0)
	var ys := south[south.size() - 1].y
	var n_ps := add_node(south[south.size() - 1], false)
	add_edge(n_city, n_ps, RC.HILL, south, "Alba Road")
	var yn := ys + 3.0
	var tunnel_pts := PackedVector3Array()
	var steps := 24
	for k in steps + 1:
		var t := float(k) / steps
		tunnel_pts.append(Vector3(TUNNEL_X, lerpf(ys, yn, t), lerpf(TUNNEL_Z_S, TUNNEL_Z_N, t)))
	var n_pn := add_node(tunnel_pts[tunnel_pts.size() - 1], false)
	add_edge(n_ps, n_pn, RC.TUNNEL, tunnel_pts, "Alba Tunnel")
	# Northwood loop: from north portal through the forest, back to the city NE
	var ne := _north_node(1000.0)
	var ctrl := [Vector2(TUNNEL_X, TUNNEL_Z_N), Vector2(TUNNEL_X, TUNNEL_Z_N - 70.0), Vector2(380, -1420),
		Vector2(560, -1520), Vector2(760, -1460), Vector2(900, -1330), Vector2(1020, -1150), Vector2(1080, -980),
		Vector2(node_pos[ne].x, -840.0), Vector2(node_pos[ne].x, node_pos[ne].z)]
	var north_loop := _profile(_spline(ctrl, 8.0), yn, BASE_H, 0.09, true, true)
	var k_top := _min_z_index(north_loop)
	var n_top := add_node(north_loop[k_top], false)
	add_edge(n_pn, n_top, RC.HILL, north_loop.slice(0, k_top + 1), "Northwood Drive")
	add_edge(n_top, ne, RC.HILL, north_loop.slice(k_top), "Northwood Drive")
	_stamp_corridor(south, 5.5, 16.0, TUNNEL_Z_S, 1e9)
	_stamp_corridor(north_loop, 5.5, 14.0, -1e9, TUNNEL_Z_N)
	# holes at the portals so the tunnel can be entered
	for pz in [TUNNEL_Z_S, TUNNEL_Z_N]:
		var j := int(round((pz + WORLD_HALF) / CELL))
		var jrow := j - 1 if pz == TUNNEL_Z_S else j
		for i in range(int(floor((TUNNEL_X - 16.0 + WORLD_HALF) / CELL)), int(ceil((TUNNEL_X + 16.0 + WORLD_HALF) / CELL))):
			hm_hole[jrow * (HM_N - 1) + i] = 1
	_shape_portal(TUNNEL_Z_S, 1.0, ys)
	_shape_portal(TUNNEL_Z_N, -1.0, yn)

	# --- Palm Mesa Drive (luxury villas) ---
	var w0 := _north_node(-1000.0)
	var w1 := _north_node(-520.0)
	var mctrl := [Vector2(node_pos[w0].x, node_pos[w0].z), Vector2(node_pos[w0].x, -820.0), Vector2(-1080, -960),
		Vector2(-1260, -1080), Vector2(-1340, -1260), Vector2(-1220, -1420), Vector2(-1000, -1480), Vector2(-820, -1400),
		Vector2(-700, -1250), Vector2(-620, -1080), Vector2(-560, -930), Vector2(node_pos[w1].x, -820.0),
		Vector2(node_pos[w1].x, node_pos[w1].z)]
	var mesa := _profile(_spline(mctrl, 8.0), BASE_H, BASE_H, 0.11, true, true)
	var k_mt := _min_z_index(mesa)
	var n_mt := add_node(mesa[k_mt], false)
	add_edge(w0, n_mt, RC.HILL, mesa.slice(0, k_mt + 1), "Palm Mesa Drive")
	add_edge(n_mt, w1, RC.HILL, mesa.slice(k_mt), "Palm Mesa Drive")
	_stamp_corridor(mesa, 5.0, 12.0)

	_gen_valle_roads(n_top, n_mt)

	_gen_keys_roads()

	# --- Bridge to the airport island ---
	var nb := _grid_node_near(Vector2(BRIDGE_X0, BRIDGE_Z))
	var bpts := PackedVector3Array()
	var x := BRIDGE_X0
	while x < BRIDGE_X1 - 0.1:
		bpts.append(Vector3(x, bridge_height(x), BRIDGE_Z))
		x += 10.0
	bpts.append(Vector3(BRIDGE_X1, BASE_H, BRIDGE_Z))
	var n_island := add_node(bpts[bpts.size() - 1], false)
	add_edge(nb, n_island, RC.BRIDGE, bpts, "Solmare Bay Bridge")
	# airport loop
	var a1 := add_node(Vector3(1700, BASE_H, BRIDGE_Z), false)
	var a2 := add_node(Vector3(1700, BASE_H, 1040), false)
	var a3 := add_node(Vector3(1560, BASE_H, 1040), false)
	add_edge(n_island, a1, RC.SERVICE, PackedVector3Array([node_pos[n_island], node_pos[a1]]), "Terminal Way")
	add_edge(a1, a2, RC.SERVICE, PackedVector3Array([node_pos[a1], node_pos[a2]]), "Runway Road")
	add_edge(a2, a3, RC.SERVICE, PackedVector3Array([node_pos[a2], node_pos[a3]]), "Hangar Road")
	add_edge(a3, n_island, RC.SERVICE, PackedVector3Array([node_pos[a3], node_pos[n_island]]), "Island Loop")
	# flatten the island / airport
	for j in HM_N:
		var zz := -WORLD_HALF + j * CELL
		if zz < 480.0 or zz > 1400.0:
			continue
		for i in HM_N:
			var xx := -WORLD_HALF + i * CELL
			if xx < 1440.0:
				continue
			var d := _poly_sdf(xx, zz, _ISLAND)
			if d > 0.0:
				hm[j * HM_N + i] = lerpf(0.3, BASE_H, smoothstep(0.0, 40.0, d))
	for e in [edge_a.size() - 4, edge_a.size() - 3, edge_a.size() - 2, edge_a.size() - 1]:
		_stamp_corridor(edge_pts[e], CityStyle.road_half_width(RC.SERVICE) + 1.0, 6.0)

## Cypress Keys: the causeway across the channel from the beach boulevard and a loop road
## round the island through the swamp, with a fishing village at the causeway's end.
func _gen_keys_roads() -> void:
	var nb := _grid_node_near(Vector2(KEYS_X, GRID_Z1))
	var x0 := node_pos[nb].x
	var cpts := PackedVector3Array()
	var z := node_pos[nb].z
	while z < KEYS_Z - 0.1:
		cpts.append(Vector3(x0, BASE_H, z))
		z += 10.0
	cpts.append(Vector3(x0, BASE_H, KEYS_Z))
	var n_keys := add_node(cpts[cpts.size() - 1], false)
	add_edge(nb, n_keys, RC.HILL, cpts, "Keys Causeway")
	_stamp_corridor(cpts, 7.0, 16.0)
	# loop round the island: west through the cypress swamp, back east along the south shore
	var ctrl := [Vector2(x0, KEYS_Z), Vector2(x0 - 60.0, KEYS_Z + 40.0), Vector2(-1180, 1170), Vector2(-1450, 1230),
		Vector2(-1560, 1400), Vector2(-1440, 1600), Vector2(-1180, 1700), Vector2(-900, 1720), Vector2(-640, 1620),
		Vector2(-470, 1450), Vector2(-480, 1260), Vector2(-640, 1160), Vector2(x0 + 70.0, KEYS_Z + 30.0), Vector2(x0, KEYS_Z)]
	var path := _spline(ctrl, 8.0)
	var loop := PackedVector3Array()
	for p in path:
		loop.append(Vector3(p.x, maxf(height_at(p.x, p.y), 0.0) + 1.1, p.y))
	# a gentle, raised road bed (it crosses the lagoons on fill)
	for _pass in 4:
		for k in range(1, loop.size() - 1):
			loop[k].y = (loop[k - 1].y + loop[k].y * 2.0 + loop[k + 1].y) * 0.25
	loop[0].y = BASE_H
	loop[loop.size() - 1].y = BASE_H
	for k in range(1, loop.size() - 1):
		var dd := minf(Vector2(loop[k].x - x0, loop[k].z - KEYS_Z).length(), 1e9)
		loop[k].y = lerpf(BASE_H, maxf(loop[k].y, 1.9), smoothstep(10.0, 60.0, dd))
	var mid := loop.size() / 2
	var n_mid := add_node(loop[mid], false)
	add_edge(n_keys, n_mid, RC.HILL, loop.slice(0, mid + 1), "Cypress Loop")
	add_edge(n_mid, n_keys, RC.HILL, loop.slice(mid), "Mangrove Road")
	_stamp_corridor(loop, 5.0, 12.0)
	_stamp_pad(Vector2(x0, KEYS_Z + 10.0), 34.0, BASE_H - 0.05)


## Fishing village of Cypress Keys: stilt houses, a diner and a bait shop round the causeway's end,
## a few cabins along the loop road.
func _gen_keys_village() -> void:
	var x0 := _grid_node_near(Vector2(KEYS_X, GRID_Z1))
	var cx := node_pos[x0].x
	var lots := [[Vector2(cx - 26.0, KEYS_Z - 6.0), Vector2(1, 0), K.RESTAURANT, "Gator Shack Diner", 18.0, 12.0],
		[Vector2(cx + 26.0, KEYS_Z - 4.0), Vector2(-1, 0), K.SHOP, "Keys Bait & Tackle", 12.0, 10.0],
		[Vector2(cx + 24.0, KEYS_Z + 26.0), Vector2(-1, 0), K.HOUSE, "Stilt House", 11.0, 9.0],
		[Vector2(cx - 24.0, KEYS_Z + 28.0), Vector2(1, 0), K.HOUSE, "Stilt House", 10.0, 9.0]]
	for l: Array in lots:
		var c: Vector2 = l[0]
		var face: Vector2 = l[1]
		# keep clear of the loop road's legs: step back (away from the street it faces) until clear
		var clear := 0.5 * Vector2(float(l[4]), float(l[5])).length() + 7.0
		var tries := 0
		while _keys_road_dist(c) < clear and tries < 12:
			c -= face * 4.0
			c.y += 3.0
			tries += 1
		if _keys_road_dist(c) < clear:
			continue
		_stamp_pad(c, 0.5 * Vector2(float(l[4]), float(l[5])).length() + 2.0, BASE_H - 0.05)
		var bd := _new_building(c.x, c.y, l[4], l[5], face, l[2], null)
		bd.district = D.KEYS
		bd.yaw = atan2(-face.x, -face.y)
		bd.base_y = BASE_H + 0.1
		bd.style = F.VILLA_SHUTTERS
		bd.floors = 1
		bd.h = 4.6
		bd.roof = 2
		bd.name = l[3]
		bd.door = Vector3(c.x + face.x * float(l[4]) * 0.5, bd.base_y, c.y + face.y * float(l[5]) * 0.5)
	# cabins along the loop road
	for e in edge_pts.size():
		if edge_name[e] != "Cypress Loop" and edge_name[e] != "Mangrove Road":
			continue
		var pts := edge_pts[e]
		var acc := 0.0
		var next_at := 160.0
		for k in range(1, pts.size() - 1):
			acc += Vector2(pts[k].x, pts[k].z).distance_to(Vector2(pts[k - 1].x, pts[k - 1].z))
			if acc < next_at:
				continue
			next_at = acc + rng.randf_range(140.0, 220.0)
			var dir := Vector2(pts[k + 1].x - pts[k - 1].x, pts[k + 1].z - pts[k - 1].z).normalized()
			var nrm := Vector2(-dir.y, dir.x) * (1.0 if rng.randf() < 0.5 else -1.0)
			var c := Vector2(pts[k].x, pts[k].z) + nrm * 20.0
			if land_sdf(c.x, c.y) < 25.0:
				continue
			var y := pts[k].y + 0.2
			if _keys_road_dist(c) < 16.0:
				continue
			var bd := _new_building(c.x, c.y, rng.randf_range(10.0, 14.0), rng.randf_range(8.0, 11.0), -nrm, K.HOUSE, null)
			bd.district = D.KEYS
			bd.yaw = atan2(-nrm.x, -nrm.y)
			bd.base_y = y
			bd.style = _style_for(K.HOUSE, D.KEYS)
			bd.floors = 1
			bd.h = 4.4
			bd.roof = 2
			bd.name = "Swamp Cabin"
			bd.door = Vector3(c.x - nrm.x * bd.sz * 0.5, y, c.y - nrm.y * bd.sz * 0.5)
			bd.door_dir = Vector3(-nrm.x, 0, -nrm.y)
			_stamp_pad(c, 0.5 * Vector2(bd.sx, bd.sz).length() + 3.0, y - 0.05)
			var drive := PackedVector3Array([Vector3(pts[k].x, pts[k].y, pts[k].z), Vector3(c.x, y, c.y)])
			_stamp_corridor(drive, 2.5, 8.0)
			driveways.append(drive)


## Distance from p to the nearest point of the Cypress Keys roads.
func _keys_road_dist(p: Vector2) -> float:
	return _road_dist(p, ["Cypress Loop", "Mangrove Road", "Keys Causeway"])


## Distance from p to the nearest point of the named roads (all non-grid roads when names is empty).
func _road_dist(p: Vector2, names: Array) -> float:
	var best := 1e9
	for e in edge_pts.size():
		if names.is_empty():
			if edge_cls[e] != RC.HILL and edge_cls[e] != RC.SERVICE:
				continue
		elif not names.has(edge_name[e]):
			continue
		var pts := edge_pts[e]
		for k in pts.size() - 1:
			var a := Vector2(pts[k].x, pts[k].z)
			var b := Vector2(pts[k + 1].x, pts[k + 1].z)
			var ab := b - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
			best = minf(best, (p - a - ab * t).length())
	return best


## Lowers the mountain around a tunnel portal: a level headwall area at road + PORTAL_H
## over the portal and a cut slope behind it, so the portal structure can cover the hole.
func _shape_portal(zp: float, s: float, y_road: float) -> void:
	var top := y_road + PORTAL_H
	var i0 := int(floor((TUNNEL_X - 72.0 + WORLD_HALF) / CELL))
	var i1 := int(ceil((TUNNEL_X + 72.0 + WORLD_HALF) / CELL))
	var za := zp - s * 140.0
	var zb := zp + s * 24.0
	var j0 := int(floor((minf(za, zb) + WORLD_HALF) / CELL))
	var j1 := int(ceil((maxf(za, zb) + WORLD_HALF) / CELL))
	for j in range(maxi(j0, 0), mini(j1, HM_N - 1) + 1):
		for i in range(maxi(i0, 0), mini(i1, HM_N - 1) + 1):
			var x := -WORLD_HALF + i * CELL
			var z := -WORLD_HALF + j * CELL
			var dx := absf(x - TUNNEL_X)
			var into := (zp - z) * s
			var cap: float
			if into <= 8.01:
				if into < -24.0:
					continue
				cap = top + maxf(0.0, dx - 22.0) * 1.6
			else:
				cap = top + (into - 8.0) * 1.15 + maxf(0.0, dx - 22.0) * 1.3
			var idx := j * HM_N + i
			hm[idx] = minf(hm[idx], cap)

func _grid_node_near(p: Vector2) -> int:
	var best := -1
	var bd := 1e20
	for k in grid_node.values():
		var d := Vector2(node_pos[k].x, node_pos[k].z).distance_squared_to(p)
		if d < bd:
			bd = d
			best = k
	return best

# ------------------------------------------------------------------ blocks
func _gen_blocks() -> void:
	for j in streets.size() - 1:
		for i in avenues.size() - 1:
			var b := Block.new()
			var hl := CityStyle.road_half_width(avenue_cls[i])
			var hr := CityStyle.road_half_width(avenue_cls[i + 1])
			var ht := CityStyle.road_half_width(street_cls[j])
			var hb := CityStyle.road_half_width(street_cls[j + 1])
			b.ox0 = avenues[i] + hl
			b.ox1 = avenues[i + 1] - hr
			b.oz0 = streets[j] + ht
			b.oz1 = streets[j + 1] - hb
			b.x0 = b.ox0 + CityStyle.RC_SIDEWALK[avenue_cls[i]]
			b.x1 = b.ox1 - CityStyle.RC_SIDEWALK[avenue_cls[i + 1]]
			b.z0 = b.oz0 + CityStyle.RC_SIDEWALK[street_cls[j]]
			b.z1 = b.oz1 - CityStyle.RC_SIDEWALK[street_cls[j + 1]]
			b.district = district_at((b.x0 + b.x1) * 0.5, (b.z0 + b.z1) * 0.5)
			b.seed = rng.randi()
			b.kind = 0
			b.ground = CityStyle.GL.GRASS
			match b.district:
				D.DOWNTOWN, D.MIDTOWN:
					b.ground = CityStyle.GL.PAVERS
				D.HARBOR:
					b.ground = CityStyle.GL.CONCRETE
				D.BEACH:
					b.ground = CityStyle.GL.PAVERS
			blocks.append(b)

func _block_near(p: Vector2, district := -1) -> Block:
	var best: Block = null
	var bd := 1e20
	for b in blocks:
		if b.special != "":
			continue
		if district >= 0 and b.district != district:
			continue
		var c := Vector2((b.x0 + b.x1) * 0.5, (b.z0 + b.z1) * 0.5)
		var d := c.distance_squared_to(p)
		if d < bd:
			bd = d
			best = b
	return best

const SPECIAL_BLOCKS := [
	["park_crown", Vector2(-150, 380), 1], ["park_west", Vector2(-1050, 250), 1], ["park_north", Vector2(60, -600), 1],
	["hospital", Vector2(160, -420), 5], ["police_hq", Vector2(-200, -280), 5], ["fire_station", Vector2(560, -420), 5],
	["mall", Vector2(700, 260), 5], ["dealer", Vector2(870, -60), 5], ["modshop", Vector2(1060, -250), 5],
	["navarro", Vector2(-760, 330), 5], ["club", Vector2(380, 560), 5], ["kessler_hq", Vector2(60, 120), 5],
	["bank", Vector2(-90, 300), 5], ["gas_west", Vector2(-950, -120), 5], ["gas_north", Vector2(480, -600), 5],
	["gas_harbor", Vector2(1080, 480), 5], ["gas_beach", Vector2(-420, 640), 5], ["supermarket", Vector2(-520, -90), 5],
	["hotel_estrella", Vector2(220, 645), 5], ["police_beach", Vector2(-720, 640), 5], ["parking_dt", Vector2(260, -20), 5],
	["plaza_dt", Vector2(-40, -60), 2], ["parking_mall", Vector2(820, 250), 3], ["warehouse_valente", Vector2(1080, -560), 5],
]

func _gen_specials() -> void:
	for s in SPECIAL_BLOCKS:
		var b := _block_near(s[1])
		if b == null:
			continue
		b.special = s[0]
		b.kind = s[2]

# ------------------------------------------------------------------ buildings
func _new_building(cx: float, cz: float, sx: float, sz: float, face: Vector2, kind: int, b: Block) -> Building:
	var bd := Building.new()
	bd.id = buildings.size()
	bd.cx = cx
	bd.cz = cz
	bd.sx = sx
	bd.sz = sz
	bd.kind = kind
	bd.district = b.district if b != null else district_at(cx, cz)
	bd.seed = rng.randi()
	bd.base_y = BASE_H + CURB
	bd.door_dir = Vector3(face.x, 0.0, face.y)
	bd.door = Vector3(cx + face.x * sx * 0.5, bd.base_y, cz + face.y * sz * 0.5)
	buildings.append(bd)
	return bd

func _style_for(kind: int, district: int) -> int:
	match kind:
		K.TOWER:
			return [F.GLASS_TEAL, F.GLASS_DARK, F.OFFICE_RIBBON, F.GLASS_TEAL, F.OFFICE_STONE][rng.randi() % 5]
		K.OFFICE:
			return [F.OFFICE_RIBBON, F.OFFICE_STONE, F.GLASS_DARK][rng.randi() % 3]
		K.APARTMENT:
			return [F.APT_BRICK, F.APT_BALCONY, F.APT_MODERN, F.APT_BRICK][rng.randi() % 4]
		K.HOUSE:
			return [F.VILLA_SHUTTERS, F.APT_MODERN, F.APT_BRICK, F.VILLA_SHUTTERS][rng.randi() % 4]
		K.VILLA:
			return [F.VILLA_GLASS, F.VILLA_SHUTTERS][rng.randi() % 2]
		K.HOTEL:
			return F.HOTEL
		K.HOSPITAL:
			return F.HOSPITAL
		K.WAREHOUSE, K.FACTORY, K.HANGAR:
			return [F.INDUSTRIAL, F.WAREHOUSE][rng.randi() % 2]
		K.SHOP, K.RESTAURANT, K.CAFE, K.CLOTHING, K.ELECTRONICS, K.SUPERMARKET, K.BANK:
			if district == D.WESTBROOK:
				return [F.APT_BRICK, F.APT_BALCONY][rng.randi() % 2]
			return [F.APT_BALCONY, F.OFFICE_STONE, F.APT_MODERN, F.APT_BRICK][rng.randi() % 4]
	return F.OFFICE_STONE

const SHOP_TYPES := [
	[K.CAFE, "Café Sole", CityStyle.S.CAFE_SOLE, "cafe"], [K.RESTAURANT, "Burger Bay", CityStyle.S.BURGER, "restaurant"],
	[K.RESTAURANT, "Tacos Luna", CityStyle.S.TACOS, "restaurant"], [K.RESTAURANT, "Pizza Napoli", CityStyle.S.PIZZA, "restaurant"],
	[K.RESTAURANT, "Sushi Kai", CityStyle.S.SUSHI, "restaurant"], [K.CAFE, "Panadería Sol", CityStyle.S.BAKERY, "cafe"],
	[K.SHOP, "Farmacia Solmare", CityStyle.S.PHARMACY, "shop"], [K.CLOTHING, "Aura Boutique", CityStyle.S.BOUTIQUE, "clothing"],
	[K.ELECTRONICS, "Volt Electronics", CityStyle.S.ELECTRONICS, "shop"], [K.SHOP, "Iron Gym", CityStyle.S.GYM, "shop"],
	[K.SHOP, "Barber", CityStyle.S.BARBER, "shop"], [K.SHOP, "Palm Books", CityStyle.S.BOOKS, "shop"],
	[K.SHOP, "Flores Marisol", CityStyle.S.FLOWERS, "shop"], [K.SHOP, "QuickStop 24/7", CityStyle.S.OPEN247, "shop"],
]

func _gen_buildings() -> void:
	var dt_center := Vector2(60, 140)
	for b in blocks:
		rng.seed = b.seed
		if b.kind == 5:
			_special_block(b)
			continue
		if b.kind == 1 or b.kind == 2 or b.kind == 3:
			continue
		var w := b.x1 - b.x0
		var d := b.z1 - b.z0
		if w < 12.0 or d < 12.0:
			continue
		match b.district:
			D.DOWNTOWN:
				if rng.randf() < 0.07:
					b.kind = 2
					continue
				var nx := 2 if w > 70.0 else 1
				var nz := 2 if d > 70.0 else 1
				for ix in nx:
					for iz in nz:
						var lx0 := b.x0 + w * ix / nx
						var lz0 := b.z0 + d * iz / nz
						var lw := w / nx
						var ld := d / nz
						var sx := lw - rng.randf_range(4.0, 9.0)
						var sz := ld - rng.randf_range(4.0, 9.0)
						var cx := lx0 + lw * 0.5
						var cz := lz0 + ld * 0.5
						var face := _face_toward_street(cx, cz, b)
						var dist := Vector2(cx, cz).distance_to(dt_center)
						var bd := _new_building(cx, cz, sx, sz, face, K.TOWER, b)
						bd.h = clampf(lerpf(190.0, 45.0, clampf(dist / 520.0, 0.0, 1.0)) * rng.randf_range(0.55, 1.25), 28.0, 230.0)
						bd.style = _style_for(K.TOWER, b.district)
						bd.tiers = 1 + (1 if bd.h > 70.0 and rng.randf() < 0.6 else 0) + (1 if bd.h > 130.0 and rng.randf() < 0.5 else 0)
						bd.shape = 1 if rng.randf() < 0.25 else 0
						bd.roof = 3
						bd.ground_style = F.SHOP_GLASS if rng.randf() < 0.6 else -1
						bd.enterable = true
						bd.name = ["Crown Tower", "Meridian Plaza", "Atlas Center", "Bayfront One", "Solace Tower", "Pinnacle", "Horizon House"][rng.randi() % 7]
			D.MIDTOWN:
				_perimeter_lots(b, 18.0, 30.0, minf(26.0, d * 0.45), K.SHOP)
			D.BEACH:
				if rng.randf() < 0.35:
					_slab_buildings(b, K.HOTEL)
				else:
					_perimeter_lots(b, 18.0, 30.0, minf(26.0, d * 0.45), K.SHOP)
			D.NORTHSIDE:
				if rng.randf() < 0.35:
					_perimeter_lots(b, 22.0, 34.0, minf(24.0, d * 0.45), K.APARTMENT)
				else:
					_slab_buildings(b, K.APARTMENT)
			D.WESTBROOK:
				if rng.randf() < 0.22:
					_slab_buildings(b, K.APARTMENT)
				else:
					_perimeter_lots(b, 16.0, 22.0, minf(30.0, d * 0.5), K.HOUSE)
			D.HARBOR:
				_slab_buildings(b, K.WAREHOUSE)
			_:
				_perimeter_lots(b, 18.0, 26.0, minf(24.0, d * 0.45), K.HOUSE)
	_gen_villas()
	_gen_keys_village()
	_gen_valle_town()
	_vice_style()
	_assign_shop_identities()

func _face_toward_street(cx: float, cz: float, b: Block) -> Vector2:
	var dl := cx - b.x0
	var dr := b.x1 - cx
	var dtp := cz - b.z0
	var dbt := b.z1 - cz
	var m := minf(minf(dl, dr), minf(dtp, dbt))
	if m == dbt:
		return Vector2(0, 1)
	if m == dtp:
		return Vector2(0, -1)
	if m == dl:
		return Vector2(-1, 0)
	return Vector2(1, 0)

func _perimeter_lots(b: Block, fmin: float, fmax: float, depth: float, kind: int) -> void:
	var w := b.x1 - b.x0
	var d := b.z1 - b.z0
	depth = minf(depth, d * 0.5 - 1.0)
	# north and south sides span full width; east/west sides fill the middle
	for side in 4:
		var length: float
		var horizontal := side < 2
		if horizontal:
			length = w
		else:
			length = d - depth * 2.0
			if length < fmin:
				continue
		var pos := 0.0
		while pos < length - fmin * 0.6:
			var fw := minf(rng.randf_range(fmin, fmax), length - pos)
			if length - pos - fw < fmin * 0.6:
				fw = length - pos
			var dep := depth if horizontal else minf(depth, w * 0.5 - 1.0)
			var lx: float
			var lz: float
			var lw: float
			var ld: float
			var face: Vector2
			match side:
				0:
					lx = b.x0 + pos; lz = b.z0; lw = fw; ld = dep; face = Vector2(0, -1)
				1:
					lx = b.x0 + pos; lz = b.z1 - dep; lw = fw; ld = dep; face = Vector2(0, 1)
				2:
					lx = b.x0; lz = b.z0 + depth + pos; lw = dep; ld = fw; face = Vector2(-1, 0)
				_:
					lx = b.x1 - dep; lz = b.z0 + depth + pos; lw = dep; ld = fw; face = Vector2(1, 0)
			pos += fw
			_lot_building(Rect2(lx, lz, lw, ld), face, kind, b)

func _lot_building(r: Rect2, face: Vector2, kind: int, b: Block) -> void:
	var front := 1.0
	var side := 1.0
	var back := 2.0
	if kind == K.HOUSE:
		front = rng.randf_range(4.0, 7.0)
		side = rng.randf_range(1.5, 3.0)
		back = rng.randf_range(3.0, 6.0)
	var sx := r.size.x
	var sz := r.size.y
	var cx := r.position.x + sx * 0.5
	var cz := r.position.y + sz * 0.5
	# shrink: along face axis by front/back, across by side
	if face.x != 0.0:
		sx -= front + back
		sz -= side * 2.0
		cx += face.x * (back - front) * 0.5
	else:
		sz -= front + back
		sx -= side * 2.0
		cz += face.y * (back - front) * 0.5
	if sx < 6.0 or sz < 6.0:
		return
	var bd := _new_building(cx, cz, sx, sz, face, kind, b)
	bd.style = _style_for(kind, b.district)
	match kind:
		K.HOUSE:
			bd.floors = 1 + (1 if rng.randf() < 0.7 else 0)
			bd.h = bd.floors * 3.2 + 0.4
			bd.roof = 1 if rng.randf() < 0.65 else 0
			bd.enterable = rng.randf() < 0.35
			bd.name = "Residence"
		K.SHOP:
			bd.floors = rng.randi_range(2, 6) if b.district == D.MIDTOWN else rng.randi_range(1, 3)
			bd.ground_style = [F.SHOP_GLASS, F.SHOP_BRICK][rng.randi() % 2]
			bd.h = 4.5 + (bd.floors - 1) * CityStyle.facade_floor(bd.style)
			bd.roof = 3 if bd.floors > 2 else 0
			bd.enterable = true
			bd.name = "Shop"
		K.APARTMENT:
			bd.floors = rng.randi_range(4, 9)
			bd.h = bd.floors * CityStyle.facade_floor(bd.style)
			bd.ground_style = F.SHOP_BRICK if rng.randf() < 0.3 else -1
			bd.roof = 3
			bd.enterable = true
			bd.name = "Apartments"
	bd.tint = Color.from_hsv(rng.randf_range(0.05, 0.12), rng.randf_range(0.0, 0.18), rng.randf_range(0.86, 1.0))

func _slab_buildings(b: Block, kind: int) -> void:
	var w := b.x1 - b.x0
	var d := b.z1 - b.z0
	var n := 2 if w > 90.0 else 1
	for k in n:
		var lw := w / n
		var cx := b.x0 + lw * (k + 0.5)
		var cz := (b.z0 + b.z1) * 0.5
		var sx := lw - rng.randf_range(6.0, 12.0)
		var sz := d - rng.randf_range(8.0, 20.0)
		if kind == K.WAREHOUSE:
			sz = d - rng.randf_range(14.0, 30.0)
		if sx < 10.0 or sz < 10.0:
			continue
		var face := _face_toward_street(cx, cz - sz * 0.25, b)
		var bd := _new_building(cx, cz, sx, sz, face, kind, b)
		bd.style = _style_for(kind, b.district)
		if kind == K.WAREHOUSE:
			bd.h = rng.randf_range(9.0, 16.0)
			bd.ground_style = F.GARAGE
			bd.roof = 0
			bd.enterable = rng.randf() < 0.3
			bd.name = "Warehouse"
		else:
			bd.floors = rng.randi_range(6, 16) if kind == K.HOTEL else rng.randi_range(5, 12)
			bd.h = bd.floors * CityStyle.facade_floor(bd.style)
			bd.roof = 3
			bd.enterable = true
			bd.name = "Hotel Marisol" if kind == K.HOTEL else "Apartments"
			if kind == K.HOTEL:
				bd.poi = "hotel"
			bd.ground_style = F.SHOP_GLASS if rng.randf() < 0.25 else -1
		bd.tint = Color.from_hsv(rng.randf_range(0.04, 0.12), rng.randf_range(0.0, 0.15), rng.randf_range(0.85, 1.0))

func _special_block(b: Block) -> void:
	var cx := (b.x0 + b.x1) * 0.5
	var cz := (b.z0 + b.z1) * 0.5
	var w := b.x1 - b.x0
	var d := b.z1 - b.z0
	var face := _face_toward_street(cx, cz, b)
	var bd: Building = null
	match b.special:
		"hospital":
			bd = _new_building(cx, cz, w - 14.0, d - 22.0, face, K.HOSPITAL, b)
			bd.style = F.HOSPITAL; bd.h = 33.0; bd.floors = 9; bd.roof = 3; bd.ground_style = F.SHOP_GLASS
			bd.name = "Solmare General Hospital"; bd.sign = CityStyle.S.HOSPITAL; bd.poi = "hospital"
		"police_hq", "police_beach":
			bd = _new_building(cx, cz - d * 0.12, w - 16.0, d * 0.6, face, K.POLICE, b)
			bd.style = F.OFFICE_STONE; bd.h = 18.0 if b.special == "police_hq" else 11.0; bd.roof = 3
			bd.ground_style = F.SHOP_GLASS
			bd.name = "SBPD Headquarters" if b.special == "police_hq" else "SBPD Beach Precinct"
			bd.sign = CityStyle.S.POLICE; bd.poi = "police"
			b.ground = CityStyle.GL.CONCRETE
		"fire_station":
			bd = _new_building(cx, cz, w * 0.7, d * 0.55, face, K.FIRE, b)
			bd.style = F.WAREHOUSE; bd.h = 11.0; bd.roof = 0; bd.ground_style = F.GARAGE
			bd.name = "Fire Station 7"; bd.sign = CityStyle.S.FIRE; bd.poi = "fire"
			b.ground = CityStyle.GL.CONCRETE
		"mall":
			bd = _new_building(cx, cz, w - 12.0, d - 12.0, face, K.MALL, b)
			bd.style = F.GLASS_TEAL; bd.h = 22.0; bd.roof = 3; bd.ground_style = F.SHOP_GLASS
			bd.name = "Solmare Galleria"; bd.sign = CityStyle.S.BOUTIQUE; bd.poi = "clothing"
		"dealer":
			bd = _new_building(cx, cz - d * 0.15, w * 0.6, d * 0.45, face, K.DEALER, b)
			bd.style = F.VILLA_GLASS; bd.h = 9.0; bd.roof = 0; bd.ground_style = F.SHOP_GLASS
			bd.name = "Solmare Motors"; bd.sign = CityStyle.S.DEALER; bd.poi = "dealer"
			b.ground = CityStyle.GL.CONCRETE
		"modshop":
			bd = _new_building(cx, cz, w * 0.6, d * 0.5, face, K.MODSHOP, b)
			bd.style = F.INDUSTRIAL; bd.h = 9.0; bd.roof = 0; bd.ground_style = F.GARAGE
			bd.name = "Auto Mods"; bd.sign = CityStyle.S.AUTOMODS; bd.poi = "modshop"
			b.ground = CityStyle.GL.CONCRETE
		"navarro":
			bd = _new_building(cx - w * 0.15, cz, w * 0.5, d * 0.5, face, K.GARAGE, b)
			bd.style = F.WAREHOUSE; bd.h = 8.5; bd.roof = 0; bd.ground_style = F.GARAGE
			bd.name = "Navarro Motors"; bd.sign = CityStyle.S.NAVARRO; bd.poi = "garage"
			b.ground = CityStyle.GL.CONCRETE
		"club":
			bd = _new_building(cx, cz, w - 16.0, d - 16.0, face, K.CLUB, b)
			bd.style = F.GLASS_DARK; bd.h = 14.0; bd.roof = 3; bd.ground_style = F.SHOP_GLASS
			bd.name = "Club Neon"; bd.sign = CityStyle.S.CLUB; bd.poi = "club"
		"kessler_hq":
			bd = _new_building(cx, cz, minf(w - 12.0, 56.0), minf(d - 12.0, 56.0), face, K.TOWER, b)
			bd.style = F.GLASS_DARK; bd.h = 246.0; bd.tiers = 3; bd.shape = 1; bd.roof = 3
			bd.ground_style = F.SHOP_GLASS; bd.name = "Kessler Tower"; bd.sign = CityStyle.S.KESSLER; bd.poi = "office"
		"bank":
			bd = _new_building(cx, cz, w - 12.0, d - 12.0, face, K.BANK, b)
			bd.style = F.OFFICE_STONE; bd.h = 42.0; bd.roof = 3; bd.ground_style = F.SHOP_GLASS
			bd.name = "Banco Solmare"; bd.sign = CityStyle.S.BANK; bd.poi = "bank"
		"gas_west", "gas_north", "gas_harbor", "gas_beach":
			bd = _new_building(cx + w * 0.22, cz - d * 0.2, 14.0, 10.0, face, K.GAS, b)
			bd.style = F.SHOP_GLASS; bd.h = 4.6; bd.roof = 0; bd.ground_style = F.SHOP_GLASS
			bd.name = "Fuel Stop"; bd.sign = CityStyle.S.FUEL; bd.poi = "gas"
			b.ground = CityStyle.GL.CONCRETE
		"supermarket":
			bd = _new_building(cx, cz, w - 20.0, d * 0.55, face, K.SUPERMARKET, b)
			bd.style = F.SHOP_GLASS; bd.h = 8.0; bd.roof = 0; bd.ground_style = F.SHOP_GLASS
			bd.name = "Marisol Market"; bd.sign = CityStyle.S.MARKET; bd.poi = "shop"
			b.ground = CityStyle.GL.CONCRETE
		"hotel_estrella":
			bd = _new_building(cx, cz, w - 14.0, d - 18.0, face, K.HOTEL, b)
			bd.style = F.HOTEL; bd.h = 58.0; bd.tiers = 2; bd.roof = 3; bd.ground_style = F.SHOP_GLASS
			bd.name = "Hotel Estrella"; bd.sign = CityStyle.S.HOTEL; bd.poi = "hotel"
		"parking_dt":
			bd = _new_building(cx, cz, w - 10.0, d - 10.0, face, K.PARKING, b)
			bd.style = F.OFFICE_RIBBON; bd.h = 16.0; bd.roof = 0; bd.ground_style = F.GARAGE
			bd.name = "Crown Parking"; bd.sign = CityStyle.S.PARKING
		"warehouse_valente":
			bd = _new_building(cx, cz, w - 20.0, d - 30.0, face, K.WAREHOUSE, b)
			bd.style = F.WAREHOUSE; bd.h = 14.0; bd.roof = 0; bd.ground_style = F.GARAGE
			bd.name = "Pier 9 Warehouse"; bd.poi = "warehouse"
			b.ground = CityStyle.GL.CONCRETE
	if bd != null:
		bd.enterable = true
		if bd.floors <= 1:
			bd.floors = maxi(1, int(bd.h / 3.6))
		specials[b.special] = bd.id
		bd.tint = Color(1, 1, 1)

func _gen_villas() -> void:
	# villas along Palm Mesa Drive and the Northwood ridge road
	for e in edge_pts.size():
		if edge_cls[e] != RC.HILL:
			continue
		var pts := edge_pts[e]
		var is_mesa := edge_name[e] == "Palm Mesa Drive"
		if not is_mesa and edge_name[e] != "Northwood Drive":
			continue
		var acc := 0.0
		var next_at := 60.0
		for k in range(1, pts.size() - 1):
			acc += Vector2(pts[k].x, pts[k].z).distance_to(Vector2(pts[k - 1].x, pts[k - 1].z))
			if acc < next_at or pts[k].z > GRID_Z0 - 60.0:
				continue
			next_at = acc + rng.randf_range(55.0, 80.0) * (1.0 if is_mesa else 2.4)
			var dir := Vector2(pts[k + 1].x - pts[k - 1].x, pts[k + 1].z - pts[k - 1].z).normalized()
			var nrm := Vector2(-dir.y, dir.x) * (1.0 if rng.randf() < 0.5 else -1.0)
			var off := rng.randf_range(24.0, 32.0)
			var c := Vector2(pts[k].x, pts[k].z) + nrm * off
			if land_sdf(c.x, c.y) < 60.0:
				continue
			var sx := rng.randf_range(16.0, 24.0)
			var sz := rng.randf_range(13.0, 18.0)
			var y := pts[k].y + 0.3
			var bd := _new_building(c.x, c.y, sx, sz, -nrm, K.VILLA if is_mesa else K.HOUSE, null)
			bd.yaw = atan2(-nrm.x, -nrm.y)
			bd.base_y = y
			bd.style = _style_for(K.VILLA, D.PALM_MESA)
			bd.floors = 2
			bd.h = 7.2
			bd.roof = 0 if bd.style == F.VILLA_GLASS else 2
			bd.shape = 2 if rng.randf() < 0.5 else 0
			bd.enterable = true
			bd.name = "Villa" if is_mesa else "Cabin"
			bd.door = Vector3(c.x - nrm.x * sz * 0.5, y, c.y - nrm.y * sz * 0.5)
			bd.door_dir = Vector3(-nrm.x, 0, -nrm.y)
			# flat pad + driveway
			_stamp_pad(c, maxf(sx, sz) * 0.75 + 6.0, y - 0.05)
			var drive := PackedVector3Array([Vector3(pts[k].x, pts[k].y, pts[k].z), Vector3(c.x, y, c.y)])
			_stamp_corridor(drive, 2.5, 8.0)
			driveways.append(drive)

func _stamp_pad(c: Vector2, r: float, y: float) -> void:
	var i0 := int(floor((c.x - r - 12.0 + WORLD_HALF) / CELL))
	var i1 := int(ceil((c.x + r + 12.0 + WORLD_HALF) / CELL))
	var j0 := int(floor((c.y - r - 12.0 + WORLD_HALF) / CELL))
	var j1 := int(ceil((c.y + r + 12.0 + WORLD_HALF) / CELL))
	for j in range(maxi(j0, 0), mini(j1, HM_N - 1) + 1):
		for i in range(maxi(i0, 0), mini(i1, HM_N - 1) + 1):
			var p := Vector2(-WORLD_HALF + i * CELL, -WORLD_HALF + j * CELL)
			var w := 1.0 - smoothstep(r, r + 12.0, p.distance_to(c))
			var idx := j * HM_N + i
			if hm_core[idx] == 1:
				continue
			hm[idx] = lerpf(hm[idx], y, w)

func _assign_shop_identities() -> void:
	var shops: Array[Building] = []
	for bd in buildings:
		if bd.kind == K.SHOP:
			shops.append(bd)
	var r := RandomNumberGenerator.new()
	r.seed = seed + 99
	for bd in shops:
		var t: Array = SHOP_TYPES[r.randi() % SHOP_TYPES.size()]
		bd.kind = t[0]
		bd.name = t[1]
		bd.sign = t[2]
		bd.poi = t[3]
	# beach: some become cafes / beach bars named Marina Café
	for bd in shops:
		if bd.district == D.BEACH and r.randf() < 0.25:
			bd.kind = K.CAFE
			bd.name = "Marina Café"
			bd.sign = CityStyle.S.MARINA_CAFE
			bd.poi = "cafe"
	# properties for sale
	var props := [["prop_westbrook_apt", Vector2(-700, 200), K.APARTMENT, 45000, "Westbrook Apartment"],
		["prop_northside_condo", Vector2(300, -300), K.APARTMENT, 120000, "Northside Condo"],
		["prop_beach_penthouse", Vector2(-150, 650), -1, 450000, "Marisol Penthouse"],
		["prop_harbor_loft", Vector2(1000, 100), K.WAREHOUSE, 220000, "Harbor Loft"],
		["prop_palm_villa", Vector2(-1000, -1400), K.VILLA, 1200000, "Palm Mesa Villa"],
		["prop_marina_cafe", Vector2(500, 650), K.CAFE, 300000, "Marina Café (business)"]]
	for p in props:
		var best: Building = null
		var bdist := 1e20
		for bd in buildings:
			if bd.prop_id != "" or bd.poi in ["hospital", "police", "fire", "bank", "dealer", "modshop", "garage", "club", "gas"]:
				continue
			if p[2] >= 0 and bd.kind != p[2]:
				continue
			var dd := Vector2(bd.cx, bd.cz).distance_squared_to(p[1])
			if dd < bdist:
				bdist = dd
				best = bd
		if best != null:
			best.prop_id = p[0]
			best.price = p[3]
			best.name = p[4]
			best.enterable = true
			specials[p[0]] = best.id

# ------------------------------------------------------------- airport/harbor
func _gen_airport_harbor() -> void:
	var t := _new_building(1640.0, 880.0, 60.0, 120.0, Vector2(-1, 0), K.TERMINAL, null)
	t.style = F.GLASS_TEAL; t.h = 18.0; t.roof = 3; t.ground_style = F.SHOP_GLASS; t.enterable = true
	t.name = "Solmare International Terminal"; t.sign = CityStyle.S.AIRPORT; t.poi = "airport"; t.base_y = BASE_H
	specials["airport_terminal"] = t.id
	var ct := _new_building(1760.0, 620.0, 10.0, 10.0, Vector2(-1, 0), K.CONTROL_TOWER, null)
	ct.style = F.GLASS_DARK; ct.h = 48.0; ct.roof = 3; ct.shape = 1; ct.name = "Control Tower"; ct.base_y = BASE_H
	for k in 3:
		var hg := _new_building(1600.0 + k * 0.0, 1120.0 + k * 70.0, 56.0, 50.0, Vector2(1, 0), K.HANGAR, null)
		hg.style = F.INDUSTRIAL; hg.h = 16.0; hg.roof = 0; hg.ground_style = F.GARAGE; hg.name = "Hangar %d" % (k + 1)
		hg.base_y = BASE_H; hg.enterable = k == 0
	var lh := _new_building(-1640.0, -1960.0, 8.0, 8.0, Vector2(0, 1), K.LIGHTHOUSE, null)
	lh.style = F.HOSPITAL; lh.h = 26.0; lh.shape = 1; lh.roof = 3; lh.name = "Punta Alba Lighthouse"
	lh.base_y = maxf(height_at(-1640.0, -1960.0), 1.0)

# ------------------------------------------------------------------- spots
func _gen_spots() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed + 5
	for b in blocks:
		var cx := (b.x0 + b.x1) * 0.5
		var cz := (b.z0 + b.z1) * 0.5
		if b.kind == 1 or b.kind == 2:
			for k in 8:
				var a := TAU * k / 8.0
				var rad := minf(b.x1 - b.x0, b.z1 - b.z0) * 0.3
				spots.append({"type": "bench", "pos": Vector3(cx + cos(a) * rad, BASE_H + CURB, cz + sin(a) * rad), "yaw": -a + PI * 0.5})
			for k in 4:
				spots.append({"type": "chat", "pos": Vector3(cx + r.randf_range(-15, 15), BASE_H + CURB, cz + r.randf_range(-15, 15)), "yaw": r.randf() * TAU})
	# bus stops along avenues/boulevards, ATMs at banks & shops
	for e in edge_pts.size():
		var cls := edge_cls[e]
		if cls != RC.AVENUE and cls != RC.BOULEVARD:
			continue
		var a := edge_pts[e][0]
		var bb := edge_pts[e][edge_pts[e].size() - 1]
		var dir := (bb - a)
		var len := dir.length()
		if len < 80.0:
			continue
		dir /= len
		var side := Vector3(-dir.z, 0, dir.x)
		var off: float = CityStyle.road_half_width(cls) + CityStyle.RC_SIDEWALK[cls] * 0.6
		var p := a + dir * len * 0.5 + side * off
		p.y = BASE_H + CURB
		spots.append({"type": "busstop", "pos": p, "yaw": atan2(-side.x, -side.z)})
	for bd in buildings:
		if bd.kind in [K.CAFE, K.RESTAURANT] and r.randf() < 0.8:
			var p := bd.door + bd.door_dir * 2.5
			p.y = BASE_H + CURB
			var tang := Vector3(-bd.door_dir.z, 0, bd.door_dir.x)
			spots.append({"type": "cafe", "pos": p + tang * 3.0, "yaw": atan2(-bd.door_dir.x, -bd.door_dir.z)})
			spots.append({"type": "cafe", "pos": p - tang * 3.0, "yaw": atan2(-bd.door_dir.x, -bd.door_dir.z)})
		if bd.kind in [K.SHOP, K.CLOTHING, K.ELECTRONICS, K.SUPERMARKET, K.MALL] and r.randf() < 0.7:
			var tang := Vector3(-bd.door_dir.z, 0, bd.door_dir.x)
			var p := bd.door + bd.door_dir * 1.2 + tang * 4.0
			p.y = BASE_H + CURB
			spots.append({"type": "window", "pos": p, "yaw": atan2(-bd.door_dir.x, -bd.door_dir.z)})
		if bd.enterable and bd.kind != K.HOUSE and bd.kind != K.VILLA:
			var p := bd.door + bd.door_dir * 0.8
			p.y = bd.base_y if bd.base_y > BASE_H + 1.0 else BASE_H + CURB
			spots.append({"type": "door", "pos": p, "yaw": atan2(-bd.door_dir.x, -bd.door_dir.z), "building": bd.id})
	# beach spots
	for k in 70:
		var x := r.randf_range(-1200.0, 1050.0)
		var z := r.randf_range(760.0, 820.0)
		spots.append({"type": "beach", "pos": Vector3(x, height_at(x, z), z), "yaw": r.randf() * TAU})
	# POIs from buildings
	for bd in buildings:
		if bd.poi != "":
			pois.append({"type": bd.poi, "pos": bd.door, "name": bd.name, "building": bd.id})
		if bd.prop_id != "":
			pois.append({"type": "property", "pos": bd.door, "name": bd.name, "building": bd.id, "price": bd.price, "prop_id": bd.prop_id})
		if bd.kind in [K.BANK, K.SUPERMARKET, K.GAS, K.MALL] or (bd.kind == K.SHOP and bd.name == "QuickStop 24/7"):
			var tang := Vector3(-bd.door_dir.z, 0, bd.door_dir.x)
			var p := bd.door + bd.door_dir * 0.6 + tang * 2.2
			p.y = bd.base_y
			pois.append({"type": "atm", "pos": p, "name": "ATM", "building": bd.id, "yaw": atan2(bd.door_dir.x, bd.door_dir.z)})
	pois.append({"type": "marina", "pos": Vector3(880, 1.2, 905), "name": "Solmare Marina"})

# ------------------------------------------------------------ intersections
func _compute_intersections() -> void:
	for n in node_pos.size():
		var hx := 0.0
		var hz := 0.0
		for e in node_edges[n]:
			var cls := edge_cls[e]
			var pts := edge_pts[e]
			var other := pts[1] if edge_a[e] == n else pts[pts.size() - 2]
			var dir := (other - node_pos[n])
			var hw := CityStyle.road_half_width(cls)
			if absf(dir.x) > absf(dir.z):
				hz = maxf(hz, hw)
			else:
				hx = maxf(hx, hw)
		if node_grid[n] == 1:
			# square intersection: extent along x is set by the N-S road width and vice versa
			node_hx[n] = maxf(hx, 3.0)
			node_hz[n] = maxf(hz, 3.0)
			node_signal[n] = 1 if node_edges[n].size() >= 3 else 0
		else:
			node_hx[n] = 0.0
			node_hz[n] = 0.0

## Trim distance from a node along an edge (where the road surface starts).
func node_trim(n: int, e: int) -> float:
	if node_grid[n] == 0:
		return 0.0
	var pts := edge_pts[e]
	var other := pts[1] if edge_a[e] == n else pts[pts.size() - 2]
	var dir := other - node_pos[n]
	return node_hx[n] if absf(dir.x) > absf(dir.z) else node_hz[n]

# --------------------------------------------------------------- indexing
func _add_to(dict: Dictionary, c: Vector2i, id: int) -> void:
	if not dict.has(c):
		dict[c] = PackedInt32Array()
	var arr: PackedInt32Array = dict[c]
	arr.append(id)
	dict[c] = arr

func _index_chunks() -> void:
	for bd in buildings:
		_add_to(chunk_buildings, chunk_of(bd.cx, bd.cz), bd.id)
	for e in edge_pts.size():
		var seen := {}
		var pts := edge_pts[e]
		for k in pts.size() - 1:
			var a := pts[k]
			var b := pts[k + 1]
			var steps := int(ceil(a.distance_to(b) / 16.0)) + 1
			for s in steps + 1:
				var p := a.lerp(b, float(s) / steps)
				var hw: float = CityStyle.road_half_width(edge_cls[e]) + CityStyle.RC_SIDEWALK[edge_cls[e]] + 2.0
				for ox in [-hw, hw]:
					for oz in [-hw, hw]:
						var c := chunk_of(p.x + ox, p.z + oz)
						if not seen.has(c):
							seen[c] = true
							_add_to(chunk_edges, c, e)
	for n in node_pos.size():
		_add_to(chunk_nodes, chunk_of(node_pos[n].x, node_pos[n].z), n)
	for i in blocks.size():
		var b := blocks[i]
		var c0 := chunk_of(b.ox0, b.oz0)
		var c1 := chunk_of(b.ox1, b.oz1)
		for cx in range(c0.x, c1.x + 1):
			for cz in range(c0.y, c1.y + 1):
				_add_to(chunk_blocks, Vector2i(cx, cz), i)
	for i in spots.size():
		var p: Vector3 = spots[i]["pos"]
		_add_to(chunk_spots, chunk_of(p.x, p.z), i)

func nearest_node(p: Vector3, max_d := 1e9) -> int:
	var best := -1
	var bd := max_d * max_d
	for n in node_pos.size():
		var d := Vector2(node_pos[n].x - p.x, node_pos[n].z - p.z).length_squared()
		if d < bd:
			bd = d
			best = n
	return best

func building_at(x: float, z: float) -> int:
	var c := chunk_of(x, z)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var arr: PackedInt32Array = chunk_buildings.get(Vector2i(c.x + dx, c.y + dz), PackedInt32Array())
			for id in arr:
				var bd := buildings[id]
				var lx := x - bd.cx
				var lz := z - bd.cz
				if bd.yaw != 0.0:
					var cs := cos(-bd.yaw)
					var sn := sin(-bd.yaw)
					var rx := lx * cs - lz * sn
					lz = lx * sn + lz * cs
					lx = rx
				if absf(lx) < bd.sx * 0.5 and absf(lz) < bd.sz * 0.5:
					return id
	return -1

func poi_list(type: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in pois:
		if p["type"] == type:
			out.append(p)
	return out


# ------------------------------------------------------------------ Valle Dorado
const VALLE_XS := [-240.0, -120.0, 0.0, 120.0, 240.0]
const VALLE_ZS := [-150.0, -50.0, 50.0, 150.0]
const VALLE_EW := ["Granary Street", "Main Street", "Olive Street", "Harvest Street"]
const VALLE_NS := ["Mill Lane", "Orchard Lane", "Plaza Lane", "Vine Lane", "Ranch Lane"]

func _min_z_index(pts: PackedVector3Array) -> int:
	var k := 0
	for i in pts.size():
		if pts[i].z < pts[k].z:
			k = i
	return k

func _nearest_index(pts: PackedVector3Array, p: Vector2) -> int:
	var k := 0
	var best := 1e20
	for i in pts.size():
		var d := Vector2(pts[i].x, pts[i].z).distance_squared_to(p)
		if d < best:
			best = d
			k = i
	return k

## The country north of the hills: Dorado Highway from the top of Northwood Drive down into the
## valley, Mesa Pass from Palm Mesa, the Sierra Road loop through the eastern mountains and the
## street grid of the farm town Valle Dorado.
func _gen_valle_roads(n_top: int, n_mt: int) -> void:
	var y := VALLE_H
	# town grid
	var gn := {}
	for iz in VALLE_ZS.size():
		for ix in VALLE_XS.size():
			gn[Vector2i(ix, iz)] = add_node(Vector3(VALLE_X + VALLE_XS[ix], y, VALLE_Z + VALLE_ZS[iz]), false)
	for iz in VALLE_ZS.size():
		for ix in VALLE_XS.size():
			var a: int = gn[Vector2i(ix, iz)]
			if ix + 1 < VALLE_XS.size():
				var b: int = gn[Vector2i(ix + 1, iz)]
				var pts := PackedVector3Array([node_pos[a], node_pos[a].lerp(node_pos[b], 0.5), node_pos[b]])
				add_edge(a, b, RC.HILL, pts, VALLE_EW[iz])
				_stamp_corridor(pts, 6.5, 10.0)
			if iz + 1 < VALLE_ZS.size():
				var b: int = gn[Vector2i(ix, iz + 1)]
				var pts := PackedVector3Array([node_pos[a], node_pos[a].lerp(node_pos[b], 0.5), node_pos[b]])
				add_edge(a, b, RC.HILL, pts, VALLE_NS[ix])
				_stamp_corridor(pts, 6.5, 10.0)
	# Dorado Highway: top of Northwood Drive -> south edge of town
	var tp := node_pos[n_top]
	var n_s: int = gn[Vector2i(3, VALLE_ZS.size() - 1)]
	var sp := node_pos[n_s]
	var hctrl := [Vector2(tp.x, tp.z), Vector2(tp.x + 20.0, tp.z - 90.0), Vector2(610, -1700), Vector2(640, -1860),
		Vector2(580, -2040), Vector2(sp.x, sp.z + 110.0), Vector2(sp.x, sp.z)]
	var hw := _profile(_spline(hctrl, 8.0), tp.y, y, 0.08, true, true)
	var k_mid := _nearest_index(hw, Vector2(640, -1860))
	var n_mid := add_node(hw[k_mid], false)
	add_edge(n_top, n_mid, RC.HILL, hw.slice(0, k_mid + 1), "Dorado Highway")
	add_edge(n_mid, n_s, RC.HILL, hw.slice(k_mid), "Dorado Highway")
	_stamp_corridor(hw, 5.5, 14.0)
	# Mesa Pass: top of Palm Mesa Drive -> west edge of town
	var mp := node_pos[n_mt]
	var n_w: int = gn[Vector2i(0, 1)]
	var wp := node_pos[n_w]
	var mctrl := [Vector2(mp.x, mp.z), Vector2(mp.x - 40.0, mp.z - 80.0), Vector2(-1080, -1700), Vector2(-920, -1960),
		Vector2(-560, -2220), Vector2(-200, -2420), Vector2(wp.x - 110.0, wp.z), Vector2(wp.x, wp.z)]
	var mesa := _profile(_spline(mctrl, 8.0), mp.y, y, 0.09, true, true)
	add_edge(n_mt, n_w, RC.HILL, mesa, "Mesa Pass")
	_stamp_corridor(mesa, 5.5, 14.0)
	# Sierra Road: east edge of town round the mountains back to the highway
	var n_e: int = gn[Vector2i(VALLE_XS.size() - 1, 1)]
	var ep := node_pos[n_e]
	var mid := node_pos[n_mid]
	var sctrl := [Vector2(ep.x, ep.z), Vector2(ep.x + 110.0, ep.z), Vector2(1100, -2560), Vector2(1650, -2560),
		Vector2(2080, -2260), Vector2(2180, -1820), Vector2(1980, -1480), Vector2(1600, -1330), Vector2(1250, -1520),
		Vector2(900, -1780), Vector2(mid.x + 90.0, mid.z + 10.0), Vector2(mid.x, mid.z)]
	var sierra := _profile(_spline(sctrl, 8.0), y, mid.y, 0.09, true, true)
	add_edge(n_e, n_mid, RC.HILL, sierra, "Sierra Road")
	_stamp_corridor(sierra, 5.5, 14.0)
	# level the town shelf under the grid (the roads above only stamp their corridors)
	_stamp_pad(Vector2(VALLE_X, VALLE_Z), 20.0, y - 0.05)


## Valle Dorado: shops and diners on Main Street, houses on the other streets, farms along the roads.
func _gen_valle_town() -> void:
	var town_roads: Array = VALLE_EW + VALLE_NS
	for e in edge_pts.size():
		if not town_roads.has(edge_name[e]):
			continue
		var a := node_pos[edge_a[e]]
		var b := node_pos[edge_b[e]]
		var dir := Vector2(b.x - a.x, b.z - a.z)
		var length := dir.length()
		dir /= length
		var main := edge_name[e] == "Main Street"
		for side: float in [-1.0, 1.0]:
			var nrm := Vector2(-dir.y, dir.x) * side
			var t := 16.0
			while t < length - 16.0:
				var w := rng.randf_range(12.0, 18.0) if main else rng.randf_range(10.0, 14.0)
				var dpt := rng.randf_range(11.0, 15.0) if main else rng.randf_range(9.0, 12.0)
				var c := Vector2(a.x, a.z) + dir * (t + w * 0.5) + nrm * (5.5 + dpt * 0.5)
				t += w + rng.randf_range(3.0, 7.0)
				if t > length - 12.0:
					break
				if _road_dist(c, ["Dorado Highway", "Mesa Pass", "Sierra Road"]) < 0.5 * Vector2(w, dpt).length() + 6.0:
					continue
				if not main and rng.randf() < 0.2:
					continue
				var kind := K.SHOP if main and rng.randf() < 0.8 else K.HOUSE
				# the lot spans w along the street and dpt away from it
				var along_x := absf(dir.x) > 0.5
				var bd := _new_building(c.x, c.y, w if along_x else dpt, dpt if along_x else w, -nrm, kind, null)
				bd.district = D.VALLE
				bd.base_y = VALLE_H + 0.05
				bd.style = _style_for(kind, D.VALLE)
				bd.floors = 2 if main or rng.randf() < 0.3 else 1
				bd.h = 3.4 * bd.floors + 1.2
				bd.roof = 1 if kind == K.HOUSE and rng.randf() < 0.5 else (2 if kind == K.HOUSE else 0)
				bd.ground_style = F.SHOP_BRICK if kind == K.SHOP else -1
				bd.name = "House" if kind == K.HOUSE else ""
				bd.door = Vector3(c.x - nrm.x * dpt * 0.5, bd.base_y, c.y - nrm.y * dpt * 0.5)
				bd.door_dir = Vector3(-nrm.x, 0, -nrm.y)
	# farmsteads along the country roads: a barn and a farmhouse on a flat yard
	for e in edge_pts.size():
		var nm := edge_name[e]
		if nm != "Dorado Highway" and nm != "Mesa Pass" and nm != "Sierra Road":
			continue
		var pts := edge_pts[e]
		var acc := 0.0
		var next_at := 140.0
		for k in range(1, pts.size() - 1):
			acc += Vector2(pts[k].x, pts[k].z).distance_to(Vector2(pts[k - 1].x, pts[k - 1].z))
			if acc < next_at or pts[k].z > -1880.0:
				continue
			next_at = acc + rng.randf_range(220.0, 320.0)
			var dir := Vector2(pts[k + 1].x - pts[k - 1].x, pts[k + 1].z - pts[k - 1].z).normalized()
			var nrm := Vector2(-dir.y, dir.x) * (1.0 if rng.randf() < 0.5 else -1.0)
			var c := Vector2(pts[k].x, pts[k].z) + nrm * 34.0
			if land_sdf(c.x, c.y) < 60.0 or _road_dist(c, []) < 26.0:
				continue
			if absf(c.x - VALLE_X) < 380.0 and absf(c.y - VALLE_Z) < 290.0:
				continue
			var yy := pts[k].y + 0.2
			_stamp_pad(c, 26.0, yy - 0.05)
			var drive := PackedVector3Array([Vector3(pts[k].x, pts[k].y, pts[k].z), Vector3(c.x, yy, c.y)])
			_stamp_corridor(drive, 2.5, 8.0)
			driveways.append(drive)
			var yaw := atan2(-nrm.x, -nrm.y)
			var barn := _new_building(c.x + dir.x * 12.0, c.y + dir.y * 12.0, 16.0, 22.0, -nrm, K.WAREHOUSE, null)
			barn.district = D.VALLE
			barn.yaw = yaw
			barn.base_y = yy
			barn.style = F.WAREHOUSE
			barn.h = 8.5
			barn.roof = 1
			barn.name = "Barn"
			barn.tint = Color(1.0, 0.72, 0.66)
			var fh := _new_building(c.x - dir.x * 14.0, c.y - dir.y * 14.0, 12.0, 10.0, -nrm, K.HOUSE, null)
			fh.district = D.VALLE
			fh.yaw = yaw
			fh.base_y = yy
			fh.style = F.VILLA_SHUTTERS
			fh.h = 6.0
			fh.floors = 2
			fh.roof = 2
			fh.name = "Farmhouse"
			fh.door = Vector3(fh.cx - nrm.x * 5.0, yy, fh.cz - nrm.y * 5.0)
			fh.door_dir = Vector3(-nrm.x, 0, -nrm.y)


## Ocean-drive look for the coast and the centre: pastel stucco (pink, peach, aqua, mint,
## lavender, lemon) and neon trim on the hotels, towers and bigger buildings by the beach.
const PASTELS := [Color(1.0, 0.72, 0.8), Color(1.0, 0.8, 0.66), Color(0.66, 0.92, 0.94), Color(0.72, 0.95, 0.8),
	Color(0.84, 0.76, 1.0), Color(1.0, 0.95, 0.7), Color(0.98, 0.98, 0.96)]

func _vice_style() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed + 303
	var stucco := [F.APT_BALCONY, F.APT_MODERN, F.HOTEL, F.VILLA_SHUTTERS, F.OFFICE_STONE, F.VILLA_GLASS]
	for bd in buildings:
		var d := bd.district
		var share := 0.0
		match d:
			D.BEACH:
				share = 0.45
			D.MIDTOWN:
				share = 0.2
			D.DOWNTOWN:
				share = 0.18
			D.NORTHSIDE, D.WESTBROOK:
				share = 0.05
			D.KEYS, D.PALM_MESA:
				share = 0.0
			_:
				continue
		if stucco.has(bd.style) and (d == D.BEACH or d == D.MIDTOWN or d == D.PALM_MESA or r.randf() < 0.5):
			var pc: Color = PASTELS[r.randi() % PASTELS.size()]
			bd.tint = pc.lerp(Color.WHITE, 0.15)
		var big := bd.h > 11.0
		if bd.kind == K.CLUB or (bd.kind == K.HOTEL and d == D.BEACH):
			share = 1.0
		if big and r.randf() < share:
			bd.neon = r.randi() % CityStyle.NEON.size()
