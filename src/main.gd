extends Node3D
## Game root. Boot: city generation (worker thread) -> far LOD (worker pool) -> environment.
## Then menu / loading / play. Debug arguments after "--":
##   shot=x,y,z,yaw,pitch,hour[,weather]   fixed-camera screenshots (y < -500: ground relative)
##   play[=seconds]                       start a game directly, optional scripted walk test
##   drive [rev] veh=id weather=n         scripted driving test (rev: revs against the brakes);
##                                        a boat id starts on its berth's pier and boards it first
##   boardtest | wake [offshore]          boats: walk on and off again | wake and spray film
##   fly [runway] veh=vireo|linnet|corsa  aircraft: board on the apron (or on the runway), take off,
##                                        fly a circuit, come back down
##   view veh=id                          turntable screenshots of a vehicle model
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
var _ai_task := -1
var _graph: RoadGraph
var _looks: Array[Dictionary] = []
var _spots: Array = []
var traffic: Traffic
var _no_traffic := false
var _traffic_test := false
var _peds_test := false
var _tt_corner := Vector3.ZERO
var _tt_car: Vehicle
var _no_peds := false
var peds: Peds
var police: Police
var _cop_looks: Array[Dictionary] = []
var _police_test := false
var _pt_path := PackedVector3Array()
var _hcam: Camera3D
var _pt_i := 0
var _tt_node := -1
var _tt_log := 0.0
var _drive_test := false
var interiors: InteriorManager
var garage: Garage
var marina: Marina
var airfield: Airfield
var map: MapData
var gps: Gps
var services: Services
var jobs: Jobs
var _ui_steps: Array = []
var _interior_test := ""
var _menu_test := ""
var _continue := false
var front: FrontEnd = null      # intro, loading and title screens (normal launches only)
var _force_new := false
var _test_veh := ""
var _test_log_t := 0.0
var _test_at := Vector3.INF


func get_jobs() -> Array:
	return jobs.list() if jobs != null else []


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
		elif a == "notraffic":
			_no_traffic = true
		elif a == "traffic":
			_traffic_test = true
		elif a == "peds":
			_peds_test = true
		elif a == "nopeds":
			_no_peds = true
		elif a == "police":
			_police_test = true
		elif a == "drive":
			_drive_test = true
		elif a.begins_with("veh="):
			_test_veh = a.substr(4)
		elif a.begins_with("interior="):
			_interior_test = a.substr(9)
		elif a.begins_with("menu="):
			_menu_test = a.substr(5)
		elif a == "continue":
			_continue = true
		elif a.begins_with("cash="):
			set_meta("test_cash", int(a.substr(5)))
		elif a.begins_with("ui="):
			_ui_steps = Array(a.substr(3).split(","))
		elif a.begins_with("lang="):
			Lang.set_language(a.substr(5))   # tests only: not saved to the settings file
		elif a.begins_with("weather="):
			set_meta("test_weather", int(a.substr(8)))
		elif a.begins_with("bolt="):
			set_meta("test_bolt", float(a.substr(5)))
		elif a.begins_with("hour="):
			set_meta("test_hour", float(a.substr(5)))
		elif a.begins_with("at="):
			var v := a.substr(3).split(",")   # tests: spawn at x,z[,yaw degrees]
			_test_at = Vector3(float(v[0]), float(v[2]) if v.size() > 2 else 0.0, float(v[1]))
	if _args_has("rec"):
		# tests: record what the game plays (the dummy audio driver still mixes) to audio.wav
		var rec := AudioEffectRecord.new()
		rec.format = AudioStreamWAV.FORMAT_16_BITS
		AudioServer.add_bus_effect(0, rec)
		rec.set_recording_active(true)
		set_meta("rec", rec)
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
	if OS.get_cmdline_user_args().is_empty():
		front = FrontEnd.new()
		front.main = self
		add_child(front)
		front.start_requested.connect(_on_front_start)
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


func _on_front_start(new_game: bool) -> void:
	_force_new = new_game
	if new_game:
		wenv.set_time(9.0)
	start_game()


func _process(_delta: float) -> void:
	if front != null and phase != Phase.PLAY and phase != Phase.MENU:
		front.progress = boot_progress
		front.stage = boot_text
	match phase:
		Phase.BOOT:
			boot_progress = 0.1
			# setting the world up blocks the main thread for a moment: not during the studio intro
			if front != null and front.intro_playing():
				return
			if WorkerThreadPool.is_task_completed(_boot_task):
				WorkerThreadPool.wait_for_task_completion(_boot_task)
				Game.city = city
				streamer.setup(city, cb)
				printerr("boot step streamer ms ", Time.get_ticks_msec() - _t0)
				wenv.setup(city)
				printerr("boot step wenv ms ", Time.get_ticks_msec() - _t0)
				if has_meta("tm"):
					wenv.env.tonemap_mode = get_meta("tm")
				_apply_quality()
				streamer.build_far_async()
				printerr("boot step far ms ", Time.get_ticks_msec() - _t0)
				map = MapData.new()
				map.name = "Map"
				add_child(map)
				map.build(city)
				printerr("boot step map ms ", Time.get_ticks_msec() - _t0)
				gps = Gps.new()
				add_child(gps)
				gps.setup(map)
				services = Services.new()
				add_child(services)
				services.setup(self)
				printerr("boot step services ms ", Time.get_ticks_msec() - _t0)
				jobs = Jobs.new()
				add_child(jobs)
				jobs.setup(self)
				printerr("boot step jobs ms ", Time.get_ticks_msec() - _t0)
				if _args_has("maptest"):
					var _saved := func() -> void:
						DirAccess.make_dir_recursive_absolute(_out_dir)
						map.tex.get_image().save_png(_out_dir + "/map.png")
						var longest := 0
						for P in city.edge_pts:
							longest = maxi(longest, P.size())
						printerr("map saved, places ", map.places.size(), " buildings ", city.buildings.size(), " nodes ", city.node_pos.size(), " edges ", city.edge_pts.size(), " longest edge pts ", longest)
					map.built.connect(_saved)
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
				elif front != null:
					phase = Phase.MENU
					wenv.set_time(17.4)
					front.show_title()
				else:
					start_game()
		Phase.MENU:
			if not _shots.is_empty():
				_shot_step()
			elif front == null:
				cam.orbit_center = Vector3(0, 0, 0)
				streamer.focus = cam.camera.global_position
		Phase.LOADING:
			_load_wait += 1
			var prog := streamer.preload_progress(_spawn)
			boot_progress = prog
			var veh_ok := _veh_task < 0 or WorkerThreadPool.is_group_task_completed(_veh_task)
			var ai_ok := _ai_task < 0 or WorkerThreadPool.is_task_completed(_ai_task)
			if prog >= 1.0 and _load_wait > 3 and veh_ok and ai_ok:
				if _veh_task >= 0:
					WorkerThreadPool.wait_for_group_task_completion(_veh_task)
					_veh_task = -1
					printerr("vehicle models ready ms ", Time.get_ticks_msec() - _t0)
				if _ai_task >= 0:
					WorkerThreadPool.wait_for_task_completion(_ai_task)
					_ai_task = -1
					printerr("road graph ready ms ", Time.get_ticks_msec() - _t0, " lanes ", _graph.pts.size(), " road ", _graph.n_road, " walk ", _graph.w_pos.size())
				_place_player()
				_start_ai()
				phase = Phase.PLAY
				if front != null:
					front.hide_all()
				printerr("play ms ", Time.get_ticks_msec() - _t0)
		Phase.PLAY:
			streamer.focus = player.global_position
			streamer.focus_vel = player.velocity
			if _autoplay >= 0.0:
				_auto_test(_delta)


func start_game() -> void:
	# a normal launch continues the latest save; test runs start fresh unless asked
	var slot := SaveSys.latest()
	var loaded := false
	if slot >= 0 and (_continue or _autoplay < 0.0) and not _force_new:
		loaded = SaveSys.load_game(slot)
	if not loaded:
		Game.reset_new_game()
		Game.owned_properties = ["prop_westbrook_apt"]
		Game.home_property = "prop_westbrook_apt"
		SaveSys.pending = {}
		set_meta("new_game", true)
	if has_meta("test_cash"):
		Game.cash = int(get_meta("test_cash"))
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
		if map.tex != null:
			hud.setup_overlays(map, gps, services)
		else:
			map.built.connect(func() -> void: hud.setup_overlays(map, gps, services), CONNECT_ONE_SHOT)
		if not _ui_steps.is_empty():
			var ut := UiTest.new()
			ut.steps = _ui_steps
			ut.out_dir = _out_dir
			add_child(ut)
	streamer.focus = _spawn
	_load_wait = 0
	# vehicle meshes are generated on the worker pool behind the loading screen
	_veh_task = VehicleMesh.prewarm(Array(VehicleSpecs.ids()))
	if _graph == null and _ai_task < 0:
		_looks = Traffic.make_looks(14)
		_cop_looks = Police.make_looks()
		CharModel.material()
		var cb := streamer.cb
		_ai_task = WorkerThreadPool.add_task(func() -> void:
			var t0 := Time.get_ticks_msec()
			var g := RoadGraph.new()
			g.build(city, cb)
			var t1 := Time.get_ticks_msec()
			_spots = Traffic.park_spots(city)
			var t2 := Time.get_ticks_msec()
			Traffic.prebake(_looks)
			Police.prebake(_cop_looks)
			var t3 := Time.get_ticks_msec()
			Crowd.build_anim()
			for lk in _looks:
				Crowd.mesh_for(lk)
			printerr("ai build: graph %d ms, spots %d ms (%d), drivers %d ms, crowd %d ms" % [t1 - t0, t2 - t1, _spots.size(), t3 - t2, Time.get_ticks_msec() - t3])
			_graph = g, false, "road graph")
	boot_text = "Streaming the city around you"
	boot_progress = 0.0
	phase = Phase.LOADING


func _find_spawn() -> void:
	if _test_at != Vector3.INF:
		_spawn = Vector3(_test_at.x, city.height_at(_test_at.x, _test_at.z) + 1.0, _test_at.z)
		_spawn_yaw = deg_to_rad(_test_at.y)
		return
	if SaveSys.pending.has("pos"):
		_spawn = SaveSys.pending["pos"]
		_spawn_yaw = float(SaveSys.pending.get("yaw", 0.0)) + PI
		return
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
	if interiors == null:
		garage = Garage.new()
		add_child(garage)
		marina = Marina.new()
		add_child(marina)
		marina.setup(city)
		airfield = Airfield.new()
		add_child(airfield)
		airfield.setup(city)
		interiors = InteriorManager.new()
		add_child(interiors)
		interiors.setup(self)
	if not SaveSys.pending.is_empty():
		var w := SaveSys.pending
		wenv.hours = float(w.get("hours", 9.0))
		wenv.day = int(w.get("day", 1))
		wenv.set_weather(int(w.get("weather", 0)), true)
		player.health = float(w.get("health", 100.0))
		SaveSys.pending = {}
	elif has_meta("new_game"):
		remove_meta("new_game")
		# the starting car, parked at the kerb near home
		var sp := curb_spots(player.global_position, 3, 7.2)
		if sp.size() > 2:
			garage.add_vehicle("pico", Color(0.62, 0.63, 0.65), sp[2][0], sp[2][1])
		Game.add_message("dani", "Heard you're back in Solmare! Drinks at the Marina Café this week? First round is on you.")
		Game.add_message("ines", "Welcome home, mijo. The keys are under the mat and there's food in the fridge. Call me when you've settled in.")
	if _autoplay >= 0.0 or _test_veh != "":
		_spawn_demo_vehicles()
	if Settings.weather_mode > 0:
		wenv.apply_weather_mode(Settings.weather_mode, true)
	if has_meta("test_weather"):
		wenv.set_weather(int(get_meta("test_weather")), true)
		wenv.weather_locked = true
	if has_meta("test_hour"):
		wenv.set_time(float(get_meta("test_hour")))


func _start_ai() -> void:
	if traffic == null and _graph != null and not _no_traffic:
		traffic = Traffic.new()
		traffic.cop_looks = _cop_looks
		add_child(traffic)
		traffic.setup(_graph, _looks, _spots)
	if peds == null and _graph != null and not _no_peds:
		peds = Peds.new()
		add_child(peds)
		peds.setup(_graph, city, _looks)
	if police == null and _graph != null:
		police = Police.new()
		add_child(police)
		police.setup(_graph, city, _cop_looks)


## Starter vehicles parked along the kerb near the spawn point, plus a boat at the marina.
func _spawn_demo_vehicles() -> void:
	var ids := ["velo", "vantor", "terra", "police", "pico", "kestrel", "ridge", "cab"]
	if _test_veh != "" and VehicleSpecs.is_aircraft(_test_veh):
		airfield.activate_now()
		var av := airfield.nearest(Airfield.CENTER, _test_veh)
		if av == null:
			av = vehicles.spawn(_test_veh, Vector3(1760, CityData.BASE_H + 0.2, 881), -PI * 0.5)
		if _args_has("runway"):
			# straight onto the runway threshold, facing down its length (south)
			av.place(Vector3(1864.0, CityData.BASE_H + 0.1, 625.0), PI)
		var ex := av.global_transform * av.seat_exit(0)
		var away := (ex - av.global_position)
		away.y = 0.0
		var stand := ex + away.normalized() * 2.0
		stand.y = CityData.BASE_H + 0.3
		player.teleport(stand, atan2(away.x, away.z))
		streamer.focus = stand
		return
	if _test_veh != "" and int(VehicleSpecs.get_spec(_test_veh)["body"]) != VehicleSpecs.Body.BOAT:
		ids.erase(_test_veh)
		ids.insert(0, _test_veh)
	var spots := curb_spots(player.global_position, ids.size(), 7.2)
	for i in mini(ids.size(), spots.size()):
		var sp: Array = spots[i]
		var id: String = ids[i]
		vehicles.spawn(id, sp[0], sp[1])
	if _test_veh != "" and int(VehicleSpecs.get_spec(_test_veh)["body"]) == VehicleSpecs.Body.BOAT:
		# boat tests: stand on the finger pier next to a moored boat of that model and board it
		marina.activate_now()
		var b := marina.nearest(Marina.CENTER, _test_veh)
		if _args_has("instant"):
			# straight onto the water off the pier head, already at the helm
			var bxf := marina.free_spot(_test_veh)
			var bv := vehicles.spawn(_test_veh, bxf.origin + Vector3(0, 0.3, 40.0), PI)
			player.enter_vehicle(bv, 0, true)
			streamer.focus = bv.global_position
			return
		if not b.is_empty():
			var stand: Vector3 = b["stand"]
			player.teleport(stand, PI * 0.5 if (b["pos"] as Vector3).x > Marina.WALK_X else -PI * 0.5)
			streamer.focus = stand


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
	for k in count * 6 + 4:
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
				if not _spot_taken(pos):
					out.append([pos, atan2(-f.x, -f.z)])
				break
			acc2 += sl
	return out


## A kerb spot already holds a car (a real vehicle, or a parked / passing traffic proxy).
func _spot_taken(p: Vector3) -> bool:
	if vehicles != null and not vehicles.near(p, 5.0).is_empty():
		return true
	return traffic != null and traffic.occupied(p, 4.6)


## Scripted input for automated play tests: walk, turn, sprint, jump; screenshots along the way.
var _probe := {}


## Test: walks the Alba Tunnel road from the south approach to the north portal, checking that
## there is ground under every step and that the player does not fall through.
func _tunnel_probe(dt: float) -> void:
	if _probe.is_empty():
		var pts := PackedVector3Array()
		for e in city.edge_cls.size():
			if city.edge_cls[e] == CityStyle.RC.TUNNEL:
				pts = city.edge_pts[e]
		_probe = {"z": (CityData.TUNNEL_Z_N + 8.0) if _args_has("north") else (CityData.TUNNEL_Z_S + 24.0), "t": 0.0, "pts": pts, "bad": 0}
	_probe["t"] = float(_probe["t"]) + dt
	var z: float = _probe["z"]
	if float(_probe["t"]) < 1.2:
		return
	if not _probe.has("y"):
		# road height here: the approach / tunnel edges
		var y := city.surface_y(CityData.TUNNEL_X, z)
		var pts: PackedVector3Array = _probe["pts"]
		if z <= CityData.TUNNEL_Z_S and z >= CityData.TUNNEL_Z_N and pts.size() > 1:
			var k := clampf((CityData.TUNNEL_Z_S - z) / (CityData.TUNNEL_Z_S - CityData.TUNNEL_Z_N), 0.0, 1.0)
			y = lerpf(pts[0].y, pts[pts.size() - 1].y, k)
		_probe["y"] = y
		player.teleport(Vector3(CityData.TUNNEL_X + 2.0, y + 1.2, z), PI)
		return
	if float(_probe["t"]) < 2.6 or (not streamer.physics_ready_at(Vector3(CityData.TUNNEL_X, 0, z)) and float(_probe["t"]) < 12.0):
		if not streamer.physics_ready_at(Vector3(CityData.TUNNEL_X, 0, z)):
			player.global_position = Vector3(CityData.TUNNEL_X + 2.0, float(_probe["y"]) + 1.2, z)
			player.velocity = Vector3.ZERO
		return
	if not _probe.has("settle"):
		# physics is there: put the player down once more and let them stand for a moment
		_probe["settle"] = true
		player.teleport(Vector3(CityData.TUNNEL_X + 2.0, float(_probe["y"]) + 1.2, z), PI)
		_probe["t"] = 2.0
		return
	_probe.erase("settle")
	var y0: float = _probe["y"]
	_probe.erase("y")
	var q := PhysicsRayQueryParameters3D.create(Vector3(CityData.TUNNEL_X + 2.0, y0 + 2.0, z), Vector3(CityData.TUNNEL_X + 2.0, y0 - 30.0, z), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var py := player.global_position.y
	var ok := hit and absf(float(hit["position"].y) - y0) < 1.5 and py > y0 - 1.0
	if not ok:
		_probe["bad"] = int(_probe["bad"]) + 1
	printerr("probe z %.0f road %.2f hm %.2f hit %s player %.2f %s" % [z, y0, city.height_at(CityData.TUNNEL_X + 2.0, z), str(hit["position"].y) if hit else "none", py, "OK" if ok else "FALL"])
	_probe["z"] = z - 4.0
	_probe["t"] = 0.0
	if z - 4.0 < CityData.TUNNEL_Z_N - 30.0:
		printerr("probe done, bad ", _probe["bad"])
		get_tree().quit()


func _auto_test(dt: float) -> void:
	if _args_has("tunnelprobe"):
		_tunnel_probe(dt)
		return
	if _drive_test:
		_auto_drive(dt)
		return
	if _traffic_test:
		_auto_traffic(dt)
		return
	if _peds_test:
		_auto_peds(dt)
		return
	if _police_test:
		_auto_police(dt)
		return
	if _interior_test != "":
		_auto_interior(dt)
		return
	if not _ui_steps.is_empty():
		return
	_auto_t += dt
	var t := _auto_t
	if has_meta("test_bolt") and t >= 5.45 and t - dt < 5.45:
		wenv.strike(float(get_meta("test_bolt")))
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


## Interior test: enter a building (by name, poi, property id or layout), look around, open an
## interaction menu, exit. "drive:<poi>" drives a car into a workshop instead.
func _auto_interior(dt: float) -> void:
	_auto_t += dt
	var t := _auto_t
	var key := _interior_test
	if _auto_shots == 0 and t > 1.0 and not has_meta("it_go"):
		set_meta("it_go", true)
		if key.begins_with("drive:"):
			var poi := key.substr(6)
			var b: CityData.Building = city.buildings[int(city.poi_list(poi)[0]["building"])]
			var p := b.door + b.door_dir * 5.0
			p.y = city.height_at(p.x, p.z) + 0.3
			var v := vehicles.spawn("velo", p, atan2(b.door_dir.x, b.door_dir.z))
			player.teleport(p + Vector3(2, 0, 0))
			player.enter_vehicle(v, 0, true)
			streamer.focus = p
			await get_tree().create_timer(0.6).timeout
			interiors._enter(b, true)
		elif not interiors.test_enter(key):
			printerr("interior test: nothing matches ", key)
	var marks := [3.0, 4.5, 7.0, 9.5, 12.5]
	if _auto_shots < marks.size() and t >= marks[_auto_shots] and not has_meta("it_busy"):
		set_meta("it_busy", true)
		match _auto_shots:
			0:
				pass
			1:
				if not key.begins_with("drive:"):
					cam.yaw += PI
					await get_tree().create_timer(0.5).timeout
			2:
				if _menu_test != "":
					if not interiors.test_action(_menu_test):
						printerr("interior test: no point ", _menu_test)
					await get_tree().create_timer(0.8).timeout
					if interiors.menu.visible and interiors.menu.items.size() > 3:
						interiors.menu.select(3)
						await get_tree().create_timer(0.6).timeout
			3:
				if interiors.menu.visible:
					interiors.menu.confirm()
					await get_tree().create_timer(0.3).timeout
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/int_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		if Lang.is_tr():
			UiTest.scan_text(get_tree().root)
		var it: Interior = interiors.current
		printerr("saved ", path, " pos ", player.global_position, " st ", player.state, " in ", it.title if it else "-", " layout ", it.layout if it else "-",
			" pts ", it.points.size() if it else 0, " npcs ", it.spots.size() if it else 0, " cash ", Game.cash, " bank ", Game.bank,
			" menu ", interiors.menu.visible, " ", interiors.menu.items.size(), " floor ", player.is_on_floor(), " cam ", cam.mode)
		_auto_shots += 1
		if _auto_shots == 4:
			if interiors.menu.visible:
				interiors.menu.close()
			await get_tree().create_timer(0.4).timeout
			while interiors.is_busy():
				await get_tree().create_timer(0.2).timeout
			interiors._exit()
		remove_meta("it_busy")
	if _autoplay > 0.0 and t > _autoplay:
		printerr("autoplay done")
		get_tree().quit()


## Police test. In a car (default): get three stars, flee along the streets for ~40 s (units,
## helicopter, roadblocks), then stop and wait for the arrest and the release at the station.
## With "foot": one star on foot, keep walking until officers catch up.
func _auto_police(dt: float) -> void:
	_auto_t += dt
	var t := _auto_t
	var foot := _args_has("foot")
	Controls.touch_throttle = 0.0
	Controls.touch_brake = 0.0
	Controls.touch_steer = 0.0
	Controls.touch_move = Vector2.ZERO
	if _once("setup", 0.5):
		if _args_has("night"):
			wenv.set_time(22.5)
		if not foot:
			# middle of a free inner lane of a long street near the player
			var l := -1
			var bd := 1e9
			for c in _graph.n_road:
				if _graph.idx[c] != 0 or _graph.length[c] < 70.0:
					continue
				var mid := _graph.point(c, _graph.length[c] * 0.5)
				var dd := mid.distance_to(player.global_position)
				if dd > 140.0 or dd > bd or not vehicles.near(mid, 12.0).is_empty():
					continue
				bd = dd
				l = c
			var s := _graph.length[l] * 0.5
			var k := _graph.seg_at(l, s)
			var q := _graph.pos_at(l, s, k)
			var d := _graph.dir_at(l, k)
			traffic.clear_area(q, 9.0)
			var v := vehicles.spawn_xf("velo", Transform3D(Basis.looking_at(d, Vector3.UP), q + Vector3(0, 0.05, 0)))
			v.freeze = false
			player.enter_vehicle(v, 0, true)
			var far := q + d * 700.0
			_pt_path = _graph.drive_path(q, d, far)
			_pt_i = 0
			printerr("police test: car at ", q, " path pts ", _pt_path.size())
	if _once("crime", 2.0):
		police.debug_wanted(1 if foot else 3)
		if _args_has("die"):
			player.damage(1000.0, "test")
		if _args_has("noarrest"):
			police.debug_no_arrest = true
	# side view of the player's car (seat placement checks)
	if _args_has("sidecam") and t > 1.0 and player.vehicle:
		if _hcam == null:
			_hcam = Camera3D.new()
			add_child(_hcam)
			_hcam.current = true
		var vx: Transform3D = player.vehicle.global_transform
		_hcam.global_position = vx * Vector3(-4.2, 1.6, -0.6)
		_hcam.look_at(vx * Vector3(0, 0.8, -0.6), Vector3.UP)
	# a chase camera on the helicopter, to see it at work
	if _args_has("helicam") and t > 6.0 and police.heli and is_instance_valid(police.heli):
		if _hcam == null:
			_hcam = Camera3D.new()
			_hcam.far = 900.0
			add_child(_hcam)
			_hcam.current = true
		var hp := police.heli.global_position
		var side := Vector3(cos(t * 0.15), 0, sin(t * 0.15))
		var want := hp + side * 16.0 + Vector3(0, -3.0, 0)
		_hcam.global_position = _hcam.global_position.lerp(want, minf(1.0, dt * 3.0)) if _hcam.global_position != Vector3.ZERO else want
		_hcam.look_at(hp.lerp(player.global_position, 0.08 if not _args_has("night") else 0.3), Vector3.UP)
	var v: Vehicle = player.vehicle
	if foot:
		# walk away from the first officer that shows up, slowly enough to be caught
		if t > 2.0 and t < 50.0 and player.state == Player.St.GROUND:
			Controls.touch_move = Vector2(0, 0.45 if t < 30.0 else 0.2)
	elif v and is_instance_valid(v) and player.state == Player.St.VEHICLE:
		if t > 2.5 and t < 42.0 and _pt_path.size() > 1:
			_pt_drive(v)
		elif t >= 42.0:
			Controls.touch_brake = 1.0 if v.fwd_speed > 0.5 else 0.0
	_tt_log -= dt
	if _tt_log <= 0.0:
		_tt_log = 1.0
		var where := "foot" if player.state != Player.St.VEHICLE else "car %.0f km/h hp %.0f" % [v.speed_kmh() if v else 0.0, v.health if v else 0.0]
		var ny := 0
		if traffic:
			for A in traffic.agents:
				if A.yielding and not A.dead:
					ny += 1
		printerr("t %.0f %s | %s | player %s %s hp %.0f st %d | fps %d traffic %.2f peds %.2f yield %d" % [t, police.status(), where, player.global_position.round(),
			"busy" if police.busy else "", player.health, player.state, Engine.get_frames_per_second(), traffic.perf_ms if traffic else 0.0, peds.perf_ms if peds else 0.0, ny])
	var marks := [4.0, 8.0, 12.0, 16.0, 20.0, 24.0, 28.0, 32.0, 36.0, 40.0, 44.0, 48.0, 52.0, 58.0, 64.0]
	if _auto_shots < marks.size() and t >= marks[_auto_shots]:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/police_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path)
		_auto_shots += 1
	if t > (_autoplay if _autoplay > 0.0 else 66.0):
		printerr("police test done")
		get_tree().quit()


## Test autopilot for the player's car along _pt_path (pure pursuit, speed for the bends).
func _pt_drive(v: Vehicle) -> void:
	var vp := v.global_position
	while _pt_i < _pt_path.size() - 2 and (_pt_path[_pt_i + 1].distance_to(vp) < 6.0 or (vp - _pt_path[_pt_i]).dot(_pt_path[_pt_i + 1] - _pt_path[_pt_i]) > (_pt_path[_pt_i + 1] - _pt_path[_pt_i]).length_squared()):
		_pt_i += 1
	var spd := v.fwd_speed
	var la := clampf(spd * 0.8, 7.0, 22.0)
	var tgt := _pt_path[mini(_pt_i + 1, _pt_path.size() - 1)]
	var acc := 0.0
	var j := _pt_i + 1
	var prev := vp
	while j < _pt_path.size():
		var sl := prev.distance_to(_pt_path[j])
		if acc + sl >= la:
			tgt = prev.lerp(_pt_path[j], (la - acc) / maxf(sl, 0.01))
			break
		acc += sl
		prev = _pt_path[j]
		tgt = prev
		j += 1
	var local := v.global_transform.affine_inverse() * tgt
	var alpha := atan2(local.x, -local.z)
	Controls.touch_steer = clampf(alpha * 2.2, -1.0, 1.0)
	var turn := 0.0
	for k in range(_pt_i + 1, mini(_pt_i + 8, _pt_path.size() - 1)):
		var a := (_pt_path[k] - _pt_path[k - 1]).normalized()
		var b := (_pt_path[k + 1] - _pt_path[k]).normalized()
		if _pt_path[k].distance_to(vp) < 45.0:
			turn = maxf(turn, a.angle_to(b))
	var vt := lerpf(30.0, 9.0, clampf(turn / 1.2, 0.0, 1.0))
	if spd < vt:
		Controls.touch_throttle = clampf((vt - spd) * 0.3 + 0.2, 0.0, 1.0)
	elif spd > vt + 2.0:
		Controls.touch_brake = clampf((spd - vt) * 0.15, 0.0, 1.0)


## Pedestrian test: camera at a street corner next to a signalised junction; logs and screenshots.
func _auto_peds(dt: float) -> void:
	_auto_t += dt
	var t := _auto_t
	if _tt_node < 0:
		var best := -1
		var bd := 1e9
		for n in city.node_pos.size():
			if city.node_signal[n] == 1 and city.node_grid[n] == 1:
				var d := city.node_pos[n].distance_to(player.global_position)
				if d < bd:
					bd = d
					best = n
		_tt_node = best
		var np := city.node_pos[best]
		var corner := _graph.w_pos[_graph.nearest_walk(np + Vector3(city.node_hx[best] + 1.5, 0, city.node_hz[best] + 1.5), 20.0)]
		_tt_corner = corner
		# the player only anchors the simulation here: hidden and without collision
		player.teleport(corner + Vector3(10, 0.3, 0), 0.0)
		player.visible = false
		player.set_collision_enabled(false)
		var wi := _graph.nearest_walk(corner, 1.0)
		var sw: Vector2 = _graph.w_sw[wi] if wi >= 0 else Vector2(3, 3)
		var cp := corner + Vector3(17.0, 1.75, sw.y * 0.5 - 0.35)
		var look := np + Vector3(0, 0.9, 0)
		if _args_has("high"):
			cp = corner + Vector3(16.0, 20.0, 22.0)
		var xf := Transform3D(Basis.looking_at(look - cp, Vector3.UP), cp)
		cam.cinematic(xf, xf, 0.01)
	_tt_log -= dt
	if _tt_log <= 0.0 and peds:
		_tt_log = 1.0
		var parts := PackedStringArray()
		for st in Peds.St.size():
			var c := peds.count_state(st)
			if c > 0:
				parts.append("%s %d" % [Peds.St.keys()[st], c])
		printerr("t %.0f peds %d [%s] peds %.2f ms (max %.2f) traffic %.2f ms  fps %d  removed %s" % [t, peds.alive(), ", ".join(parts),
			peds.perf_ms, peds.perf_max, traffic.perf_ms if traffic else 0.0, Engine.get_frames_per_second(), peds.removed])
	if t > 14.0 and _tt_car == null and _args_has("hit"):
		# drive a car along the sidewalk through the people (held at speed for a few seconds)
		_tt_car = vehicles.spawn("vantor", _tt_corner + Vector3(36, 0.6, 0), PI * 0.5)
		_tt_car.freeze = false
	if _tt_car != null and is_instance_valid(_tt_car) and t < 17.5:
		_tt_car.sleeping = false
		var lv := _tt_car.linear_velocity
		_tt_car.linear_velocity = Vector3(-12.0, lv.y, 0.0)
		_tt_car.angular_velocity = Vector3.ZERO
	var marks := [3.0, 8.0, 13.0, 15.2, 16.0, 18.0, 23.0, 28.0]
	if _auto_shots < marks.size() and t >= marks[_auto_shots]:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/peds_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path)
		_auto_shots += 1
	if t > 30.0:
		get_tree().quit()


## Traffic test: fixed camera over the nearest signalised junction, logs and screenshots.
func _auto_traffic(dt: float) -> void:
	_auto_t += dt
	var t := _auto_t
	if _tt_node < 0:
		var best := -1
		var bd := 1e9
		for n in city.node_pos.size():
			if city.node_signal[n] == 1:
				var d := city.node_pos[n].distance_to(player.global_position)
				if d < bd:
					bd = d
					best = n
		_tt_node = best
		var np := city.node_pos[best]
		player.teleport(np + Vector3(13, 0.3, 13), 0.0)
		var cp := np + Vector3(30, 24, 30)
		if _args_has("top"):
			cp = np + Vector3(0, 75, 0.01)
			_debug_lanes(np, 90.0)
		var xf := Transform3D(Basis.looking_at(np - cp, Vector3.UP), cp)
		cam.cinematic(xf, xf, 0.01)
	_tt_log -= dt
	if _tt_log <= 0.0 and traffic:
		_tt_log = 1.0
		var wait := 0
		var vs := 0.0
		var n := 0
		for A in traffic.agents:
			if A.dead or A.mode != Traffic.Mode.RAIL:
				continue
			n += 1
			vs += A.v
			if A.v < 0.3:
				wait += 1
		var sig := TrafficSignals.state(_tt_node, 0)
		printerr("t %.0f rail %d phys %d parked %d waiting %d avg %.1f m/s sigNS %d  traffic %.2f ms (max %.2f)  fps %d" % [t, traffic.count(Traffic.Mode.RAIL),
			traffic.count(Traffic.Mode.PHYS), traffic.count(Traffic.Mode.PARKED), wait, vs / maxf(n, 1), sig, traffic.perf_ms, traffic.perf_max, Engine.get_frames_per_second()])
		for A in traffic.agents:
			if not A.dead and A.mode == Traffic.Mode.RAIL and A.stopped_t > 40.0:
				printerr("   stuck lane %d kind %d s %.1f/%.1f gap %.1f obs %s wait %.1f pos %s" % [A.lane, _graph.kind[A.lane], A.s, A.len, A.gap, A.lead_obs, A.wait_t, A.pos])
	var marks := [3.0, 8.0, 13.0, 18.0, 23.0, 28.0]
	if _auto_shots < marks.size() and t >= marks[_auto_shots]:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/traffic_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path)
		_auto_shots += 1
	if t > 30.0:
		printerr("traffic test done")
		get_tree().quit()


func _exit_tree() -> void:
	if has_meta("rec"):
		var r: AudioEffectRecord = get_meta("rec")
		r.set_recording_active(false)
		if r.get_recording():
			DirAccess.make_dir_recursive_absolute(_out_dir)
			r.get_recording().save_to_wav(_out_dir + "/audio.wav")
			printerr("saved ", _out_dir, "/audio.wav")


func _args_has(a: String) -> bool:
	return OS.get_cmdline_user_args().has(a)


## Debug overlay: road lanes (green, white tick at the end = direction) and connectors (yellow
## straight, cyan right, magenta left).
func _debug_lanes(c: Vector3, r: float) -> void:
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for l in _graph.pts.size():
		var P: PackedVector3Array = _graph.pts[l]
		if P[0].distance_to(c) > r and P[P.size() - 1].distance_to(c) > r:
			continue
		var col := Color(0.1, 1.0, 0.2)
		if _graph.kind[l] == RoadGraph.CONN:
			col = [Color(1, 1, 0.1), Color(0.1, 1, 1), Color(1, 0.2, 1), Color(1, 0.5, 0)][_graph.turn[l]]
		for k in P.size() - 1:
			im.surface_set_color(col)
			im.surface_add_vertex(P[k] + Vector3(0, 0.3, 0))
			im.surface_add_vertex(P[k + 1] + Vector3(0, 0.3, 0))
		if _graph.kind[l] == RoadGraph.ROAD:
			var e := P[P.size() - 1]
			var d := (e - P[P.size() - 2]).normalized()
			var rr := Vector3(-d.z, 0, d.x)
			im.surface_set_color(Color.WHITE)
			im.surface_add_vertex(e + Vector3(0, 0.3, 0) - d * 2.0 + rr * 0.8)
			im.surface_add_vertex(e + Vector3(0, 0.3, 0))
			im.surface_set_color(Color.RED)
			var sp := _graph.point(l, _graph.stop_s[l])
			im.surface_add_vertex(sp + Vector3(0, 0.3, 0) - rr * 1.5)
			im.surface_add_vertex(sp + Vector3(0, 0.3, 0) + rr * 1.5)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	add_child(mi)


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


## Boarding tests: a screenshot every 1.2 s and a log line while walking on or off a boat.
func _board_shots(t: float) -> void:
	_test_log_t -= get_process_delta_time()
	if _test_log_t <= 0.0:
		_test_log_t = 0.5
		var mp: Vector3 = player.model.global_position
		printerr("t %.1f board state %d seq %s body %s model %s" % [t, player.state, String(player._seq.get("kind", "-")) + "/" + str(player._seq.get("phase", "-")), player.global_position, mp])
	if t >= 1.4 + _auto_shots * 1.2 and _auto_shots < 12:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/board_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path)
		_auto_shots += 1


## Boat wake test: full ahead, a long turn, then easing off, filmed by a free camera from high
## up behind (and later above) the boat.
func _wake_test(v: Vehicle, t: float) -> void:
	Controls.touch_throttle = 1.0 if t < 17.0 else 0.5
	Controls.touch_steer = 0.55 if t > 11.0 and t < 16.5 else 0.0
	if _args_has("offshore") and t > 3.0:
		# head out to sea (south-east, deep water) and hold the course
		var fw := -v.global_basis.z
		var err := wrapf(atan2(-0.45, -1.0) - atan2(-fw.x, -fw.z), -PI, PI)
		Controls.touch_steer = clampf(-err * 2.0, -1.0, 1.0)
	if t > 4.0:
		var cam: CamRig = player.cam
		cam.mode = CamRig.Mode.FREE
		var p := v.global_position
		var f := -v.global_basis.z
		f.y = 0.0
		f = f.normalized()
		var r := Vector3(-f.z, 0.0, f.x)
		var eye := p - f * 26.0 + r * 14.0 + Vector3.UP * 12.0
		var at := p - f * 10.0
		if t > 8.5 and t < 10.5:
			eye = p + f * 6.0 + r * 11.0 + Vector3.UP * 3.5      # close by the bow: the spray
			at = p + f * 3.0
		elif t > 14.0:
			eye = p - f * 18.0 - r * 6.0 + Vector3.UP * 42.0
			at = p - f * 16.0
		cam.camera.global_transform = Transform3D(Basis.looking_at(at - eye, Vector3.UP), eye)
	_test_log_t -= get_process_delta_time()
	if _test_log_t <= 0.0:
		_test_log_t = 0.5
		var bf := "-"
		if not v._bow_fx.is_empty():
			bf = "%s %.2f %s" % [v._bow_fx[0].emitting, v._bow_fx[0].amount_ratio, v._bow_fx[0].global_position]
		printerr("t %.1f wake pos %s speed %.1f km/h slam %.2f bow %s" % [t, v.global_position, v.speed_kmh(), v._slam, bf])
	var marks := [5.0, 7.0, 9.2, 10.2, 13.0, 15.0, 17.0, 19.0]
	if _auto_shots < marks.size() and t >= marks[_auto_shots]:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/wake_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path)
		_auto_shots += 1
	if t > 20.0:
		printerr("wake test done")
		get_tree().quit()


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


## Aircraft: climb in, start up, take off, a turn, come back down; chase-cam screenshots.
func _fly_test(v: Vehicle, dt: float) -> void:
	Controls.touch_up = 0.0
	Controls.touch_down = 0.0
	Controls.touch_yaw = 0.0
	Controls.touch_move = Vector2.ZERO
	if player.state != Player.St.VEHICLE and not _ev.has("seated"):
		_board_shots(_auto_t)
		if _auto_t > 25.0:
			printerr("fly test: never got in")
			get_tree().quit()
		return
	if v == null:
		_board_shots(_auto_t)
		if _auto_t > float(_ev.get("seated", 0.0)) + 70.0:
			get_tree().quit()
		return
	if not _ev.has("seated"):
		_ev["seated"] = _auto_t
		_auto_shots = 0
	var t := _auto_t - float(_ev["seated"])
	var stick := Vector2.ZERO
	if v.kind == VehicleSpecs.Body.HELI:
		if t > 6.0 and t < 12.0:
			Controls.touch_up = 1.0
		elif t >= 12.0 and t < 20.0:
			stick.y = 0.85
			Controls.touch_up = 0.25
		elif t >= 20.0 and t < 25.0:
			stick = Vector2(0.75, 0.6)
		elif t >= 25.0 and t < 29.0:
			stick.y = -0.6
			Controls.touch_yaw = -0.6
		elif t >= 29.0 and t < 44.0:
			Controls.touch_down = 1.0
	else:
		var vr := 32.0 if v.vid == "linnet" else 56.0
		var spd := v.linear_velocity.length()
		if t > 1.0 and t < 4.0:
			Controls.touch_up = 1.0
		if v.airborne == false and spd > vr and t < 40.0:
			stick.y = -0.7
		elif v._flying and t < 40.0:
			if v.agl < 80.0 and not _ev.has("level"):
				stick.y = -0.25
			else:
				_ev["level"] = true
				if not _ev.has("turn_at"):
					_ev["turn_at"] = t
				var tt := t - float(_ev["turn_at"])
				if tt < 5.0:
					stick.x = 0.7
				elif tt > 9.0 and tt < 11.0:
					Controls.touch_down = 1.0
				elif tt > 11.0:
					stick.y = 0.25 if v.agl > 40.0 else -0.1
	Controls.touch_move = stick
	_test_log_t -= dt
	if _test_log_t <= 0.0:
		_test_log_t = 0.5
		printerr("t %.1f %s pos %s spd %.0f km/h agl %.1f vy %.1f spool %.2f lever %.2f fly %s stall %s gear %.2f hp %.0f pitch %.1f bank %.1f" % [t, v.vid, v.global_position, v.speed_kmh(), v.agl, v.linear_velocity.y, v.spool, v.lever, v._flying, v.stalling, v.gear_t, v.health, rad_to_deg(asin(clampf(-v.global_basis.z.y, -1, 1))), rad_to_deg(atan2(-v.global_basis.x.y, v.global_basis.y.y))])
	var every := 3.0
	if t >= 1.0 + _auto_shots * every and _auto_shots < 16:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/fly_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path)
		_auto_shots += 1
	if t > 48.0 or v.wrecked:
		printerr("fly test done wrecked=%s" % v.wrecked)
		get_tree().quit()


func _auto_drive(dt: float) -> void:
	_auto_t += dt
	var t := _auto_t
	var v: Vehicle = player.vehicle
	Controls.touch_throttle = 0.0
	Controls.touch_brake = 0.0
	Controls.touch_steer = 0.0
	if player.vehicle == null and _once("enter", 1.0):
		_tap("enter")
	if _args_has("fly"):
		_fly_test(v, dt)
		return
	if v and v.kind == VehicleSpecs.Body.BOAT:
		# boats: the walk on board takes a while; the test clock starts at the helm
		if player.state != Player.St.VEHICLE and not _ev.has("seated"):
			_board_shots(t)
			return
		if not _ev.has("seated"):
			_ev["seated"] = _auto_t
			if not _args_has("boardtest"):
				_auto_shots = 0
		t = _auto_t - float(_ev["seated"]) + 2.2
		if _args_has("boardtest"):
			if _once("leave", float(_ev["seated"]) + 2.5):
				_tap("enter")
			if player.state != Player.St.VEHICLE or _auto_t > float(_ev["seated"]) + 2.5:
				_board_shots(_auto_t)
			if _auto_t > float(_ev["seated"]) + 11.0:
				printerr("board test done")
				get_tree().quit()
			return
		if _args_has("wake"):
			_wake_test(v, t)
			return
	var rev_test := _args_has("rev")
	var rev := rev_test and t > 2.2 and t < 6.0
	if rev:
		# brake and throttle together: rev against the brakes (blip off once), then launch
		Controls.touch_throttle = 1.0 if t < 4.6 or t > 5.0 else 0.4
		Controls.touch_brake = 1.0
	if v and not _ev.has("lane"):
		# lane target: 3 m to the left of where the car was parked, same heading
		var f0 := -v.global_basis.z
		_ev["lane"] = [v.global_position + Vector3(f0.z, 0, -f0.x) * 3.0, Vector3(f0.x, 0, f0.z).normalized()]
	if v and _ev.has("lane") and t > 3.6 and t < 10.0 and not rev:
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
	if v and v._jet:
		# jet ski: hop at full speed
		if (t > 8.0 and t < 8.15) or (t > 9.6 and t < 9.75):
			Controls.press("handbrake")
		else:
			Controls.release("handbrake")
		if v.air_t > 0.0:
			printerr("air %.2f y %.2f" % [v.air_t, v.global_position.y])
	if _once("cam1", 6.0) or _once("cam2", 7.5) or _once("cam3", 9.0):
		_tap("camera")
	if _once("exit", 17.0):
		_tap("enter")
	_test_log_t -= dt
	if _test_log_t <= 0.0:
		_test_log_t = 0.5
		if v:
			printerr("t %.1f veh %s pos %s speed %.1f km/h gear %d rpm %.0f hp %.0f steer %.2f skid %.2f ground %s rev %s eng %s" % [t, v.vid, v.global_position, v.speed_kmh(), v.gear, v.rpm, v.health, v.steer_angle, v.skid, not v.airborne, v.revving, v._engine_audio.describe() if v._engine_audio else "-"])
		else:
			printerr("t %.1f on foot pos %s state %d" % [t, player.global_position, player.state])
	var marks := [2.2, 3.4, 5.5, 7.5, 9.0, 11.5, 14.0, 16.5, 18.2, 19.5]
	if rev_test:
		marks = [2.2, 4.2, 5.4, 6.4, 7.5, 9.0, 11.5, 14.0, 16.5, 18.2]
	if _auto_shots < marks.size() and t >= marks[_auto_shots]:
		DirAccess.make_dir_recursive_absolute(_out_dir)
		var path := "%s/drive_%02d.png" % [_out_dir, _auto_shots]
		get_viewport().get_texture().get_image().save_png(path)
		printerr("saved ", path)
		_auto_shots += 1
	if t > 20.0:
		printerr("drive test done")
		get_tree().quit()
