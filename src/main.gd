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
			if prog >= 1.0 and _load_wait > 3:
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
		cam.exclude = [player.get_rid()]
	player.visible = false
	player.state = Player.St.SCRIPTED
	if hud == null:
		hud = Hud.new()
		add_child(hud)
	streamer.focus = _spawn
	_load_wait = 0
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


## Scripted input for automated play tests: walk, turn, sprint, jump; screenshots along the way.
func _auto_test(dt: float) -> void:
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
