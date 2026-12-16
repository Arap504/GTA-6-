class_name Traffic
extends Node3D
## Ambient road traffic and parked cars.
##
## Moving cars are cheap "rail" agents travelling along the lanes of RoadGraph by arc length with
## the Intelligent Driver Model: car following, smooth stops at red/amber lights, give-way at
## unsignalised junctions, left turns that wait for a gap in oncoming traffic, no entering a
## junction box that is not clear, indicators before turns and lane changes, brake lights, night
## headlights, and going around parked or wrecked cars (adjacent lane, or the oncoming lane when it
## is free). Emergency vehicles run with sirens and do not wait at red lights.
##
## A rail car is one merged body mesh (wheels baked in at distance, spinning/steering wheels up
## close) plus a baked, unskinned driver: two or three draw calls. Near the player it carries a
## kinematic box so it is solid. Just before the player's vehicle would touch it (or when the
## player carjacks it, or an explosion goes off next to it) the agent is promoted to a full physics
## Vehicle that the same agent keeps driving through the vehicle's controls; it is demoted back to
## a rail car once far away and calm. Parked cars are static proxies promoted the same way.

enum Mode { RAIL, PHYS, PARKED }

const MIX := [["vantor", 18.0], ["pico", 16.0], ["terra", 14.0], ["ridge", 9.0], ["cab", 7.0], ["cargo", 7.0],
	["velo", 4.0], ["kestrel", 2.0], ["boxtruck", 4.5], ["bus", 3.0], ["vela", 5.0], ["ambulance", 0.7], ["police", 2.0]]
const PARK_MIX := [["vantor", 20.0], ["pico", 18.0], ["terra", 16.0], ["ridge", 10.0], ["cargo", 6.0], ["velo", 4.0],
	["kestrel", 2.0], ["vela", 4.0]]
const PRESET_COUNT := [12, 18, 26, 34]
const PRESET_RADIUS := [150.0, 180.0, 210.0, 240.0]
const PRESET_PARKED := [10, 16, 24, 32]
const TURN_W := [3.0, 1.3, 1.1, 0.15]
const COL_RADIUS := 70.0
const NEAR_LOD := 42.0
const THINK_NEAR := 70.0
const L_VEH := 2


class Agent:
	extends RefCounted
	var vid := ""
	var model: VehicleMesh.Model
	var bike := false
	var paint := Color.WHITE
	var paint2 := Color.WHITE
	var mode := 0
	var lane := -1
	var seg := 0
	var s := 0.0
	var v := 0.0
	var v_plan := 0.0
	var acc := 0.0
	var vf := 1.0
	var T := 1.4
	var amax := 1.6
	var bcomf := 2.6
	var gap0 := 2.4
	var half_len := 2.3
	var half_w := 0.95
	var wheelbase := 2.6
	var next1 := -1
	var next2 := -1
	var gap := 1e9
	var lead_v := 0.0
	var lead_obs := false
	var blocked_t := 0.0
	var stopped_t := 0.0
	var wait_t := 0.0
	var committed := false
	var lat := 0.0
	var lat_goal := 0.0
	var avoid_p := Vector3.ZERO
	var avoiding := false
	var slow_zone := false
	var veh: Vehicle = null
	var root: Node3D
	var body_mi: MeshInstance3D
	var driver_mi: MeshInstance3D
	var wheel_nodes: Array[Node3D] = []
	var wheel_mis: Array[MeshInstance3D] = []
	var col: AnimatableBody3D
	var near_lod := false
	var spin := 0.0
	var yaw := 0.0
	var yaw_rate := 0.0
	var lean := 0.0
	var ind := 0
	var lights := Vector4(-1, -1, -1, -1)
	var misc := Vector4(-1, -1, -1, -1)
	var wipe := Vector4(-1, -1, -1, -1)
	var wipe_off := 0.0
	var think_i := 0
	var think_acc := 0.0
	var len := 1.0          # cached data of the current lane
	var spd := 10.0
	var nspd := 10.0
	var straight := false
	var ldir := Vector3.FORWARD
	var dist := 0.0
	var pos := Vector3.ZERO
	var fwd := Vector3.FORWARD
	var basis := Basis()
	var look: Dictionary = {}
	var siren := false
	var dead := false
	var lat_err := 0.0
	var flip_t := 0.0
	var calm_t := 0.0
	var spot := -1
	var yielding := false


var graph: RoadGraph
var agents: Array[Agent] = []
var occ: Array = []                 # lane -> Array of agents sorted by s
var box := {}                       # junction node -> Array of agents on its connectors
var looks: Array[Dictionary] = []   # driver appearances (baked meshes prebuilt at load)
var cop_looks: Array[Dictionary] = [] # police drivers
var target_count := 18
var target_parked := 16
var radius := 180.0
var density := 1.0
var enabled := true

var _pool := {}                     # vid -> Array[Node3D]
# obstacles for this frame (struct of arrays): position, flat forward, half width, half length,
# velocity, person flag
var ob_p := PackedVector3Array()
var ob_f := PackedVector3Array()
var ob_hw := PackedFloat32Array()
var ob_hl := PackedFloat32Array()
var ob_v := PackedVector3Array()
var ob_person := PackedByteArray()
var _streamer: WorldStreamer
var _slow := 1.0
var _rng := RandomNumberGenerator.new()
var _frame := 0
var _cam: Camera3D
var _cam_p := Vector3.ZERO
var _cam_f := Vector3.FORWARD
var _focus := Vector3.ZERO
var _veh_agent := {}
var _first_fill := true
var _park_spots: Array = []         # [pos, yaw] candidate parking places
var _park_used := {}                # spot index -> agent
var _park_chunks := {}              # Vector2i -> PackedInt32Array of spot indices
var _night := false
var _wipers := Vector2.ZERO       # traffic wiper (period, sweep share) for the current rain, 0 = off
const WIPER_PARKED := Vector4(1000.0, 0.0, 1.0, 0.0)
var _col_shapes := {}
var _drivers := {}                  # "<look>|<clip>" -> ArrayMesh
var _mix_total := 0.0
var _park_total := 0.0
var _sirens: Array = []              # [pos, forward, speed] of emergency vehicles with sirens on


func _ready() -> void:
	name = "Traffic"
	_rng.randomize()
	for m: Array in MIX:
		_mix_total += float(m[1])
	for m: Array in PARK_MIX:
		_park_total += float(m[1])


## Driver looks and their baked seated meshes; runs on a worker thread behind the loading screen.
static func make_looks(count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in count:
		var lk := CharModel.random_look(9100 + i * 37)
		lk["height"] = 1.0
		out.append(lk)
	return out


static func prebake(lks: Array[Dictionary]) -> void:
	for lk in lks:
		CharModel.baked(lk, "drive")
		CharModel.baked(lk, "ride")


func setup(p_graph: RoadGraph, p_looks: Array[Dictionary], p_spots: Array) -> void:
	graph = p_graph
	looks = p_looks
	occ.resize(graph.pts.size())
	for i in occ.size():
		occ[i] = []
	apply_preset(Settings.preset)
	for sp: Array in p_spots:
		_add_park_spot(sp[0], sp[1])
	Game.traffic = self


func apply_preset(p: int) -> void:
	var i := clampi(p, 0, 3)
	target_count = PRESET_COUNT[i]
	radius = PRESET_RADIUS[i]
	target_parked = PRESET_PARKED[i]


# ====================================================================== main loop
var perf_ms := 0.0
var perf_max := 0.0


func _process(dt: float) -> void:
	if graph == null or not enabled or Game.player == null:
		return
	var t0 := Time.get_ticks_usec()
	_tick(dt)
	_pass_by(dt)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	perf_ms = lerpf(perf_ms, ms, 0.05)
	perf_max = maxf(perf_max * 0.995, ms)


## Cars driving past the listener: the recorded pass-by is started so that its loudest moment
## (2.5 s into the clip) lands when the car is closest.
var _pass_t := 0.0
var _pass_last := Vector3.ZERO
var _pass_cd := {}

func _pass_by(dt: float) -> void:
	_pass_t -= dt
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var lp := cam.global_position
	var lv := (lp - _pass_last) / maxf(dt, 0.001)
	_pass_last = lp
	if _pass_t > 0.0:
		return
	_pass_t = 0.2
	if Audio.playing_count("pass") >= 2:
		return
	var now := Time.get_ticks_msec() * 0.001
	for A in agents:
		if A.dead or A.veh != null or A.root == null or A.v < 8.0:
			continue
		var rel := A.pos - lp
		if rel.length_squared() > 90.0 * 90.0:
			continue
		var rv := A.fwd * A.v - lv
		rv.y = 0.0
		var v2 := rv.length_squared()
		if v2 < 49.0:
			continue
		var tc := -Vector2(rel.x, rel.z).dot(Vector2(rv.x, rv.z)) / v2
		if tc < 2.0 or tc > 2.7:
			continue
		var closest := (Vector2(rel.x, rel.z) + Vector2(rv.x, rv.z) * tc).length()
		if closest > 22.0 or now < float(_pass_cd.get(A, 0.0)):
			continue
		_pass_cd[A] = now + 8.0
		var vol := clampf(sqrt(v2) / 22.0, 0.45, 1.0) * clampf(1.4 - closest / 22.0, 0.4, 1.0)
		if Audio.play_on("pass", A.root, vol):
			break
	if _pass_cd.size() > 64:
		_pass_cd.clear()


func count(mode: int) -> int:
	var n := 0
	for A in agents:
		if not A.dead and A.mode == mode:
			n += 1
	return n


func _tick(dt: float) -> void:
	_frame += 1
	var pl := Game.player as Node3D
	_focus = pl.global_position
	_cam = get_viewport().get_camera_3d()
	if _cam:
		_cam_p = _cam.global_position
		_cam_f = -_cam.global_basis.z
	_night = Game.wenv != null and (float(Game.wenv.night) > 0.35 or float(Game.wenv.fog) > 0.5)
	_slow = 0.9 if Game.wenv != null and float(Game.wenv.wet) > 0.5 else 1.0
	var rain: float = float(Game.wenv.rain) if Game.wenv != null and not bool(Game.wenv.indoor) else 0.0
	_wipers = Vector2(0.95, 1.0) if rain > 0.75 else (Vector2(1.35, 1.0) if rain > 0.3 else (Vector2(3.6, 0.34) if rain > 0.06 else Vector2.ZERO))
	_night = _night or rain > 0.3     # headlights on in heavy rain as well
	_streamer = Game.streamer as WorldStreamer
	_gather_sirens()
	_gather_obstacles()
	_manage()
	for A in agents:
		if A.dead:
			continue
		A.dist = A.pos.distance_to(_focus)
		match A.mode:
			Mode.RAIL:
				_rail_update(A, dt)
			Mode.PHYS:
				_phys_think(A, dt)
			Mode.PARKED:
				_parked_update(A)
	_check_promotions()
	var k := agents.size() - 1
	while k >= 0:
		if agents[k].dead:
			agents.remove_at(k)
		k -= 1
	_first_fill = false


func _physics_process(dt: float) -> void:
	for A in agents:
		if A.mode == Mode.PHYS and not A.dead:
			_drive(A, dt)


# ====================================================================== population
func _time_density() -> float:
	if Game.wenv == null:
		return 1.0
	var h: float = Game.wenv.hours
	if h < 5.0:
		return 0.35
	if h < 7.0:
		return lerpf(0.35, 1.0, (h - 5.0) / 2.0)
	if h < 20.0:
		return 1.0
	if h < 23.0:
		return lerpf(1.0, 0.55, (h - 20.0) / 3.0)
	return 0.45


func _manage() -> void:
	var moving := 0
	var parked := 0
	for A in agents:
		if A.dead:
			continue
		if A.mode == Mode.PARKED:
			parked += 1
		else:
			moving += 1
		# despawn far / stuck agents nobody is looking at
		var far := A.dist > radius + 40.0
		var stale := A.stopped_t > 40.0 and A.mode == Mode.RAIL and not _in_view(A.pos, A.half_len)
		if A.mode == Mode.PARKED:
			far = A.dist > radius * 0.75 + 30.0
		if A.mode != Mode.PHYS and (stale or (far and (not _in_view(A.pos, A.half_len) or A.dist > radius + 120.0))):
			_remove(A)
		elif A.mode == Mode.PHYS and A.dist > radius + 60.0 and not _in_view(A.pos, A.half_len):
			_remove(A)
	var want := int(round(float(target_count) * density * _time_density()))
	var tries := 8 if _first_fill else 2
	if _first_fill:
		tries = want * 6
	var made := 0
	while moving + made < want and tries > 0:
		tries -= 1
		if _try_spawn():
			made += 1
	var want_p := int(round(float(target_parked) * density))
	var ptries := 30 if _first_fill else 2
	var pmade := 0
	while parked + pmade < want_p and ptries > 0:
		ptries -= 1
		if _try_park():
			pmade += 1


func _in_view(p: Vector3, r: float) -> bool:
	if _cam == null:
		return false
	var d := p - _cam_p
	if d.dot(_cam_f) < -r - 2.0:
		return false
	return _cam.is_position_in_frustum(p) or _cam.is_position_in_frustum(p + Vector3(0, 1.5, 0)) or d.length() < 12.0


func _pick_mix(mix: Array, total: float) -> String:
	var r := _rng.randf() * total
	for m: Array in mix:
		r -= float(m[1])
		if r <= 0.0:
			return m[0]
	return mix[0][0]


func _try_spawn() -> bool:
	var rmin := 30.0 if _first_fill else 95.0
	var ang := _rng.randf() * TAU
	var r := _rng.randf_range(rmin, radius)
	var p := _focus + Vector3(cos(ang) * r, 0, sin(ang) * r)
	var lanes: PackedInt32Array = graph.chunk_lanes.get(CityData.chunk_of(p.x, p.z), PackedInt32Array())
	if lanes.is_empty():
		return false
	var l := lanes[_rng.randi() % lanes.size()]
	var len := graph.length[l]
	if len < 12.0:
		return false
	var s := _rng.randf_range(4.0, len - 6.0)
	var q := graph.point(l, s)
	var d := q.distance_to(_focus)
	if d < rmin or d > radius:
		return false
	if not _first_fill and d < 150.0 and _in_view(q, 3.0):
		return false
	if not _lane_clear(l, s, 14.0):
		return false
	if q.distance_to(_focus) < 10.0:
		return false
	var vid := _pick_mix(MIX, _mix_total)
	var c: int = graph.cls[l]
	if (vid == "bus" or vid == "boxtruck") and c != CityStyle.RC.AVENUE and c != CityStyle.RC.BOULEVARD:
		vid = "vantor"
	var A := _new_agent(vid)
	A.mode = Mode.RAIL
	A.lane = l
	A.s = s
	A.seg = graph.seg_at(l, s)
	A.v = graph.speed[l] * A.vf * _rng.randf_range(0.6, 0.95)
	A.v_plan = A.v
	A.next1 = _pick(l)
	A.next2 = _pick(A.next1) if A.next1 >= 0 else -1
	_lane_cache(A)
	_occ_insert(A, l)
	_make_rail_visual(A)
	agents.append(A)
	_place(A, 0.016)
	return true


func _new_agent(vid: String) -> Agent:
	var A := Agent.new()
	A.vid = vid
	A.model = VehicleMesh.get_model(vid)
	var spec := VehicleSpecs.get_spec(vid)
	A.bike = int(spec["body"]) == VehicleSpecs.Body.BIKE
	if spec.has("paint"):
		A.paint = spec["paint"]
	else:
		A.paint = CityStyle.CAR_COLORS[_rng.randi() % CityStyle.CAR_COLORS.size()]
	A.paint2 = spec.get("paint2", Color(0.92, 0.92, 0.93))
	A.half_len = A.model.half_ext.z
	A.half_w = A.model.half_ext.x
	var zf := 0.0
	var zr := 0.0
	for w: Dictionary in A.model.wheels:
		var wp: Vector3 = w["pos"]
		zf = minf(zf, wp.z)
		zr = maxf(zr, wp.z)
	A.wheelbase = maxf(zr - zf, 1.2)
	var heavy := vid in ["bus", "boxtruck", "firetruck", "cargo"]
	A.vf = _rng.randf_range(0.86, 1.08) if not heavy else _rng.randf_range(0.78, 0.92)
	A.T = _rng.randf_range(1.1, 1.7) * (1.25 if heavy else 1.0)
	A.amax = _rng.randf_range(1.4, 2.2) * (0.6 if heavy else 1.0)
	A.bcomf = _rng.randf_range(2.2, 3.0)
	A.gap0 = _rng.randf_range(2.0, 3.0)
	if vid == "velo" or vid == "kestrel" or vid == "vela":
		A.vf *= 1.08
		A.amax *= 1.4
	A.siren = vid == "ambulance" and _rng.randf() < 0.5
	if A.siren:
		A.vf = 1.35
		A.amax = 2.4
	A.think_i = _rng.randi() % 30
	A.look = looks[_rng.randi() % looks.size()] if not looks.is_empty() else CharModel.random_look(_rng.randi())
	if (vid == "police" or vid == "police_suv") and not cop_looks.is_empty():
		A.look = cop_looks[_rng.randi() % cop_looks.size()]
	return A


func _remove(A: Agent) -> void:
	if A.dead:
		return
	A.dead = true
	_detach_lanes(A)
	if A.spot >= 0:
		_park_used.erase(A.spot)
		A.spot = -1
	if A.mode == Mode.PHYS and is_instance_valid(A.veh):
		_veh_agent.erase(A.veh)
		A.veh.queue_free()
		A.veh = null
	_release_visual(A)
	if A.driver_mi and is_instance_valid(A.driver_mi):
		A.driver_mi.queue_free()
		A.driver_mi = null


## Rail and parked cars within r of p vanish: a vehicle is about to be placed there (spawns,
## mission cars, respawns). Physics cars are left alone.
func clear_area(p: Vector3, r: float) -> void:
	for A in agents:
		if not A.dead and A.mode != Mode.PHYS and A.pos.distance_to(p) < r:
			_remove(A)


## Whether a rail or parked car sits within r of p (kerb spots for owned / delivered cars).
func occupied(p: Vector3, r: float) -> bool:
	var r2 := r * r
	for A in agents:
		if not A.dead and A.mode != Mode.PHYS and Vector2(A.pos.x - p.x, A.pos.z - p.z).length_squared() < r2:
			return true
	return false


func _detach_lanes(A: Agent) -> void:
	if A.lane >= 0:
		(occ[A.lane] as Array).erase(A)
		if graph.kind[A.lane] == RoadGraph.CONN:
			_box_remove(graph.node[A.lane], A)
	A.lane = -1


# ====================================================================== lanes bookkeeping
func _occ_insert(A: Agent, l: int) -> void:
	var arr: Array = occ[l]
	var i := 0
	while i < arr.size() and (arr[i] as Agent).s < A.s:
		i += 1
	arr.insert(i, A)
	if graph.kind[l] == RoadGraph.CONN:
		_box_add(graph.node[l], A)


func _box_add(n: int, A: Agent) -> void:
	if not box.has(n):
		box[n] = []
	(box[n] as Array).append(A)


func _box_remove(n: int, A: Agent) -> void:
	if box.has(n):
		(box[n] as Array).erase(A)


func _lane_clear(l: int, s: float, margin: float) -> bool:
	for B: Agent in occ[l]:
		if absf(B.s - s) < margin + B.half_len:
			return false
	return true


func _first(l: int) -> Agent:
	var arr: Array = occ[l]
	return arr[0] if not arr.is_empty() else null


func _pick(l: int) -> int:
	if l < 0:
		return -1
	var nx: PackedInt32Array = graph.next[l]
	if nx.is_empty():
		return -1
	if nx.size() == 1:
		return nx[0]
	var tot := 0.0
	for c in nx:
		tot += TURN_W[graph.turn[c]]
	var r := _rng.randf() * tot
	for c in nx:
		r -= TURN_W[graph.turn[c]]
		if r <= 0.0:
			return c
	return nx[nx.size() - 1]


## Moves the agent onto its next lane. Returns false when it ran out of road (removed).
func _advance(A: Agent) -> bool:
	var old := A.lane
	A.s -= graph.length[old]
	(occ[old] as Array).erase(A)
	if graph.kind[old] == RoadGraph.CONN:
		_box_remove(graph.node[old], A)
	var nl := A.next1
	if nl < 0:
		A.lane = -1
		if A.mode == Mode.PHYS:
			release(A)
		else:
			_remove(A)
		return false
	A.lane = nl
	A.seg = 0
	A.committed = false
	A.wait_t = 0.0
	A.next1 = A.next2 if A.next2 >= 0 else _pick(nl)
	A.next2 = _pick(A.next1)
	_lane_cache(A)
	_occ_insert(A, nl)
	return true


func _lane_cache(A: Agent) -> void:
	var l := A.lane
	A.len = graph.length[l]
	A.spd = graph.speed[l] * A.vf
	A.nspd = graph.speed[A.next1] * A.vf if A.next1 >= 0 else A.spd
	A.straight = graph.pts[l].size() == 2
	A.ldir = graph.dir_at(l, 0)


func _change_lane(A: Agent, nl: int) -> void:
	var old := A.lane
	(occ[old] as Array).erase(A)
	var right_shift := graph.right_lane[old] == nl
	var w: float = CityStyle.RC_LANE_W[graph.cls[old]]
	A.lane = nl
	A.s = clampf(A.s, 0.0, graph.length[nl] - 0.1)
	A.seg = graph.seg_at(nl, A.s)
	A.lat = (w if right_shift else -w) + A.lat
	A.lat_goal = 0.0
	A.ind = 2 if right_shift else 1
	A.next1 = _pick(nl)
	A.next2 = _pick(A.next1)
	A.committed = false
	_lane_cache(A)
	_occ_insert(A, nl)


# ====================================================================== obstacles
## Physical things rail cars must not drive into: the player, full-physics vehicles that are not
## our own agents, and agents that are swerving around something (into other lanes).
func _gather_obstacles() -> void:
	ob_p.clear()
	ob_f.clear()
	ob_hw.clear()
	ob_hl.clear()
	ob_v.clear()
	ob_person.clear()
	var pl := Game.player as Player
	if pl and pl.vehicle == null and pl.visible:
		add_obstacle(pl.global_position, Vector3.FORWARD, 0.45, 0.45, pl.velocity, true)
	if Game.vehicles:
		var r2 := (radius + 30.0) * (radius + 30.0)
		for v in Game.vehicles.list:
			if _veh_agent.has(v) and (_veh_agent[v] as Agent).mode == Mode.PHYS and not v.wrecked:
				continue
			var vp := v.global_position
			if vp.distance_squared_to(_focus) > r2:
				continue
			var b := v.global_basis
			var f := Vector3(-b.z.x, 0, -b.z.z).normalized()
			var he := v.model.half_ext
			add_obstacle(vp, f, he.x, he.z, v.linear_velocity, false)
	for A in agents:
		if A.avoiding and not A.dead:
			add_obstacle(A.pos, A.fwd, A.half_w, A.half_len, A.fwd * A.v, false)
	if Game.peds != null:
		Game.peds.road_obstacles(self, _focus, radius)
	if Game.police != null:
		Game.police.road_obstacles(self)


## Emergency vehicles running with sirens (traffic ahead of them pulls over).
func _gather_sirens() -> void:
	_sirens.clear()
	if Game.vehicles:
		for v in Game.vehicles.list:
			if v.siren_on and v.driver != null and v.fwd_speed > 3.0:
				var b := v.global_basis
				_sirens.append([v.global_position, Vector3(-b.z.x, 0, -b.z.z).normalized(), v.fwd_speed])
	for A in agents:
		if A.siren and not A.dead and A.mode == Mode.RAIL and A.v > 3.0:
			_sirens.append([A.pos, A.fwd, A.v])


func _siren_behind(A: Agent) -> bool:
	for S: Array in _sirens:
		var sp: Vector3 = S[0]
		var rel := A.pos - sp
		if rel.x * rel.x + rel.z * rel.z > 3025.0:
			continue
		var sf: Vector3 = S[1]
		if sf.dot(A.fwd) < 0.6:
			continue
		var along := rel.x * sf.x + rel.z * sf.z
		var side := absf(rel.x * sf.z - rel.z * sf.x)
		if along > 3.0 and along < 55.0 and side < 7.5:
			return true
	return false


func add_obstacle(p: Vector3, f: Vector3, hw: float, hl: float, vel: Vector3, person: bool) -> void:
	ob_p.append(p)
	ob_f.append(f)
	ob_hw.append(hw)
	ob_hl.append(hl)
	ob_v.append(vel)
	ob_person.append(1 if person else 0)


## Distance from the agent's front bumper to obstacle i inside its driving corridor (or 1e9).
func _obs_gap(A: Agent, i: int, look: float) -> float:
	var rel := ob_p[i] - A.pos
	var f := A.fwd
	var along := rel.x * f.x + rel.z * f.z
	var hw: float = ob_hw[i]
	var hl: float = ob_hl[i]
	var reach := maxf(hw, hl) + 0.5
	if along < -reach or along > look + reach or absf(rel.y) > 4.0:
		return 1e9
	var lat := rel.z * f.x - rel.x * f.z
	var cw := A.half_w + 0.45
	if absf(lat) > cw + reach + 0.5:
		return 1e9
	var r := Vector3(-f.z, 0, f.x)
	var amin := along
	if ob_person[i] == 1:
		if absf(lat) > cw + hw:
			return 1e9
		amin = along - hw
	else:
		var of: Vector3 = ob_f[i]
		# obstacle box extents along our forward / right axes
		var ofr := absf(of.x * r.x + of.z * r.z)
		var off := absf(of.x * f.x + of.z * f.z)
		var ext_l := hw * off + hl * ofr
		var ext_a := hw * ofr + hl * off
		if lat + ext_l < -cw or lat - ext_l > cw:
			return 1e9
		amin = along - ext_a
	if amin < -A.half_len:
		return 1e9
	return amin - A.half_len


# ====================================================================== rail agents


func _rail_update(A: Agent, dt: float) -> void:
	var near := A.dist < THINK_NEAR
	var every := 2 if A.dist < 45.0 else (3 if near else 5)
	A.think_acc += dt
	if (_frame + A.think_i) % every == 0:
		_think(A, A.think_acc)
		A.think_acc = 0.0
	_integrate(A, dt)
	if A.dead:
		return
	if near or _in_view(A.pos, A.half_len * 2.0) or (_frame + A.think_i) % 4 == 0:
		_place(A, dt)
	else:
		A.seg = graph.seg_at(A.lane, A.s, A.seg)
		A.pos = graph.pos_at(A.lane, A.s, A.seg)
	_update_collider(A)
	_push_lights(A)


func _idm(A: Agent) -> float:
	var vdes := A.spd
	var vn := A.nspd
	if vn < vdes:
		var d := maxf(A.len - A.s - A.half_len, 0.0)
		vdes = minf(vdes, sqrt(vn * vn + 1.4 * A.bcomf * d))
	if A.avoiding:
		vdes = minf(vdes, 7.0)
	if A.slow_zone:
		vdes = minf(vdes, 5.0)
	if A.yielding:
		vdes = minf(vdes, 2.2)
	vdes *= _slow
	var r := minf(A.v / maxf(vdes, 0.3), 1.6)
	r *= r
	var a := A.amax * (1.0 - r * r)
	if A.gap < 400.0:
		var dv := A.v - A.lead_v
		var ss := A.gap0 + maxf(0.0, A.v * A.T + A.v * dv / (2.0 * sqrt(A.amax * A.bcomf)))
		var g := maxf(A.gap, 0.05)
		a -= A.amax * (ss / g) * (ss / g)
	return clampf(a, -9.0, A.amax)


func _integrate(A: Agent, dt: float) -> void:
	var a := _idm(A)
	A.acc = a
	A.v = maxf(0.0, A.v + a * dt)
	if A.gap < 0.2:
		A.v = minf(A.v, maxf(A.lead_v, 0.0))
	A.gap -= (A.v - A.lead_v) * dt
	A.s += A.v * dt
	A.stopped_t = A.stopped_t + dt if A.v < 0.2 else 0.0
	var guard := 0
	while A.s > A.len and guard < 4:
		guard += 1
		if not _advance(A):
			return
	A.lat = move_toward(A.lat, A.lat_goal, dt * 1.15)
	if A.ind != 0 and A.lat == A.lat_goal and not A.avoiding and graph.kind[A.lane] == RoadGraph.ROAD and absf(A.lat) < 0.01:
		if A.next1 < 0 or graph.turn[A.next1] == RoadGraph.Turn.STRAIGHT or graph.length[A.lane] - A.s > 32.0:
			A.ind = 0


## Leader, stop line, junction and obstacle logic. Sets A.gap / A.lead_v.
func _think(A: Agent, dt: float) -> void:
	var l := A.lane
	var len := graph.length[l]
	var front := A.s + A.half_len
	var look := maxf(35.0, A.v * 4.0 + 12.0)
	var gap := 1e9
	var lv := 0.0
	var obs := false
	A.slow_zone = false
	# same-lane leader (lanes are kept sorted by s)
	var arr: Array = occ[l]
	var i := arr.find(A)
	if i >= 0 and i + 1 < arr.size():
		var B: Agent = arr[i + 1]
		if B.s < A.s:
			arr[i] = B
			arr[i + 1] = A
		else:
			gap = B.s - B.half_len - front
			lv = B.v
	# leaders further along the route
	if gap > 1e8:
		var dist := len - front
		var nl := A.next1
		var hop := 0
		while nl >= 0 and dist < look and hop < 2:
			var B := _first(nl)
			if B != null and B != A:
				gap = dist + B.s - B.half_len
				lv = B.v
				break
			dist += graph.length[nl]
			nl = A.next2 if hop == 0 else -1
			hop += 1
	# signals / give way
	if graph.kind[l] == RoadGraph.ROAD and not A.committed and graph.stop_s[l] < len - 0.01:
		var ds := graph.stop_s[l] - front
		if ds < -1.0:
			A.committed = true
		elif ds < look:
			var stop := false
			var n := graph.node[l]
			if graph.sig[l] == 1:
				var st := TrafficSignals.state(n, graph.axis[l])
				if A.siren:
					A.slow_zone = st != TrafficSignals.GREEN and ds < 25.0
				elif st == TrafficSignals.RED:
					stop = true
				elif st == TrafficSignals.YELLOW:
					stop = ds > A.v * A.v / 8.0 + 0.5
				if not stop and A.next1 >= 0 and graph.turn[A.next1] == RoadGraph.Turn.LEFT and _oncoming(A, l):
					stop = A.wait_t < 20.0
				if not stop and _box_conflict(n, l, A.next1):
					stop = true
			elif graph.junction[l] == 1:
				stop = _box_conflict(n, l, A.next1) or (_give_way(A, l) and A.wait_t < 12.0)
			if not stop and not _exit_clear(A):
				stop = true
			if stop:
				# IDM settles about gap0 behind its leader: put the virtual leader so that the
				# bumper ends up ~0.8 m short of the line
				var sg := maxf(ds + A.gap0 - 0.8, 0.0)
				if sg < gap:
					gap = sg
					lv = 0.0
					obs = false
				A.wait_t += dt
			elif ds < 2.0 + A.v * 0.6:
				A.committed = true
				A.wait_t = 0.0
	# emergency vehicle coming up behind: slow down and pull over to the right
	var was_yielding := A.yielding
	A.yielding = not A.siren and not _sirens.is_empty() and graph.kind[l] == RoadGraph.ROAD and _siren_behind(A)
	if A.yielding and not A.avoiding:
		A.lat_goal = -CityStyle.RC_LANE_W[graph.cls[l]] * 0.36 if graph.right_lane[l] < 0 else -0.7
		A.ind = 2
	elif was_yielding and A.lat_goal < 0.0 and not A.avoiding:
		A.lat_goal = 0.0
	# physical obstacles
	var lv_obs := 0.0
	var reach2 := (look + 8.0) * (look + 8.0)
	for oi in ob_p.size():
		if ob_p[oi].distance_squared_to(A.pos) > reach2:
			continue
		var g := _obs_gap(A, oi, look)
		if g < gap:
			gap = g
			var ov: Vector3 = ob_v[oi]
			lv = maxf(0.0, ov.x * A.fwd.x + ov.z * A.fwd.z)
			lv_obs = lv
			obs = true
	A.gap = gap
	A.lead_v = lv
	A.lead_obs = obs
	# going around things that are not moving
	if obs and gap < 9.0 and lv_obs < 0.5 and A.v < 0.6:
		A.blocked_t += dt
	else:
		A.blocked_t = maxf(0.0, A.blocked_t - dt * 0.5)
	if A.avoiding:
		if (A.avoid_p - A.pos).dot(A.fwd) < -(A.half_len + 5.0) or graph.kind[l] != RoadGraph.ROAD:
			A.avoiding = false
			A.lat_goal = 0.0
	elif A.blocked_t > (1.2 if A.siren else 3.0) and graph.kind[l] == RoadGraph.ROAD:
		_try_avoid(A)
	# indicators ahead of turns
	if A.next1 >= 0 and graph.kind[l] == RoadGraph.ROAD and len - A.s < 34.0:
		match graph.turn[A.next1]:
			RoadGraph.Turn.LEFT, RoadGraph.Turn.UTURN:
				A.ind = 1
			RoadGraph.Turn.RIGHT:
				A.ind = 2
	elif graph.kind[l] == RoadGraph.CONN and graph.turn[l] == RoadGraph.Turn.STRAIGHT and not A.avoiding:
		A.ind = 0


func _try_avoid(A: Agent) -> void:
	var l := A.lane
	for cand: int in [graph.left_lane[l], graph.right_lane[l]]:
		if cand >= 0 and _lane_clear(cand, A.s, 10.0):
			_change_lane(A, cand)
			A.blocked_t = 0.0
			return
	var rv := graph.reverse[l]
	if graph.nlanes[l] == 1 and rv >= 0 and _oncoming_clear(A, rv, 55.0):
		A.avoiding = true
		A.lat_goal = CityStyle.RC_LANE_W[graph.cls[l]] * 0.95
		A.avoid_p = A.pos + A.fwd * (A.gap + A.half_len + 2.0)
		A.ind = 1
		A.blocked_t = 0.0


## Opposite-direction lane has nobody coming within `dist` metres ahead of us.
func _oncoming_clear(A: Agent, rv: int, dist: float) -> bool:
	var len := graph.length[rv]
	var my := len - A.s
	for B: Agent in occ[rv]:
		if B.s > my - dist and B.s < my + 6.0:
			return false
	return true


## Oncoming traffic that a left turn has to wait for.
func _oncoming(A: Agent, l: int) -> bool:
	for o in graph.opposing[l]:
		var len := graph.length[o]
		for B: Agent in occ[o]:
			var d := len - B.s
			if d < 70.0 and B.v > 0.8 and d / maxf(B.v, 1.0) < 5.0:
				if B.next1 >= 0 and graph.turn[B.next1] == RoadGraph.Turn.LEFT and B.v < 3.0:
					continue
				return true
	var n := graph.node[l]
	if box.has(n):
		for B: Agent in box[n]:
			var c := B.lane
			if c >= 0 and graph.kind[c] == RoadGraph.CONN and graph.opposing[l].has(graph.src[c]) and graph.turn[c] != RoadGraph.Turn.LEFT:
				return true
	return false


## Someone in the junction box whose path crosses ours.
func _box_conflict(n: int, l: int, my_conn: int) -> bool:
	if not box.has(n):
		return false
	var my_axis: int = graph.axis[l]
	var my_left := my_conn >= 0 and graph.turn[my_conn] == RoadGraph.Turn.LEFT
	for B: Agent in box[n]:
		var c := B.lane
		if c < 0 or graph.kind[c] != RoadGraph.CONN:
			continue
		var bs: int = graph.src[c]
		if graph.edge[bs] == graph.edge[l]:
			continue
		if graph.sig[l] == 0:
			return true
		if graph.axis[bs] != my_axis:
			return true
		var b_left: bool = graph.turn[c] == RoadGraph.Turn.LEFT
		if my_left != b_left:
			return true
	return false


## Give way at unsignalised junctions to traffic on roads of the same or a bigger class.
func _give_way(A: Agent, l: int) -> bool:
	var n := graph.node[l]
	var mine: int = graph.cls[l]
	for o in graph.node_in[n]:
		if graph.edge[o] == graph.edge[l]:
			continue
		if graph.cls[o] < mine:
			continue
		var len := graph.length[o]
		for B: Agent in occ[o]:
			var d := len - B.s
			if d < 28.0 and B.v > 1.0:
				return true
	return false


## The lane after the junction has room for us (do not block the box).
func _exit_clear(A: Agent) -> bool:
	if A.next2 < 0:
		return true
	var B := _first(A.next2)
	if B == null:
		return true
	return B.s - B.half_len > A.half_len * 2.0 + 2.0 or B.v > 2.5


# ====================================================================== rail visuals
func _ahead(A: Agent, ds: float) -> Vector3:
	var l := A.lane
	var s := A.s + ds
	if s < 0.0:
		return graph.pos_at(l, 0.0, 0) + graph.dir_at(l, 0) * s
	if s <= graph.length[l]:
		return graph.pos_at(l, s, graph.seg_at(l, s, A.seg))
	s -= graph.length[l]
	var n1 := A.next1
	if n1 >= 0:
		if s <= graph.length[n1]:
			return graph.point(n1, s)
		s -= graph.length[n1]
		if A.next2 >= 0:
			return graph.point(A.next2, minf(s, graph.length[A.next2]))
		return graph.point(n1, graph.length[n1])
	var k := graph.pts[l].size() - 2
	return graph.pos_at(l, graph.length[l], k) + graph.dir_at(l, k) * s


func _place(A: Agent, dt: float) -> void:
	var l := A.lane
	A.seg = graph.seg_at(l, A.s, A.seg)
	var p := graph.pos_at(l, A.s, A.seg)
	var hb := maxf(A.wheelbase * 0.5, 0.8)
	var f3: Vector3
	if A.straight and A.s > hb and A.s < A.len - hb:
		f3 = A.ldir
	else:
		f3 = _ahead(A, hb) - _ahead(A, -hb)
		if f3.length_squared() < 1e-6:
			f3 = A.fwd
		f3 = f3.normalized()
	var flat := Vector3(f3.x, 0, f3.z).normalized()
	var right := Vector3(-flat.z, 0, flat.x)
	var pos := p - right * A.lat
	var yaw := atan2(-flat.x, -flat.z)
	if dt > 0.0:
		var yr := wrapf(yaw - A.yaw, -PI, PI) / dt
		A.yaw_rate = lerpf(A.yaw_rate, clampf(yr, -2.0, 2.0), minf(1.0, dt * 8.0))
	A.yaw = yaw
	var b := Basis.looking_at(f3, Vector3.UP)
	if A.bike:
		var target := clampf(atan(A.v * A.yaw_rate / 9.81), -0.6, 0.6)
		A.lean = lerpf(A.lean, target, minf(1.0, dt * 5.0))
		b = b * Basis(Vector3.BACK, A.lean)
	A.basis = b
	A.pos = pos
	A.fwd = flat
	if A.root:
		A.root.transform = Transform3D(b, pos)
		if A.near_lod or A.dist < NEAR_LOD + 4.0:
			_update_wheels(A, dt)


func _update_wheels(A: Agent, dt: float) -> void:
	var near := A.dist < (NEAR_LOD - 4.0 if A.near_lod else NEAR_LOD + 4.0)
	if near != A.near_lod:
		A.near_lod = near
		A.body_mi.mesh = A.model.proxy if near else A.model.proxy_w
		for w in A.wheel_nodes:
			w.visible = near
	if not near:
		return
	var steer := 0.0
	if A.v > 0.5:
		steer = -atan(A.wheelbase * A.yaw_rate / A.v)
	steer = clampf(steer, -0.6, 0.6)
	var r := 0.33
	if not A.model.wheels.is_empty():
		r = float((A.model.wheels[0] as Dictionary)["r"])
	A.spin = fposmod(A.spin - A.v / r * dt, TAU)
	for k in A.wheel_nodes.size():
		var wd: Dictionary = A.model.wheels[k]
		if bool(wd["steer"]):
			A.wheel_nodes[k].basis = Basis(Vector3.UP, -steer)
		var sb := Basis(Vector3.RIGHT, A.spin)
		A.wheel_mis[k].basis = sb * Vehicle.FLIP if int(wd["side"]) < 0 else sb


func _push_lights(A: Agent) -> void:
	var head := 1.0 if _night else 0.0
	var brk := 1.0 if (A.acc < -0.9 or (A.v < 0.3 and A.gap < 12.0)) else 0.0
	var l := Vector4(head, brk, float(A.ind), 0.0)
	var m := Vector4(0.0, 0.0, 1.0 if A.siren else 0.0, 1.0)
	if l != A.lights:
		A.lights = l
		_set_param(A, "lights", l)
	if m != A.misc:
		A.misc = m
		_set_param(A, "misc", m)
	# wipers run on the shader clock (negative period), each car at its own phase
	var wp := WIPER_PARKED if _wipers.x <= 0.0 else Vector4(A.wipe_off, -_wipers.x, _wipers.y, 0.0)
	if wp != A.wipe:
		A.wipe = wp
		if A.body_mi:
			A.body_mi.set_instance_shader_parameter("wiper", wp)


func _set_param(A: Agent, p: String, val: Variant) -> void:
	if A.body_mi:
		A.body_mi.set_instance_shader_parameter(p, val)
	for w in A.wheel_mis:
		w.set_instance_shader_parameter(p, val)


func _make_rail_visual(A: Agent) -> void:
	var pool: Array = _pool.get(A.vid, [])
	var root: Node3D
	if not pool.is_empty():
		root = pool.pop_back()
		root.visible = true
	else:
		root = Node3D.new()
		root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var bmi := MeshInstance3D.new()
		bmi.name = "Body"
		bmi.mesh = A.model.proxy_w
		bmi.visibility_range_end = 320.0
		root.add_child(bmi)
		for wd: Dictionary in A.model.wheels:
			var wn := Node3D.new()
			wn.position = wd["pos"]
			wn.visible = false
			root.add_child(wn)
			var wm := MeshInstance3D.new()
			wm.mesh = A.model.wheel_mesh_rear if bool(wd["rear"]) else A.model.wheel_mesh
			wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wm.visibility_range_end = NEAR_LOD + 20.0
			if int(wd["side"]) < 0:
				wm.basis = Vehicle.FLIP
			wn.add_child(wm)
		add_child(root)
	A.root = root
	A.body_mi = root.get_child(0) as MeshInstance3D
	A.body_mi.mesh = A.model.proxy_w
	A.near_lod = false
	A.wheel_nodes.clear()
	A.wheel_mis.clear()
	for k in range(1, root.get_child_count()):
		var wn := root.get_child(k) as Node3D
		if wn is MeshInstance3D or wn is AnimatableBody3D:
			continue
		wn.visible = false
		A.wheel_nodes.append(wn)
		A.wheel_mis.append(wn.get_child(0) as MeshInstance3D)
	A.lights = Vector4(-1, -1, -1, -1)
	A.misc = Vector4(-1, -1, -1, -1)
	A.wipe = Vector4(-1, -1, -1, -1)
	A.wipe_off = randf() * 9.0
	_set_param(A, "paint_col", A.paint)
	_set_param(A, "paint2_col", A.paint2)
	for i in 4:
		A.body_mi.set_instance_shader_parameter("dent%d" % i, Vector4.ZERO)
	# driver
	if A.mode != Mode.PARKED:
		if A.driver_mi == null:
			A.driver_mi = MeshInstance3D.new()
			A.driver_mi.mesh = CharModel.baked(A.look, "ride" if A.bike else "drive")
			A.driver_mi.material_override = CharModel.material()
			A.driver_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			A.driver_mi.visibility_range_end = 70.0 if not A.bike else 160.0
			CharModel.paint_instance(A.driver_mi, A.look)
		if A.driver_mi.get_parent():
			A.driver_mi.reparent(root, false)
		else:
			root.add_child(A.driver_mi)
		A.driver_mi.transform = _seat_xf(A.model)


static func _seat_xf(m: VehicleMesh.Model) -> Transform3D:
	if m.seats.is_empty():
		return Transform3D()
	var s: Dictionary = m.seats[0]
	var hip: Vector3 = s["hip"]
	var off := Vector3(0, 0.51, 0.05)
	match String(s["anim"]):
		"drive":
			off = Vector3(0, 0.48, 0.06)
		"ride":
			off = Vector3(0, 0.70, 0.0)
	return Transform3D(Basis(), hip - off)


func _release_visual(A: Agent) -> void:
	if A.col:
		A.col.queue_free()
		A.col = null
	if A.root == null:
		return
	if A.driver_mi and A.driver_mi.get_parent() == A.root:
		A.root.remove_child(A.driver_mi)
	A.root.visible = false
	var pool: Array = _pool.get(A.vid, [])
	if pool.size() < 6:
		pool.append(A.root)
		_pool[A.vid] = pool
	else:
		A.root.queue_free()
	A.root = null
	A.body_mi = null
	A.wheel_nodes.clear()
	A.wheel_mis.clear()


## Kinematic box near the player so rail cars are solid.
func _update_collider(A: Agent) -> void:
	if (_frame + A.think_i) % 8 != 0:
		return
	var want := A.dist < COL_RADIUS and A.root != null
	if want and _streamer and not _streamer.physics_ready_at(A.pos):
		want = false
	if want and A.col == null:
		var body := AnimatableBody3D.new()
		body.sync_to_physics = false
		body.collision_layer = L_VEH
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var he := A.model.half_ext
		var shape: BoxShape3D = _col_shapes.get(A.vid)
		if shape == null:
			shape = BoxShape3D.new()
			shape.size = Vector3(he.x * 2.0, he.y * 1.6, he.z * 2.0)
			_col_shapes[A.vid] = shape
		cs.shape = shape
		cs.position = Vector3(0, he.y * 0.9, 0)
		body.add_child(cs)
		body.set_meta("traffic_agent", true)
		A.root.add_child(body)
		A.col = body
	elif not want and A.col != null:
		A.col.queue_free()
		A.col = null


# ====================================================================== parked cars
## Candidate parking places: bays in parking-lot blocks, a ring of bays around the open lots of
## special blocks (shops, stations, the mall...) and a car in front of many houses. Pure data,
## computed on a worker thread during loading. Returns [[pos, yaw], ...].
static func park_spots(city: CityData) -> Array:
	var out: Array = []
	var r := RandomNumberGenerator.new()
	r.seed = city.seed + 77
	var y := CityData.BASE_H + CityData.CURB
	for b in city.blocks:
		if b.kind == 3:
			var w := b.x1 - b.x0
			var d := b.z1 - b.z0
			var along_x := w >= d
			var n_rows := maxi(1, int((d if along_x else w) / 14.0))
			for row in n_rows:
				var t := (float(row) + 0.5) / float(n_rows)
				var bays := int((w if along_x else d) / 2.9) - 2
				for k in bays:
					if r.randf() < 0.3:
						continue
					var u := 2.9 * (float(k) + 1.5)
					if along_x:
						out.append([Vector3(b.x0 + u, y, lerpf(b.z0 + 4.0, b.z1 - 4.0, t)), 0.0 if r.randf() < 0.5 else PI])
					else:
						out.append([Vector3(lerpf(b.x0 + 4.0, b.x1 - 4.0, t), y, b.z0 + u), PI * 0.5 if r.randf() < 0.5 else -PI * 0.5])
		elif b.kind == 5 and b.special != "" and not b.special.begins_with("park"):
			# buildings standing in this block (footprints to keep clear of)
			var rects: Array[Rect2] = []
			var doors: Array[Vector3] = []
			var c0 := CityData.chunk_of(b.x0, b.z0)
			var c1 := CityData.chunk_of(b.x1, b.z1)
			for cz in range(c0.y, c1.y + 1):
				for cx in range(c0.x, c1.x + 1):
					for id in city.chunk_buildings.get(Vector2i(cx, cz), PackedInt32Array()):
						var bd := city.buildings[id]
						var rr := bd.aabb_xz().grow(1.6)
						if rr.intersects(Rect2(b.x0, b.z0, b.x1 - b.x0, b.z1 - b.z0)) and not rects.has(rr):
							rects.append(rr)
							doors.append(bd.door)
			# bays along the inside of the lot edge, nose towards the edge
			var inset := 3.2
			var edges := [[Vector2(b.x0, b.z0 + inset), Vector2(b.x1, b.z0 + inset), PI], [Vector2(b.x0, b.z1 - inset), Vector2(b.x1, b.z1 - inset), 0.0],
				[Vector2(b.x0 + inset, b.z0), Vector2(b.x0 + inset, b.z1), -PI * 0.5], [Vector2(b.x1 - inset, b.z0), Vector2(b.x1 - inset, b.z1), PI * 0.5]]
			for eg: Array in edges:
				var a: Vector2 = eg[0]
				var e: Vector2 = eg[1]
				var len := a.distance_to(e)
				var n := int(len / 2.9)
				for k in range(2, n - 1):
					if r.randf() < 0.45:
						continue
					var q := a.lerp(e, float(k) / float(n))
					var foot := Rect2(q.x - 2.4, q.y - 2.4, 4.8, 4.8)
					var blocked := false
					for rr in rects:
						if rr.intersects(foot):
							blocked = true
							break
					if not blocked:
						for dp in doors:
							if Vector2(dp.x, dp.z).distance_to(q) < 6.0:
								blocked = true
								break
					if not blocked:
						var yaw: float = eg[2]
						if r.randf() < 0.3:
							yaw += PI
						out.append([Vector3(q.x, y, q.y), yaw])
	# a car in front of some houses (between the house and the street)
	for bd in city.buildings:
		if bd.kind != CityStyle.K.HOUSE or r.randf() < 0.45:
			continue
		var dd := bd.door_dir.normalized()
		var p := bd.door + dd * 3.6 + Vector3(-dd.z, 0, dd.x) * (3.0 if r.randf() < 0.5 else -3.0)
		var hit := city.building_at(p.x, p.z)
		if hit >= 0:
			continue
		var hit2 := city.building_at(p.x + dd.x * 2.4, p.z + dd.z * 2.4)
		if hit2 >= 0:
			continue
		p.y = maxf(bd.base_y, y)
		out.append([p, atan2(dd.x, dd.z) + (PI if r.randf() < 0.5 else 0.0)])
	for dw in city.driveways:
		if dw.size() < 2:
			continue
		var a: Vector3 = dw[0]
		var bpt: Vector3 = dw[dw.size() - 1]
		var dir := (bpt - a)
		if dir.length() < 6.0:
			continue
		var p := a.lerp(bpt, 0.55)
		p.y = city.height_at(p.x, p.z)
		var f := dir.normalized()
		out.append([p, atan2(-f.x, -f.z) + (PI if r.randf() < 0.5 else 0.0)])
	return out


func _add_park_spot(p: Vector3, yaw: float) -> void:
	var i := _park_spots.size()
	_park_spots.append([p, yaw])
	var c := CityData.chunk_of(p.x, p.z)
	var arr: PackedInt32Array = _park_chunks.get(c, PackedInt32Array())
	arr.append(i)
	_park_chunks[c] = arr


var _near_spots := PackedInt32Array()
var _near_spots_at := Vector3(1e9, 0, 0)


func _try_park() -> bool:
	if _park_spots.is_empty():
		return false
	if _near_spots_at.distance_to(_focus) > 40.0:
		# spots in the chunks around the player
		_near_spots_at = _focus
		_near_spots.clear()
		var c0 := CityData.chunk_of(_focus.x, _focus.z)
		var rc := int(ceil(radius * 0.75 / CityData.CHUNK))
		for dz in range(-rc, rc + 1):
			for dx in range(-rc, rc + 1):
				_near_spots.append_array(_park_chunks.get(c0 + Vector2i(dx, dz), PackedInt32Array()))
	if _near_spots.is_empty():
		return false
	var si := _near_spots[_rng.randi() % _near_spots.size()]
	if _park_used.has(si):
		return false
	var sp: Array = _park_spots[si]
	var q: Vector3 = sp[0]
	if q.distance_to(_focus) < 14.0 or q.distance_to(_focus) > radius * 0.75:
		return false
	if not _first_fill and _in_view(q, 3.0) and q.distance_to(_focus) < 120.0:
		return false
	# never on top of a real vehicle: the player's own cars, ones they left at the kerb, police
	if Game.vehicles != null and not (Game.vehicles as VehicleManager).near(q, 5.5).is_empty():
		return false
	var A := _new_agent(_pick_mix(PARK_MIX, _park_total))
	A.mode = Mode.PARKED
	A.spot = si
	A.v = 0.0
	_park_used[si] = A
	var yaw: float = sp[1]
	A.basis = Basis(Vector3.UP, yaw)
	A.fwd = -A.basis.z
	A.pos = q
	_make_rail_visual(A)
	A.root.global_transform = Transform3D(A.basis, q)
	A.lights = Vector4(-1, -1, -1, -1)
	_set_param(A, "lights", Vector4.ZERO)
	_set_param(A, "misc", Vector4(0.15, 0, 0, 0))
	if A.body_mi:
		A.body_mi.set_instance_shader_parameter("wiper", WIPER_PARKED)
	agents.append(A)
	return true


func _parked_update(A: Agent) -> void:
	_update_collider(A)
	var near := A.dist < NEAR_LOD
	if near != A.near_lod:
		A.near_lod = near
		# parked wheels never turn: keep the baked-wheel mesh at every distance
		A.body_mi.mesh = A.model.proxy_w


# ====================================================================== promotion
func _check_promotions() -> void:
	var pl := Game.player as Player
	if pl == null:
		return
	var pv: Vehicle = pl.vehicle
	if pv != null and is_instance_valid(pv) and not pv.freeze:
		_promote_near(pv)
	if Game.police != null:
		for v: Vehicle in Game.police.unit_vehicles():
			if v.global_position.distance_squared_to(_focus) < COL_RADIUS * COL_RADIUS:
				_promote_near(v)


## Promotes the cars a fast physics vehicle is about to touch (predicted box overlap).
func _promote_near(pv: Vehicle) -> void:
	var vel := pv.linear_velocity
	var spd := vel.length()
	var pp := pv.global_position
	var pb := pv.global_basis
	var pf := Vector2(-pb.z.x, -pb.z.z).normalized()
	var phe := pv.model.half_ext
	for A in agents:
		if A.dead or A.mode == Mode.PHYS:
			continue
		var d := A.pos.distance_to(pp)
		if d > 12.0 + spd * 0.7 + A.v * 0.7:
			continue
		var af := Vector2(A.fwd.x, A.fwd.z)
		for t: float in [0.0, 0.25, 0.5]:
			var c1 := Vector2(pp.x + vel.x * t, pp.z + vel.z * t)
			var ap := A.pos + A.fwd * (A.v * t)
			var c2 := Vector2(ap.x, ap.z)
			if _obb_overlap(c1, pf, Vector2(phe.x + 0.3, phe.z + 0.3), c2, af, Vector2(A.half_w + 0.3, A.half_len + 0.3)):
				promote(A)
				break


static func _obb_overlap(c1: Vector2, f1: Vector2, h1: Vector2, c2: Vector2, f2: Vector2, h2: Vector2) -> bool:
	var r1 := Vector2(-f1.y, f1.x)
	var r2 := Vector2(-f2.y, f2.x)
	var d := c2 - c1
	for ax: Vector2 in [f1, r1, f2, r2]:
		var p1 := h1.y * absf(f1.dot(ax)) + h1.x * absf(r1.dot(ax))
		var p2 := h2.y * absf(f2.dot(ax)) + h2.x * absf(r2.dot(ax))
		if absf(d.dot(ax)) > p1 + p2:
			return false
	return true


## Turns a rail / parked agent into a full physics vehicle (same place, speed and paint).
func promote(A: Agent) -> Vehicle:
	if A.mode == Mode.PHYS:
		return A.veh
	if Game.vehicles == null or A.dead:
		return null
	var b := Basis.looking_at(Vector3(A.fwd.x, 0, A.fwd.z) if A.bike else (A.basis * Vector3.FORWARD), Vector3.UP)
	if A.mode == Mode.PARKED:
		b = A.basis
	var v := Game.vehicles.spawn_xf(A.vid, Transform3D(b, A.pos + Vector3(0, 0.03, 0)), A.paint, A.paint2)
	v.linear_velocity = (b * Vector3.FORWARD) * A.v
	_veh_agent[v] = A
	v.tree_exiting.connect(_on_veh_gone.bind(A, v))
	if A.mode == Mode.PARKED:
		if A.spot >= 0:
			_park_used.erase(A.spot)
			A.spot = -1
		_release_visual(A)
		A.dead = true
		_veh_agent.erase(v)
		return v
	v.ai_driven = true
	v.driver = self
	v.start_engine()
	v.siren_on = A.siren
	v.sleeping = false
	if A.driver_mi:
		A.driver_mi.reparent(v.visual, false)
		A.driver_mi.transform = _seat_xf(A.model)
	_release_visual(A)
	A.mode = Mode.PHYS
	A.veh = v
	A.calm_t = 0.0
	A.flip_t = 0.0
	return v


func _on_veh_gone(A: Agent, v: Vehicle) -> void:
	_veh_agent.erase(v)
	if A.veh == v and not A.dead:
		A.veh = null
		A.driver_mi = null
		A.dead = true
		_detach_lanes(A)


## Physics agent gives up (crashed, flipped, burning, the player took the car): the vehicle stays
## where it is as an ordinary unoccupied vehicle.
func release(A: Agent) -> void:
	if A.dead:
		return
	var v := A.veh
	A.dead = true
	_detach_lanes(A)
	if v and is_instance_valid(v):
		_veh_agent.erase(v)
		v.ai_driven = false
		if v.driver == self:
			v.driver = null
		v.throttle = 0.0
		v.brake_in = 0.0
		v.steer_in = 0.0
		v.handbrake = true
		v.indicator = 0
		if A.driver_mi and is_instance_valid(A.driver_mi):
			var at := A.driver_mi.global_position
			A.driver_mi.queue_free()
			A.driver_mi = null
			if Game.peds != null:
				Game.peds.spawn_fleeing(A.look, at + v.global_basis.x * -1.2, v.global_position)
	A.veh = null


## A moving car within r metres of p that is heading towards it (pedestrians crossing without lights).
func car_coming(p: Vector3, r: float) -> bool:
	var r2 := r * r
	for A in agents:
		if A.dead or A.mode == Mode.PARKED or A.v < 1.0:
			continue
		var dx := p.x - A.pos.x
		var dz := p.z - A.pos.z
		if dx * dx + dz * dz < r2 and dx * A.fwd.x + dz * A.fwd.z > -4.0:
			return true
	return false


## Any (non-parked) car with a driver within r metres of p: someone who can phone the police.
func car_near(p: Vector3, r: float) -> bool:
	var r2 := r * r
	for A in agents:
		if not A.dead and A.mode != Mode.PARKED and A.pos.distance_squared_to(p) < r2:
			return true
	return false


## Gives a moving car to another controller (a patrol car joins a police pursuit): it becomes a
## full vehicle with its driver still in the seat and traffic forgets it.
## Returns [vehicle, driver mesh, driver look] or [].
func hand_over(A: Agent) -> Array:
	if A.dead or A.mode == Mode.PARKED:
		return []
	var v := promote(A)
	if v == null or not is_instance_valid(v):
		return []
	var mi := A.driver_mi
	A.dead = true
	_detach_lanes(A)
	_veh_agent.erase(v)
	A.veh = null
	A.driver_mi = null
	v.ai_driven = false
	v.driver = null
	return [v, mi, A.look]


## Agent of a promoted vehicle (null for ordinary vehicles).
func agent_of(v: Vehicle) -> Agent:
	return _veh_agent.get(v)


## Rail or parked car within reach of p that the player can take: promoted and handed over.
func take_near(p: Vector3, reach: float) -> Vehicle:
	var best: Agent = null
	var bd := reach
	for A in agents:
		if A.dead or A.mode == Mode.PHYS or (A.mode == Mode.RAIL and A.v > 3.0):
			continue
		if A.pos.distance_to(p) > A.half_len + reach + 1.0:
			continue
		var lp := Transform3D(A.basis, A.pos).affine_inverse() * p
		var he := A.model.half_ext
		var q := Vector3(maxf(absf(lp.x) - he.x, 0.0), 0.0, maxf(absf(lp.z) - he.z, 0.0))
		var d := q.length()
		if d < bd:
			bd = d
			best = A
	if best == null:
		return null
	var was_parked := best.mode == Mode.PARKED
	best.v = 0.0
	var v := promote(best)
	if v and not was_parked:
		release(best)
		Game.crime.emit("carjack", p, 1)
	elif v:
		Game.crime.emit("car_theft", p, 1)
	return v


## Called by explosions: nearby cars become physical so the blast can throw them.
func on_explosion(at: Vector3, r: float) -> void:
	for A in agents:
		if A.dead or A.mode == Mode.PHYS:
			continue
		if A.pos.distance_to(at) < r:
			var v := promote(A)
			if v:
				var dir := (v.global_position - at + Vector3(0, 1.0, 0)).normalized()
				v.apply_central_impulse(dir * v.mass * 6.0)
				var ag := agent_of(v)
				if ag:
					release(ag)
	if Game.peds != null:
		Game.peds.panic(at, r * 3.0)
		Game.peds.gawk_later(at, r * 5.0, 9.0)


# ====================================================================== physics agents
## Lane bookkeeping and decisions for a promoted agent (render rate).
func _phys_think(A: Agent, dt: float) -> void:
	var v := A.veh
	if v == null or not is_instance_valid(v):
		A.dead = true
		_detach_lanes(A)
		return
	var p := v.global_position
	A.pos = p
	var b := v.global_basis
	A.basis = b
	A.fwd = Vector3(-b.z.x, 0, -b.z.z).normalized()
	A.v = maxf(v.fwd_speed, 0.0)
	_project(A, p)
	if A.dead:
		return
	_think(A, dt)
	var a := _idm(A)
	A.acc = a
	A.v_plan = maxf(0.0, A.v + a * 0.7)
	A.lat = move_toward(A.lat, A.lat_goal, dt * 1.15)
	# give up when crashed, flipped, burning or far off the lane
	if v.wrecked or v.burn_t >= 0.0 or v.submerged > 0.3 or absf(A.lat_err) > 7.0 or v.health < 350.0:
		release(A)
		return
	if b.y.y < 0.4:
		A.flip_t += dt
		if A.flip_t > 1.5:
			release(A)
			return
	else:
		A.flip_t = 0.0
	# calm and far away again: back to a rail car
	var calm := absf(A.lat_err) < 1.3 and b.y.y > 0.9 and v.health > 600.0 and graph.kind[A.lane] == RoadGraph.ROAD
	A.calm_t = A.calm_t + dt if calm else 0.0
	if A.calm_t > 2.0 and A.dist > 85.0 and not _in_view(p, 3.0):
		_demote(A)
	v.indicator = A.ind
	v.siren_on = A.siren


## Closest point of the current lane (or the next one once past its end).
func _project(A: Agent, p: Vector3) -> void:
	var guard := 0
	while guard < 3:
		guard += 1
		var l := A.lane
		var P: PackedVector3Array = graph.pts[l]
		var C: PackedFloat32Array = graph.cum[l]
		var best_d := 1e9
		var best_s := A.s
		var best_k := A.seg
		var k0 := maxi(0, A.seg - 2)
		var k1 := mini(P.size() - 2, A.seg + 4)
		for k in range(k0, k1 + 1):
			var a := P[k]
			var ab := P[k + 1] - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			var q := a + ab * t
			var d := Vector2(q.x - p.x, q.z - p.z).length_squared()
			if d < best_d:
				best_d = d
				best_s = C[k] + ab.length() * t
				best_k = k
		A.seg = best_k
		A.s = best_s
		var dirv := graph.dir_at(l, best_k)
		var q2 := graph.pos_at(l, best_s, best_k)
		var rv := Vector3(-dirv.z, 0, dirv.x)
		A.lat_err = -(p - q2).dot(rv) - A.lat
		if A.s >= graph.length[l] - 0.05:
			A.s = graph.length[l] + 0.01
			if not _advance(A):
				return
			A.s = 0.0
			continue
		return


## Drives a promoted agent's vehicle: pure pursuit on the lane, speed from the IDM plan.
func _drive(A: Agent, _dt: float) -> void:
	var v := A.veh
	if v == null or not is_instance_valid(v) or A.lane < 0:
		return
	var spd := v.fwd_speed
	var la := clampf(absf(spd) * 0.85, 4.5, 15.0)
	var tgt := _ahead(A, la)
	var dirv := graph.dir_at(A.lane, A.seg)
	tgt += Vector3(dirv.z, 0, -dirv.x) * A.lat
	var local := v.global_transform.affine_inverse() * tgt
	var alpha := atan2(local.x, -local.z)
	var want := atan2(2.0 * A.wheelbase * sin(alpha), la)
	var lim := maxf(v._max_steer / (1.0 + spd * spd / 420.0), 0.12 * v._max_steer)
	v.steer_in = clampf(want / lim, -1.0, 1.0)
	var vt := A.v_plan
	if vt < 0.3 and absf(spd) < 0.8:
		v.throttle = 0.0
		v.brake_in = 0.0
		v.handbrake = true
		return
	v.handbrake = false
	var err := vt - spd
	if err > 0.0:
		v.throttle = clampf(err * 0.35 + 0.12, 0.0, 1.0)
		v.brake_in = 0.0
	else:
		v.throttle = 0.0
		v.brake_in = clampf(-err * 0.28, 0.0, 1.0) if spd > 0.5 else 0.0


func _demote(A: Agent) -> void:
	var v := A.veh
	if v == null or not is_instance_valid(v):
		return
	var spd := maxf(v.fwd_speed, 0.0)
	var dm := A.driver_mi
	if dm and dm.get_parent():
		dm.get_parent().remove_child(dm)
	_veh_agent.erase(v)
	v.queue_free()
	A.veh = null
	A.mode = Mode.RAIL
	A.v = spd
	A.lat = 0.0
	A.lat_goal = 0.0
	A.avoiding = false
	_lane_cache(A)
	_make_rail_visual(A)
	_place(A, 0.0)
