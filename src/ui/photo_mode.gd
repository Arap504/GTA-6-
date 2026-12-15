class_name PhotoMode
extends Control
## Camera app: freezes the moment (the game stays paused), lets the player orbit the camera
## around Kai or the vehicle (drag), zoom (pinch / wheel / slider), pick a look (Natural, Vivid,
## Noir, Warm) and take photos, saved as JPEG with a thumbnail under user://photos. The Nova X2
## phone upgrade captures at full render resolution.

signal closed

const DIR := "user://photos"
const FILTERS := ["Natural", "Vivid", "Noir", "Warm", "Dusk"]

var _yaw := 0.0
var _pitch := -0.15
var _dist := 3.4
var _fov := 55.0
var _focus := Vector3.ZERO
var _filter := 0
var _cam_prev := -1
var _ui: Control
var _flash: ColorRect
var _filter_btn: Button
var _zoom: VSlider
var _touches := {}
var _pinch := 0.0
var _mouse_down := false
var _env_saved := {}
var _busy := false


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiTheme.get_theme()
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ui)
	# viewfinder corners
	var vf := Control.new()
	vf.set_anchors_preset(Control.PRESET_FULL_RECT)
	vf.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var _corners := func() -> void:
		var s := vf.size
		var m := 60.0
		var l := 46.0
		var c := Color(1, 1, 1, 0.75)
		for corner: Vector2 in [Vector2(m, m), Vector2(s.x - m, m), Vector2(m, s.y - m), Vector2(s.x - m, s.y - m)]:
			var dx := l if corner.x < s.x * 0.5 else -l
			var dy := l if corner.y < s.y * 0.5 else -l
			vf.draw_line(corner, corner + Vector2(dx, 0), c, 3.0)
			vf.draw_line(corner, corner + Vector2(0, dy), c, 3.0)
		vf.draw_arc(s * 0.5, 16.0, 0.0, TAU, 32, Color(1, 1, 1, 0.35), 1.5, true)
	vf.draw.connect(_corners)
	_ui.add_child(vf)
	vf.resized.connect(vf.queue_redraw)
	var top := UiTheme.label("PHOTO MODE", 26, UiTheme.TEXT, UiTheme.font_title)
	top.position = Vector2(86, 70)
	top.add_theme_constant_override("outline_size", 6)
	top.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_ui.add_child(top)
	var hint := UiTheme.label("Drag to frame  ·  pinch to zoom", 16, UiTheme.TEXT_DIM, UiTheme.font_semi)
	hint.position = Vector2(88, 104)
	hint.add_theme_constant_override("outline_size", 5)
	hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_ui.add_child(hint)
	# right column: close, shutter, filter
	var col := VBoxContainer.new()
	col.anchor_left = 1.0
	col.anchor_right = 1.0
	col.anchor_top = 0.5
	col.anchor_bottom = 0.5
	col.offset_left = -190
	col.offset_right = -70
	col.offset_top = -230
	col.offset_bottom = 230
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 26)
	_ui.add_child(col)
	var close := _round("x", 76, close_photo)
	col.add_child(close)
	var shutter := Button.new()
	shutter.custom_minimum_size = Vector2(120, 120)
	shutter.add_theme_stylebox_override("normal", UiTheme.box(Color(1, 1, 1, 0.92), 60, Color(1, 1, 1, 0.5), 8))
	shutter.add_theme_stylebox_override("hover", UiTheme.box(Color(1, 1, 1, 1.0), 60, UiTheme.ACCENT, 8))
	shutter.add_theme_stylebox_override("pressed", UiTheme.box(Color(0.8, 0.8, 0.8, 1.0), 60, UiTheme.ACCENT, 8))
	shutter.pressed.connect(take_photo)
	col.add_child(shutter)
	_filter_btn = Button.new()
	_filter_btn.text = FILTERS[0]
	_filter_btn.custom_minimum_size = Vector2(120, 56)
	_filter_btn.add_theme_stylebox_override("normal", UiTheme.box(Color(0, 0, 0, 0.55), 28, Color(1, 1, 1, 0.3)))
	_filter_btn.pressed.connect(func() -> void: _set_filter((_filter + 1) % FILTERS.size()))
	col.add_child(_filter_btn)
	# zoom slider (left)
	_zoom = VSlider.new()
	_zoom.min_value = 25.0
	_zoom.max_value = 80.0
	_zoom.value = 55.0
	_zoom.anchor_top = 0.5
	_zoom.anchor_bottom = 0.5
	_zoom.offset_left = 80
	_zoom.offset_right = 120
	_zoom.offset_top = -170
	_zoom.offset_bottom = 170
	_zoom.value_changed.connect(func(v: float) -> void: _fov = 105.0 - v)
	_ui.add_child(_zoom)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(1, 1, 1, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	visible = false


func _round(icon: String, d: float, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(d, d)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.icon = UiTheme.icon(icon)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", int(d * 0.4))
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(0, 0, 0, 0.55), int(d * 0.5), Color(1, 1, 1, 0.3)))
	b.add_theme_stylebox_override("hover", UiTheme.box(Color(0.1, 0.1, 0.12, 0.7), int(d * 0.5), Color(1, 1, 1, 0.5)))
	b.pressed.connect(cb)
	return b


func open_photo() -> void:
	var main := Game.main
	var pl: Player = Game.player
	if main == null or pl == null:
		return
	visible = true
	_ui.visible = true
	var cam: CamRig = main.cam
	_cam_prev = cam.mode
	cam.mode = CamRig.Mode.FREE
	if pl.state == Player.St.VEHICLE and pl.vehicle:
		_focus = pl.vehicle.global_position + Vector3(0, 1.0, 0)
		_dist = 7.5
	else:
		_focus = pl.global_position + Vector3(0, 1.45 if pl.state != Player.St.SIT else 1.0, 0)
		_dist = 3.0
	# start in front of the subject, looking back at them
	var f := -cam.camera.global_basis.z
	_yaw = atan2(-f.x, -f.z) + PI if pl.state != Player.St.VEHICLE else atan2(-f.x, -f.z)
	_pitch = -0.12
	_fov = 50.0
	_zoom.value = 105.0 - _fov
	_set_filter(0)
	_apply_cam()


func close_photo() -> void:
	if not visible or _busy:
		return
	_set_filter(0)
	visible = false
	var cam: CamRig = Game.main.cam
	if _cam_prev >= 0:
		cam.set_mode(_cam_prev)
	cam.camera.fov = cam.fov_base
	closed.emit()


func _apply_cam() -> void:
	var cam: CamRig = Game.main.cam
	var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	var want := _focus + b.z * _dist
	var space := cam.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(_focus, want, 1 | 2 | 16)
	q.exclude = cam.exclude
	var hit := space.intersect_ray(q)
	if hit:
		want = _focus + b.z * maxf(0.5, _focus.distance_to(hit["position"]) - 0.25)
	cam.camera.global_transform = Transform3D(b, want)
	cam.camera.fov = _fov


func _set_filter(i: int) -> void:
	_filter = i
	_filter_btn.text = FILTERS[i]
	var wenv: WorldEnv = Game.wenv
	if wenv == null:
		return
	var env: Environment = wenv.env
	if _env_saved.is_empty():
		_env_saved = {"on": env.adjustment_enabled, "sat": env.adjustment_saturation, "con": env.adjustment_contrast,
			"bri": env.adjustment_brightness, "cc": env.adjustment_color_correction}
	if i == 0:
		env.adjustment_enabled = _env_saved["on"]
		env.adjustment_saturation = _env_saved["sat"]
		env.adjustment_contrast = _env_saved["con"]
		env.adjustment_brightness = _env_saved["bri"]
		env.adjustment_color_correction = _env_saved["cc"]
		_env_saved = {}
		return
	env.adjustment_enabled = true
	env.adjustment_color_correction = null
	env.adjustment_brightness = 1.0
	match i:
		1:
			env.adjustment_saturation = 1.35
			env.adjustment_contrast = 1.1
		2:
			env.adjustment_saturation = 0.0
			env.adjustment_contrast = 1.25
		3:
			env.adjustment_saturation = 1.1
			env.adjustment_contrast = 1.04
			env.adjustment_color_correction = _tone(Color(0.03, 0.01, 0.0), Color(1.0, 0.9, 0.74))
		4:
			env.adjustment_saturation = 0.9
			env.adjustment_contrast = 1.08
			env.adjustment_color_correction = _tone(Color(0.04, 0.02, 0.08), Color(1.0, 0.82, 0.86))


static func _tone(lo: Color, hi: Color) -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, lo)
	g.set_color(1, hi)
	var t := GradientTexture1D.new()
	t.gradient = g
	t.width = 256
	return t


func take_photo() -> void:
	if _busy:
		return
	_busy = true
	_ui.visible = false
	var vp := get_viewport()
	var old_scale := vp.scaling_3d_scale
	if Game.flag("phone_pro"):
		vp.scaling_3d_scale = 1.0
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.scaling_3d_scale = old_scale
	_ui.visible = true
	_flash.color = Color(1, 1, 1, 0.85)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.35)
	DirAccess.make_dir_recursive_absolute(DIR)
	var n := int(Game.stats.get("photos", 0)) + 1
	var path := "%s/IMG_%04d.jpg" % [DIR, n]
	while FileAccess.file_exists(path):
		n += 1
		path = "%s/IMG_%04d.jpg" % [DIR, n]
	img.convert(Image.FORMAT_RGB8)
	img.save_jpg(path, 0.9)
	var th := img.duplicate() as Image
	th.resize(384, maxi(1, int(384.0 * img.get_height() / maxf(1.0, img.get_width()))), Image.INTERPOLATE_BILINEAR)
	th.save_jpg(path.get_base_dir() + "/thumb_" + path.get_file(), 0.85)
	Game.stats["photos"] = int(Game.stats.get("photos", 0)) + 1
	Game.notify.emit("Photo saved to your gallery", "camera")
	if Game.main and Game.main.hud:
		Game.main.hud.toast(tr("Photo saved") + "  ·  " + path.get_file(), "camera")
	_busy = false


static func list_photos() -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for f in d.get_files():
		if f.begins_with("IMG_") and f.ends_with(".jpg"):
			out.append(DIR + "/" + f)
	out.sort()
	out.reverse()
	return out


static func load_thumb(path: String) -> Texture2D:
	var tp := path.get_base_dir() + "/thumb_" + path.get_file()
	var img := Image.load_from_file(tp if FileAccess.file_exists(tp) else path)
	if img == null or img.is_empty():
		return null
	if img.get_width() > 400:
		img.resize(384, maxi(1, int(384.0 * img.get_height() / img.get_width())), Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


static func delete_photo(path: String) -> void:
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_base_dir() + "/thumb_" + path.get_file())


# ------------------------------------------------------------------ input
func _input(ev: InputEvent) -> void:
	if not visible:
		return
	if ev is InputEventScreenTouch:
		if ev.pressed:
			_touches[ev.index] = ev.position
		else:
			_touches.erase(ev.index)
		_pinch = _span()
	elif ev is InputEventScreenDrag and _touches.has(ev.index):
		_touches[ev.index] = ev.position
		if _touches.size() == 1:
			if ev.position.x < size.x - 240.0 and ev.position.x > 150.0:
				_orbit(ev.relative)
		else:
			var sp := _span()
			if _pinch > 1.0 and sp > 1.0:
				_dist = clampf(_dist * _pinch / sp, 1.2, 14.0)
				_apply_cam()
			_pinch = sp
	elif ev is InputEventMouseButton and ev.device != InputEvent.DEVICE_ID_EMULATION:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
			_dist = clampf(_dist * 0.9, 1.2, 14.0)
			_apply_cam()
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			_dist = clampf(_dist * 1.1, 1.2, 14.0)
			_apply_cam()
		elif ev.button_index == MOUSE_BUTTON_RIGHT:
			_mouse_down = ev.pressed
	elif ev is InputEventMouseMotion and _mouse_down and ev.device != InputEvent.DEVICE_ID_EMULATION:
		_orbit(ev.relative)
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.physical_keycode:
			KEY_ESCAPE, KEY_BACKSPACE:
				close_photo()
			KEY_SPACE, KEY_ENTER:
				take_photo()
			KEY_F:
				_set_filter((_filter + 1) % FILTERS.size())
			_:
				return
		get_viewport().set_input_as_handled()


func _span() -> float:
	if _touches.size() < 2:
		return 0.0
	var v: Array = _touches.values()
	return (v[0] as Vector2).distance_to(v[1])


func _orbit(rel: Vector2) -> void:
	_yaw -= rel.x * 0.006
	_pitch = clampf(_pitch - rel.y * 0.004, -1.2, 0.6)
	_apply_cam()


func _process(_dt: float) -> void:
	if visible:
		_apply_cam()
