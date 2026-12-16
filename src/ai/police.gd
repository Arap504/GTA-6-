class_name Police
extends Node3D
## Wanted level and the police response.
##
## Crimes arrive through Game.crime. Police who see one (patrol units, officers, the helicopter,
## patrol cars in the traffic) react at once; otherwise a bystander or a driver nearby phones it in
## after a few seconds. Crimes add "heat"; heat sets the wanted level (1-5 stars) and the level sets
## the response: patrol cars that follow and box the suspect in at one or two stars and try PIT
## manoeuvres from three, officers on foot who make the arrest (taser at low levels, pistols from
## three stars), a helicopter with a searchlight and roadblocks ahead of a fleeing car from three.
##
## Units route to the suspect over the street graph, drive straight at them once close and in
## sight, overtake traffic on the oncoming side (traffic pulls over for the siren), reverse out
## when stuck, and search the area around the last sighting when they lose the suspect. Staying out
## of sight long enough, away from that area, clears the wanted level. Getting caught ends in an
## arrest: a bail fee and release outside the nearest police station. Dying ends in hospital.

enum US { PURSUE, STOP, LEAVE }

const HEAT_LEVEL := [0.0, 1.0, 100.0, 240.0, 480.0, 850.0]
const CRIME_HEAT := [0.0, 40.0, 100.0, 240.0, 480.0, 850.0]
const SEARCH_R := [0.0, 100.0, 140.0, 180.0, 230.0, 290.0]
const EVADE_T := [0.0, 9.0, 13.0, 17.0, 23.0, 30.0]
const CARS := [[0, 1, 2, 3, 3, 4], [0, 1, 2, 3, 4, 5], [0, 2, 3, 4, 5, 6], [0, 2, 3, 5, 6, 7]]
const SIGHT_CAR := 62.0
const SIGHT_FOOT := 42.0
const SIGHT_HELI := 165.0
const SPAWN_MIN := 78.0
const SPAWN_MAX := 132.0
const L_WORLD := 1
const CRIME_TEXT := {"hit_pedestrian": "Hit and run reported", "carjack": "Carjacking reported", "car_theft": "Vehicle theft",
	"hit_police": "Assault on a police officer", "explosion": "Explosion reported", "speeding": "Reckless driving",
	"assault": "Assault reported", "resist": "Resisting arrest", "reckless": "Reckless driving", "robbery": "Armed robbery reported"}


class Unit:
	extends RefCounted
	var veh: Vehicle
	var vid := "police"
	var crew: Array[MeshInstance3D] = []
	var looks: Array[Dictionary] = []
	var cop_of: Array = []           # officer node per seat while out of the car
	var seat_st := PackedByteArray() # per seat: 0 in the car, 1 out on foot, 2 gone
	var deployed := false
	var st := 0
	var path := PackedVector3Array()
	var pi := 0
	var repath := 0.0
	var goal := Vector3.ZERO
	var tgt := Vector3.ZERO         # steering target (world)
	var vt := 0.0                   # wanted speed (m/s)
	var direct := false
	var stuck := 0.0
	var back := 0.0
	var back_steer := 0.0
	var sees := false
	var dist := 0.0
	var lat := 0.0                  # sideways offset from the driving line (+ = left, overtaking)
	var lat_goal := 0.0
	var lat_hold := 0.0
	var flip_t := 0.0
	var life := 0.0
	var side := 1.0
	var search_p := Vector3.ZERO
	var search_t := 0.0
	var leave_at := 0.0
	var stop_t := 0.0
	var feel_t := 0.0
	var wall := false
	var obs_t := 0.0
	var prev_vel := Vector3.ZERO
	var crash_cool := 0.0
	var dead := false
	var think_i := 0

	func inside() -> int:
		return seat_st.count(0)

	func out_count() -> int:
		return seat_st.count(1)


var graph: RoadGraph
var city: CityData
var looks: Array[Dictionary] = []    # officer appearances
var units: Array[Unit] = []
var cops: Array[Cop] = []
var heli: PoliceHeli
var heat := 0.0
var seen := false
var unseen_t := 0.0
var last_seen := Vector3.ZERO
var last_vel := Vector3.ZERO
var busy := false                    # arrest / hospital sequence running
var debug_no_arrest := false         # tests: officers never take the suspect in
var perf_ms := 0.0
var _reports: Array = []             # [seconds left, kind, pos, severity]
var _rng := RandomNumberGenerator.new()
var _perc_t := 0.0
var _spawn_t := 0.0
var _taser_t := 0.0
var _rb: Array = []                  # roadblocks: {cars, cops, pos, dir}
var _rb_t := 6.0
var _heli_t := 0.0
var _slot_t := 0.0
var _adopt_t := 0.0
var _hud_level := -1
var _hud_flash := false
var _routes := 0
var _resist_t := 0.0
var _obs: Array = []                 # [pos, half width, velocity, vehicle] obstacles for unit driving
var _obs_frame := -1
var _frame := 0
var _cam: Camera3D
var _pl_vel := Vector3.ZERO


func _ready() -> void:
	name = "Police"
	_rng.randomize()


func setup(p_graph: RoadGraph, p_city: CityData, p_looks: Array[Dictionary]) -> void:
	graph = p_graph
	city = p_city
	looks = p_looks
	Game.police = self
	Game.crime.connect(_on_crime)
	var pl := Game.player as Player
	if pl and not pl.died.is_connected(_on_player_died):
		pl.died.connect(_on_player_died)


## Officer appearances: navy uniform and cap (built behind the loading screen).
static func make_looks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in 4:
		var lk := CharModel.random_look(7300 + i * 53)
		lk["top"] = CharModel.Top.LONG
		lk["bottom"] = CharModel.Bottom.PANTS
		lk["hair"] = CharModel.Hair.CAP
		lk["npc"] = CharModel.NPC_POLICE[i % 3]
		lk["build"] = 1
		lk["height"] = 1.0
		lk["top_col"] = Color(0.1, 0.13, 0.23)
		lk["bottom_col"] = Color(0.065, 0.075, 0.12)
		lk["shoe_col"] = Color(0.03, 0.03, 0.035)
		lk["accent_col"] = Color(0.045, 0.055, 0.1)
		out.append(lk)
	return out


static func prebake(lks: Array[Dictionary]) -> void:
	for lk in lks:
		CharModel.mesh_for(lk)
		CharModel.baked(lk, "drive")
		CharModel.baked(lk, "sit")


# ====================================================================== crimes & wanted level
func _on_crime(kind: String, pos: Vector3, sev: int) -> void:
	if busy or sev <= 0 or Game.player == null:
		return
	# police on the spot (or already on the case and watching) know at once
	if (Game.wanted > 0 and seen) or _cop_sees_point(pos):
		_commit(kind, pos, sev)
		return
	if kind == "car_theft" or kind == "reckless":
		return
	var w := false
	if Game.peds != null:
		w = Game.peds.witness(pos, 38.0)
	if not w and Game.traffic != null:
		w = (Game.traffic as Traffic).car_near(pos, 28.0)
	if w or sev >= 3:
		_reports.append([_rng.randf_range(4.5, 8.0), kind, pos, sev])


func _commit(kind: String, _pos: Vector3, sev: int) -> void:
	var s := clampi(sev, 1, 5)
	var before: int = Game.wanted
	heat += CRIME_HEAT[s]
	var lvl := mini(maxi(maxi(before, s), _level_for(heat)), 5)
	heat = maxf(heat, HEAT_LEVEL[lvl])
	if before == 0:
		# the description goes out: the police know roughly where the suspect is
		last_seen = (Game.player as Node3D).global_position
		last_vel = Vector3.ZERO
		unseen_t = 0.0
		_spawn_t = 1.5
		_adopt_t = 0.0
	if lvl > before:
		_toast(String(CRIME_TEXT.get(kind, "Police alerted")) if before == 0 else "Wanted level increased")
	_set_level(lvl)


func _level_for(h: float) -> int:
	var l := 0
	for i in range(1, 6):
		if h >= HEAT_LEVEL[i]:
			l = i
	return l


func _set_level(lvl: int) -> void:
	var before: int = Game.wanted
	Game.wanted = lvl
	if lvl > before:
		Game.stats["wanted_max"] = maxi(int(Game.stats.get("wanted_max", 0)), lvl)
		Audio.play_ui("wanted_up")
	_update_hud(true)


func clear_wanted(evaded: bool) -> void:
	if Game.wanted == 0 and heat == 0.0:
		return
	Game.wanted = 0
	heat = 0.0
	_reports.clear()
	for U in units:
		if U.st != US.LEAVE:
			_set_leave(U)
	if heli:
		heli.leave()
	if evaded:
		_toast("You lost the police")
	_update_hud(true)


func _toast(t: String) -> void:
	Game.notify.emit(t, "siren")


func _update_hud(force := false) -> void:
	var hud: Hud = Game.main.hud if Game.main else null
	if hud == null:
		return
	var flash := Game.wanted > 0 and not seen and unseen_t > 1.5
	if force or Game.wanted != _hud_level or flash != _hud_flash:
		_hud_level = Game.wanted
		_hud_flash = flash
		hud.set_wanted(Game.wanted, flash)


# ====================================================================== main loop
func _process(dt: float) -> void:
	var pl := Game.player as Player
	if pl == null or graph == null:
		return
	var t0 := Time.get_ticks_usec()
	_frame += 1
	_cam = get_viewport().get_camera_3d()
	_routes = 1
	_taser_t = maxf(0.0, _taser_t - dt)
	# witness reports arriving
	var i := _reports.size() - 1
	while i >= 0:
		var r: Array = _reports[i]
		r[0] = float(r[0]) - dt
		if float(r[0]) <= 0.0:
			_reports.remove_at(i)
			if not busy:
				_commit(r[1], r[2], r[3])
		i -= 1
	_perc_t -= dt
	if _perc_t <= 0.0:
		_perc_t = 0.2
		_perceive(pl)
	if Game.wanted > 0 and not busy:
		if seen:
			unseen_t = 0.0
			last_seen = pl.global_position
			last_vel = pl.velocity
			_resisting(pl, dt)
		else:
			unseen_t += dt
			var lvl: int = Game.wanted
			var away: bool = pl.global_position.distance_to(last_seen) > float(SEARCH_R[lvl])
			if (away and unseen_t > EVADE_T[lvl]) or unseen_t > EVADE_T[lvl] * 2.4:
				clear_wanted(true)
		_adopt_t -= dt
		if _adopt_t <= 0.0:
			_adopt_t = 1.0
			_adopt_patrols(pl)
	_update_hud()
	_manage_units(dt, pl)
	_manage_cops(pl)
	_manage_heli(dt, pl)
	_roadblocks(dt, pl)
	for U in units:
		if not U.dead:
			_think_unit(U, dt, pl)
	var k := units.size() - 1
	while k >= 0:
		if units[k].dead:
			units.remove_at(k)
		k -= 1
	_pl_vel = pl.velocity
	perf_ms = lerpf(perf_ms, float(Time.get_ticks_usec() - t0) / 1000.0, 0.05)


func _physics_process(dt: float) -> void:
	for U in units:
		if not U.dead:
			_drive(U, dt)


## Fleeing from units that can see you raises the heat slowly (up to three stars).
func _resisting(pl: Player, dt: float) -> void:
	if Game.wanted >= 3:
		return
	var fast := pl.velocity.length() > (10.0 if pl.state == Player.St.VEHICLE else 4.5)
	_resist_t = _resist_t + dt if fast else maxf(0.0, _resist_t - dt * 0.5)
	if _resist_t > 6.0:
		heat += dt * (2.2 if Game.wanted == 1 else 1.4)
		var lvl := mini(_level_for(heat), 3)
		if lvl > Game.wanted:
			_toast("Resisting arrest")
			_set_level(lvl)


# ====================================================================== perception
func _eye_clear(from: Vector3, to: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, L_WORLD)
	return space.intersect_ray(q).is_empty()


## Updates who can see the suspect (a few rays per pass, nearest observers first).
func _perceive(pl: Player) -> void:
	if Game.wanted == 0:
		seen = false
		return
	var pp := pl.global_position + Vector3(0, 1.2, 0)
	var night: float = float(Game.wenv.night) if Game.wenv else 0.0
	var k := 1.0 - 0.3 * night
	var cand: Array = []      # [distance, eye, object]
	for U in units:
		U.sees = false
		if U.dead or not is_instance_valid(U.veh) or U.inside() == 0:
			continue
		var e := U.veh.global_position + Vector3(0, 1.3, 0)
		var d := e.distance_to(pp)
		if d < SIGHT_CAR * k:
			cand.append([d, e, U])
	for c in cops:
		c.sees = false
		if not is_instance_valid(c) or c.st == Cop.St.DOWN or c.st == Cop.St.AIR:
			continue
		var e := c.global_position + Vector3(0, 1.6, 0)
		var d := e.distance_to(pp)
		if d < SIGHT_FOOT * k:
			cand.append([d, e, c])
	if heli and is_instance_valid(heli) and not heli.leaving:
		var e := heli.lamp_position()
		var hd := Vector2(e.x - pp.x, e.z - pp.z).length()
		if hd < SIGHT_HELI:
			cand.append([hd * 0.5, e, heli])
	cand.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var any := false
	var rays := 0
	for c: Array in cand:
		if rays >= 5:
			break
		var d: float = c[0]
		var ok := d < 7.0
		if not ok:
			rays += 1
			ok = _eye_clear(c[1], pp)
		if ok:
			any = true
			var o: Object = c[2]
			if o is Unit:
				(o as Unit).sees = true
			elif o is Cop:
				(o as Cop).sees = true
	seen = any


## Can any police observer see point p right now?
func _cop_sees_point(p: Vector3) -> bool:
	var pp := p + Vector3(0, 1.0, 0)
	var rays := 0
	var eyes: Array[Vector3] = []
	for U in units:
		if not U.dead and is_instance_valid(U.veh):
			eyes.append(U.veh.global_position + Vector3(0, 1.3, 0))
	for c in cops:
		if is_instance_valid(c):
			eyes.append(c.global_position + Vector3(0, 1.6, 0))
	if heli and is_instance_valid(heli) and not heli.leaving:
		eyes.append(heli.lamp_position())
	if Game.traffic != null:
		for A in (Game.traffic as Traffic).agents:
			if not A.dead and A.mode != Traffic.Mode.PARKED and (A.vid == "police" or A.vid == "police_suv"):
				eyes.append(A.pos + Vector3(0, 1.3, 0))
	for e in eyes:
		var d := e.distance_to(pp)
		if d > SIGHT_CAR:
			continue
		if d < 8.0:
			return true
		rays += 1
		if rays > 5:
			break
		if _eye_clear(e, pp):
			return true
	return false


# ====================================================================== units
func unit_vehicles() -> Array[Vehicle]:
	var out: Array[Vehicle] = []
	for U in units:
		if not U.dead and is_instance_valid(U.veh) and U.veh.driver == self:
			out.append(U.veh)
	return out


func _manage_units(dt: float, pl: Player) -> void:
	var lvl: int = Game.wanted
	var want := 0
	if lvl > 0 and not busy:
		want = int(CARS[clampi(Settings.preset, 0, 3)][lvl])
	var active := 0
	for U in units:
		if not U.dead and U.st != US.LEAVE:
			active += 1
	_spawn_t -= dt
	if active < want and _spawn_t <= 0.0:
		_spawn_t = _rng.randf_range(3.0, 5.5) if _spawn_unit(pl) else 0.8
	elif active > want + 1:
		for U in units:
			if not U.dead and U.st != US.LEAVE and U.dist > 60.0:
				_set_leave(U)
				break
	# units far behind (no ground collision out there) or long gone are removed
	for U in units:
		if U.dead:
			continue
		if not is_instance_valid(U.veh):
			_drop(U)
			continue
		var vp := U.veh.global_position
		var far: bool = U.dist > 175.0 or (Game.streamer != null and not Game.streamer.physics_ready_at(vp))
		var leave_done := U.st == US.LEAVE and ((U.dist > 75.0 and not _in_view(vp, 3.0)) or U.life > 60.0 + U.leave_at)
		if (far or leave_done) and U.out_count() == 0:
			_remove_unit(U)


func _in_view(p: Vector3, r: float) -> bool:
	if _cam == null:
		return false
	var d := p - _cam.global_position
	if d.dot(-_cam.global_basis.z) < -r - 2.0:
		return false
	return _cam.is_position_in_frustum(p) or _cam.is_position_in_frustum(p + Vector3(0, 1.5, 0)) or d.length() < 12.0


func _occupied(p: Vector3, r: float) -> bool:
	if Game.vehicles and not Game.vehicles.near(p, r).is_empty():
		return true
	if Game.traffic != null:
		var r2 := r * r
		for A in (Game.traffic as Traffic).agents:
			if not A.dead and A.pos.distance_squared_to(p) < r2:
				return true
	return false


func _spawn_unit(pl: Player) -> bool:
	if Game.vehicles == null:
		return false
	var pp := pl.global_position
	var focus := last_seen
	for attempt in 14:
		var ang := _rng.randf() * TAU
		var r := _rng.randf_range(SPAWN_MIN, SPAWN_MAX)
		var p := pp + Vector3(cos(ang) * r, 0, sin(ang) * r)
		var lanes: PackedInt32Array = graph.chunk_lanes.get(CityData.chunk_of(p.x, p.z), PackedInt32Array())
		if lanes.is_empty():
			continue
		var l := lanes[_rng.randi() % lanes.size()]
		var len := graph.length[l]
		if len < 16.0:
			continue
		var s := _rng.randf_range(5.0, len - 7.0)
		var kk := graph.seg_at(l, s)
		var q := graph.pos_at(l, s, kk)
		var d := q.distance_to(pp)
		if d < SPAWN_MIN * 0.8 or d > SPAWN_MAX + 12.0:
			continue
		if Game.streamer != null and not Game.streamer.physics_ready_at(q):
			continue
		if d < 125.0 and _in_view(q, 3.0):
			continue
		var dir := graph.dir_at(l, kk)
		if attempt < 9 and dir.dot((focus - q).normalized()) < -0.2:
			continue
		if _occupied(q, 9.0):
			continue
		var vid := "police"
		if Game.wanted >= 4 and _rng.randf() < (0.5 if Game.wanted == 4 else 0.75):
			vid = "police_suv"
		var xf := Transform3D(Basis.looking_at(dir, Vector3.UP), q + Vector3(0, 0.04, 0))
		var v := Game.vehicles.spawn_xf(vid, xf)
		v.linear_velocity = dir * 11.0
		_make_unit(v, null, {})
		return true
	return false


## Wraps a vehicle (freshly spawned or taken over from traffic) into a police unit with a crew.
func _make_unit(v: Vehicle, driver_mi: MeshInstance3D, driver_look: Dictionary) -> Unit:
	var U := Unit.new()
	U.veh = v
	U.vid = v.vid
	U.side = 1.0 if _rng.randf() < 0.5 else -1.0
	U.think_i = _rng.randi() % 8
	v.ai_driven = true
	v.driver = self
	v.freeze = false
	v.sleeping = false
	v.start_engine()
	v.siren_on = true
	v.lights_on = Game.wenv != null and float(Game.wenv.night) > 0.3
	var n := mini(2, v.seat_count())
	for i in n:
		var lk: Dictionary = looks[_rng.randi() % looks.size()]
		var mi: MeshInstance3D = null
		if i == 0 and driver_mi != null and is_instance_valid(driver_mi):
			mi = driver_mi
			if not driver_look.is_empty():
				lk = driver_look
		else:
			mi = MeshInstance3D.new()
			mi.mesh = CharModel.baked(lk, v.seat_anim(i))
			mi.material_override = CharModel.material()
			CharModel.paint_instance(mi, lk)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			v.visual.add_child(mi)
			mi.transform = v.seat_root(i)
		U.looks.append(lk)
		U.crew.append(mi)
		U.cop_of.append(null)
		U.seat_st.append(0)
	v.crashed.connect(_on_unit_crash.bind(U))
	units.append(U)
	return U


## Patrol cars in the traffic that see the suspect join the pursuit.
func _adopt_patrols(pl: Player) -> void:
	if Game.traffic == null:
		return
	var tr := Game.traffic as Traffic
	var pp := pl.global_position + Vector3(0, 1.0, 0)
	var lvl: int = Game.wanted
	var active := 0
	for U in units:
		if not U.dead and U.st != US.LEAVE:
			active += 1
	if active >= int(CARS[clampi(Settings.preset, 0, 3)][lvl]) + 1:
		return
	for A in tr.agents:
		if A.dead or A.mode == Traffic.Mode.PARKED or not (A.vid == "police" or A.vid == "police_suv"):
			continue
		var d := A.pos.distance_to(pp)
		if d > 70.0 or (Game.streamer != null and not Game.streamer.physics_ready_at(A.pos)):
			continue
		if d > 10.0 and not _eye_clear(A.pos + Vector3(0, 1.3, 0), pp):
			continue
		var got := tr.hand_over(A)
		if got.is_empty():
			continue
		_make_unit(got[0], got[1], got[2])
		return


func _set_leave(U: Unit) -> void:
	U.st = US.LEAVE
	U.path.clear()
	U.leave_at = U.life
	if is_instance_valid(U.veh):
		U.veh.siren_on = false
	for i in U.cop_of.size():
		var o: Variant = U.cop_of[i]
		if U.seat_st[i] == 1 and is_instance_valid(o):
			(o as Cop).st = Cop.St.RETURN


## Unit off the books: free its car (when nobody sees it) and its crew meshes.
func _remove_unit(U: Unit) -> void:
	U.dead = true
	for i in U.cop_of.size():
		var o: Variant = U.cop_of[i]
		if U.seat_st[i] == 1 and is_instance_valid(o):
			(o as Cop).unit = null
	if is_instance_valid(U.veh):
		if U.veh.driver == self:
			U.veh.queue_free()


## The car is left behind (wrecked, stolen, crew gone): officers inside get out, the car stays.
func _drop(U: Unit, bail := false) -> void:
	if U.dead:
		return
	var v := U.veh
	if bail and is_instance_valid(v) and not v.wrecked and U.dist < 90.0 and Game.wanted > 0:
		_deploy(U, true)
	U.dead = true
	for i in U.cop_of.size():
		var o: Variant = U.cop_of[i]
		if U.seat_st[i] == 1 and is_instance_valid(o):
			(o as Cop).unit = null
	if is_instance_valid(v):
		for i in U.crew.size():
			if U.seat_st[i] == 0 and is_instance_valid(U.crew[i]):
				U.crew[i].queue_free()
		if v.driver == self:
			v.driver = null
			v.ai_driven = false
			v.throttle = 0.0
			v.brake_in = 0.0
			v.steer_in = 0.0
		v.siren_on = false


func _on_unit_crash(v: Vehicle, dv: float, U: Unit) -> void:
	var pl := Game.player as Player
	if pl == null or busy or dv < 3.0 or U.crash_cool > 0.0:
		return
	if v.last_hit_by != pl or pl.vehicle == null or not is_instance_valid(pl.vehicle):
		return
	# whose fault: who was driving into whom just before the hit
	var dir := v.global_position - pl.vehicle.global_position
	dir.y = 0.0
	dir = dir.normalized()
	var a := _pl_vel.dot(dir)
	var b := -U.prev_vel.dot(dir)
	if a > b + (1.0 if Game.wanted < 3 else 5.0):
		U.crash_cool = 4.0
		Game.crime.emit("hit_police", v.global_position, 2)


func _think_unit(U: Unit, dt: float, pl: Player) -> void:
	var v := U.veh
	if not is_instance_valid(v):
		_drop(U)
		return
	U.life += dt
	U.crash_cool = maxf(0.0, U.crash_cool - dt)
	U.prev_vel = v.linear_velocity
	var vp := v.global_position
	U.dist = vp.distance_to(pl.global_position)
	# stolen by the player (while the crew was out)
	if v.driver != null and v.driver != self:
		_drop(U)
		return
	# wrecked, burning, sinking, upside down or shot to pieces: the crew bails out
	if v.wrecked or v.burn_t >= 0.0 or v.submerged > 0.4 or v.health < 220.0:
		_drop(U, true)
		return
	if v.global_basis.y.y < 0.35:
		U.flip_t += dt
		if U.flip_t > 2.0:
			_drop(U, true)
			return
	else:
		U.flip_t = 0.0
	if Game.wanted == 0 and U.st != US.LEAVE:
		_set_leave(U)
	match U.st:
		US.STOP:
			_think_stop(U, dt, pl)
		US.LEAVE:
			_think_leave(U, dt, pl)
		_:
			_think_pursue(U, dt, pl)
	if U.st != US.STOP and v.driver == self:
		_avoid(U, dt)
		_feelers(U, dt)


func _think_pursue(U: Unit, dt: float, pl: Player) -> void:
	var v := U.veh
	var vp := v.global_position
	var know := seen or unseen_t < 2.5
	var pv: Vehicle = pl.vehicle if pl.state == Player.St.VEHICLE and is_instance_valid(pl.vehicle) else null
	var target := pl.global_position
	if not know:
		U.search_t -= dt
		if U.search_p == Vector3.ZERO or U.search_p.distance_to(vp) < 18.0 or U.search_t <= 0.0:
			U.search_p = _search_point()
			U.search_t = 25.0
			U.path.clear()
		target = U.search_p
	else:
		U.search_p = Vector3.ZERO
	var d := target.distance_to(vp)
	U.direct = know and ((U.sees and d < 48.0) or d < 16.0)
	if U.direct:
		_direct_target(U, pl, pv)
	else:
		U.repath -= dt
		if (U.path.size() < 2 or U.repath <= 0.0 or U.goal.distance_to(target) > 30.0) and _routes > 0:
			_routes -= 1
			U.path = graph.drive_path(vp, -v.global_basis.z, target)
			U.pi = 0
			U.goal = target
			U.repath = 3.5 if know else 8.0
		_path_target(U)
		if not know:
			U.vt = minf(U.vt, 16.0)
	# the suspect is on foot nearby, or stopped in a car: stop and send the officers
	if know and Game.wanted > 0 and U.inside() > 0:
		var pslow := pv == null or absf(pv.fwd_speed) < 2.0
		var near := d < (17.0 if pv == null else 12.0)
		if pslow and near and _on_foot_count() < 7:
			U.st = US.STOP
			U.stop_t = 0.0


func _think_stop(U: Unit, dt: float, _pl: Player) -> void:
	var v := U.veh
	U.stop_t += dt
	U.vt = 0.0
	U.tgt = v.global_position - v.global_basis.z * 5.0
	if U.out_count() > 0 or v.driver != self:
		return
	if U.deployed:
		# everybody back on board (the suspect got away from them): drive again
		U.deployed = false
		U.st = US.PURSUE if Game.wanted > 0 else US.LEAVE
	elif absf(v.fwd_speed) < 1.3 and U.stop_t > 0.3:
		if Game.wanted > 0 and U.inside() > 0:
			_deploy(U, false)
			U.deployed = true
		else:
			U.st = US.LEAVE
	elif U.stop_t > 6.0:
		U.st = US.PURSUE


func _think_leave(U: Unit, _dt: float, pl: Player) -> void:
	var v := U.veh
	if U.out_count() > 0:
		U.vt = 0.0
		U.tgt = v.global_position - v.global_basis.z * 5.0
		return
	if U.path.size() < 2 and _routes > 0:
		_routes -= 1
		var away := v.global_position - pl.global_position
		away.y = 0.0
		away = away.normalized() if away.length() > 1.0 else -v.global_basis.z
		U.path = graph.drive_path(v.global_position, -v.global_basis.z, v.global_position + away * 260.0)
		U.pi = 0
	_path_target(U)
	U.vt = minf(U.vt, 13.0)


## Nearby point to look for the suspect: around the last sighting, ahead of where they were going.
func _search_point() -> Vector3:
	var lvl := maxi(Game.wanted, 1)
	var c := last_seen + Vector3(last_vel.x, 0, last_vel.z) * 3.0
	for i in 6:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(15.0, SEARCH_R[lvl] * 0.65)
		var p := c + Vector3(cos(a) * r, 0, sin(a) * r)
		var nl := graph.nearest_lane(p, 45.0)
		if not nl.is_empty():
			return graph.point(nl[0], nl[1])
	return last_seen


## Close and in sight: aim the car at the suspect (follow, box in, or PIT from three stars).
func _direct_target(U: Unit, pl: Player, pv: Vehicle) -> void:
	var v := U.veh
	var vp := v.global_position
	var lvl: int = Game.wanted
	if pv != null:
		var pvel := pv.linear_velocity
		var ps := Vector2(pvel.x, pvel.z).length()
		var pf := -pv.global_basis.z
		pf.y = 0.0
		pf = pf.normalized()
		var pr := Vector3(-pf.z, 0, pf.x)
		var pp := pv.global_position
		var lead := clampf(vp.distance_to(pp) / maxf(absf(v.fwd_speed) + 4.0, 6.0), 0.0, 1.0)
		var vf := -v.global_basis.z
		var ahead := (vp - pp).dot(pf)
		if ps > 4.0 and ahead > 2.0 and vf.dot(pf) < -0.2:
			# oncoming: no head-on games. Pull over to our right, let them by, turn after them.
			var vr := Vector3(-vf.z, 0, vf.x)
			U.tgt = vp + vf * 12.0 + vr * 4.0
			U.vt = 2.5
			return
		if ps > 4.0 and lvl >= 3 and ahead < 1.5:
			# PIT: drive into the rear quarter
			U.tgt = pp + pvel * lead - pf * pv.model.half_ext.z * 0.75 + pr * U.side * (pv.model.half_ext.x + 0.3)
			U.vt = ps + 8.0
		elif ps > 3.0:
			# stay on their tail
			U.tgt = pp - pf * (8.0 + ps * 0.25) + pvel * lead
			var gap := (pp - vp).dot(pf)
			U.vt = maxf(0.0, ps + clampf((gap - 10.0) * 0.45, -6.0, 9.0))
		else:
			# stopped: pull up next to the driver door
			var stop_p := pp + pr * U.side * 4.2 - pf * 2.5
			U.tgt = stop_p
			U.vt = clampf(vp.distance_to(stop_p) * 0.55, 0.0, 12.0)
		# never close in faster than we can brake: a PIT is a nudge, not a head-on ram
		var to_p := pp - vp
		to_p.y = 0.0
		var dist := to_p.length()
		var away := pvel.dot(to_p / maxf(dist, 0.1))
		var gap := maxf(dist - pv.model.half_ext.z - v.model.half_ext.z - 1.2, 0.0)
		U.vt = clampf(away + sqrt(2.0 * 6.0 * gap) + (3.5 if ps > 4.0 and lvl >= 3 else 0.8), 0.0, U.vt)
	else:
		var pp := pl.global_position
		var to := pp - vp
		to.y = 0.0
		var dl := to.length()
		U.tgt = pp - to / maxf(dl, 0.1) * 5.0
		U.vt = clampf((dl - 6.0) * 0.7, 0.0, 20.0)


## Pure-pursuit target on the route, and a speed for the sharpest bend coming up.
func _path_target(U: Unit) -> void:
	var v := U.veh
	var vp := v.global_position
	var P := U.path
	if P.size() < 2:
		U.tgt = U.goal if U.goal != Vector3.ZERO else vp - v.global_basis.z * 10.0
		U.vt = 12.0
		return
	while U.pi < P.size() - 2:
		var a := P[U.pi]
		var ab := P[U.pi + 1] - a
		var t := (vp - a).dot(ab) / maxf(ab.length_squared(), 0.01)
		if t > 1.0 or P[U.pi + 1].distance_to(vp) < 2.5:
			U.pi += 1
		else:
			break
	var a0 := P[U.pi]
	var ab0 := P[U.pi + 1] - a0
	var t0 := clampf((vp - a0).dot(ab0) / maxf(ab0.length_squared(), 0.01), 0.0, 1.0)
	var q := a0 + ab0 * t0
	var spd := absf(v.fwd_speed)
	var la := clampf(spd * 0.7, 6.0, 20.0)
	var cur := q
	var rem := la
	var j := U.pi + 1
	while j < P.size():
		var sl := cur.distance_to(P[j])
		if sl >= rem:
			cur = cur.lerp(P[j], rem / maxf(sl, 0.001))
			rem = 0.0
			break
		rem -= sl
		cur = P[j]
		j += 1
	var dir := ab0.normalized()
	dir.y = 0.0
	var left := Vector3(dir.z, 0, -dir.x)
	U.tgt = cur + left * U.lat
	# speed: the sharpest bend within reach
	var reach := 20.0 + spd * 1.4
	var acc := 0.0
	var turn := 0.0
	var prev := dir
	var k := U.pi + 1
	var last := q
	while k < P.size() and acc < reach:
		var seg := P[k] - last
		var sl := seg.length()
		if sl > 0.5:
			var sd := Vector3(seg.x, 0, seg.z).normalized()
			turn = maxf(turn, prev.angle_to(sd) * clampf(1.4 - acc / reach, 0.4, 1.0))
			acc += sl
			last = P[k]
		k += 1
	var vmax := 40.0 if Game.wanted >= 3 else 33.0
	U.vt = lerpf(vmax, 8.5, clampf(turn / 1.3, 0.0, 1.0))
	var to_end := P[P.size() - 1].distance_to(vp)
	if to_end < 30.0:
		U.vt = minf(U.vt, 5.0 + to_end * 0.6)
	if absf(U.lat) > 1.0:
		U.vt = minf(U.vt, 24.0)


## Things on the road ahead: hang back, or overtake on the left (oncoming side) / right.
func _avoid(U: Unit, dt: float) -> void:
	U.lat_hold = maxf(0.0, U.lat_hold - dt)
	U.lat = move_toward(U.lat, U.lat_goal, dt * 3.2)
	U.obs_t -= dt
	if U.obs_t > 0.0 or U.direct:
		if U.direct:
			U.lat_goal = 0.0
		return
	U.obs_t = 0.12
	_gather_obs()
	var v := U.veh
	var spd := maxf(v.fwd_speed, 0.0)
	var dir := (U.tgt - v.global_position)
	dir.y = 0.0
	if dir.length() < 0.5:
		return
	dir = dir.normalized()
	var look := 12.0 + spd * 1.3
	var here := _corridor(U, dir, 0.0, look)
	if here.x < look and here.y < spd - 1.0:
		var best := U.lat_goal
		var best_gap := here.x
		for off: float in [3.4, -3.2, 6.6]:
			if absf(off - U.lat_goal) < 0.5:
				continue
			var g := _corridor(U, dir, off - U.lat, look)
			if g.x > best_gap + 6.0:
				best_gap = g.x
				best = off
		if best != U.lat_goal:
			U.lat_goal = best
			U.lat_hold = 2.2
		elif here.x < 18.0:
			U.vt = minf(U.vt, maxf(here.y, 0.0) + here.x * 0.3)
	elif U.lat_goal != 0.0 and U.lat_hold <= 0.0:
		if _corridor(U, dir, -U.lat, look * 0.7).x > look * 0.7:
			U.lat_goal = 0.0


## Nearest obstacle in a car-wide corridor `off` metres to our left (- right): (gap, its speed).
func _corridor(U: Unit, dir: Vector3, off: float, look: float) -> Vector2:
	var v := U.veh
	var right := Vector3(-dir.z, 0, dir.x)
	var c := v.global_position - right * off
	var hw := v.model.half_ext.x + 0.45
	var best := 1e9
	var bv := 0.0
	var pv: Vehicle = (Game.player as Player).vehicle if Game.player else null
	for o: Array in _obs:
		var ov: Variant = o[3]
		if ov == v or (ov != null and ov == pv):
			continue
		var rel: Vector3 = (o[0] as Vector3) - c
		var along := rel.dot(dir)
		if along < 0.0 or along > look:
			continue
		var lat := rel.dot(right)
		if absf(lat) < hw + float(o[1]):
			if along < best:
				best = along
				bv = (o[2] as Vector3).dot(dir)
	return Vector2(best, bv)


func _gather_obs() -> void:
	if _obs_frame == _frame:
		return
	_obs_frame = _frame
	_obs.clear()
	var pp := (Game.player as Node3D).global_position
	if Game.traffic != null:
		for A in (Game.traffic as Traffic).agents:
			if A.dead or A.mode == Traffic.Mode.PHYS:
				continue
			if A.pos.distance_squared_to(pp) > 200.0 * 200.0:
				continue
			_obs.append([A.pos, A.half_w + 0.2, A.fwd * A.v, null])
	if Game.vehicles != null:
		for v in Game.vehicles.list:
			if v.global_position.distance_squared_to(pp) > 200.0 * 200.0:
				continue
			_obs.append([v.global_position, v.model.half_ext.x + 0.2, v.linear_velocity, v])


## Wall straight ahead (driving off-road at the suspect, cutting a corner): brake, steer clear.
func _feelers(U: Unit, dt: float) -> void:
	U.feel_t -= dt
	if U.feel_t > 0.0:
		if U.wall:
			U.vt = minf(U.vt, 5.0)
		return
	U.feel_t = 0.15
	var v := U.veh
	var spd := maxf(v.fwd_speed, 0.0)
	if spd < 3.0:
		U.wall = false
		return
	var f := -v.global_basis.z
	var from := v.global_position + Vector3(0, 0.7, 0) + f * v.model.half_ext.z
	var to := from + f * (2.5 + spd * 0.55)
	U.wall = not _eye_clear(from, to)
	if U.wall:
		U.vt = minf(U.vt, 5.0)


## Vehicle controls for a unit (physics rate): pure pursuit steering, speed by throttle / brake,
## reversing out when stuck or when the target is behind.
func _drive(U: Unit, dt: float) -> void:
	var v := U.veh
	if not is_instance_valid(v) or v.driver != self:
		return
	var spd := v.fwd_speed
	if U.back > 0.0:
		U.back -= dt
		v.handbrake = false
		v.throttle = 0.0
		v.brake_in = 0.85
		v.steer_in = U.back_steer
		return
	var local := v.global_transform.affine_inverse() * U.tgt
	var dl := Vector2(local.x, local.z).length()
	var la := maxf(dl, 3.0)
	var alpha := atan2(local.x, -local.z)
	var want := atan2(2.0 * 2.8 * sin(alpha), la)
	if absf(alpha) > PI * 0.5:
		# target behind: full lock towards it (pure pursuit alone would barely turn at 180 degrees)
		want = (signf(local.x) if absf(local.x) > 0.4 else 1.0) * v._max_steer
	var lim := maxf(v._max_steer / (1.0 + spd * spd / 420.0), 0.12 * v._max_steer)
	v.steer_in = clampf(want / lim, -1.0, 1.0)
	var vt := U.vt
	# target close behind: back up and swing round
	if local.z > 1.5 and dl < 16.0 and absf(spd) < 5.0 and vt > 0.5:
		U.back = 1.1
		U.back_steer = -signf(local.x) if absf(local.x) > 0.3 else 1.0
		return
	vt = minf(vt, lerpf(60.0, 6.5, clampf(absf(alpha) / 1.1, 0.0, 1.0)))
	if vt < 0.4 and absf(spd) < 1.0:
		v.throttle = 0.0
		v.brake_in = 0.0
		v.handbrake = true
		U.stuck = 0.0
		return
	v.handbrake = false
	var err := vt - spd
	if err > 0.0:
		v.throttle = clampf(err * 0.3 + 0.15, 0.0, 1.0)
		v.brake_in = 0.0
	else:
		v.throttle = 0.0
		v.brake_in = clampf(-err * 0.25, 0.0, 1.0) if spd > 0.6 else 0.0
	# stuck against something: reverse with the wheel turned the other way
	if v.throttle > 0.3 and absf(spd) < 0.9:
		U.stuck += dt
	else:
		U.stuck = maxf(0.0, U.stuck - dt * 2.0)
	if U.stuck > 1.2:
		U.stuck = 0.0
		U.back = 1.3
		U.back_steer = -v.steer_in if absf(v.steer_in) > 0.2 else (1.0 if _rng.randf() < 0.5 else -1.0)


# ====================================================================== officers on foot
func _on_foot_count() -> int:
	var n := 0
	for c in cops:
		if is_instance_valid(c):
			n += 1
	return n


## Crew gets out (doors open) and goes after the suspect on foot.
func _deploy(U: Unit, bail: bool) -> void:
	var v := U.veh
	var pl := Game.player as Node3D
	for i in U.crew.size():
		if U.seat_st[i] != 0 or not is_instance_valid(U.crew[i]):
			continue
		var ex := v.global_transform * v.seat_exit(i)
		var space := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(ex + Vector3(0, 1.5, 0), ex - Vector3(0, 3.0, 0), L_WORLD)
		var hit := space.intersect_ray(q)
		if hit:
			ex = hit["position"] + Vector3(0, 0.05, 0)
		var c := Cop.new()
		c.setup(self, U.looks[i], U, i)
		add_child(c)
		c.global_position = ex
		var to := pl.global_position - ex
		c.face(atan2(-to.x, -to.z))
		c.st = Cop.St.CHASE
		cops.append(c)
		U.cop_of[i] = c
		U.seat_st[i] = 1
		U.crew[i].visible = false
		var door := v.seat_door(i)
		if door >= 0:
			v.set_door(door, true)
	if not bail:
		v.driver = null
		v.throttle = 0.0
		v.brake_in = 0.0
		v.steer_in = 0.0
		v.handbrake = true
	get_tree().create_timer(0.9, false).timeout.connect(func() -> void:
		if is_instance_valid(v):
			for i in v.seat_count():
				var dk := v.seat_door(i)
				if dk >= 0:
					v.set_door(dk, false))


## An officer is back at the car door: gets in. When the whole crew is in, the unit drives again.
func board(c: Cop) -> void:
	var U := c.unit as Unit
	if U == null or U.dead or not is_instance_valid(U.veh) or c.seat >= U.seat_st.size():
		cops.erase(c)
		c.queue_free()
		return
	var v := U.veh
	if v.driver != null and v.driver != self:
		return
	U.seat_st[c.seat] = 0
	U.cop_of[c.seat] = null
	if is_instance_valid(U.crew[c.seat]):
		U.crew[c.seat].visible = true
	cops.erase(c)
	c.queue_free()
	if U.out_count() == 0:
		_all_aboard(U)


func _all_aboard(U: Unit) -> void:
	var v := U.veh
	if U.inside() == 0:
		_drop(U)
		return
	v.driver = self
	v.ai_driven = true
	v.handbrake = false
	v.start_engine()
	U.stuck = 0.0
	U.back = 0.0
	U.deployed = false
	U.st = US.PURSUE if Game.wanted > 0 and U.st != US.LEAVE else US.LEAVE
	U.path.clear()


## Officers whose car is close enough to walk back to.
func unit_car_near(c: Cop, r: float) -> bool:
	var U := c.unit as Unit
	return U != null and not U.dead and is_instance_valid(U.veh) and U.veh.driver == null and U.veh.global_position.distance_to(c.global_position) < r


func unit_door(c: Cop) -> Vector3:
	var U := c.unit as Unit
	if U == null or U.dead or not is_instance_valid(U.veh) or (U.veh.driver != null and U.veh.driver != self):
		return Vector3.INF
	return U.veh.global_transform * U.veh.seat_exit(c.seat)


func taser_ready() -> bool:
	return _taser_t <= 0.0


func taser_cooldown() -> float:
	_taser_t = 4.0
	return _rng.randf_range(5.0, 7.0)


func _manage_cops(pl: Player) -> void:
	var pp := pl.global_position
	_slot_t -= get_process_delta_time()
	if _slot_t <= 0.0:
		_slot_t = 0.3
		_assign_slots(pp)
	var i := cops.size() - 1
	while i >= 0:
		var c := cops[i]
		if not is_instance_valid(c):
			cops.remove_at(i)
			i -= 1
			continue
		var d := c.global_position.distance_to(pp)
		var gone := c.unit == null and (Game.wanted == 0 or d > 85.0) and not _in_view(c.global_position, 1.0)
		if d > 160.0 or (gone and d > 25.0):
			cops.remove_at(i)
			_cop_gone(c)
		i -= 1


## The officer closest to the suspect makes the arrest (slot 0); the others take cover spots round them.
func _assign_slots(pp: Vector3) -> void:
	var chasers: Array = []
	for c in cops:
		if is_instance_valid(c) and (c.st == Cop.St.CHASE or c.st == Cop.St.AIM):
			chasers.append([c.global_position.distance_squared_to(pp), c])
	chasers.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for k in chasers.size():
		(chasers[k][1] as Cop).slot = k


## Keep officers from standing inside each other.
func separation(c: Cop) -> Vector3:
	var p := c.global_position
	var f := Vector3.ZERO
	for o in cops:
		if o == c or not is_instance_valid(o):
			continue
		var d := p - o.global_position
		d.y = 0.0
		var l := d.length()
		if l < 0.95:
			f += (d / l if l > 0.01 else Vector3(1, 0, 0).rotated(Vector3.UP, c.get_instance_id() % 7)) * (0.95 - l) * 5.0
	return f


## An officer leaves the simulation: back in the car when nobody is looking, otherwise one short.
func _cop_gone(c: Cop) -> void:
	var U := c.unit as Unit
	if U != null and not U.dead and is_instance_valid(U.veh) and c.seat < U.seat_st.size() and U.seat_st[c.seat] == 1:
		U.cop_of[c.seat] = null
		if not _in_view(U.veh.global_position, 3.0) and (U.veh.driver == null or U.veh.driver == self):
			U.seat_st[c.seat] = 0
			if is_instance_valid(U.crew[c.seat]):
				U.crew[c.seat].visible = true
		else:
			U.seat_st[c.seat] = 2
		if U.out_count() == 0:
			_all_aboard(U)
	c.queue_free()


## Officers standing in the road for the traffic AI.
func road_obstacles(tr: Traffic) -> void:
	for c in cops:
		if is_instance_valid(c):
			var f := Vector3(-sin(c.facing), 0, -cos(c.facing))
			tr.add_obstacle(c.global_position, f, 0.4 if c.st != Cop.St.DOWN else 0.9, 0.4, c.velocity, true)


# ====================================================================== helicopter
func _manage_heli(dt: float, pl: Player) -> void:
	if heli != null and (not is_instance_valid(heli) or heli.gone):
		heli = null
	_heli_t -= dt
	if Game.wanted >= 3 and heli == null and not busy and _heli_t <= 0.0:
		var a := _rng.randf() * TAU
		var at := pl.global_position + Vector3(cos(a) * 230.0, 70.0, sin(a) * 230.0)
		heli = PoliceHeli.new()
		heli.setup(self, city, at)
		add_child(heli)
		heli.global_position = at
		_heli_t = 20.0
	elif heli != null and Game.wanted < 3 and not heli.leaving:
		heli.leave()


func heli_focus() -> Vector3:
	var pl := Game.player as Node3D
	if pl == null:
		return last_seen
	return pl.global_position if (seen or unseen_t < 3.0) else last_seen


func heli_focus_vel() -> Vector3:
	var pl := Game.player as Player
	if pl == null or not (seen or unseen_t < 3.0):
		return Vector3.ZERO
	return Vector3(pl.velocity.x, 0, pl.velocity.z)


# ====================================================================== roadblocks
func _roadblocks(dt: float, pl: Player) -> void:
	var pp := pl.global_position
	var i := _rb.size() - 1
	while i >= 0:
		var rb: Dictionary = _rb[i]
		var c: Vector3 = rb["pos"]
		var d := c.distance_to(pp)
		var passed := (pp - c).dot(rb["dir"]) > 80.0
		if (Game.wanted == 0 or passed or d > 260.0) and (not _in_view(c, 6.0) or d > 200.0):
			for v: Variant in rb["cars"]:
				if is_instance_valid(v) and (v as Vehicle).driver == null:
					(v as Vehicle).queue_free()
			for o: Variant in rb["cops"]:
				if is_instance_valid(o):
					cops.erase(o)
					(o as Cop).queue_free()
			_rb.remove_at(i)
		elif not rb["manned"] and d < 120.0:
			_man_roadblock(rb)
		i -= 1
	_rb_t -= dt
	if Game.wanted < 3 or busy or _rb_t > 0.0 or not _rb.is_empty():
		return
	var pv: Vehicle = pl.vehicle if pl.state == Player.St.VEHICLE else null
	if pv == null or not is_instance_valid(pv) or pv.fwd_speed < 12.0:
		return
	_rb_t = 6.0
	var f := -pv.global_basis.z
	f.y = 0.0
	var nl := graph.nearest_lane(pv.global_position, 8.0, f.normalized())
	if nl.is_empty():
		return
	var spot := _ahead_on_road(nl[0], nl[1], _rng.randf_range(135.0, 175.0))
	if spot.is_empty():
		return
	if _place_roadblock(spot[0], spot[1]):
		_rb_t = _rng.randf_range(30.0, 45.0)


## Follows the road straight on from lane l at s for `dist` metres: [lane, s] on a road lane with
## room on both sides, or [].
func _ahead_on_road(l: int, s: float, dist: float) -> Array:
	var lane := l
	var at := s + dist
	var guard := 0
	while guard < 24:
		guard += 1
		var len := graph.length[lane]
		if at <= len:
			if graph.kind[lane] == RoadGraph.ROAD and len > 34.0:
				return [lane, clampf(at, 16.0, len - 16.0)]
			at = len
		at -= len
		var nexts: PackedInt32Array = graph.next[lane]
		if nexts.is_empty():
			return []
		var best := nexts[0]
		for n in nexts:
			if graph.kind[n] == RoadGraph.CONN and graph.turn[n] == RoadGraph.Turn.STRAIGHT:
				best = n
		lane = best
	return []


func _place_roadblock(l: int, s: float) -> bool:
	if Game.vehicles == null:
		return false
	var k := graph.seg_at(l, s)
	var q := graph.pos_at(l, s, k)
	var d := graph.dir_at(l, k)
	d.y = 0.0
	d = d.normalized()
	var right := Vector3(-d.z, 0, d.x)
	var c: int = graph.cls[l]
	var W: float = CityStyle.RC_LANE_W[c]
	var M: float = CityStyle.RC_MEDIAN[c]
	var L: int = CityStyle.RC_LANES[c]
	var centre := q - right * (M * 0.5 + W * (float(graph.idx[l]) + 0.5))
	if _occupied(centre, 12.0):
		return false
	var cars: Array = []
	var offs: Array[float] = [M * 0.5 + W * L * 0.5, -(M * 0.5 + W * L * 0.5)]
	if L >= 3:
		offs = [M * 0.5 + W * L * 0.3, M * 0.5 + W * L * 0.78, -(M * 0.5 + W * L * 0.5)]
	var yaw0 := atan2(-d.x, -d.z)
	for j in offs.size():
		var p := centre + right * offs[j] + Vector3(0, 0.05, 0)
		var yaw := yaw0 + (1.25 if j % 2 == 0 else -1.25)
		var v := Game.vehicles.spawn("police_suv" if Game.wanted >= 4 and j == 0 else "police", p, yaw)
		v.siren_on = true
		v.lights_on = true
		v.start_engine()
		cars.append(v)
	_rb.append({"cars": cars, "cops": [], "pos": centre, "dir": -d, "manned": false})
	return true


func _man_roadblock(rb: Dictionary) -> void:
	rb["manned"] = true
	var c: Vector3 = rb["pos"]
	var toward: Vector3 = rb["dir"]
	var right := Vector3(-toward.z, 0, toward.x)
	var space := get_world_3d().direct_space_state
	for j in 2:
		var p := c + toward * -4.5 + right * (3.0 if j == 0 else -3.0)
		var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 3, 0), p - Vector3(0, 4, 0), L_WORLD)
		var hit := space.intersect_ray(q)
		if hit:
			p = hit["position"] + Vector3(0, 0.05, 0)
		var cop := Cop.new()
		cop.setup(self, looks[_rng.randi() % looks.size()], null)
		add_child(cop)
		cop.global_position = p
		cop.guard_pos = p
		cop.face(atan2(-toward.x, -toward.z))
		cop.st = Cop.St.GUARD
		cops.append(cop)
		(rb["cops"] as Array).append(cop)


# ====================================================================== arrest / hospital
## An officer has the suspect: arrested.
func bust(_by: Node) -> void:
	if busy or Game.wanted <= 0 or debug_no_arrest:
		return
	var pl := Game.player as Player
	if pl == null or pl.state == Player.St.SCRIPTED:
		return
	busy = true
	pl.controllable = false
	Controls.release_all()
	if pl.state == Player.St.VEHICLE and pl.vehicle != null and is_instance_valid(pl.vehicle):
		var v := pl.vehicle
		v.is_player = false
		v.throttle = 0.0
		v.brake_in = 0.0
		v.steer_in = 0.0
		v.handbrake = true
	elif pl.state != Player.St.DOWN:
		pl.state = Player.St.SCRIPTED
		pl.velocity = Vector3.ZERO
		pl.model.play("hands_up", 0.25)
	for c in cops:
		if is_instance_valid(c) and c.st != Cop.St.DOWN and c.st != Cop.St.AIR:
			c.st = Cop.St.IDLE
	var fee := mini(Game.cash + Game.bank, 150 + int(float(Game.cash) * 0.1))
	_sequence("ARRESTED", tr("Bail paid: %s") % Game.money_str(fee), Color(0.45, 0.68, 1.0), "police", fee)


func _on_player_died() -> void:
	if busy:
		return
	busy = true
	var pl := Game.player as Player
	pl.controllable = false
	Controls.release_all()
	if pl.vehicle != null and is_instance_valid(pl.vehicle):
		pl.vehicle.is_player = false
		pl.vehicle.throttle = 0.0
	var fee := mini(Game.cash + Game.bank, 250 + int(float(Game.cash) * 0.05))
	_sequence("HOSPITALIZED", tr("Medical bill: %s") % Game.money_str(fee), UiTheme.DANGER, "hospital", fee)


func _sequence(title: String, sub: String, col: Color, place: String, fee: int) -> void:
	var hud: Hud = Game.main.hud if Game.main else null
	Engine.time_scale = 0.45
	if hud:
		hud.big_message(title, "", col)
	await get_tree().create_timer(2.2, true, false, true).timeout
	if hud:
		hud.fade(1.0, 0.8)
	await get_tree().create_timer(0.9, true, false, true).timeout
	Engine.time_scale = 1.0
	_clear_all()
	clear_wanted(false)
	_charge(fee)
	var pl := Game.player as Player
	var spot := _respawn_spot(place, pl.global_position)
	var p: Vector3 = spot[0]
	var yaw: float = spot[1]
	pl.respawn_at(p + Vector3(0, 0.6, 0), yaw, true)
	if Game.wenv:
		var h: float = float(Game.wenv.hours) + (6.0 if place == "police" else 8.0)
		if h >= 24.0:
			Game.day += 1
		Game.wenv.set_time(fmod(h, 24.0))
	# wait for the streets around the station / hospital to stream in, then land on them
	var waited := 0.0
	while waited < 12.0:
		Game.streamer.focus = p
		if Game.streamer.preload_progress(p) >= 1.0 and Game.streamer.physics_ready_at(p) and waited > 0.5:
			break
		await get_tree().process_frame
		waited += get_process_delta_time()
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 8, 0), p - Vector3(0, 8, 0), L_WORLD)
	var hit := space.intersect_ray(q)
	if hit:
		p = hit["position"] + Vector3(0, 0.05, 0)
	pl.respawn_at(p, yaw, false)
	if hud:
		hud.big_message("", "", col)
		hud.fade(0.0, 1.0)
	await get_tree().create_timer(0.6, false).timeout
	Game.notify.emit(sub, "info")
	busy = false
	seen = false
	unseen_t = 0.0


func _charge(fee: int) -> void:
	var from_cash := mini(Game.cash, fee)
	Game.cash -= from_cash
	Game.bank = maxi(0, Game.bank - (fee - from_cash))
	Game.stats["spent"] = int(Game.stats.get("spent", 0)) + fee
	Game.money_changed.emit(Game.cash, Game.bank)


## Outside the door of the nearest police station / hospital: [position, yaw facing away].
func _respawn_spot(kind: String, near: Vector3) -> Array:
	var best: Dictionary = {}
	var bd := 1e18
	for poi in city.pois:
		if String(poi.get("type", "")) != kind:
			continue
		var d := (poi["pos"] as Vector3).distance_to(near)
		if d < bd:
			bd = d
			best = poi
	if best.is_empty():
		return [near, 0.0]
	var b: CityData.Building = city.buildings[int(best["building"])]
	var dd := b.door_dir
	dd.y = 0.0
	dd = dd.normalized()
	return [b.door + dd * 3.0, atan2(-dd.x, -dd.z)]


## Everything police off the map at once (behind a black screen).
func _clear_all() -> void:
	for U in units:
		if not U.dead:
			U.dead = true
			if is_instance_valid(U.veh) and (U.veh.driver == self or U.veh.driver == null):
				U.veh.queue_free()
	units.clear()
	for c in cops:
		if is_instance_valid(c):
			c.queue_free()
	cops.clear()
	for rb: Dictionary in _rb:
		for v: Variant in rb["cars"]:
			if is_instance_valid(v):
				(v as Vehicle).queue_free()
	_rb.clear()
	if heli and is_instance_valid(heli):
		heli.queue_free()
	heli = null
	_reports.clear()


## Missions and tests: set a wanted level directly (the police know where the suspect is).
func debug_wanted(lvl: int) -> void:
	lvl = clampi(lvl, 0, 5)
	if lvl == 0:
		clear_wanted(false)
		return
	heat = maxf(heat, HEAT_LEVEL[lvl])
	if Game.wanted == 0:
		last_seen = (Game.player as Node3D).global_position
		unseen_t = 0.0
		_spawn_t = 1.0
	_set_level(maxi(lvl, Game.wanted))


## Debug / test summary.
func status() -> String:
	var parts := PackedStringArray()
	for U in units:
		if U.dead or not is_instance_valid(U.veh):
			continue
		parts.append("%s:%s %.0fm %.0fkm/h%s%s%s" % [U.vid.substr(7, 3) if U.vid.length() > 7 else "car", US.keys()[U.st], U.dist,
			U.veh.speed_kmh(), " D" if U.direct else "", " S" if U.sees else "", " out%d" % (U.crew.size() - U.inside()) if U.inside() < U.crew.size() else ""])
	var foot := 0
	for c in cops:
		if is_instance_valid(c):
			foot += 1
	return "wanted %d heat %.0f seen %s unseen %.1f units %d [%s] foot %d heli %s rb %d %.2f ms" % [Game.wanted, heat, seen, unseen_t,
		parts.size(), ", ".join(parts), foot, "yes" if heli != null else "no", _rb.size(), perf_ms]
