class_name Cop
extends CharacterBody3D
## A police officer on foot. Runs the suspect down and makes the arrest at arm's length (pulls a
## suspect out of a stopped car), stuns with a taser at one or two stars and fires a pistol from
## three stars. Guards roadblocks, walks back to the patrol car when the suspect drives off, and
## is knocked over by vehicles like anybody else (running an officer down is a serious crime).

enum St { CHASE, AIM, RETURN, AIR, DOWN, GUARD, IDLE }

const RUN := 5.75
const JOG := 3.3
const GRAVITY := 17.0
const L_PED := 4
const ARREST_R := 1.65
const L_WORLD := 1

static var _gun_mesh: ArrayMesh
static var _flash_mat: StandardMaterial3D
static var _tracer_mat: StandardMaterial3D

var police: Node                 # Police
var unit: RefCounted = null      # Police.Unit this officer belongs to (null: roadblock / stray)
var seat := 0
var look: Dictionary = {}
var model: CharModel
var st := St.CHASE
var facing := 0.0
var aim_t := 0.0
var shots := 0
var cool := 0.0
var down_t := 0.0
var blocked_t := 0.0
var detour := 0.0
var detour_t := 0.0
var sees := false
var hp := 100.0
var guard_pos := Vector3.ZERO
var guard_yaw := 0.0
var taser := false
var life := 0.0
var _gun: MeshInstance3D
var _flash: MeshInstance3D
var _tracer: MeshInstance3D
var _fx_t := 0.0
var _rng := RandomNumberGenerator.new()
var _veh_i := 0
var _arrest_t := 0.0
var _dodge_v := Vector3.ZERO
var _dodge_t := 0.0
var slot := 0                    # 0: goes for the arrest; others cover from round the suspect


func setup(p_police: Node, lk: Dictionary, p_unit: RefCounted, p_seat := 0) -> void:
	police = p_police
	look = lk
	unit = p_unit
	seat = p_seat
	_rng.randomize()
	cool = _rng.randf_range(0.6, 1.6)


func _ready() -> void:
	collision_layer = L_PED
	collision_mask = 1 | 2 | 8 | 16
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.4
	safe_margin = 0.02
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.76
	var cs := CollisionShape3D.new()
	cs.shape = cap
	cs.position = Vector3(0, 0.88, 0)
	add_child(cs)
	model = CharModel.new()
	add_child(model)
	model.setup(look)
	model.rotation.y = facing
	_make_gear()


## Pistol in the right hand, a muzzle flash and a tracer (both hidden until a shot).
func _make_gear() -> void:
	if _gun_mesh == null:
		var st2 := SurfaceTool.new()
		st2.begin(Mesh.PRIMITIVE_TRIANGLES)
		for b: Array in [[Vector3(0, -0.085, -0.004), Vector3(0.03, 0.17, 0.034)], [Vector3(0, -0.025, 0.048), Vector3(0.028, 0.036, 0.085)]]:
			var bm := BoxMesh.new()
			bm.size = b[1]
			st2.append_from(bm, 0, Transform3D(Basis(), b[0]))
		_gun_mesh = st2.commit()
		var gm := StandardMaterial3D.new()
		gm.albedo_color = Color(0.05, 0.05, 0.055)
		gm.roughness = 0.4
		gm.metallic = 0.6
		_gun_mesh.surface_set_material(0, gm)
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.albedo_color = Color(1.0, 0.78, 0.35)
		_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_tracer_mat = StandardMaterial3D.new()
		_tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tracer_mat.albedo_color = Color(1.0, 0.86, 0.5, 0.55)
		_tracer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tracer_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var att := BoneAttachment3D.new()
	att.bone_name = "hand.R"
	model.skeleton.add_child(att)
	_gun = MeshInstance3D.new()
	_gun.mesh = _gun_mesh
	_gun.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gun.visible = false
	att.add_child(_gun)
	_flash = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.28, 0.28)
	q.material = _flash_mat
	_flash.mesh = q
	_flash.position = Vector3(0, -0.2, -0.004)
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.visible = false
	att.add_child(_flash)
	_tracer = MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.025, 0.025, 1.0)
	tb.material = _tracer_mat
	_tracer.mesh = tb
	_tracer.top_level = true
	_tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tracer.visible = false
	add_child(_tracer)


func face(yaw: float) -> void:
	facing = yaw
	if model:
		model.rotation.y = yaw


func _physics_process(dt: float) -> void:
	var pl := Game.player as Player
	if pl == null or police == null:
		return
	life += dt
	cool = maxf(0.0, cool - dt)
	if _fx_t > 0.0:
		_fx_t -= dt
		if _fx_t <= 0.0:
			_flash.visible = false
			_tracer.visible = false
	_veh_i += 1
	if st != St.AIR and st != St.DOWN and _veh_i % 2 == 0:
		_vehicle_check()
	var hv := Vector3.ZERO
	match st:
		St.CHASE:
			hv = _chase(pl, dt)
		St.AIM:
			_aim(pl, dt)
		St.RETURN:
			hv = _return(pl, dt)
		St.GUARD:
			hv = _guard(pl, dt)
		St.AIR:
			if is_on_floor() and life > 0.2 and velocity.y <= 0.0:
				st = St.DOWN
				down_t = _rng.randf_range(3.0, 5.0) if hp > 0.0 else 1e9
				model.play("knocked", 0.15)
		St.DOWN:
			velocity.x = move_toward(velocity.x, 0.0, dt * 12.0)
			velocity.z = move_toward(velocity.z, 0.0, dt * 12.0)
			down_t -= dt
			if down_t <= 0.0:
				st = St.CHASE
				model.play("idle", 0.4)
		St.IDLE:
			model.play("idle", 0.3)
	if _dodge_t > 0.0:
		_dodge_t -= dt
		if st != St.AIR and st != St.DOWN:
			hv = _dodge_v
			model.play("run", 0.1)
	elif st != St.AIR and st != St.DOWN:
		hv += police.separation(self)
	if st != St.AIR and st != St.DOWN:
		velocity.x = hv.x
		velocity.z = hv.z
	if is_on_floor() and st != St.AIR:
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * dt
	move_and_slide()
	# trouble making headway: go round the obstacle for a moment
	if st == St.CHASE or st == St.RETURN:
		var want := Vector2(hv.x, hv.z).length()
		var got := Vector2(get_real_velocity().x, get_real_velocity().z).length()
		if want > 1.0 and got < want * 0.35:
			blocked_t += dt
			if blocked_t > 0.45 and detour_t <= 0.0:
				detour = 1.0 if _rng.randf() < 0.5 else -1.0
				detour_t = 1.0
				blocked_t = 0.0
		else:
			blocked_t = maxf(0.0, blocked_t - dt)
	detour_t -= dt
	if global_position.y < -30.0:
		queue_free()


## Where the suspect is: the player on foot, or the driver door of the player's vehicle.
func _target(pl: Player) -> Vector3:
	var v: Vehicle = pl.vehicle
	if v != null and is_instance_valid(v) and pl.state == Player.St.VEHICLE:
		return v.global_transform * v.seat_exit(pl.seat)
	return pl.global_position


func _steer(to: Vector3, spd: float, dt: float) -> Vector3:
	var d := to - global_position
	d.y = 0.0
	var dl := d.length()
	if dl < 0.05:
		return Vector3.ZERO
	var dir := d / dl
	if detour_t > 0.0:
		dir = dir.rotated(Vector3.UP, detour * 1.15)
	var yaw := atan2(-dir.x, -dir.z)
	face(lerp_angle(facing, yaw, minf(1.0, dt * 9.0)))
	return dir * spd


func _chase(pl: Player, dt: float) -> Vector3:
	var tgt := _target(pl)
	var d := tgt.distance_to(global_position)
	var level: int = Game.wanted
	var pv: Vehicle = pl.vehicle if pl.state == Player.St.VEHICLE else null
	if level <= 0:
		st = St.RETURN if unit != null else St.IDLE
		return Vector3.ZERO
	# suspect drives off: back to the car (if it is near), otherwise keep after them
	if pv != null and is_instance_valid(pv) and absf(pv.fwd_speed) > 6.0 and d > 14.0 and police.unit_car_near(self, 45.0):
		st = St.RETURN
		return Vector3.ZERO
	# the arrest
	var slow := pl.velocity.length() < 2.6 or pl.state == Player.St.DOWN
	if pv != null and is_instance_valid(pv):
		slow = absf(pv.fwd_speed) < 1.2
	if d < ARREST_R + (0.4 if pv != null else 0.0) and slow and pl.state != Player.St.SCRIPTED:
		_arrest_t += dt
		model.play("idle", 0.2)
		face(atan2(-(tgt.x - global_position.x), -(tgt.z - global_position.z)))
		if _arrest_t > 0.35:
			police.bust(self)
		return Vector3.ZERO
	_arrest_t = 0.0
	# weapons
	if cool <= 0.0 and sees and pl.state != Player.St.DOWN:
		if level >= 3 and d > 4.0 and d < 32.0:
			_start_aim(false)
			return Vector3.ZERO
		if level <= 2 and pv == null and d > 2.6 and d < 9.0 and police.taser_ready():
			_start_aim(true)
			return Vector3.ZERO
	# backup officers close in on a cover spot round the suspect instead of queueing at the door
	if slot > 0 and d < 14.0:
		var cover := _cover_spot(pl, pv)
		var dc := Vector2(cover.x - global_position.x, cover.z - global_position.z).length()
		if dc < 0.5:
			face(lerp_angle(facing, atan2(-(tgt.x - global_position.x), -(tgt.z - global_position.z)), minf(1.0, dt * 8.0)))
			var armed := level >= 2 or pv != null
			model.play("aim" if armed else "idle", 0.25)
			_gun.visible = armed
			return Vector3.ZERO
		_gun.visible = false
		var cs := clampf(dc * 1.6, JOG * 0.6, RUN)
		model.play("run" if cs > 4.6 else "jog", 0.2, cs / (AnimLib.RUN_SPEED if cs > 4.6 else AnimLib.JOG_SPEED))
		return _steer(cover, cs, dt)
	_gun.visible = false
	var spd := RUN if d > 5.0 else lerpf(JOG, RUN, (d - 1.5) / 3.5)
	if pv != null:
		spd = RUN
	model.play("run" if spd > 4.6 else "jog", 0.2, spd / (AnimLib.RUN_SPEED if spd > 4.6 else AnimLib.JOG_SPEED))
	return _steer(tgt, spd, dt)


## Cover spot for backup officer `slot`: the corners of the suspect's car, or a ring round them on foot.
func _cover_spot(pl: Player, pv: Vehicle) -> Vector3:
	if pv != null and is_instance_valid(pv):
		var he: Vector3 = pv.model.half_ext
		var spots := [Vector3(-he.x - 1.5, 0, -he.z - 0.4), Vector3(-he.x - 1.4, 0, he.z + 0.9),
			Vector3(he.x + 1.5, 0, -he.z - 0.4), Vector3(he.x + 1.4, 0, he.z + 0.9), Vector3(0, 0, -he.z - 2.4),
			Vector3(0, 0, he.z + 2.4)]
		var lp: Vector3 = spots[(slot - 1) % spots.size()]
		var w := pv.global_transform * lp
		w.y = global_position.y
		return w
	var a := float(slot) * 2.1 + 0.6
	var r := 2.3 + 0.5 * float(slot % 2)
	return pl.global_position + Vector3(cos(a) * r, 0.0, sin(a) * r)


func _start_aim(p_taser: bool) -> void:
	st = St.AIM
	taser = p_taser
	aim_t = 0.0
	shots = 0
	_gun.visible = true
	model.play("aim", 0.15)


func _aim(pl: Player, dt: float) -> void:
	var tgt := _target(pl)
	var to := tgt - global_position
	face(lerp_angle(facing, atan2(-to.x, -to.z), minf(1.0, dt * 10.0)))
	aim_t += dt
	var d := to.length()
	var lost := not sees or Game.wanted <= 0 or pl.state == Player.St.SCRIPTED
	if lost or (taser and d > 10.0) or (not taser and d > 38.0) or d < 1.8:
		_end_aim()
		return
	if aim_t > (0.75 if taser else 0.55) and cool <= 0.0:
		_fire(pl, tgt, d)
		shots += 1
		if taser or shots >= _rng.randi_range(2, 3):
			_end_aim()
			cool = police.taser_cooldown() if taser else _rng.randf_range(1.6, 2.8)
		else:
			cool = _rng.randf_range(0.45, 0.75)


func _end_aim() -> void:
	st = St.CHASE
	_gun.visible = false
	if cool <= 0.0:
		cool = 0.8


func _fire(pl: Player, tgt: Vector3, d: float) -> void:
	var from := _gun.global_position + (-global_basis.z) * 0.1
	var aim_p := tgt + Vector3(0, 1.1, 0)
	var pv: Vehicle = pl.vehicle if pl.state == Player.St.VEHICLE else null
	if pv != null and is_instance_valid(pv):
		aim_p = pv.global_position + Vector3(0, 0.8, 0)
	var spd := pl.velocity.length()
	var chance := 0.0
	if taser:
		chance = clampf(0.85 - d * 0.05 - spd * 0.05, 0.2, 0.8)
	else:
		chance = clampf(0.62 - d * 0.014 - spd * 0.025, 0.1, 0.6)
		if Game.wanted >= 4:
			chance += 0.08
	var hit := _rng.randf() < chance
	var end := aim_p
	if not hit:
		end = aim_p + Vector3(_rng.randf_range(-1.6, 1.6), _rng.randf_range(-0.6, 1.0), _rng.randf_range(-1.6, 1.6))
	# walls stop bullets
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, end + (end - from).normalized() * 0.5, L_WORLD)
	var r := space.intersect_ray(q)
	if not r.is_empty():
		end = r["position"]
		hit = false
	_show_shot(from, end)
	if taser:
		Audio.play_at("taser", from, 0.7)
		if hit:
			pl.stun(3.2)
	else:
		Audio.play_at("gunshot", from, 1.0)
		if Game.peds != null:
			Game.peds.panic(global_position, 45.0)
		if hit:
			if pv != null and is_instance_valid(pv):
				pv.bullet_hit(end, 22.0)
				if pv.kind == VehicleSpecs.Body.BIKE or _rng.randf() < 0.18:
					pl.damage(_rng.randf_range(5.0, 9.0), "gunshot")
			else:
				pl.damage(_rng.randf_range(7.0, 12.0), "gunshot")


func _show_shot(from: Vector3, to: Vector3) -> void:
	_flash.visible = not taser
	var dl := from.distance_to(to)
	if dl > 0.3:
		_tracer.visible = true
		var mid := (from + to) * 0.5
		var b := Basis.looking_at(to - from, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT)
		_tracer.global_transform = Transform3D(b.scaled(Vector3(1, 1, dl)), mid)
		_tracer_mat.albedo_color = Color(0.5, 0.8, 1.0, 0.7) if taser else Color(1.0, 0.86, 0.5, 0.55)
	_fx_t = 0.07


func _return(pl: Player, dt: float) -> Vector3:
	var door: Vector3 = police.unit_door(self)
	if door == Vector3.INF:
		st = St.CHASE if Game.wanted > 0 else St.IDLE
		return Vector3.ZERO
	# the suspect is back on foot (or stopped) close by: after them again
	var tgt := _target(pl)
	var pv: Vehicle = pl.vehicle if pl.state == Player.St.VEHICLE else null
	if Game.wanted > 0 and tgt.distance_to(global_position) < 20.0 and (pv == null or absf(pv.fwd_speed) < 3.0):
		st = St.CHASE
		return Vector3.ZERO
	var d := door.distance_to(global_position)
	if d < 1.3:
		police.board(self)
		return Vector3.ZERO
	var spd := RUN if Game.wanted > 0 else 1.6
	model.play("run" if spd > 4.0 else "walk", 0.25, spd / (AnimLib.RUN_SPEED if spd > 4.0 else AnimLib.WALK_SPEED))
	return _steer(door, spd, dt)


func _guard(pl: Player, dt: float) -> Vector3:
	var tgt := _target(pl)
	var d := tgt.distance_to(global_position)
	var pv: Vehicle = pl.vehicle if pl.state == Player.St.VEHICLE else null
	if Game.wanted <= 0:
		st = St.IDLE
		return Vector3.ZERO
	if pv == null and d < 30.0:
		st = St.CHASE
		return Vector3.ZERO
	if sees and d < 60.0 and cool <= 0.0 and Game.wanted >= 3:
		_start_aim(false)
		return Vector3.ZERO
	var to_g := guard_pos - global_position
	to_g.y = 0.0
	if to_g.length() > 0.6:
		model.play("jog", 0.25)
		return _steer(guard_pos, JOG, dt)
	face(lerp_angle(facing, atan2(-(tgt.x - global_position.x), -(tgt.z - global_position.z)), minf(1.0, dt * 4.0)))
	model.play("aim" if d < 80.0 else "idle", 0.3)
	_gun.visible = d < 80.0
	return Vector3.ZERO


## Vehicles: dive out of the way of one coming straight at us, get knocked over when hit.
func _vehicle_check() -> void:
	if Game.vehicles == null:
		return
	var p := global_position
	for v: Vehicle in Game.vehicles.list:
		var rel := p - v.global_position
		if rel.x * rel.x + rel.z * rel.z > 196.0:
			continue
		var vel := v.linear_velocity
		var sp := Vector2(vel.x, vel.z).length()
		var b := v.global_basis
		var he: Vector3 = v.model.half_ext
		var lx := rel.dot(b.x)
		var lz := rel.dot(b.z)
		if absf(lx) < he.x + 0.32 and absf(lz) < he.z + 0.32 and rel.y > -1.0 and rel.y < 2.4:
			if sp > 2.2:
				_hit_by(v, sp)
			return
		if sp < 4.0 or st == St.AIM:
			continue
		var vd := Vector3(vel.x, 0, vel.z) / sp
		var along := rel.x * vd.x + rel.z * vd.z
		var side := Vector3(-vd.z, 0, vd.x)
		var lat := rel.x * side.x + rel.z * side.z
		if along > 0.0 and along < sp * 0.9 + he.z and absf(lat) < he.x + 0.9 and _dodge_t <= 0.0:
			var dir := side * (1.0 if lat >= 0.0 else -1.0)
			if absf(lat) < 0.3:
				dir = side * (1.0 if _rng.randf() < 0.5 else -1.0)
			_dodge_v = dir * 5.8
			_dodge_t = 0.55
			return


func _hit_by(v: Vehicle, sp: float) -> void:
	var vel := v.linear_velocity
	var side := v.global_basis.x * signf((global_position - v.global_position).dot(v.global_basis.x))
	velocity = vel * 0.75 + side * (1.0 + sp * 0.08) + Vector3.UP * (2.0 + sp * 0.18)
	st = St.AIR
	life = 0.0
	_gun.visible = false
	hp -= sp * 7.0
	model.play("fall", 0.1)
	v.apply_central_impulse(-vel.normalized() * minf(sp * 9.0, 160.0))
	if v.driver == Game.player and Game.player != null:
		Game.crime.emit("hit_police", global_position, 3 if sp > 9.0 else 2)
	if Game.peds != null:
		Game.peds.panic(global_position, 25.0)
