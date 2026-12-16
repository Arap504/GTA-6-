class_name Phone
extends Control
## The protagonist's smartphone (the game is paused while it is in hand). Home screen with a
## clock widget, the latest message and the route, and twelve apps: Contacts (calls, taxi,
## mechanic), Messages, Maps, Navigate (GPS destinations), Camera (photo mode + gallery), Bank,
## Vehicles (locate / deliver), Jobs, Bag (inventory), Homes, Stats and Settings.

signal closed
signal map_requested
signal photo_requested
signal layout_requested

const W := 440.0
const H := 830.0
const APPS := [
	["contacts", "Contacts", "users", Color(0.22, 0.72, 0.45)],
	["messages", "Messages", "message-circle", Color(0.25, 0.55, 1.0)],
	["maps", "Maps", "map", Color(0.16, 0.66, 0.7)],
	["gps", "Navigate", "navigation", Color(0.55, 0.4, 1.0)],
	["camera", "Camera", "camera", Color(0.4, 0.42, 0.48)],
	["bank", "Bank", "landmark", Color(0.13, 0.58, 0.4)],
	["vehicles", "Vehicles", "car", Color(1.0, 0.52, 0.2)],
	["jobs", "Jobs", "flag", Color(0.92, 0.28, 0.33)],
	["bag", "Bag", "briefcase", Color(0.82, 0.6, 0.26)],
	["homes", "Homes", "house", Color(0.66, 0.42, 0.95)],
	["stats", "Stats", "trophy", Color(0.9, 0.72, 0.2)],
	["settings", "Settings", "settings", Color(0.46, 0.48, 0.55)],
]
const NAV_CATS := ["hospital", "police", "bank", "atm", "gas", "food", "cafe", "club", "clothing", "barber", "gym",
	"pharmacy", "shop", "dealer", "modshop", "garage", "hotel", "airport", "marina"]

var services: Services
var gps: Gps
var map: MapData
var _dim: ColorRect
var _frame: PanelContainer
var _screen: Control
var _time: Label
var _body: VBoxContainer
var _stack: Array = []        # [[app, arg], ...]
var _app := ""
var _arg: Variant = null
var _tex := {}
var _tw: Tween
var _call_t := 0.0
var _call_lbl: Label
var _thumbs: Array[Texture2D] = []


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiTheme.get_theme()
	_dim = ColorRect.new()
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0, 0, 0, 0.35)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	var _tap_out := func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			close_phone()
	_dim.gui_input.connect(_tap_out)
	add_child(_dim)
	_frame = PanelContainer.new()
	_frame.add_theme_stylebox_override("panel", UiTheme.box(Color(0.015, 0.017, 0.022, 1.0), 58, Color(0.22, 0.24, 0.29), 3))
	_frame.anchor_left = 1.0
	_frame.anchor_right = 1.0
	_frame.anchor_top = 0.5
	_frame.anchor_bottom = 0.5
	_frame.offset_left = -W - 70
	_frame.offset_right = -70
	_frame.offset_top = -H * 0.5
	_frame.offset_bottom = H * 0.5
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_frame)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 9)
	_frame.add_child(margin)
	_screen = Control.new()
	_screen.clip_contents = true
	margin.add_child(_screen)
	var wall := TextureRect.new()
	wall.set_anchors_preset(Control.PRESET_FULL_RECT)
	wall.texture = _wallpaper()
	wall.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wall.stretch_mode = TextureRect.STRETCH_SCALE
	wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wm := ShaderMaterial.new()
	wm.shader = load("res://src/shaders/round_rect.gdshader")
	wm.set_shader_parameter("radius", 49.0)
	wm.set_shader_parameter("rect_size", Vector2(W - 18.0, H - 18.0))
	wall.material = wm
	_screen.add_child(wall)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 22
	col.offset_right = -22
	col.offset_top = 14
	col.offset_bottom = -12
	col.add_theme_constant_override("separation", 8)
	_screen.add_child(col)
	# status bar
	var sb := HBoxContainer.new()
	sb.custom_minimum_size = Vector2(0, 30)
	sb.add_theme_constant_override("separation", 6)
	col.add_child(sb)
	_time = UiTheme.label("", 17, UiTheme.TEXT, UiTheme.font_bold)
	_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb.add_child(_time)
	for ic in ["signal", "wifi", "battery-full"]:
		var t := TextureRect.new()
		t.texture = _icon(ic)
		t.custom_minimum_size = Vector2(18, 18)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sb.add_child(t)
	_body = VBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	col.add_child(_body)
	# navigation bar
	var nb := HBoxContainer.new()
	nb.custom_minimum_size = Vector2(0, 58)
	nb.alignment = BoxContainer.ALIGNMENT_CENTER
	nb.add_theme_constant_override("separation", 46)
	col.add_child(nb)
	nb.add_child(_nav_btn("arrow-left", back))
	nb.add_child(_nav_btn("grip", func() -> void: _go("home", null, true)))
	nb.add_child(_nav_btn("x", close_phone))
	visible = false


func setup(p_services: Services, p_gps: Gps, p_map: MapData) -> void:
	services = p_services
	gps = p_gps
	map = p_map


func _icon(n: String) -> Texture2D:
	var t: Texture2D = _tex.get(n)
	if t == null:
		t = UiTheme.icon(n)
		_tex[n] = t
	return t


static func _wallpaper() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(0.1, 0.12, 0.22))
	g.set_color(1, Color(0.02, 0.025, 0.04))
	g.add_point(0.45, Color(0.05, 0.06, 0.11))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.2, 0.0)
	t.fill_to = Vector2(1.1, 1.0)
	t.width = 128
	t.height = 256
	return t


func _nav_btn(icon: String, cb: Callable) -> Button:
	var b := Button.new()
	b.icon = _icon(icon)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 26)
	b.custom_minimum_size = Vector2(76, 50)
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(1, 1, 1, 0.06), 25))
	b.add_theme_stylebox_override("hover", UiTheme.box(Color(1, 1, 1, 0.12), 25))
	b.add_theme_stylebox_override("pressed", UiTheme.box(Color(1, 1, 1, 0.2), 25))
	b.pressed.connect(cb)
	return b


# ================================================================== open / close / navigation
func open_phone(app := "home", arg: Variant = null) -> void:
	visible = true
	_stack.clear()
	_go(app, arg, true)
	_frame.pivot_offset = Vector2(W * 0.5, H)
	_frame.scale = Vector2(0.96, 0.96)
	_frame.modulate.a = 0.0
	if _tw:
		_tw.kill()
	_tw = create_tween()
	_tw.set_parallel(true)
	_tw.tween_property(_frame, "modulate:a", 1.0, 0.16)
	_tw.tween_property(_frame, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func close_phone() -> void:
	if not visible:
		return
	visible = false
	_thumbs.clear()
	closed.emit()


func back() -> void:
	if _stack.size() <= 1:
		if _app == "home":
			close_phone()
		else:
			_go("home", null, true)
		return
	_stack.pop_back()
	var top: Array = _stack[_stack.size() - 1]
	_stack.pop_back()
	_go(String(top[0]), top[1])


func _go(app: String, arg: Variant = null, reset := false) -> void:
	if reset:
		_stack.clear()
	_stack.append([app, arg])
	_app = app
	_arg = arg
	_call_lbl = null
	for c in _body.get_children():
		c.queue_free()
	match app:
		"home":
			_home()
		"contacts":
			_contacts()
		"contact":
			_contact(String(arg))
		"call":
			_call(String(arg))
		"messages":
			_messages()
		"thread":
			_thread(String(arg))
		"maps":
			close_phone()
			map_requested.emit()
		"gps":
			_navigate()
		"camera":
			_camera()
		"photo":
			_photo(String(arg))
		"bank":
			_bank()
		"vehicles":
			_vehicles()
		"vehicle":
			_vehicle(arg)
		"taxi":
			_taxi()
		"mechanic":
			_mechanic()
		"jobs":
			_jobs()
		"bag":
			_bag()
		"homes":
			_homes()
		"stats":
			_stats()
		"settings":
			_settings()


func _process(dt: float) -> void:
	if not visible:
		return
	if Game.wenv:
		_time.text = Game.wenv.time_string()
	if _call_lbl != null:
		_call_t += dt
		_call_lbl.text = "%02d:%02d" % [int(_call_t) / 60, int(_call_t) % 60]


func _unhandled_input(ev: InputEvent) -> void:
	if not visible:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.physical_keycode:
			KEY_ESCAPE, KEY_BACKSPACE:
				back()
			KEY_P:
				close_phone()
			_:
				return
		get_viewport().set_input_as_handled()


# ================================================================== building blocks
func _header(title: String, sub := "") -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -4)
	_body.add_child(v)
	v.add_child(UiTheme.label(title, 34, UiTheme.TEXT, UiTheme.font_title))
	if sub != "":
		var s := UiTheme.label(sub, 15, UiTheme.TEXT_DIM, UiTheme.font_semi)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(s)


func _scroll() -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 12
	_body.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	sc.add_child(v)
	return v


func _avatar(id: String, d: float) -> Control:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(d, d)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var c := Story.contact_color(id)
	p.add_theme_stylebox_override("panel", UiTheme.box(Color(c.r * 0.35, c.g * 0.35, c.b * 0.35), int(d * 0.5), c, 2))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UiTheme.label(Story.initials(id), int(d * 0.4), Color.WHITE, UiTheme.font_title)
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return p


## A tappable list row: leading control (icon or avatar), title, subtitle and a right-hand tag.
func _row(parent: Control, lead: Control, title: String, sub: String, tag: String, cb: Callable, tag_col := UiTheme.ACCENT) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 70)
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(1, 1, 1, 0.055), 16))
	b.add_theme_stylebox_override("hover", UiTheme.box(Color(1, 1, 1, 0.09), 16))
	b.add_theme_stylebox_override("pressed", UiTheme.box(Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.22), 16, UiTheme.ACCENT))
	b.add_theme_stylebox_override("disabled", UiTheme.box(Color(1, 1, 1, 0.03), 16))
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -14
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	if lead:
		h.add_child(lead)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var l1 := UiTheme.label(title, 19, UiTheme.TEXT, UiTheme.font_semi)
	l1.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(l1)
	if sub != "":
		var l2 := UiTheme.label(sub, 14, UiTheme.TEXT_DIM)
		l2.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l2)
	if tag != "":
		var t := UiTheme.label(tag, 16, tag_col, UiTheme.font_bold)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(t)
	if cb.is_valid():
		b.pressed.connect(cb)
	else:
		b.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(b)
	return b


func _ic(name: String, col: Color, sz := 30.0) -> Control:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(46, 46)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", UiTheme.box(Color(col.r * 0.25, col.g * 0.25, col.b * 0.25, 0.9), 14))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := TextureRect.new()
	t.texture = _icon(name)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.size = Vector2(sz, sz) * 0.85
	t.position = (Vector2(46, 46) - t.size) * 0.5
	t.modulate = col
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(t)
	return p


func _button(parent: Control, text: String, icon: String, cb: Callable, accent := false, disabled := false) -> Button:
	var b := Button.new()
	b.text = text
	if icon != "":
		b.icon = _icon(icon)
		b.add_theme_constant_override("icon_max_width", 22)
	b.custom_minimum_size = Vector2(0, 58)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.disabled = disabled
	if accent:
		var a := UiTheme.ACCENT
		b.add_theme_stylebox_override("normal", UiTheme.box(Color(a.r, a.g, a.b, 0.3), 16, a, 2))
		b.add_theme_stylebox_override("hover", UiTheme.box(Color(a.r, a.g, a.b, 0.42), 16, a, 2))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _card(parent: Control, col := Color(1, 1, 1, 0.06)) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(col, 18))
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	p.add_child(v)
	return v


func _empty(parent: Control, text: String) -> void:
	var l := UiTheme.label(text, 17, UiTheme.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(0, 90)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(l)


func _player_pos() -> Vector3:
	var pl: Player = Game.player
	if pl == null:
		return Vector3.ZERO
	if pl.indoors and Game.main and Game.main.get("interiors"):
		return Game.main.interiors.door_pos
	return pl.global_position


## "Day 3 09:10" (as stored) in the interface language.
func day_time(s: String) -> String:
	if s.begins_with("Day "):
		return tr("Day %s") % s.substr(4)
	return s


# ================================================================== home screen
func _home() -> void:
	var clock := VBoxContainer.new()
	clock.add_theme_constant_override("separation", -10)
	_body.add_child(clock)
	var t := UiTheme.label(Game.wenv.time_string() if Game.wenv else "", 76, UiTheme.TEXT, UiTheme.font_title)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clock.add_child(t)
	var w := int(Game.wenv.weather) if Game.wenv else 0
	var d := UiTheme.label(tr("Day %d  ·  %s  ·  Solmare Bay") % [Game.wenv.day if Game.wenv else Game.day, tr(WorldEnv.WEATHER_NAMES[clampi(w, 0, 4)])], 16, UiTheme.TEXT_DIM, UiTheme.font_semi)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clock.add_child(d)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 8)
	_body.add_child(sp)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 14)
	_body.add_child(grid)
	for a: Array in APPS:
		grid.add_child(_app_icon(a))
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(fill)
	# widgets: route in progress, latest message
	if gps != null and gps.active:
		var rr := _row(_body, _ic("navigation", Color(0.62, 0.45, 1.0)), gps.target_name, tr("Route  ·  %s to go") % Gps.dist_text(gps.remaining), "", func() -> void: _go("gps"))
		rr.custom_minimum_size = Vector2(0, 64)
	if not Game.messages.is_empty():
		var m: Dictionary = Game.messages[0]
		var from := String(m["from"])
		var r := _row(_body, _avatar(from, 42), Story.contact_name(from), String(m["text"]), "NEW" if not m["read"] else "",
			func() -> void: _go("thread", from))
		r.custom_minimum_size = Vector2(0, 64)


func _badge_count(app: String) -> int:
	match app:
		"messages":
			return Game.unread_count()
	return 0


func _app_icon(a: Array) -> Control:
	var id: String = a[0]
	var col: Color = a[3]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.custom_minimum_size = Vector2(78, 0)   # 4 columns + gaps = the 342 px the screen leaves
	var b := Button.new()
	b.custom_minimum_size = Vector2(74, 74)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var top := col.lightened(0.12)
	b.add_theme_stylebox_override("normal", UiTheme.box(top, 22, col.lightened(0.35), 1))
	b.add_theme_stylebox_override("hover", UiTheme.box(top.lightened(0.1), 22, Color.WHITE, 1))
	b.add_theme_stylebox_override("pressed", UiTheme.box(col.darkened(0.2), 22, Color.WHITE, 2))
	b.icon = _icon(String(a[2]))
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 36)
	b.pressed.connect(func() -> void: _go(id))
	v.add_child(b)
	var n := _badge_count(id)
	if n > 0:
		var bd := Label.new()
		bd.text = str(n)
		bd.add_theme_font_size_override("font_size", 15)
		bd.add_theme_font_override("font", UiTheme.font_bold)
		bd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bd.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.DANGER, 13))
		bd.position = Vector2(56, -6)
		bd.size = Vector2(26, 26)
		bd.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(bd)
	# longer (translated) names get a smaller font so the four columns never widen the grid
	var txt := tr(String(a[1]))
	var fs := 14
	while fs > 11 and UiTheme.font_semi.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > 77.0:
		fs -= 1
	var l := UiTheme.label(String(a[1]), fs, UiTheme.TEXT, UiTheme.font_semi)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.clip_text = true
	v.add_child(l)
	return v


# ================================================================== contacts & calls
func _contact_ids() -> Array:
	var ids: Array = []
	for c: String in Game.contacts:
		if not ids.has(c):
			ids.append(c)
	for s in ["garage", "taxi", "bank"]:
		if not ids.has(s):
			ids.append(s)
	return ids


func _contacts() -> void:
	_header("Contacts")
	var list := _scroll()
	for id: String in _contact_ids():
		var info: Dictionary = Story.CONTACTS.get(id, {"name": id, "role": ""})
		var cid := id
		_row(list, _avatar(id, 46), String(info["name"]), String(info.get("role", "")), "", func() -> void: _go("contact", cid))


func _contact(id: String) -> void:
	var info: Dictionary = Story.CONTACTS.get(id, {"name": id, "role": ""})
	var c := CenterContainer.new()
	c.custom_minimum_size = Vector2(0, 150)
	_body.add_child(c)
	c.add_child(_avatar(id, 120))
	var n := UiTheme.label(String(info["name"]), 30, UiTheme.TEXT, UiTheme.font_title)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(n)
	var r := UiTheme.label(String(info.get("role", "")), 16, UiTheme.TEXT_DIM, UiTheme.font_semi)
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(r)
	if Game.relationships.has(id):
		var rel := int(Game.relationships[id])
		var card := _card(_body)
		var hl := HBoxContainer.new()
		card.add_child(hl)
		var rl := UiTheme.label("Relationship", 16, UiTheme.TEXT_DIM, UiTheme.font_semi)
		rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hl.add_child(rl)
		hl.add_child(UiTheme.label(_rel_word(rel), 16, UiTheme.ACCENT, UiTheme.font_bold))
		var pb := ProgressBar.new()
		pb.max_value = 100
		pb.value = rel
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(0, 8)
		pb.add_theme_stylebox_override("background", UiTheme.box(Color(1, 1, 1, 0.08), 4))
		pb.add_theme_stylebox_override("fill", UiTheme.box(Story.contact_color(id), 4))
		card.add_child(pb)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(fill)
	var cid := id
	if id == "taxi":
		_button(_body, "Book a ride", "car", func() -> void: _go("taxi"), true)
	elif id == "garage":
		_button(_body, "Deliver a vehicle", "truck", func() -> void: _go("mechanic"), true)
	else:
		_button(_body, "Call", "phone", func() -> void: _go("call", cid), true)
	_button(_body, "Messages", "message-circle", func() -> void: _go("thread", cid))


static func _rel_word(v: int) -> String:
	if v >= 85:
		return "Family"
	if v >= 65:
		return "Close"
	if v >= 45:
		return "Friendly"
	if v >= 25:
		return "Cool"
	return "Hostile"


func _call(id: String) -> void:
	_call_t = 0.0
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 30)
	_body.add_child(sp)
	var c := CenterContainer.new()
	c.custom_minimum_size = Vector2(0, 150)
	_body.add_child(c)
	c.add_child(_avatar(id, 130))
	var n := UiTheme.label(Story.contact_name(id), 30, UiTheme.TEXT, UiTheme.font_title)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(n)
	_call_lbl = UiTheme.label("00:00", 18, UiTheme.MONEY, UiTheme.font_semi)
	_call_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(_call_lbl)
	var bubble := _card(_body, Color(1, 1, 1, 0.08))
	var line := UiTheme.label("\"" + tr(Story.call_line(id)) + "\"", 18, UiTheme.TEXT, UiTheme.font_body)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bubble.add_child(line)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(fill)
	var end := _button(_body, "End call", "phone", back)
	end.add_theme_stylebox_override("normal", UiTheme.box(Color(0.8, 0.15, 0.15, 0.85), 29))
	end.add_theme_stylebox_override("hover", UiTheme.box(Color(0.9, 0.2, 0.2, 0.95), 29))
	if Game.relationships.has(id):
		Game.relationships[id] = mini(100, int(Game.relationships[id]) + 1)


# ================================================================== messages
func _threads() -> Array:
	var seen := {}
	var out: Array = []
	for m: Dictionary in Game.messages:
		var f := String(m["from"])
		if seen.has(f):
			continue
		seen[f] = true
		out.append(m)
	return out


func _messages() -> void:
	_header("Messages", tr("%d unread") % Game.unread_count() if Game.unread_count() > 0 else "")
	var list := _scroll()
	var th := _threads()
	if th.is_empty():
		_empty(list, "No messages yet.")
	for m: Dictionary in th:
		var f := String(m["from"])
		var unread := false
		for mm: Dictionary in Game.messages:
			if String(mm["from"]) == f and not mm["read"]:
				unread = true
		_row(list, _avatar(f, 46), Story.contact_name(f), String(m["text"]), "●" if unread else String(m["time"]).get_slice(" ", 2),
			func() -> void: _go("thread", f), UiTheme.ACCENT if unread else UiTheme.TEXT_DIM)


func _thread(from: String) -> void:
	_header(Story.contact_name(from), String(Story.CONTACTS.get(from, {}).get("role", "")))
	var list := _scroll()
	var msgs: Array = []
	for m: Dictionary in Game.messages:
		if String(m["from"]) == from:
			msgs.push_front(m)
			m["read"] = true
	if msgs.is_empty():
		_empty(list, tr("No messages with %s yet.") % tr(Story.contact_name(from)))
	for m: Dictionary in msgs:
		var mine := bool(m.get("mine", false))
		var h := HBoxContainer.new()
		h.alignment = BoxContainer.ALIGNMENT_END if mine else BoxContainer.ALIGNMENT_BEGIN
		list.add_child(h)
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UiTheme.box(Color(0.2, 0.42, 0.85, 0.9) if mine else Color(1, 1, 1, 0.1), 18))
		p.custom_minimum_size = Vector2(0, 0)
		h.add_child(p)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 2)
		p.add_child(v)
		var l := UiTheme.label(String(m["text"]), 17, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(300, 0)
		v.add_child(l)
		v.add_child(UiTheme.label(day_time(String(m["time"])), 12, UiTheme.TEXT_DIM))
	Game.money_changed.emit(Game.cash, Game.bank)   # refreshes anything showing the unread count


# ================================================================== navigation
func _navigate() -> void:
	_header("Navigate", "Choose a destination")
	var list := _scroll()
	var p := _player_pos()
	if gps != null and gps.active:
		var _stop := func() -> void:
			gps.clear()
			_go("gps", null, true)
		_row(list, _ic("x", UiTheme.DANGER), "Stop route", "%s  ·  %s" % [tr(gps.target_name), Gps.dist_text(gps.remaining)], "", _stop)
	var home := _home_place()
	if not home.is_empty():
		var hp: Vector3 = home["pos"]
		_row(list, _ic("house", MapData.cat_color("home")), "Home", "%s  ·  %s" % [String(home["name"]), Gps.dist_text(hp.distance_to(p))], "",
			func() -> void: _route(hp, "Home", "home"))   # names stay keys: every display translates them
	if map == null:
		return
	for cat: String in NAV_CATS:
		var arr := map.nearest(cat, p, 1)
		if arr.is_empty():
			continue
		var pl: Dictionary = arr[0]
		var pos: Vector3 = pl["pos"]
		var nm := String(pl["name"])
		var c := cat
		_row(list, _ic(MapData.cat_icon(cat), MapData.cat_color(cat)), MapData.cat_name(cat), "%s  ·  %s" % [nm, Gps.dist_text(pos.distance_to(p))], "",
			func() -> void: _route(pos, nm, c))


func _home_place() -> Dictionary:
	if map == null or Game.home_property == "":
		return {}
	for pl: Dictionary in map.places:
		if String(pl["prop_id"]) == Game.home_property:
			return pl
	return {}


func _route(pos: Vector3, nm: String, cat: String) -> void:
	if gps == null:
		return
	gps.set_target(pos, nm, cat)
	Game.notify.emit(tr("Route set") + "  ·  " + tr(nm), "navigation")
	close_phone()


# ================================================================== camera & gallery
func _camera() -> void:
	_header("Camera", "Nova X2 · photo mode" if Game.flag("phone_pro") else "Photo mode")
	var _open_cam := func() -> void:
		close_phone()
		photo_requested.emit()
	_button(_body, "Open camera", "camera", _open_cam, true)
	var list := _scroll()
	var files := PhotoMode.list_photos()
	if files.is_empty():
		_empty(list, "Your photos will appear here.")
		return
	list.add_child(UiTheme.label(tr("GALLERY  ·  %d") % files.size(), 15, UiTheme.ACCENT, UiTheme.font_bold))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	list.add_child(grid)
	_thumbs.clear()
	for i in mini(files.size(), 12):
		var f: String = files[i]
		var tex := PhotoMode.load_thumb(f)
		if tex == null:
			continue
		_thumbs.append(tex)
		var b := Button.new()
		b.custom_minimum_size = Vector2(192, 108)
		b.icon = tex
		b.expand_icon = true
		b.add_theme_stylebox_override("normal", UiTheme.box(Color(0, 0, 0, 0.3), 10))
		b.pressed.connect(func() -> void: _go("photo", f))
		grid.add_child(b)


func _photo(path: String) -> void:
	_header("Photo", path.get_file())
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		_empty(_body, "Could not open the photo.")
		return
	img.resize(396, maxi(1, int(396.0 * img.get_height() / maxf(1.0, img.get_width()))), Image.INTERPOLATE_BILINEAR)
	var tr := TextureRect.new()
	tr.texture = ImageTexture.create_from_image(img)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(0, 260)
	_body.add_child(tr)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(fill)
	var _del := func() -> void:
		PhotoMode.delete_photo(path)
		back()
	_button(_body, "Delete", "x", _del)


# ================================================================== bank
func _bank() -> void:
	_header("Solmare Savings")
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.box(Color(0.07, 0.3, 0.22), 22, Color(0.35, 0.85, 0.55, 0.6), 2))
	_body.add_child(card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 0)
	card.add_child(cv)
	cv.add_child(UiTheme.label("CHECKING  ·  KAI NAVARRO", 14, Color(1, 1, 1, 0.7), UiTheme.font_bold))
	cv.add_child(UiTheme.label(Game.money_str(Game.bank), 46, Color.WHITE, UiTheme.font_title))
	cv.add_child(UiTheme.label(tr("Cash in wallet  %s") % Game.money_str(Game.cash), 16, Color(1, 1, 1, 0.8), UiTheme.font_semi))
	if Game.owns_property("prop_marina_cafe"):
		var inc := _card(_body, Color(1, 1, 1, 0.05))
		inc.add_child(UiTheme.label("Marina Café  ·  +$1,500 every day at 06:00", 15, UiTheme.MONEY, UiTheme.font_semi))
	_body.add_child(UiTheme.label("RECENT ACTIVITY", 15, UiTheme.ACCENT, UiTheme.font_bold))
	var list := _scroll()
	if Game.ledger.is_empty():
		_empty(list, "No transactions yet.\nDeposit cash at any ATM.")
	for e: Dictionary in Game.ledger:
		var a := int(e["a"])
		var k := String(e.get("k", "out"))
		var icon := "arrow-down" if k == "in" else ("repeat" if k == "xfer" else "credit-card")
		var col := UiTheme.MONEY if k == "in" else (UiTheme.ACCENT if k == "xfer" else UiTheme.TEXT)
		var amount := ("+" if a > 0 else "") + Game.money_str(a)
		_row(list, _ic(icon, col), String(e["text"]), day_time(String(e["t"])), amount, Callable(), col)


# ================================================================== vehicles
func _veh_name(rec: Dictionary) -> String:
	return String(VehicleSpecs.get_spec(String(rec["model"])).get("name", rec["model"]))


func _veh_status(rec: Dictionary) -> String:
	var where := String(rec.get("where", "street"))
	match where:
		"garage":
			return "In your garage"
		"impound":
			return "Impounded  ·  Navarro Motors"
	var p: Vector3 = rec.get("pos", Vector3.ZERO)
	var node: Vehicle = Game.main.garage.nodes.get(String(rec["plate"])) if Game.main else null
	if node != null and is_instance_valid(node):
		p = node.global_position
		if node == (Game.player as Player).vehicle:
			return "You're driving it"
	var d := p.distance_to(_player_pos())
	return tr("Parked  ·  %s  ·  %s") % [map.district_name(p) if map else "", Gps.dist_text(d)]


func _vehicles() -> void:
	_header("Vehicles", tr("%d owned") % Game.owned_vehicles.size())
	var list := _scroll()
	if Game.owned_vehicles.is_empty():
		_empty(list, "You don't own a vehicle yet. Visit a dealership.")
	for rec: Dictionary in Game.owned_vehicles:
		var r := rec
		var lead := Panel.new()
		lead.custom_minimum_size = Vector2(46, 46)
		lead.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		lead.add_theme_stylebox_override("panel", UiTheme.box(rec["color"], 23, Color(1, 1, 1, 0.4), 2))
		lead.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_row(list, lead, "%s  ·  %s" % [_veh_name(rec), String(rec["plate"])], _veh_status(rec), "", func() -> void: _go("vehicle", r))


func _vehicle(rec: Dictionary) -> void:
	_header(_veh_name(rec), "%s  ·  %s" % [String(rec["plate"]), tr(String(VehicleSpecs.get_spec(String(rec["model"])).get("class", "")))])
	var card := _card(_body)
	card.add_child(UiTheme.label(_veh_status(rec), 17, UiTheme.TEXT, UiTheme.font_semi))
	var hp := float(rec.get("health", 1000.0))
	var node: Vehicle = Game.main.garage.nodes.get(String(rec["plate"])) if Game.main else null
	if node != null and is_instance_valid(node):
		hp = node.health
	card.add_child(UiTheme.label(tr("Condition %d%%") % int(clampf(hp / 10.0, 0.0, 100.0)), 15, UiTheme.TEXT_DIM, UiTheme.font_semi))
	var mods: Dictionary = rec.get("mods", {})
	var up := []
	for k: String in ["engine", "brakes", "tires", "armor"]:
		if int(mods.get(k, 0)) > 0:
			up.append("%s %d" % [tr(k.capitalize()), int(mods[k])])
	card.add_child(UiTheme.label(tr("Upgrades: %s") % (", ".join(up) if not up.is_empty() else tr("stock")), 15, UiTheme.TEXT_DIM))
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(fill)
	var where := String(rec.get("where", "street"))
	var target := Vector3.INF
	if where == "street":
		target = rec.get("pos", Vector3.ZERO)
		if node != null and is_instance_valid(node):
			target = node.global_position
	elif map != null:
		var arr := map.nearest("garage" if where == "garage" else "modshop", _player_pos(), 1)
		if not arr.is_empty():
			target = arr[0]["pos"]
	if target != Vector3.INF:
		var tp := target
		var nm := _veh_name(rec)
		_button(_body, "Locate", "locate-fixed", func() -> void: _route(tp, nm, "car"))
	var fee := Services.delivery_fee(rec)
	var why := services.delivery_blocked(rec) if services else "Unavailable"
	var r := rec
	var _deliver := func() -> void:
		close_phone()
		services.deliver(r)
	var b := _button(_body, tr("Deliver to me  %s") % Game.money_str(fee), "truck", _deliver, true, why != "")
	if why != "":
		_body.add_child(UiTheme.label(why, 14, UiTheme.TEXT_DIM))
	b.tooltip_text = why


func _mechanic() -> void:
	_header("Navarro Garage", "We bring your car to you. Impounded cars include the release fee.")
	var list := _scroll()
	if Game.owned_vehicles.is_empty():
		_empty(list, "No vehicles registered to you.")
	for rec: Dictionary in Game.owned_vehicles:
		var r := rec
		var why := services.delivery_blocked(rec) if services else ""
		var b := _row(list, _ic("car", Color(1.0, 0.6, 0.25)), "%s  ·  %s" % [_veh_name(rec), String(rec["plate"])],
			why if why != "" else _veh_status(rec), Game.money_str(Services.delivery_fee(rec)), func() -> void: _go("vehicle", r), UiTheme.MONEY)
		if why != "":
			b.modulate = Color(1, 1, 1, 0.6)


# ================================================================== taxi
func _taxi() -> void:
	_header("Solmare Cabs", "Tap a destination. The fare is charged on arrival.")
	var why := services.taxi_blocked() if services else "Unavailable"
	if why != "":
		_body.add_child(UiTheme.label(why, 16, UiTheme.DANGER, UiTheme.font_semi))
	var list := _scroll()
	var p := _player_pos()
	var dests: Array = []
	if gps != null and gps.active:
		dests.append([gps.target, gps.target_name, "navigation", Color(0.62, 0.45, 1.0)])
	var home := _home_place()
	if not home.is_empty():
		dests.append([home["pos"], "Home", "house", MapData.cat_color("home")])
	if map != null:
		for cat: String in ["hospital", "dealer", "modshop", "clothing", "club", "hotel", "airport", "marina", "bank"]:
			var arr := map.nearest(cat, p, 1)
			if not arr.is_empty():
				dests.append([arr[0]["pos"], String(arr[0]["name"]), MapData.cat_icon(cat), MapData.cat_color(cat)])
	for d: Array in dests:
		var pos: Vector3 = d[0]
		var nm := String(d[1])
		var fare := Services.taxi_fare(p, pos)
		var _ride := func() -> void:
			close_phone()
			services.taxi(pos, nm)
		var b := _row(list, _ic(String(d[2]), d[3]), nm, Gps.dist_text(pos.distance_to(p)), Game.money_str(fare), _ride, UiTheme.MONEY)
		b.disabled = why != ""


# ================================================================== jobs
func _jobs() -> void:
	_header("Jobs")
	var card := _card(_body, Color(0.92, 0.28, 0.33, 0.14))
	card.add_child(UiTheme.label("FREE ROAM", 14, UiTheme.DANGER, UiTheme.font_bold))
	card.add_child(UiTheme.label("Solmare Bay", 28, UiTheme.TEXT, UiTheme.font_title))
	var d := UiTheme.label("Explore the city at your own pace: buy cars and homes, shop, eat out and stay ahead of the police.", 16, UiTheme.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(d)
	var list := _scroll()
	var jobs: Array = Game.main.get_jobs() if Game.main and Game.main.has_method("get_jobs") else []
	if jobs.is_empty():
		_empty(list, "No open jobs right now.\nKeep an eye on your messages.")
	if Game.main.jobs != null and Game.main.jobs.active():
		_row(list, _ic("x", UiTheme.DANGER), "Stop the current job", "", "", func() -> void:
			Game.main.jobs.cancel()
			close_phone())
	for j: Dictionary in jobs:
		var jj := j
		var _pick := func() -> void:
			if jj.has("start"):
				close_phone()
				(jj["start"] as Callable).call()
			elif jj.has("pos"):
				_route(jj["pos"], String(jj["name"]), "job")
		_row(list, _ic(String(j.get("icon", "flag")), UiTheme.DANGER), String(j["name"]), String(j.get("desc", "")),
			Game.money_str(int(j.get("pay", 0))) if int(j.get("pay", 0)) > 0 else "", _pick, UiTheme.MONEY)


# ================================================================== bag
func _bag() -> void:
	_header("Bag")
	var list := _scroll()
	var any := false
	for id: String in Game.inventory:
		var n := int(Game.inventory[id])
		if n <= 0:
			continue
		any = true
		var it := Catalog.find_item(id)
		var nm := String(it.get("name", id.capitalize()))
		var iid := id
		var use := id in ["medkit", "novel"]
		var _use := func() -> void:
			_use_item(iid)
			_go("bag", null)
		_row(list, _ic(String(it.get("icon", "briefcase")), UiTheme.ACCENT2), "%s  ×%d" % [tr(nm), n], _item_hint(id, it),
			"USE" if use else "", _use if use else Callable())
	var gadgets := [["scanner", "Police scanner", "radio"], ["tracker", "Vehicle tracker", "locate-fixed"],
		["city_guide", "City guide", "map"], ["phone_pro", "Nova X2 smartphone", "smartphone"],
		["headphones", "Wireless headphones", "music"], ["dashcam", "Dashcam", "camera"], ["mechanic", "Mechanics manual", "wrench"]]
	var hdr := false
	for g: Array in gadgets:
		if not Game.flag(String(g[0])):
			continue
		if not hdr:
			list.add_child(UiTheme.label("GADGETS", 15, UiTheme.ACCENT, UiTheme.font_bold))
			hdr = true
		any = true
		_row(list, _ic(String(g[2]), UiTheme.ACCENT), String(g[1]), "", "ACTIVE", Callable(), UiTheme.MONEY)
	if not any:
		_empty(list, "Your bag is empty.\nShops sell first aid kits, gadgets and gifts.")


static func _item_hint(id: String, it: Dictionary) -> String:
	match id:
		"medkit":
			return "Heals you fully"
		"novel":
			return "\"The Long Tide\", a harbour noir"
		"bouquet":
			return "A gift for someone special"
	return String(it.get("desc", ""))


func _use_item(id: String) -> void:
	var pl: Player = Game.player
	match id:
		"medkit":
			if pl.health >= 99.0:
				Game.notify.emit("You're already in good shape", "cross")
				return
			pl.heal(true)
			Game.inventory[id] = int(Game.inventory[id]) - 1
			Game.notify.emit("First aid kit used  ·  health restored", "cross")
		"novel":
			var lines := ["The fog came in off the bay like it owned the docks.", "Nobody on Pier 9 ever saw anything. That was the job.",
				"She paid in cash and left before the coffee went cold."]
			Game.notify.emit("\"%s\"" % tr(lines[randi() % lines.size()]), "folder-open")


# ================================================================== homes
func _homes() -> void:
	_header("Homes", "Properties and businesses")
	var list := _scroll()
	if map == null:
		return
	var p := _player_pos()
	var owned: Array = []
	var sale: Array = []
	for pl: Dictionary in map.places:
		var pid := String(pl["prop_id"])
		if pid == "":
			continue
		if Game.owns_property(pid):
			owned.append(pl)
		else:
			sale.append(pl)
	list.add_child(UiTheme.label("OWNED", 15, UiTheme.ACCENT, UiTheme.font_bold))
	for pl: Dictionary in owned:
		var pid := String(pl["prop_id"])
		var pos: Vector3 = pl["pos"]
		var nm := String(pl["name"])
		var tag := "HOME" if pid == Game.home_property else ("+$1,500/day" if pid == "prop_marina_cafe" else "")
		_row(list, _ic("house" if pid != "prop_marina_cafe" else "coffee", MapData.cat_color("home")), nm,
			"%s  ·  %s" % [map.district_name(pos), Gps.dist_text(pos.distance_to(p))], tag, func() -> void: _route(pos, nm, "home"), UiTheme.MONEY)
	if not sale.is_empty():
		list.add_child(UiTheme.label("FOR SALE", 15, UiTheme.ACCENT2, UiTheme.font_bold))
	for pl: Dictionary in sale:
		var pos: Vector3 = pl["pos"]
		var nm := String(pl["name"])
		var bid: int = pl["bid"]
		var price := map.city.buildings[bid].price if bid >= 0 else 0
		_row(list, _ic("key-round", MapData.cat_color("property")), nm, "%s  ·  %s" % [map.district_name(pos), Gps.dist_text(pos.distance_to(p))],
			Game.money_str(price), func() -> void: _route(pos, nm, "property"), UiTheme.MONEY if price <= Game.cash + Game.bank else UiTheme.TEXT_DIM)


# ================================================================== stats
func _stats() -> void:
	_header("Stats", Game.PLAYER_NAME)
	var list := _scroll()
	var s := Game.stats
	var pt := float(s.get("playtime", 0.0))
	var rows := [
		["timer", "Time played", tr("%dh %02dm") % [int(pt / 3600.0), int(pt / 60.0) % 60]],
		["sun", "Days in Solmare", str(Game.wenv.day if Game.wenv else Game.day)],
		["footprints", "Distance on foot", Gps.dist_text(float(s.get("distance_walked", 0.0)))],
		["car", "Distance driven", Gps.dist_text(float(s.get("distance_driven", 0.0)))],
		["banknote", "Money earned", Game.money_str(int(s.get("earned", 0)))],
		["credit-card", "Money spent", Game.money_str(int(s.get("spent", 0)))],
		["siren", "Highest wanted level", tr("%d stars") % int(s.get("wanted_max", 0))],
		["camera", "Photos taken", str(int(s.get("photos", 0)))],
		["car", "Vehicles owned", str(Game.owned_vehicles.size())],
		["house", "Properties owned", str(Game.owned_properties.size())],
		["activity", "Fitness", "%d / 100" % int(float(s.get("fitness", 0.0)))],
	]
	for r: Array in rows:
		_row(list, _ic(String(r[0]), UiTheme.ACCENT2), String(r[1]), "", String(r[2]), Callable(), UiTheme.TEXT)


# ================================================================== settings
func _settings() -> void:
	_header("Settings")
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 12
	_body.add_child(sc)
	var sl := SettingsList.new()
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var _edit := func() -> void:
		close_phone()
		layout_requested.emit()
	sl.edit_layout_requested.connect(_edit)
	sc.add_child(sl)


# ================================================================== test helpers
func test_open(app: String) -> void:
	if not visible:
		open_phone(app)
	else:
		_go(app)
