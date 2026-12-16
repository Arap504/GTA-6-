class_name MapView
extends Control
## Full-screen map (the game is paused while it is open). 2D: the pre-rendered city map with
## pan (drag), pinch / wheel zoom, district and street labels, places by category, the player,
## their vehicles, police and the GPS route. Tap a place to select it and plan a route, tap
## anywhere else to drop a waypoint. 3D: flies the game camera over the real city, with the
## same markers projected into the view.

signal closed

const ZMIN := 0.32
const ZMAX := 6.0
const ROUTE_COL := Color(0.62, 0.45, 1.0)
const LIST_CATS := ["home", "hospital", "police", "bank", "atm", "gas", "food", "cafe", "club", "clothing", "barber",
	"gym", "pharmacy", "shop", "dealer", "modshop", "garage", "hotel", "airport", "marina", "property", "business"]

var map: MapData
var gps: Gps
var zoom := 1.0                    # screen px per map px
var center_px := Vector2(1024, 1024)
var filter := ""
var sel: Dictionary = {}
var mode3d := false
var _canvas: Control
var _side: PanelContainer
var _side_title: Label
var _side_list: VBoxContainer
var _side_scroll: ScrollContainer
var _info: PanelContainer
var _info_icon: TextureRect
var _info_title: Label
var _info_sub: Label
var _info_go: Button
var _info_clear: Button
var _btn_3d: Button
var _btn_rot: VBoxContainer
var _head: Label
var _blocks: Array[Control] = []
var _font: Font
var _font_semi: Font
var _tex := {}
var _touches := {}                 # index -> position
var _tap_start := {}               # index -> [position, msec]
var _moved := 0.0
var _pinch := 0.0
var _twist := 0.0
var _mouse_down := false
var _mouse_moved := 0.0
var _t := 0.0
var _cam_prev := -1
var _c3_center := Vector3.ZERO
var _c3_yaw := 0.0
var _c3_dist := 900.0
var _c3_pitch := -0.95
var _street_cache: Array = []      # [name, mid world pos, angle, length]


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiTheme.get_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = load("res://assets/fonts/Rajdhani-Bold.ttf")
	_font_semi = load("res://assets/fonts/Inter-SemiBold.ttf")
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_canvas.draw.connect(_draw_map)
	_canvas.gui_input.connect(_canvas_input)
	add_child(_canvas)
	_build_ui()
	visible = false


func setup(m: MapData, g: Gps) -> void:
	map = m
	gps = g
	for e in map.city.edge_pts.size():
		var nm := map.city.edge_name[e]
		var cls: int = map.city.edge_cls[e]
		if nm == "" or cls == CityStyle.RC.TUNNEL or map.edge_len[e] < 90.0:
			continue
		var P: PackedVector3Array = map.city.edge_pts[e]
		var mid := P.size() >> 1
		var a := P[maxi(0, mid - 1)]
		var b := P[mini(P.size() - 1, mid + 1)]
		var c := P[mid] if P.size() > 2 else (P[0] + P[P.size() - 1]) * 0.5
		var ang := atan2(b.z - a.z, b.x - a.x)
		if ang > PI * 0.5:
			ang -= PI
		elif ang < -PI * 0.5:
			ang += PI
		_street_cache.append([nm, c, ang, map.edge_len[e]])
	_street_cache.sort_custom(func(x: Array, y: Array) -> bool: return float(x[3]) > float(y[3]))


func _icon(name: String) -> Texture2D:
	var t: Texture2D = _tex.get(name)
	if t == null:
		t = UiTheme.icon(name)
		_tex[name] = t
	return t


# ================================================================== UI
func _build_ui() -> void:
	# header: title + where the player is
	var hv := VBoxContainer.new()
	hv.position = Vector2(36, 22)
	hv.add_theme_constant_override("separation", -4)
	hv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hv)
	var t := UiTheme.label("SOLMARE BAY", 44, UiTheme.TEXT, UiTheme.font_title)
	t.add_theme_constant_override("outline_size", 8)
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	hv.add_child(t)
	_head = UiTheme.label("", 19, UiTheme.TEXT_DIM, UiTheme.font_semi)
	_head.add_theme_constant_override("outline_size", 5)
	_head.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	hv.add_child(_head)

	# places panel (left)
	_side = PanelContainer.new()
	_side.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.035, 0.05, 0.88), 22, Color(1, 1, 1, 0.09)))
	_side.anchor_top = 0.0
	_side.anchor_bottom = 1.0
	_side.offset_left = 28
	_side.offset_right = 28 + 360
	_side.offset_top = 118
	_side.offset_bottom = -28
	add_child(_side)
	_blocks.append(_side)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	_side.add_child(sv)
	_side_title = UiTheme.label("Places", 26, UiTheme.TEXT, UiTheme.font_title)
	sv.add_child(_side_title)
	_side_scroll = ScrollContainer.new()
	_side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side_scroll.scroll_deadzone = 12
	sv.add_child(_side_scroll)
	_side_list = VBoxContainer.new()
	_side_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_list.add_theme_constant_override("separation", 4)
	_side_scroll.add_child(_side_list)

	# tool buttons (right)
	var tools := VBoxContainer.new()
	tools.anchor_left = 1.0
	tools.anchor_right = 1.0
	tools.offset_left = -112
	tools.offset_right = -28
	tools.offset_top = 22
	tools.add_theme_constant_override("separation", 12)
	add_child(tools)
	_blocks.append(tools)
	tools.add_child(_tool("x", close_map, Color(1, 0.4, 0.4)))
	tools.add_child(_tool("plus", func() -> void: _zoom_at(1.5, _canvas.size * 0.5)))
	tools.add_child(_tool("minus", func() -> void: _zoom_at(1.0 / 1.5, _canvas.size * 0.5)))
	tools.add_child(_tool("locate-fixed", _center_player))
	_btn_3d = _tool("", _toggle_3d)
	_btn_3d.text = "3D"
	_btn_3d.add_theme_font_override("font", UiTheme.font_title)
	_btn_3d.add_theme_font_size_override("font_size", 30)
	tools.add_child(_btn_3d)
	_btn_rot = VBoxContainer.new()
	_btn_rot.add_theme_constant_override("separation", 12)
	_btn_rot.visible = false
	_btn_rot.add_child(_tool("rotate-ccw", func() -> void: _c3_yaw += 0.5))
	_btn_rot.add_child(_tool("refresh-cw", func() -> void: _c3_yaw -= 0.5))
	tools.add_child(_btn_rot)

	# selection / route panel (bottom centre)
	_info = PanelContainer.new()
	_info.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.035, 0.05, 0.9), 20, Color(1, 1, 1, 0.1)))
	_info.anchor_left = 0.5
	_info.anchor_right = 0.5
	_info.anchor_top = 1.0
	_info.anchor_bottom = 1.0
	_info.offset_left = -300
	_info.offset_right = 380
	_info.offset_top = -132
	_info.offset_bottom = -26
	_info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_info)
	_blocks.append(_info)
	var ih := HBoxContainer.new()
	ih.add_theme_constant_override("separation", 16)
	_info.add_child(ih)
	_info_icon = TextureRect.new()
	_info_icon.custom_minimum_size = Vector2(46, 46)
	_info_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_info_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_info_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ih.add_child(_info_icon)
	var iv := VBoxContainer.new()
	iv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	iv.alignment = BoxContainer.ALIGNMENT_CENTER
	iv.add_theme_constant_override("separation", 0)
	ih.add_child(iv)
	_info_title = UiTheme.label("", 26, UiTheme.TEXT, UiTheme.font_title)
	_info_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	iv.add_child(_info_title)
	_info_sub = UiTheme.label("", 17, UiTheme.TEXT_DIM, UiTheme.font_semi)
	_info_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	iv.add_child(_info_sub)
	_info_clear = Button.new()
	_info_clear.text = "Clear"
	_info_clear.icon = _icon("x")
	_info_clear.add_theme_constant_override("icon_max_width", 22)
	_info_clear.custom_minimum_size = Vector2(130, 64)
	_info_clear.pressed.connect(_clear_route)
	ih.add_child(_info_clear)
	_info_go = Button.new()
	_info_go.text = "Route"
	_info_go.icon = _icon("navigation")
	_info_go.add_theme_constant_override("icon_max_width", 22)
	_info_go.custom_minimum_size = Vector2(150, 64)
	_info_go.add_theme_stylebox_override("normal", UiTheme.box(Color(ROUTE_COL.r, ROUTE_COL.g, ROUTE_COL.b, 0.3), 14, ROUTE_COL, 2))
	_info_go.add_theme_stylebox_override("hover", UiTheme.box(Color(ROUTE_COL.r, ROUTE_COL.g, ROUTE_COL.b, 0.42), 14, ROUTE_COL, 2))
	_info_go.pressed.connect(_route_to_sel)
	ih.add_child(_info_go)


func _tool(icon: String, cb: Callable, tint := Color.WHITE) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(84, 84)
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	if icon != "":
		b.icon = _icon(icon)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = false
		b.add_theme_constant_override("icon_max_width", 34)
		b.add_theme_color_override("icon_normal_color", tint)
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(0.03, 0.035, 0.05, 0.85), 42, Color(1, 1, 1, 0.14)))
	b.add_theme_stylebox_override("hover", UiTheme.box(Color(0.08, 0.09, 0.12, 0.9), 42, Color(1, 1, 1, 0.3)))
	b.add_theme_stylebox_override("pressed", UiTheme.box(Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.35), 42, UiTheme.ACCENT))
	b.pressed.connect(cb)
	return b


func open_map(focus := Vector3.INF) -> void:
	if map == null or map.tex == null:
		return
	visible = true
	sel = {}
	var p := _player_pos()
	center_px = MapData.to_px(p if focus == Vector3.INF else focus)
	zoom = 1.15
	filter = ""
	_show_categories()
	_update_info()
	_head.text = "%s  ·  %s" % [map.district_name(p), Game.wenv.time_string() if Game.wenv else ""]
	_canvas.queue_redraw()


func close_map() -> void:
	if not visible:
		return
	if mode3d:
		_toggle_3d()
	visible = false
	closed.emit()


func _player_pos() -> Vector3:
	var pl: Player = Game.player
	if pl == null:
		return Vector3.ZERO
	if pl.indoors and Game.main and Game.main.get("interiors"):
		return Game.main.interiors.door_pos
	return pl.global_position


func _center_player() -> void:
	if mode3d:
		_c3_center = _player_pos()
	else:
		center_px = MapData.to_px(_player_pos())
	_canvas.queue_redraw()


# ------------------------------------------------------------------ places list
func _clear_list() -> void:
	for c in _side_list.get_children():
		c.queue_free()


func _row(icon: String, col: Color, title: String, sub: String, cb: Callable, hi := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 62)
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(1, 1, 1, 0.07 if hi else 0.035), 12, Color(col.r, col.g, col.b, 0.5) if hi else Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", UiTheme.box(Color(1, 1, 1, 0.08), 12))
	b.add_theme_stylebox_override("pressed", UiTheme.box(Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.25), 12, UiTheme.ACCENT))
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -12
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	var ic := TextureRect.new()
	ic.texture = _icon(icon)
	ic.custom_minimum_size = Vector2(26, 26)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ic.modulate = col
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(ic)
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
		var l2 := UiTheme.label(sub, 15, UiTheme.TEXT_DIM)
		l2.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l2)
	b.pressed.connect(cb)
	return b


func _show_categories() -> void:
	_clear_list()
	_side_title.text = "Places"
	filter = ""
	var p := _player_pos()
	if gps != null and gps.active:
		_side_list.add_child(_row("navigation", ROUTE_COL, gps.target_name, tr("Route") + "  ·  " + Gps.dist_text(gps.remaining),
			func() -> void: _focus(gps.target), true))
	for cat: String in LIST_CATS:
		var arr := _places_of(cat)
		if arr.is_empty():
			continue
		var near: Dictionary = arr[0]
		var d := (near["pos"] as Vector3).distance_to(p)
		var c := cat
		var sub := tr("%d  ·  nearest %s") % [arr.size(), Gps.dist_text(d)] if arr.size() > 1 else "%s  ·  %s" % [tr(String(near["name"])), Gps.dist_text(d)]
		_side_list.add_child(_row(MapData.cat_icon(cat), MapData.cat_color(cat), MapData.cat_name(cat), sub,
			func() -> void: _show_cat(c)))


func _places_of(cat: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pl: Dictionary in map.places:
		var c := _cat_of(pl)
		if c == cat:
			out.append(pl)
	var p := _player_pos()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["pos"] as Vector3).distance_squared_to(p) < (b["pos"] as Vector3).distance_squared_to(p))
	return out


func _cat_of(pl: Dictionary) -> String:
	var c := String(pl["cat"])
	if (c == "property" or c == "business") and Game.owns_property(String(pl["prop_id"])):
		return "home" if c == "property" else "business"
	return c


func _show_cat(cat: String) -> void:
	_clear_list()
	filter = cat
	_side_title.text = MapData.cat_name(cat)
	_side_list.add_child(_row("arrow-left", UiTheme.TEXT_DIM, "All places", "", _show_categories))
	var p := _player_pos()
	var arr := _places_of(cat)
	for i in mini(arr.size(), 24):
		var pl: Dictionary = arr[i]
		var d := (pl["pos"] as Vector3).distance_to(p)
		var plc := pl
		var st := map.street_at(pl["pos"], 45.0)
		_side_list.add_child(_row(MapData.cat_icon(cat), MapData.cat_color(cat), String(pl["name"]),
			"%s  ·  %s" % [st if st != "" else map.district_name(pl["pos"]), Gps.dist_text(d)], func() -> void: _select(plc, true)))
	if not arr.is_empty() and sel.is_empty():
		var first: Dictionary = arr[0]
		_focus(first["pos"], false)
	_canvas.queue_redraw()


func _select(pl: Dictionary, focus := false) -> void:
	sel = pl
	if focus:
		_focus(pl["pos"], false)
	_update_info()
	_canvas.queue_redraw()


func _focus(p: Vector3, zoom_in := true) -> void:
	if mode3d:
		_c3_center = p
	else:
		center_px = MapData.to_px(p)
		if zoom_in:
			zoom = maxf(zoom, 1.6)
	_canvas.queue_redraw()


func _update_info() -> void:
	var p := _player_pos()
	if not sel.is_empty():
		var cat := _cat_of(sel)
		_info.visible = true
		_info_icon.texture = _icon(MapData.cat_icon(cat))
		_info_icon.modulate = MapData.cat_color(cat)
		_info_title.text = String(sel["name"])
		var extra := ""
		if cat == "property":
			var bid: int = sel["bid"]
			if bid >= 0:
				extra = "  ·  " + tr("for sale %s") % Game.money_str(map.city.buildings[bid].price)
		_info_sub.text = "%s  ·  %s  ·  %s%s" % [MapData.cat_name(cat), map.district_name(sel["pos"]),
			Gps.dist_text((sel["pos"] as Vector3).distance_to(p)), extra]
		_info_go.visible = true
		_info_clear.visible = gps != null and gps.active
		return
	if gps != null and gps.active:
		_info.visible = true
		_info_icon.texture = _icon("navigation")
		_info_icon.modulate = ROUTE_COL
		_info_title.text = gps.target_name
		_info_sub.text = tr("%s  ·  %s to go") % [map.district_name(gps.target), Gps.dist_text(gps.remaining)]
		_info_go.visible = false
		_info_clear.visible = true
		return
	_info.visible = true
	_info_icon.texture = _icon("map-pin")
	_info_icon.modulate = UiTheme.TEXT_DIM
	_info_title.text = "Tap the map to set a waypoint"
	_info_sub.text = "Pick a place on the left for directions"
	_info_go.visible = false
	_info_clear.visible = false


func _route_to_sel() -> void:
	if sel.is_empty() or gps == null:
		return
	gps.set_target(sel["pos"], String(sel["name"]), _cat_of(sel))
	sel = {}
	_update_info()
	if filter == "":
		_show_categories()
	_canvas.queue_redraw()


func _clear_route() -> void:
	if gps != null:
		gps.clear()
	_update_info()
	if filter == "":
		_show_categories()
	_canvas.queue_redraw()


# ================================================================== input
func _over_ui(p: Vector2) -> bool:
	for c in _blocks:
		if c.visible and c.get_global_rect().has_point(p):
			return true
	return false


func _input(ev: InputEvent) -> void:
	if not visible:
		return
	if ev is InputEventScreenTouch:
		if ev.pressed:
			if _over_ui(ev.position):
				return
			_touches[ev.index] = ev.position
			_tap_start[ev.index] = [ev.position, Time.get_ticks_msec()]
			if _touches.size() == 1:
				_moved = 0.0
			_pinch = _touch_span()
			_twist = _touch_angle()
		else:
			if _touches.has(ev.index):
				var st: Array = _tap_start.get(ev.index, [])
				if _touches.size() == 1 and _moved < 18.0 and not st.is_empty() and Time.get_ticks_msec() - int(st[1]) < 450:
					_tap(ev.position)
				_touches.erase(ev.index)
				_tap_start.erase(ev.index)
				_pinch = _touch_span()
				_twist = _touch_angle()
	elif ev is InputEventScreenDrag:
		if not _touches.has(ev.index):
			return
		_touches[ev.index] = ev.position
		if _touches.size() == 1:
			_moved += ev.relative.length()
			_pan(ev.relative)
		elif _touches.size() >= 2:
			_moved += 100.0
			var span := _touch_span()
			if _pinch > 1.0 and span > 1.0:
				_zoom_at(span / _pinch, _touch_mid())
			_pinch = span
			var ang := _touch_angle()
			if mode3d:
				_c3_yaw += wrapf(ang - _twist, -PI, PI)
			_twist = ang
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.physical_keycode:
			KEY_ESCAPE, KEY_M, KEY_BACKSPACE:
				close_map()
			KEY_EQUAL, KEY_KP_ADD:
				_zoom_at(1.4, _canvas.size * 0.5)
			KEY_MINUS, KEY_KP_SUBTRACT:
				_zoom_at(1.0 / 1.4, _canvas.size * 0.5)
			_:
				return
		get_viewport().set_input_as_handled()


func _touch_span() -> float:
	if _touches.size() < 2:
		return 0.0
	var v: Array = _touches.values()
	return (v[0] as Vector2).distance_to(v[1])


func _touch_angle() -> float:
	if _touches.size() < 2:
		return 0.0
	var v: Array = _touches.values()
	var d: Vector2 = v[1] - v[0]
	return d.angle()


func _touch_mid() -> Vector2:
	var v: Array = _touches.values()
	return ((v[0] as Vector2) + (v[1] as Vector2)) * 0.5


func _canvas_input(ev: InputEvent) -> void:
	# desktop mouse (touch screens are handled in _input; skip the mouse events emulated from touch)
	if ev.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if ev is InputEventMouseButton:
		match ev.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if ev.pressed:
					_zoom_at(1.18, ev.position)
			MOUSE_BUTTON_WHEEL_DOWN:
				if ev.pressed:
					_zoom_at(1.0 / 1.18, ev.position)
			MOUSE_BUTTON_LEFT:
				if ev.pressed:
					_mouse_down = true
					_mouse_moved = 0.0
				else:
					if _mouse_down and _mouse_moved < 8.0:
						_tap(ev.position)
					_mouse_down = false
	elif ev is InputEventMouseMotion and _mouse_down:
		_mouse_moved += ev.relative.length()
		_pan(ev.relative)


func _pan(rel: Vector2) -> void:
	if mode3d:
		var k := _c3_dist / 650.0
		var r := Vector3(cos(_c3_yaw), 0, -sin(_c3_yaw))
		var f := Vector3(-sin(_c3_yaw), 0, -cos(_c3_yaw))
		_c3_center += r * (-rel.x * k) + f * (rel.y * k)
		_c3_center.x = clampf(_c3_center.x, -3000.0, 3000.0)
		_c3_center.z = clampf(_c3_center.z, -3000.0, 3000.0)
	else:
		center_px -= rel / zoom
		center_px = center_px.clamp(Vector2.ZERO, Vector2(MapData.SIZE, MapData.SIZE))
	_canvas.queue_redraw()


func _zoom_at(f: float, at: Vector2) -> void:
	if mode3d:
		_c3_dist = clampf(_c3_dist / f, 140.0, 2600.0)
		return
	var nz := clampf(zoom * f, ZMIN, ZMAX)
	var half := _canvas.size * 0.5
	# keep the map point under `at` in place
	var mp := center_px + (at - half) / zoom
	zoom = nz
	center_px = mp - (at - half) / zoom
	center_px = center_px.clamp(Vector2.ZERO, Vector2(MapData.SIZE, MapData.SIZE))
	_canvas.queue_redraw()


func _w2s(p: Vector3) -> Vector2:
	if mode3d:
		var cam := get_viewport().get_camera_3d()
		if cam == null or cam.is_position_behind(p):
			return Vector2(-9999, -9999)
		return cam.unproject_position(p)
	return _canvas.size * 0.5 + (MapData.to_px(p) - center_px) * zoom


func _s2w(s: Vector2) -> Vector3:
	if mode3d:
		var cam := get_viewport().get_camera_3d()
		var o := cam.project_ray_origin(s)
		var d := cam.project_ray_normal(s)
		if d.y > -0.01:
			return Vector3.INF
		var t := (o.y - CityData.BASE_H) / -d.y
		return o + d * t
	return MapData.to_world(center_px + (s - _canvas.size * 0.5) / zoom)


func _tap(s: Vector2) -> void:
	# a place icon under the finger?
	var best := {}
	var bd := 30.0
	for pl: Dictionary in map.places:
		if not _shown(pl):
			continue
		var q := _w2s(pl["pos"])
		var d := q.distance_to(s)
		if d < bd:
			bd = d
			best = pl
	if not best.is_empty():
		_select(best)
		return
	if gps != null and gps.active and _w2s(gps.target).distance_to(s) < 30.0:
		sel = {}
		_update_info()
		return
	var w := _s2w(s)
	if w == Vector3.INF or gps == null:
		return
	sel = {}
	gps.set_target(w, "Waypoint")   # translated where shown
	_update_info()
	if filter == "":
		_show_categories()
	_canvas.queue_redraw()


# ================================================================== 3D view
func _toggle_3d() -> void:
	var cam: CamRig = Game.main.cam if Game.main else null
	if cam == null:
		return
	var pl: Player = Game.player
	if not mode3d and pl != null and pl.indoors:
		Game.notify.emit("3D view is not available indoors", "info")
		return
	mode3d = not mode3d
	_btn_3d.text = "2D" if mode3d else "3D"
	_btn_rot.visible = mode3d
	if mode3d:
		_cam_prev = cam.mode
		cam.mode = CamRig.Mode.FREE
		_c3_center = MapData.to_world(center_px)
		_c3_center.y = CityData.BASE_H
		_c3_dist = clampf(1100.0 / zoom, 160.0, 2600.0)
		_c3_yaw = 0.0
	else:
		center_px = MapData.to_px(_c3_center)
		zoom = clampf(1100.0 / _c3_dist, ZMIN, ZMAX)
		if _cam_prev >= 0:
			cam.set_mode(_cam_prev)
	_canvas.queue_redraw()


func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	if mode3d:
		var cam: CamRig = Game.main.cam
		var b := Basis(Vector3.UP, _c3_yaw) * Basis(Vector3.RIGHT, _c3_pitch)
		var pos := _c3_center + b.z * _c3_dist
		cam.camera.global_transform = Transform3D(b, pos)
		cam.camera.fov = 50.0
	_canvas.queue_redraw()


# ================================================================== drawing
const MAJOR := ["home", "business", "property", "hospital", "police", "bank", "dealer", "modshop", "garage", "club",
	"airport", "marina", "office", "warehouse", "hotel"]

func _shown(pl: Dictionary) -> bool:
	var c := _cat_of(pl)
	if filter != "":
		return c == filter
	if c in ["home", "business"]:
		return true
	# the overview keeps to landmarks and services; shops appear as you zoom in
	if not mode3d and zoom < 1.7 and c not in MAJOR:
		return false
	if Game.flag("city_guide"):
		return true
	return c in Minimap.BASE_ICONS


func _draw_map() -> void:
	if map == null or map.tex == null:
		return
	var vs := _canvas.size
	if not mode3d:
		_canvas.draw_rect(Rect2(Vector2.ZERO, vs), Color(0.03, 0.075, 0.13))
		var origin := vs * 0.5 - center_px * zoom
		_canvas.draw_set_transform(origin, 0.0, Vector2(zoom, zoom))
		_canvas.draw_texture(map.tex, Vector2.ZERO)
		_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_canvas.draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.12))
	else:
		_canvas.draw_rect(Rect2(Vector2.ZERO, Vector2(vs.x, 150)), Color(0, 0, 0, 0.25))
	_draw_labels(vs)
	_draw_route()
	var taken := {}
	# places
	var big := zoom >= 0.9 or mode3d
	var r := 15.0 if big else 11.0
	for pl: Dictionary in map.places:
		if not _shown(pl):
			continue
		var q := _w2s(pl["pos"])
		if q.x < -20 or q.y < -20 or q.x > vs.x + 20 or q.y > vs.y + 20:
			continue
		var cell := Vector2i(int(q.x / (r * 2.3)), int(q.y / (r * 2.3)))
		if taken.has(cell) and pl != sel:
			continue
		taken[cell] = true
		var cat := _cat_of(pl)
		_badge(q, r, MapData.cat_icon(cat), MapData.cat_color(cat), pl == sel)
	# the player's vehicles
	var tracker: bool = Game.flag("tracker")
	var pp := _player_pos()
	for rec: Dictionary in Game.owned_vehicles:
		if String(rec.get("where", "street")) != "street":
			continue
		var vp: Vector3 = rec.get("pos", Vector3.ZERO)
		var node: Vehicle = Game.main.garage.nodes.get(String(rec["plate"])) if Game.main and Game.main.get("garage") else null
		if node != null and is_instance_valid(node):
			if node == (Game.player as Player).vehicle:
				continue
			vp = node.global_position
		if tracker or vp.distance_to(pp) < 400.0:
			_badge(_w2s(vp), 13.0, "car", Color(0.55, 0.85, 1.0), false)
	# police
	if Game.police and (Game.wanted > 0 or Game.flag("scanner")):
		var blink := fmod(_t, 0.7) < 0.35
		for v in (Game.police as Police).unit_vehicles():
			if is_instance_valid(v):
				var q2 := _w2s(v.global_position)
				_canvas.draw_circle(q2, 8.0, Color(0, 0, 0, 0.6))
				_canvas.draw_circle(q2, 6.0, Color(1, 0.2, 0.2) if blink else Color(0.25, 0.45, 1.0))
	# destination
	if gps != null and gps.active:
		var tp := _w2s(gps.target)
		_canvas.draw_circle(tp + Vector2(0, 2), 19.0, Color(0, 0, 0, 0.45))
		_canvas.draw_circle(tp, 17.0, ROUTE_COL)
		_canvas.draw_arc(tp, 17.0, 0.0, TAU, 32, Color.WHITE, 2.0, true)
		_canvas.draw_texture_rect(_icon("map-pin"), Rect2(tp - Vector2(11, 11), Vector2(22, 22)), false, Color.WHITE)
	# the player
	var pl2: Player = Game.player
	if pl2 != null:
		var at := _w2s(pp)
		var facing := pl2.facing
		if pl2.state == Player.St.VEHICLE and pl2.vehicle:
			facing = pl2.vehicle.global_rotation.y
		var a := -facing
		if mode3d:
			a = _c3_yaw - facing
		var pulse := 0.5 + 0.5 * sin(_t * 4.0)
		_canvas.draw_circle(at, 22.0 + pulse * 6.0, Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.16))
		var tri := PackedVector2Array([Vector2(0, -15), Vector2(11, 12), Vector2(0, 6), Vector2(-11, 12)])
		var o1 := PackedVector2Array()
		var o2 := PackedVector2Array()
		for v2 in tri:
			o1.append((v2 * 1.3).rotated(a) + at)
			o2.append(v2.rotated(a) + at)
		_canvas.draw_colored_polygon(o1, Color(0.02, 0.03, 0.05, 0.9))
		_canvas.draw_colored_polygon(o2, Color.WHITE)
	# scale bar (2D)
	if not mode3d:
		var m_per_px := 1.0 / (MapData.PX * zoom)
		var nice := [50.0, 100.0, 200.0, 250.0, 500.0, 1000.0, 2000.0]
		var len_m := 100.0
		for n: float in nice:
			if n / m_per_px > 70.0:
				len_m = n
				break
		var lp := len_m / m_per_px
		var o := Vector2(vs.x - 140 - lp, vs.y - 40)
		_canvas.draw_line(o, o + Vector2(lp, 0), Color(1, 1, 1, 0.8), 3.0)
		_canvas.draw_line(o, o + Vector2(0, -8), Color(1, 1, 1, 0.8), 2.0)
		_canvas.draw_line(o + Vector2(lp, 0), o + Vector2(lp, -8), Color(1, 1, 1, 0.8), 2.0)
		_canvas.draw_string_outline(_font_semi, o + Vector2(0, -14), Gps.dist_text(len_m), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color(0, 0, 0, 0.7))
		_canvas.draw_string(_font_semi, o + Vector2(0, -14), Gps.dist_text(len_m), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.9))


func _badge(q: Vector2, r: float, icon: String, col: Color, hi: bool) -> void:
	if hi:
		var pulse := 0.5 + 0.5 * sin(_t * 5.0)
		_canvas.draw_circle(q, r + 8.0 + pulse * 4.0, Color(col.r, col.g, col.b, 0.25))
	_canvas.draw_circle(q + Vector2(0, 1.5), r + 1.5, Color(0, 0, 0, 0.45))
	_canvas.draw_circle(q, r, Color(0.03, 0.035, 0.05, 0.92))
	_canvas.draw_arc(q, r, 0.0, TAU, 28, Color(col.r, col.g, col.b, 0.9), 2.0, true)
	var s := r * 1.15
	_canvas.draw_texture_rect(_icon(icon), Rect2(q - Vector2(s, s) * 0.5, Vector2(s, s)), false, col)


func _draw_route() -> void:
	if gps == null or not gps.active or gps.route.size() < 2:
		return
	var pts := PackedVector2Array()
	for i in range(maxi(0, gps._seg), gps.route.size()):
		pts.append(_w2s(gps.route[i]))
	if pts.size() < 2:
		return
	var w := clampf(zoom * 5.0, 4.0, 10.0) if not mode3d else 6.0
	_canvas.draw_polyline(pts, Color(0.02, 0.03, 0.06, 0.85), w + 4.0, true)
	_canvas.draw_polyline(pts, ROUTE_COL, w, true)


func _draw_labels(vs: Vector2) -> void:
	# districts at low zoom
	if mode3d or zoom < 2.2:
		for dl: Array in map.district_labels:
			var q := _w2s(dl[1])
			var dn := String(dl[0])
			var txt := Lang.upper(tr(dn)) if tr(dn) != dn else dn.to_upper()
			var fs := int(clampf(12.0 + zoom * 11.0, 17.0, 30.0)) if not mode3d else 24
			var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var o := q - Vector2(w * 0.5, 0)
			_canvas.draw_string_outline(_font, o, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 7, Color(0, 0, 0, 0.55))
			_canvas.draw_string(_font, o, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.62))
	# streets when zoomed in
	if mode3d or zoom < 1.35:
		return
	var placed: Array[Rect2] = []
	var names := {}               # street name -> screen positions already labelled
	for sc: Array in _street_cache:
		var q := _w2s(sc[1])
		if q.x < 0 or q.y < 0 or q.x > vs.x or q.y > vs.y:
			continue
		var nm := String(sc[0])
		var fs := 15
		var w := _font_semi.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if w > float(sc[3]) * MapData.PX * zoom * 0.9:
			continue
		var rect := Rect2(q - Vector2(w * 0.5 + 10, 16), Vector2(w + 20, 32))
		var clash := false
		for r2 in placed:
			if r2.intersects(rect):
				clash = true
				break
		if clash:
			continue
		var near := false
		for o: Vector2 in names.get(nm, []):
			if o.distance_to(q) < 380.0:
				near = true
				break
		if near:
			continue
		if not names.has(nm):
			names[nm] = []
		(names[nm] as Array).append(q)
		placed.append(rect)
		var ang: float = sc[2]
		_canvas.draw_set_transform(q, ang, Vector2.ONE)
		_canvas.draw_string_outline(_font_semi, Vector2(-w * 0.5, 5), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.02, 0.03, 0.05, 0.9))
		_canvas.draw_string(_font_semi, Vector2(-w * 0.5, 5), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.9, 0.92, 0.95, 0.95))
		_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
