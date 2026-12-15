class_name MenuPanel
extends Control
## Shop / service menu: a dark glass panel on the right so the 3D preview (the player, a car)
## stays visible. Category tabs, a touch-scrollable list of rows (swatch or icon, name, detail,
## price or state) and a footer with the main action. Keyboard: up/down, enter, escape.

signal closed

var on_select := Callable()     # func(item: Dictionary) -> void   (preview)
var on_confirm := Callable()    # func(item: Dictionary) -> void
var on_tab := Callable()        # func(index: int) -> void
var on_close := Callable()      # func() -> void
var items: Array = []
var sel := -1

var _panel: PanelContainer
var _title: Label
var _sub: Label
var _money: Label
var _tabs: HBoxContainer
var _scroll: ScrollContainer
var _list: VBoxContainer
var _info: Label
var _primary: Button
var _close: Button
var _rows: Array[Button] = []
var _tab_btns: Array[Button] = []
var _primary_text := "Buy"


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiTheme.get_theme()
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.035, 0.05, 0.9), 26, Color(1, 1, 1, 0.1)))
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -640
	_panel.offset_right = -36
	_panel.offset_top = 40
	_panel.offset_bottom = -40
	add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 0)
	head.add_child(hv)
	_title = UiTheme.label("", 40, UiTheme.TEXT, UiTheme.font_title)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hv.add_child(_title)
	_sub = UiTheme.label("", 18, UiTheme.TEXT_DIM, UiTheme.font_semi)
	hv.add_child(_sub)
	_money = UiTheme.label("", 26, UiTheme.MONEY, UiTheme.font_title)
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	head.add_child(_money)
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 6)
	v.add_child(_tabs)
	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.08)
	sep.custom_minimum_size = Vector2(0, 2)
	v.add_child(sep)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.scroll_deadzone = 12
	v.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	_scroll.add_child(_list)
	_info = UiTheme.label("", 18, UiTheme.TEXT_DIM, UiTheme.font_body)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(0, 26)
	v.add_child(_info)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	v.add_child(foot)
	_close = Button.new()
	_close.text = "Back"
	_close.icon = UiTheme.icon("arrow-left")
	_close.expand_icon = false
	_close.custom_minimum_size = Vector2(170, 70)
	_close.add_theme_constant_override("icon_max_width", 26)
	_close.pressed.connect(close)
	foot.add_child(_close)
	_primary = Button.new()
	_primary.text = "Buy"
	_primary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_primary.custom_minimum_size = Vector2(0, 70)
	_primary.add_theme_font_size_override("font_size", 26)
	_primary.add_theme_stylebox_override("normal", UiTheme.box(Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.28), 14, UiTheme.ACCENT, 2))
	_primary.add_theme_stylebox_override("hover", UiTheme.box(Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.4), 14, UiTheme.ACCENT, 2))
	_primary.pressed.connect(confirm)
	foot.add_child(_primary)
	Game.money_changed.connect(func(_c: int, _b: int) -> void: _refresh_money())
	_refresh_money()


func open(title: String, sub := "") -> void:
	_title.text = title
	_sub.text = sub
	_sub.visible = sub != ""
	_refresh_money()
	visible = true


func close() -> void:
	if not visible:
		return
	visible = false
	if on_close.is_valid():
		on_close.call()
	closed.emit()


func set_tabs(names: Array, cur := 0) -> void:
	for b in _tab_btns:
		b.queue_free()
	_tab_btns.clear()
	_tabs.visible = names.size() > 1
	for i in names.size():
		var b := Button.new()
		b.text = String(names[i])
		b.toggle_mode = true
		b.button_pressed = i == cur
		b.custom_minimum_size = Vector2(0, 52)
		b.add_theme_font_size_override("font_size", 19)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		b.pressed.connect(func() -> void: select_tab(idx))
		_tabs.add_child(b)
		_tab_btns.append(b)


func select_tab(i: int) -> void:
	for k in _tab_btns.size():
		_tab_btns[k].button_pressed = k == i
	if on_tab.is_valid():
		on_tab.call(i)


## items: [{name, desc, price (int, -1 hides), tag ("OWNED", "EQUIPPED", ...), color, icon, disabled}]
func set_items(p_items: Array, keep_sel := false) -> void:
	var old := sel
	items = p_items
	for b in _rows:
		b.queue_free()
	_rows.clear()
	for i in items.size():
		var it: Dictionary = items[i]
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(0, 76)
		b.add_theme_stylebox_override("normal", UiTheme.box(Color(1, 1, 1, 0.045), 14))
		b.add_theme_stylebox_override("hover", UiTheme.box(Color(1, 1, 1, 0.08), 14))
		b.add_theme_stylebox_override("pressed", UiTheme.box(Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.2), 14, UiTheme.ACCENT, 2))
		b.add_theme_stylebox_override("hover_pressed", UiTheme.box(Color(UiTheme.ACCENT.r, UiTheme.ACCENT.g, UiTheme.ACCENT.b, 0.26), 14, UiTheme.ACCENT, 2))
		var h := HBoxContainer.new()
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 14
		h.offset_right = -16
		h.add_theme_constant_override("separation", 14)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		if it.has("color"):
			var sw := Panel.new()
			sw.custom_minimum_size = Vector2(44, 44)
			sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sw.add_theme_stylebox_override("panel", UiTheme.box(it["color"], 22, Color(1, 1, 1, 0.35), 2))
			sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(sw)
		elif it.has("icon"):
			var ic := TextureRect.new()
			ic.texture = UiTheme.icon(String(it["icon"]))
			ic.custom_minimum_size = Vector2(34, 34)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			ic.modulate = Color(1, 1, 1, 0.85)
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(ic)
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.add_theme_constant_override("separation", 0)
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(tv)
		var nl := UiTheme.label(String(it.get("name", "")), 22, UiTheme.TEXT, UiTheme.font_semi)
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(nl)
		if String(it.get("desc", "")) != "":
			var dl := UiTheme.label(String(it["desc"]), 16, UiTheme.TEXT_DIM)
			dl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tv.add_child(dl)
		var tag := String(it.get("tag", ""))
		var price := int(it.get("price", -1))
		var rl: Label
		if tag != "":
			rl = UiTheme.label(tag, 18, UiTheme.ACCENT, UiTheme.font_bold)
		elif price >= 0:
			rl = UiTheme.label("FREE" if price == 0 else Game.money_str(price), 24,
				UiTheme.MONEY if price <= Game.cash + Game.bank else UiTheme.DANGER, UiTheme.font_title)
		if rl:
			rl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			rl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(rl)
		if it.get("disabled", false):
			b.modulate = Color(1, 1, 1, 0.45)
		var idx := i
		b.pressed.connect(func() -> void: select(idx))
		_list.add_child(b)
		_rows.append(b)
	sel = -1
	if items.is_empty():
		_info.text = "Nothing here yet."
		_primary.disabled = true
		return
	select(clampi(old, 0, items.size() - 1) if keep_sel and old >= 0 else 0)


func select(i: int) -> void:
	if i < 0 or i >= items.size():
		return
	sel = i
	for k in _rows.size():
		_rows[k].button_pressed = k == i
	var it: Dictionary = items[i]
	_info.text = String(it.get("info", it.get("desc", "")))
	var price := int(it.get("price", -1))
	var txt := String(it.get("action", _primary_text))
	if price > 0 and not it.has("action") and String(it.get("tag", "")) == "":
		txt = "%s  %s" % [tr(_primary_text), Game.money_str(price)]
	_primary.text = txt
	_primary.disabled = bool(it.get("disabled", false))
	_ensure_visible(i)
	if on_select.is_valid():
		on_select.call(it)


func confirm() -> void:
	if sel < 0 or sel >= items.size() or _primary.disabled:
		return
	if on_confirm.is_valid():
		on_confirm.call(items[sel])


func set_primary(text: String) -> void:
	_primary_text = text


func set_info(text: String) -> void:
	_info.text = text


func _refresh_money() -> void:
	if _money:
		_money.text = tr("%s\nBank %s") % [Game.money_str(Game.cash), Game.money_str(Game.bank)]
		_money.add_theme_font_size_override("font_size", 24)


func _ensure_visible(i: int) -> void:
	if i < _rows.size() and is_inside_tree():
		_scroll.ensure_control_visible.call_deferred(_rows[i])


func _unhandled_input(ev: InputEvent) -> void:
	if not visible:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.keycode:
			KEY_DOWN, KEY_S:
				select(mini(sel + 1, items.size() - 1))
			KEY_UP, KEY_W:
				select(maxi(sel - 1, 0))
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				confirm()
			KEY_ESCAPE, KEY_BACKSPACE:
				close()
			KEY_LEFT, KEY_Q:
				_tab_step(-1)
			KEY_RIGHT, KEY_TAB:
				_tab_step(1)
			_:
				return
		get_viewport().set_input_as_handled()


func _tab_step(d: int) -> void:
	if _tab_btns.size() < 2:
		return
	var cur := 0
	for k in _tab_btns.size():
		if _tab_btns[k].button_pressed:
			cur = k
	select_tab(wrapi(cur + d, 0, _tab_btns.size()))
