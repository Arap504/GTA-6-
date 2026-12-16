class_name Vehicle
extends RigidBody3D
## Drivable vehicle: cars, vans, buses, trucks, motorbikes and boats.
## Physics: one rigid body plus a raycast suspension per wheel (spring/damper sized from the axle
## load and a ride frequency), slip-angle tyre model with a friction circle, engine torque curve
## with a power cap, automatic gearbox with launch clutch, ABS-style brakes, handbrake, aero
## drag + downforce and anti-roll bars. Motorbikes hold the body upright with a roll controller
## and lean only the visuals; boats float on buoyancy points that follow the ocean wave function.
## Visual state (lights, indicators, siren, dents, burn) goes to the shader as instance uniforms,
## so all vehicles of one model share a single material.

signal destroyed(v: Vehicle)
signal crashed(v: Vehicle, dv: float)

const G := 9.81
const RHO := 1.225
const SEA := 0.0
const L_WORLD := 1
const L_VEH := 2
const L_PROP := 16
const RAY_MASK := 1
const BIKE := VehicleSpecs.Body.BIKE
const BOAT := VehicleSpecs.Body.BOAT
const HELI := VehicleSpecs.Body.HELI
const PLANE := VehicleSpecs.Body.PLANE
const FLIP := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))


class Wheel:
	extends RefCounted
	var pos := Vector3.ZERO      # rest centre, vehicle local
	var r := 0.33
	var steer := false
	var drive := false
	var side := 1
	var rear := false
	var k := 30000.0             # spring rate N/m
	var c := 2000.0              # damper N s/m
	var cm := 375.0              # sprung corner mass
	var travel := 0.2
	var mount_y := 0.5
	var comp := 0.0
	var grounded := false
	var contact := Vector3.ZERO
	var normal := Vector3.UP
	var fz := 0.0
	var spin := 0.0
	var spin_v := 0.0
	var slip := 0.0
	var share := 0.0
	var brake_share := 0.25
	var node: Node3D
	var mesh: MeshInstance3D


static var _shapes := {}
static var _phys_mat: PhysicsMaterial

var vid := "vantor"
var spec: Dictionary
var model: VehicleMesh.Model
var kind := 0
var paint := Color(0.6, 0.6, 0.62)
var paint2 := Color(0.92, 0.92, 0.93)
var persistent := false          # owned / mission vehicles are never recycled
var owned := false
var plate := ""                  # owned vehicles: links the node to its Game.owned_vehicles record
var armor_k := 1.0               # damage multiplier (body reinforcement upgrades lower it)
var dirt := 0.0

# driver inputs (player or AI)
var throttle := 0.0
var brake_in := 0.0
var steer_in := 0.0
var handbrake := false
var hold := false            # player's car held still (menus): brakes on, gearbox untouched
var driver: Node = null
var is_player := false
var ai_driven := false

# state
var engine_on := false
var rpm := 0.0
var gear := 1
var steer := 0.0
var steer_angle := 0.0
var fwd_speed := 0.0
var health := 1000.0
var burn_t := -1.0
var wrecked := false
var lights_on := false
var high_beam := false
var siren_on := false
var horn_on := false
var indicator := 0               # bit 1 left, bit 2 right
var hazard := false
var submerged := 0.0
var airborne := false
var cockpit_eye := Vector3(-0.37, 1.2, 0.0)
var drive_force := 0.0
var brake_force := 0.0
var load_k := 0.0
var wheelspin := 0.0
var skid := 0.0
var last_hit_by: Node = null
var tcs := true

var wheels: Array[Wheel] = []
var visual: Node3D
var body_mi: MeshInstance3D
var door_mi: Array[MeshInstance3D] = []
var door_t := PackedFloat32Array()
var door_goal := PackedFloat32Array()
var steer_mi: MeshInstance3D
var parts: Array[GeometryInstance3D] = []
var dent_parts: Array[GeometryInstance3D] = []
var dents: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]

var _gears := PackedFloat32Array()
var _final := 3.6
var _power := 140000.0
var _torque := 250.0
var _idle := 850.0
var _redline := 6500.0
var _grip := 1.0
var _cda := 0.66
var _downforce := 0.0
var _brake_max := 15000.0
var _hb_force := 6000.0
var _max_steer := 0.6
var _com_h := 0.55
var _roll_k := 0.5
var _r_drive := 0.33
var _shift_t := 0.0
var _rev_t := 0.0
var revving := false        # brake and throttle held at a standstill: the engine revs against the brakes
var _limit_t := 0.0
var _launch_t := 0.0        # just let go of the brake after revving: the revs hold while the clutch bites
var _launch_rpm := 0.0
var _engine_audio: EngineAudio
var _exhaust: Array[GPUParticles3D] = []
var _rest_t := 0.0
var _prev_v := Vector3.ZERO
var _impacts: Array = []
var _ray: PhysicsRayQueryParameters3D
var _axles: Array = []
var _buoy := PackedVector3Array()
var _prop := Vector3.ZERO
var _jet := false            # jet ski: hops on the handbrake button, flies off wave crests
var _hop_prev := false
var _hop_cd := 0.0
var air_t := 0.0
var _buoy_d := 0.3           # boats: buoy depth at rest (softer, deeper-riding hulls for bigger boats)
var _yaw_damp := 3.0
var _turn := 1.0
var moored := false           # boats: held at a berth by its lines (kinematic, rides the swell)
var berth := Transform3D()    # moored: heading and spot on the water (origin at sea level)
var _rest := Vector2.ZERO     # boats: hydrostatic rest pose (origin height above the water, trim)
var _bob := Vector3.ZERO      # moored: filtered heave, pitch, roll
var _moor_ph := 0.0
var _idle_t := 0.0
var _lights_v := Vector4(-1, -1, -1, -1)
var _misc_v := Vector4(-1, -1, -1, -1)
# wipers (vehicle_dent.gdshaderinc `wiper`): run age, period, sweep share, unwiped time before the run;
# period 0 = parked with x = seconds since parking
var _wipe := Vector4(1000.0, 0.0, 1.0, 0.0)
var _smoke: GPUParticles3D
var _fire: GPUParticles3D
var _spray: GPUParticles3D
var _wake: BoatWake             # boats the player drives: foam trail on the water
var _bow_fx: Array[GPUParticles3D] = []
var _slam := 0.0                # boats: bow slamming into a wave (spray burst), decays
var _head: SpotLight3D
# --- aircraft
var air := false                 # helicopter or plane
var air_stick := Vector2.ZERO    # x roll right, y pushed forward (nose down)
var air_up := 0.0                # collective up / throttle up
var air_down := 0.0              # collective down / throttle down (and wheel brakes when idle)
var air_yaw := 0.0               # tail rotor / rudder: -1 left .. 1 right
var lever := 0.0                 # planes: throttle lever 0..1
var spool := 0.0                 # rotor / propeller / turbine speed 0..1
var agl := 0.0                   # height above the ground below
var stalling := false
var gear_t := 1.0                # retracting gear: 1 down .. 0 up
var _flying := false             # planes: left the ground (flight control laws)
var _gnd_t := 0.0
var _vs_cmd := 0.0
var _prev_vdir := Vector3.ZERO
var _wing_s := 16.0
var _cl0 := 0.3
var _cla := 5.0
var _stall := 0.26
var _cd0 := 0.03
var _k_ind := 0.05
var _thrust := 3000.0
var _q_ref := 600.0
var _spin: Array = []            # [pivot, axis, speed, blades, blur, angle]
var _gear_mi: MeshInstance3D
var _air_audio: AircraftAudio
var _agl_t := 0.0
var _wet_mi: MeshInstance3D
var _flip_t := 0.0
var _lean := 0.0
var _ind_auto := 0
var _wreck_t := 0.0


static func create(p_id: String, p_paint := Color(-1, 0, 0), p_paint2 := Color(-1, 0, 0)) -> Vehicle:
	var v := Vehicle.new()
	v.setup(p_id, p_paint, p_paint2)
	return v


func setup(p_id: String, p_paint := Color(-1, 0, 0), p_paint2 := Color(-1, 0, 0)) -> void:
	vid = p_id
	spec = VehicleSpecs.get_spec(p_id)
	model = VehicleMesh.get_model(p_id)
	kind = spec["body"]
	name = "Veh_" + p_id
	if p_paint.r >= 0.0:
		paint = p_paint
	elif spec.has("paint"):
		paint = spec["paint"]
	elif spec.has("paints"):
		paint = (spec["paints"] as Array).pick_random()
	else:
		paint = VehicleSpecs.COLORS[randi() % VehicleSpecs.COLORS.size()]
	paint2 = p_paint2 if p_paint2.r >= 0.0 else spec.get("paint2", Color(0.92, 0.92, 0.93))
	_physics_setup()
	_visual_setup()


# ================================================================== setup
func _physics_setup() -> void:
	mass = spec["mass"]
	collision_layer = L_VEH
	collision_mask = L_WORLD | L_VEH | L_PROP
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = model.com
	_com_h = model.com.y
	contact_monitor = true
	max_contacts_reported = 4
	can_sleep = true
	if _phys_mat == null:
		_phys_mat = PhysicsMaterial.new()
		_phys_mat.friction = 0.45
		_phys_mat.bounce = 0.05
	physics_material_override = _phys_mat
	var shapes: Array = _shapes.get(vid, [])
	if shapes.is_empty():
		for h in model.hulls:
			var cs := ConvexPolygonShape3D.new()
			cs.points = h
			shapes.append(cs)
		_shapes[vid] = shapes
	for s: Shape3D in shapes:
		var c := CollisionShape3D.new()
		c.shape = s
		add_child(c)
	_ray = PhysicsRayQueryParameters3D.new()
	_ray.collision_mask = RAY_MASK
	_ray.exclude = [get_rid()]
	_gears = PackedFloat32Array(spec["gears"])
	_final = spec["final"]
	_power = float(spec["power"]) * 1000.0
	_torque = spec["torque"]
	_idle = spec["idle"]
	_redline = spec["redline"]
	_grip = spec["grip"]
	_cda = spec["cda"]
	_downforce = spec["downforce"]
	_max_steer = deg_to_rad(float(spec["steer"]))
	_brake_max = mass * G * 1.05 * float(spec["brake"])
	_hb_force = mass * G * 0.5
	_roll_k = 0.5
	if kind == VehicleSpecs.Body.BUS or kind == VehicleSpecs.Body.TRUCK:
		_roll_k = 0.72
	elif kind == BIKE:
		_roll_k = 1.0
	if kind == BOAT:
		_buoy = model.extra.get("buoy", PackedVector3Array())
		_prop = model.extra.get("prop", Vector3(0, 0.25, 3.6))
		_power = float(spec["power"]) * 1000.0
		_buoy_d = float(model.extra.get("buoy_d", 0.3))
		_yaw_damp = float(spec.get("yaw_damp", 3.0))
		_turn = float(spec.get("turn", 1.0))
		_jet = spec.has("jet")
		if not model.extra.has("rest"):
			model.extra["rest"] = _hydro_rest(_buoy, model.com, _buoy_d)
		_rest = model.extra["rest"]
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		return
	air = kind == HELI or kind == PLANE
	if air:
		_air_setup()
	var omega := TAU * float(spec["freq"])
	var zeta: float = spec["damp"]
	var zf_ax := 1e9
	var zr_ax := -1e9
	for wd: Dictionary in model.wheels:
		var w := Wheel.new()
		w.pos = wd["pos"]
		w.r = wd["r"]
		w.steer = wd["steer"]
		w.drive = wd["drive"]
		w.side = wd["side"]
		w.rear = wd["rear"]
		wheels.append(w)
		zf_ax = minf(zf_ax, w.pos.z)
		zr_ax = maxf(zr_ax, w.pos.z)
	var lf := clampf((zr_ax - model.com.z) / maxf(zr_ax - zf_ax, 0.5), 0.2, 0.8)
	var nf := 0
	var nr := 0
	var ndf := 0
	var ndr := 0
	for w in wheels:
		if w.rear:
			nr += 1
			if w.drive:
				ndr += 1
		else:
			nf += 1
			if w.drive:
				ndf += 1
	var comp_rest := G / (omega * omega)
	for w in wheels:
		var axle_m := mass * ((1.0 - lf) if w.rear else lf)
		w.cm = axle_m / float(nr if w.rear else nf)
		w.k = w.cm * omega * omega
		w.c = 2.0 * zeta * sqrt(w.k * w.cm)
		w.travel = maxf(float(spec["travel"]), comp_rest + 0.08)
		w.mount_y = w.pos.y + w.travel - comp_rest
		w.comp = comp_rest
		w.brake_share = (0.35 / nr) if w.rear else (0.65 / nf)
		if w.drive:
			if ndf > 0 and ndr > 0:
				w.share = (0.6 / ndr) if w.rear else (0.4 / ndf)
			else:
				w.share = 1.0 / float(ndf + ndr)
			_r_drive = w.r
	# anti-roll bar pairs [left, right, stiffness]
	for i in wheels.size():
		var a := wheels[i]
		if a.side >= 0:
			continue
		for j in wheels.size():
			var b := wheels[j]
			if b.side > 0 and b.rear == a.rear:
				_axles.append([i, j, float(spec["arb"]) * a.k])
				break


func _air_setup() -> void:
	# the engine's default damping would act as a huge drag at flying speeds: the flight model
	# does all of it
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.05
	_wing_s = float(spec.get("wing_s", 16.0))
	_cl0 = float(spec.get("cl0", 0.3))
	_cla = float(spec.get("cla", 5.0))
	_stall = deg_to_rad(float(spec.get("stall", 15.0)))
	_cd0 = float(spec.get("cd0", 0.03))
	_k_ind = float(spec.get("k", 0.05))
	_thrust = float(spec.get("thrust", 3000.0))
	# dynamic pressure at 1.3x the stall speed: the controls have full authority from there up
	var cl_max := _cl0 + _cla * _stall
	_q_ref = mass * G / (_wing_s * cl_max) * 1.69
	_brake_max = mass * G * 0.6 * float(spec["brake"])
	_hb_force = mass * G * 0.3


## Helicopter or plane (flight controls, "air" control context).
func is_aircraft() -> bool:
	return air


## The touch / key layout the driver of this vehicle uses.
func control_context() -> String:
	return "air" if air else "vehicle"


func _visual_setup() -> void:
	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)
	body_mi = MeshInstance3D.new()
	body_mi.mesh = model.body
	visual.add_child(body_mi)
	parts.append(body_mi)
	dent_parts.append(body_mi)
	for k in model.doors.size():
		var dd: Dictionary = model.doors[k]
		var mi := MeshInstance3D.new()
		mi.mesh = dd["mesh"]
		visual.add_child(mi)
		door_mi.append(mi)
		parts.append(mi)
		dent_parts.append(mi)
	door_t.resize(model.doors.size())
	door_goal.resize(model.doors.size())
	if model.steer_mesh:
		steer_mi = MeshInstance3D.new()
		steer_mi.mesh = model.steer_mesh
		steer_mi.transform = model.steer_xf
		steer_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		visual.add_child(steer_mi)
		parts.append(steer_mi)
	for w in wheels:
		w.node = Node3D.new()
		w.node.position = w.pos
		visual.add_child(w.node)
		w.mesh = MeshInstance3D.new()
		w.mesh.mesh = model.wheel_mesh_rear if w.rear else model.wheel_mesh
		w.mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if w.side < 0:
			w.mesh.basis = FLIP
		w.node.add_child(w.mesh)
		parts.append(w.mesh)
	for sp: Dictionary in model.extra.get("spin", []):
		var piv := Node3D.new()
		piv.position = sp["pos"]
		visual.add_child(piv)
		var bl := MeshInstance3D.new()
		bl.mesh = sp["mesh"]
		piv.add_child(bl)
		parts.append(bl)
		var bz := MeshInstance3D.new()
		bz.mesh = sp["blur"]
		bz.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bz.visibility_range_end = 260.0
		bz.visible = false
		piv.add_child(bz)
		_spin.append([piv, sp["axis"], float(sp["speed"]), bl, bz, randf() * TAU])
	if model.extra.has("gear_mesh"):
		_gear_mi = MeshInstance3D.new()
		_gear_mi.mesh = model.extra["gear_mesh"]
		_gear_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_gear_mi.visibility_range_end = 220.0
		visual.add_child(_gear_mi)
		parts.append(_gear_mi)
	_wet_mi = _make_wet_reflections()
	cockpit_eye = model.eye
	body_mi.visibility_range_end = 340.0
	for mi in door_mi:
		mi.visibility_range_end = 220.0
	for w in wheels:
		w.mesh.visibility_range_end = 160.0
	if steer_mi:
		steer_mi.visibility_range_end = 40.0
	for p in parts:
		p.set_instance_shader_parameter("paint_col", paint)
		p.set_instance_shader_parameter("paint2_col", paint2)
	_push_state(true)


## Reflections of the head and tail lights on wet roads (wet_reflection.gdshader).
func _make_wet_reflections() -> MeshInstance3D:
	if kind == BOAT or air or wheels.is_empty() or (model.head_pos.is_empty() and model.tail_pos.is_empty()):
		return null
	var gy: float = wheels[0].pos.y - wheels[0].r + 0.03
	var mb := MeshBuilder.new()
	for hp in model.head_pos:
		mb.cur_col = Color(1.0, 0.9, 0.75, 1.0)
		PropGen.wet_quad(mb, Vector3(hp.x, gy, hp.z - 0.3), maxf(hp.y - gy, 0.3), 0.75, Vector3.FORWARD)
	for tp in model.tail_pos:
		mb.cur_col = Color(1.0, 0.08, 0.04, 0.0)
		PropGen.wet_quad(mb, Vector3(tp.x, gy, tp.z + 0.3), maxf(tp.y - gy, 0.3), 0.6, Vector3.BACK)
	var mesh := ArrayMesh.new()
	mb.commit(mesh, Mats.wetrefl_vehicle)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 14.0
	mi.visibility_range_end = 110.0
	mi.visible = false
	visual.add_child(mi)
	return mi


func set_paint(c: Color, c2 := Color(-1, 0, 0)) -> void:
	paint = c
	if c2.r >= 0.0:
		paint2 = c2
	for p in parts:
		p.set_instance_shader_parameter("paint_col", paint)
		p.set_instance_shader_parameter("paint2_col", paint2)


# ================================================================== seats & doors
func seat_count() -> int:
	return model.seats.size()


## Where a character's root (feet origin) goes for seat `i`, vehicle local. `hs` = model scale.
func seat_root(i: int, hs := 1.0) -> Transform3D:
	var s: Dictionary = model.seats[clampi(i, 0, model.seats.size() - 1)]
	var hip: Vector3 = s["hip"]
	var off := Vector3(0, 0.51, 0.05)
	match String(s["anim"]):
		"drive":
			off = Vector3(0, 0.48, 0.06)
		"ride":
			off = Vector3(0, 0.70, 0.0)
	return Transform3D(Basis(), hip - off * hs)


func seat_anim(i: int) -> String:
	return String((model.seats[clampi(i, 0, model.seats.size() - 1)] as Dictionary)["anim"])


func seat_door(i: int) -> int:
	return int((model.seats[clampi(i, 0, model.seats.size() - 1)] as Dictionary)["door"])


## Waypoints (vehicle local) walked from the door to seat `i` (a jet's airstair and aisle).
func seat_via(i: int) -> Array:
	return (model.seats[clampi(i, 0, model.seats.size() - 1)] as Dictionary).get("via", [])


func seat_exit(i: int) -> Vector3:
	return (model.seats[clampi(i, 0, model.seats.size() - 1)] as Dictionary)["exit"]


## Boats: the walk on board from where a character lands (the boarding point nearest `lp`, boat
## local) to seat `p_seat`: landing point, its waypoints, then the shared route up to the helm
## (seats 0 and 1). The seat itself is not included.
func board_path(lp: Vector3, p_seat: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var best: Array = []
	var bd := INF
	for b: Array in model.extra.get("board", []):
		var d := (b[0] as Vector3).distance_to(lp)
		if d < bd:
			bd = d
			best = b
	for p: Vector3 in best:
		out.append(p)
	if p_seat <= 1:
		for p: Vector3 in model.extra.get("route", []):
			out.append(p)
	return out


## Boats: a pier, jetty or beach right next to the hull to step off onto (world position), or
## Vector3.INF when there is only water around.
func shore_step() -> Vector3:
	var he := model.half_ext
	var cands: Array[Vector3] = []
	for zz: float in [-0.3, -0.1, 0.1, 0.3, 0.45]:
		for sd: float in [-1.0, 1.0]:
			cands.append(Vector3(sd * (he.x + 0.8), 0.0, zz * he.z * 2.0))
	cands.append(Vector3(0, 0.0, he.z + 0.8))
	cands.append(Vector3(-1.2, 0.0, he.z + 0.8))
	cands.append(Vector3(1.2, 0.0, he.z + 0.8))
	cands.append(Vector3(0, 0.0, -he.z - 0.6))
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = L_WORLD
	var best := Vector3.INF
	var bd := INF
	var xf := global_transform
	var flat := Transform3D(Basis(Vector3.UP, global_rotation.y), xf.origin)
	for c in cands:
		var w := flat * c
		w.y = SEA
		q.from = w + Vector3(0, 3.5, 0)
		q.to = w - Vector3(0, 0.8, 0)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var hp: Vector3 = hit["position"]
		if hp.y < SEA + 0.25 or (hit["normal"] as Vector3).y < 0.7:
			continue
		var d := c.length()
		if d < bd:
			bd = d
			best = hp
	return best


func set_door(k: int, open: bool) -> void:
	if k >= 0 and k < door_goal.size():
		door_goal[k] = 1.0 if open else 0.0


func door_amount(k: int) -> float:
	return door_t[k] if k >= 0 and k < door_t.size() else 1.0


func start_engine() -> void:
	if wrecked or (submerged > 0.6 and kind != BOAT):
		return
	if not engine_on:
		engine_on = true
		rpm = _idle * 1.4
		if not air:
			Audio.play_at("engine_start", global_position, 0.7)


func stop_engine() -> void:
	engine_on = false


## A gear change is under way (the engine's pull is cut).
func shifting() -> bool:
	return _shift_t > 0.0


## Engine sound: the player's own vehicle, and the few nearest running vehicles with a driver.
func _update_engine_audio(dt: float) -> void:
	var mode := 0          # 0 none, 1 positional, 2 the player's
	if driver != null and engine_on and not wrecked:
		if is_player:
			mode = 2
		else:
			var cam := get_viewport().get_camera_3d()
			if cam:
				var have := _engine_audio != null and _engine_audio.positional
				var r := 85.0 if have else 60.0
				if cam.global_position.distance_squared_to(global_position) < r * r and (have or EngineAudio.others < EngineAudio.MAX_OTHERS):
					mode = 1
	if air:
		_update_air_audio(dt, mode)
		return
	if _engine_audio:
		var cur := 1 if _engine_audio.positional else 2
		if (mode != 0 and mode != cur) or (mode == 0 and _engine_audio.silent()):
			_engine_audio.queue_free()
			_engine_audio = null
	if _engine_audio == null:
		if mode == 0:
			return
		_engine_audio = EngineAudio.new(self, mode == 1)
		_engine_audio.position = _engine_pos()
		add_child(_engine_audio)
	_engine_audio.update(dt, mode != 0)


func _update_air_audio(dt: float, mode: int) -> void:
	if mode == 0 and spool > 0.02 and not wrecked:
		mode = 1 if not is_player else 2
		var cam := get_viewport().get_camera_3d()
		if cam and cam.global_position.distance_squared_to(global_position) > 250.0 * 250.0:
			mode = 0
	if _air_audio:
		var cur := 1 if _air_audio.positional else 2
		if (mode != 0 and mode != cur) or (mode == 0 and _air_audio.silent()):
			_air_audio.queue_free()
			_air_audio = null
	if _air_audio == null:
		if mode == 0:
			return
		_air_audio = AircraftAudio.new(self, mode == 1)
		add_child(_air_audio)
	_air_audio.update(dt, mode != 0)


## Smoke from the exhaust while the engine revs against the brakes.
func _update_exhaust() -> void:
	var want := 0.0
	if revving and not wrecked:
		want = 0.3 + 0.7 * clampf((rpm - _idle) / maxf(_redline - _idle, 1.0), 0.0, 1.0)
	if want <= 0.0 and _exhaust.is_empty():
		return
	if _exhaust.is_empty():
		var pts := model.exhaust_pos
		if pts.is_empty():
			pts = [Vector3(0.35, 0.3, model.half_ext.z)]
		for p in pts:
			var e := Fx.exhaust(30 if pts.size() == 1 else 22)
			e.position = p
			visual.add_child(e)
			_exhaust.append(e)
	for e in _exhaust:
		e.emitting = want > 0.0
		if want > 0.0:
			e.amount_ratio = want


func speed_kmh() -> float:
	if air:
		return linear_velocity.length() * 3.6
	return absf(fwd_speed) * 3.6


func top_speed() -> float:
	return VehicleSpecs.top_speed_kmh(vid) / 3.6


func length() -> float:
	return model.length


# ================================================================== physics
func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	if moored:
		return
	var dt := st.step
	var xf := st.transform
	var lv := st.linear_velocity
	var av := st.angular_velocity
	_detect_impact(st, xf, lv)
	_prev_v = lv
	var b := xf.basis
	var up := b.y
	var fwd := -b.z
	var origin := xf.origin
	var com_g := xf * center_of_mass
	fwd_speed = lv.dot(fwd)
	if kind == BOAT:
		_boat_forces(st, dt, xf, lv, av, com_g)
		return
	if air:
		_air_controls(dt)
	else:
		_drivetrain(dt)
	_steering(dt, lv, b)
	var space := st.get_space_state()
	var grounded := 0
	for w in wheels:
		if gear_t < 0.6:
			w.grounded = false
			w.comp = 0.0
			w.fz = 0.0
			continue
		var mount := xf * Vector3(w.pos.x, w.mount_y, w.pos.z)
		_ray.from = mount
		_ray.to = mount - up * (w.travel + w.r)
		var hit := space.intersect_ray(_ray)
		if hit.is_empty():
			w.grounded = false
			w.comp = 0.0
			w.fz = 0.0
			continue
		grounded += 1
		w.grounded = true
		var hp: Vector3 = hit["position"]
		var comp := w.travel + w.r - mount.distance_to(hp)
		var cv := (comp - w.comp) / dt
		w.comp = comp
		var fs := w.k * minf(comp, w.travel) + w.c * cv
		if comp > w.travel:
			fs += (comp - w.travel) * w.k * 10.0
		fs = clampf(fs, 0.0, w.cm * G * 9.0)
		w.fz = fs
		w.contact = hp
		w.normal = hit["normal"]
		st.apply_force(up * fs, mount - origin)
	for ax: Array in _axles:
		var wl: Wheel = wheels[int(ax[0])]
		var wr: Wheel = wheels[int(ax[1])]
		var f := (wl.comp - wr.comp) * float(ax[2])
		if wl.grounded:
			st.apply_force(up * f, xf * Vector3(wl.pos.x, wl.mount_y, wl.pos.z) - origin)
			wl.fz = maxf(0.0, wl.fz + f)
		if wr.grounded:
			st.apply_force(-up * f, xf * Vector3(wr.pos.x, wr.mount_y, wr.pos.z) - origin)
			wr.fz = maxf(0.0, wr.fz - f)
	airborne = grounded == 0
	# --- tyres
	var mu_surf := 1.0
	if Game.wenv:
		mu_surf -= 0.16 * float(Game.wenv.wet)
	wheelspin = 0.0
	skid = 0.0
	# traction control: cap the drive force near what the driven tyres can transmit
	var df := drive_force
	if tcs and df != 0.0:
		var lim := INF
		for w in wheels:
			if w.drive and w.grounded and w.share > 0.0:
				lim = minf(lim, _grip * mu_surf * w.fz / w.share)
		if lim < INF and absf(df) > lim * 1.2:
			df = signf(df) * lim * 1.2
	for w in wheels:
		if not w.grounded:
			if w.drive and drive_force != 0.0:
				w.spin_v = lerpf(w.spin_v, signf(drive_force) * 60.0 * load_k, dt * 2.0)
			else:
				w.spin_v *= 0.99
			continue
		var n := w.normal
		var wf := fwd
		if w.steer:
			wf = wf.rotated(up, -steer_angle)
		wf = (wf - n * wf.dot(n)).normalized()
		var ws := wf.cross(n)
		var vp := lv + av.cross(w.contact - com_g)
		var vlong := vp.dot(wf)
		var vlat := vp.dot(ws)
		var fmax := _grip * mu_surf * w.fz
		var fx := df * w.share
		var bf := brake_force * w.brake_share
		if handbrake and w.rear:
			bf = maxf(bf, _hb_force * 0.5)
		if bf > 0.0:
			if absf(vlong) > 0.6:
				fx -= signf(vlong) * bf
			else:
				fx -= clampf(vlong * w.cm / dt * 0.5, -bf, bf)
		fx -= clampf(vlong * 3.0, -1.0, 1.0) * 0.013 * w.fz
		var alpha := atan2(vlat, maxf(absf(vlong), 1.5))
		var fy := -fmax * sin(1.5 * atan(8.0 * alpha))
		var fy_lo := clampf(-vlat * w.cm / dt * 0.45, -fmax, fmax)
		fy = lerpf(fy_lo, fy, clampf((absf(vlong) - 0.5) / 4.0, 0.0, 1.0))
		if handbrake and w.rear:
			fy *= 0.5
		# friction ellipse (tyres carry ~15% more longitudinally than laterally)
		var f2 := Vector2(fx / 1.15, fy)
		var fl := f2.length()
		w.slip = 0.0
		if fl > fmax and fl > 1.0:
			w.slip = clampf(fl / maxf(fmax, 1.0) - 1.0, 0.0, 1.0)
			f2 *= fmax / fl
		f2.x *= 1.15
		if absf(vlong) > 3.0:
			skid = maxf(skid, maxf(w.slip, clampf(absf(alpha) * 2.5 - 0.3, 0.0, 1.0)))
		var app := w.contact + up * (_com_h * _roll_k)
		st.apply_force(wf * f2.x + ws * f2.y, app - origin)
		var sv := vlong / w.r
		if w.drive and w.slip > 0.05 and absf(drive_force * w.share) > bf:
			sv += signf(drive_force) * w.slip * 30.0
			wheelspin = maxf(wheelspin, w.slip)
		elif bf > 0.0 and handbrake and w.rear:
			sv *= 0.2
		w.spin_v = sv
	if air:
		_flight(st, dt, xf, lv, av, grounded)
		_water_drag(st, xf, lv, av, com_g)
		return
	# --- aero
	var spd := lv.length()
	if spd > 0.5:
		st.apply_central_force(-lv * (spd * 0.5 * RHO * _cda))
	if _downforce > 0.0 and grounded > 0:
		st.apply_force(-up * (0.5 * RHO * _downforce * fwd_speed * fwd_speed), com_g - origin)
	if airborne and kind != BIKE:
		var lvl := up.cross(Vector3.UP)
		st.apply_torque((lvl * 1.2 - av * 0.25) * mass)
	if kind == BIKE:
		var roll_rate := av.dot(fwd)
		st.apply_torque(fwd * (b.x.y * mass * 40.0 - roll_rate * mass * 8.0))
		if grounded > 0:
			var yaw_err := av.dot(up)
			if absf(fwd_speed) < 1.0:
				st.apply_torque(-up * yaw_err * mass * 2.0)
	_water_drag(st, xf, lv, av, com_g)


func _drivetrain(dt: float) -> void:
	revving = false
	if driver == null or wrecked or hold:
		drive_force = 0.0
		var parked := absf(fwd_speed) < 2.5
		brake_force = _brake_max * (0.8 if hold else (0.6 if parked else 0.04))
		handbrake = parked
		load_k = 0.0
		rpm = move_toward(rpm, _idle if (engine_on and not wrecked) else 0.0, dt * 3000.0)
		return
	var thr := throttle
	var brk := brake_in
	# brake and throttle together at a standstill: the brakes hold the car while the engine
	# revs up to the limiter (smoke from the exhaust); let go of the brake to launch
	if engine_on and thr > 0.3 and brk > 0.3 and absf(fwd_speed) < 1.5:
		revving = true
		gear = 1
		_rev_t = 0.0
		var top := _idle + thr * (_redline * 0.97 - _idle)
		rpm = move_toward(rpm, top, dt * _redline * (1.3 if rpm < top else 0.8))
		if rpm > _redline * 0.95:
			_limit_t -= dt
			if _limit_t <= 0.0:
				rpm -= _redline * 0.06
				_limit_t = 0.08
		drive_force = 0.0
		brake_force = _brake_max
		load_k = thr
		_launch_t = 0.9
		_launch_rpm = rpm
		return
	if _launch_t > 0.0:
		_launch_t = _launch_t - dt if thr > 0.3 else 0.0
	if gear > 0:
		if brk > 0.2 and thr < 0.1 and fwd_speed < 0.7:
			_rev_t += dt
			if _rev_t > 0.25:
				gear = -1
				_rev_t = 0.0
		else:
			_rev_t = 0.0
	elif gear < 0:
		if thr > 0.2 and brk < 0.1 and fwd_speed > -0.7:
			gear = 1
	if gear == 0:
		gear = 1
	var eff_thr := thr if gear > 0 else brk
	var eff_brk := brk if gear > 0 else thr
	if not engine_on:
		eff_thr = 0.0
	var ratio := (_gears[gear - 1] if gear > 0 else 3.3) * _final
	var wheel_rpm := absf(fwd_speed) / _r_drive * ratio * 60.0 / TAU
	var launch := 0.0
	if gear == 1 or gear == -1:
		launch = lerpf(_idle * 1.2 + eff_thr * _redline * 0.36, 0.0, clampf(absf(fwd_speed) / 6.0, 0.0, 1.0))
	if _launch_t > 0.0 and gear == 1:
		launch = maxf(launch, _launch_rpm * (0.55 + 0.4 * _launch_t / 0.9))
	var target := maxf(maxf(wheel_rpm, launch), _idle) if engine_on else 0.0
	if engine_on and absf(fwd_speed) < 0.5 and eff_brk > 0.1 and gear > 0:
		target = _idle
	rpm = lerpf(rpm, target, minf(1.0, dt * 12.0))
	if _shift_t > 0.0:
		_shift_t -= dt
	elif gear > 0:
		var ng := _gears.size()
		if wheel_rpm > _redline * 0.93 and gear < ng and eff_thr > 0.05:
			gear += 1
			_shift_t = 0.24
		elif gear > 1:
			var lower := wheel_rpm * _gears[gear - 2] / _gears[gear - 1]
			var down_at := _redline * (0.55 if eff_thr > 0.75 else 0.33)
			if wheel_rpm < down_at and lower < _redline * 0.82:
				gear -= 1
				_shift_t = 0.16
	var x := rpm / _redline
	var shape := 0.0
	if x < 0.55:
		shape = 0.62 + 0.38 * sin(clampf(x / 0.55, 0.0, 1.0) * PI * 0.5)
	else:
		shape = 1.0 - 0.3 * pow((x - 0.55) / 0.45, 2.0)
	var tq := _torque * shape
	tq = minf(tq, _power / (maxf(rpm, _idle) * TAU / 60.0))
	if rpm > _redline * 0.995:
		tq *= 0.1
	if _shift_t > 0.0:
		tq *= 0.2
	if health < 200.0:
		tq *= 0.55
	var f := eff_thr * tq * ratio * 0.88 / _r_drive
	if gear < 0:
		f = -f
		if fwd_speed < -9.0:
			f = 0.0
	if eff_thr < 0.05 and absf(fwd_speed) > 1.0 and engine_on:
		f -= signf(fwd_speed) * _torque * 0.16 * ratio / _r_drive * clampf(x * 1.6, 0.0, 1.0)
	drive_force = f
	brake_force = eff_brk * _brake_max
	load_k = eff_thr


# ================================================================== flight
## Aircraft: throttle lever / rotor speed, wheel brakes, nose-wheel steering from the inputs.
func _air_controls(dt: float) -> void:
	revving = false
	drive_force = 0.0
	load_k = 0.0
	var live := driver != null and not wrecked and not hold
	var run := engine_on and not wrecked
	if kind == HELI:
		# the rotor winds up slowly after the start and runs down when the engine stops
		spool = move_toward(spool, 1.0 if run else 0.0, dt * (0.2 if run else 0.09))
		brake_force = _brake_max     # skids
		handbrake = false
		load_k = clampf(0.35 + air_up * 0.65 - air_down * 0.25, 0.0, 1.0) if live else 0.0
		rpm = spool
		steer_in = 0.0
		return
	if live:
		lever = clampf(lever + (air_up - air_down) * dt * 0.55, 0.0, 1.0)
	elif driver == null:
		lever = 0.0
	var jet := bool(spec.get("jet", false))
	var want := ((0.06 if jet else 0.12) + (0.94 if jet else 0.88) * lever) if run else 0.0
	spool = move_toward(spool, want, dt * ((0.28 if jet else 0.9) if want > spool else (0.35 if jet else 1.2)))
	rpm = spool
	load_k = lever if run else 0.0
	var on_ground := false
	for w in wheels:
		if w.grounded:
			on_ground = true
	if live:
		steer_in = clampf((air_stick.x if on_ground else 0.0) + air_yaw, -1.0, 1.0)
		var brk := air_down if lever <= 0.001 else 0.0
		brake_force = brk * _brake_max
		handbrake = false
		if absf(fwd_speed) < 0.6 and lever <= 0.001 and air_up < 0.05:
			brake_force = _brake_max * 0.6   # parking brake while idling
	else:
		steer_in = 0.0
		brake_force = _brake_max * (0.8 if driver == null or hold else 0.0)
		handbrake = absf(fwd_speed) < 2.0


## Lift, drag, thrust and the stability / control laws of a helicopter or plane.
func _flight(st: PhysicsDirectBodyState3D, dt: float, xf: Transform3D, lv: Vector3, av: Vector3, grounded: int) -> void:
	var b := xf.basis
	var inertia := st.inverse_inertia_tensor.inverse()
	if grounded > 0:
		_gnd_t = 0.0
	else:
		_gnd_t += dt
	if kind == HELI:
		_heli_flight(st, dt, b, lv, av, grounded, inertia)
	else:
		_plane_flight(st, dt, b, lv, av, grounded, inertia)
	airborne = grounded == 0


func _heli_flight(st: PhysicsDirectBodyState3D, dt: float, b: Basis, lv: Vector3, av: Vector3, grounded: int, inertia: Basis) -> void:
	var up := b.y
	var fwd := -b.z
	var live := driver != null and engine_on and not wrecked and not hold
	var lift_k := smoothstep(0.5, 0.95, spool)
	var on_ground := grounded >= 2
	# collective: climb / descend at a commanded rate, hover hands-off
	var vs_t := 0.0
	if live:
		vs_t = air_up * 7.5 - air_down * 6.0
		if agl < 10.0 and vs_t < 0.0:
			vs_t = maxf(vs_t, -1.2 - agl * 0.55)     # cushion the touchdown
	_vs_cmd = move_toward(_vs_cmd, vs_t, dt * 7.0)
	var thrust := 0.0
	if live:
		var tilt := maxf(up.y, 0.35)
		var need := mass * (G + clampf((_vs_cmd - lv.y) * 2.4, -G * 0.85, G * 1.3)) / tilt
		if on_ground and air_up < 0.05:
			need = minf(need, mass * G * 0.5)        # settled on the skids
		thrust = clampf(need, 0.0, mass * G * 2.2) * lift_k
	elif spool > 0.3 and not on_ground:
		thrust = mass * G * 0.55 * spool               # rotor still turning: a soft autorotation
	if thrust > 0.0:
		st.apply_central_force(up * thrust)
	# attitude: the stick tilts the rotor disc (pitch forward / back, roll); hands-off it levels
	var pitch_t := -air_stick.y * 0.42 if live else 0.0
	var roll_t := air_stick.x * 0.45 if live else 0.0
	var fh := Vector3(fwd.x, 0.0, fwd.z)
	if fh.length_squared() < 0.01:
		fh = Vector3(-b.y.x, 0.0, -b.y.z)
	var heading := atan2(-fh.x, -fh.z)
	var want := Basis(Vector3.UP, heading) * Basis(Vector3.RIGHT, pitch_t) * Basis(Vector3.BACK, -roll_t)
	var e := up.cross(want.y)
	var w_tilt := av - up * av.dot(up)
	var auth := lift_k * (clampf(thrust / (mass * G), 0.0, 1.0) if on_ground else 1.0)
	var acc := (e * 10.0 - w_tilt * 5.5) * auth
	# yaw: tail rotor rate command, the fin turns the nose into the airflow at speed
	var spd := lv.length()
	var side_v := lv.dot(b.x)
	var r_cmd := 0.0
	if live:
		r_cmd = -air_yaw * 1.3
	r_cmd -= clampf(side_v * 0.06, -1.0, 1.0) * clampf((spd - 4.0) / 14.0, 0.0, 1.0)
	acc += up * ((r_cmd - av.dot(up)) * 4.5 * maxf(lift_k, 0.15 if not on_ground else 0.0))
	st.apply_torque(inertia * acc)
	# body drag
	if spd > 0.3:
		st.apply_central_force(-lv * (spd * 0.5 * RHO * _cda))
	# gusts in a storm
	if Game.wenv and not on_ground:
		var wind: float = float(Game.wenv.wind_strength)
		if wind > 0.4:
			var tt := Time.get_ticks_msec() * 0.001
			st.apply_central_force(Vector3(sin(tt * 0.9), sin(tt * 1.7) * 0.4, cos(tt * 0.7)) * mass * (wind - 0.4) * 1.6)


func _plane_flight(st: PhysicsDirectBodyState3D, dt: float, b: Basis, lv: Vector3, av: Vector3, grounded: int, inertia: Basis) -> void:
	var right := b.x
	var up := b.y
	var fwd := -b.z
	var live := driver != null and not wrecked and not hold
	var jet := bool(spec.get("jet", false))
	var spd := lv.length()
	var u := lv.dot(fwd)
	var qd := 0.5 * RHO * spd * spd
	var alpha := atan2(-lv.dot(up), maxf(u, 0.5))
	var beta := atan2(lv.dot(right), maxf(absf(u), 2.0))
	# --- thrust
	var thr := 0.0
	if engine_on and not wrecked:
		if jet:
			thr = _thrust * spool * (1.0 - 0.3 * clampf(spd / 240.0, 0.0, 1.0))
		else:
			thr = minf(_thrust, float(spec["power"]) * 1000.0 * 0.8 / maxf(spd, 1.0)) * spool
	if thr > 0.0:
		st.apply_central_force(fwd * thr)
	# --- lift and drag
	var cl := 0.0
	var vdir := lv / spd if spd > 0.5 else fwd
	stalling = false
	if spd > 2.0 and u > 1.0:
		var cl_max := _cl0 + _cla * _stall
		var cl_min := _cl0 - _cla * _stall * 0.8
		cl = _cl0 + _cla * alpha
		if cl > cl_max:
			cl = lerpf(cl_max, 0.9 * sin(2.0 * alpha), clampf((alpha - _stall) / 0.14, 0.0, 1.0))
			stalling = _flying
		elif cl < cl_min:
			cl = lerpf(cl_min, 0.9 * sin(2.0 * alpha), clampf((-_stall * 0.8 - alpha) / 0.14, 0.0, 1.0))
		var ldir := right.cross(vdir).normalized()
		var cd := _cd0 + _k_ind * cl * cl + 1.1 * pow(sin(alpha), 2.0) + (0.012 if gear_t > 0.5 else 0.0)
		if spd > 200.0:
			cd += pow((spd - 200.0) / 60.0, 2.0) * 0.05      # compressibility: the drag rise
		st.apply_central_force(ldir * (qd * _wing_s * cl) - vdir * (qd * _wing_s * cd))
		# fuselage and fin side force against a sideslip
		st.apply_central_force(-right * (qd * _wing_s * 0.25 * sin(beta)))
	elif spd > 0.5:
		st.apply_central_force(-lv * (spd * 0.5 * RHO * _wing_s * 0.06))
	# --- control laws
	if grounded > 0:
		_flying = false
	elif _gnd_t > 0.35:
		_flying = true
	var auth := clampf(qd / _q_ref, 0.0, 1.2)
	var p := av.dot(fwd)      # roll rate (right wing down +)
	var q := av.dot(right)    # pitch rate (nose up +)
	var r := av.dot(up)       # yaw rate (nose left +)
	var stick := air_stick if live else Vector2.ZERO
	var yaw_in := air_yaw if live else 0.0
	var acc := Vector3.ZERO   # angular acceleration: x pitch, y yaw, z roll
	var p_max := 1.5 if jet else 2.2
	if _flying:
		# bank: roll rate from the stick, levels the wings when let go
		# bank: the stick sets the bank angle (up to 70 degrees), centred it levels the wings
		var bank := atan2(-right.y, up.y)
		var p_cmd := clampf((stick.x * 1.22 - bank) * 2.2, -p_max, p_max)
		# pitch: the stick asks for load factor; hands-off it holds the flight path
		var gamma := asin(clampf(vdir.y, -1.0, 1.0))
		var n_max := 3.0 if jet else 3.8
		var n_cmd := cos(gamma) / maxf(cos(bank), 0.35)
		n_cmd = minf(n_cmd, n_max)
		if stick.y < 0.0:
			n_cmd += -stick.y * (n_max - n_cmd)
		else:
			n_cmd -= stick.y * (n_cmd + 1.0)
		var a_cmd := (n_cmd * mass * G / maxf(qd * _wing_s, 1.0) - _cl0) / _cla
		stalling = stalling or (a_cmd > _stall * 0.97 and qd < _q_ref * 0.7)
		a_cmd = clampf(a_cmd, -_stall * 0.7, _stall * 0.97)
		# feed forward the turn rate of the flight path so the nose follows it
		var path_w := Vector3.ZERO
		if _prev_vdir != Vector3.ZERO and spd > 3.0:
			path_w = _prev_vdir.cross(vdir) / dt
		var q_cmd := path_w.dot(right) + (a_cmd - alpha) * 3.2
		# attitude limits: the nose never goes past 35 degrees up or 45 down
		var pitch := asin(clampf(fwd.y, -1.0, 1.0))
		q_cmd -= maxf(0.0, pitch - 0.6) * 4.0
		q_cmd += maxf(0.0, -pitch - 0.78) * 4.0
		var r_cmd := path_w.dot(up) - beta * 2.6 - yaw_in * 0.45
		var k := clampf(auth, 0.15, 1.0)
		acc = Vector3((q_cmd - q) * 5.0 * k, (r_cmd - r) * 3.0 * k, (p_cmd - p) * 5.0 * k)
	else:
		# on the runway: the elevator rotates the nose up once there is airflow enough
		var k2 := clampf(auth, 0.0, 1.0)
		var pitch_g := asin(clampf(fwd.y, -1.0, 1.0))
		var th_t := -stick.y * (0.2 if jet else 0.24)
		acc.x = ((th_t - pitch_g) * 5.0 - q * 2.5) * k2 if stick.y < -0.05 else -q * 2.0 * k2
		acc.z = (stick.x * p_max * 0.25 - p) * 2.0 * k2
		acc.y = (-yaw_in * 0.3 - r) * 1.0 * k2
	acc = acc.clamp(Vector3(-8, -4, -10), Vector3(8, 4, 10))
	st.apply_torque(inertia * (right * acc.x + up * acc.y + fwd * acc.z))
	_prev_vdir = vdir
	if Game.wenv and _flying:
		var wind: float = float(Game.wenv.wind_strength)
		if wind > 0.4:
			var tt := Time.get_ticks_msec() * 0.001 + float(get_instance_id() % 97)
			st.apply_central_force(Vector3(sin(tt * 0.8), sin(tt * 1.9) * 0.5, cos(tt * 0.6)) * mass * (wind - 0.4) * 1.2)


## Rotors and propellers turn, the jet's gear comes up and down, the height above the ground.
func _air_visuals(dt: float) -> void:
	for sp: Array in _spin:
		var piv: Node3D = sp[0]
		var spd: float = sp[2] * spool
		# what the eye sees: the blades slow to a readable turn and a blur disc takes over
		var seen := minf(spd, 10.0 if spd < 60.0 else 7.0)
		sp[5] = fmod(float(sp[5]) + seen * dt, TAU)
		piv.basis = Basis(sp[1], sp[5])
		(sp[4] as MeshInstance3D).visible = spool > 0.45
	_agl_t -= dt
	if _agl_t <= 0.0:
		_agl_t = 0.1 if is_player else 0.5
		var space := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.5, 0), global_position - Vector3(0, 400.0, 0), L_WORLD)
		var hit := space.intersect_ray(q)
		agl = maxf(0.0, global_position.y - maxf(SEA, (hit["position"] as Vector3).y)) if hit else global_position.y - SEA
	if _gear_mi:
		var want := 1.0
		if _flying and agl > 25.0 and not (agl < 70.0 and linear_velocity.y < -1.0 and lever < 0.45):
			want = 0.0
		if not _flying:
			want = 1.0
		gear_t = move_toward(gear_t, want, dt * 0.4)
		var k := smoothstep(0.0, 1.0, gear_t)
		var off := Vector3(0, (1.0 - k) * 0.75, 0)
		_gear_mi.position = off
		_gear_mi.visible = gear_t > 0.04
		for w in wheels:
			w.node.position += off
			w.node.visible = gear_t > 0.04
	if steer_mi:
		steer_mi.transform = model.steer_xf * Transform3D(Basis(model.steer_axis, -air_stick.x * 0.7), Vector3(0, 0, air_stick.y * 0.06))


func _steering(dt: float, lv: Vector3, b: Basis) -> void:
	var tgt := steer_in if driver != null else 0.0
	if air and _max_steer <= 0.0:
		steer_angle = 0.0
		return
	var rate := 2.4 if (absf(tgt) > absf(steer) and signf(tgt) == signf(steer)) else 4.5
	if kind == BIKE:
		rate *= 0.8
	steer = move_toward(steer, tgt, rate * dt)
	var spd := absf(fwd_speed)
	var lim := maxf(_max_steer / (1.0 + spd * spd / 420.0), _max_steer * 0.12)
	var a := steer * lim
	if fwd_speed > 4.0 and kind != BIKE and not handbrake:
		var beta := atan2(lv.dot(b.x), spd)
		a += clampf(beta * 0.55, -_max_steer * 0.45, _max_steer * 0.45)
	steer_angle = clampf(a, -_max_steer, _max_steer)


func _water_drag(st: PhysicsDirectBodyState3D, xf: Transform3D, lv: Vector3, av: Vector3, com_g: Vector3) -> void:
	if com_g.y > SEA + 1.5 or Game.city == null:
		if submerged > 0.0:
			submerged = 0.0
		return
	if Game.city.height_at(com_g.x, com_g.z) > SEA - 0.4:
		submerged = 0.0
		return
	var depth := SEA - (com_g.y - 0.4)
	submerged = clampf(depth / 1.3, 0.0, 1.0)
	if submerged <= 0.0:
		return
	st.apply_central_force(Vector3.UP * mass * G * 0.8 * submerged - lv * mass * 1.6 * submerged)
	st.apply_torque(-av * mass * 2.5 * submerged)
	if submerged > 0.55 and engine_on:
		engine_on = false


func _boat_forces(st: PhysicsDirectBodyState3D, dt: float, xf: Transform3D, lv: Vector3, av: Vector3, com_g: Vector3) -> void:
	var origin := xf.origin
	var b := xf.basis
	var up := b.y
	var fwd := -b.z
	var n := _buoy.size()
	var kb := mass * G / (maxf(1.0, n) * _buoy_d)
	var cb := mass / maxf(1.0, n) * 3.2
	var cap := _buoy_d * 3.0
	var dk := 1.0
	if Game.city:
		dk = Sea.depth_k(SEA - Game.city.height_at(origin.x, origin.z))
	var sub := 0
	for p in _buoy:
		var gp := xf * p
		var depth := SEA + Sea.wave(gp.x, gp.z) * dk - gp.y
		if depth <= 0.0:
			continue
		sub += 1
		var vp := lv + av.cross(gp - com_g)
		var f := kb * minf(depth, cap) - cb * vp.y
		st.apply_force(Vector3.UP * maxf(f, 0.0), gp - origin)
	var frac := float(sub) / maxf(1.0, n)
	submerged = frac
	# drivetrain: throttle forward, brake = reverse thrust
	var thr := 0.0
	if driver != null and engine_on and not wrecked:
		thr = throttle - brake_in * 0.5
	steer = move_toward(steer, steer_in if driver != null else 0.0, dt * 2.5)
	steer_angle = steer * _max_steer
	rpm = lerpf(rpm, (_idle + absf(thr) * (_redline - _idle)) if engine_on else 0.0, minf(1.0, dt * 4.0))
	load_k = absf(thr)
	gear = 1 if thr >= 0.0 else -1
	drive_force = thr * minf(_power * 0.62 / maxf(absf(fwd_speed), 3.0), mass * (5.0 if _jet else 3.2))
	if _jet:
		_jet_forces(st, dt, xf, lv, av, frac)
	if frac <= 0.0:
		return
	var vl := b.transposed() * lv
	var drag := Vector3(-vl.x * (absf(vl.x) * 250.0 + 600.0), 0.0, -vl.z * (absf(vl.z) * 8.0 + 50.0)) * (mass / 2300.0)
	st.apply_central_force(b * drag * frac)
	st.apply_torque(-av * mass * 3.0 * frac)
	if _yaw_damp > 3.0:
		st.apply_torque(-up * av.dot(up) * mass * (_yaw_damp - 3.0) * frac)
	var pg := xf * _prop
	if water_y(pg.x, pg.z) > pg.y - 0.2:
		st.apply_force(fwd * drive_force, pg - origin)
		var vz := -vl.z
		var yaw := -steer * (clampf(absf(vz), 0.0, 14.0) * 0.6 + absf(thr) * 3.0) * mass * 0.45 * _turn * (1.0 if vz > -0.5 else -1.0)
		st.apply_torque(up * yaw * frac)
		st.apply_torque(fwd * steer * minf(absf(vz), 20.0) * mass * 0.05 * frac)
		if vz > 6.0:
			st.apply_force(up * mass * 0.7 * minf((vz - 6.0) / 12.0, 1.0), xf * Vector3(0, 0, -model.length * 0.3) - origin)


## Jet ski extras: a hop on the handbrake button (higher the faster you go), extra lift when it
## leaves a wave crest at speed, and in the air it levels itself out so it lands flat; steering
## in the air spins it round.
func _jet_forces(st: PhysicsDirectBodyState3D, dt: float, xf: Transform3D, lv: Vector3, av: Vector3, frac: float) -> void:
	var b := xf.basis
	var fwd := -b.z
	var sp := maxf(0.0, lv.dot(fwd))
	var hop := handbrake and driver != null and not wrecked
	_hop_cd -= dt
	if hop and not _hop_prev and frac > 0.2 and _hop_cd <= 0.0:
		st.apply_central_impulse(Vector3.UP * mass * (4.6 + minf(sp, 30.0) * 0.14))
		st.apply_torque_impulse(b.x * mass * 0.25)
		_hop_cd = 0.7
		Audio.play_at("splash", xf.origin, 0.8)
	_hop_prev = hop
	if frac > 0.0 and frac < 0.5 and lv.y > 1.2 and sp > 10.0:
		# riding off a crest: carry on upwards
		st.apply_central_force(Vector3.UP * mass * G * 0.45)
	if frac <= 0.0:
		air_t += dt
		var lvl := b.y.cross(Vector3.UP)
		st.apply_torque(lvl * mass * 2.2 - av * mass * 0.35)
		if driver != null:
			st.apply_torque(Vector3.UP * steer_in * -mass * 1.6)
	else:
		if air_t > 0.35:
			# landing: a burst of spray and a thump
			Audio.play_at("splash", xf.origin, minf(1.0, 0.4 + air_t * 0.5))
			if is_player:
				Input.vibrate_handheld(int(clampf(air_t * 120.0, 40.0, 180.0)))
		air_t = 0.0


## Ocean surface height: the Sea swell, damped in shallow water (matches water.gdshader).
static func water_y(x: float, z: float) -> float:
	var k := 1.0
	if Game.city:
		k = Sea.depth_k(SEA - Game.city.height_at(x, z))
	return SEA + Sea.wave(x, z) * k


## Where a hull floats at rest on flat water with the buoyancy of _boat_forces: x = height of the
## origin above the water, y = trim (bow up). Solves the force and pitch-moment balance of the
## buoy springs (linear while every buoy is under water).
static func _hydro_rest(buoy: PackedVector3Array, com: Vector3, d0: float) -> Vector2:
	var n := float(buoy.size())
	if n < 2.0:
		return Vector2.ZERO
	var a := 0.0
	var s1 := 0.0
	var pp := 0.0
	var qq := 0.0
	var rr := 0.0
	for b in buoy:
		a -= b.y
		s1 += b.z
		pp += b.z - com.z
		qq += -b.y * (b.z - com.z)
		rr += b.z * (b.z - com.z)
	var det := -n * rr + s1 * pp
	if absf(det) < 1e-6:
		return Vector2.ZERO
	var c := n * d0 - a
	return Vector2((c * rr + s1 * qq) / det, (n * qq + pp * c) / det)


## Ties a boat up at `xf` (position on the water, heading): from now on it rides the swell
## kinematically there, costing almost nothing, until someone takes the helm (cast_off()).
func moor(xf: Transform3D) -> void:
	if kind != BOAT:
		return
	var f := -xf.basis.z
	var yaw := atan2(-f.x, -f.z)
	berth = Transform3D(Basis(Vector3.UP, yaw), Vector3(xf.origin.x, SEA, xf.origin.z))
	moored = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_moor_ph = randf() * TAU
	_bob = Vector3.ZERO
	_moor_tick(10.0)
	reset_physics_interpolation()


func cast_off() -> void:
	if not moored:
		return
	moored = false
	freeze = false
	sleeping = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_idle_t = 0.0


## Moored: heave, pitch and roll follow the water under the hull (averaged over its length and
## beam, and lagged like a heavy hull would), with a slow yaw on the lines.
func _moor_tick(dt: float) -> void:
	var o := berth.origin
	var f := -berth.basis.z
	var r := berth.basis.x
	var lz := model.length * 0.36
	var lx := model.half_ext.x * 0.75
	var k := 1.0
	if Game.city:
		k = Sea.depth_k(SEA - Game.city.height_at(o.x, o.z))
	var want := Vector3.ZERO
	if k > 0.0:
		var hb := Sea.wave(o.x + f.x * lz, o.z + f.z * lz) * k
		var hs := Sea.wave(o.x - f.x * lz, o.z - f.z * lz) * k
		var hp := Sea.wave(o.x - r.x * lx, o.z - r.z * lx) * k
		var hr := Sea.wave(o.x + r.x * lx, o.z + r.z * lx) * k
		want = Vector3((hb + hs + hp + hr) * 0.25, atan2(hb - hs, 2.0 * lz), atan2(hr - hp, 2.0 * lx))
	_bob = _bob.lerp(want, minf(1.0, dt * 2.5))
	var sway := sin(Sea.time * 0.31 + _moor_ph) * 0.012 * (0.3 + Sea.state)
	var bs := berth.basis * Basis(Vector3.UP, sway) * Basis(Vector3.RIGHT, _rest.y + _bob.y) * Basis(Vector3.BACK, _bob.z)
	global_transform = Transform3D(bs, o + Vector3(0, _rest.x + _bob.x, 0))


# ================================================================== damage
func _detect_impact(st: PhysicsDirectBodyState3D, xf: Transform3D, lv: Vector3) -> void:
	var dvv := lv - _prev_v
	var dv := dvv.length()
	if dv < 2.4 or st.get_contact_count() == 0:
		return
	var best := -1.0
	var bp := Vector3.ZERO
	var other: Object = null
	for i in st.get_contact_count():
		var imp := st.get_contact_impulse(i).length()
		if imp > best:
			best = imp
			bp = st.get_contact_local_position(i)
			other = st.get_contact_collider_object(i)
	var lp := xf.affine_inverse() * bp
	if best <= 0.0:
		var dir := xf.basis.transposed() * (-dvv.normalized())
		lp = center_of_mass + dir * model.half_ext
	_impacts.append([dv, lp, other, _prev_v])


func _apply_impact(dv: float, lp: Vector3, other: Object, pre_v := Vector3.ZERO) -> void:
	if other is Vehicle:
		last_hit_by = (other as Vehicle).driver
	crashed.emit(self, dv)
	var sev := dv - 2.5
	if sev <= 0.0:
		return
	var dmg := (sev * 14.0 + sev * sev * 2.2) * armor_k
	if kind == BIKE:
		dmg *= 0.6
	elif air:
		dmg *= 1.8
	health -= dmg
	_add_dent(lp, clampf(sev * 0.016, 0.015, 0.17))
	Audio.play_at("crash", global_position, clampf(sev / 12.0, 0.2, 1.0))
	if sev > 5.0 and Game.peds != null and kind != BOAT:
		Game.peds.gawk_later(global_position, 40.0, 1.5)
	if is_player:
		if other is Vehicle and dv > 6.0:
			# ramming someone (our fault: we drove into them) in front of the police;
			# police cars are judged by the police themselves
			var ov := other as Vehicle
			if not ov.wrecked and not ov.spec.get("siren", false):
				var dir := ov.global_position - global_position
				dir.y = 0.0
				dir = dir.normalized()
				if pre_v.dot(dir) > -ov._prev_v.dot(dir) + 2.0:
					Game.crime.emit("reckless", global_position, 1)
		if Game.main and Game.main.cam:
			Game.main.cam.shake = minf(1.0, sev * 0.09)
		if Settings.vibration:
			Input.vibrate_handheld(int(clampf(sev * 14.0, 25.0, 180.0)))
	if driver != null and dv > 14.0 and driver.has_method("damage"):
		driver.damage((dv - 14.0) * (6.0 if kind == BIKE else 3.0), "crash")
	if kind == BIKE and dv > 9.0 and driver != null and driver.has_method("eject_from_vehicle"):
		driver.eject_from_vehicle(linear_velocity)
	if air and dv > 17.0 and not wrecked:
		explode()      # flown into the ground or a building
		return
	if health <= 0.0 and burn_t < 0.0 and not wrecked:
		_start_fire()


## A bullet hit at world point p: body damage, a small dent, maybe a fire once it is shot up.
func bullet_hit(p: Vector3, amount: float) -> void:
	if wrecked:
		return
	health -= amount * armor_k
	var lp := global_transform.affine_inverse() * p
	if randf() < 0.35:
		_add_dent(lp, 0.02)
	Audio.play_at("bullet_metal", p, 0.6)
	if health <= 0.0 and burn_t < 0.0:
		_start_fire()


func _add_dent(lp: Vector3, s: float) -> void:
	var he := model.half_ext
	lp = Vector3(clampf(lp.x, -he.x, he.x), clampf(lp.y, 0.1, he.y * 2.0), clampf(lp.z, -he.z, he.z))
	var slot := -1
	for i in 4:
		var d := dents[i]
		if d.w > 0.0 and Vector3(d.x, d.y, d.z).distance_to(lp) < 0.55:
			slot = i
			var c := Vector3(d.x, d.y, d.z).lerp(lp, 0.3)
			dents[i] = Vector4(c.x, c.y, c.z, minf(0.2, d.w + s * 0.6))
			break
	if slot < 0:
		var low := 0
		for i in 4:
			if dents[i].w < dents[low].w:
				low = i
		slot = low
		dents[slot] = Vector4(lp.x, lp.y, lp.z, maxf(s, dents[slot].w * 0.5))
	for p in dent_parts:
		p.set_instance_shader_parameter("dent%d" % slot, dents[slot])


func repair() -> void:
	health = 1000.0
	burn_t = -1.0
	wrecked = false
	for i in 4:
		dents[i] = Vector4.ZERO
		for p in dent_parts:
			p.set_instance_shader_parameter("dent%d" % i, Vector4.ZERO)
	if _fire:
		_fire.queue_free()
		_fire = null
	if _smoke:
		_smoke.queue_free()
		_smoke = null
	dirt = 0.0
	_push_state(true)


func _engine_pos() -> Vector3:
	var hp := Vector3(0, 0.8, -model.length * 0.32)
	if not model.head_pos.is_empty():
		hp = model.head_pos[0]
		hp.x = 0.0
		hp.z += 0.55
		hp.y += 0.15
	if String(spec["class"]) == "Super":
		hp = Vector3(0, 0.75, model.length * 0.22)
	return hp


func _start_fire() -> void:
	burn_t = 0.0
	if Game.peds != null:
		Game.peds.gawk_later(global_position, 50.0, 2.0)
	engine_on = false
	_fire = Fx.fire(14, 0.9)
	_fire.position = _engine_pos()
	visual.add_child(_fire)
	_fire.emitting = true


func explode() -> void:
	if wrecked:
		return
	wrecked = true
	engine_on = false
	health = 0.0
	siren_on = false
	sleeping = false
	apply_central_impulse(Vector3.UP * mass * 5.0 + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * mass * 1.2)
	apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-0.5, 0.5), randf_range(-1, 1)) * mass * 1.4)
	Fx.explosion(get_parent(), global_position + Vector3(0, 0.8, 0), 1.0 if kind != BIKE else 0.6)
	Audio.play_at("explosion", global_position, 1.0)
	for i in 4:
		_add_dent(Vector3(randf_range(-0.6, 0.6), randf_range(0.6, 1.2), randf_range(-1.5, 1.5)), 0.12)
	if _fire == null:
		_start_fire()
	_fire.amount = 22
	if Game.main and Game.main.cam:
		var cd: float = Game.main.cam.camera.global_position.distance_to(global_position)
		Game.main.cam.shake = clampf(1.4 - cd / 40.0, 0.0, 1.0)
	var p: Node3D = Game.player
	if p and is_instance_valid(p) and p.has_method("damage"):
		if p.get("vehicle") == self:
			p.damage(500.0, "explosion")
		else:
			var d := p.global_position.distance_to(global_position)
			if d < 8.0:
				p.damage(120.0 * (1.0 - d / 8.0), "explosion")
	if Game.vehicles:
		for v: Vehicle in Game.vehicles.near(global_position, 7.0):
			if v != self and not v.wrecked:
				v.sleeping = false
				var dd := v.global_position - global_position
				v.apply_central_impulse((dd.normalized() + Vector3.UP * 0.6) * v.mass * 3.0 * (1.0 - dd.length() / 7.0))
				v.health -= 450.0 * (1.0 - dd.length() / 7.0)
				if v.health <= 0.0 and v.burn_t < 0.0:
					v._start_fire()
	_push_state(true)
	destroyed.emit(self)


# ================================================================== per-tick logic & visuals
func _physics_process(dt: float) -> void:
	if is_player and driver != null:
		hold = Controls.context == "menu"
		if hold:
			throttle = 0.0
			brake_in = 0.0
			steer_in = 0.0
		else:
			throttle = Controls.throttle
			brake_in = Controls.brake
			steer_in = Controls.steer
		if air:
			air_stick = Vector2.ZERO if hold else Controls.air_stick
			air_up = 0.0 if hold else Controls.air_up
			air_down = 0.0 if hold else Controls.air_down
			air_yaw = 0.0 if hold else Controls.yaw
		handbrake = Controls.held("handbrake") or Controls.held("jump")
		horn_on = Controls.held("horn")
	else:
		hold = false
	if not _impacts.is_empty():
		var q := _impacts.duplicate()
		_impacts.clear()
		for imp: Array in q:
			_apply_impact(imp[0], imp[1], imp[2], imp[3])
	if driver != null and sleeping:
		sleeping = false
	_update_doors(dt)   # also while parked and asleep, so a closing door never freezes half open
	_update_engine_audio(dt)
	if moored:
		if driver == null:
			# far from the player only every 8th tick: the swell is too small to see from there
			var near := true
			if Game.player:
				near = (Game.player as Node3D).global_position.distance_squared_to(berth.origin) < 48400.0
			if near or (Engine.get_physics_frames() + int(_moor_ph * 10.0)) % 8 == 0:
				_moor_tick(dt if near else dt * 8.0)
		return
	if sleeping or freeze:
		return
	_update_wheels(dt)
	if air:
		_air_visuals(dt)
	elif steer_mi:
		steer_mi.transform = model.steer_xf * Transform3D(Basis(model.steer_axis, -steer_angle * model.steer_ratio), Vector3.ZERO)
	if kind == BIKE:
		var lean := 0.0
		if not airborne:
			lean = atan(fwd_speed * angular_velocity.dot(global_basis.y) / G)
		lean = clampf(lean, -0.8, 0.8) * clampf(absf(fwd_speed) / 3.0, 0.0, 1.0)
		_lean = lerpf(_lean, lean, minf(1.0, dt * 6.0))
		visual.rotation.z = _lean
	_auto_indicators()
	_damage_fx(dt)
	_push_state(false)
	_update_wipers(dt)
	_update_spray()
	if kind == BOAT:
		_update_boat_fx(dt)
	_update_exhaust()
	_update_headlight()
	_rest_logic(dt)


func _update_wheels(dt: float) -> void:
	for w in wheels:
		var y := w.mount_y - (w.travel - clampf(w.comp, 0.0, w.travel))
		w.node.position = Vector3(w.pos.x, y, w.pos.z)
		w.node.basis = Basis(Vector3.UP, -steer_angle) if w.steer else Basis()
		w.spin = fposmod(w.spin - w.spin_v * dt, TAU)
		var sb := Basis(Vector3.RIGHT, w.spin)
		w.mesh.basis = sb * FLIP if w.side < 0 else sb


func _update_doors(dt: float) -> void:
	for k in door_mi.size():
		if door_t[k] == door_goal[k]:
			continue
		door_t[k] = move_toward(door_t[k], door_goal[k], dt * 3.4)
		var dd: Dictionary = model.doors[k]
		var hinge: Vector3 = dd["hinge"]
		var t := door_t[k]
		var a: float = float(dd["open"]) * (t * t * (3.0 - 2.0 * t))
		var rb := Basis(dd.get("axis", Vector3.UP), a)
		door_mi[k].transform = Transform3D(rb, hinge - rb * hinge)


func _auto_indicators() -> void:
	if driver == null or not engine_on or ai_driven:
		_ind_auto = 0
		indicator = 0 if not ai_driven else indicator
		return
	var spd := absf(fwd_speed)
	if spd < 9.0 and absf(steer) > 0.45:
		_ind_auto = 1 if steer < 0.0 else 2
	elif absf(steer) < 0.15 or spd > 14.0:
		_ind_auto = 0
	indicator = _ind_auto


func _damage_fx(dt: float) -> void:
	if burn_t >= 0.0:
		burn_t += dt
		if not wrecked and burn_t > 6.5:
			explode()
	if wrecked:
		_wreck_t += dt
		if _fire and _wreck_t > 30.0:
			_fire.emitting = false
	if health < 380.0 and _smoke == null and kind != BOAT:
		_smoke = Fx.smoke(10, 0.25 if health > 200.0 else 0.8, 0.8)
		_smoke.position = _engine_pos() + Vector3(0, 0.2, 0)
		visual.add_child(_smoke)
		_smoke.emitting = true
	elif _smoke and health < 200.0 and _smoke.amount < 14:
		_smoke.queue_free()
		_smoke = Fx.smoke(14, 0.8, 1.0)
		_smoke.position = _engine_pos() + Vector3(0, 0.2, 0)
		visual.add_child(_smoke)
		_smoke.emitting = true


func _push_state(force: bool) -> void:
	var night: float = Game.wenv.night if Game.wenv else 0.0
	var head := 0.0
	if engine_on and not wrecked and (lights_on or night > 0.35 or (Game.wenv and (float(Game.wenv.fog) > 0.5 or float(Game.wenv.rain) > 0.3))):
		head = 2.0 if high_beam else 1.0
	var brk := 0.0
	if engine_on and driver != null and (brake_force > 80.0 or (handbrake and absf(fwd_speed) > 0.5)):
		brk = 1.0
	var ind := float(indicator | (3 if hazard else 0))
	var rev := 1.0 if engine_on and driver != null and gear < 0 else 0.0
	var l := Vector4(head, brk, ind, rev)
	var m := Vector4(dirt, 1.0 if wrecked else 0.0, 1.0 if siren_on else 0.0, 1.0 if engine_on else 0.0)
	if force or l != _lights_v:
		_lights_v = l
		for p in parts:
			p.set_instance_shader_parameter("lights", l)
		if _wet_mi:
			_wet_mi.set_instance_shader_parameter("lights", Vector2(minf(head, 1.0), minf(head, 1.0) * 0.55 + brk * 0.7))
	if _wet_mi:
		var show := (head > 0.0 or brk > 0.0) and Game.wenv != null and float(Game.wenv.wet) > 0.15
		if show != _wet_mi.visible:
			_wet_mi.visible = show
	if force or m != _misc_v:
		_misc_v = m
		for p in parts:
			p.set_instance_shader_parameter("misc", m)


## Wiper speed follows the rain: intermittent in drizzle, normal, fast in a downpour. Speed changes
## and parking wait for the blades to come back to rest, so the motion never jumps.
func _update_wipers(dt: float) -> void:
	if model.wiper_geo.z <= 0.0 or body_mi == null:
		return
	var want := Vector2.ZERO
	var wenv := Game.wenv
	if driver != null and engine_on and not wrecked and wenv != null and not wenv.indoor:
		var r: float = wenv.rain
		if r > 0.75:
			want = Vector2(0.95, 1.0)
		elif r > 0.3:
			want = Vector2(1.35, 1.0)
		elif r > 0.06:
			want = Vector2(3.6, 0.34)
	if _wipe.y <= 0.0:
		if want.x > 0.0:
			_wipe = Vector4(0.0, want.x, want.y, _wipe.x + 0.5)
		elif _wipe.x < 120.0:
			_wipe.x += dt
		else:
			return
	else:
		var cyc := floorf(_wipe.x / _wipe.y)
		_wipe.x += dt
		if floorf(_wipe.x / _wipe.y) != cyc and Vector2(_wipe.y, _wipe.z) != want:
			# a cycle just ended with the blades at rest: change speed or park
			if want.x > 0.0:
				_wipe = Vector4(0.0, want.x, want.y, _wipe.y * 0.5)
			else:
				_wipe = Vector4(0.0, 0.0, 1.0, 0.0)
		elif _wipe.x > 600.0:
			_wipe.x = fmod(_wipe.x, _wipe.y) + _wipe.y * 20.0
	body_mi.set_instance_shader_parameter("wiper", _wipe)


## Mist thrown up by the rear tyres on a wet road (the player's vehicle only: it is the one the
## camera follows). More of it the faster and wetter.
func _update_spray() -> void:
	var want := 0.0
	var wenv := Game.wenv
	if is_player and kind != BOAT and not wrecked and fwd_speed > 5.0 and wenv != null and not wenv.indoor and not wenv.sheltered:
		var wet: float = wenv.wet
		if wet > 0.3:
			for w in wheels:
				if w.rear and w.grounded:
					want = clampf((fwd_speed - 5.0) / 15.0, 0.0, 1.0) * smoothstep(0.3, 0.8, wet)
					break
	if want < 0.02:
		if _spray != null and _spray.emitting:
			_spray.emitting = false
		return
	if _spray == null:
		var hw := 0.1
		var at := Vector3.ZERO
		var n := 0
		for w in wheels:
			if w.rear:
				hw = maxf(hw, absf(w.pos.x) + 0.1)
				at += Vector3(0.0, w.pos.y - w.r + 0.18, w.pos.z + w.r * 0.8)
				n += 1
		if n == 0:
			return
		_spray = Fx.spray(20 if Settings.preset == 0 else 32, hw)
		_spray.position = at / n
		visual.add_child(_spray)
	_spray.amount_ratio = want
	var lit: Color = wenv.rain_lit
	(_spray.process_material as ParticleProcessMaterial).color = Color(lit.r * 1.15, lit.g * 1.15, lit.b * 1.15)
	_spray.emitting = true


## Boats the player drives: a foam wake on the water and white water at the bow, thrown out in
## bursts when the bow slams into a wave.
func _update_boat_fx(dt: float) -> void:
	var live := is_player and driver != null and not wrecked
	if live and not is_instance_valid(_wake):
		_wake = BoatWake.new()
		_wake.setup(self)
		get_parent().add_child(_wake)
	var want := 0.0
	if live:
		var spd := fwd_speed
		var xf := global_transform
		var bow := xf * Vector3(0.0, -_rest.x - 0.25, -model.length * 0.4)
		var immersion := water_y(bow.x, bow.z) - bow.y
		var vy := (linear_velocity + angular_velocity.cross(bow - xf * model.com)).y
		if spd > 2.5 and immersion > 0.0 and vy < -1.2:
			_slam = maxf(_slam, clampf((-vy - 1.2) / 2.5, 0.35, 1.0) * clampf(spd / 8.0, 0.4, 1.0))
		if spd > 3.0 and immersion > 1.1:
			_slam = maxf(_slam, 0.6)
		want = clampf((spd - 3.0) / 8.0, 0.0, 1.0) * 0.6
	_slam = maxf(_slam - dt * 2.2, 0.0)
	want = clampf(want + _slam, 0.0, 1.0)
	if want < 0.02:
		for e in _bow_fx:
			if e.emitting:
				e.emitting = false
		return
	if _bow_fx.is_empty():
		for s in 2:
			var e := Fx.bow_spray(32 if Settings.preset == 0 else 56, model.length * 0.22)
			e.position = Vector3((1.0 if s == 0 else -1.0) * model.half_ext.x * 0.8, -_rest.x + 0.12, -model.length * 0.24)
			if s == 1:
				e.rotation.y = PI      # the emitter throws towards +x: turned round for port
			visual.add_child(e)
			_bow_fx.append(e)
	var lit: Color = Game.wenv.rain_lit if Game.wenv else Color(0.8, 0.8, 0.8)
	for e in _bow_fx:
		e.amount_ratio = want
		var pm := e.process_material as ParticleProcessMaterial
		pm.initial_velocity_min = 2.5 + _slam * 4.0
		pm.initial_velocity_max = 5.0 + _slam * 7.0
		pm.color = Color(lit.r * 1.2, lit.g * 1.2, lit.b * 1.2)
		e.emitting = true


## Whether the headlights are on (dipped or high beam).
func headlights_on() -> bool:
	return _lights_v.x > 0.5 and not wrecked


func high_beam_on() -> bool:
	return _lights_v.x > 1.5


func _update_headlight() -> void:
	var want := is_player and _lights_v.x > 0.5 and Settings.preset >= 1
	if want and _head == null:
		_head = SpotLight3D.new()
		_head.light_color = Color(1.0, 0.95, 0.86)
		_head.spot_angle = 36.0
		_head.spot_attenuation = 0.9
		_head.shadow_enabled = false
		_head.light_specular = 0.4
		var hp := Vector3(0, 0.7, -model.length * 0.5)
		if not model.head_pos.is_empty():
			hp = model.head_pos[0]
		_head.position = Vector3(0, hp.y, hp.z - 0.1)
		_head.rotation.x = deg_to_rad(-6.0)
		visual.add_child(_head)
	elif not want and _head:
		_head.queue_free()
		_head = null
	if _head:
		_head.light_energy = 7.0 if _lights_v.x > 1.5 else 4.5
		_head.spot_range = 70.0 if _lights_v.x > 1.5 else 45.0


func _rest_logic(dt: float) -> void:
	if kind == BOAT and driver == null and not wrecked and burn_t < 0.0:
		# left drifting: once it has come to rest it drops anchor where it is
		if linear_velocity.length_squared() < 0.16 and angular_velocity.length_squared() < 0.02 and submerged > 0.3:
			_idle_t += dt
			if _idle_t > 4.0:
				_idle_t = 0.0
				moor(global_transform)
		else:
			_idle_t = 0.0
		return
	if driver != null or burn_t >= 0.0 or kind == BOAT or (air and spool > 0.02):
		_rest_t = 0.0
		if is_player:
			_flip_check(dt)
		return
	if linear_velocity.length_squared() < 0.01 and angular_velocity.length_squared() < 0.004:
		_rest_t += dt
		if _rest_t > 1.0:
			sleeping = true
	else:
		_rest_t = 0.0


func _flip_check(dt: float) -> void:
	if global_basis.y.y < 0.35 and linear_velocity.length() < 1.5:
		_flip_t += dt
		if _flip_t > 2.5:
			_flip_t = 0.0
			var f := -global_basis.z
			f.y = 0.0
			if f.length() < 0.1:
				f = Vector3.FORWARD
			var yaw := atan2(-f.x, -f.z)
			global_transform = Transform3D(Basis(Vector3.UP, yaw), global_position + Vector3(0, 1.2, 0))
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
			reset_physics_interpolation()
	else:
		_flip_t = 0.0


## Place the vehicle (resting on its wheels) at a world position.
func place(p: Vector3, yaw: float) -> void:
	global_transform = Transform3D(Basis(Vector3.UP, yaw), p + Vector3(0, 0.02, 0))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_v = Vector3.ZERO
	reset_physics_interpolation()
