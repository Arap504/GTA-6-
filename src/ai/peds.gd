class_name Peds
extends Node3D
## Pedestrians. People walk the sidewalk network (block corners joined by sidewalks and
## crosswalks), wait at the kerb for the walk signal or a gap in traffic, sit on benches, at bus
## stops and cafe tables, look into shop windows, go in and out of buildings, take phone calls,
## chat in pairs and sunbathe on the beach. They step out of the way of cars, flee and cower from
## danger and get knocked down when hit. Who is about depends on the hour (commuters, shoppers,
## tourists, joggers, locals) and the weather.
##
## Cost: rendering is GPU-skinned MultiMesh (see Crowd), one instance per person and a draw call
## per body variant; the CPU only moves points along polylines. Thinking is level-of-detail by
## distance, and only people close to the player get a collision capsule.

enum St { WALK, WAIT, CROSS, GOTO, ACT, BACK, FLEE, COWER, DODGE, AIR, DOWN, GETUP }
enum Act { NONE, SIT, WINDOW, CHAT, PHONE, BEACH, ENTER, STAND, GAWK }
enum Kind { LOCAL, COMMUTER, SHOPPER, TOURIST, JOGGER }

const PRESET_COUNT := [20, 30, 40, 52]
const PRESET_RADIUS := [60.0, 70.0, 85.0, 100.0]
const L_PED := 4
const BODIES := 8
const DODGE_SHARE := 0.3
const STRIDE := 20
const SIDEWALK_Y := CityData.BASE_H + CityData.CURB
const ROAD_Y := CityData.BASE_H
const SPOT_CAP := {"bench": 2, "busstop": 3, "cafe": 2, "window": 1, "chat": 2, "beach": 1, "door": 6}
# per St: whether the state moves the person (gets avoidance)
const MOVING := [1, 0, 1, 1, 0, 1, 1, 0, 1, 0, 0, 0]
const LYING := 1.53          # body pitch of someone lying on their back (rad)


class Ped:
	var look := 0
	var var_i := 0
	var col := Color()
	var props := 0
	var umb_roll := 1.0          # below the rain's umbrella share: carries one in the rain
	var hs := 1.0
	var kind := 0
	var pos := Vector3.ZERO
	var yaw := 0.0
	var vel := Vector3.ZERO
	var st := 0
	# animation (cross-fades between clips)
	var clip := 0
	var t := 0.0
	var prev_clip := 0
	var prev_t := 0.0
	var fade := 1.0
	var fade_rate := 4.0
	var loco := 1                # walking clip of this person
	var pitch := 0.0
	var drop := 0.0
	var alert := randf()         # below DODGE_SHARE: notices a speeding car and jumps aside
	# route on the walk network: link wa -> wb
	var wa := -1
	var wb := -1
	var la := Vector3.ZERO
	var ldir := Vector3.FORWARD
	var lout := Vector3.RIGHT
	var llen := 1.0
	var lcross := -1
	var curb := 0.0
	var u := 0.5
	var lat := 0.0
	var s := 0.0
	var gy := SIDEWALK_Y
	var spd := 1.35
	var base_spd := 1.35
	var on_road := false
	var off := false
	# goals and activities
	var goal := Vector3.ZERO
	var goal_yaw := 0.0
	var act := 0
	var spot := -1
	var timer := 0.0
	var sub := 0.0
	var next_look := 3.0
	var partner: Ped = null
	var danger := Vector3.ZERO
	var hurt := false
	var dist := 0.0
	var think_i := 0
	var acc := 0.0
	var dead := false
	var body := -1
	var aclip := 0               # clip to play once arrived at an activity


var graph: RoadGraph
var city: CityData
var looks: Array[Dictionary] = []
var peds: Array[Ped] = []
var enabled := true
var target_count := 22
var radius := 75.0
var perf_ms := 0.0
var perf_max := 0.0

var _rng := RandomNumberGenerator.new()
var _frame := 0
var _first_fill := true
var _manage_t := 0.0
var _focus := Vector3.ZERO
var _has_cam := false
var _cam_p := Vector3.ZERO
var _cam_f := Vector3.FORWARD
var _cam_cos := 0.5
var _vars: Array = []                 # per body variant: [MultiMesh, MultiMeshInstance3D, buffer, capacity, last count]
var _look_var := PackedInt32Array()
var _spot_used := {}
var _near_walk := PackedInt32Array()
var _near_spots := PackedInt32Array()
var _near_at := Vector3(1e9, 0, 0)
var _bodies: Array[RID] = []
var _shapes: Array[RID] = []
var _body_ped: Array = []
var _threats: Array = []              # [pos, right, fwd, half x, half z, velocity, player driven, vehicle]
var _near: Array[Ped] = []
var _hours := 12.0
var _rain := 0.0
var _pl_pos := Vector3.ZERO
var _pl_vel := Vector3.ZERO
var _pl_foot := true
var _gawk_t := -100.0
var _gawk_at := Vector3.ZERO


func _ready() -> void:
	name = "Peds"
	_rng.randomize()


func setup(p_graph: RoadGraph, p_city: CityData, p_looks: Array[Dictionary]) -> void:
	graph = p_graph
	city = p_city
	looks = p_looks
	var mat := Crowd.material()
	var keys := {}
	for lk in looks:
		var key := Crowd.mesh_key(lk)
		if not keys.has(key):
			keys[key] = _vars.size()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = Crowd.mesh_for(lk)
			mm.instance_count = 4
			mm.visible_instance_count = 0
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = mat
			add_child(mi)
			var buf := PackedFloat32Array()
			buf.resize(4 * STRIDE)
			_vars.append([mm, mi, buf, 4, 0])
		_look_var.append(keys[key])
	var space := get_world_3d().space
	for i in BODIES:
		var sh := PhysicsServer3D.capsule_shape_create()
		PhysicsServer3D.shape_set_data(sh, {"radius": 0.28, "height": 1.7})
		var b := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_KINEMATIC)
		PhysicsServer3D.body_add_shape(b, sh, Transform3D(Basis.IDENTITY, Vector3(0, 0.85, 0)))
		PhysicsServer3D.body_set_collision_layer(b, 0)
		PhysicsServer3D.body_set_collision_mask(b, 0)
		PhysicsServer3D.body_set_space(b, space)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, Vector3(0, -500, 0)))
		_bodies.append(b)
		_shapes.append(sh)
		_body_ped.append(null)
	apply_preset(Settings.preset)
	Game.peds = self


func _exit_tree() -> void:
	for b in _bodies:
		PhysicsServer3D.free_rid(b)
	for sh in _shapes:
		PhysicsServer3D.free_rid(sh)
	_bodies.clear()
	_shapes.clear()
	if Game.peds == self:
		Game.peds = null


func apply_preset(p: int) -> void:
	var i := clampi(p, 0, 3)
	target_count = PRESET_COUNT[i]
	radius = PRESET_RADIUS[i]
	for V: Array in _vars:
		(V[1] as MultiMeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if i >= 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func count_state(st: int) -> int:
	var n := 0
	for P in peds:
		if not P.dead and P.st == st:
			n += 1
	return n


func alive() -> int:
	var n := 0
	for P in peds:
		if not P.dead:
			n += 1
	return n


# ====================================================================== main loop
func _process(dt: float) -> void:
	if graph == null or not enabled or Game.player == null:
		return
	var t0 := Time.get_ticks_usec()
	_tick(dt)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	perf_ms = lerpf(perf_ms, ms, 0.05)
	perf_max = maxf(perf_max * 0.995, ms)


func _tick(dt: float) -> void:
	_frame += 1
	var pl := Game.player as Player
	_focus = pl.global_position
	_pl_pos = _focus
	_pl_foot = pl.vehicle == null and pl.visible
	_pl_vel = pl.velocity if _pl_foot else Vector3.ZERO
	var cam := get_viewport().get_camera_3d()
	_has_cam = cam != null
	if cam:
		_cam_p = cam.global_position
		_cam_f = -cam.global_basis.z
		var vs := get_viewport().get_visible_rect().size
		var half_v := deg_to_rad(cam.fov) * 0.5
		var half_h := atan(tan(half_v) * vs.x / maxf(vs.y, 1.0))
		# half-angle of the cone through the frustum corners
		_cam_cos = cos(atan(sqrt(tan(half_v) * tan(half_v) + tan(half_h) * tan(half_h))))
	if Game.wenv != null:
		_hours = float(Game.wenv.hours)
		_rain = float(Game.wenv.rain)
	_manage_t -= dt
	if _manage_t <= 0.0:
		_manage_t = 0.35
		_manage()
	_gather_threats()
	_near.clear()
	for P in peds:
		if P.dead:
			continue
		P.dist = P.pos.distance_to(_focus)
		if P.dist < 30.0:
			_near.append(P)
	for P in peds:
		if P.dead:
			continue
		var every := 1 if P.dist < 30.0 else (2 if P.dist < 60.0 else 4)
		P.acc += dt
		if (_frame + P.think_i) % every == 0:
			_think(P, P.acc)
			P.acc = 0.0
		_integrate(P, dt)
	_assign_bodies()
	_render()
	var k := peds.size() - 1
	while k >= 0:
		if peds[k].dead:
			peds.remove_at(k)
		k -= 1
	_first_fill = false


func _in_view(p: Vector3, r: float) -> bool:
	if not _has_cam:
		return true
	var dx := p.x - _cam_p.x
	var dy := p.y + 0.9 - _cam_p.y
	var dz := p.z - _cam_p.z
	var d := sqrt(dx * dx + dy * dy + dz * dz)
	if d < r + 0.5:
		return true
	# cone around the view axis that encloses the frustum (+ the object's radius)
	return (dx * _cam_f.x + dy * _cam_f.y + dz * _cam_f.z) / d > _cam_cos - r / d


# ====================================================================== population
func _density() -> float:
	var h := _hours
	var d := 1.0
	if h < 5.0:
		d = 0.2
	elif h < 7.5:
		d = lerpf(0.2, 0.85, (h - 5.0) / 2.5)
	elif h < 20.0:
		d = 1.0
	elif h < 23.0:
		d = lerpf(1.0, 0.4, (h - 20.0) / 3.0)
	else:
		d = 0.25
	if _rain > 0.3:
		d *= 0.55
	return d


func _manage() -> void:
	_refresh_near()
	var n := 0
	for P in peds:
		if P.dead:
			continue
		var far := P.dist > radius * 1.25
		if far and (P.dist > radius * 1.7 or not _in_view(P.pos, 1.5)):
			_remove(P)
			continue
		if P.st == St.DOWN and P.hurt and P.timer < -40.0 and P.dist > 25.0 and not _in_view(P.pos, 1.5):
			_remove(P, "hurt")
			continue
		n += 1
	var want := int(round(target_count * _density()))
	var budget := 4 if _first_fill else 1
	var tries := 0
	while n < want and budget > 0 and tries < 8:
		tries += 1
		var made := _try_spawn()
		if made > 0:
			n += made
			budget -= 1


func _refresh_near() -> void:
	if _near_at.distance_squared_to(_focus) < 900.0:
		return
	_near_at = _focus
	_near_walk = PackedInt32Array()
	_near_spots = PackedInt32Array()
	var c := CityData.chunk_of(_focus.x, _focus.z)
	var r2 := (radius + 25.0) * (radius + 25.0)
	var rw2 := (radius + 130.0) * (radius + 130.0)    # corners whose sidewalks may pass close by
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var cc := c + Vector2i(dx, dz)
			for w: int in graph.chunk_walk.get(cc, PackedInt32Array()):
				if graph.w_pos[w].distance_squared_to(_focus) < rw2:
					_near_walk.append(w)
			if absi(dx) > 1 or absi(dz) > 1:
				continue
			for si: int in city.chunk_spots.get(cc, PackedInt32Array()):
				var sp: Dictionary = city.spots[si]
				if (sp["pos"] as Vector3).distance_squared_to(_focus) < r2:
					_near_spots.append(si)


var removed := {}


func _remove(P: Ped, why := "far") -> void:
	removed[why] = int(removed.get(why, 0)) + 1
	_release_spot(P)
	if P.partner != null:
		P.partner.partner = null
		P.partner = null
	P.dead = true


func _pick_kind() -> int:
	var h := _hours
	var r := _rng.randf()
	if h < 6.0 or h >= 22.0:
		return Kind.LOCAL if r < 0.7 else Kind.COMMUTER
	if h < 9.5:
		if r < 0.45:
			return Kind.COMMUTER
		if r < 0.57:
			return Kind.JOGGER
		if r < 0.82:
			return Kind.LOCAL
		return Kind.SHOPPER if r < 0.9 else Kind.TOURIST
	if h < 17.0:
		if r < 0.3:
			return Kind.SHOPPER
		if r < 0.55:
			return Kind.TOURIST
		if r < 0.9:
			return Kind.LOCAL
		return Kind.COMMUTER
	if r < 0.35:
		return Kind.COMMUTER
	if r < 0.45:
		return Kind.JOGGER if _rain < 0.3 else Kind.LOCAL
	if r < 0.7:
		return Kind.SHOPPER
	return Kind.LOCAL


func _new_ped(look_i: int, src: Dictionary) -> Ped:
	var P := Ped.new()
	if look_i < 0 or look_i >= looks.size():
		look_i = _rng.randi() % looks.size()
	P.look = look_i
	P.var_i = _look_var[look_i]
	var lk: Dictionary = looks[look_i]
	var fem := float(lk.get("shape", 0.0)) > 0.5
	P.kind = _pick_kind()
	var r := _rng.randf()
	match P.kind:
		Kind.COMMUTER:
			P.props = Crowd.PROP_PHONE if r < 0.65 else 0
			P.base_spd = _rng.randf_range(1.45, 1.65)
		Kind.SHOPPER:
			P.props = (Crowd.PROP_BAG if r < 0.75 else 0) | (Crowd.PROP_PHONE if _rng.randf() < 0.3 else 0)
			P.base_spd = _rng.randf_range(1.15, 1.35)
		Kind.TOURIST:
			P.props = Crowd.PROP_PHONE if r < 0.7 else 0
			P.base_spd = _rng.randf_range(1.0, 1.25)
		Kind.JOGGER:
			P.props = 0
			P.base_spd = _rng.randf_range(2.7, 3.2)
		_:
			P.props = Crowd.PROP_PHONE if r < 0.4 else 0
			P.base_spd = _rng.randf_range(1.2, 1.45)
	if _rain > 0.3 and P.kind != Kind.JOGGER:
		P.base_spd *= 1.15
	P.umb_roll = _rng.randf()
	if P.kind != Kind.JOGGER and P.umb_roll < _umbrella_share():
		P.props = (P.props & ~Crowd.PROP_PHONE) | Crowd.PROP_UMBRELLA
	P.spd = P.base_spd
	var colours: Dictionary
	if src.is_empty():
		colours = lk.duplicate()
		CharModel.recolor(colours, _rng)
		colours["face"] = (_rng.randi() % 8) * 2 + (1 if fem else 0)
		P.hs = _rng.randf_range(0.93, 1.0) if fem else _rng.randf_range(0.98, 1.07)
	else:
		colours = src
		P.hs = float(src.get("height", 1.0))
	P.col = Crowd.pack(colours, P.props)
	P.u = _rng.randf()
	P.think_i = _rng.randi() % 4
	P.next_look = _rng.randf_range(2.0, 6.0)
	if P.kind == Kind.JOGGER:
		P.loco = Crowd.C.JOG
	elif P.props & Crowd.PROP_UMBRELLA:
		P.loco = Crowd.C.WALK_PHONE
	elif P.props & Crowd.PROP_PHONE and _rng.randf() < 0.35:
		P.loco = Crowd.C.WALK_PHONE
		P.spd *= 0.9
	else:
		P.loco = Crowd.C.WALK
	P.clip = P.loco
	P.t = _rng.randf() * 4.0
	peds.append(P)
	return P


## Spawns somebody near the player. Returns how many people were created.
func _try_spawn() -> int:
	if not _near_spots.is_empty() and _rng.randf() < 0.4:
		var n := _spawn_at_spot()
		if n > 0:
			return n
	return 1 if _spawn_walker() else 0


func _spawn_walker() -> bool:
	if _near_walk.is_empty() or looks.is_empty():
		return false
	var rmin := 0.0 if _first_fill else 38.0
	for attempt in 8:
		# a random point along a random sidewalk next to the player
		var w := _near_walk[_rng.randi() % _near_walk.size()]
		var links: PackedInt32Array = graph.w_links[w]
		if links.is_empty():
			continue
		var li := _rng.randi() % links.size()
		if graph.w_cross[w][li] != -1:
			continue
		var o := links[li]
		var a := graph.w_pos[w]
		var b := graph.w_pos[o]
		var p := a.lerp(b, _rng.randf())
		var d := p.distance_to(_focus)
		if d > radius or d < rmin:
			continue
		if not _first_fill and d < 75.0 and _in_view(p, 2.0):
			continue
		var P := _new_ped(-1, {})
		P.wa = w
		P.wb = o
		_setup_link(P)
		var rel := p - P.la
		var s := clampf(rel.x * P.ldir.x + rel.z * P.ldir.z, 0.0, P.llen * 0.95)
		P.pos = P.la + P.ldir * s + P.lout * P.lat
		P.pos.y = SIDEWALK_Y
		P.gy = SIDEWALK_Y
		P.yaw = atan2(-P.ldir.x, -P.ldir.z)
		P.st = St.WALK
		return true
	return false


func _spawn_at_spot() -> int:
	var rmin := 0.0 if _first_fill else 30.0
	for attempt in 5:
		var si := _near_spots[_rng.randi() % _near_spots.size()]
		var sp: Dictionary = city.spots[si]
		var type: String = sp["type"]
		var used: int = _spot_used.get(si, 0)
		if used >= int(SPOT_CAP.get(type, 1)):
			continue
		var p: Vector3 = sp["pos"]
		var d := p.distance_to(_focus)
		if d > radius or d < rmin:
			continue
		if type == "beach" and (_hours < 8.5 or _hours > 19.0 or _rain > 0.2):
			continue
		if (type == "bench" or type == "chat" or type == "cafe") and (_hours < 7.0 or _hours > 22.5 or _rain > 0.3):
			continue
		if type == "window" and (_hours < 8.0 or _hours > 21.0):
			continue
		var visible := _in_view(p, 2.0)
		if type == "door":
			# somebody comes out of the building
			var P := _new_ped(-1, {})
			var pose := _spot_pose(si, 0)
			P.pos = pose[0]
			P.yaw = float(sp["yaw"])
			P.gy = P.pos.y
			if not _attach_link(P, P.pos):
				P.dead = true
				return 0
			P.goal = _link_point(P)
			P.st = St.BACK
			return 1
		if not _first_fill and d < 70.0 and visible:
			continue
		if type == "chat":
			if used > 0:
				continue
			var A := _new_ped(-1, {})
			var B := _new_ped(-1, {})
			for k in 2:
				var Q := A if k == 0 else B
				_occupy(Q, si, k, true)
				_attach_link(Q, Q.pos)
				Q.timer = _rng.randf_range(25.0, 70.0)
			B.timer = A.timer
			A.partner = B
			B.partner = A
			return 2
		var P := _new_ped(-1, {})
		_occupy(P, si, used, true)
		_attach_link(P, P.pos)
		return 1
	return 0


## Where the k-th person at a spot stands or sits: [pos, yaw, act, clip].
func _spot_pose(si: int, k: int) -> Array:
	var sp: Dictionary = city.spots[si]
	var p: Vector3 = sp["pos"]
	var yaw: float = sp.get("yaw", 0.0)
	var bs := Basis(Vector3.UP, yaw)
	match String(sp["type"]):
		"bench":
			return [p + bs.x * (-0.45 + 0.9 * k), yaw + PI, Act.SIT, Crowd.C.SIT]
		"busstop":
			if k < 2:
				return [p - bs.z * 0.3 + bs.x * (-0.6 + 1.2 * k), yaw + PI, Act.SIT, Crowd.C.SIT]
			return [p + bs.z * 0.45 + bs.x * 1.3, yaw + PI, Act.STAND, Crowd.C.IDLE]
		"cafe":
			var sg := -1.0 if k == 0 else 1.0
			var face := -bs.z * sg
			return [p + bs.z * 0.7 * sg, atan2(-face.x, -face.z), Act.SIT, Crowd.C.SIT]
		"window":
			return [p, yaw + PI, Act.WINDOW, Crowd.C.IDLE]
		"chat":
			var dir := Vector3(cos(yaw), 0, sin(yaw))
			var q := p + dir * (0.55 if k == 0 else -0.55)
			var face := -dir if k == 0 else dir
			return [q, atan2(-face.x, -face.z), Act.CHAT, Crowd.C.TALK if k == 0 else Crowd.C.IDLE]
		"beach":
			return [p, yaw, Act.BEACH, Crowd.C.KNOCKED]
		"door":
			return [p, yaw + PI, Act.ENTER, Crowd.C.IDLE]
	return [p, yaw, Act.STAND, Crowd.C.IDLE]


## Puts a person on a spot (instantly when spawning there, otherwise they walk to it).
func _occupy(P: Ped, si: int, k: int, instant: bool) -> void:
	var pose := _spot_pose(si, k)
	_spot_used[si] = int(_spot_used.get(si, 0)) + 1
	P.spot = si
	P.goal = pose[0]
	P.goal_yaw = pose[1]
	P.act = pose[2]
	var clip: int = pose[3]
	var type: String = city.spots[si]["type"]
	match P.act:
		Act.SIT:
			P.timer = _rng.randf_range(30.0, 110.0) if type != "busstop" else _rng.randf_range(20.0, 70.0)
			if type == "cafe":
				P.timer *= 1.4
		Act.WINDOW:
			P.timer = _rng.randf_range(8.0, 25.0)
			if P.props & Crowd.PROP_PHONE and _rng.randf() < 0.3:
				clip = Crowd.C.PHONE_TEXT
		Act.BEACH:
			P.timer = 1e9
			if _rng.randf() < 0.35:
				clip = Crowd.C.IDLE if _rng.randf() < 0.6 else (Crowd.C.PHONE_TEXT if P.props & Crowd.PROP_PHONE else Crowd.C.LEAN)
				P.goal_yaw = _rng.randf() * TAU
		Act.STAND:
			P.timer = _rng.randf_range(15.0, 50.0)
			if P.props & Crowd.PROP_PHONE and _rng.randf() < 0.5:
				clip = Crowd.C.PHONE_TEXT
		Act.CHAT:
			P.timer = _rng.randf_range(25.0, 70.0)
			P.sub = _rng.randf_range(2.5, 6.0)
	P.aclip = clip
	if instant:
		P.pos = P.goal
		P.yaw = P.goal_yaw
		P.gy = P.goal.y
		P.st = St.ACT
		P.clip = clip
		P.fade = 1.0
		P.t = _rng.randf() * 4.0
	else:
		P.st = St.GOTO


func _release_spot(P: Ped) -> void:
	if P.spot >= 0:
		var u: int = int(_spot_used.get(P.spot, 1)) - 1
		if u <= 0:
			_spot_used.erase(P.spot)
		else:
			_spot_used[P.spot] = u
		P.spot = -1


# ====================================================================== walk network
func _setup_link(P: Ped) -> void:
	var a := graph.w_pos[P.wa]
	var b := graph.w_pos[P.wb]
	var d := b - a
	d.y = 0.0
	P.llen = maxf(d.length(), 0.01)
	P.ldir = d / P.llen
	P.la = a
	var perp := Vector3(-P.ldir.z, 0, P.ldir.x)
	var np := city.node_pos[graph.w_node[P.wa]]
	P.lout = perp if perp.dot(a - np) >= 0.0 else -perp
	var links: PackedInt32Array = graph.w_links[P.wa]
	var li := links.find(P.wb)
	P.lcross = graph.w_cross[P.wa][li] if li >= 0 else -1
	var sw := graph.w_sw[P.wa]
	var along_x := absf(P.ldir.x) > absf(P.ldir.z)
	if P.lcross == -1:
		var band := sw.y if along_x else sw.x
		var hi := maxf(band * 0.5 - 0.35, 0.0)
		var lo := minf(maxf(0.0, 2.0 - band * 0.5), hi)
		P.lat = lerpf(lo, hi, P.u)
		P.curb = 0.0
	else:
		P.curb = (sw.x if along_x else sw.y) * 0.5
		var other := sw.y if along_x else sw.x
		var c := (2.3 - other * 0.5) if P.lcross >= 0 else 0.0
		P.lat = c + (P.u - 0.5) * 2.4


## Joins a person standing somewhere near the network to the closest sidewalk link.
func _attach_link(P: Ped, p: Vector3) -> bool:
	var w := graph.nearest_walk(p, 70.0)
	if w < 0:
		P.wa = -1
		P.wb = -1
		return false
	var links: PackedInt32Array = graph.w_links[w]
	var best := -1
	var bd := 1e9
	for i in links.size():
		var o := links[i]
		var a := graph.w_pos[w]
		var ab := graph.w_pos[o] - a
		ab.y = 0.0
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.01), 0.0, 1.0)
		var q := a + ab * t
		var dd := Vector2(q.x - p.x, q.z - p.z).length() + (3.0 if graph.w_cross[w][i] != -1 else 0.0)
		if dd < bd:
			bd = dd
			best = o
	if best < 0:
		P.wa = -1
		P.wb = -1
		return false
	if _rng.randf() < 0.5:
		P.wa = w
		P.wb = best
	else:
		P.wa = best
		P.wb = w
	_setup_link(P)
	return true


## Closest point of the person's link (on their side of the sidewalk).
func _link_point(P: Ped) -> Vector3:
	var rel := P.pos - P.la
	var s := clampf(rel.x * P.ldir.x + rel.z * P.ldir.z, 0.3, maxf(P.llen - 0.6, 0.3))
	if P.lcross != -1:
		s = clampf(s, 0.2, maxf(P.curb - 0.5, 0.2))
	var q := P.la + P.ldir * s + P.lout * P.lat
	q.y = SIDEWALK_Y
	return q


func _next_link(P: Ped) -> void:
	var w := P.wb
	var links: PackedInt32Array = graph.w_links[w]
	var crosses: PackedInt32Array = graph.w_cross[w]
	var fleeing := P.st == St.FLEE
	var best := -1
	var bw := -1e9
	for i in links.size():
		var o := links[i]
		if o == P.wa and links.size() > 1:
			continue
		var score: float
		if fleeing:
			score = graph.w_pos[o].distance_to(P.danger) + _rng.randf() * 6.0
		else:
			score = _rng.randf() * (1.0 if crosses[i] == -1 else 0.6)
		if score > bw:
			bw = score
			best = o
	if best < 0:
		best = P.wa
	P.wa = w
	P.wb = best
	_setup_link(P)


func _may_cross(P: Ped) -> bool:
	if P.lcross >= 0:
		var n := P.lcross >> 1
		var ax := P.lcross & 1
		if not TrafficSignals.walk_ok(n, ax):
			return false
		var need := (P.llen - P.s) / (P.base_spd * 1.2)
		return TrafficSignals.walk_left(n, ax) > need * 0.6
	var mid := P.la + P.ldir * (P.llen * 0.5)
	if Game.traffic != null and Game.traffic.has_method("car_coming") and Game.traffic.car_coming(mid, 26.0):
		return false
	for T: Array in _threats:
		if (T[0] as Vector3).distance_to(mid) < 22.0 and (T[5] as Vector3).length() > 2.0:
			return false
	return true


# ====================================================================== behaviour
func _think(P: Ped, dt: float) -> void:
	match P.st:
		St.WALK, St.CROSS:
			_think_walk(P, dt)
		St.WAIT:
			_think_wait(P, dt)
		St.GOTO, St.BACK:
			_think_goto(P, dt)
		St.ACT:
			_think_act(P, dt)
		St.FLEE:
			_think_flee(P, dt)
		St.COWER:
			P.vel = Vector3.ZERO
			P.timer -= dt
			if P.timer <= 0.0:
				_flee(P, P.danger, _rng.randf_range(6.0, 10.0))
		St.DODGE:
			P.timer -= dt
			if P.timer <= 0.0:
				if _rng.randf() < 0.6:
					_flee(P, P.danger, _rng.randf_range(5.0, 9.0))
				else:
					_resume(P)
		St.DOWN:
			P.vel = Vector3.ZERO
			P.timer -= dt
			if P.timer <= 0.0 and not P.hurt:
				P.st = St.GETUP
				P.timer = 0.9
				P.pitch = LYING
				_set_clip(P, Crowd.C.COWER, 0.0)
		St.GETUP:
			P.timer -= dt
			P.pitch = LYING * clampf(P.timer / 0.9, 0.0, 1.0)
			P.drop = 0.7 * P.hs * P.pitch / LYING
			if P.timer <= 0.0:
				P.pitch = 0.0
				P.drop = 0.0
				_flee(P, P.danger, _rng.randf_range(6.0, 10.0))
	if P.dist < 45.0 and P.st != St.AIR and P.st != St.DOWN and P.st != St.GETUP:
		_threat_check(P)
	if MOVING[P.st] == 1 and P.dist < 30.0:
		_avoid(P)
	# idle while blocked
	if MOVING[P.st] == 1:
		var moving := P.vel.x * P.vel.x + P.vel.z * P.vel.z > 0.03
		var want := _move_clip(P) if moving else Crowd.C.IDLE
		if want != P.clip:
			_set_clip(P, want, 0.25)


func _move_clip(P: Ped) -> int:
	if P.st == St.FLEE or P.st == St.DODGE:
		return Crowd.C.RUN
	if P.st == St.CROSS and P.spd > 2.0:
		return Crowd.C.JOG
	return P.loco


func _follow(P: Ped, sp: float) -> void:
	var rel := P.pos - P.la
	P.s = rel.x * P.ldir.x + rel.z * P.ldir.z
	if P.s >= P.llen - 0.4:
		_next_link(P)
		rel = P.pos - P.la
		P.s = rel.x * P.ldir.x + rel.z * P.ldir.z
	var ahead := clampf(P.s + 1.6, 0.0, P.llen)
	var tgt := P.la + P.ldir * ahead + P.lout * P.lat
	var d := tgt - P.pos
	d.y = 0.0
	var dl := d.length()
	if dl > 0.01:
		P.vel = d / dl * sp
	else:
		P.vel = P.ldir * sp
	if P.lcross != -1:
		P.on_road = P.s > P.curb - 0.15 and P.s < P.llen - P.curb + 0.15
	else:
		P.on_road = false
	P.gy = ROAD_Y if P.on_road else SIDEWALK_Y


func _think_walk(P: Ped, dt: float) -> void:
	_rain_gear(P)
	if P.st == St.WALK and P.lcross != -1:
		var rel := P.pos - P.la
		var s := rel.x * P.ldir.x + rel.z * P.ldir.z
		if s >= P.curb - 0.7 and s < P.curb + 0.5:
			if _may_cross(P):
				P.st = St.CROSS
				P.spd = P.base_spd * 1.15
			else:
				P.st = St.WAIT
				P.vel = Vector3.ZERO
				P.goal_yaw = atan2(-P.ldir.x, -P.ldir.z)
				P.timer = 0.0
				_set_clip(P, Crowd.C.PHONE_TEXT if P.props & Crowd.PROP_PHONE and _rng.randf() < 0.5 else Crowd.C.IDLE, 0.3)
				return
	if P.st == St.CROSS:
		if P.lcross >= 0 and not TrafficSignals.walk_ok(P.lcross >> 1, P.lcross & 1):
			P.spd = maxf(P.spd, 2.6)        # hurry when the light changes
		var rel := P.pos - P.la
		if rel.x * P.ldir.x + rel.z * P.ldir.z > P.llen - P.curb + 0.3:
			P.st = St.WALK
			P.spd = P.base_spd
	_follow(P, P.spd)
	if P.st != St.WALK:
		return
	P.next_look -= dt
	if P.next_look > 0.0 or P.kind == Kind.JOGGER or P.lcross != -1:
		return
	P.next_look = _rng.randf_range(2.5, 5.0)
	var r := _rng.randf()
	if P.props & Crowd.PROP_PHONE and r < 0.05:
		# stops to take a call / check the phone at the building side of the sidewalk
		P.act = Act.PHONE
		P.goal = P.pos + P.lout * 0.6
		P.goal_yaw = P.yaw + _rng.randf_range(-1.2, 1.2)
		P.timer = _rng.randf_range(7.0, 20.0)
		P.aclip = Crowd.C.PHONE_TALK if _rng.randf() < 0.6 else Crowd.C.PHONE_TEXT
		P.st = St.GOTO
		return
	if r < _spot_chance(P.kind):
		_seek_spot(P)


func _spot_chance(kind: int) -> float:
	match kind:
		Kind.SHOPPER:
			return 0.45
		Kind.TOURIST:
			return 0.4
		Kind.COMMUTER:
			return 0.15
		Kind.LOCAL:
			return 0.3
	return 0.0


func _seek_spot(P: Ped) -> void:
	for si in _near_spots:
		var sp: Dictionary = city.spots[si]
		var p: Vector3 = sp["pos"]
		var rel := p - P.pos
		if rel.x * rel.x + rel.z * rel.z > 18.0 * 18.0:
			continue
		# stay on this side of the street and go forwards
		if rel.dot(P.lout) < -1.5 or rel.dot(P.ldir) < -2.0:
			continue
		var type: String = sp["type"]
		var used: int = _spot_used.get(si, 0)
		if used >= int(SPOT_CAP.get(type, 1)):
			continue
		var ok := false
		match type:
			"window":
				ok = P.kind == Kind.SHOPPER or P.kind == Kind.TOURIST or _rng.randf() < 0.3
			"door":
				ok = (P.kind == Kind.SHOPPER or P.kind == Kind.COMMUTER) and _rng.randf() < 0.5
			"bench", "cafe":
				ok = (P.kind == Kind.LOCAL or P.kind == Kind.TOURIST) and _rain < 0.3 and _hours > 7.0 and _hours < 22.5
			"busstop":
				ok = P.kind == Kind.COMMUTER or P.kind == Kind.LOCAL
		if not ok:
			continue
		if type == "door":
			var pose := _spot_pose(si, 0)
			_spot_used[si] = used + 1
			P.spot = si
			P.goal = pose[0]
			P.goal_yaw = pose[1]
			P.act = Act.ENTER
			P.st = St.GOTO
			return
		_occupy(P, si, used, false)
		return


func _think_wait(P: Ped, dt: float) -> void:
	P.vel = Vector3.ZERO
	P.timer += dt
	var rel := P.pos - P.la
	P.s = rel.x * P.ldir.x + rel.z * P.ldir.z
	if _may_cross(P) or P.timer > 45.0:
		P.st = St.CROSS
		P.spd = P.base_spd * 1.15
		_set_clip(P, P.loco, 0.25)


func _think_goto(P: Ped, _dt: float) -> void:
	var d := P.goal - P.pos
	d.y = 0.0
	var dl := d.length()
	if dl < 0.25:
		P.vel = Vector3.ZERO
		if P.st == St.BACK:
			P.st = St.WALK
			P.spd = P.base_spd
			_set_clip(P, P.loco, 0.3)
			return
		if P.act == Act.ENTER:
			_remove(P, "entered")
			return
		P.pos.x = P.goal.x
		P.pos.z = P.goal.z
		P.gy = P.goal.y
		P.st = St.ACT
		_set_clip(P, P.aclip, 0.4)
		return
	var sp := minf(P.base_spd, dl * 1.5 + 0.35)
	P.vel = d / dl * sp
	if P.act == Act.SIT and dl < 1.2:
		P.vel *= 0.6


func _think_act(P: Ped, dt: float) -> void:
	P.vel = Vector3.ZERO
	P.timer -= dt
	if P.act == Act.CHAT and P.partner != null:
		P.sub -= dt
		if P.sub <= 0.0:
			P.sub = _rng.randf_range(2.5, 6.0)
			# take turns talking
			var talking := P.clip == Crowd.C.TALK
			_set_clip(P, Crowd.C.IDLE if talking else Crowd.C.TALK, 0.4)
			_set_clip(P.partner, Crowd.C.TALK if talking else Crowd.C.IDLE, 0.4)
			P.partner.sub = P.sub + 0.5
	if P.act == Act.GAWK and P.timer > 0.0:
		# the onlookers keep switching between filming, talking and just staring
		P.sub -= dt
		if P.sub <= 0.0:
			P.sub = _rng.randf_range(3.0, 7.0)
			var opts := [Crowd.C.PHONE_TEXT, Crowd.C.IDLE, Crowd.C.TALK, Crowd.C.PHONE_TALK]
			_set_clip(P, opts[_rng.randi() % opts.size()], 0.5)
	if P.timer <= 0.0:
		_leave(P)


func _leave(P: Ped) -> void:
	var mate := P.partner
	_release_spot(P)
	if mate != null:
		P.partner = null
		mate.partner = null
		mate.timer = minf(mate.timer, _rng.randf_range(0.5, 2.5))
	if P.wa < 0:
		P.timer = _rng.randf_range(30.0, 90.0)
		return
	P.act = Act.NONE
	P.goal = _link_point(P)
	P.st = St.BACK
	_set_clip(P, P.loco, 0.4)


func _resume(P: Ped) -> void:
	P.spd = P.base_spd
	if P.wa >= 0:
		P.goal = _link_point(P)
		P.st = St.BACK
		_set_clip(P, P.loco, 0.3)
	else:
		P.st = St.ACT
		P.act = Act.STAND
		P.timer = _rng.randf_range(10.0, 30.0)
		_set_clip(P, Crowd.C.IDLE, 0.3)


func _flee(P: Ped, from: Vector3, t: float) -> void:
	if P.st == St.AIR or P.st == St.DOWN or P.st == St.GETUP:
		return
	_release_spot(P)
	if P.partner != null:
		P.partner.partner = null
		P.partner = null
	P.danger = from
	P.timer = t
	P.st = St.FLEE
	P.spd = _rng.randf_range(4.4, 5.6)
	P.act = Act.NONE
	_set_clip(P, Crowd.C.RUN, 0.2)
	P.off = false
	if P.wa < 0:
		return
	var lp := _link_point(P)
	if Vector2(lp.x - P.pos.x, lp.z - P.pos.z).length() > 1.2:
		P.off = true
		P.goal = lp
	elif (P.la + P.ldir * P.llen).distance_to(from) < P.la.distance_to(from):
		var w := P.wa
		P.wa = P.wb
		P.wb = w
		_setup_link(P)


func _think_flee(P: Ped, dt: float) -> void:
	P.timer -= dt
	if P.timer <= 0.0:
		if P.dist > 35.0 and not _in_view(P.pos, 1.5):
			_remove(P, "fled")
			return
		P.spd = P.base_spd
		if P.wa >= 0:
			P.goal = _link_point(P)
			P.st = St.BACK
		else:
			P.st = St.ACT
			P.act = Act.STAND
			P.timer = _rng.randf_range(10.0, 30.0)
		_set_clip(P, P.loco, 0.4)
		return
	if P.wa < 0:
		var away := P.pos - P.danger
		away.y = 0.0
		P.vel = away.normalized() * P.spd if away.length_squared() > 0.01 else Vector3.FORWARD * P.spd
		return
	if P.off:
		var d := P.goal - P.pos
		d.y = 0.0
		if d.length() < 0.5:
			P.off = false
		else:
			P.vel = d.normalized() * P.spd
			return
	_follow(P, P.spd)


## Public: something worth watching happened at `at` (a crash, a car on fire, someone run over):
## people around who are not running for their lives walk over, stop in a loose ring at a safe
## distance and watch, film it on their phones, point and talk about it, then go on their way.
func gawk(at: Vector3, r: float, share := 0.6) -> void:
	var now := Time.get_ticks_msec() * 0.001
	if now - _gawk_t < 5.0 and at.distance_to(_gawk_at) < 25.0:
		return
	_gawk_t = now
	_gawk_at = at
	var n := 0
	for P in peds:
		if P.dead or n >= 9:
			continue
		if P.st != St.WALK and P.st != St.WAIT and not (P.st == St.ACT and P.act != Act.SIT and P.act != Act.BEACH):
			continue
		var d := Vector2(P.pos.x - at.x, P.pos.z - at.z).length()
		if d > r or d < 4.0 or _rng.randf() > share:
			continue
		_release_spot(P)
		if P.partner != null:
			P.partner.partner = null
			P.partner = null
		var dir := Vector3(P.pos.x - at.x, 0, P.pos.z - at.z) / d
		dir = dir.rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
		P.goal = at + dir * _rng.randf_range(7.0, 11.0)
		P.goal.y = P.gy
		P.goal_yaw = atan2(dir.x, dir.z)
		P.act = Act.GAWK
		var r2 := _rng.randf()
		if P.props & Crowd.PROP_PHONE or r2 < 0.55:
			P.aclip = Crowd.C.PHONE_TEXT if r2 < 0.75 else Crowd.C.PHONE_TALK
		else:
			P.aclip = Crowd.C.TALK if r2 < 0.85 else Crowd.C.WAVE
		P.timer = _rng.randf_range(14.0, 30.0)
		P.spd = P.base_spd * 1.25
		P.st = St.GOTO
		_set_clip(P, P.loco, 0.3)
		n += 1


## Onlookers arrive once the panic has settled.
func gawk_later(at: Vector3, r: float, delay: float) -> void:
	get_tree().create_timer(delay).timeout.connect(func() -> void: gawk(at, r, 0.7))


## Public: something frightening happened at `at` (crash, explosion, shots, a person run over).
func panic(at: Vector3, r: float) -> void:
	for P in peds:
		if P.dead:
			continue
		var d := P.pos.distance_to(at)
		if d > r:
			continue
		if P.st == St.AIR or P.st == St.DOWN or P.st == St.GETUP:
			continue
		if d < r * 0.35 and _rng.randf() < 0.3:
			_release_spot(P)
			P.st = St.COWER
			P.danger = at
			P.timer = _rng.randf_range(2.5, 5.0)
			P.vel = Vector3.ZERO
			_set_clip(P, Crowd.C.COWER, 0.2)
		elif _rng.randf() < 0.85:
			_flee(P, at, _rng.randf_range(6.0, 12.0))


# ====================================================================== danger: vehicles
func _gather_threats() -> void:
	_threats.clear()
	if Game.vehicles != null:
		for v: Vehicle in Game.vehicles.list:
			if not is_instance_valid(v):
				continue
			var vp := v.global_position
			if vp.distance_squared_to(_focus) > 70.0 * 70.0:
				continue
			var b := v.global_basis
			var he: Vector3 = v.model.half_ext
			var pd := v.driver == Game.player and Game.player != null
			_threats.append([vp, b.x, -b.z, he.x, he.z, v.linear_velocity, pd, v])
	if Game.traffic != null:
		for A in (Game.traffic as Traffic).agents:
			if A.dead or A.mode != Traffic.Mode.RAIL or A.v < 1.0:
				continue
			if A.pos.distance_squared_to(_focus) > 50.0 * 50.0:
				continue
			var right := Vector3(-A.fwd.z, 0, A.fwd.x)
			_threats.append([A.pos, right, A.fwd, A.half_w, A.half_len, A.fwd * A.v, false, null])


func _threat_check(P: Ped) -> void:
	for T: Array in _threats:
		var tp: Vector3 = T[0]
		var rel := P.pos - tp
		if rel.x * rel.x + rel.z * rel.z > 225.0:
			continue
		var vel: Vector3 = T[5]
		var sp := Vector2(vel.x, vel.z).length()
		var right: Vector3 = T[1]
		var fwd: Vector3 = T[2]
		var hx: float = T[3]
		var hz: float = T[4]
		var lx := rel.dot(right)
		var lz := rel.dot(fwd)
		if absf(lx) < hx + 0.45 and absf(lz) < hz + 0.45 and rel.y > -1.0 and rel.y < 2.2:
			if sp > 1.6:
				_hit(P, T, sp)
			elif MOVING[P.st] == 1:
				# pushed slowly: step out of the box
				P.vel += right * signf(lx) * 1.5
			return
		if sp < 2.5 or P.st == St.DODGE or P.st == St.COWER or P.alert > DODGE_SHARE:
			continue
		var vd := vel / sp
		var along := rel.x * vd.x + rel.z * vd.z
		var side := Vector3(-vd.z, 0, vd.x)
		var lat := rel.x * side.x + rel.z * side.z
		if along > 0.0 and along < sp * 0.7 + hz and absf(lat) < hx + 1.0:
			var dir := side * (1.0 if lat >= 0.0 else -1.0)
			if absf(lat) < 0.3:
				dir = side * (1.0 if _rng.randf() < 0.5 else -1.0)
			_release_spot(P)
			if P.partner != null:
				P.partner.partner = null
				P.partner = null
			P.st = St.DODGE
			P.timer = 0.6
			P.danger = tp
			P.vel = dir * 3.6
			_set_clip(P, Crowd.C.RUN, 0.1)
			return


func _hit(P: Ped, T: Array, sp: float) -> void:
	var tp: Vector3 = T[0]
	var vel: Vector3 = T[5]
	var right: Vector3 = T[1]
	_release_spot(P)
	if P.partner != null:
		P.partner.partner = null
		P.partner = null
	var side := right * signf((P.pos - tp).dot(right))
	# thrown along the car's path (over the bonnet when fast), body facing the car so it falls
	# backwards; the tumble and bounces happen in _integrate
	P.vel = vel * 0.85 + side * (0.6 + sp * 0.06) + Vector3.UP * (1.0 + sp * 0.22)
	if sp > 0.5:
		P.yaw = atan2(vel.x, vel.z)
	P.st = St.AIR
	P.hurt = sp > 9.0
	P.danger = tp
	P.on_road = true
	P.pitch = 0.0
	P.drop = 0.0
	P.gy = P.pos.y
	_set_clip(P, Crowd.C.FALL, 0.1)
	var v: Vehicle = T[7]
	if v != null and is_instance_valid(v):
		v.apply_central_impulse(-vel.normalized() * minf(sp * 9.0, 160.0))
	if bool(T[6]):
		Game.crime.emit("hit_pedestrian", P.pos, 2 if P.hurt else 1)
	panic(P.pos, 28.0)
	gawk_later(P.pos, 50.0, 7.0)


# ====================================================================== motion
func _avoid(P: Ped) -> void:
	var push := Vector3.ZERO
	for Q in _near:
		if Q == P or Q.dead:
			continue
		var d := P.pos - Q.pos
		var d2 := d.x * d.x + d.z * d.z
		if d2 < 0.72 and d2 > 1e-5:
			var dl := sqrt(d2)
			push += Vector3(d.x, 0, d.z) / dl * (0.85 - dl)
			# passing on the right: sidestep perpendicular to the heading
			var hv := P.vel
			if hv.x * -d.x + hv.z * -d.z > 0.0:
				push += Vector3(-hv.z, 0, hv.x).normalized() * 0.25
	if _pl_foot:
		var d := P.pos - _pl_pos
		var d2 := d.x * d.x + d.z * d.z
		if d2 < 1.7 and d2 > 1e-5:
			var dl := sqrt(d2)
			push += Vector3(d.x, 0, d.z) / dl * (1.3 - dl) * 1.6
			if _pl_vel.length_squared() > 16.0 and dl < 0.7 and P.st != St.DODGE and P.st != St.FLEE:
				# bumped by somebody running
				P.st = St.DODGE
				P.timer = 0.5
				P.danger = _pl_pos
				P.vel = Vector3(d.x, 0, d.z) / dl * 2.5
				_set_clip(P, Crowd.C.RUN, 0.1)
				return
	# parked / slow vehicles in the way
	for T: Array in _threats:
		var rel: Vector3 = P.pos - (T[0] as Vector3)
		if rel.x * rel.x + rel.z * rel.z > 49.0:
			continue
		var right: Vector3 = T[1]
		var fwd: Vector3 = T[2]
		var lx := rel.dot(right)
		var lz := rel.dot(fwd)
		var ex: float = float(T[3]) + 0.45
		var ez: float = float(T[4]) + 0.45
		if absf(lx) < ex and absf(lz) < ez:
			# out through the nearest side
			if ex - absf(lx) < ez - absf(lz):
				push += right * signf(lx) * (ex - absf(lx)) * 2.0
			else:
				push += fwd * signf(lz) * (ez - absf(lz)) * 2.0
	if push != Vector3.ZERO:
		P.vel += push * 2.2
		var lim := maxf(P.spd, 1.2) * 1.3
		var hs := Vector2(P.vel.x, P.vel.z).length()
		if hs > lim:
			P.vel *= lim / hs


func _integrate(P: Ped, dt: float) -> void:
	if P.st == St.AIR:
		P.vel.y -= 9.8 * dt
		P.pos += P.vel * dt
		var hv0 := Vector2(P.vel.x, P.vel.z).length()
		P.pitch = minf(P.pitch + dt * (3.0 + hv0 * 0.35), LYING)
		P.drop = 0.84 * P.hs * P.pitch / LYING
		if P.pos.y <= P.gy and P.vel.y < 0.0:
			P.pos.y = P.gy
			var hv := Vector2(P.vel.x, P.vel.z).length()
			if hv > 3.0:
				# hits the ground and bounces / rolls on
				P.vel.x *= 0.55
				P.vel.z *= 0.55
				P.vel.y = minf(hv * 0.16, 2.2)
				P.pitch = LYING
				_anim(P, dt)
				return
			P.vel.y = 0.0
			P.vel *= 0.45
			if hv < 1.6 or P.pitch >= LYING:
				P.st = St.DOWN
				P.vel = Vector3.ZERO
				P.pitch = 0.0
				P.drop = 0.0
				P.timer = _rng.randf_range(3.0, 6.0)
				_set_clip(P, Crowd.C.KNOCKED, 0.0)
		_anim(P, dt)
		return
	P.pos.x += P.vel.x * dt
	P.pos.z += P.vel.z * dt
	P.pos.y = move_toward(P.pos.y, P.gy, dt * 1.5)
	if MOVING[P.st] == 1 and P.vel.x * P.vel.x + P.vel.z * P.vel.z > 0.04:
		P.yaw = rotate_toward(P.yaw, atan2(-P.vel.x, -P.vel.z), dt * (9.0 if P.st == St.DODGE or P.st == St.FLEE else 5.0))
	elif P.st == St.ACT or P.st == St.WAIT:
		P.yaw = rotate_toward(P.yaw, P.goal_yaw, dt * 3.5)
	_anim(P, dt)


func _anim(P: Ped, dt: float) -> void:
	var rate := 1.0
	var hv := Vector2(P.vel.x, P.vel.z).length()
	match P.clip:
		Crowd.C.WALK:
			rate = clampf(hv / AnimLib.WALK_SPEED, 0.55, 1.6)
		Crowd.C.WALK_PHONE:
			rate = clampf(hv / 1.25, 0.55, 1.5)
		Crowd.C.JOG:
			rate = clampf(hv / AnimLib.JOG_SPEED, 0.6, 1.4)
		Crowd.C.RUN:
			rate = clampf(hv / AnimLib.RUN_SPEED, 0.7, 1.4)
	P.t += dt * rate
	if P.fade < 1.0:
		P.prev_t += dt
		P.fade = minf(1.0, P.fade + dt * P.fade_rate)


func _set_clip(P: Ped, c: int, fade: float) -> void:
	if P.props & Crowd.PROP_UMBRELLA:
		c = _umbrella_clip(P, c)
	if P.clip == c:
		return
	P.prev_clip = P.clip
	P.prev_t = P.t
	P.clip = c
	P.t = 0.0
	if fade > 0.0:
		P.fade = 0.0
		P.fade_rate = 1.0 / fade
	else:
		P.fade = 1.0


# ====================================================================== umbrellas
## Share of people (not joggers) with an umbrella up: most in a downpour, a few in drizzle.
func _umbrella_share() -> float:
	if _rain > 0.3:
		return 0.7
	if _rain > 0.08:
		return 0.3
	return 0.0


## Opens an umbrella when it starts to rain and puts it away when it stops (while walking; not
## everyone at the same moment).
func _rain_gear(P: Ped) -> void:
	var has := P.props & Crowd.PROP_UMBRELLA != 0
	var want := P.kind != Kind.JOGGER and P.umb_roll < _umbrella_share()
	if want == has or P.st != St.WALK or _rng.randf() > 0.06:
		return
	if want:
		P.props = (P.props & ~Crowd.PROP_PHONE) | Crowd.PROP_UMBRELLA
		P.col.a = float(int(P.col.a) % 16 + 16 * P.props)
		P.loco = Crowd.C.WALK_PHONE
	else:
		_drop_umbrella(P)
	_set_clip(P, P.loco, 0.5)


## Umbrella holders keep the umbrella hand up: walking and standing clips with the hand raised.
## Anything else (running, sitting, cowering, falling) puts the umbrella away first.
func _umbrella_clip(P: Ped, c: int) -> int:
	match c:
		Crowd.C.WALK, Crowd.C.JOG, Crowd.C.WALK_PHONE:
			return Crowd.C.WALK_PHONE
		Crowd.C.IDLE, Crowd.C.LEAN, Crowd.C.TALK, Crowd.C.WAVE, Crowd.C.PHONE_TALK, Crowd.C.PHONE_TEXT:
			return Crowd.C.PHONE_TEXT
	_drop_umbrella(P)
	return c


func _drop_umbrella(P: Ped) -> void:
	if P.props & Crowd.PROP_UMBRELLA == 0:
		return
	P.props &= ~Crowd.PROP_UMBRELLA
	P.col.a = float(int(P.col.a) % 16 + 16 * P.props)
	if P.loco == Crowd.C.WALK_PHONE:
		P.loco = Crowd.C.JOG if P.kind == Kind.JOGGER else Crowd.C.WALK


# ====================================================================== collision capsules
func _assign_bodies() -> void:
	if _bodies.is_empty():
		return
	var cands: Array[Ped] = []
	for P in _near:
		if P.dist < 9.0 and not P.dead and P.st != St.AIR and P.st != St.DOWN and _pl_foot:
			cands.append(P)
	if cands.size() > BODIES:
		cands.sort_custom(func(a: Ped, b: Ped) -> bool: return a.dist < b.dist)
		cands.resize(BODIES)
	for i in BODIES:
		var b := _bodies[i]
		if i < cands.size():
			var P := cands[i]
			if _body_ped[i] != P:
				_body_ped[i] = P
				PhysicsServer3D.body_set_collision_layer(b, L_PED)
			PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, P.pos))
		elif _body_ped[i] != null:
			_body_ped[i] = null
			PhysicsServer3D.body_set_collision_layer(b, 0)
			PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, Vector3(0, -500, 0)))


# ====================================================================== rendering
func _render() -> void:
	var counts := PackedInt32Array()
	counts.resize(_vars.size())
	var max_d := radius * 1.3
	for P in peds:
		if P.dead or P.dist > max_d:
			continue
		if not _in_view(P.pos, 1.6):
			continue
		var vi := P.var_i
		var V: Array = _vars[vi]
		var n := counts[vi]
		var cap: int = V[3]
		if n >= cap:
			cap *= 2
			var mm: MultiMesh = V[0]
			mm.instance_count = cap
			var nb := PackedFloat32Array()
			nb.resize(cap * STRIDE)
			var old: PackedFloat32Array = V[2]
			for k in n * STRIDE:
				nb[k] = old[k]
			V[2] = nb
			V[3] = cap
			V[4] = 0
		var buf: PackedFloat32Array = V[2]
		var o := n * STRIDE
		var hs := P.hs
		var cy := cos(P.yaw)
		var sy := sin(P.yaw)
		if P.pitch == 0.0 and P.drop == 0.0:
			buf[o] = cy * hs
			buf[o + 1] = 0.0
			buf[o + 2] = sy * hs
			buf[o + 3] = P.pos.x
			buf[o + 4] = 0.0
			buf[o + 5] = hs
			buf[o + 6] = 0.0
			buf[o + 7] = P.pos.y
			buf[o + 8] = -sy * hs
			buf[o + 9] = 0.0
			buf[o + 10] = cy * hs
			buf[o + 11] = P.pos.z
		else:
			var by := Basis(Vector3.UP, P.yaw)
			var bp := Basis(Vector3.RIGHT, P.pitch)
			var piv := Vector3(0, 0.98 * hs, 0)
			var bs := (by * bp).scaled_local(Vector3(hs, hs, hs))
			var org := P.pos + by * (piv - bp * piv) - Vector3(0, P.drop, 0)
			buf[o] = bs.x.x
			buf[o + 1] = bs.y.x
			buf[o + 2] = bs.z.x
			buf[o + 3] = org.x
			buf[o + 4] = bs.x.y
			buf[o + 5] = bs.y.y
			buf[o + 6] = bs.z.y
			buf[o + 7] = org.y
			buf[o + 8] = bs.x.z
			buf[o + 9] = bs.y.z
			buf[o + 10] = bs.z.z
			buf[o + 11] = org.z
		buf[o + 12] = P.col.r
		buf[o + 13] = P.col.g
		buf[o + 14] = P.col.b
		buf[o + 15] = P.col.a
		if P.fade < 1.0:
			buf[o + 16] = Crowd.row_at(P.prev_clip, P.prev_t)
			buf[o + 17] = Crowd.row_at(P.clip, P.t)
			buf[o + 18] = P.fade
		else:
			var sm := Crowd.sample(P.clip, P.t)
			buf[o + 16] = sm.x
			buf[o + 17] = sm.y
			buf[o + 18] = sm.z if P.dist < 50.0 else 0.0
		buf[o + 19] = 0.0
		counts[vi] = n + 1
	for vi in _vars.size():
		var V: Array = _vars[vi]
		var n := counts[vi]
		var last: int = V[4]
		var mm: MultiMesh = V[0]
		if n == 0 and last == 0:
			continue
		if n > 0:
			# park unused slots on the first instance so the bounds stay tight
			var buf: PackedFloat32Array = V[2]
			for k in range(n, mini(last, V[3])):
				for j in 12:
					buf[k * STRIDE + j] = buf[j]
			RenderingServer.multimesh_set_buffer(mm.get_rid(), buf)
		if n != last:
			mm.visible_instance_count = n
		V[4] = n


# ====================================================================== API for other systems
## Pedestrians on the carriageway, as obstacles for the traffic simulation.
func road_obstacles(traffic: Traffic, focus: Vector3, r: float) -> void:
	var r2 := r * r
	for P in peds:
		if P.dead or not P.on_road:
			continue
		if P.st != St.CROSS and P.st != St.FLEE and P.st != St.AIR and P.st != St.DOWN and P.st != St.GETUP and P.st != St.DODGE and P.st != St.WAIT:
			continue
		if P.pos.distance_squared_to(focus) > r2:
			continue
		var f := Vector3(-sin(P.yaw), 0, -cos(P.yaw))
		traffic.add_obstacle(P.pos, f, 0.35 if P.st != St.DOWN else 0.9, 0.35, P.vel, true)


## Public: a crime happened at `at`. The nearest bystander within r (if any) saw it; a calm one
## stops and phones the police. Returns whether anybody saw it.
func witness(at: Vector3, r: float) -> bool:
	var best: Ped = null
	var bd := r
	for P in peds:
		if P.dead or P.st == St.AIR or P.st == St.DOWN or P.st == St.GETUP:
			continue
		var d := P.pos.distance_to(at)
		if d < bd:
			bd = d
			best = P
	if best == null:
		return false
	var P := best
	if P.st != St.FLEE and P.st != St.COWER and P.st != St.DODGE:
		_release_spot(P)
		if P.partner != null:
			P.partner.partner = null
			P.partner = null
		P.st = St.ACT
		P.act = Act.PHONE
		P.timer = _rng.randf_range(6.0, 9.0)
		P.vel = Vector3.ZERO
		var to := at - P.pos
		P.yaw = atan2(-to.x, -to.z)
		_drop_umbrella(P)
		if P.props & Crowd.PROP_PHONE == 0:
			P.props |= Crowd.PROP_PHONE
			P.col.a = float(int(P.col.a) % 16 + 16 * P.props)
		_set_clip(P, Crowd.C.PHONE_TALK, 0.3)
	return true


## A driver who got out of (or was pulled from) a car runs away from `danger`.
func spawn_fleeing(look: Dictionary, pos: Vector3, danger: Vector3) -> void:
	if looks.is_empty():
		return
	var li := looks.find(look)
	var P := _new_ped(li, look if li >= 0 else {})
	P.props = 0
	P.col = Crowd.pack(look if li >= 0 else looks[P.look], 0)
	P.pos = pos
	P.pos.y = maxf(pos.y - 0.4, ROAD_Y)
	P.gy = ROAD_Y
	P.yaw = atan2(-(pos - danger).x, -(pos - danger).z)
	P.on_road = true
	P.clip = Crowd.C.RUN
	_attach_link(P, pos)
	_flee(P, danger, _rng.randf_range(8.0, 14.0))
