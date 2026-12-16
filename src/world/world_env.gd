class_name WorldEnv
extends Node3D
## Time of day, sun & moon, sky, fog, weather (clouds, rain, storms with lightning, fog banks),
## wet roads, the ocean surface and the camera rain curtain.

signal hour_changed(hour: int)
signal weather_changed(w: int)
signal lightning(distance: float)

enum Weather { CLEAR, CLOUDY, RAIN, STORM, FOG }
const WEATHER_NAMES := ["Clear skies", "Cloudy", "Rain", "Storm", "Fog"]
# cover, dark, rain, fog, wind, deck (low rain-cloud layer)
const TARGETS := [
	[0.32, 0.0, 0.0, 0.0, 0.3, 0.0],
	[0.78, 0.22, 0.0, 0.08, 0.5, 0.12],
	[0.96, 0.55, 0.6, 0.3, 0.6, 0.86],
	[1.0, 0.82, 1.0, 0.4, 1.0, 1.0],
	[0.6, 0.15, 0.0, 1.0, 0.1, 0.45],
]

var hours := 9.0
var day := 1
var time_scale := 30.0        # game seconds per real second (1 game minute = 2 s)
var clock_running := true
var weather := Weather.CLEAR
var weather_locked := false
var cover := 0.32
var dark := 0.0
var rain := 0.0
var fog := 0.0
var wind_strength := 0.3
var deck := 0.0
var wet := 0.0
var flash := 0.0
var night := 0.0
var sun_vec := Vector3.UP
var camera: Camera3D
var sheltered := false        # camera under a roof / in a tunnel: hide rain
var rain_lit := Color(0.64, 0.68, 0.74)   # light on rain, spray and lens drops
var indoor := false           # inside an interior: no sun, sky light, fog or rain
var quality := 1

var sun: DirectionalLight3D
var env: Environment
var world_env: WorldEnvironment
var sky_mat: ShaderMaterial
var water: MeshInstance3D
var water_mat: ShaderMaterial
var rain_fx: RainFx
var lens: LensDrops
var bolt: LightningFx
var city: CityData
var _next_weather_h := 3.0
var _bolt_t := 6.0
var _env_t := 0.0
var _last_hour := -1
var _lens_cp := Vector3.INF
var _lens_speed := 0.0
var _quick_t := 0.0           # > 0: a weather picked in the settings eases in within seconds
var _rng := RandomNumberGenerator.new()


func setup(p_city: CityData) -> void:
	city = p_city
	_rng.randomize()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://src/shaders/sky.gdshader")
	sky_mat.set_shader_parameter("noise_tex", Mats.tex_noise)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0003
	env.fog_sun_scatter = 0.25
	env.fog_aerial_perspective = 0.35
	env.fog_sky_affect = 0.2
	env.glow_enabled = true
	env.glow_intensity = 0.42
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.2
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.14
	env.adjustment_contrast = 1.07
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 80.0
	sun.directional_shadow_split_1 = 0.25
	sun.directional_shadow_blend_splits = false
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.0
	sun.light_angular_distance = 0.5
	add_child(sun)

	_make_water(city)
	rain_fx = RainFx.new()
	add_child(rain_fx)
	rain_fx.setup(_make_heights(city))
	bolt = LightningFx.new()
	add_child(bolt)
	lens = LensDrops.new()
	add_child(lens)
	_apply(true)


# ------------------------------------------------------------------ water
func _make_water(city: CityData) -> void:
	var n := CityData.HM_N
	var img := Image.create(n, n, false, Image.FORMAT_R8)
	var data := PackedByteArray()
	data.resize(n * n)
	for i in n * n:
		data[i] = int(clampf(-city.hm[i] / 32.0, 0.0, 1.0) * 255.0)
	img.set_data(n, n, false, Image.FORMAT_R8, data)
	var depth_tex := ImageTexture.create_from_image(img)
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://src/shaders/water.gdshader")
	water_mat.set_shader_parameter("normal_tex", load("res://assets/textures/water_normal.png"))
	water_mat.set_shader_parameter("noise_tex", Mats.tex_noise)
	water_mat.set_shader_parameter("depth_tex", depth_tex)
	var mb := MeshBuilder.new()
	# rings close together near the camera, where boats ride the swell
	var seg := 96
	var radii: Array[float] = [0.0]
	var r := 3.0
	while r < 14000.0:
		radii.append(r)
		r = r * 1.1 + 1.0
	radii.append(14000.0)
	mb.vert(Vector3.ZERO, Vector3.UP, Vector2.ZERO)
	for k in range(1, radii.size()):
		for s in seg:
			var a := TAU * s / seg
			mb.vert(Vector3(cos(a) * radii[k], 0.0, sin(a) * radii[k]), Vector3.UP, Vector2.ZERO)
	for s in seg:
		mb.tri_idx(0, 1 + s, 1 + (s + 1) % seg, Vector3.UP)
	for k in range(1, radii.size() - 1):
		var b0 := 1 + (k - 1) * seg
		var b1 := 1 + k * seg
		for s in seg:
			var s1 := (s + 1) % seg
			mb.tri_idx(b0 + s, b1 + s, b1 + s1, Vector3.UP)
			mb.tri_idx(b0 + s, b1 + s1, b0 + s1, Vector3.UP)
	var mesh := ArrayMesh.new()
	mb.commit(mesh, water_mat)
	mesh.custom_aabb = AABB(Vector3(-14000, -3, -14000), Vector3(28000, 6, 28000))
	water = MeshInstance3D.new()
	water.mesh = mesh
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)


## Terrain heights as a half-float texture (rain splashes find the ground with it).
func _make_heights(c: CityData) -> ImageTexture:
	var n := CityData.HM_N
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RF, c.hm.to_byte_array())
	img.convert(Image.FORMAT_RH)
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ quality
func apply_quality(q: int) -> void:
	quality = q
	var dist: Array[float] = [45.0, 70.0, 110.0, 160.0]
	sun.directional_shadow_max_distance = dist[q]
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if q == 0 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.5 if q == 0 else 1.0
	env.glow_enabled = q >= 1
	env.sky.radiance_size = Sky.RADIANCE_SIZE_32 if q == 0 else Sky.RADIANCE_SIZE_64
	rain_fx.set_quality(q)
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 2048, 4096][q], true)


# ------------------------------------------------------------------ time
static func sun_direction(h: float) -> Vector3:
	var th := (h - 6.0) / 12.0 * PI
	var e := deg_to_rad(64.0)
	var v := Vector3(cos(th), sin(th) * sin(e), sin(th) * cos(e))
	return v.rotated(Vector3.UP, deg_to_rad(25.0)).normalized()


static func moon_direction(h: float) -> Vector3:
	var th := (h - 18.5) / 12.0 * PI
	var e := deg_to_rad(48.0)
	var v := Vector3(cos(th), sin(th) * sin(e), sin(th) * cos(e))
	return v.rotated(Vector3.UP, deg_to_rad(10.0)).normalized()


func set_time(h: float) -> void:
	hours = fposmod(h, 24.0)
	_apply(true)


func set_weather(w: int, instant := false) -> void:
	weather = w
	if instant:
		var t: Array = TARGETS[w]
		cover = t[0]
		dark = t[1]
		rain = t[2]
		fog = t[3]
		wind_strength = t[4]
		deck = t[5]
		wet = 0.8 if rain > 0.0 else wet
		Sea.settle(wind_strength)
	weather_changed.emit(w)
	_apply(true)


## Weather chosen in the settings: 0 = dynamic (changes every few hours), else Weather + 1, held.
## `instant` jumps straight to it (game start); otherwise it rolls in over a few seconds.
func apply_weather_mode(mode: int, instant := false) -> void:
	weather_locked = mode > 0
	if mode <= 0:
		return
	if instant:
		set_weather(mode - 1, true)
		return
	_quick_t = 14.0
	if weather != mode - 1:
		weather = mode - 1
		weather_changed.emit(weather)


func time_string() -> String:
	var h := int(hours)
	var m := int((hours - h) * 60.0)
	return "%02d:%02d" % [h, m]


func _process(delta: float) -> void:
	TrafficSignals.time += delta
	if water == null:
		return
	if clock_running:
		hours += delta * time_scale / 3600.0
		if hours >= 24.0:
			hours -= 24.0
			day += 1
		if int(hours) != _last_hour:
			_last_hour = int(hours)
			hour_changed.emit(_last_hour)
			if not weather_locked:
				_next_weather_h -= 1.0
				if _next_weather_h <= 0.0:
					_pick_weather()
	# weather easing (real time, ~40 s transitions; a few seconds after a pick in the settings)
	var t: Array = TARGETS[weather]
	var quick := 1.0
	if _quick_t > 0.0:
		_quick_t -= delta
		quick = 6.0
	var k := minf(1.0, delta * 0.025 * quick)
	cover = lerpf(cover, t[0], k)
	dark = lerpf(dark, t[1], k)
	rain = lerpf(rain, t[2], minf(1.0, delta * 0.05 * quick))
	fog = lerpf(fog, t[3], k)
	wind_strength = lerpf(wind_strength, t[4], k)
	deck = lerpf(deck, t[5], k)
	Sea.update(delta, wind_strength)
	if rain > 0.05:
		wet = minf(1.0, wet + delta * 0.03 * rain * quick)
	else:
		wet = maxf(0.0, wet - delta * (0.004 + 0.006 * (1.0 - night)) * quick)
	# lightning: a visible bolt, the flash on sky and ground, thunder after distance / 343 s
	if weather == Weather.STORM and rain > 0.6:
		_bolt_t -= delta
		if _bolt_t <= 0.0:
			_bolt_t = _rng.randf_range(7.0, 22.0)
			strike(_rng.randf_range(300.0, 2500.0))
	flash = bolt.level() * (0.45 if indoor else 1.0)
	# camera-attached effects
	if camera:
		var cp := camera.global_position
		water.global_position = Vector3(snappedf(cp.x, 16.0), 0.0, snappedf(cp.z, 16.0))
		# under the terrain surface (tunnels) or inside: no rain
		sheltered = city != null and city.height_at(cp.x, cp.z) > cp.y + 1.5
		rain_fx.visible = rain > 0.02 and not sheltered and not indoor and cp.y > -1.0
		var rig: CamRig = Game.main.get("cam") if Game.main else null
		var lit := Color(0.2, 0.22, 0.27).lerp(Color(0.64, 0.68, 0.74), 1.0 - night)
		lit = lit * (1.0 - dark * 0.25) + Color(0.8, 0.85, 1.0) * flash * 1.6
		rain_lit = lit
		if rain_fx.visible:
			var wd := Vector3(1.0, 0.0, 0.35).normalized() * (0.5 + wind_strength * 4.5)
			var cockpit := rig != null and rig.mode == CamRig.Mode.COCKPIT
			rain_fx.update(camera, rain, wd, lit, cockpit, delta)
			_update_beams()
		_update_lens(cp, rig, lit, delta)
		var pv: Node = Game.player.get("vehicle") if Game.player else null
		var in_car := pv is Vehicle and (pv as Vehicle).kind != VehicleSpecs.Body.BIKE and (pv as Vehicle).kind != VehicleSpecs.Body.BOAT
		Audio.weather(rain, wind_strength, 1.0 if indoor else (0.6 if sheltered else 0.0), in_car, delta)
	_env_t -= delta
	if _env_t <= 0.0 or flash > 0.0:
		_env_t = 0.1
		_apply(false)


## The player's headlights light up the raindrops in their beams (after dark and in storms).
func _update_beams() -> void:
	var v: Vehicle = null
	if Game.player != null:
		v = Game.player.get("vehicle") as Vehicle
	var k := clampf(night * 1.2 + dark * 0.45, 0.0, 1.0)
	if v == null or not is_instance_valid(v) or not v.headlights_on() or v.model.head_pos.is_empty() or k < 0.05:
		rain_fx.set_beams(Vector3.ZERO, Vector3.ZERO, Vector3.FORWARD, 0.0, 0.95)
		return
	var hp := v.model.head_pos
	var xf := v.visual.global_transform if v.visual else v.global_transform
	var fwd := (-xf.basis.z - xf.basis.y * 0.035).normalized()
	var high := v.high_beam_on()
	rain_fx.set_beams(xf * hp[0], xf * hp[hp.size() - 1], fwd, k * (1.5 if high else 1.0), 0.955 if high else 0.97)


## Raindrops on the lens: third-person cameras out in the rain only (the cockpit has its windshield).
func _update_lens(cp: Vector3, rig: CamRig, lit: Color, delta: float) -> void:
	if indoor:
		lens.clear()
		return
	var sp := 0.0 if _lens_cp == Vector3.INF else minf((cp - _lens_cp).length() / maxf(delta, 0.001), 60.0)
	_lens_cp = cp
	_lens_speed = lerpf(_lens_speed, sp, minf(1.0, delta * 4.0))
	var r := 0.0
	if rain_fx.visible and Settings.lens_drops and rig != null and rig.mode in [CamRig.Mode.FOOT, CamRig.Mode.VEHICLE, CamRig.Mode.VEHICLE_FAR, CamRig.Mode.CINEMATIC]:
		r = rain
	var fwd := -camera.global_basis.z
	# looking up into the rain catches more drops, looking down hardly any
	var exposure := clampf(0.75 + fwd.y * 1.3, 0.2, 1.4) + minf(_lens_speed / 30.0, 0.6)
	lens.update(delta, r, exposure, _lens_speed, lit)


## A lightning strike `d` metres from the camera.
func strike(d: float) -> void:
	if camera:
		bolt.strike(camera, d, city)
	lightning.emit(d)
	Audio.thunder(d)


func refresh() -> void:
	_apply(true)


func _pick_weather() -> void:
	var r := _rng.randf()
	var w := Weather.CLEAR
	if r < 0.45:
		w = Weather.CLEAR
	elif r < 0.7:
		w = Weather.CLOUDY
	elif r < 0.85:
		w = Weather.RAIN
	elif r < 0.92:
		w = Weather.STORM
	else:
		w = Weather.FOG if hours < 11.0 or hours > 19.0 else Weather.CLOUDY
	_next_weather_h = _rng.randf_range(2.0, 6.0)
	if w != weather:
		weather = w
		weather_changed.emit(w)


func _apply(_force: bool) -> void:
	var s := sun_direction(hours)
	var m := moon_direction(hours)
	sun_vec = s
	var sy := s.y
	night = clampf(smoothstep(0.12, -0.16, sy), 0.0, 1.0)
	var day_f := 1.0 - night
	var dusk := 1.0 - smoothstep(0.0, 0.32, absf(sy + 0.03))
	RenderingServer.global_shader_parameter_set("night", night)
	RenderingServer.global_shader_parameter_set("sun_dir", s)
	RenderingServer.global_shader_parameter_set("wetness", wet)
	var wd := Vector2(1.0, 0.35).normalized()
	RenderingServer.global_shader_parameter_set("wind", Vector4(wd.x, wd.y, 0.2 + wind_strength, 0.0))
	sky_mat.set_shader_parameter("cloud_cover", cover)
	sky_mat.set_shader_parameter("cloud_dark", dark)
	sky_mat.set_shader_parameter("overcast", deck)
	sky_mat.set_shader_parameter("flash", flash)
	sky_mat.set_shader_parameter("flash_dir", bolt.dir if bolt else Vector3.UP)
	sky_mat.set_shader_parameter("moon_dir", m)
	# key light: sun by day, moon by night
	var use_sun := sy > -0.06
	var dir := s if use_sun else m
	if absf(dir.y) > 0.999:
		dir = Vector3(0.01, signf(dir.y), 0.0).normalized()
	sun.look_at_from_position(Vector3.ZERO, -dir, Vector3.UP)
	var overcast := 1.0 - dark * 0.8 - fog * 0.35
	if use_sun:
		var warm := smoothstep(0.0, 0.42, sy)
		sun.light_color = Color(1.0, 0.58, 0.32).lerp(Color(1.0, 0.96, 0.9), warm)
		sun.light_energy = smoothstep(-0.06, 0.1, sy) * 1.35 * overcast
	else:
		sun.light_color = Color(0.62, 0.72, 1.0)
		sun.light_energy = 0.16 * smoothstep(0.0, 0.25, m.y) * overcast
	sun.light_energy *= 1.0 - deck * 0.82
	# under a rain deck the light is flat: no sun shadows (they would be faint anyway)
	var shadows := (use_sun and sun.light_energy > 0.2) or (not use_sun and quality >= 2 and sun.light_energy > 0.05)
	sun.light_energy += flash * 1.5
	sun.shadow_enabled = shadows
	# no sharp sun glints through a rain deck
	sun.light_specular = (0.6 + 0.4 * day_f) * (1.0 - deck * 0.95)
	# ambient, fog, exposure
	var hor_day := Color(0.6, 0.72, 0.86)
	var hor_night := Color(0.035, 0.045, 0.08)
	var hor := hor_night.lerp(hor_day, day_f)
	hor = hor.lerp(Color(0.95, 0.52, 0.32), dusk * 0.55)
	var grey := Color(0.5, 0.53, 0.57) * (0.15 + 0.85 * day_f)
	hor = hor.lerp(grey, clampf(dark * 0.9 + fog * 0.7 + deck * 0.5, 0.0, 1.0))
	# rainy nights: low clouds and haze lit orange-grey by the city
	hor = hor.lerp(Color(0.15, 0.12, 0.1), deck * night * 0.8)
	env.fog_light_color = hor
	RenderingServer.global_shader_parameter_set("sky_refl", Vector3(hor.r, hor.g, hor.b) * (1.0 + flash * 2.0))
	RenderingServer.global_shader_parameter_set("rain_ripple", 0.0 if indoor or quality < 1 else rain)
	RenderingServer.global_shader_parameter_set("rain_now", 0.0 if indoor or sheltered else rain)
	env.fog_density = 0.00026 + rain * 0.0016 + fog * 0.0065
	env.fog_sky_affect = 0.15 + fog * 0.8 + rain * 0.3
	env.fog_sun_scatter = 0.25 * day_f * (1.0 - dark)
	env.ambient_light_sky_contribution = 1.0 - 0.45 * night
	env.ambient_light_color = Color(0.22, 0.27, 0.4)
	env.ambient_light_energy = lerpf(0.55, 1.0, day_f) * (1.0 - dark * 0.25) + flash * 0.6
	env.tonemap_exposure = lerpf(1.55, 1.0, day_f) * (1.0 + dark * 0.25)
	# interiors: lit by their own lamps and window light
	sun.visible = not indoor
	water.visible = not indoor
	if indoor:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.66, 0.62, 0.56).lerp(Color(0.4, 0.42, 0.5), night * 0.5)
		env.ambient_light_energy = lerpf(0.62, 0.42, night)
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.fog_density = 0.0
		env.tonemap_exposure = 1.08
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
