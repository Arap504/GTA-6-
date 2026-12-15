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
var bar_health: ProgressBar
var bar_armor: ProgressBar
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

	# --- top left: minimap slot + health/armour
	minimap_slot = Control.new()
	minimap_slot.position = Vector2(24, 22)
	minimap_slot.size = Vector2(250, 250)
	minimap_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(minimap_slot)
	bar_health = _bar(Color(0.36, 0.86, 0.46))
	bar_health.position = Vector2(24, 280)
	root.add_child(bar_health)
	bar_armor = _bar(Color(0.36, 0.7, 1.0))
	bar_armor.position = Vector2(152, 280)
	root.add_child(bar_armor)

	lbl_fps = UiTheme.label("", 16, Color(1, 1, 1, 0.75), UiTheme.font_semi)
	lbl_fps.position = Vector2(24, 300)
	root.add_child(lbl_fps)

	# --- interaction prompt (right side, above the buttons)
	prompt_panel = PanelContainer.new()
	prompt_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.04, 0.06, 0.72), 14, Color(1, 1, 1, 0.12)))
	prompt_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	prompt_panel.position = Vector2(-560, 80)
	prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl_prompt = UiTheme.label("", 22, UiTheme.TEXT, UiTheme.font_semi)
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


func _bar(c: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.size = Vector2(120, 8)
	b.max_value = 100.0
	b.value = 100.0
	b.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.45)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = c
	fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _on_money(c: int, b: int) -> void:
	lbl_cash.text = Game.money_str(c)
	lbl_bank.text = "Bank " + Game.money_str(b)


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
	lbl_prompt.text = text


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


func _process(delta: float) -> void:
	if Game.wenv:
		lbl_time.text = Game.wenv.time_string()
	if Game.player:
		var pl: Player = Game.player
		bar_health.value = pl.health
		bar_armor.value = pl.armor
		bar_armor.visible = pl.armor > 0.0
		speedo.v = pl.vehicle if pl.state == Player.St.VEHICLE else null
		_prompt_t -= delta
		if _prompt_t <= 0.0:
			_prompt_t = 0.2
			var txt := ""
			if pl.state == Player.St.GROUND and Game.vehicles and not pl.indoors:
				var v := Game.vehicles.find_enterable(pl.global_position, Player.ENTER_REACH)
				if v:
					txt = ("Get on " if v.kind == VehicleSpecs.Body.BIKE else "Enter ") + String(v.spec.get("name", "vehicle"))
			if interact_text != "":
				txt = interact_text if txt == "" else interact_text + "\n" + txt
			if txt != lbl_prompt.text or prompt_panel.visible != (txt != ""):
				prompt(txt)
	lbl_fps.visible = Settings.show_fps
	if lbl_fps.visible:
		var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		lbl_fps.text = "%d FPS  %.0f%%  %s\n%d draws  %dk tris" % [Engine.get_frames_per_second(), Settings.current_scale() * 100.0,
			Settings.PRESET_NAMES[Settings.preset], dc, prims / 1000]
	if _sub_t > 0.0:
		_sub_t -= delta
		if _sub_t <= 0.0:
			sub_panel.visible = false
	if _star_t > 0.0:
		_blink += delta * 6.0
		stars.modulate.a = 0.45 + 0.55 * absf(sin(_blink))
	else:
		stars.modulate.a = 1.0
