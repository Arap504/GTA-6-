class_name CamRig
extends Node3D
## Third-person / vehicle / cockpit / cinematic camera with collision against the world.
## Touch drag (Controls.look) orbits; while moving the camera eases back behind the target.

enum Mode { FOOT, VEHICLE, VEHICLE_FAR, COCKPIT, CINEMATIC, ORBIT, FREE }   # FREE: placed by the map / photo mode

var camera: Camera3D
var target: Node3D
var mode := Mode.FOOT
var yaw := 0.0
var pitch := -0.18
var dist := 3.4
var height := 1.55
var shoulder := 0.35
var fov_base := 64.0
var exclude: Array[RID] = []
var shake := 0.0
var cine_from := Transform3D()
var cine_to := Transform3D()
var cine_t := 0.0
var cine_len := 1.0
var orbit_center := Vector3.ZERO
var orbit_radius := 260.0
var orbit_height := 140.0
var orbit_look_h := 40.0
var _hidden: Node3D = null       # character model hidden while the camera is inside it
var orbit_shift := 0.0      # radians: turns the view right so the subject sits left of a side menu
var indoor := false          # inside an interior: no water / terrain floor clamp
var _cur_dist := 3.4
var _cur_h := 1.55
var _idle_look := 0.0
var _pos := Vector3.ZERO
var _vel_dir := Vector3.FORWARD
var _speed := 0.0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera = Camera3D.new()
	camera.far = 12000.0
	camera.near = 0.1
	camera.fov = fov_base
	add_child(camera)
	camera.make_current()


func set_mode(m: int) -> void:
	mode = m
	orbit_shift = 0.0
	_hide_target(false)
	match m:
		Mode.FOOT:
			dist = 3.4
			height = 1.55
			shoulder = 0.35
		Mode.VEHICLE:
			dist = 6.8
			height = 2.1
			shoulder = 0.0
		Mode.VEHICLE_FAR:
			dist = 10.5
			height = 3.0
			shoulder = 0.0
		Mode.COCKPIT:
			dist = 0.0
	if m == Mode.VEHICLE or m == Mode.VEHICLE_FAR:
		pitch = -0.12


## Walking on or off a boat: a high camera looking down on the deck, above the cabin roof and the
## flybridge (the camera does not collide with vehicles, so it must stay clear of them).
func board_view() -> void:
	mode = Mode.FOOT
	_hide_target(false)
	dist = 6.0
	height = 3.0
	shoulder = 0.0
	pitch = minf(pitch, -0.42)


func cinematic(from: Transform3D, to: Transform3D, seconds: float) -> void:
	mode = Mode.CINEMATIC
	_hide_target(false)
	cine_from = from
	cine_to = to
	cine_t = 0.0
	cine_len = maxf(0.01, seconds)


func _process(dt: float) -> void:
	if camera == null:
		return
	var l := Controls.take_look() * Settings.cam_sensitivity
	if mode != Mode.FOOT and _hidden != null:
		_hide_target(false)
	match mode:
		Mode.FREE:
			return
		Mode.CINEMATIC:
			cine_t = minf(cine_t + dt, cine_len)
			var k := smoothstep(0.0, 1.0, cine_t / cine_len)
			camera.global_transform = cine_from.interpolate_with(cine_to, k)
			return
		Mode.ORBIT:
			yaw += dt * 0.04
			var p := orbit_center + Vector3(sin(yaw) * orbit_radius, orbit_height, cos(yaw) * orbit_radius)
			camera.global_position = p
			camera.look_at(orbit_center + Vector3(0, orbit_look_h, 0), Vector3.UP)
			if orbit_shift != 0.0:
				camera.rotate_object_local(Vector3.UP, -orbit_shift)
			return
	if target == null:
		return
	var tgt_xf := target.get_global_transform_interpolated()
	var focus := tgt_xf.origin
	yaw -= l.x * 0.0045
	pitch = clampf(pitch - l.y * 0.0035 * (-1.0 if Settings.invert_y else 1.0), -1.25, 0.75)
	if l.length() > 0.5:
		_idle_look = 1.6
	_idle_look = maxf(0.0, _idle_look - dt)
	var vel := Vector3.ZERO
	if target is CharacterBody3D or target is RigidBody3D or target is VehicleBody3D:
		vel = target.get("velocity") if target is CharacterBody3D else target.get("linear_velocity")
	var hv := Vector3(vel.x, 0, vel.z)
	_speed = lerpf(_speed, hv.length(), minf(1.0, dt * 3.0))
	if hv.length() > 1.0:
		_vel_dir = hv.normalized()
	if mode == Mode.COCKPIT:
		var b := tgt_xf.basis
		var eye: Vector3 = target.get("cockpit_eye") if target.get("cockpit_eye") != null else Vector3(0.35, 1.15, -0.2)
		camera.global_position = tgt_xf * eye
		var look_yaw := clampf(yaw, -1.4, 1.4) if _idle_look > 0.0 else 0.0
		yaw = lerpf(yaw, 0.0, minf(1.0, dt * 1.5)) if _idle_look <= 0.0 else yaw
		camera.global_basis = b * Basis(Vector3.UP, look_yaw) * Basis(Vector3.RIGHT, clampf(pitch * 0.5 - 0.1, -0.5, 0.25))
		camera.fov = lerpf(camera.fov, fov_base + 9.0, minf(1.0, dt * 3.0))
		return
	# auto-follow behind the direction of travel
	var follow := Settings.auto_center_cam and _idle_look <= 0.0
	if mode != Mode.FOOT:
		var fwd := -tgt_xf.basis.z
		if _speed > 2.0 and fwd.dot(_vel_dir) < -0.3:
			fwd = _vel_dir   # reversing: keep looking the way we move
		var want := atan2(-fwd.x, -fwd.z)
		var want_p := -0.12
		var av := target as Vehicle
		if av != null and av.is_aircraft():
			# flying: the chase view follows the nose up and down too
			want_p = -0.2
			if av.kind == VehicleSpecs.Body.PLANE and av.agl > 3.0:
				want_p = -0.1 + clampf(asin(clampf(fwd.y, -1.0, 1.0)), -0.9, 0.9) * 0.85
			fwd = Vector3(fwd.x, 0.0, fwd.z)
			if fwd.length_squared() < 0.01:
				fwd = _vel_dir
			want = atan2(-fwd.x, -fwd.z)
		if follow:
			yaw = lerp_angle(yaw, want, minf(1.0, dt * (1.2 + _speed * 0.08)))
			pitch = lerpf(pitch, want_p, minf(1.0, dt * 1.5))
	elif follow and _speed > 1.0:
		var want2 := atan2(-_vel_dir.x, -_vel_dir.z)
		yaw = lerp_angle(yaw, want2, minf(1.0, dt * 0.6 * clampf(_speed / 4.0, 0.0, 1.0)))
	var d := dist + (minf(_speed, 40.0) * 0.05 if mode != Mode.FOOT else 0.0)
	_cur_h = lerpf(_cur_h, height, minf(1.0, dt * 3.0))
	var head := focus + Vector3(0, _cur_h, 0)
	var rot := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var right := rot.x
	var space := get_world_3d().direct_space_state
	# keep the over-the-shoulder pivot out of walls (tight rooms, alleys)
	var sh := shoulder
	if absf(sh) > 0.01:
		var q0 := PhysicsRayQueryParameters3D.create(head, head + right * (sh + signf(sh) * 0.3), 1 | 16)
		q0.exclude = exclude
		var h0 := space.intersect_ray(q0)
		if h0:
			sh = signf(sh) * maxf(0.0, head.distance_to(h0["position"]) - 0.3)
	var pivot := head + right * sh
	var want_pos := pivot + rot.z * d
	# collision
	var q := PhysicsRayQueryParameters3D.create(pivot, want_pos + rot.z * 0.3, 1 | 16)
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	var cd := d
	if hit:
		cd = maxf(0.35, pivot.distance_to(hit["position"]) - 0.3)
	_cur_dist = cd if cd < _cur_dist else lerpf(_cur_dist, cd, minf(1.0, dt * 4.0))
	var pos := pivot + rot.z * _cur_dist
	# never below the water / terrain surface
	if not indoor:
		pos.y = maxf(pos.y, 0.35)
	if shake > 0.0:
		pos += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake * 0.08
		shake = maxf(0.0, shake - dt * 2.0)
	camera.global_position = pos
	camera.global_basis = rot
	# hide the character when a wall pushes the camera into their head
	_hide_target(mode == Mode.FOOT and _cur_dist < 0.75)
	var fov_t := fov_base + (clampf((_speed - 8.0) * 0.35, 0.0, 12.0) if mode != Mode.FOOT else 0.0)
	camera.fov = lerpf(camera.fov, fov_t, minf(1.0, dt * 2.0))


func _hide_target(on: bool) -> void:
	var m: Node3D = null
	if on and target != null:
		var v: Variant = target.get("model")
		if v is Node3D:
			m = v
	if m == _hidden:
		return
	if _hidden != null and is_instance_valid(_hidden):
		_hidden.visible = true
	_hidden = m
	if m != null:
		m.visible = false
