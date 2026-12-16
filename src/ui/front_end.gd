class_name FrontEnd
extends CanvasLayer
## The game's front end: the studio intro, the loading screen (procedural poster art of the game's
## places, location cards, tips, progress) and the title screen over a live fly-around of the city
## (press to start, then Continue / New game / Settings / Credits / Quit).

signal start_requested(new_game: bool)

enum View { NONE, INTRO, LOADING, TITLE }

const STUDIO := "HALCYON FORGE"
const CARDS := [
	["SOLMARE BAY", "Sunset over Marisol Beach"],
	["NEON NIGHTS", "Downtown never sleeps"],
	["CYPRESS KEYS", "Cross the causeway, explore the swamp"],
	["SOLMARE INTERNATIONAL", "Helicopters, planes and jets are waiting"],
]
const TIPS := [
	"Hold brake and throttle together at a standstill to rev the engine and smoke the tyres.",
	"Order a taxi from your phone to travel across the city in seconds.",
	"Deposit your cash at an ATM: you lose what you carry when you end up in hospital.",
	"Taxi and courier jobs in the phone's Jobs app pay steady money.",
	"Robbing a shop pays well, but the police will be on their way within seconds.",
	"Break the police's line of sight and stay out of the search area to lose your wanted level.",
	"Helicopters spool up slowly: wait for the rotor to reach full speed before lifting off.",
	"Planes need speed to fly: keep the nose down on the runway until about 110 km/h.",
	"Yachts ride the swell: in stormy weather the sea gets rough.",
	"Buy a home to get a safe place to sleep and save the game.",
	"Customise cars at Auto Mods: paint, rims, engine, brakes and armour.",
	"The Cypress Keys lie south-west of the city, across the long causeway.",
	"Your HUD layout can be changed in Settings: move and resize every button.",
	"Rain makes roads slippery: brake earlier and take bends slower.",
]
const MENU_SPOTS := [
	[Vector3(0, 0, 0), 300.0, 150.0, 60.0],
	[Vector3(-250, 0, 780), 230.0, 60.0, 10.0],
	[Vector3(1760, 0, 820), 320.0, 110.0, 10.0],
	[Vector3(-880, 0, 1300), 300.0, 90.0, 5.0],
]

var view := View.NONE
var progress := 0.0
var stage := ""
var main: Node

var _root: Control
var _stage: LoadingStage
var _intro: Control
var _load: Control
var _title: Control
var _veil: ColorRect
var _bar: _Bar
var _lbl_stage: Label
var _lbl_pct: Label
var _lbl_card: Label
var _lbl_card_sub: Label
var _lbl_tip: Label
var _spinner: _Spinner
var _press: Label
var _menu_box: VBoxContainer
var _settings: Control
var _credits: Control
var _confirm: Control
var _t := 0.0
var _card := 0
var _card_t := 0.0
var _tip_i := 0
var _tip_t := 0.0
var _shown := 0.0
var _intro_t := 0.0
var _intro_done := false
var _title_ready := false
var _menu_spot := 0
var _menu_spot_t := 0.0
var _busy := false


func _init() -> void:
	layer = 90
	name = "FrontEnd"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiTheme.get_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_stage = LoadingStage.new()
	_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_stage)
	_build_loading()
	_build_title()
	_build_intro()
	_veil = ColorRect.new()
	_veil.color = Color(0, 0, 0, 0)
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_veil)
	_card = randi() % CARDS.size()
	_tip_i = randi() % TIPS.size()
	_set_card(_card)
	_set_tip()
	_show(View.INTRO)


# ================================================================== building
static func _lbl(text: String, sz: int, col: Color, font: Font) -> Label:
	var l := UiTheme.label(text, sz, col, font)
	return l


func _build_intro() -> void:
	_intro = Control.new()
	_intro.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = Color(0.012, 0.014, 0.02)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro.add_child(bg)
	var em := _Emblem.new()
	em.set_anchors_preset(Control.PRESET_FULL_RECT)
	em.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro.add_child(em)
	_root.add_child(_intro)


func _build_loading() -> void:
	_load = Control.new()
	_load.set_anchors_preset(Control.PRESET_FULL_RECT)
	_load.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_load)
	var grad := _Bottom.new()
	grad.set_anchors_preset(Control.PRESET_FULL_RECT)
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load.add_child(grad)
	var logo := _Logo.new()
	logo.compact = true
	logo.position = Vector2(48, 36)
	logo.size = Vector2(360, 90)
	_load.add_child(logo)
	# bottom block: card title, subtitle, tip, progress
	var box := VBoxContainer.new()
	box.anchor_left = 0.0
	box.anchor_right = 1.0
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = 56
	box.offset_right = -56
	box.offset_top = -250
	box.offset_bottom = -36
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load.add_child(box)
	_lbl_card = _lbl("", 64, UiTheme.TEXT, UiTheme.font_title)
	_lbl_card.add_theme_constant_override("outline_size", 0)
	box.add_child(_lbl_card)
	_lbl_card_sub = _lbl("", 22, Color(1, 1, 1, 0.78), UiTheme.font_semi)
	box.add_child(_lbl_card_sub)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 14)
	box.add_child(sp)
	var tip_row := HBoxContainer.new()
	tip_row.add_theme_constant_override("separation", 12)
	box.add_child(tip_row)
	var tip_tag := PanelContainer.new()
	tip_tag.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.ACCENT2, 6))
	var tt := _lbl("TIP", 15, Color(0.08, 0.05, 0.02), UiTheme.font_bold)
	tt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip_tag.add_child(tt)
	tip_tag.custom_minimum_size = Vector2(52, 0)
	tip_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tip_row.add_child(tip_tag)
	_lbl_tip = _lbl("", 19, Color(1, 1, 1, 0.86), UiTheme.font_body)
	_lbl_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip_row.add_child(_lbl_tip)
	var sp2 := Control.new()
	sp2.custom_minimum_size = Vector2(0, 10)
	box.add_child(sp2)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	_spinner = _Spinner.new()
	_spinner.custom_minimum_size = Vector2(30, 30)
	row.add_child(_spinner)
	_lbl_stage = _lbl("", 17, Color(1, 1, 1, 0.75), UiTheme.font_semi)
	_lbl_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_stage.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_lbl_stage)
	_lbl_pct = _lbl("0%", 26, UiTheme.TEXT, UiTheme.font_title)
	row.add_child(_lbl_pct)
	_bar = _Bar.new()
	_bar.custom_minimum_size = Vector2(0, 8)
	box.add_child(_bar)


func _build_title() -> void:
	_title = Control.new()
	_title.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_title)
	var shade := _Shade.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_child(shade)
	var logo := _Logo.new()
	logo.position = Vector2(64, 60)
	logo.size = Vector2(620, 230)
	_title.add_child(logo)
	_press = _lbl("TAP TO START", 26, UiTheme.TEXT, UiTheme.font_title)
	_press.anchor_left = 0.5
	_press.anchor_right = 0.5
	_press.anchor_top = 1.0
	_press.anchor_bottom = 1.0
	_press.offset_left = -300
	_press.offset_right = 300
	_press.offset_top = -120
	_press.offset_bottom = -80
	_press.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_child(_press)
	_menu_box = VBoxContainer.new()
	_menu_box.position = Vector2(64, 330)
	_menu_box.custom_minimum_size = Vector2(440, 0)
	_menu_box.add_theme_constant_override("separation", 10)
	_menu_box.visible = false
	_title.add_child(_menu_box)
	var ver := _lbl("v1.0  ·  Made with Godot Engine", 14, Color(1, 1, 1, 0.45), UiTheme.font_body)
	ver.anchor_left = 1.0
	ver.anchor_right = 1.0
	ver.anchor_top = 1.0
	ver.anchor_bottom = 1.0
	ver.offset_left = -420
	ver.offset_right = -28
	ver.offset_top = -40
	ver.offset_bottom = -16
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_title.add_child(ver)


func _menu_button(text: String, sub: String, icon: String, cb: Callable, primary := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(440, 74 if sub != "" else 62)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_ALL
	var base := Color(1, 1, 1, 0.07) if not primary else Color(UiTheme.ACCENT, 0.9)
	var hov := Color(1, 1, 1, 0.16) if not primary else Color(UiTheme.ACCENT.lightened(0.2), 0.95)
	b.add_theme_stylebox_override("normal", UiTheme.box(base, 12, Color(1, 1, 1, 0.12), 1))
	b.add_theme_stylebox_override("hover", UiTheme.box(hov, 12, Color(1, 1, 1, 0.3), 1))
	b.add_theme_stylebox_override("pressed", UiTheme.box(hov, 12, Color(1, 1, 1, 0.5), 2))
	b.add_theme_stylebox_override("focus", UiTheme.box(Color(0, 0, 0, 0), 12, Color(UiTheme.ACCENT2, 0.9), 2))
	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 20
	hb.offset_right = -16
	hb.add_theme_constant_override("separation", 16)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(hb)
	var ic := TextureRect.new()
	ic.texture = UiTheme.icon(icon)
	ic.custom_minimum_size = Vector2(28, 28)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ic.modulate = Color(0.05, 0.08, 0.12) if primary else UiTheme.TEXT
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(ic)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 0)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	var tl := _lbl(text, 26, Color(0.04, 0.06, 0.1) if primary else UiTheme.TEXT, UiTheme.font_title)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(tl)
	if sub != "":
		var sl := _lbl(sub, 15, Color(0.05, 0.1, 0.16, 0.8) if primary else UiTheme.TEXT_DIM, UiTheme.font_semi)
		sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(sl)
	var arrow := TextureRect.new()
	arrow.texture = UiTheme.icon("chevron-right")
	arrow.custom_minimum_size = Vector2(22, 22)
	arrow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	arrow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrow.modulate = Color(0.05, 0.08, 0.12, 0.7) if primary else Color(1, 1, 1, 0.5)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(arrow)
	b.pressed.connect(func() -> void:
		Audio.play_ui("click")
		cb.call())
	return b


func _fill_menu() -> void:
	for c in _menu_box.get_children():
		c.queue_free()
	var slot := SaveSys.latest()
	if slot >= 0:
		var inf := SaveSys.info(slot)
		var sub := ""
		if not inf.is_empty():
			sub = tr("Day %d  ·  %s  ·  %s") % [int(inf.get("day", 1)), String(inf.get("time", "")), Game.money_str(int(inf.get("cash", 0)))]
		_menu_box.add_child(_menu_button("CONTINUE", sub, "play", func() -> void: _start(false), true))
		_menu_box.add_child(_menu_button("NEW GAME", "", "plus", func() -> void: _ask_new()))
	else:
		_menu_box.add_child(_menu_button("NEW GAME", "Start your life in Solmare Bay", "play", func() -> void: _start(true), true))
	_menu_box.add_child(_menu_button("SETTINGS", "", "settings", _open_settings))
	_menu_box.add_child(_menu_button("CREDITS", "", "users", _open_credits))
	if OS.get_name() != "Web":
		_menu_box.add_child(_menu_button("QUIT", "", "power", func() -> void: get_tree().quit()))
	var first := _menu_box.get_child(0) as Control
	if first:
		first.call_deferred("grab_focus")


func _sheet(title: String) -> Array:
	# a full-height glass panel on the right with a title and a close button
	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -620
	panel.offset_right = -36
	panel.offset_top = 36
	panel.offset_bottom = -36
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.035, 0.05, 0.93), 18, Color(1, 1, 1, 0.1), 1))
	_title.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	var tl := _lbl(title, 34, UiTheme.TEXT, UiTheme.font_title)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tl)
	var x := Button.new()
	x.icon = UiTheme.icon("x")
	x.custom_minimum_size = Vector2(56, 56)
	x.expand_icon = true
	x.add_theme_stylebox_override("normal", UiTheme.box(Color(1, 1, 1, 0.08), 28))
	x.add_theme_stylebox_override("hover", UiTheme.box(Color(1, 1, 1, 0.16), 28))
	x.add_theme_stylebox_override("pressed", UiTheme.box(Color(1, 1, 1, 0.24), 28))
	x.pressed.connect(func() -> void:
		Audio.play_ui("click")
		panel.queue_free()
		_menu_box.visible = true)
	head.add_child(x)
	_menu_box.visible = false
	return [panel, vb]


func _open_settings() -> void:
	var s := _sheet(tr("SETTINGS"))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 12
	(s[1] as VBoxContainer).add_child(sc)
	var sl := SettingsList.new()
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(sl)
	_settings = s[0]


func _open_credits() -> void:
	var s := _sheet(tr("CREDITS"))
	var vb: VBoxContainer = s[1]
	var lines := [
		["GRAND OPEN WORLD", ""],
		["A " + STUDIO + " production", ""],
		["", ""],
		["Design, code, world and vehicles", STUDIO],
		["Engine", "Godot Engine (MIT licence)"],
		["Fonts", "Inter, Rajdhani (SIL Open Font Licence)"],
		["Icons", "Lucide (ISC licence)"],
		["", ""],
		["All places, brands and people in this game are fictional.", ""],
	]
	for l: Array in lines:
		if String(l[0]) == "" and String(l[1]) == "":
			var sp := Control.new()
			sp.custom_minimum_size = Vector2(0, 10)
			vb.add_child(sp)
			continue
		var a := _lbl(String(l[0]), 22 if String(l[1]) != "" else 20, UiTheme.TEXT_DIM if String(l[1]) != "" else UiTheme.TEXT, UiTheme.font_semi)
		a.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(a)
		if String(l[1]) != "":
			vb.add_child(_lbl(String(l[1]), 26, UiTheme.TEXT, UiTheme.font_title))
	_credits = s[0]


func _ask_new() -> void:
	var s := _sheet(tr("NEW GAME"))
	var vb: VBoxContainer = s[1]
	var t := _lbl("Start a new game? Your saved progress will be replaced the next time the game saves.", 22, UiTheme.TEXT_DIM, UiTheme.font_body)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(t)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 16)
	vb.add_child(sp)
	vb.add_child(_menu_button("START NEW GAME", "", "play", func() -> void: _start(true), true))
	_confirm = s[0]


# ================================================================== views
func _show(v: int) -> void:
	view = v
	_intro.visible = v == View.INTRO
	_load.visible = v == View.LOADING
	_title.visible = v == View.TITLE
	if _stage != null:
		_stage.visible = v == View.LOADING
		_stage.vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if v == View.LOADING else SubViewport.UPDATE_DISABLED
		if v == View.LOADING and _stage._card != _card:
			_stage.set_card(_card)
	# the game world is not drawn behind the intro and the loading screen
	get_viewport().disable_3d = v == View.LOADING or v == View.INTRO
	_root.mouse_filter = Control.MOUSE_FILTER_STOP if v != View.NONE else Control.MOUSE_FILTER_IGNORE
	visible = v != View.NONE
	_shown = 0.0


## Boot or game loading: the poster art with progress (after the intro, unless it was skipped).
func show_loading() -> void:
	if view == View.INTRO and not _intro_done:
		return
	_veil.color.a = 0.0
	_show(View.LOADING)


## The title screen over the live city.
func show_title() -> void:
	_title_ready = true
	if view == View.INTRO and not _intro_done:
		return
	_fade(func() -> void:
		_show(View.TITLE)
		_press.visible = true
		_menu_box.visible = false
		_menu_spot = randi() % MENU_SPOTS.size()
		_apply_menu_spot())


func hide_all() -> void:
	if _shot_dir != "":
		get_tree().quit()
		return
	_fade(func() -> void:
		_show(View.NONE)
		if _stage != null:
			_stage.queue_free()
			_stage = null, 0.6)


func _fade(mid: Callable, t := 0.35) -> void:
	if _busy:
		mid.call()
		return
	_busy = true
	var tw := create_tween()
	tw.tween_property(_veil, "color:a", 1.0, t)
	tw.tween_callback(mid)
	tw.tween_property(_veil, "color:a", 0.0, t)
	tw.tween_callback(func() -> void: _busy = false)


func _start(new_game: bool) -> void:
	if _busy:
		return
	_fade(func() -> void:
		_show(View.LOADING)
		progress = 0.0
		start_requested.emit(new_game))


func _apply_menu_spot() -> void:
	if main == null or main.cam == null:
		return
	var s: Array = MENU_SPOTS[_menu_spot]
	var cam: CamRig = main.cam
	cam.mode = CamRig.Mode.ORBIT
	var c: Vector3 = s[0]
	c.y = Game.city.surface_y(c.x, c.z) if Game.city else 3.0
	cam.orbit_center = c
	cam.orbit_radius = s[1]
	cam.orbit_height = s[2]
	cam.orbit_look_h = s[3]
	cam.orbit_shift = -0.18


func _set_card(i: int) -> void:
	_lbl_card.text = tr(String(CARDS[i][0]))
	_lbl_card_sub.text = tr(String(CARDS[i][1]))


func _set_tip() -> void:
	_lbl_tip.text = tr(String(TIPS[_tip_i]))


# ================================================================== tick
var _shot_dir := OS.get_environment("GOW_FRONT_SHOTS")    # tests: screenshot folder
var _shot_n := 0
var _shot_next := 1.2


func _test_shots() -> void:
	# screenshots through the intro, the loading cards and the title screen, then quit
	if _t < _shot_next:
		return
	_shot_next = _t + (2.2 if view == View.LOADING else 3.5)
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	get_viewport().get_texture().get_image().save_png("%s/front_%02d.png" % [_shot_dir, _shot_n])
	_shot_n += 1
	if view == View.TITLE and _press.visible and _shown > 3.0:
		_press.visible = false
		_menu_box.visible = true
		_fill_menu()
		_shot_next = _t + 1.5
	elif view == View.TITLE and _menu_box.visible and _shown > 5.0:
		_start(false)
	elif view == View.LOADING and _shot_n > 12:
		get_tree().quit()


func _process(dt: float) -> void:
	if view == View.NONE:
		return
	_t += dt
	if _shot_dir != "":
		_test_shots()
	_shown += dt
	match view:
		View.INTRO:
			_intro_t += dt
			(_intro.get_child(1) as _Emblem).t = _intro_t
			_intro.get_child(1).queue_redraw()
			if _intro_t > 5.6:
				_end_intro()
		View.LOADING:
			_card_t += dt
			var life := 9.0
			var nxt := (_card + 1) % CARDS.size()
			if _card_t >= life and not _busy:
				_card_t = 0.0
				_card = nxt
				_fade(func() -> void:
					_stage.set_card(_card)
					_set_card(_card), 0.45)
			var fade_in := clampf(_card_t / 0.8, 0.0, 1.0) * clampf((life - 0.3 - _card_t) / 0.6, 0.0, 1.0)
			_lbl_card.modulate.a = fade_in
			_lbl_card_sub.modulate.a = fade_in
			_lbl_card.position.x = 40.0 * (1.0 - ease(clampf(_card_t / 0.9, 0.0, 1.0), 0.3)) - 0.0
			_tip_t += dt
			if _tip_t > 7.0:
				_tip_t = 0.0
				_tip_i = (_tip_i + 1) % TIPS.size()
				_set_tip()
			_lbl_tip.modulate.a = clampf(_tip_t / 0.5, 0.0, 1.0) * clampf((7.0 - _tip_t) / 0.4, 0.0, 1.0)
			var shown := clampf(progress, 0.0, 1.0)
			_bar.value = lerpf(_bar.value, shown, minf(1.0, dt * 4.0))
			_lbl_pct.text = "%d%%" % int(round(_bar.value * 100.0))
			var dots := ".".repeat(int(_t * 2.0) % 4)
			_lbl_stage.text = tr(stage) + dots if stage != "" else tr("Loading") + dots
			_spinner.queue_redraw()
			_bar.queue_redraw()
		View.TITLE:
			_press.modulate.a = 0.45 + 0.55 * absf(sin(_t * 2.2))
			_menu_spot_t += dt
			if _menu_spot_t > 16.0 and not _busy:
				_menu_spot_t = 0.0
				_fade(func() -> void:
					_menu_spot = (_menu_spot + 1) % MENU_SPOTS.size()
					_apply_menu_spot(), 0.8)
			if main != null and main.streamer != null and main.cam != null:
				main.streamer.focus = main.cam.camera.global_position


func _end_intro() -> void:
	if _intro_done:
		return
	_intro_done = true
	_fade(func() -> void:
		if _title_ready:
			_show(View.TITLE)
			_press.visible = true
			_menu_spot = randi() % MENU_SPOTS.size()
			_apply_menu_spot()
		else:
			_show(View.LOADING), 0.4)


func _input(ev: InputEvent) -> void:
	if view == View.NONE:
		return
	var tap: bool = (ev is InputEventScreenTouch and ev.pressed) or (ev is InputEventMouseButton and ev.pressed) \
		or (ev is InputEventKey and ev.pressed and not ev.echo) or (ev is InputEventJoypadButton and ev.pressed)
	if view == View.INTRO and tap and _intro_t > 0.6:
		get_viewport().set_input_as_handled()
		_end_intro()
	elif view == View.TITLE and tap and _press.visible and _shown > 0.5 and not _busy:
		get_viewport().set_input_as_handled()
		_press.visible = false
		_menu_box.visible = true
		_fill_menu()
		Audio.play_ui("click")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and view == View.TITLE:
		if _menu_box.visible or _press.visible:
			get_tree().quit()


# ================================================================== drawn pieces
class _Bar extends Control:
	var value := 0.0

	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_rect(Rect2(0, h * 0.5 - 2, w, 4), Color(1, 1, 1, 0.14))
		var fw := w * value
		# glow
		for i in 4:
			var g := float(4 - i) * 2.0
			draw_rect(Rect2(0, h * 0.5 - 2 - g, fw, 4 + g * 2), Color(UiTheme.ACCENT, 0.05))
		draw_rect(Rect2(0, h * 0.5 - 2, fw, 4), UiTheme.ACCENT)
		# a light sweeping along the filled part
		var sx := fmod(Time.get_ticks_msec() * 0.0004, 1.0) * fw
		draw_rect(Rect2(maxf(0, sx - 40), h * 0.5 - 2, minf(40, sx), 4), Color(1, 1, 1, 0.55))
		draw_circle(Vector2(fw, h * 0.5), 4.5, Color(1, 1, 1))


class _Bottom extends Control:
	## shade at the bottom and top of the loading screen so the text reads over the 3D scene
	func _draw() -> void:
		var h := size.y
		var w := size.x
		var c0 := Color(0, 0, 0, 0.0)
		var c1 := Color(0, 0, 0, 0.82)
		draw_polygon(PackedVector2Array([Vector2(0, h * 0.55), Vector2(w, h * 0.55), Vector2(w, h), Vector2(0, h)]), PackedColorArray([c0, c0, c1, c1]))
		var c2 := Color(0, 0, 0, 0.5)
		draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h * 0.2), Vector2(0, h * 0.2)]), PackedColorArray([c2, c2, c0, c0]))


class _Spinner extends Control:
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.42
		var a0 := Time.get_ticks_msec() * 0.006
		draw_arc(c, r, 0, TAU, 32, Color(1, 1, 1, 0.15), 3.0, true)
		draw_arc(c, r, a0, a0 + 1.9, 24, UiTheme.ACCENT2, 3.0, true)


class _Shade extends Control:
	## darkens the left of the title screen behind the logo and the menu
	func _draw() -> void:
		var w := size.x
		var cols := PackedColorArray([Color(0, 0, 0, 0.78), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.78)])
		var pts := PackedVector2Array([Vector2(0, 0), Vector2(w * 0.62, 0), Vector2(w * 0.62, size.y), Vector2(0, size.y)])
		draw_polygon(pts, cols)
		draw_rect(Rect2(0, size.y - 140, w, 140), Color(0, 0, 0, 0.25))


class _Logo extends Control:
	## the game's wordmark: GRAND / OPEN WORLD with a sunset badge
	var compact := false

	func _draw() -> void:
		var big := 44.0 if compact else 112.0
		var small := 20.0 if compact else 46.0
		var x := 0.0
		# sunset badge
		var bs := big * 1.05
		var c := Vector2(bs * 0.5, bs * 0.55)
		draw_circle(c, bs * 0.5, Color(0.05, 0.03, 0.08))
		for i in 6:
			var y := c.y - bs * 0.42 + i * bs * 0.1
			var hw := sqrt(maxf(0.0, pow(bs * 0.36, 2.0) - pow(y - c.y + bs * 0.05, 2.0)))
			if hw > 0.0 and y < c.y + bs * 0.05:
				draw_rect(Rect2(c.x - hw, y, hw * 2.0, bs * 0.065), Color(1.0, 0.55 + 0.07 * i, 0.3 - 0.03 * i).lerp(Color(1.0, 0.3, 0.55), i / 6.0))
		draw_rect(Rect2(c.x - bs * 0.38, c.y + bs * 0.08, bs * 0.76, bs * 0.03), UiTheme.ACCENT)
		draw_rect(Rect2(c.x - bs * 0.3, c.y + bs * 0.16, bs * 0.6, bs * 0.025), Color(UiTheme.ACCENT, 0.6))
		draw_arc(c, bs * 0.5, 0, TAU, 48, Color(1, 1, 1, 0.85), 2.0 if compact else 4.0, true)
		x = bs + (14.0 if compact else 30.0)
		var f: Font = UiTheme.font_title
		var y1 := big * 0.78
		draw_string(f, Vector2(x, y1), "GRAND", HORIZONTAL_ALIGNMENT_LEFT, -1, int(big), UiTheme.TEXT)
		var gw := f.get_string_size("GRAND", HORIZONTAL_ALIGNMENT_LEFT, -1, int(big)).x
		var y2 := y1 + small * 1.1
		draw_string(f, Vector2(x + 2, y2), "OPEN WORLD", HORIZONTAL_ALIGNMENT_LEFT, -1, int(small), UiTheme.ACCENT2)
		var ow := f.get_string_size("OPEN WORLD", HORIZONTAL_ALIGNMENT_LEFT, -1, int(small)).x
		draw_rect(Rect2(x + ow + 14, y2 - small * 0.38, maxf(8.0, gw - ow - 14), 3 if compact else 5), UiTheme.ACCENT2)
		if not compact:
			draw_string(UiTheme.font_semi, Vector2(x + 4, y2 + 44), tr("SOLMARE BAY  ·  CYPRESS KEYS"), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1, 0.7))


class _Emblem extends Control:
	## studio intro: an emblem that draws itself, the studio name, then "presents"
	var t := 0.0

	func _draw() -> void:
		var c := size * 0.5 - Vector2(0, 40)
		var a := clampf(t / 0.6, 0.0, 1.0) * clampf((2.9 - t) / 0.4, 0.0, 1.0)
		if a > 0.0:
			var k := ease(clampf((t - 0.1) / 1.2, 0.0, 1.0), 0.35)
			var r := 70.0
			# hexagon outline drawing itself
			var pts := PackedVector2Array()
			for i in 7:
				var an := -PI * 0.5 + i * TAU / 6.0
				pts.append(c + Vector2(cos(an), sin(an)) * r)
			var total := 6.0 * k
			for i in 6:
				var f := clampf(total - i, 0.0, 1.0)
				if f > 0.0:
					draw_line(pts[i], pts[i].lerp(pts[i + 1], f), Color(1.0, 0.72, 0.3, a), 5.0, true)
			# a flame / anvil spark in the middle
			var fl := clampf((t - 0.7) / 0.6, 0.0, 1.0) * a
			if fl > 0.0:
				var tri := PackedVector2Array([c + Vector2(0, -40), c + Vector2(26, 24), c + Vector2(0, 12), c + Vector2(-26, 24)])
				draw_colored_polygon(tri, Color(1.0, 0.55, 0.25, fl))
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -18), c + Vector2(12, 16), c + Vector2(0, 10), c + Vector2(-12, 16)]),
					Color(1.0, 0.92, 0.6, fl))
			var ta := clampf((t - 0.9) / 0.5, 0.0, 1.0) * a
			var f2: Font = UiTheme.font_title
			var nm := FrontEnd.STUDIO
			var spacing := 10.0 * (1.0 - ease(clampf((t - 0.9) / 1.5, 0.0, 1.0), 0.4)) + 4.0
			var w := 0.0
			for ch in nm:
				w += f2.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 46).x + spacing
			var x := c.x - w * 0.5
			for ch in nm:
				draw_string(f2, Vector2(x, c.y + r + 70), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 46, Color(1, 1, 1, ta))
				x += f2.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 46).x + spacing
			var s := "GAMES"
			var sw := UiTheme.font_semi.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			draw_string(UiTheme.font_semi, Vector2(c.x - sw * 0.5, c.y + r + 102), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.72, 0.3, ta * 0.9))
		# second card: presents
		var b := clampf((t - 3.1) / 0.5, 0.0, 1.0) * clampf((5.4 - t) / 0.4, 0.0, 1.0)
		if b > 0.0:
			var txt := tr("presents")
			var f3: Font = UiTheme.font_semi
			var tw := f3.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
			draw_string(f3, Vector2(size.x * 0.5 - tw * 0.5, size.y * 0.5 - 10), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1, 1, 1, b * 0.8))
			var lw := 160.0 * ease(clampf((t - 3.1) / 1.2, 0.0, 1.0), 0.3)
			draw_line(Vector2(size.x * 0.5 - lw, size.y * 0.5 + 14), Vector2(size.x * 0.5 + lw, size.y * 0.5 + 14), Color(1.0, 0.72, 0.3, b), 2.0)
		var hint := clampf((t - 1.0) / 0.5, 0.0, 1.0) * 0.35
		draw_string(UiTheme.font_body, Vector2(size.x - 200, size.y - 28), tr("Tap to skip"), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, hint))
