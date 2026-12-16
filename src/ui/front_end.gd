class_name FrontEnd
extends CanvasLayer
## The game's front end: the studio intro, the loading screen (procedural poster art of the game's
## places, location cards, tips, progress) and the title screen over a live fly-around of the city
## (press to start, then Continue / New game / Settings / Credits / Quit).

signal start_requested(new_game: bool)

enum View { NONE, INTRO, LOADING, TITLE }

const STUDIO := "IRON GAMES STUDIOS"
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
	[Vector3(620, 0, 700), 240.0, 95.0, 25.0],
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
var _word: _Wordmark
var _word_fill: ShaderMaterial
var _word_prev := 0
var _word_interval := 0.5      # seconds between letters (boot); quicker when a game loads
var _intro: Control
var _load: Control
var _title: Control
var _veil: ColorRect
var _bar: _Bar
var _load_bg: ShaderMaterial
const KEY_ART := 7
var _key_tex: Array[Texture2D] = []
var _key_order: Array = []
var _key_i := 0
var _slot_tex: Array[Texture2D] = [null, null, null]
var _slot_age := Vector3.ZERO
var _slot_wipe := Vector3.ONE
var _key_t := 0.0
var _key_n := 0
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
var _leak: ShaderMaterial
var _leak_vp: SubViewport
var _pending := 0          # 1 = title, 2 = game: waiting for the loading screen's minimum time
const INTRO_FLARE := 4.0   # light leaks build up, then the flare opens onto the logo
const INTRO_END := 12.8    # studio logo, then the game badge
const MIN_BOOT_LOAD := 8.0
const MIN_GAME_LOAD := 7.0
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
	Audio.music_play(0.3)


# ================================================================== building
static func _lbl(text: String, sz: int, col: Color, font: Font) -> Label:
	var l := UiTheme.label(text, sz, col, font)
	return l


func _build_intro() -> void:
	_intro = Control.new()
	_intro.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# the light leaks are soft, so they are drawn into a small viewport and scaled up (cheap on
	# the tablet's GPU, and the city is still being generated in the background meanwhile)
	var scr := get_viewport().get_visible_rect().size
	var vp := SubViewport.new()
	vp.size = Vector2i(320, maxi(int(320.0 * scr.y / maxf(scr.x, 1.0)), 120))
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var leak := ColorRect.new()
	leak.position = Vector2.ZERO
	leak.size = Vector2(vp.size)
	_leak = ShaderMaterial.new()
	_leak.shader = load("res://src/shaders/light_leak.gdshader")
	_leak.set_shader_parameter("flare_t", INTRO_FLARE)
	leak.material = _leak
	vp.add_child(leak)
	_intro.add_child(vp)
	_leak_vp = vp
	var bg := TextureRect.new()
	bg.texture = vp.get_texture()
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro.add_child(bg)
	var em := _Emblem.new()
	em.set_anchors_preset(Control.PRESET_FULL_RECT)
	em.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro.add_child(em)
	_root.add_child(_intro)


func _build_loading() -> void:
	# black screen; the REDLINE I letters arrive one by one, filled with moving heat streaks
	_load = Control.new()
	_load.set_anchors_preset(Control.PRESET_FULL_RECT)
	_load.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_load)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_bg = ShaderMaterial.new()
	_load_bg.shader = load("res://src/shaders/loading_bg.gdshader")
	bg.material = _load_bg
	for i in KEY_ART:
		_key_tex.append(load("res://assets/textures/loading/key_%d.jpg" % i))
	_key_order = range(_key_tex.size())
	_key_order.shuffle()
	for p in 3:
		_slot_tex[p] = _next_key()
		_load_bg.set_shader_parameter("s%da" % p, _slot_tex[p])
		_load_bg.set_shader_parameter("s%db" % p, _slot_tex[p])
	_load.add_child(bg)
	_word_fill = ShaderMaterial.new()
	_word_fill.shader = load("res://src/shaders/redline_fill.gdshader")
	_word = _Wordmark.new()
	_word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# the fill shader paints the glyphs themselves (no screen-texture read: on some GPUs that
	# showed a stale frame for a moment before the first letter arrived)
	_word.material = _word_fill
	_load.add_child(_word)
	# small print at the bottom: tip, then the spinner, what is loading and the percentage
	_lbl_tip = _lbl("", 17, Color(1, 1, 1, 0.5), UiTheme.font_body)
	_lbl_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_tip.anchor_left = 0.15
	_lbl_tip.anchor_right = 0.85
	_lbl_tip.anchor_top = 1.0
	_lbl_tip.anchor_bottom = 1.0
	_lbl_tip.offset_top = -120
	_lbl_tip.offset_bottom = -70
	_load.add_child(_lbl_tip)
	var row := HBoxContainer.new()
	row.anchor_left = 1.0
	row.anchor_right = 1.0
	row.anchor_top = 1.0
	row.anchor_bottom = 1.0
	row.offset_left = -420
	row.offset_right = -36
	row.offset_top = -64
	row.offset_bottom = -28
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load.add_child(row)
	_lbl_stage = _lbl("", 15, Color(1, 1, 1, 0.55), UiTheme.font_semi)
	_lbl_stage.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_lbl_stage)
	_lbl_pct = _lbl("0%", 18, Color(1, 1, 1, 0.7), UiTheme.font_title)
	_lbl_pct.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_lbl_pct)
	_spinner = _Spinner.new()
	_spinner.custom_minimum_size = Vector2(26, 26)
	_spinner.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_spinner)
	_bar = _Bar.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.anchor_left = 0.3
	_bar.anchor_right = 0.7
	_bar.anchor_top = 0.66
	_bar.anchor_bottom = 0.66
	_bar.offset_top = -8
	_bar.offset_bottom = 8
	_load.add_child(_bar)
	_lbl_card = _lbl("", 10, Color.WHITE, UiTheme.font_semi)
	_lbl_card_sub = _lbl("", 10, Color.WHITE, UiTheme.font_semi)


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
	var ver := _lbl("v1.0  ·  Iron Games Studios", 14, Color(1, 1, 1, 0.45), UiTheme.font_body)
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
	var hot := Color(1.0, 0.2, 0.42)
	var sun := Color(1.0, 0.62, 0.22)
	var mk := func(bg: Color, edge: Color, left: int) -> StyleBoxFlat:
		var sb := UiTheme.box(bg, 6, Color(1, 1, 1, 0.1), 1)
		sb.border_color = edge
		sb.border_width_left = left
		sb.corner_radius_top_left = 2
		sb.corner_radius_bottom_left = 2
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 6
		return sb
	if primary:
		b.add_theme_stylebox_override("normal", mk.call(Color(hot, 0.92), sun, 6))
		b.add_theme_stylebox_override("hover", mk.call(Color(hot.lightened(0.12), 0.97), sun, 8))
		b.add_theme_stylebox_override("pressed", mk.call(Color(sun, 0.97), hot, 8))
	else:
		b.add_theme_stylebox_override("normal", mk.call(Color(0.05, 0.02, 0.08, 0.62), Color(hot, 0.55), 3))
		b.add_theme_stylebox_override("hover", mk.call(Color(0.22, 0.04, 0.16, 0.75), sun, 6))
		b.add_theme_stylebox_override("pressed", mk.call(Color(hot, 0.6), sun, 6))
	var fsb := mk.call(Color(0, 0, 0, 0), sun, 6) as StyleBoxFlat
	fsb.set_border_width_all(2)
	fsb.border_width_left = 6
	fsb.shadow_size = 0
	b.add_theme_stylebox_override("focus", fsb)
	# slide right a little on hover
	b.mouse_entered.connect(func() -> void:
		var tw := b.create_tween()
		tw.tween_property(b, "position:x", 10.0, 0.12))
	b.mouse_exited.connect(func() -> void:
		var tw := b.create_tween()
		tw.tween_property(b, "position:x", 0.0, 0.15))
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
	ic.modulate = Color.WHITE if primary else Color(1.0, 0.72, 0.4)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(ic)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 0)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	var tl := _lbl(text, 26, Color.WHITE, UiTheme.font_title)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(tl)
	if sub != "":
		var sl := _lbl(sub, 15, Color(1, 1, 1, 0.82) if primary else UiTheme.TEXT_DIM, UiTheme.font_semi)
		sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(sl)
	var arrow := TextureRect.new()
	arrow.texture = UiTheme.icon("chevron-right")
	arrow.custom_minimum_size = Vector2(22, 22)
	arrow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	arrow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrow.modulate = Color(1, 1, 1, 0.85) if primary else Color(1, 0.4, 0.55, 0.7)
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
	var story := _menu_button("STORY MODE", "Coming soon", "clapperboard", func() -> void:
		Audio.play_ui("click"))
	story.modulate = Color(1, 1, 1, 0.55)
	_menu_box.add_child(story)
	_menu_box.add_child(_menu_button("SETTINGS", "", "settings", _open_settings))
	_menu_box.add_child(_menu_button("CREDITS", "", "users", _open_credits))
	if OS.get_name() != "Web":
		_menu_box.add_child(_menu_button("QUIT", "", "power", func() -> void: get_tree().quit()))
	# buttons sweep in from the left one after another
	var k := 0
	for c in _menu_box.get_children():
		var ctl := c as Control
		if ctl == null or ctl.is_queued_for_deletion():
			continue
		var m := ctl.modulate
		ctl.modulate = Color(m, 0.0)
		var tw := ctl.create_tween()
		tw.tween_interval(0.06 * k)
		tw.tween_property(ctl, "modulate", m, 0.25)
		k += 1
	_menu_box.position.x = 24.0
	var mt := _menu_box.create_tween()
	mt.tween_property(_menu_box, "position:x", 64.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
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
		["REDLINE I", ""],
		["An Iron Games Studios production", ""],
		["", ""],
		["Design, code, world and vehicles", "Iron Games Studios"],
		["", ""],
		["Character models: \"20 NPC Characters Pack - Lowpoly\" by ANTISEMITIC (Sketchfab), CC BY 4.0. Reduced, rigged and re-posed for this game.", ""],
		["Motion capture: CMU Graphics Lab Motion Capture Database (mocap.cs.cmu.edu), retargeted.", ""],
		["Font: Russo One by Jovanny Lemonad, SIL Open Font License.", ""],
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
func view_prev_not_loading(_v: int) -> bool:
	return _word != null and _word_prev != View.LOADING


func _show(v: int) -> void:
	_word_prev = view
	view = v
	_intro.visible = v == View.INTRO
	if v == View.LOADING and view_prev_not_loading(v):
		_word.restart()
	if _leak_vp != null:
		_leak_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if v == View.INTRO else SubViewport.UPDATE_DISABLED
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


## True while the studio intro plays: the boot work that blocks the main thread waits for it.
func intro_playing() -> bool:
	return view == View.INTRO and not _intro_done


## The title screen over the live city.
func show_title() -> void:
	_title_ready = true
	if view == View.INTRO and not _intro_done:
		return
	if view == View.LOADING and _shown < MIN_BOOT_LOAD and _shot_dir == "":
		_pending = 1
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
	if view == View.LOADING and _shown < MIN_GAME_LOAD:
		_pending = 2
		return
	Audio.music_stop(2.5)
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
		_word_interval = 0.38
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


func _next_key() -> Texture2D:
	# next scene that is not on screen already
	for _k in _key_order.size():
		var tx := _key_tex[int(_key_order[_key_i % _key_order.size()])]
		_key_i += 1
		if not _slot_tex.has(tx):
			return tx
	return _key_tex[0]


func _tick_key_art(dt: float) -> void:
	_slot_age += Vector3(dt, dt, dt)
	_key_t += dt
	# every 1.8 s one panel (in turn) sweeps to a new scene
	if _key_t > 1.8:
		_key_t = 0.0
		var p := _key_n % 3
		_key_n += 1
		var nt := _next_key()
		_load_bg.set_shader_parameter("s%da" % p, _slot_tex[p])
		_load_bg.set_shader_parameter("s%db" % p, nt)
		_slot_tex[p] = nt
		_slot_wipe[p] = 0.0
	for p in 3:
		if _slot_wipe[p] < 1.0:
			_slot_wipe[p] = minf(1.0, _slot_wipe[p] + dt / 0.55)
	_load_bg.set_shader_parameter("wipe", _slot_wipe)
	_load_bg.set_shader_parameter("age", _slot_age)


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
	_shot_next = _t + (2.2 if view == View.LOADING else (0.25 if view == View.INTRO and ((_intro_t > 3.2 and _intro_t < 5.0) or (_intro_t > 9.5 and _intro_t < 10.6)) else (0.9 if view == View.INTRO else 3.0)))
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
	elif view == View.LOADING and _shown > 15.0:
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
			_leak.set_shader_parameter("t", _intro_t)
			(_intro.get_child(2) as _Emblem).t = _intro_t - INTRO_FLARE + 0.15
			_intro.get_child(2).queue_redraw()
			if _intro_t > INTRO_END:
				_end_intro()
		View.LOADING:
			if _pending != 0 and _shown >= (MIN_BOOT_LOAD if _pending == 1 else MIN_GAME_LOAD) and not _busy:
				var what := _pending
				_pending = 0
				if what == 1:
					show_title()
				else:
					hide_all()
				return
			_word.t += dt
			_word.interval = _word_interval
			_word.size = _load.size
			_word.queue_redraw()
			_word_fill.set_shader_parameter("t", _t)
			var vh := maxf(_load.size.y, 1.0)
			_load_bg.set_shader_parameter("aspect", _load.size.x / vh)
			_tick_key_art(dt)
			_bar.queue_redraw()
			_word_fill.set_shader_parameter("top", (_word.letter_y - _word.font_px * 0.75) / vh)
			_word_fill.set_shader_parameter("bottom", (_word.letter_y + _word.font_px * 0.02) / vh)
			_tip_t += dt
			if _tip_t > 7.0:
				_tip_t = 0.0
				_tip_i = (_tip_i + 1) % TIPS.size()
				_set_tip()
			_lbl_tip.modulate.a = clampf(_tip_t / 0.5, 0.0, 1.0) * clampf((7.0 - _tip_t) / 0.4, 0.0, 1.0)
			_bar.value = lerpf(_bar.value, clampf(progress, 0.0, 1.0), minf(1.0, dt * 4.0))
			_lbl_pct.text = "%d%%" % int(round(_bar.value * 100.0))
			var dots := ".".repeat(int(_t * 2.0) % 4)
			_lbl_stage.text = tr(stage) + dots if stage != "" else tr("Loading") + dots
			_spinner.queue_redraw()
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
		_show(View.LOADING)
		if _title_ready and _shot_dir == "":
			_pending = 1, 0.4)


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
			draw_rect(Rect2(0, h * 0.5 - 2 - g, fw, 4 + g * 2), Color(1.0, 0.25, 0.45, 0.07))
		var steps := 24
		for i in steps:
			var f0 := fw * float(i) / steps
			var c := Color(1.0, 0.2, 0.45).lerp(Color(1.0, 0.75, 0.25), float(i) / steps)
			draw_rect(Rect2(f0, h * 0.5 - 2, fw / steps + 0.5, 4), c)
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
	## title screen grade: dark purple on the left behind the menu, a warm sunset glow along the
	## bottom, a vignette and thin cinematic bars
	func _draw() -> void:
		var w := size.x
		var h := size.y
		var c0 := Color(0.04, 0.0, 0.07, 0.86)
		var cl := Color(0.04, 0.0, 0.07, 0.0)
		draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w * 0.6, 0), Vector2(w * 0.6, h), Vector2(0, h)]), PackedColorArray([c0, cl, cl, c0]))
		var g0 := Color(1.0, 0.25, 0.4, 0.0)
		var g1 := Color(1.0, 0.3, 0.35, 0.32)
		draw_polygon(PackedVector2Array([Vector2(0, h * 0.6), Vector2(w, h * 0.6), Vector2(w, h), Vector2(0, h)]), PackedColorArray([g0, g0, g1, g1]))
		var t0 := Color(0.15, 0.02, 0.2, 0.45)
		var t1 := Color(0.15, 0.02, 0.2, 0.0)
		draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h * 0.3), Vector2(0, h * 0.3)]), PackedColorArray([t0, t0, t1, t1]))
		var bar := h * 0.045
		draw_rect(Rect2(0, 0, w, bar), Color(0, 0, 0))
		draw_rect(Rect2(0, h - bar, w, bar), Color(0, 0, 0))
		draw_rect(Rect2(0, bar, w, 2), Color(1.0, 0.25, 0.45, 0.6))
		draw_rect(Rect2(0, h - bar - 2, w, 2), Color(1.0, 0.6, 0.25, 0.6))


class _Logo extends Control:
	## the game's wordmark on the title screen: REDLINE I in white with a red redline stripe
	var compact := false
	var font: Font = load("res://assets/fonts/RussoOne-Regular.ttf")

	var badge: Texture2D = load("res://assets/branding/game_logo.png")

	func _draw() -> void:
		if not compact and badge != null:
			# round game badge, wordmark beside it
			draw_texture_rect(badge, Rect2(-8, -16, 236, 236), false)
			var bx := 244.0
			var by := 98.0
			draw_string(font, Vector2(bx, by), "REDLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 66, UiTheme.TEXT)
			var bw := font.get_string_size("REDLINE ", HORIZONTAL_ALIGNMENT_LEFT, -1, 66).x
			draw_string(font, Vector2(bx + bw, by), "I", HORIZONTAL_ALIGNMENT_LEFT, -1, 66, Color(0.95, 0.12, 0.1))
			var ww := bw + font.get_string_size("I", HORIZONTAL_ALIGNMENT_LEFT, -1, 66).x
			draw_rect(Rect2(bx, by + 12, ww * 0.72, 4), Color(0.95, 0.12, 0.1))
			draw_rect(Rect2(bx + ww * 0.74, by + 12, ww * 0.14, 4), Color(1.0, 0.45, 0.1))
			draw_rect(Rect2(bx + ww * 0.9, by + 12, ww * 0.1, 4), Color(1.0, 0.78, 0.3))
			draw_string(UiTheme.font_semi, Vector2(bx + 2, by + 46), tr("SOLMARE BAY  ·  CYPRESS KEYS  ·  VALLE DORADO"), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 1, 1, 0.7))
			return
		var big := 40.0 if compact else 96.0
		var y1 := big * 0.9
		draw_string(font, Vector2(0, y1), "REDLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, int(big), UiTheme.TEXT)
		var rw := font.get_string_size("REDLINE ", HORIZONTAL_ALIGNMENT_LEFT, -1, int(big)).x
		draw_string(font, Vector2(rw, y1), "I", HORIZONTAL_ALIGNMENT_LEFT, -1, int(big), Color(0.95, 0.12, 0.1))
		var w := rw + font.get_string_size("I", HORIZONTAL_ALIGNMENT_LEFT, -1, int(big)).x
		var sy := y1 + big * 0.18
		draw_rect(Rect2(0, sy, w * 0.72, big * 0.06), Color(0.95, 0.12, 0.1))
		draw_rect(Rect2(w * 0.74, sy, w * 0.14, big * 0.06), Color(1.0, 0.45, 0.1))
		draw_rect(Rect2(w * 0.9, sy, w * 0.1, big * 0.06), Color(1.0, 0.78, 0.3))
		if not compact:
			draw_string(UiTheme.font_semi, Vector2(4, sy + 48), tr("SOLMARE BAY  ·  CYPRESS KEYS  ·  VALLE DORADO"), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1, 0.7))


class _Wordmark extends Control:
	## REDLINE I on the loading screen: the letters arrive one at a time in a shuffled order,
	## each dropping into place with a quick fade; the fill shader (its material) paints them.
	const WORD := "REDLINE I"
	var font: Font = load("res://assets/fonts/RussoOne-Regular.ttf")
	var t := 0.0
	var interval := 1.3
	var order: Array[int] = []
	var font_px := 120.0
	var letter_y := 0.0

	func restart() -> void:
		t = 0.0
		order.clear()
		for i in WORD.length():
			if WORD[i] != " ":
				order.append(i)
		order.shuffle()

	func _draw() -> void:
		if order.is_empty():
			restart()
		if size.x < 200.0:
			return
		font_px = clampf(size.x * 0.11, 48.0, size.y * 0.24)
		var fs := int(font_px)
		var gap := font_px * 0.03
		var widths: Array[float] = []
		var total := 0.0
		for i in WORD.length():
			var cw := font.get_string_size(WORD[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			widths.append(cw)
			total += cw + (gap if i < WORD.length() - 1 else 0.0)
		var x := size.x * 0.5 - total * 0.5
		letter_y = size.y * 0.47 + font_px * 0.36
		for i in WORD.length():
			var k := order.find(i)
			if k >= 0:
				var lt := t - 0.05 - k * interval
				var a := clampf(lt / 0.3, 0.0, 1.0)
				if a > 0.0:
					var e := ease(a, 0.35)
					var dy := -font_px * 0.12 * (1.0 - e)
					draw_string(font, Vector2(x, letter_y + dy), WORD[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, a))
			x += widths[i] + gap


class _Emblem extends Control:
	## studio intro: the Iron Games Studios logo fades in with a slow push-in, then "presents"
	var t := 0.0
	var logo: Texture2D = load("res://assets/branding/studio_logo.png")
	var badge: Texture2D = load("res://assets/branding/game_logo.png")
	const BADGE_AT := 5.85

	func _draw() -> void:
		if t >= BADGE_AT - 0.4:
			_draw_badge(t - BADGE_AT)
		if t < 0.0:
			var hint0 := clampf((t + 2.6) / 0.5, 0.0, 1.0) * 0.35
			draw_string(UiTheme.font_body, Vector2(size.x - 200, size.y - 28), tr("Tap to skip"), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, hint0))
			return
		var a := clampf(t / 0.8, 0.0, 1.0) * clampf((5.6 - t) / 0.6, 0.0, 1.0)
		if a > 0.0 and logo != null:
			var ts := logo.get_size()
			var h := minf(size.y * 0.62, size.x * 0.5 * ts.y / ts.x)
			h *= 1.0 + 0.1 * (1.0 - ease(clampf(t / 1.2, 0.0, 1.0), 0.25)) + 0.04 * ease(clampf(t / 5.6, 0.0, 1.0), 0.6)
			var w := h * ts.x / ts.y
			var r := Rect2(size.x * 0.5 - w * 0.5, size.y * 0.44 - h * 0.5, w, h)
			draw_texture_rect(logo, r, false, Color(1, 1, 1, a))
			# "presents" under the logo
			var b := clampf((t - 2.2) / 0.6, 0.0, 1.0) * a
			if b > 0.0:
				var txt := tr("presents")
				var f3: Font = UiTheme.font_semi
				var tw := f3.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
				var y := r.end.y + 44.0
				draw_string(f3, Vector2(size.x * 0.5 - tw * 0.5, y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(1.0, 0.85, 0.6, b))
				var lw := 140.0 * ease(clampf((t - 2.2) / 1.2, 0.0, 1.0), 0.3)
				draw_line(Vector2(size.x * 0.5 - lw, y + 16), Vector2(size.x * 0.5 + lw, y + 16), Color(1.0, 0.6, 0.2, b), 2.0)
		var hint := 0.35
		draw_string(UiTheme.font_body, Vector2(size.x - 200, size.y - 28), tr("Tap to skip"), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, hint))

	## the REDLINE I badge: the light leaks dim to black, a red shock ring bursts and the badge
	## pops in with a soft glow, drifts closer, then fades into the loading screen
	func _draw_badge(g: float) -> void:
		var dim := clampf((g + 0.4) / 0.5, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.88 * dim))
		if g < 0.0 or badge == null:
			return
		var out := clampf((8.85 - BADGE_AT - g) / 0.55, 0.0, 1.0)
		var a := clampf(g / 0.35, 0.0, 1.0) * out
		var c := Vector2(size.x * 0.5, size.y * 0.48)
		var e := ease(clampf(g / 0.7, 0.0, 1.0), 0.3)
		var d := minf(size.y * 0.74, size.x * 0.6) * (0.78 + 0.22 * e + 0.035 * clampf(g / 2.0, 0.0, 1.0))
		# glow behind the badge
		for i in 6:
			var gr := d * (0.5 + 0.05 * float(i + 1))
			draw_circle(c, gr, Color(0.95, 0.18, 0.08, 0.06 * a * (1.0 - float(i) / 6.0)))
		# shock ring
		var rr := clampf(g / 0.8, 0.0, 1.0)
		if rr < 1.0:
			draw_arc(c, d * (0.5 + 0.55 * ease(rr, 0.4)), 0.0, TAU, 96, Color(1.0, 0.35, 0.15, (1.0 - rr) * 0.8), 3.0 + 6.0 * (1.0 - rr), true)
		draw_texture_rect(badge, Rect2(c - Vector2(d, d) * 0.5, Vector2(d, d)), false, Color(1, 1, 1, a))
		# white flash as it lands
		var fl := clampf(1.0 - absf(g - 0.12) / 0.18, 0.0, 1.0)
		if fl > 0.0:
			draw_circle(c, d * 0.5, Color(1, 0.95, 0.9, 0.35 * fl))
