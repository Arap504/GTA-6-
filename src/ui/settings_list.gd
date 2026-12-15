class_name SettingsList
extends VBoxContainer
## Settings rows (graphics, display, controls, audio) bound to the Settings autoload. Used by the
## phone's Settings app and by the menus. Every change is applied and saved at once.

signal edit_layout_requested

var narrow := true


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	_section("Language")
	var _lang := func(v: int) -> void:
		Settings.set_language(Lang.CODES[v])
		build.call_deferred()
	_choice("Language  ·  Dil", Lang.NAMES, Lang.index(), _lang)
	_section("Graphics")
	var _preset := func(v: int) -> void:
		Settings.set_preset(v)
		build.call_deferred()
	_choice("Quality", Settings.PRESET_NAMES, Settings.preset, _preset)
	_note("Low or Medium keeps 30 FPS steady on tablets like the Iconia Tab P10-11.")
	var _fps := func(v: int) -> void:
		Settings.fps_target = 40 if v == 1 else 30
		_save()
	_choice("Frame rate", ["30 FPS", "40 FPS"], 1 if Settings.fps_target >= 40 else 0, _fps)
	var _scale := func(v: float) -> void:
		Settings.render_scale = v
		_save()
	_slider("Render scale", 0.5, 1.0, 0.05, Settings.render_scale, _scale, true)
	var _dyn := func(on: bool) -> void:
		Settings.dynamic_res = on
		_save()
	_toggle("Dynamic resolution", Settings.dynamic_res, _dyn)
	var _sfps := func(on: bool) -> void:
		Settings.show_fps = on
		_save()
	_toggle("Show FPS", Settings.show_fps, _sfps)
	_section("World")
	var _wm := func(v: int) -> void:
		Settings.weather_mode = v
		Settings.save_settings()
		if Game.wenv != null:
			Game.wenv.apply_weather_mode(v)
	_choice("Weather", ["Dynamic", "Clear skies", "Cloudy", "Rain", "Storm", "Fog"], Settings.weather_mode, _wm)
	var _ld := func(on: bool) -> void:
		Settings.lens_drops = on
		_save()
	_toggle("Raindrops on the camera", Settings.lens_drops, _ld)
	_section("Display")
	var _hs := func(v: float) -> void:
		Settings.hud_scale = v
		_save()
	_slider("Button size", 0.8, 1.3, 0.05, Settings.hud_scale, _hs, true)
	var _ho := func(v: float) -> void:
		Settings.hud_opacity = v
		_save()
	_slider("HUD opacity", 0.4, 1.0, 0.05, Settings.hud_opacity, _ho, true)
	var _mm := func(on: bool) -> void:
		Settings.minimap = on
		_save()
	_toggle("Minimap", Settings.minimap, _mm)
	var _sub := func(on: bool) -> void:
		Settings.subtitles = on
		_save()
	_toggle("Subtitles", Settings.subtitles, _sub)
	_section("Controls")
	var _st := func(v: int) -> void:
		Settings.steering_mode = v
		_save()
	_choice("Steering", ["Stick", "Buttons", "Tilt"], Settings.steering_mode, _st)
	var _sens := func(v: float) -> void:
		Settings.cam_sensitivity = v
		_save()
	_slider("Camera sensitivity", 0.4, 2.0, 0.1, Settings.cam_sensitivity, _sens, false)
	var _inv := func(on: bool) -> void:
		Settings.invert_y = on
		_save()
	_toggle("Invert camera", Settings.invert_y, _inv)
	var _ac := func(on: bool) -> void:
		Settings.auto_center_cam = on
		_save()
	_toggle("Auto-centre camera", Settings.auto_center_cam, _ac)
	var _vib := func(on: bool) -> void:
		Settings.vibration = on
		_save()
	_toggle("Vibration", Settings.vibration, _vib)
	_button("Edit touch controls", "move", func() -> void: edit_layout_requested.emit())
	_section("Audio")
	for a: Array in [["Master", "master_vol"], ["Music", "music_vol"], ["Effects", "sfx_vol"], ["Voices", "voice_vol"]]:
		var key: String = a[1]
		var _vol := func(v: float) -> void:
			Settings.set(key, v)
			_save()
		_slider(String(a[0]), 0.0, 1.0, 0.05, float(Settings.get(key)), _vol, true)
	_section("Device")
	_note(tr("%s\n%s renderer") % [Settings.device_name, RenderingServer.get_current_rendering_driver_name().capitalize()])


func _save() -> void:
	Settings.apply()
	Settings.save_settings()


func _section(t: String) -> void:
	var l := UiTheme.label(Lang.upper(tr(t)), 15, UiTheme.ACCENT, UiTheme.font_bold)
	l.custom_minimum_size = Vector2(0, 34)
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	add_child(l)


func _note(t: String) -> void:
	var l := UiTheme.label(t, 14, UiTheme.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(l)


func _card() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.05), 14))
	add_child(p)
	return p


func _toggle(t: String, on: bool, cb: Callable) -> void:
	var p := _card()
	var c := CheckButton.new()
	c.text = t
	c.button_pressed = on
	c.add_theme_font_size_override("font_size", 18)
	c.add_theme_font_override("font", UiTheme.font_semi)
	c.custom_minimum_size = Vector2(0, 44)
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c.toggled.connect(cb)
	p.add_child(c)


func _choice(t: String, opts: Array, cur: int, cb: Callable) -> void:
	var p := _card()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	v.add_child(UiTheme.label(t, 18, UiTheme.TEXT, UiTheme.font_semi))
	# four options do not fit side by side on the phone (two per row), six not even in the menus
	var h: Container
	if opts.size() > 4 or (narrow and opts.size() > 3):
		var g := GridContainer.new()
		g.columns = 2 if narrow else 3
		g.add_theme_constant_override("h_separation", 6)
		g.add_theme_constant_override("v_separation", 6)
		h = g
	else:
		h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	var group := ButtonGroup.new()
	for i in opts.size():
		var b := Button.new()
		b.text = String(opts[i])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == cur
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 46)
		b.add_theme_font_size_override("font_size", 17)
		b.clip_text = true   # long (translated) options must not widen the list
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var idx := i
		b.pressed.connect(func() -> void: cb.call(idx))
		h.add_child(b)


func _slider(t: String, lo: float, hi: float, step: float, cur: float, cb: Callable, percent: bool) -> void:
	var p := _card()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	var l := UiTheme.label(t, 18, UiTheme.TEXT, UiTheme.font_semi)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(l)
	var val := UiTheme.label("", 18, UiTheme.ACCENT, UiTheme.font_title)
	h.add_child(val)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = cur
	s.custom_minimum_size = Vector2(0, 34)
	var fmt := func(x: float) -> String: return ("%d%%" % roundi(x * 100.0)) if percent else ("%.1fx" % x)
	val.text = fmt.call(cur)
	var _changed := func(x: float) -> void:
		val.text = fmt.call(x)
		cb.call(x)
	s.value_changed.connect(_changed)
	v.add_child(s)


func _button(t: String, icon: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = t
	b.icon = UiTheme.icon(icon)
	b.add_theme_constant_override("icon_max_width", 22)
	b.custom_minimum_size = Vector2(0, 54)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.pressed.connect(cb)
	add_child(b)
