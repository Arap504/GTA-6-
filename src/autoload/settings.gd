extends Node
## Persistent user settings: graphics preset (LOW..ULTRA), frame-rate target, dynamic resolution,
## audio, camera and touch-control layout. Applies rendering options to the root viewport.

signal changed

enum Preset { LOW, MEDIUM, HIGH, ULTRA }
const PRESET_NAMES := ["Low", "Medium", "High", "Ultra"]
const PATH := "user://settings.cfg"

# per preset: render scale, near radius, physics radius, far range, vegetation, traffic, peds, msaa
const PRESETS := [
	{"scale": 0.6, "near": 200.0, "phys": 150.0, "far": 1500.0, "veg": 0.55, "traffic": 0.6, "peds": 0.6, "msaa": 0, "jobs": 1},
	{"scale": 0.72, "near": 250.0, "phys": 160.0, "far": 2100.0, "veg": 0.8, "traffic": 0.8, "peds": 0.8, "msaa": 0, "jobs": 2},
	{"scale": 0.85, "near": 320.0, "phys": 180.0, "far": 2800.0, "veg": 1.0, "traffic": 1.0, "peds": 1.0, "msaa": 1, "jobs": 2},
	{"scale": 1.0, "near": 400.0, "phys": 200.0, "far": 3600.0, "veg": 1.0, "traffic": 1.2, "peds": 1.2, "msaa": 2, "jobs": 3},
]

var preset := Preset.MEDIUM
var fps_target := 30
var render_scale := 0.72
var dynamic_res := true
var show_fps := false
var master_vol := 1.0
var music_vol := 0.65
var sfx_vol := 0.9
var voice_vol := 1.0
var cam_sensitivity := 1.0
var invert_y := false
var auto_center_cam := true
var hud_scale := 1.0
var hud_opacity := 0.85
var minimap := true
var subtitles := true
var vibration := true
var steering_mode := 0          # 0 = left stick, 1 = arrow buttons, 2 = tilt
var controls_layout := {}       # action -> {"pos": Vector2 normalized centre, "size": float}
var first_run := true
var language := ""             # "en" / "tr"; empty: the device's language
var weather_mode := 0           # 0 = dynamic weather, else a fixed WorldEnv.Weather + 1
var lens_drops := false         # raindrops on the camera in third person (off unless asked for)
var device_name := ""

var _dyn_scale := 0.72
var _dyn_t := 0.0
var _gpu_acc := 0.0
var _gpu_n := 0


func _ready() -> void:
	device_name = "%s | %s" % [OS.get_model_name(), RenderingServer.get_video_adapter_name()]
	if not load_settings():
		preset = detect_initial_preset()
		_take_preset_defaults()
		first_run = true
	if language == "":
		language = Lang.device_default()
	Lang.set_language(language)
	apply()


## LOW for weak / mid GPUs (Mali-G72 class, e.g. Acer Iconia Tab P10-11), MEDIUM otherwise.
## Higher presets are only ever chosen by the user.
func detect_initial_preset() -> int:
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	var mem: Dictionary = OS.get_memory_info()
	var phys_gb := float(mem.get("physical", 4.0 * 1073741824.0)) / 1073741824.0
	if OS.has_feature("mobile"):
		if gpu.contains("mali-g72") or gpu.contains("mali-g71") or gpu.contains("mali-g52") or gpu.contains("mali-g51") or gpu.contains("powervr") or phys_gb < 3.6:
			return Preset.LOW
		return Preset.MEDIUM
	if RenderingServer.get_current_rendering_driver_name().contains("opengl"):
		return Preset.LOW
	return Preset.MEDIUM


func _take_preset_defaults() -> void:
	var p: Dictionary = PRESETS[preset]
	render_scale = p["scale"]
	fps_target = 30


func set_preset(p: int) -> void:
	preset = clampi(p, 0, 3)
	_take_preset_defaults()
	apply()
	save_settings()


## Switches the interface language (saved).
func set_language(c: String) -> void:
	language = c
	Lang.set_language(c)
	save_settings()


func q() -> Dictionary:
	return PRESETS[preset]


func apply() -> void:
	var vp := get_tree().root
	_dyn_scale = render_scale
	# FSR1 upscaling exists only on the Forward+ renderer; mobile / compatibility use bilinear
	var fsr_ok := RenderingServer.get_current_rendering_method() == "forward_plus"
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if (fsr_ok and preset != Preset.LOW) else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = render_scale
	vp.fsr_sharpness = 0.35
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][int(q()["msaa"])]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_debanding = preset >= Preset.HIGH
	vp.mesh_lod_threshold = [4.0, 2.0, 1.0, 1.0][preset]
	Engine.max_fps = fps_target
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_vol, 0.0001)))
	changed.emit()


func _process(delta: float) -> void:
	if not dynamic_res:
		return
	var vp := get_tree().root
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid())
	_gpu_acc += maxf(gpu, delta * 1000.0 * 0.0)
	_gpu_n += 1
	_dyn_t += delta
	if _dyn_t < 1.0:
		return
	var budget := 1000.0 / fps_target
	var avg := _gpu_acc / maxf(1.0, _gpu_n)
	var frame_ms := 1000.0 / maxf(1.0, Engine.get_frames_per_second())
	_dyn_t = 0.0
	_gpu_acc = 0.0
	_gpu_n = 0
	var lo := maxf(0.5, render_scale - 0.25)
	var hi := render_scale
	# GPU timing may be unavailable (0) on some drivers: fall back to the frame rate.
	var load := avg / budget if avg > 0.01 else frame_ms / budget
	if load > 0.95 and _dyn_scale > lo:
		_dyn_scale = maxf(lo, _dyn_scale - 0.05)
		vp.scaling_3d_scale = _dyn_scale
	elif load < 0.7 and _dyn_scale < hi:
		_dyn_scale = minf(hi, _dyn_scale + 0.025)
		vp.scaling_3d_scale = _dyn_scale
	if cpu < 0.0:
		pass


func current_scale() -> float:
	return _dyn_scale


func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("gfx", "preset", preset)
	c.set_value("gfx", "fps", fps_target)
	c.set_value("gfx", "scale", render_scale)
	c.set_value("gfx", "dynamic", dynamic_res)
	c.set_value("gfx", "show_fps", show_fps)
	c.set_value("gfx", "camera_drops", lens_drops)
	c.set_value("audio", "master", master_vol)
	c.set_value("audio", "music", music_vol)
	c.set_value("audio", "sfx", sfx_vol)
	c.set_value("audio", "voice", voice_vol)
	c.set_value("game", "sens", cam_sensitivity)
	c.set_value("game", "invert_y", invert_y)
	c.set_value("game", "auto_center", auto_center_cam)
	c.set_value("game", "subtitles", subtitles)
	c.set_value("game", "vibration", vibration)
	c.set_value("game", "language", language)
	c.set_value("game", "weather", weather_mode)
	c.set_value("hud", "scale", hud_scale)
	c.set_value("hud", "opacity", hud_opacity)
	c.set_value("hud", "minimap", minimap)
	c.set_value("controls", "steering", steering_mode)
	c.set_value("controls", "layout", controls_layout)
	c.set_value("meta", "first_run", first_run)
	c.save(PATH)


func load_settings() -> bool:
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		return false
	preset = c.get_value("gfx", "preset", Preset.LOW)
	fps_target = c.get_value("gfx", "fps", 30)
	render_scale = c.get_value("gfx", "scale", 0.6)
	dynamic_res = c.get_value("gfx", "dynamic", true)
	show_fps = c.get_value("gfx", "show_fps", false)
	lens_drops = c.get_value("gfx", "camera_drops", false)
	master_vol = c.get_value("audio", "master", 1.0)
	music_vol = c.get_value("audio", "music", 0.65)
	sfx_vol = c.get_value("audio", "sfx", 0.9)
	voice_vol = c.get_value("audio", "voice", 1.0)
	cam_sensitivity = c.get_value("game", "sens", 1.0)
	invert_y = c.get_value("game", "invert_y", false)
	auto_center_cam = c.get_value("game", "auto_center", true)
	subtitles = c.get_value("game", "subtitles", true)
	vibration = c.get_value("game", "vibration", true)
	language = c.get_value("game", "language", "")
	weather_mode = clampi(int(c.get_value("game", "weather", 0)), 0, 5)
	hud_scale = c.get_value("hud", "scale", 1.0)
	hud_opacity = c.get_value("hud", "opacity", 0.85)
	minimap = c.get_value("hud", "minimap", true)
	steering_mode = c.get_value("controls", "steering", 0)
	controls_layout = c.get_value("controls", "layout", {})
	first_run = c.get_value("meta", "first_run", false)
	return true
