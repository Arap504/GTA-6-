class_name RoadGraph
extends RefCounted
## Lane-level road network for the traffic AI, built once from CityData (right-hand traffic).
## Road lanes run along every edge in both directions, offset from the centre line by the median
## and lane widths and trimmed to the junction boxes the chunk builder cuts. Connector lanes join
## them through every junction (straight, right turn from the kerb lane, left turn from the inner
## lane, U-turn at dead ends). A lane is a polyline with cumulative distances; agents travel along
## it by arc length. Also holds the pedestrian sidewalk network (corners, sidewalks, crosswalks).

enum { ROAD, CONN }
enum Turn { STRAIGHT, RIGHT, LEFT, UTURN }

const CROSSWALK := 4.6
const STOP_BACK := 0.7
const CONN_STEP := 1.4

var city: CityData

# ---- lanes (road lanes first, then connectors)
var pts: Array[PackedVector3Array] = []
var cum: Array[PackedFloat32Array] = []
var length := PackedFloat32Array()
var kind := PackedByteArray()
var edge := PackedInt32Array()          # road lanes: edge id, connectors: -1
var node := PackedInt32Array()          # road lanes: node at the END, connectors: junction node
var from_node := PackedInt32Array()     # road lanes: node at the start
var idx := PackedByteArray()            # lane index from the centre line (0 = inner)
var nlanes := PackedByteArray()         # lanes in this direction
var cls := PackedByteArray()
var speed := PackedFloat32Array()       # m/s
var stop_s := PackedFloat32Array()      # road lanes: stop line (arc length), = length when none
var axis := PackedByteArray()           # road lanes: signal axis of the approach (0 N-S, 1 E-W)
var sig := PackedByteArray()            # road lanes: 1 when the end node is signalised
var junction := PackedByteArray()       # road lanes: 1 when the end node has 3+ roads (yield there)
var turn := PackedByteArray()           # connectors: Turn
var src := PackedInt32Array()           # connectors: source road lane
var dst := PackedInt32Array()           # connectors: target road lane
var next: Array[PackedInt32Array] = []  # successors
var opposing: Array[PackedInt32Array] = []  # road lanes: approaches facing this one at the end node
var left_lane := PackedInt32Array()     # same direction neighbour towards the centre (-1 none)
var right_lane := PackedInt32Array()    # same direction neighbour towards the kerb (-1 none)
var reverse := PackedInt32Array()       # road lanes: inner lane of the opposite direction (-1 none)
var n_road := 0
var chunk_lanes := {}                   # Vector2i -> PackedInt32Array of road lanes
var node_in: Array[PackedInt32Array] = []   # road lanes ending at each node

# ---- pedestrian network: points on the sidewalks (corners of every block side) joined by
# sidewalk segments and crosswalks
var w_pos := PackedVector3Array()
var w_links: Array[PackedInt32Array] = []
var w_cross: Array[PackedInt32Array] = []   # per link: -1 sidewalk, else node*2 + road axis of a crosswalk
var chunk_walk := {}                    # Vector2i -> PackedInt32Array of walk points
var w_node := PackedInt32Array()        # junction each walk point (corner) belongs to
var w_sw := PackedVector2Array()        # sidewalk widths there: x = along N-S roads, y = along E-W roads


func build(p_city: CityData, cb: ChunkBuilder) -> void:
	city = p_city
	var ne := city.edge_pts.size()
	var nn := city.node_pos.size()
	node_in.resize(nn)
	for n in nn:
		node_in[n] = PackedInt32Array()
	var out_lanes: Array[PackedInt32Array] = []
	out_lanes.resize(nn)
	for n in nn:
		out_lanes[n] = PackedInt32Array()
	# ---------------- road lanes
	for e in ne:
		var P: PackedVector3Array = city.edge_pts[e]
		if P.size() < 2:
			continue
		var c: int = city.edge_cls[e]
		var L: int = CityStyle.RC_LANES[c]
		var W: float = CityStyle.RC_LANE_W[c]
		var M: float = CityStyle.RC_MEDIAN[c]
		var a: int = city.edge_a[e]
		var b: int = city.edge_b[e]
		var first := [-1, -1]
		for dir in 2:
			var Q := P.duplicate()
			var n0 := a
			var n1 := b
			if dir == 1:
				Q.reverse()
				n0 = b
				n1 = a
			var q_cum := _cumulate(Q)
			var total := q_cum[q_cum.size() - 1]
			var t0 := cb._trim(n0, e)
			var t1 := cb._trim(n1, e)
			if total - t0 - t1 < 2.0:
				continue
			var rights := _rights(Q)
			var prev := -1
			for i in L:
				var off := M * 0.5 + W * (float(i) + 0.5)
				var lp := _trimmed(Q, q_cum, rights, off, t0, total - t1)
				var l := _add_lane(lp, ROAD)
				edge[l] = e
				node[l] = n1
				from_node[l] = n0
				idx[l] = i
				nlanes[l] = L
				cls[l] = c
				speed[l] = CityStyle.RC_SPEED[c]
				var len := length[l]
				var signalised: bool = city.node_signal[n1] == 1
				var crosswalk := signalised and total - t0 - t1 > 14.0
				var deg := city.node_edges[n1].size()
				sig[l] = 1 if signalised else 0
				junction[l] = 1 if deg >= 3 else 0
				if crosswalk:
					stop_s[l] = maxf(len - CROSSWALK - STOP_BACK, len * 0.5)
				elif deg >= 3:
					stop_s[l] = maxf(len - STOP_BACK - 0.6, len * 0.5)
				else:
					stop_s[l] = len
				var d_end := _end_dir(lp)
				axis[l] = 0 if absf(d_end.z) > absf(d_end.x) else 1
				node_in[n1].append(l)
				out_lanes[n0].append(l)
				if prev >= 0:
					left_lane[l] = prev
					right_lane[prev] = l
				else:
					first[dir] = l
				prev = l
		if first[0] >= 0 and first[1] >= 0:
			reverse[first[0]] = first[1]
			reverse[first[1]] = first[0]
	n_road = pts.size()
	# ---------------- opposing approaches
	for l in n_road:
		var ops := PackedInt32Array()
		var d := _end_dir(pts[l])
		for o in node_in[node[l]]:
			if o != l and edge[o] != edge[l] and _end_dir(pts[o]).dot(d) < -0.7:
				ops.append(o)
		opposing[l] = ops
	# ---------------- connectors
	for n in nn:
		var ins := node_in[n]
		var outs := out_lanes[n]
		var dead_end := city.node_edges[n].size() == 1
		for li in ins:
			var made := 0
			var d_in := _end_dir(pts[li])
			var r_in := Vector3(-d_in.z, 0, d_in.x)
			for lo in outs:
				var same_edge := edge[lo] == edge[li]
				if same_edge and not dead_end:
					continue
				var d_out := _start_dir(pts[lo])
				var t := Turn.STRAIGHT
				if same_edge:
					t = Turn.UTURN
				elif d_in.dot(d_out) > 0.7:
					t = Turn.STRAIGHT
				elif r_in.dot(d_out) > 0.0:
					t = Turn.RIGHT
				else:
					t = Turn.LEFT
				var Li: int = nlanes[li]
				var Lo: int = nlanes[lo]
				var ok := false
				match t:
					Turn.STRAIGHT:
						ok = idx[lo] == mini(idx[li], Lo - 1)
					Turn.RIGHT:
						ok = idx[li] == Li - 1 and idx[lo] == Lo - 1
					Turn.LEFT:
						ok = idx[li] == 0 and idx[lo] == 0
					Turn.UTURN:
						ok = idx[li] == 0 and idx[lo] == 0
				if ok:
					_add_connector(n, li, lo, t)
					made += 1
			if made == 0:
				# corners of multi-lane roads etc: let every lane continue somewhere
				for lo in outs:
					if edge[lo] == edge[li] and not dead_end:
						continue
					if idx[lo] != mini(idx[li], nlanes[lo] - 1):
						continue
					var d_out := _start_dir(pts[lo])
					var t2 := Turn.STRAIGHT if d_in.dot(d_out) > 0.7 else (Turn.RIGHT if r_in.dot(d_out) > 0.0 else Turn.LEFT)
					_add_connector(n, li, lo, t2)
	# ---------------- spatial index of road lanes
	for l in n_road:
		var seen := {}
		var P: PackedVector3Array = pts[l]
		for k in P.size():
			var c := CityData.chunk_of(P[k].x, P[k].z)
			if not seen.has(c):
				seen[c] = true
				_index(chunk_lanes, c, l)
			if k + 1 < P.size():
				var steps := int(P[k].distance_to(P[k + 1]) / 32.0)
				for s in steps:
					var q := P[k].lerp(P[k + 1], float(s + 1) / float(steps + 1))
					var c2 := CityData.chunk_of(q.x, q.z)
					if not seen.has(c2):
						seen[c2] = true
						_index(chunk_lanes, c2, l)
	_build_walk(cb)


# ------------------------------------------------------------------ construction helpers
func _add_lane(p: PackedVector3Array, k: int) -> int:
	var l := pts.size()
	pts.append(p)
	var c := _cumulate(p)
	cum.append(c)
	length.append(maxf(c[c.size() - 1], 0.05))
	kind.append(k)
	edge.append(-1)
	node.append(-1)
	from_node.append(-1)
	idx.append(0)
	nlanes.append(1)
	cls.append(0)
	speed.append(10.0)
	stop_s.append(0.0)
	axis.append(0)
	sig.append(0)
	junction.append(0)
	turn.append(0)
	src.append(-1)
	dst.append(-1)
	next.append(PackedInt32Array())
	opposing.append(PackedInt32Array())
	left_lane.append(-1)
	right_lane.append(-1)
	reverse.append(-1)
	return l


func _add_connector(n: int, li: int, lo: int, t: int) -> void:
	var A: Vector3 = pts[li][pts[li].size() - 1]
	var B: Vector3 = pts[lo][0]
	var d_in := _end_dir(pts[li])
	var d_out := _start_dir(pts[lo])
	var chord := A.distance_to(B)
	var p := PackedVector3Array()
	if chord < 0.05:
		p.append(A)
		p.append(A + d_in * 0.05)
	else:
		var k := chord * (0.34 if t == Turn.STRAIGHT else 0.42)
		if t == Turn.UTURN:
			k = maxf(chord, 3.0) * 1.1
		var c1 := A + d_in * k
		var c2 := B - d_out * k
		var est := chord * (1.0 if t == Turn.STRAIGHT else 1.3) + (k if t == Turn.UTURN else 0.0)
		var steps := maxi(2, int(ceil(est / CONN_STEP)))
		for i in steps + 1:
			var u := float(i) / float(steps)
			var iu := 1.0 - u
			var q := A * (iu * iu * iu) + c1 * (3.0 * iu * iu * u) + c2 * (3.0 * iu * u * u) + B * (u * u * u)
			q.y = lerpf(A.y, B.y, u)
			p.append(q)
	var c := _add_lane(p, CONN)
	node[c] = n
	src[c] = li
	dst[c] = lo
	turn[c] = t
	var v := minf(speed[li], speed[lo])
	match t:
		Turn.RIGHT:
			v = minf(v, 6.5)
		Turn.LEFT:
			v = minf(v, 8.0)
		Turn.UTURN:
			v = minf(v, 4.0)
	speed[c] = v
	cls[c] = cls[li]
	nlanes[c] = 1
	next[c] = PackedInt32Array([lo])
	var nx := next[li]
	nx.append(c)
	next[li] = nx


static func _cumulate(p: PackedVector3Array) -> PackedFloat32Array:
	var c := PackedFloat32Array()
	c.resize(p.size())
	for k in range(1, p.size()):
		c[k] = c[k - 1] + p[k].distance_to(p[k - 1])
	return c


static func _rights(p: PackedVector3Array) -> PackedVector3Array:
	var r := PackedVector3Array()
	var n := p.size()
	r.resize(n)
	for k in n:
		var t := Vector3.ZERO
		if k > 0:
			t += (p[k] - p[k - 1]) * Vector3(1, 0, 1)
		if k < n - 1:
			t += (p[k + 1] - p[k]) * Vector3(1, 0, 1)
		t = t.normalized()
		r[k] = Vector3(-t.z, 0, t.x)
	return r


## Centre line `q` offset `off` metres to the right and cut to arc lengths [s0, s1].
static func _trimmed(q: PackedVector3Array, c: PackedFloat32Array, r: PackedVector3Array, off: float, s0: float, s1: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := q.size()
	out.append(_at(q, c, r, off, s0))
	for k in n:
		if c[k] > s0 + 0.3 and c[k] < s1 - 0.3:
			out.append(q[k] + r[k] * off)
	out.append(_at(q, c, r, off, s1))
	return out


static func _at(q: PackedVector3Array, c: PackedFloat32Array, r: PackedVector3Array, off: float, s: float) -> Vector3:
	var n := q.size()
	for k in range(1, n):
		if c[k] >= s:
			var t := (s - c[k - 1]) / maxf(c[k] - c[k - 1], 0.0001)
			return q[k - 1].lerp(q[k], t) + r[k - 1].lerp(r[k], t).normalized() * off
	return q[n - 1] + r[n - 1] * off


static func _end_dir(p: PackedVector3Array) -> Vector3:
	var n := p.size()
	var d := (p[n - 1] - p[n - 2]) * Vector3(1, 0, 1)
	return d.normalized() if d.length_squared() > 1e-8 else Vector3.FORWARD


static func _start_dir(p: PackedVector3Array) -> Vector3:
	var d := (p[1] - p[0]) * Vector3(1, 0, 1)
	return d.normalized() if d.length_squared() > 1e-8 else Vector3.FORWARD


static func _index(dict: Dictionary, c: Vector2i, id: int) -> void:
	var arr: PackedInt32Array = dict.get(c, PackedInt32Array())
	arr.append(id)
	dict[c] = arr


# ------------------------------------------------------------------ queries
## Segment index k with cum[k] <= s < cum[k+1], searching from a hint (agents keep a cursor).
func seg_at(l: int, s: float, hint := 0) -> int:
	var c: PackedFloat32Array = cum[l]
	var n := c.size()
	var k := clampi(hint, 0, n - 2)
	while k > 0 and c[k] > s:
		k -= 1
	while k < n - 2 and c[k + 1] < s:
		k += 1
	return k


func pos_at(l: int, s: float, k: int) -> Vector3:
	var p: PackedVector3Array = pts[l]
	var c: PackedFloat32Array = cum[l]
	var t := clampf((s - c[k]) / maxf(c[k + 1] - c[k], 0.0001), 0.0, 1.0)
	return p[k].lerp(p[k + 1], t)


func point(l: int, s: float) -> Vector3:
	return pos_at(l, s, seg_at(l, s))


func dir_at(l: int, k: int) -> Vector3:
	var p: PackedVector3Array = pts[l]
	return (p[k + 1] - p[k]).normalized()


## Nearest road lane to p within max_d (heading-aware when dir is given): [lane, s, dist] or [].
func nearest_lane(p: Vector3, max_d := 12.0, dir := Vector3.ZERO) -> Array:
	var c := CityData.chunk_of(p.x, p.z)
	var best: Array = []
	var bd := max_d
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for l: int in chunk_lanes.get(c + Vector2i(dx, dz), PackedInt32Array()):
				var P: PackedVector3Array = pts[l]
				var C: PackedFloat32Array = cum[l]
				for k in P.size() - 1:
					var a := P[k]
					var b := P[k + 1]
					var ab := b - a
					var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
					var q := a + ab * t
					var d := Vector2(q.x - p.x, q.z - p.z).length()
					if dir != Vector3.ZERO and ab.normalized().dot(dir) < 0.3:
						continue
					if d < bd:
						bd = d
						best = [l, C[k] + ab.length() * t, d]
	return best


# ------------------------------------------------------------------ pedestrian network
## Walk points sit on the sidewalks at the corners around every grid junction; consecutive
## corners along a road are joined by sidewalk links, corners across a road by crosswalks
## (signalised junctions) or plain crossings.
func _build_walk(cb: ChunkBuilder) -> void:
	var nn := city.node_pos.size()
	var corner := {}     # Vector3i(node, sx, sz) -> walk id
	var y := CityData.BASE_H + CityData.CURB
	for n in nn:
		if city.node_grid[n] != 1:
			continue
		var np := city.node_pos[n]
		var hx := cb.trim_hx[n]
		var hz := cb.trim_hz[n]
		# sidewalk widths of the roads meeting here
		var sw_x := 0.0
		var sw_z := 0.0
		for e in city.node_edges[n]:
			var d := cb._edge_dir_from(n, e)
			var sw: float = CityStyle.RC_SIDEWALK[city.edge_cls[e]]
			if absf(d.x) > absf(d.y):
				sw_z = maxf(sw_z, sw)
			else:
				sw_x = maxf(sw_x, sw)
		if sw_x <= 0.0 and sw_z <= 0.0:
			continue
		for sx: int in [-1, 1]:
			for sz: int in [-1, 1]:
				var p := Vector3(np.x + sx * (hx + maxf(sw_x, 2.0) * 0.5), y, np.z + sz * (hz + maxf(sw_z, 2.0) * 0.5))
				var w := w_pos.size()
				w_pos.append(p)
				w_links.append(PackedInt32Array())
				w_cross.append(PackedInt32Array())
				w_node.append(n)
				w_sw.append(Vector2(maxf(sw_x, 2.0), maxf(sw_z, 2.0)))
				corner[Vector3i(n, sx, sz)] = w
				_index(chunk_walk, CityData.chunk_of(p.x, p.z), w)
		var signalised: bool = city.node_signal[n] == 1
		# crossings: corners on either side of each road leaving the junction
		for e in city.node_edges[n]:
			var d := cb._edge_dir_from(n, e)
			if absf(d.x) > absf(d.y):
				# road runs east-west: crossing joins the north/south corners on that side (along z)
				var sx := 1 if d.x > 0 else -1
				_walk_link(corner[Vector3i(n, sx, -1)], corner[Vector3i(n, sx, 1)], n * 2 + 1 if signalised else -2)
			else:
				var sz := 1 if d.y > 0 else -1
				_walk_link(corner[Vector3i(n, -1, sz)], corner[Vector3i(n, 1, sz)], n * 2 + 0 if signalised else -2)
		# corners on a side with no road are joined by plain sidewalk (wrapping the block corner)
		var has := {}
		for e in city.node_edges[n]:
			var d := cb._edge_dir_from(n, e)
			has[Vector2i(signi(roundi(d.x)), signi(roundi(d.y)))] = true
		for sd: int in [-1, 1]:
			if not has.has(Vector2i(sd, 0)):
				_walk_link(corner[Vector3i(n, sd, -1)], corner[Vector3i(n, sd, 1)], -1)
			if not has.has(Vector2i(0, sd)):
				_walk_link(corner[Vector3i(n, -1, sd)], corner[Vector3i(n, 1, sd)], -1)
	# sidewalks along grid edges
	for e in city.edge_pts.size():
		var a: int = city.edge_a[e]
		var b: int = city.edge_b[e]
		if city.node_grid[a] != 1 or city.node_grid[b] != 1:
			continue
		if CityStyle.RC_SIDEWALK[city.edge_cls[e]] <= 0.0:
			continue
		var d := cb._edge_dir_from(a, e)
		for sd: int in [-1, 1]:
			var ka: Vector3i
			var kb: Vector3i
			if absf(d.x) > absf(d.y):
				var s := 1 if d.x > 0 else -1
				ka = Vector3i(a, s, sd)
				kb = Vector3i(b, -s, sd)
			else:
				var s := 1 if d.y > 0 else -1
				ka = Vector3i(a, sd, s)
				kb = Vector3i(b, sd, -s)
			if corner.has(ka) and corner.has(kb):
				_walk_link(corner[ka], corner[kb], -1)


func _walk_link(a: int, b: int, cross: int) -> void:
	if a == b or w_links[a].has(b):
		return
	w_links[a].append(b)
	w_cross[a].append(cross)
	w_links[b].append(a)
	w_cross[b].append(cross)


func nearest_walk(p: Vector3, max_d := 60.0) -> int:
	var c := CityData.chunk_of(p.x, p.z)
	var best := -1
	var bd := max_d * max_d
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for w: int in chunk_walk.get(c + Vector2i(dx, dz), PackedInt32Array()):
				var d := Vector2(w_pos[w].x - p.x, w_pos[w].z - p.z).length_squared()
				if d < bd:
					bd = d
					best = w
	return best
