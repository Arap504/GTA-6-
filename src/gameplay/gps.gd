class_name Gps
extends Node
## Route guidance: A* over the city's road network (junction graph, edges weighted by length, or
## by travel time when driving), a world-space route polyline for the minimap and the map,
## turn-by-turn instructions with street names, off-route rerouting, arrival, and a light beam
## marking the destination in the world.

signal changed            # route set, recomputed or cleared
signal arrived(name: String)

const OFF_ROUTE := 38.0   # m from the route before planning again
const ARRIVE_DRIVE := 26.0
const ARRIVE_FOOT := 9.0
const TURN_MIN := 0.6     # rad (~35 deg): smaller bends at junctions are "continue"
# relative speed per road class (LOCAL, AVENUE, BOULEVARD, HIGHWAY, HILL, SERVICE, TUNNEL, BRIDGE)
const SPEED := [1.0, 1.2, 1.35, 1.7, 0.9, 0.75, 1.35, 1.45]

enum Turn { CONTINUE, LEFT, RIGHT, UTURN, ARRIVE, START }

var map: MapData
var city: CityData
var active := false
var target := Vector3.ZERO
var target_name := ""
var target_cat := ""
var route := PackedVector3Array()     # from the player's position to the destination
var route_s := PackedFloat32Array()   # distance along the route at each point
var turns: Array[Dictionary] = []     # {s, turn: Turn, street, pos}
var progress := 0.0                   # distance along the route the player has covered
var remaining := 0.0
var next: Dictionary = {}             # the upcoming instruction
var next_dist := 0.0
var street := ""                      # street the player is on
var _seg := 0
var _off_t := 0.0
var _cool := 0.0
var _tick := 0.0
var _driving := false
var _beacon: Node3D


func setup(p_map: MapData) -> void:
	map = p_map
	city = p_map.city
	name = "Gps"


## Starts guidance to pos. Returns false when no route could be planned.
func set_target(pos: Vector3, p_name := "", cat := "") -> bool:
	target = Vector3(pos.x, city.surface_y(pos.x, pos.z), pos.z)
	target_name = p_name if p_name != "" else "Waypoint"
	target_cat = cat
	active = true
	_cool = 0.0
	_plan(_player_pos())
	_place_beacon()
	changed.emit()
	return not route.is_empty()


func clear() -> void:
	active = false
	route = PackedVector3Array()
	route_s = PackedFloat32Array()
	turns.clear()
	next = {}
	remaining = 0.0
	if _beacon:
		_beacon.queue_free()
		_beacon = null
	changed.emit()


func _player_pos() -> Vector3:
	var pl: Player = Game.player
	if pl == null:
		return Vector3.ZERO
	if pl.indoors and Game.main and Game.main.get("interiors"):
		return Game.main.interiors.door_pos
	return pl.global_position


func _process(dt: float) -> void:
	if not active or Game.player == null:
		return
	_cool -= dt
	_tick -= dt
	if _tick > 0.0:
		return
	_tick = 0.2
	var pl: Player = Game.player
	var p := _player_pos()
	var drive := pl.state == Player.St.VEHICLE
	if drive != _driving and _cool <= 0.0:
		_driving = drive
		_plan(p)
		changed.emit()
	_track(p)
	var arrive_r := ARRIVE_DRIVE if drive else ARRIVE_FOOT
	if Vector2(p.x - target.x, p.z - target.z).length() < arrive_r or (remaining < arrive_r * 0.6 and route.size() > 1):
		var n := target_name
		clear()
		Game.notify.emit(tr("Arrived") + "  ·  " + tr(n), "map-pin")
		arrived.emit(n)
		return
	if _off_t > 1.2 and _cool <= 0.0:
		_plan(p)
		changed.emit()


## Finds the player's place along the route: covered distance, remaining distance, next turn.
func _track(p: Vector3) -> void:
	if route.size() < 2:
		remaining = Vector2(p.x - target.x, p.z - target.z).length()
		return
	var q := Vector2(p.x, p.z)
	var best_d := 1e9
	var best_s := progress
	var best_i := _seg
	var i0 := maxi(0, _seg - 3)
	var i1 := mini(route.size() - 1, _seg + 40)
	for i in range(i0, i1):
		var a := Vector2(route[i].x, route[i].z)
		var ab := Vector2(route[i + 1].x, route[i + 1].z) - a
		var l2 := ab.length_squared()
		var t := 0.0 if l2 < 0.0001 else clampf((q - a).dot(ab) / l2, 0.0, 1.0)
		var d := (a + ab * t).distance_to(q)
		if d < best_d - 0.5:
			best_d = d
			best_i = i
			best_s = route_s[i] + (route_s[i + 1] - route_s[i]) * t
	_seg = best_i
	progress = best_s
	remaining = route_s[route_s.size() - 1] - progress
	_off_t = _off_t + 0.2 if best_d > OFF_ROUTE else 0.0
	next = {}
	for tr in turns:
		if float(tr["s"]) > progress + 3.0 and int(tr["turn"]) != Turn.CONTINUE:
			next = tr
			break
	next_dist = float(next.get("s", 0.0)) - progress
	street = ""
	for k in range(turns.size() - 1, -1, -1):
		if float(turns[k]["s"]) <= progress + 3.0:
			street = String(turns[k]["street"])
			break


# ------------------------------------------------------------------ planning
func _plan(from: Vector3) -> void:
	_cool = 2.5
	_off_t = 0.0
	_seg = 0
	progress = 0.0
	route = PackedVector3Array()
	route_s = PackedFloat32Array()
	turns.clear()
	_driving = Game.player != null and (Game.player as Player).state == Player.St.VEHICLE
	var s := map.nearest_edge(from, 400.0)
	var g := map.nearest_edge(target, 700.0)
	var pts := PackedVector3Array()
	var edges: Array = []          # [edge, from node] in travel order (whole edges)
	var e0: int = s[0]
	var e1: int = g[0]
	if e0 < 0 or e1 < 0:
		pts.append(from)
		pts.append(target)
		_finish(pts, [])
		return
	var s0: float = s[4]
	var s1: float = g[4]
	if e0 == e1:
		pts.append(from)
		pts.append_array(_part(e0, s0, s1))
		pts.append(target)
		_finish(pts, [])
		return
	var res := _astar(e0, s0, e1, s1, g[5])
	if res.is_empty():
		pts.append(from)
		pts.append(target)
		_finish(pts, [])
		return
	# res: [start node, path edges [[edge, from node]...], end node]
	var n_start: int = res[0]
	edges = res[1]
	var n_end: int = res[2]
	pts.append(from)
	pts.append_array(_part(e0, s0, 0.0 if city.edge_a[e0] == n_start else map.edge_len[e0]))
	var marks: Array = []     # route point index of each junction + edge leaving it
	marks.append([pts.size() - 1, -1, e0])
	for pe: Array in edges:
		var e: int = pe[0]
		var fromn: int = pe[1]
		var P: PackedVector3Array = city.edge_pts[e]
		marks.append([pts.size() - 1, fromn, e])
		if city.edge_a[e] == fromn:
			for k in range(1, P.size()):
				pts.append(P[k])
		else:
			for k in range(P.size() - 2, -1, -1):
				pts.append(P[k])
	marks.append([pts.size() - 1, n_end, e1])
	var tail := _part(e1, 0.0 if city.edge_a[e1] == n_end else map.edge_len[e1], s1)
	for k in range(1, tail.size()):
		pts.append(tail[k])
	pts.append(target)
	_finish(pts, marks)


## Points of edge e between arc lengths sa and sb (either direction), both ends included.
func _part(e: int, sa: float, sb: float) -> PackedVector3Array:
	var P: PackedVector3Array = city.edge_pts[e]
	var out := PackedVector3Array()
	var acc := PackedFloat32Array()
	acc.resize(P.size())
	acc[0] = 0.0
	for i in range(1, P.size()):
		acc[i] = acc[i - 1] + Vector2(P[i].x - P[i - 1].x, P[i].z - P[i - 1].z).length()
	out.append(_at(P, acc, sa))
	if sb >= sa:
		for i in P.size():
			if acc[i] > sa + 0.5 and acc[i] < sb - 0.5:
				out.append(P[i])
	else:
		for i in range(P.size() - 1, -1, -1):
			if acc[i] < sa - 0.5 and acc[i] > sb + 0.5:
				out.append(P[i])
	out.append(_at(P, acc, sb))
	return out


static func _at(P: PackedVector3Array, acc: PackedFloat32Array, s: float) -> Vector3:
	for i in range(1, P.size()):
		if acc[i] >= s:
			var seg := acc[i] - acc[i - 1]
			return P[i - 1].lerp(P[i], 0.0 if seg < 0.001 else (s - acc[i - 1]) / seg)
	return P[P.size() - 1]


func _cost(e: int) -> float:
	var L := map.edge_len[e]
	return L / float(SPEED[city.edge_cls[e]]) if _driving else L


## A* over junctions from a point on edge e0 (arc s0) to a point on edge e1 (arc s1).
## Returns [start node, [[edge, from node], ...], end node] or [] when unreachable.
func _astar(e0: int, s0: float, e1: int, s1: float, goal3: Vector3) -> Array:
	var nn := city.node_pos.size()
	var gcost := PackedFloat32Array()
	gcost.resize(nn)
	gcost.fill(1e20)
	var prev_e := PackedInt32Array()
	prev_e.resize(nn)
	prev_e.fill(-1)
	var closed := PackedByteArray()
	closed.resize(nn)
	var heap_k := PackedFloat32Array()
	var heap_n := PackedInt32Array()
	var vmax := float(SPEED.max()) if _driving else 1.0
	var goal := Vector2(goal3.x, goal3.z)    # straight-line distance keeps the estimate admissible
	var L0 := map.edge_len[e0]
	var k0 := _cost(e0) / maxf(L0, 0.001)
	var start := {city.edge_a[e0]: s0 * k0, city.edge_b[e0]: (L0 - s0) * k0}
	for n: int in start:
		var c: float = start[n]
		if c < gcost[n]:
			gcost[n] = c
			_push(heap_k, heap_n, c + _flat(city.node_pos[n]).distance_to(goal) / vmax, n)
	var L1 := map.edge_len[e1]
	var k1 := _cost(e1) / maxf(L1, 0.001)
	var end_a := city.edge_a[e1]
	var end_b := city.edge_b[e1]
	var best := 1e20
	var best_end := -1
	while heap_n.size() > 0:
		var n := _pop(heap_k, heap_n)
		if closed[n] == 1:
			continue
		closed[n] = 1
		if gcost[n] >= best:
			break
		if n == end_a and gcost[n] + s1 * k1 < best:
			best = gcost[n] + s1 * k1
			best_end = n
		if n == end_b and gcost[n] + (L1 - s1) * k1 < best:
			best = gcost[n] + (L1 - s1) * k1
			best_end = n
		for e: int in city.node_edges[n]:
			if e == e1 or e == e0:
				continue
			var m := city.edge_b[e] if city.edge_a[e] == n else city.edge_a[e]
			if closed[m] == 1:
				continue
			var c2 := gcost[n] + _cost(e)
			if c2 < gcost[m]:
				gcost[m] = c2
				prev_e[m] = e
				_push(heap_k, heap_n, c2 + _flat(city.node_pos[m]).distance_to(goal) / vmax, m)
	if best_end < 0:
		return []
	var path: Array = []
	var cur := best_end
	var guard := 0
	while prev_e[cur] >= 0 and guard < nn:
		var e := prev_e[cur]
		var other := city.edge_a[e] if city.edge_b[e] == cur else city.edge_b[e]
		path.push_front([e, other])
		cur = other
		guard += 1
	return [cur, path, best_end]


static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


static func _push(k: PackedFloat32Array, n: PackedInt32Array, key: float, node: int) -> void:
	k.append(key)
	n.append(node)
	var i := k.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if k[p] <= k[i]:
			break
		var tk := k[p]
		k[p] = k[i]
		k[i] = tk
		var tn := n[p]
		n[p] = n[i]
		n[i] = tn
		i = p


static func _pop(k: PackedFloat32Array, n: PackedInt32Array) -> int:
	var top := n[0]
	var last := k.size() - 1
	k[0] = k[last]
	n[0] = n[last]
	k.resize(last)
	n.resize(last)
	var i := 0
	while true:
		var l := i * 2 + 1
		if l >= last:
			break
		var c := l
		if l + 1 < last and k[l + 1] < k[l]:
			c = l + 1
		if k[i] <= k[c]:
			break
		var tk := k[c]
		k[c] = k[i]
		k[i] = tk
		var tn := n[c]
		n[c] = n[i]
		n[i] = tn
		i = c
	return top


## Cleans the polyline, measures it and derives the instructions at the junctions.
func _finish(raw: PackedVector3Array, marks: Array) -> void:
	# drop points closer than 1 m to the previous one, remembering where the junction marks went
	var remap := PackedInt32Array()
	remap.resize(raw.size())
	var pts := PackedVector3Array()
	for i in raw.size():
		if pts.is_empty() or Vector2(raw[i].x - pts[pts.size() - 1].x, raw[i].z - pts[pts.size() - 1].z).length() > 1.0:
			pts.append(raw[i])
		remap[i] = pts.size() - 1
	if pts.size() == 1:
		pts.append(raw[raw.size() - 1] + Vector3(0.01, 0, 0))
	var acc := PackedFloat32Array()
	acc.resize(pts.size())
	acc[0] = 0.0
	for i in range(1, pts.size()):
		acc[i] = acc[i - 1] + Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length()
	route = pts
	route_s = acc
	remaining = acc[acc.size() - 1]
	turns.clear()
	if not marks.is_empty():
		turns.append({"s": 0.0, "turn": Turn.START, "street": city.edge_name[int(marks[0][2])], "pos": pts[0]})
	for k in range(1, marks.size()):
		var m: Array = marks[k]
		var i: int = remap[int(m[0])]
		var node: int = m[1]
		var e: int = m[2]
		var nm := city.edge_name[e]
		var prev_name := String(turns[turns.size() - 1]["street"]) if not turns.is_empty() else ""
		var junction := node >= 0 and city.node_edges[node].size() >= 3
		if not junction:
			# the road just carries on (maybe under another name): no choice to make here
			if nm != prev_name:
				turns.append({"s": acc[i], "turn": Turn.CONTINUE, "street": nm, "pos": pts[i]})
			continue
		var ang := _bend(pts, acc, i)
		var t := Turn.CONTINUE
		if absf(ang) > 2.6:
			t = Turn.UTURN
		elif absf(ang) > TURN_MIN:
			t = Turn.RIGHT if ang > 0.0 else Turn.LEFT
		if t == Turn.CONTINUE and nm == prev_name:
			continue
		turns.append({"s": acc[i], "turn": t, "street": nm, "pos": pts[i]})
	turns.append({"s": acc[acc.size() - 1], "turn": Turn.ARRIVE, "street": target_name, "pos": target})
	_track(_player_pos())


## Signed heading change at route point i, measured over ~12 m either side (positive = right).
func _bend(pts: PackedVector3Array, acc: PackedFloat32Array, i: int) -> float:
	var a := i
	while a > 0 and acc[i] - acc[a] < 12.0:
		a -= 1
	var b := i
	while b < pts.size() - 1 and acc[b] - acc[i] < 12.0:
		b += 1
	if a == i or b == i:
		return 0.0
	var d1 := Vector2(pts[i].x - pts[a].x, pts[i].z - pts[a].z).normalized()
	var d2 := Vector2(pts[b].x - pts[i].x, pts[b].z - pts[i].z).normalized()
	# right of heading d (x east, z south) is (-d.y, d.x)
	return atan2(d1.x * d2.y - d1.y * d2.x, d1.dot(d2))


# ------------------------------------------------------------------ text
static func dist_text(m: float) -> String:
	if m >= 1000.0:
		return Lang.dec("%.1f km" % (m / 1000.0))
	if m >= 100.0:
		return "%d m" % (int(m / 10.0) * 10)
	return "%d m" % maxi(0, int(m))


static func turn_icon(t: int) -> String:
	match t:
		Turn.LEFT:
			return "arrow-left"
		Turn.RIGHT:
			return "arrow-right"
		Turn.UTURN:
			return "undo-2"
		Turn.ARRIVE:
			return "map-pin"
	return "arrow-up"


static func turn_text(tr: Dictionary) -> String:
	var st := String(tr.get("street", ""))
	match int(tr.get("turn", Turn.CONTINUE)):
		Turn.LEFT:
			return Lang.t("Turn left onto %s") % st if st != "" else Lang.t("Turn left")
		Turn.RIGHT:
			return Lang.t("Turn right onto %s") % st if st != "" else Lang.t("Turn right")
		Turn.UTURN:
			return Lang.t("Make a U-turn")
		Turn.ARRIVE:
			return Lang.t("Arrive at %s") % Lang.t(st)
		Turn.START:
			return Lang.t("Head along %s") % st
	return Lang.t("Continue onto %s") % st if st != "" else Lang.t("Continue")


# ------------------------------------------------------------------ world marker
func _place_beacon() -> void:
	if _beacon == null:
		_beacon = make_beacon(Color(0.36, 0.78, 1.0))
		get_tree().current_scene.add_child(_beacon)
	_beacon.global_position = target


## A soft vertical light beam with a glowing ring on the ground (route and mission markers).
static func make_beacon(col: Color, height := 70.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Beacon"
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.0))
	grad.set_color(1, Color(1, 1, 1, 1.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 4
	gt.height = 64
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(col.r, col.g, col.b, 0.55)
	m.albedo_texture = gt
	m.disable_fog = true
	m.disable_receive_shadows = true
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.9
	cm.bottom_radius = 1.3
	cm.height = height
	cm.radial_segments = 14
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	beam.material_override = m
	beam.position.y = height * 0.5
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rm.albedo_color = Color(col.r, col.g, col.b, 0.5)
	rm.disable_fog = true
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.6
	tm.outer_radius = 3.0
	tm.rings = 32
	tm.ring_segments = 4
	ring.mesh = tm
	ring.material_override = rm
	ring.scale = Vector3(1, 0.15, 1)
	ring.position.y = 0.12
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	return root
