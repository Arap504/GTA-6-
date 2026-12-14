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

var model: CharModel
var cam: Node            # CamRig
var city: CityData
var state := St.GROUND
var facing := 0.0
var health := 100.0
var armor := 0.0
var stamina := 100.0
var controllable := true
var vehicle: Node = null
var model_y_offset := 0.0
var in_water_t := 0.0
var _air_t := 0.0
var _fall_v := 0.0
var _land_t := 0.0
var _jump_buffer := 0.0
var _shape: CollisionShape3D


func _ready() -> void:
	collision_layer = L_PLAYER
	collision_mask = 1 | 2 | 16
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


func set_look(lk: Dictionary) -> void:
	model.restyle(lk)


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
		St.VEHICLE, St.SCRIPTED, St.SIT, St.DOWN:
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
	var deep := ground_h < SEA - 1.45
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
	if global_position.y < -60.0 and city:
		teleport(Vector3(global_position.x, maxf(city.height_at(global_position.x, global_position.z), SEA) + 2.0, global_position.z), facing)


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
	if state == St.DOWN:
		return
	var a := minf(armor, amount * 0.7)
	armor -= a
	health = maxf(0.0, health - (amount - a))
	health_changed.emit(health)
	if health <= 0.0:
		state = St.DOWN
		model.play("knocked", 0.2)
		died.emit()


func heal(full := true) -> void:
	health = 100.0 if full else minf(100.0, health + 25.0)
	health_changed.emit(health)


func sit_at(p: Vector3, yaw: float) -> void:
	state = St.SIT
	velocity = Vector3.ZERO
	global_position = p
	facing = yaw
	model.rotation.y = yaw
	model.play("sit", 0.4)
	set_collision_enabled(false)


func stand_up() -> void:
	set_collision_enabled(true)
	state = St.GROUND
	global_position += Vector3(-sin(facing), 0.0, -cos(facing)) * 0.6 + Vector3(0, 0.1, 0)
	model.play("idle", 0.3)


func head_position() -> Vector3:
	return global_position + Vector3(0, 1.62 * model.scale.y, 0)
