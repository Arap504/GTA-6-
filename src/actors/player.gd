class_name Player
extends CharacterBody3D
## The protagonist on foot: walk / jog / sprint, jump, fall, swim, step up curbs and stairs,
## sit on benches and hand control to vehicles. Movement is camera relative.

signal died
signal health_changed(hp: float)

enum St { GROUND, AIR, SWIM, VEHICLE, SIT, SCRIPTED, DOWN }

const WALK := 1.55
const JOG := 3.7
const SPRINT := 6.5
const SWIM := 1.6
const SWIM_FAST := 2.8
const ACCEL := 16.0
const AIR_ACCEL := 3.0
const JUMP_V := 4.9
const GRAVITY := 17.0
const STEP_H := 0.42
const SEA := 0.0
const L_PLAYER := 8
const ENTER_REACH := 6.0

var model: CharModel
var cam: Node            # CamRig
var city: CityData
var state := St.GROUND
var facing := 0.0
var health := 100.0
var armor := 0.0
var stamina := 100.0
var controllable := true
var vehicle: Vehicle = null
var model_y_offset := 0.0
var in_water_t := 0.0
var _air_t := 0.0
var _fall_v := 0.0
var _land_t := 0.0
var _jump_buffer := 0.0
var _shape: CollisionShape3D
var _seq := {}
var seat := 0
var veh_cam := 0              # 0 chase, 1 far chase, 2 cockpit
var _stun_t := 0.0
var indoors := false          # inside an instanced interior (pocket under the city)


func _ready() -> void:
	collision_layer = L_PLAYER
	collision_mask = 1 | 2 | 4 | 16
	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.45
	floor_stop_on_slope = true
	wall_min_slide_angle = deg_to_rad(10.0)
	safe_margin = 0.02
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.76
	_shape = CollisionShape3D.new()
	_shape.shape = cap
	_shape.position = Vector3(0, 0.88, 0)
	add_child(_shape)
	model = CharModel.new()
	add_child(model)
	model.setup(Game.player_look)
	_show_everywhere(model)


## The player is drawn on the world layer and the interior layer.
func _show_everywhere(n: Node) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = 1 | IKit.LAYER
	for c in n.get_children():
		_show_everywhere(c)


func set_look(lk: Dictionary) -> void:
	model.restyle(lk)
	_show_everywhere(model)


func teleport(p: Vector3, yaw := 0.0) -> void:
	global_position = p
	velocity = Vector3.ZERO
	facing = yaw
	model.rotation.y = yaw
	state = St.GROUND
	reset_physics_interpolation()


func set_collision_enabled(on: bool) -> void:
	_shape.disabled = not on


func _physics_process(dt: float) -> void:
	match state:
		St.VEHICLE:
			_vehicle_tick(dt)
			return
		St.SCRIPTED:
			if not _seq.is_empty():
				_seq_tick(dt)
			return
		St.SIT:
			return
		St.DOWN:
			# stunned (taser, knocked over): back on the feet after a moment, unless dead
			if _stun_t > 0.0 and health > 0.0:
				_stun_t -= dt
				if _stun_t <= 0.0:
					state = St.GROUND
					model.play("idle", 0.4)
			return
	if controllable and Controls.consume("enter"):
		if try_enter_vehicle():
			return
	var inp := Controls.move if controllable else Vector2.ZERO
	var yaw: float = cam.yaw if cam else 0.0
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var wish := right * inp.x + fwd * inp.y
	var mag := minf(1.0, inp.length())
	if mag > 0.01:
		wish = wish.normalized()
	var sprint := controllable and Controls.held("sprint") and mag > 0.3
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var ground_h := -100.0
	if city:
		ground_h = city.height_at(global_position.x, global_position.z)
	# --- swimming
	var deep := ground_h < SEA - 1.45 and not indoors
	if state != St.SWIM and deep and global_position.y < SEA - 1.0:
		state = St.SWIM
		velocity.y *= 0.2
	if state == St.SWIM:
		if not deep or ground_h > SEA - 1.2:
			state = St.GROUND
		else:
			var sp := (SWIM_FAST if sprint else SWIM) * mag
			hv = hv.move_toward(wish * sp, 4.0 * dt)
			var target_y := SEA - 1.28
			velocity = Vector3(hv.x, (target_y - global_position.y) * 3.0, hv.z)
			if mag > 0.05:
				_turn_to(wish, dt, 4.0)
			move_and_slide()
			in_water_t += dt
			stamina = minf(100.0, stamina + dt * (2.0 if sprint else 6.0))
			model.play("swim" if mag > 0.05 else "tread", 0.3, 0.6 + sp * 0.4)
			return
	in_water_t = 0.0
	# --- ground / air
	var on_floor := is_on_floor()
	var target_speed := 0.0
	if mag > 0.05:
		if sprint and stamina > 1.0:
			target_speed = SPRINT
		elif mag > 0.55:
			target_speed = JOG
		else:
			target_speed = WALK * clampf(mag / 0.55, 0.5, 1.0)
	if sprint and mag > 0.3:
		stamina = maxf(0.0, stamina - dt * 9.0)
	else:
		stamina = minf(100.0, stamina + dt * 12.0)
	var acc := ACCEL if on_floor else AIR_ACCEL
	hv = hv.move_toward(wish * target_speed, acc * dt * (1.0 + hv.length() * 0.15))
	if controllable and Controls.consume("jump"):
		_jump_buffer = 0.18
	_jump_buffer = maxf(0.0, _jump_buffer - dt)
	if on_floor:
		_air_t = 0.0
		if _jump_buffer > 0.0 and _land_t <= 0.0:
			_jump_buffer = 0.0
			velocity.y = JUMP_V
			on_floor = false
			model.play("jump", 0.08)
			Audio.play_at("jump", global_position, -6.0)
		else:
			velocity.y = minf(velocity.y, 0.0)
	if not on_floor:
		_air_t += dt
		velocity.y -= GRAVITY * dt
		_fall_v = minf(_fall_v, velocity.y)
	velocity.x = hv.x
	velocity.z = hv.z
	if mag > 0.05:
		_turn_to(wish, dt, 9.0 if on_floor else 3.0)
	var was_air := _air_t > 0.25
	move_and_slide()
	if on_floor and mag > 0.05 and is_on_wall():
		_try_step(wish, target_speed, dt)
	if is_on_floor() and was_air:
		var impact := -_fall_v
		_fall_v = 0.0
		if impact > 9.0:
			_land_t = 0.35
			model.play("land", 0.05)
			if impact > 15.0:
				damage((impact - 15.0) * 9.0)
			Audio.play_at("land", global_position, -3.0)
	_land_t = maxf(0.0, _land_t - dt)
	model_y_offset = move_toward(model_y_offset, 0.0, dt * 2.2)
	model.position.y = model_y_offset
	_animate(hv.length(), is_on_floor())
	# fell out of the world: put back on the ground
	if global_position.y < -60.0 and city and not indoors:
		# back onto the nearest pavement (straight up could be inside a building)
		var p := global_position
		var g: RoadGraph = Game.traffic.get("graph") if Game.traffic != null else null
		if g != null:
			var w := g.nearest_walk(p, 200.0)
			if w >= 0:
				p = g.w_pos[w]
		teleport(Vector3(p.x, maxf(city.height_at(p.x, p.z), SEA) + 1.0, p.z), facing)


func _turn_to(dir: Vector3, dt: float, rate: float) -> void:
	var target := atan2(-dir.x, -dir.z)
	facing = lerp_angle(facing, target, minf(1.0, rate * dt))
	model.rotation.y = facing


## Step up curbs / stairs: lift, move, let floor snap settle; the model is smoothed down.
func _try_step(dir: Vector3, spd: float, dt: float) -> void:
	var motion := dir * maxf(spd, 1.2) * dt + dir * 0.06
	var up := Vector3(0.0, STEP_H, 0.0)
	if test_move(global_transform, up):
		return
	var lifted := global_transform.translated(up)
	if test_move(lifted, motion):
		return
	var col := KinematicCollision3D.new()
	var t2 := lifted.translated(motion)
	if test_move(t2, Vector3(0.0, -STEP_H - 0.05, 0.0), col):
		var drop := col.get_travel().length()
		var rise := STEP_H - drop
		if rise > 0.02 and col.get_normal().y > 0.7:
			global_position = t2.origin + col.get_travel()
			model_y_offset -= rise
			velocity.y = 0.0


func _animate(spd: float, grounded: bool) -> void:
	if _land_t > 0.0:
		return
	if not grounded and _air_t > 0.15:
		if model.anim.current_animation != "jump" or not model.anim.is_playing():
			model.play("fall", 0.25)
		return
	if not grounded:
		return
	if spd < 0.25:
		model.play("idle", 0.25)
	elif spd < 2.5:
		model.play("walk", 0.25, spd / AnimLib.WALK_SPEED)
	elif spd < 5.0:
		model.play("jog", 0.2, spd / AnimLib.JOG_SPEED)
	else:
		model.play("run", 0.2, spd / AnimLib.RUN_SPEED)


func damage(amount: float, _source := "") -> void:
	if health <= 0.0:
		return
	var a := minf(armor, amount * 0.7)
	armor -= a
	health = maxf(0.0, health - (amount - a))
	health_changed.emit(health)
	if health <= 0.0:
		controllable = false
		_stun_t = 0.0
		if state != St.VEHICLE:
			# (in a car the body stays slumped in the seat)
			state = St.DOWN
			velocity = Vector3.ZERO
			model.play("knocked", 0.2)
		died.emit()


## Knocked down for t seconds (taser hit).
func stun(t: float) -> void:
	if state != St.GROUND and state != St.AIR:
		return
	state = St.DOWN
	velocity = Vector3.ZERO
	_stun_t = t
	model.play("knocked", 0.15)
	damage(2.0, "taser")


## Back on the feet at p (after an arrest or a hospital stay). With `hold` the player hangs there
## without gravity while the world streams in.
func respawn_at(p: Vector3, yaw: float, hold := false) -> void:
	var v := vehicle
	if v != null and is_instance_valid(v):
		v.is_player = true
		_release_vehicle(v)
	vehicle = null
	_seq = {}
	_stun_t = 0.0
	heal()
	stamina = 100.0
	set_collision_enabled(true)
	teleport(p, yaw)
	model.play("idle", 0.05)
	model.reset_physics_interpolation()
	if hold:
		state = St.SCRIPTED
		controllable = false
	else:
		state = St.GROUND
		controllable = true
		Controls.context = "foot"
		Controls.release_all()
	if cam:
		cam.target = self
		var exl: Array[RID] = [get_rid()]
		cam.exclude = exl
		cam.set_mode(CamRig.Mode.FOOT)
		cam.yaw = yaw
		cam.camera.near = 0.1


func heal(full := true) -> void:
	health = 100.0 if full else minf(100.0, health + 25.0)
	health_changed.emit(health)


func heal_by(amount: float) -> void:
	if health <= 0.0:
		return
	health = minf(100.0, health + amount)
	health_changed.emit(health)


func sit_at(p: Vector3, yaw: float) -> void:
	state = St.SIT
	velocity = Vector3.ZERO
	global_position = p
	facing = yaw
	model.rotation.y = yaw
	model.play("sit", 0.4)
	set_collision_enabled(false)


## Lie on a bed: posed by the "lie" clip (root on the mattress), collision off.
func lie_at(p: Vector3, yaw: float) -> void:
	sit_at(p, yaw)
	model.play("lie", 0.3)


func get_up_at(p: Vector3, yaw: float) -> void:
	set_collision_enabled(true)
	teleport(p, yaw)
	model.play("idle", 0.2)


func stand_up() -> void:
	set_collision_enabled(true)
	state = St.GROUND
	global_position += Vector3(-sin(facing), 0.0, -cos(facing)) * 0.6 + Vector3(0, 0.1, 0)
	model.play("idle", 0.3)


func head_position() -> Vector3:
	return global_position + Vector3(0, 1.62 * model.scale.y, 0)


# ================================================================== vehicles
## Walk to the nearest usable vehicle and get in (driver seat).
func try_enter_vehicle() -> bool:
	if Game.vehicles == null:
		return false
	var swimming := state == St.SWIM
	var v := Game.vehicles.find_enterable(global_position, 3.5 if swimming else ENTER_REACH)
	if swimming and v != null and v.kind != VehicleSpecs.Body.BOAT:
		v = null
	if v == null and Game.traffic != null and not swimming:
		v = Game.traffic.take_near(global_position, ENTER_REACH * 0.6)
	if v == null:
		return false
	if v.spec.get("siren", false) and not v.owned:
		Game.crime.emit("car_theft", v.global_position, 1)
	enter_vehicle(v, 0)
	return true


func enter_vehicle(v: Vehicle, p_seat := 0, instant := false) -> void:
	var was_swimming := state == St.SWIM
	vehicle = v
	seat = p_seat
	state = St.SCRIPTED
	velocity = Vector3.ZERO
	v.sleeping = false
	if v.kind == VehicleSpecs.Body.BOAT and not instant:
		# moored boats stay on their lines until we are at the helm
		if not v.moored:
			v.freeze = false
		_seq = {"kind": "board", "t": 0.0, "phase": 0, "swim": was_swimming}
		return
	if not v.moored:
		v.freeze = false
	# enter from the closer side; from the passenger side we shuffle across
	var side_seat := p_seat
	if v.seat_count() > 1 and p_seat == 0 and v.kind != VehicleSpecs.Body.BUS:
		var e0 := v.global_transform * v.seat_exit(0)
		var e1 := v.global_transform * v.seat_exit(1)
		if global_position.distance_to(e1) + 0.8 < global_position.distance_to(e0):
			side_seat = 1
	var mx := 1.0
	if v.kind == VehicleSpecs.Body.BIKE:
		# mount from whichever side we are on
		var lp := v.global_transform.affine_inverse() * global_position
		var ex0 := v.seat_exit(0)
		if signf(lp.x) != signf(ex0.x):
			mx = -1.0
	_seq = {"kind": "enter", "t": 0.0, "phase": 0, "side": side_seat, "mx": mx}
	if instant:
		set_collision_enabled(false)
		_attach_model(v)
		model.transform = _seat_xf(v)
		_finish_enter(v)


func exit_vehicle() -> void:
	var v: Vehicle = vehicle
	if v == null:
		return
	if (absf(v.fwd_speed) > 7.5 or (v.is_aircraft() and v.agl > 3.0)) and v.kind != VehicleSpecs.Body.BOAT:
		eject_from_vehicle(v.linear_velocity)
		return
	state = St.SCRIPTED
	if v.kind == VehicleSpecs.Body.BOAT:
		_seq = {"kind": "disembark", "t": 0.0, "phase": 0, "wait": 0.0}
		return
	_seq = {"kind": "exit", "t": 0.0, "phase": 0, "wait": 0.0}


## Thrown / jumping out of a moving vehicle.
func eject_from_vehicle(vel: Vector3) -> void:
	var v: Vehicle = vehicle
	if v == null:
		return
	_seq = {}
	var ex := v.global_transform * v.seat_exit(seat)
	_release_vehicle(v)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(ex + Vector3(0, 1.5, 0), ex - Vector3(0, 4.0, 0), 1)
	var hit := space.intersect_ray(q)
	if hit:
		ex = hit["position"] + Vector3(0, 0.1, 0)
	global_position = ex
	reset_physics_interpolation()
	var side := (ex - v.global_position)
	side.y = 0.0
	velocity = vel * 0.55 + side.normalized() * 2.5 + Vector3(0, 2.0, 0)
	state = St.GROUND if global_position.y > SEA - 0.5 else St.SWIM
	_air_t = 0.3
	model.play("fall", 0.1)
	damage(clampf((vel.length() - 6.0) * 3.0, 0.0, 60.0), "fall")


func _attach_model(v: Vehicle) -> void:
	if model.get_parent() != v.visual:
		model.reparent(v.visual, true)


func _detach_model() -> void:
	if model.get_parent() != self:
		model.reparent(self, true)
	model.transform = Transform3D(Basis(Vector3.UP, facing).scaled(model.scale), Vector3.ZERO)


func _seat_xf(v: Vehicle, p_seat := -1) -> Transform3D:
	var hs := model.scale.y
	var sr := v.seat_root(seat if p_seat < 0 else p_seat, hs)
	return Transform3D(Basis().scaled(Vector3(hs, hs, hs)), sr.origin)


func _seq_tick(dt: float) -> void:
	var v: Vehicle = vehicle
	if v == null or not is_instance_valid(v):
		_seq = {}
		_force_foot()
		return
	_seq["t"] = float(_seq["t"]) + dt
	var t: float = _seq["t"]
	var ph: int = _seq["phase"]
	if _seq["kind"] == "board":
		_board_tick(v, dt)
		return
	if _seq["kind"] == "disembark":
		_disembark_tick(v, dt)
		return
	if _seq["kind"] == "enter":
		var side: int = _seq["side"]
		var door := v.seat_door(side)
		match ph:
			0:
				# run to the door with normal collision (slides around obstacles)
				var exl := v.seat_exit(side)
				exl.x *= float(_seq.get("mx", 1.0))
				var ex := v.global_transform * exl
				var to := ex - global_position
				to.y = 0.0
				var arrived := to.length() < 0.3
				if not arrived:
					var dir := to.normalized()
					var spd := minf(4.2, to.length() / dt)
					velocity = Vector3(dir.x * spd, velocity.y - GRAVITY * dt if not is_on_floor() else -1.0, dir.z * spd)
					if t > 1.4:
						# snagged on something right next to the vehicle: slip past it
						set_collision_enabled(false)
						global_position += velocity * dt
					else:
						move_and_slide()
					facing = lerp_angle(facing, atan2(-dir.x, -dir.z), minf(1.0, dt * 12.0))
					model.rotation.y = facing
					model.play("jog", 0.2, 1.0)
				if t > 3.0 and not arrived:
					# could not reach the door: give up
					_seq = {}
					vehicle = null
					state = St.GROUND
					model.play("idle", 0.2)
					return
				if arrived:
					set_collision_enabled(false)
					velocity = Vector3.ZERO
					_seq["phase"] = 1
					_seq["t"] = 0.0
					v.set_door(door, true)
					model.play("idle", 0.2)
					var fwd := -v.global_basis.z
					facing = atan2(-fwd.x, -fwd.z)
					model.rotation.y = facing
			1:
				if t > 0.3 or door < 0:
					_attach_model(v)
					_seq["start"] = model.transform
					_seq["phase"] = 2
					_seq["t"] = 0.0
					var via := v.seat_via(seat)
					if not via.is_empty():
						# up the airstair and along the aisle
						var path: Array[Vector3] = []
						for p: Vector3 in via:
							path.append(p)
						path.append(v.seat_root(seat, model.scale.y).origin)
						_seq["path"] = path
						_seq["from"] = model.position
						_seq["yaw"] = model.transform.basis.orthonormalized().get_euler().y
						_seq["i"] = 0
						_seq["phase"] = 4
						if cam:
							cam.board_view()
					else:
						model.play(v.seat_anim(seat), 0.35)
			4:
				if _walk_path(dt, false):
					model.transform = _seat_xf(v)
					model.play(v.seat_anim(seat), 0.3)
					v.set_door(door, false)
					_seq["phase"] = 3
					_seq["t"] = 0.0
			2:
				var k2 := smoothstep(0.0, 1.0, minf(t / 0.5, 1.0))
				var start: Transform3D = _seq["start"]
				var mid := _seat_xf(v, side)
				var goal := _seat_xf(v)
				if side != seat:
					if k2 < 0.6:
						goal = mid
						k2 /= 0.6
					else:
						start = mid
						goal = _seat_xf(v)
						k2 = (k2 - 0.6) / 0.4
				model.transform = start.interpolate_with(goal, k2)
				if t >= 0.5:
					model.transform = _seat_xf(v)
					_seq["phase"] = 3
					_seq["t"] = 0.0
					v.set_door(door, false)
			3:
				if t > 0.3 or door < 0:
					_finish_enter(v)
	else:
		var door2 := v.seat_door(seat)
		match ph:
			0:
				# stop first
				v.throttle = 0.0
				v.brake_in = 1.0 if v.fwd_speed > 0.5 else 0.0
				v.steer_in = 0.0
				_seq["wait"] = float(_seq["wait"]) + dt
				if absf(v.fwd_speed) < 1.2 or float(_seq["wait"]) > 2.0:
					v.brake_in = 0.0
					v.set_door(door2, true)
					_seq["phase"] = 1
					_seq["t"] = 0.0
			1:
				if t > 0.3 or door2 < 0:
					_seq["phase"] = 2
					_seq["t"] = 0.0
					_seq["start"] = model.transform
					model.play("idle", 0.35)
					var via2 := v.seat_via(seat)
					if not via2.is_empty() and t > 0.9:
						var path2: Array[Vector3] = []
						for k in range(via2.size() - 1, -1, -1):
							path2.append(via2[k])
						path2.append(v.seat_exit(seat))
						_seq["path"] = path2
						_seq["from"] = model.position
						_seq["yaw"] = 0.0
						_seq["i"] = 0
						_seq["phase"] = 5
					elif not via2.is_empty():
						_seq["phase"] = 1      # wait for the airstair to come down
						_seq["t"] = t
			5:
				if _walk_path(dt, false):
					var fwd5 := -v.global_basis.z
					facing = atan2(-fwd5.x, -fwd5.z)
					var gpos5 := model.global_position
					_release_vehicle(v)
					global_position = gpos5 + Vector3(0, 0.05, 0)
					reset_physics_interpolation()
					_seq = {}
					state = St.GROUND
			2:
				var k3 := smoothstep(0.0, 1.0, minf(t / 0.45, 1.0))
				var start2: Transform3D = _seq["start"]
				var ex2 := v.seat_exit(seat)
				var goal2 := Transform3D(start2.basis, ex2)
				var gp := v.visual.global_transform * ex2
				var space := get_world_3d().direct_space_state
				var q := PhysicsRayQueryParameters3D.create(gp + Vector3(0, 1.4, 0), gp - Vector3(0, 3.0, 0), 1)
				var hit := space.intersect_ray(q)
				if hit:
					goal2.origin = v.visual.global_transform.affine_inverse() * (hit["position"] as Vector3)
				model.transform = start2.interpolate_with(goal2, k3)
				if t >= 0.45:
					var fwd2 := -v.global_basis.z
					facing = atan2(-fwd2.x, -fwd2.z)
					var gpos := model.global_position
					_release_vehicle(v)
					global_position = gpos + Vector3(0, 0.05, 0)
					reset_physics_interpolation()
					v.set_door(door2, true)
					_seq = {}
					state = St.GROUND


func _finish_enter(v: Vehicle) -> void:
	_seq = {}
	state = St.VEHICLE
	if v.moored:
		v.cast_off()
	v.freeze = false
	v.driver = self
	v.is_player = true
	v.continuous_cd = true
	v.start_engine()
	v.throttle = 0.0
	v.brake_in = 0.0
	Controls.context = v.control_context()
	Controls.release_all()
	if cam:
		cam.target = v
		var exl: Array[RID] = [get_rid(), v.get_rid()]
		cam.exclude = exl
		_apply_vehicle_cam(v)


## Boats: walk to the edge of the pier (or swim up to the hull), hop aboard at the nearest
## boarding point (swim platform, side deck, cockpit), walk the deck up to the helm, sit down.
func _board_tick(v: Vehicle, dt: float) -> void:
	var t: float = _seq["t"]
	var swim: bool = _seq.get("swim", false)
	match int(_seq["phase"]):
		0:
			var lp := v.global_transform.affine_inverse() * global_position
			var he := v.model.half_ext
			var cl := Vector3(clampf(lp.x, -he.x, he.x), lp.y, clampf(lp.z, -he.z, he.z))
			var gap := Vector2(lp.x - cl.x, lp.z - cl.z).length()
			if gap < (2.4 if swim else 1.7) or (t > 3.0 and gap < 4.0):
				_seq["phase"] = 1
				_seq["t"] = 0.0
				return
			if t > 3.0:
				_seq = {}
				vehicle = null
				state = St.SWIM if swim else St.GROUND
				model.play("tread" if swim else "idle", 0.2)
				return
			var to := v.global_transform * cl - global_position
			to.y = 0.0
			var dir := to.normalized()
			if swim:
				velocity = Vector3(dir.x * 2.2, (SEA - 1.28 - global_position.y) * 3.0, dir.z * 2.2)
				model.play("swim", 0.2)
			else:
				velocity = Vector3(dir.x * 3.4, velocity.y - GRAVITY * dt if not is_on_floor() else -1.0, dir.z * 3.4)
				model.play("jog", 0.2)
			move_and_slide()
			facing = lerp_angle(facing, atan2(-dir.x, -dir.z), minf(1.0, dt * 12.0))
			model.rotation.y = facing
		1:
			set_collision_enabled(false)
			velocity = Vector3.ZERO
			_attach_model(v)
			if cam:
				cam.board_view()
			var path := v.board_path(model.position, seat)
			path.append(v.seat_root(seat, model.scale.y).origin)
			_seq["path"] = path
			_seq["from"] = model.position
			_seq["yaw"] = model.transform.basis.orthonormalized().get_euler().y
			_seq["i"] = 0
			_seq["phase"] = 2
			_seq["t"] = 0.0
			model.play("jump", 0.1)
		2:
			# a second press skips the walk
			if controllable and Controls.consume("enter"):
				_seq["i"] = (_seq["path"] as Array).size() - 1
				_seq["from"] = (_seq["path"] as Array)[-1]
				_seq["t"] = 10.0
			if _walk_path(dt, true):
				model.transform = _seat_xf(v)
				model.play(v.seat_anim(seat), 0.3)
				_seq["phase"] = 3
				_seq["t"] = 0.0
		3:
			if t > 0.3:
				_finish_enter(v)


## Moves the model (in the boat's frame) along _seq.path: the first leg is a hop when `hop_first`,
## the last one a hop when _seq.hop_last; walking legs in between. True once at the end.
func _walk_path(dt: float, hop_first: bool) -> bool:
	var path: Array = _seq["path"]
	var i: int = _seq["i"]
	var from: Vector3 = _seq["from"]
	var to: Vector3 = path[i]
	var hop := (i == 0 and hop_first) or (i == path.size() - 1 and bool(_seq.get("hop_last", false)))
	var dist := from.distance_to(to)
	var dur := clampf(dist / 2.6, 0.5, 1.1) if hop else maxf(dist / 3.0, 0.12)
	var t: float = _seq["t"]
	var k := minf(t / dur, 1.0)
	var p := from.lerp(to, smoothstep(0.0, 1.0, k) if hop else k)
	if hop:
		p.y += sin(k * PI) * (0.35 + absf(to.y - from.y) * 0.2)
	var d := to - from
	d.y = 0.0
	var yaw: float = _seq["yaw"]
	if d.length() > 0.08:
		yaw = lerp_angle(yaw, atan2(-d.x, -d.z), minf(1.0, dt * 10.0))
		_seq["yaw"] = yaw
	var hs := model.scale.y
	model.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(hs, hs, hs)), p)
	global_position = model.global_position      # the camera follows the body
	if not hop:
		model.play("jog", 0.15, 0.85)
	if k < 1.0:
		return false
	_seq["from"] = to
	_seq["t"] = 0.0
	_seq["i"] = i + 1
	if i + 1 >= path.size():
		return true
	if i + 1 == path.size() - 1 and bool(_seq.get("hop_last", false)):
		model.play("jump", 0.1)
	return false


## Boats: slow down, leave the helm, walk to the side and step off onto a pier or the shore when
## there is one alongside, otherwise slip into the water.
func _disembark_tick(v: Vehicle, dt: float) -> void:
	var t: float = _seq["t"]
	match int(_seq["phase"]):
		0:
			v.throttle = 0.0
			v.brake_in = 1.0 if v.fwd_speed > 0.8 else 0.0
			v.steer_in = 0.0
			_seq["wait"] = float(_seq["wait"]) + dt
			if absf(v.fwd_speed) < 1.5 or float(_seq["wait"]) > 2.5:
				v.brake_in = 0.0
				var shore := v.shore_step()
				if shore == Vector3.INF:
					# open water: off the side into the sea
					_seq["kind"] = "exit"
					_seq["phase"] = 1
					_seq["t"] = 0.0
					return
				var land := v.visual.global_transform.affine_inverse() * shore
				var path: Array[Vector3] = []
				var route: Array = v.board_path(land, seat)
				route.reverse()
				for p: Vector3 in route:
					path.append(p)
				path.append(land)
				_seq["path"] = path
				_seq["from"] = model.position
				_seq["yaw"] = 0.0
				_seq["i"] = 0
				_seq["hop_last"] = true
				_seq["shore"] = shore
				_seq["phase"] = 1
				_seq["t"] = 0.0
				model.play("idle", 0.3)
				if cam:
					# follow the walk off the boat from above
					cam.target = self
					var exl: Array[RID] = [get_rid(), v.get_rid()]
					cam.exclude = exl
					cam.board_view()
		1:
			if _walk_path(dt, false):
				var gpos := model.global_position
				var yaw: float = _seq["yaw"]
				_release_vehicle(v)
				facing = yaw + v.global_rotation.y
				model.rotation.y = facing
				global_position = gpos + Vector3(0, 0.05, 0)
				reset_physics_interpolation()
				_seq = {}
				state = St.GROUND
				if cam:
					cam.pitch = -0.18


func _release_vehicle(v: Vehicle) -> void:
	_detach_model()
	v.driver = null
	v.is_player = false
	v.continuous_cd = false
	v.throttle = 0.0
	v.brake_in = 0.0
	v.steer_in = 0.0
	v.horn_on = false
	v.stop_engine()
	vehicle = null
	set_collision_enabled(true)
	state = St.GROUND
	Controls.context = "foot"
	Controls.release_all()
	model.play("idle", 0.25)
	if cam:
		cam.target = self
		var exl: Array[RID] = [get_rid()]
		cam.exclude = exl
		cam.set_mode(CamRig.Mode.FOOT)
		cam.camera.near = 0.1
	_close_door_later(v)


func _close_door_later(v: Vehicle) -> void:
	var door := v.seat_door(seat)
	if door < 0:
		return
	get_tree().create_timer(0.55, false).timeout.connect(func() -> void:
		if is_instance_valid(v) and v.driver == null:
			v.set_door(door, false))


func _force_foot() -> void:
	_detach_model()
	vehicle = null
	set_collision_enabled(true)
	state = St.GROUND
	Controls.context = "foot"
	if cam:
		cam.target = self
		var exl: Array[RID] = [get_rid()]
		cam.exclude = exl
		cam.set_mode(CamRig.Mode.FOOT)


func _apply_vehicle_cam(v: Vehicle) -> void:
	if cam == null:
		return
	var L := v.length()
	var H := v.model.half_ext.y * 2.0
	if v.is_aircraft():
		L = maxf(L, v.model.half_ext.x * 1.3)
	match veh_cam:
		0:
			cam.set_mode(CamRig.Mode.VEHICLE)
			cam.dist = clampf(L * 0.85 + 2.6, 4.0, 15.0)
			cam.height = clampf(H * 0.6 + 1.1, 1.5, 4.2)
			cam.camera.near = 0.1
		1:
			cam.set_mode(CamRig.Mode.VEHICLE_FAR)
			cam.dist = clampf(L * 1.25 + 4.5, 7.0, 22.0)
			cam.height = clampf(H * 0.8 + 1.8, 2.4, 5.5)
			cam.camera.near = 0.1
		2:
			cam.set_mode(CamRig.Mode.COCKPIT)
			cam.camera.near = 0.04


func _vehicle_tick(_dt: float) -> void:
	var v: Vehicle = vehicle
	if v == null or not is_instance_valid(v):
		_force_foot()
		return
	global_position = v.global_transform * v.seat_root(seat, model.scale.y).origin
	velocity = v.linear_velocity
	if not controllable:
		return
	if Controls.consume("enter"):
		exit_vehicle()
		return
	if Controls.consume("camera"):
		veh_cam = (veh_cam + 1) % 3
		_apply_vehicle_cam(v)
	if Controls.consume("lights"):
		if v.spec.get("siren", false):
			if not v.lights_on:
				v.lights_on = true
			elif not v.siren_on:
				v.siren_on = true
			else:
				v.siren_on = false
				v.lights_on = false
		else:
			v.lights_on = not v.lights_on
	if v.kind != VehicleSpecs.Body.BOAT and v.submerged > 0.8:
		eject_from_vehicle(Vector3.ZERO)
		state = St.SWIM
		return
	if v.burn_t > 3.0 and not v.wrecked:
		exit_vehicle()
