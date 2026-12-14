extends Node3D
## Game root. Boot: city generation (worker thread) -> far LOD (worker pool) -> environment.
## Then menu / loading / play. Debug arguments after "--":
##   shot=x,y,z,yaw,pitch,hour[,weather]   fixed-camera screenshots (y < -500: ground relative)
##   play[=seconds]                       start a game directly, optional scripted walk test
##   out=dir                              screenshot folder

signal world_ready

enum Phase { BOOT, FAR, MENU, LOADING, PLAY }

var city: CityData
var cb: ChunkBuilder
var streamer: WorldStreamer
var wenv: WorldEnv
var cam: CamRig
var player: Player
var hud: Hud
var vehicles: VehicleManager
var phase := Phase.BOOT
var boot_progress := 0.0
var boot_text := ""
var _boot_task := -1
var _shots: Array = []
var _shot_i := 0
var _shot_wait := 0
var _out_dir := "user://shots"
var _t0 := 0
var _spawn := Vector3.ZERO
var _spawn_yaw := 0.0
var _autoplay := -1.0
var _auto_t := 0.0
var _auto_shots := 0
var _load_wait := 0
var _veh_task := -1
var _drive_test := false
var _test_veh := ""
var _test_log_t := 0.0


func _ready() -> void:
	_t0 = Time.get_ticks_msec()
	Game.main = self
	for a in OS.get_cmdline_user_args():
		if a.begins_with("shot="):
			_shots.append(a.substr(5).split(","))
		elif a.begins_with("out="):
			_out_dir = a.substr(4)
		elif a.begins_with("tm="):
			set_meta("tm", int(a.substr(3)))
		elif a.begins_with("play"):
			_autoplay = float(a.substr(5)) if a.length() > 5 else 0.0
		elif a == "fps":
			Settings.show_fps = true
		elif a == "drive":
			_drive_test = true
		elif a.begins_with("veh="):
			_test_veh = a.substr(4)
	Mats.init()
	cam = CamRig.new()
	add_child(cam)
	cam.mode = CamRig.Mode.ORBIT
	streamer = WorldStreamer.new()
	add_child(streamer)
	wenv = WorldEnv.new()
	add_child(wenv)
	wenv.camera = cam.camera
	Game.wenv = wenv
	Game.streamer = streamer
	boot_text = "Generating Solmare Bay"
	_boot_task = WorkerThreadPool.add_task(_gen_city, true, "city")
	Settings.changed.connect(_apply_quality)


func _gen_city() -> void:
	var c := CityData.new()
	c.generate(1977)
	var b := ChunkBuilder.new(c)
	city = c
	cb = b


func _apply_quality() -> void:
	if streamer == null or cb == null:
		return
	var q := Settings.q()
	cb.density = q["veg"]
	cb.detail = Settings.preset
	streamer.set_streaming_quality(q["near"], q["phys"], q["jobs"], q["far"], true)
	wenv.apply_quality(Settings.preset)


func _process(_delta: float) -> void:
	match phase:
		Phase.BOOT:
			boot_progress = 0.1
			if WorkerThreadPool.is_task_completed(_boot_task):
				WorkerThreadPool.wait_for_task_completion(_boot_task)
				Game.city = city
				streamer.setup(city, cb)
				wenv.setup(city)
				if has_meta("tm"):
					wenv.env.tonemap_mode = get_meta("tm")
				_apply_quality()
				streamer.build_far_async()
				boot_text = "Building the skyline"
				phase = Phase.FAR
				printerr("city ready ms ", Time.get_ticks_msec() - _t0)
		Phase.FAR:
			boot_progress = 0.3 + 0.7 * streamer.far_progress_ratio()
			if streamer.far_ready:
				printerr("far ready ms ", Time.get_ticks_msec() - _t0)
				world_ready.emit()
				if not _shots.is_empty():
					cam.mode = CamRig.Mode.CINEMATIC
					phase = Phase.MENU
				else:
					start_game()
		Phase.MENU:
			if not _shots.is_empty():
				_shot_step()
			else:
				cam.orbit_center = Vector3(0, 0, 0)
				streamer.focus = cam.camera.global_position
		Phase.LOADING:
			_load_wait += 1
			var prog := streamer.preload_progress(_spawn)
			boot_progress = prog
			var veh_ok := _veh_task < 0 or WorkerThreadPool.is_group_task_completed(_veh_task)
			if prog >= 1.0 and _load_wait > 3 and veh_ok:
				if _veh_task >= 0:
					WorkerThreadPool.wait_for_group_task_completion(_veh_task)
					_veh_task = -1
					printerr("vehicle models ready ms ", Time.get_ticks_msec() - _t0)
				_place_player()
				phase = Phase.PLAY
				printerr("play ms ", Time.get_ticks_msec() - _t0)
		Phase.PLAY:
			streamer.focus = player.global_position
			streamer.focus_vel = player.velocity
			if _autoplay >= 0.0:
				_auto_test(_delta)


func start_game() -> void:
	_find_spawn()
	if player == null:
		player = Player.new()
		player.city = city
		add_child(player)
		player.cam = cam
		Game.player = player
		var exl: Array[RID] = [player.get_rid()]
		cam.exclude = exl
	player.visible = false
	player.state = Player.St.SCRIPTED
	if vehicles == null:
		vehicles = VehicleManager.new()
		vehicles.name = "Vehicles"
		add_child(vehicles)
	if hud == null:
		hud = Hud.new()
		add_child(hud)
	streamer.focus = _spawn
	_load_wait = 0
	# vehicle meshes are generated on the worker pool behind the loading screen
	_veh_task = VehicleMesh.prewarm(Array(VehicleSpecs.ids()))
	phase = Phase.LOADING


func _find_spawn() -> void:
	var id: int = city.specials.get("prop_westbrook_apt", -1)
	if id >= 0:
		var bd = city.buildings[id]
		var dd: Vector3 = bd.door_dir
		_spawn = bd.door + dd.normalized() * 2.2
		_spawn_yaw = atan2(dd.x, dd.z)
	else:
		_spawn = Vector3(0, CityData.BASE_H + 0.5, 0)


func _place_player() -> void:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(_spawn + Vector3(0, 30, 0), _spawn - Vector3(0, 30, 0), 1)
	var hit := space.intersect_ray(q)
	var p := _spawn
	if hit:
		p = hit["position"] + Vector3(0, 0.05, 0)
	player.teleport(p, _spawn_yaw)
	player.visible = true
	player.state = Player.St.GROUND
	cam.target = player
	cam.set_mode(CamRig.Mode.FOOT)
	cam.yaw = _spawn_yaw + PI
	Controls.context = "foot"
	_spawn_demo_vehicles()


## Starter vehicles parked along the kerb near the spawn point, plus a boat at the marina.
func _spawn_demo_vehicles() -> void:
	var ids := ["velo", "vantor", "terra", "vela", "police", "pico", "kestrel", "ridge", "cab"]
	if _test_veh != "" and _test_veh != "marlin":
		ids.erase(_test_veh)
		ids.insert(0, _test_veh)
	var spots := curb_spots(player.global_position, ids.size(), 7.2)
	for i in mini(ids.size(), spots.size()):
		var sp: Array = spots[i]
		var id: String = ids[i]
		vehicles.spawn(id, sp[0], sp[1])
	var mp := Vector3(880, 0, 905)
	for k in 24:
		var a := k * 0.9
		var q := mp + Vector3(cos(a), 0, sin(a)) * (6.0 + k * 2.0)
		if city.height_at(q.x, q.z) < -2.5:
			var b := vehicles.spawn("marlin", Vector3(q.x, 0.2, q.z), a)
			b.persistent = true
			if _test_veh == "marlin":
				player.teleport(b.global_position + Vector3(0, 1.0, 0))
				streamer.focus = b.global_position
				player.enter_vehicle(b, 0, true)
			break


## Parking positions along the kerb of the road nearest to `p`: [[pos, yaw], ...], the first
## one closest to `p`, then alternating either way along the street.
func curb_spots(p: Vector3, count: int, gap := 7.0) -> Array:
	var best_e := -1
	var best_d := 1e9
	var best_s := 0.0
	for e in city.edge_pts.size():
		var cls: int = city.edge_cls[e]
		if cls == CityStyle.RC.HIGHWAY or cls == CityStyle.RC.TUNNEL or cls == CityStyle.RC.BRIDGE:
			continue
		var pts: PackedVector3Array = city.edge_pts[e]
		var acc := 0.0
		for i in pts.size() - 1:
			var a := pts[i]
			var ab := pts[i + 1] - a
			ab.y = 0.0
			var l2 := ab.length_squared()
			if l2 < 0.01:
				continue
			var t := clampf(Vector2(p.x - a.x, p.z - a.z).dot(Vector2(ab.x, ab.z)) / l2, 0.0, 1.0)
			var d := Vector2(a.x + ab.x * t - p.x, a.z + ab.z * t - p.z).length()
			if d < best_d:
				best_d = d
				best_e = e
				best_s = acc + sqrt(l2) * t
			acc += sqrt(l2)
	var out: Array = []
	if best_e < 0:
		return out
	var pts2: PackedVector3Array = city.edge_pts[best_e]
	var cls2: int = city.edge_cls[best_e]
	var total := 0.0
	for i in pts2.size() - 1:
		total += Vector2(pts2[i + 1].x - pts2[i].x, pts2[i + 1].z - pts2[i].z).length()
	var off := CityStyle.road_half_width(cls2) - 1.2
	for k in count * 3:
		if out.size() >= count:
			break
		var step := (k + 1) / 2
		var s := best_s + gap * step * (1.0 if k % 2 == 0 else -1.0)
		if k == 0:
			s = best_s
		if s < 14.0 or s > total - 14.0:
			continue
		# point + direction at arc length s
		var acc2 := 0.0
		for i in pts2.size() - 1:
			var a2 := pts2[i]
			var b2 := pts2[i + 1]
			var sl := Vector2(b2.x - a2.x, b2.z - a2.z).length()
			if acc2 + sl >= s or i == pts2.size() - 2:
				var t2 := clampf((s - acc2) / maxf(sl, 0.01), 0.0, 1.0)
				var c := a2.lerp(b2, t2)
				var dir := Vector3(b2.x - a2.x, 0, b2.z - a2.z).normalized()
				var right := Vector3(-dir.z, 0, dir.x)
				var sd := 1.0 if (p - c).dot(right) >= 0.0 else -1.0
				var pos := c + right * off * sd
				var f := dir * sd
				out.append([pos, atan2(-f.x, -f.z)])
				break
			acc2 += sl
	return out


## Scripted input for automated play tests: walk, turn, sprint, jump; screenshots along the way.
func _auto_test(dt: float) -> void:
	if _drive_test:
		_auto_drive(dt)
		return
	_auto_t += dt
	var t := _auto_t
	var mv := Vector2.ZERO
	if t > 1.0 and t < 4.0:
		mv = Vector2(0, 0.4)
	elif t >= 4.0 and t < 7.0:
		mv = Vector2(0, 1.0)
	elif t >= 7.0 and t < 10.0:
		mv = Vector2(0.7, 0.7)
		Controls.press("sprint")
	elif t >= 10.0:
		Controls.release("sprint")
	if absf(t - 8.5) < dt * 0.6:
		Controls.press("jump")
		Controls.release("jump")
	Controls.touch_move = mv
	var marks := [2.5, 5.5, 8.6, 11.0]
	if _auto_shots < marks.size() and t >= marks[_auto_shots]:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/play_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path, " pos ", player.global_position, " state ", player.state, " vel ", player.velocity, " anim ", player.model.anim.current_animation, " floor ", player.is_on_floor())
		_auto_shots += 1
	if _autoplay > 0.0 and t > _autoplay:
		printerr("autoplay done")
		get_tree().quit()


func _shot_step() -> void:
	if _shot_i >= _shots.size():
		printerr("shots done")
		get_tree().quit()
		return
	var s: PackedStringArray = _shots[_shot_i]
	var p := Vector3(float(s[0]), float(s[1]), float(s[2]))
	if p.y < -500.0:
		p.y = maxf(city.height_at(p.x, p.z), 0.0) + p.y + 1000.0
	if _shot_wait == 0:
		var xf := Transform3D(Basis.from_euler(Vector3(deg_to_rad(float(s[4])), deg_to_rad(float(s[3])), 0.0)), p)
		cam.cinematic(xf, xf, 0.01)
		if s.size() > 5:
			wenv.set_time(float(s[5]))
		if s.size() > 6:
			wenv.set_weather(int(s[6]), true)
		wenv.clock_running = false
		streamer.focus = p
	_shot_wait += 1
	var prog := streamer.preload_progress(p)
	if prog >= 1.0 and _shot_wait > 40:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var img := get_viewport().get_texture().get_image()
		var path := "%s/shot_%02d.png" % [_out_dir, _shot_i]
		img.save_png(path)
		printerr("saved ", path, " after ", _shot_wait, " frames, chunks ", streamer.loaded_chunk_count())
		_shot_i += 1
		_shot_wait = 0


## Scripted driving test: enter the nearest car, accelerate, corner, brake, reverse, exit.
var _ev := {}


func _once(key: String, at: float) -> bool:
	if _auto_t >= at and not _ev.has(key):
		_ev[key] = true
		return true
	return false


func _tap(action: String) -> void:
	Controls.press(action)
	get_tree().create_timer(0.05).timeout.connect(Controls.release.bind(action))


func _auto_drive(dt: float) -> void:
	_auto_t += dt
	var t := _auto_t
	var v: Vehicle = player.vehicle
	Controls.touch_throttle = 0.0
	Controls.touch_brake = 0.0
	Controls.touch_steer = 0.0
	if player.vehicle == null and _once("enter", 1.0):
		_tap("enter")
	if v and not _ev.has("lane"):
		# lane target: 3 m to the left of where the car was parked, same heading
		var f0 := -v.global_basis.z
		_ev["lane"] = [v.global_position + Vector3(f0.z, 0, -f0.x) * 3.0, Vector3(f0.x, 0, f0.z).normalized()]
	if v and _ev.has("lane") and t > 3.6 and t < 10.0:
		var lane: Array = _ev["lane"]
		var lp: Vector3 = lane[0]
		var ld: Vector3 = lane[1]
		var rgt := Vector3(-ld.z, 0, ld.x)
		var e := (v.global_position - lp).dot(rgt)
		var fwd := -v.global_basis.z
		var g := 1.0 if v.kind == VehicleSpecs.Body.CAR else 0.4
		Controls.touch_steer = clampf(-(0.35 * e + 2.5 * fwd.dot(rgt)) * g, -1.0, 1.0)
		Controls.touch_throttle = 0.6 if t < 4.6 else 1.0
	elif t >= 10.0 and t < 12.0:
		Controls.touch_throttle = 0.4
		Controls.touch_steer = 0.6
	elif t >= 12.0 and t < 14.5:
		Controls.touch_brake = 1.0
	elif t >= 14.5 and t < 16.5:
		Controls.touch_brake = 1.0
		Controls.touch_steer = -0.5
	if _once("cam1", 6.0) or _once("cam2", 7.5) or _once("cam3", 9.0):
		_tap("camera")
	if _once("exit", 17.0):
		_tap("enter")
	_test_log_t -= dt
	if _test_log_t <= 0.0:
		_test_log_t = 0.5
		if v:
			printerr("t %.1f veh %s pos %s speed %.1f km/h gear %d rpm %.0f hp %.0f steer %.2f skid %.2f ground %s" % [t, v.vid, v.global_position, v.speed_kmh(), v.gear, v.rpm, v.health, v.steer_angle, v.skid, not v.airborne])
		else:
			printerr("t %.1f on foot pos %s state %d" % [t, player.global_position, player.state])
	var marks := [2.2, 3.4, 5.5, 7.5, 9.0, 11.5, 14.0, 16.5, 18.2, 19.5]
	if _auto_shots < marks.size() and t >= marks[_auto_shots]:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/drive_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path)
		_auto_shots += 1
	if t > 20.0:
		printerr("drive test done")
		get_tree().quit()
