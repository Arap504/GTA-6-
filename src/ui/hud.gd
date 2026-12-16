class_name Hud
extends CanvasLayer
## In-game HUD: clock & money, health/armour, wanted stars, notifications, interaction prompt,
## subtitles / mission objective, FPS meter and the touch controls.

var touch: TouchControls
var root: Control
var lbl_time: Label
var lbl_cash: Label
var lbl_bank: Label
var lbl_fps: Label
var lbl_prompt: Label
var prompt_panel: PanelContainer
var lbl_objective: Label
var lbl_subtitle: Label
var sub_panel: PanelContainer
var bar_health: HudBar
var bar_armor: HudBar
var stars: HBoxContainer
var toast_box: VBoxContainer
var minimap_slot: Control
var speedo: Speedo
var _prompt_t := 0.0
var interact_text := ""      # set by the interaction system (doors, shops, ATMs ...)
var top_right: Control
var _sub_t := 0.0
var _toasts: Array = []
var _star_t := 0.0
var _blink := 0.0
var veil: ColorRect
var big: Label
var _veil_tw: Tween
var _big_tw: Tween
var minimap: Minimap
var nav_panel: PanelContainer
var _nav_icon: TextureRect
var _nav_dist: Label
var _nav_text: Label
var _nav_sub: Label
var overlay: CanvasLayer
var map_view: MapView
var phone: Phone
var photo: PhotoMode
var _layout_bar: PanelContainer


func _ready() -> void:
	layer = 10
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiTheme.get_theme()
	add_child(root)

	touch = TouchControls.new()
	root.add_child(touch)

	# --- top right: clock, money
	var tr := VBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.position = Vector2(-330, 18)
	tr.size = Vector2(310, 120)
	tr.alignment = BoxContainer.ALIGNMENT_BEGIN
	tr.add_theme_constant_override("separation", 0)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tr)
	top_right = tr
	lbl_time = UiTheme.label("09:00", 30, UiTheme.TEXT, UiTheme.font_title)
	lbl_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl_time.add_theme_constant_override("outline_size", 6)
	lbl_time.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	tr.add_child(lbl_time)
	lbl_cash = UiTheme.label("$0", 34, UiTheme.MONEY, UiTheme.font_title)
	lbl_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl_cash.add_theme_constant_override("outline_size", 7)
	lbl_cash.add_theme_color_override("font_outline_color", Color(0, 0.08, 0.02, 0.75))
	tr.add_child(lbl_cash)
	lbl_bank = UiTheme.label("Bank $0", 18, UiTheme.TEXT_DIM, UiTheme.font_semi)
	lbl_bank.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl_bank.add_theme_constant_override("outline_size", 4)
	lbl_bank.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	tr.add_child(lbl_bank)
	stars = HBoxContainer.new()
	stars.alignment = BoxContainer.ALIGNMENT_END
	stars.add_theme_constant_override("separation", 4)
	for i in 5:
		var s := TextureRect.new()
		s.texture = UiTheme.icon("star")
		s.custom_minimum_size = Vector2(30, 30)
		s.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		s.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		s.modulate = Color(1, 1, 1, 0.0)
		stars.add_child(s)
	tr.add_child(stars)

	# --- top left: minimap, health/armour, district & street
	minimap_slot = Control.new()
	minimap_slot.position = Vector2(24, 22)
	minimap_slot.size = Vector2(Minimap.DIAM, Minimap.DIAM)
	minimap_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(minimap_slot)
	minimap = Minimap.new()
	minimap_slot.add_child(minimap)
	bar_health = _bar(Color(0.36, 0.86, 0.46))
	bar_health.position = Vector2(30, 22 + Minimap.DIAM + 6)
	root.add_child(bar_health)
	bar_armor = _bar(Color(0.36, 0.7, 1.0))
	bar_armor.position = Vector2(30 + 116, 22 + Minimap.DIAM + 6)
	root.add_child(bar_armor)

	lbl_fps = UiTheme.label("", 16, Color(1, 1, 1, 0.75), UiTheme.font_semi)
	lbl_fps.anchor_top = 1.0
	lbl_fps.anchor_bottom = 1.0
	lbl_fps.offset_left = 24
	lbl_fps.offset_top = -66
	lbl_fps.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(lbl_fps)

	# --- turn-by-turn guidance next to the minimap
	nav_panel = PanelContainer.new()
	nav_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.04, 0.06, 0.8), 16, Color(0.62, 0.45, 1.0, 0.45)))
	nav_panel.position = Vector2(24, 22 + Minimap.DIAM + 58)
	nav_panel.custom_minimum_size = Vector2(380, 0)
	nav_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nh := HBoxContainer.new()
	nh.add_theme_constant_override("separation", 14)
	nav_panel.add_child(nh)
	_nav_icon = TextureRect.new()
	_nav_icon.custom_minimum_size = Vector2(46, 46)
	_nav_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_nav_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_nav_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_nav_icon.modulate = Color(0.75, 0.62, 1.0)
	nh.add_child(_nav_icon)
	var nv := VBoxContainer.new()
	nv.add_theme_constant_override("separation", -2)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nh.add_child(nv)
	_nav_dist = UiTheme.label("", 30, UiTheme.TEXT, UiTheme.font_title)
	nv.add_child(_nav_dist)
	_nav_text = UiTheme.label("", 18, UiTheme.TEXT, UiTheme.font_semi)
	_nav_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_nav_text.custom_minimum_size = Vector2(300, 0)
	nv.add_child(_nav_text)
	_nav_sub = UiTheme.label("", 15, UiTheme.TEXT_DIM, UiTheme.font_semi)
	_nav_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nv.add_child(_nav_sub)
	nav_panel.visible = false
	root.add_child(nav_panel)

	# --- interaction prompt (left, under the minimap and route guidance: clear of the touch buttons)
	prompt_panel = PanelContainer.new()
	prompt_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.04, 0.06, 0.72), 14, Color(1, 1, 1, 0.12)))
	prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl_prompt = UiTheme.label("", 21, UiTheme.TEXT, UiTheme.font_semi)
	prompt_panel.add_child(lbl_prompt)
	prompt_panel.visible = false
	root.add_child(prompt_panel)

	# --- objective (top centre) and subtitles (bottom centre)
	lbl_objective = UiTheme.label("", 24, UiTheme.TEXT, UiTheme.font_semi)
	lbl_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_objective.anchor_left = 0.5
	lbl_objective.anchor_right = 0.5
	lbl_objective.offset_left = -450
	lbl_objective.offset_right = 450
	lbl_objective.offset_top = 22
	lbl_objective.offset_bottom = 62
	lbl_objective.add_theme_constant_override("outline_size", 7)
	lbl_objective.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	root.add_child(lbl_objective)
	sub_panel = PanelContainer.new()
	sub_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0, 0, 0, 0.55), 12))
	sub_panel.anchor_left = 0.5
	sub_panel.anchor_right = 0.5
	sub_panel.anchor_top = 1.0
	sub_panel.anchor_bottom = 1.0
	sub_panel.offset_left = -520
	sub_panel.offset_right = 520
	sub_panel.offset_top = -205
	sub_panel.offset_bottom = -160
	sub_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	sub_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	sub_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl_subtitle = UiTheme.label("", 24, UiTheme.TEXT, UiTheme.font_semi)
	lbl_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_panel.add_child(lbl_subtitle)
	sub_panel.visible = false
	root.add_child(sub_panel)

	speedo = Speedo.new()
	speedo.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	speedo.position = Vector2(-150, -132)
	speedo.visible = false
	root.add_child(speedo)

	toast_box = VBoxContainer.new()
	toast_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_box.position = Vector2(-260, 74)
	toast_box.size = Vector2(520, 300)
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_box.add_theme_constant_override("separation", 8)
	root.add_child(toast_box)

	# full screen message (arrested / hospitalised) and the black veil used for transitions
	big = UiTheme.label("", 92, UiTheme.TEXT, UiTheme.font_title)
	big.set_anchors_preset(Control.PRESET_CENTER)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	big.position = Vector2(-700, -110)
	big.size = Vector2(1400, 160)
	big.add_theme_constant_override("outline_size", 14)
	big.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	big.visible = false
	veil = ColorRect.new()
	veil.color = Color(0, 0, 0, 0)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.visible = false
	root.add_child(veil)
	root.add_child(big)   # the title stays readable over the black

	Game.money_changed.connect(_on_money)
	Game.notify.connect(toast)
	_on_money(Game.cash, Game.bank)
	Lang.changed.connect(func() -> void: _on_money(Game.cash, Game.bank))   # "Bank" label


func _bar(c: Color) -> HudBar:
	var b := HudBar.new()
	b.fill = c
	b.size = Vector2(110, 8)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


## Thin rounded status bar. A plain Control so its height is exactly what we set
## (ProgressBar grows to its theme's minimum height and overlapped the minimap label).
class HudBar extends Control:
	var fill := Color.WHITE
	var max_value := 100.0
	var value := 100.0:
		set(v):
			if not is_equal_approx(v, value):
				value = v
				queue_redraw()

	func _draw() -> void:
		var r := size.y * 0.5
		draw_rect(Rect2(Vector2(r, 0), Vector2(maxf(size.x - 2.0 * r, 0.0), size.y)), Color(0, 0, 0, 0.45))
		draw_circle(Vector2(r, r), r, Color(0, 0, 0, 0.45))
		draw_circle(Vector2(size.x - r, r), r, Color(0, 0, 0, 0.45))
		var f := clampf(value / maxf(max_value, 0.001), 0.0, 1.0)
		if f <= 0.0:
			return
		var w := maxf(size.x * f, size.y)
		var c := fill
		if f < 0.25:
			c = c.lerp(Color(1, 0.25, 0.2), 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.01))
			queue_redraw()
		draw_rect(Rect2(Vector2(r, 0), Vector2(maxf(w - 2.0 * r, 0.0), size.y)), c)
		draw_circle(Vector2(r, r), r, c)
		draw_circle(Vector2(w - r, r), r, c)


func _on_money(c: int, b: int) -> void:
	lbl_cash.text = Game.money_str(c)
	lbl_bank.text = tr("Bank %s") % Game.money_str(b)


func toast(text: String, icon := "info") -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.04, 0.06, 0.82), 14, Color(1, 1, 1, 0.1)))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	var ic := TextureRect.new()
	ic.texture = UiTheme.icon(icon) if ResourceLoader.exists("res://assets/icons/%s.svg" % icon) else UiTheme.icon("info")
	ic.custom_minimum_size = Vector2(26, 26)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.modulate = UiTheme.ACCENT
	h.add_child(ic)
	var l := UiTheme.label(text, 21, UiTheme.TEXT, UiTheme.font_semi)
	h.add_child(l)
	p.add_child(h)
	toast_box.add_child(p)
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.25)
	tw.tween_interval(3.2)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)
	while toast_box.get_child_count() > 4:
		toast_box.get_child(0).queue_free()
		break


func prompt(text: String) -> void:
	prompt_panel.visible = text != ""
	if lbl_prompt.text != text:
		lbl_prompt.text = text
		prompt_panel.size = Vector2.ZERO
	if prompt_panel.visible:
		prompt_panel.size = prompt_panel.get_combined_minimum_size()
		var y := 22.0 + Minimap.DIAM + 50.0
		if nav_panel.visible:
			y = nav_panel.position.y + nav_panel.size.y + 12.0
		prompt_panel.position = Vector2(24, y)


func objective(text: String) -> void:
	lbl_objective.text = text


func subtitle(text: String, seconds := 4.0, speaker := "") -> void:
	lbl_subtitle.text = (speaker + ":  " if speaker != "" else "") + text
	sub_panel.visible = text != "" and Settings.subtitles
	_sub_t = seconds


## Fades the screen to black (to = 1) or back (to = 0).
func fade(to: float, time := 0.6) -> void:
	if _veil_tw:
		_veil_tw.kill()
	veil.visible = true
	_veil_tw = create_tween()
	_veil_tw.set_ignore_time_scale(true)
	_veil_tw.tween_property(veil, "color:a", clampf(to, 0.0, 1.0), time)
	if to <= 0.0:
		_veil_tw.tween_callback(func() -> void: veil.visible = false)


## Big centred title (empty text hides it).
func big_message(text: String, _sub := "", col := UiTheme.TEXT) -> void:
	if _big_tw:
		_big_tw.kill()
	if text == "":
		big.visible = false
		return
	big.text = text
	big.add_theme_color_override("font_color", col)
	big.visible = true
	big.modulate.a = 0.0
	big.scale = Vector2(1.08, 1.08)
	big.pivot_offset = big.size * 0.5
	_big_tw = create_tween()
	_big_tw.set_ignore_time_scale(true)
	_big_tw.set_parallel(true)
	_big_tw.tween_property(big, "modulate:a", 1.0, 0.35)
	_big_tw.tween_property(big, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func set_wanted(level: int, flashing := false) -> void:
	for i in 5:
		var s: TextureRect = stars.get_child(i)
		if i < level:
			s.modulate = Color(1.0, 0.85, 0.3, 1.0)
		else:
			s.modulate = Color(1, 1, 1, 0.18 if level > 0 else 0.0)
	_star_t = 1.0 if flashing else 0.0


# ================================================================== overlays (map, phone, camera)
func setup_overlays(map: MapData, gps: Gps, services: Services) -> void:
	if overlay != null:
		return
	overlay = CanvasLayer.new()
	overlay.layer = 20
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(overlay)
	map_view = MapView.new()
	overlay.add_child(map_view)
	map_view.setup(map, gps)
	map_view.closed.connect(_overlay_closed)
	photo = PhotoMode.new()
	overlay.add_child(photo)
	photo.closed.connect(_overlay_closed)
	phone = Phone.new()
	overlay.add_child(phone)
	phone.setup(services, gps, map)
	phone.closed.connect(_overlay_closed)
	phone.map_requested.connect(func() -> void: open_map(true))
	phone.photo_requested.connect(func() -> void: open_photo(true))
	phone.layout_requested.connect(edit_layout)
	minimap.set_map(map, gps)
	minimap.tapped.connect(func() -> void: open_map())
	_build_layout_bar()


func overlay_open() -> bool:
	return overlay != null and (map_view.visible or phone.visible or photo.visible)


## Whether the player is free to take out the phone or look at the map right now.
func can_open_overlay() -> bool:
	var pl: Player = Game.player
	if overlay == null or pl == null or overlay_open() or touch.editing:
		return false
	if not pl.controllable or pl.state == Player.St.SCRIPTED or pl.state == Player.St.DOWN:
		return false
	var m := Game.main
	if m.get("interiors") != null and m.interiors.is_busy():
		return false
	if Game.police != null and bool(Game.police.get("busy")):
		return false
	if m.get("services") != null and m.services.busy:
		return false
	return true


func open_map(force := false) -> void:
	if not force and not can_open_overlay():
		return
	_pause(true)
	root.visible = false
	map_view.open_map()


func open_phone(app := "home") -> void:
	if not can_open_overlay():
		return
	_pause(true)
	phone.open_phone(app)


func open_photo(force := false) -> void:
	if not force and not can_open_overlay():
		return
	_pause(true)
	root.visible = false
	photo.open_photo()


func _pause(on: bool) -> void:
	if on:
		touch.release_all()
		Controls.release_all()
	get_tree().paused = on


func _overlay_closed() -> void:
	if overlay_open():
		return
	root.visible = true
	_pause(false)


func close_overlays() -> void:
	if photo.visible:
		photo.close_photo()
	if map_view.visible:
		map_view.close_map()
	if phone.visible:
		phone.close_phone()


# ------------------------------------------------------------------ touch layout editor
func _build_layout_bar() -> void:
	_layout_bar = PanelContainer.new()
	_layout_bar.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.04, 0.06, 0.92), 18, UiTheme.ACCENT, 2))
	_layout_bar.anchor_left = 0.5
	_layout_bar.anchor_right = 0.5
	_layout_bar.offset_left = -390
	_layout_bar.offset_right = 390
	_layout_bar.offset_top = 20
	_layout_bar.offset_bottom = 104
	_layout_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	_layout_bar.add_child(h)
	var l := UiTheme.label("Drag a button to move it", 19, UiTheme.TEXT, UiTheme.font_semi)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	for b: Array in [["minus", func() -> void: touch.resize_selected(-0.1)], ["plus", func() -> void: touch.resize_selected(0.1)],
			["rotate-ccw", func() -> void: touch.reset_layout()], ["check", _end_layout]]:
		var bt := Button.new()
		bt.icon = UiTheme.icon(String(b[0]))
		bt.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bt.add_theme_constant_override("icon_max_width", 28)
		bt.custom_minimum_size = Vector2(76, 60)
		bt.pressed.connect(b[1])
		h.add_child(bt)
	_layout_bar.visible = false
	overlay.add_child(_layout_bar)


func edit_layout() -> void:
	touch.editing = true
	touch.selected = null
	_layout_bar.visible = true
	(Game.player as Player).controllable = false
	touch.queue_redraw()


func _end_layout() -> void:
	touch.editing = false
	touch.selected = null
	touch.save_layout()
	_layout_bar.visible = false
	(Game.player as Player).controllable = true
	touch.queue_redraw()


func _process(delta: float) -> void:
	if overlay != null and not touch.editing:
		if Controls.consume("map"):
			open_map()
		if Controls.consume("phone") or Controls.consume("pause"):
			open_phone()
	if Game.wenv:
		lbl_time.text = Game.wenv.time_string()
	if Game.player:
		var pl: Player = Game.player
		bar_health.value = pl.health
		bar_armor.value = pl.armor
		bar_armor.visible = pl.armor > 0.0
		speedo.v = pl.vehicle if pl.state == Player.St.VEHICLE else null
		if speedo.v != null and speedo.v.is_aircraft():
			var plane := speedo.v.kind == VehicleSpecs.Body.PLANE
			touch.set_label("air_up", "THR+" if plane else "UP")
			touch.set_label("air_down", "THR-" if plane else "DOWN")
		_prompt_t -= delta
		if _prompt_t <= 0.0:
			_prompt_t = 0.2
			var txt := ""
			if pl.state == Player.St.GROUND and Game.vehicles and not pl.indoors:
				var v := Game.vehicles.find_enterable(pl.global_position, Player.ENTER_REACH)
				if v:
					txt = (tr("Get on %s") if v.kind == VehicleSpecs.Body.BIKE else tr("Enter %s")) % String(v.spec.get("name", "vehicle"))
			if interact_text != "":
				txt = tr(interact_text) if txt == "" else tr(interact_text) + "\n" + txt
			if txt != "" or prompt_panel.visible:
				prompt(txt)   # also follows the route panel showing / hiding above it
	lbl_fps.visible = Settings.show_fps
	if lbl_fps.visible:
		var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		lbl_fps.text = tr("%d FPS  %.0f%%  %s\n%d draws  %dk tris") % [Engine.get_frames_per_second(), Settings.current_scale() * 100.0,
			tr(Settings.PRESET_NAMES[Settings.preset]), dc, prims / 1000]
	_update_nav()
	if _sub_t > 0.0:
		_sub_t -= delta
		if _sub_t <= 0.0:
			sub_panel.visible = false
	if _star_t > 0.0:
		_blink += delta * 6.0
		stars.modulate.a = 0.45 + 0.55 * absf(sin(_blink))
	else:
		stars.modulate.a = 1.0


func _update_nav() -> void:
	var g: Gps = Game.main.get("gps") if Game.main else null
	var pl: Player = Game.player
	var show := g != null and g.active and pl != null and not pl.indoors
	nav_panel.visible = show
	if not show:
		return
	var nx := g.next
	if nx.is_empty():
		_nav_icon.texture = UiTheme.icon("navigation")
		_nav_dist.text = Gps.dist_text(g.remaining)
		_nav_text.text = g.target_name   # a key or a proper name: the label translates it
		_nav_sub.text = ""
		return
	var t := int(nx["turn"])
	_nav_icon.texture = UiTheme.icon(Gps.turn_icon(t))
	_nav_dist.text = Gps.dist_text(g.next_dist)
	_nav_text.text = Gps.turn_text(nx)
	_nav_sub.text = "%s  ·  %s" % [tr(g.target_name), Gps.dist_text(g.remaining)] if t != Gps.Turn.ARRIVE else Gps.dist_text(g.remaining)
