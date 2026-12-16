class_name TouchControls
extends Control
## Multi-touch on-screen controls: floating left stick, right-side camera drag, context buttons
## and vehicle pedals. Every button can be moved and resized (layout stored in Settings).

signal layout_edited

const REF_H := 960.0
# action, default centre (normalised), radius (px at 960 p), icon, contexts, hold, shape(0 round,1 pedal), label
const DEFS := [
	["jump", Vector2(0.915, 0.6), 48.0, "arrow-up", "foot", false, 0, ""],
	["sprint", Vector2(0.845, 0.8), 58.0, "footprints", "foot", true, 0, ""],
	["attack", Vector2(0.735, 0.86), 40.0, "zap", "foot", false, 0, ""],
	["interact", Vector2(0.815, 0.57), 42.0, "hand", "foot,vehicle", false, 0, ""],
	["enter", Vector2(0.94, 0.4), 42.0, "car", "foot,vehicle,air", false, 0, ""],
	["accel", Vector2(0.93, 0.76), 66.0, "arrow-up", "vehicle", true, 1, "GAS"],
	["brake", Vector2(0.8, 0.81), 58.0, "arrow-down", "vehicle", true, 1, "BRAKE"],
	["handbrake", Vector2(0.685, 0.86), 38.0, "", "vehicle", true, 0, "HB"],
	["horn", Vector2(0.7, 0.68), 34.0, "volume-2", "vehicle", true, 0, ""],
	["lights", Vector2(0.94, 0.27), 30.0, "lightbulb", "vehicle,air", false, 0, ""],
	["camera", Vector2(0.875, 0.27), 30.0, "eye", "vehicle,air", false, 0, ""],
	["air_up", Vector2(0.93, 0.72), 62.0, "arrow-up", "air", true, 1, "UP"],
	["air_down", Vector2(0.82, 0.8), 56.0, "arrow-down", "air", true, 1, "DOWN"],
	["yaw_l", Vector2(0.62, 0.88), 40.0, "rotate-ccw", "air", true, 0, ""],
	["yaw_r", Vector2(0.715, 0.88), 40.0, "rotate-cw", "air", true, 0, ""],
	["steer_l", Vector2(0.08, 0.8), 52.0, "chevron-left", "steer_buttons", true, 0, ""],
	["steer_r", Vector2(0.22, 0.8), 52.0, "chevron-right", "steer_buttons", true, 0, ""],
	["map", Vector2(0.845, 0.2), 30.0, "map", "foot,vehicle,air", false, 0, ""],
	["phone", Vector2(0.905, 0.2), 30.0, "smartphone", "foot,vehicle,air", false, 0, ""],
	["pause", Vector2(0.965, 0.2), 30.0, "pause", "foot,vehicle,air", false, 0, ""],
]
const STICK_R := 74.0
## Names shown on the buttons while the layout is being edited.
const ACTION_NAMES := {"jump": "Jump", "sprint": "Sprint", "attack": "Attack", "interact": "Interact", "enter": "Enter / exit",
	"accel": "Gas", "brake": "Brake", "handbrake": "Handbrake", "horn": "Horn", "lights": "Lights", "camera": "Camera",
	"steer_l": "Steer left", "steer_r": "Steer right", "map": "Map", "phone": "Phone", "pause": "Pause", "stick": "Move",
	"air_up": "Climb / throttle up", "air_down": "Descend / throttle down", "yaw_l": "Yaw left", "yaw_r": "Yaw right"}

class W:
	extends RefCounted
	var action := ""
	var pos := Vector2.ZERO
	var radius := 40.0
	var size := 1.0
	var icon: Texture2D
	var contexts := PackedStringArray()
	var hold := false
	var shape := 0
	var label := ""
	var touch := -1
	var available := true
	var flash := 0.0

var widgets: Array[W] = []
var editing := false
var selected: W = null
var opacity := 0.85
var _drawn_key := ""
var _stick_touch := -1
var _stick_base := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _look_touches := {}      # index -> last position
var _font: Font
var _edit_drag := Vector2.ZERO


func _ready() -> void:
	# already inside the sized HUD root: set the offsets too, or the rect keeps its zero size
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = load("res://assets/fonts/Rajdhani-Bold.ttf")
	Lang.changed.connect(queue_redraw)
	for d in DEFS:
		var w := W.new()
		w.action = d[0]
		w.pos = d[1]
		w.radius = d[2]
		if d[3] != "":
			w.icon = load("res://assets/icons/%s.svg" % d[3])
		w.contexts = (d[4] as String).split(",")
		w.hold = d[5]
		w.shape = d[6]
		w.label = d[7]
		widgets.append(w)
	apply_layout()
	Settings.changed.connect(apply_layout)


func apply_layout() -> void:
	opacity = Settings.hud_opacity
	for w in widgets:
		var l: Dictionary = Settings.controls_layout.get(w.action, {})
		var d := _def(w.action)
		w.pos = l.get("pos", d[1])
		w.size = l.get("size", 1.0)
	queue_redraw()


func _def(action: String) -> Array:
	for d in DEFS:
		if d[0] == action:
			return d
	return []


func reset_layout() -> void:
	Settings.controls_layout = {}
	apply_layout()


func save_layout() -> void:
	var lay := {}
	for w in widgets:
		lay[w.action] = {"pos": w.pos, "size": w.size}
	Settings.controls_layout = lay
	Settings.save_settings()
	layout_edited.emit()


func set_available(action: String, on: bool, icon := "") -> void:
	for w in widgets:
		if w.action == action:
			if w.available != on:
				w.available = on
				queue_redraw()
			if icon != "":
				var t: Texture2D = load("res://assets/icons/%s.svg" % icon)
				if t != w.icon:
					w.icon = t
					queue_redraw()


func set_label(action: String, label: String) -> void:
	for w in widgets:
		if w.action == action and w.label != label:
			w.label = label
			queue_redraw()


func _scale() -> float:
	return size.y / REF_H * Settings.hud_scale


func _visible(w: W) -> bool:
	if editing:
		return Controls.context in w.contexts or (w.contexts[0] == "steer_buttons" and Settings.steering_mode == 1)
	if not w.available:
		return false
	if w.contexts[0] == "steer_buttons":
		return Controls.context == "vehicle" and Settings.steering_mode == 1
	return Controls.context in w.contexts


func _center(w: W) -> Vector2:
	return w.pos * size


func _radius(w: W) -> float:
	return w.radius * w.size * _scale()


func _hit(w: W, p: Vector2) -> bool:
	var c := _center(w)
	var r := _radius(w)
	if w.shape == 1:
		return absf(p.x - c.x) < r * 0.72 and absf(p.y - c.y) < r * 1.05
	return p.distance_to(c) < r * 1.15


func _input(ev: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if ev is InputEventScreenTouch:
		_touch(ev.index, ev.position, ev.pressed)
	elif ev is InputEventScreenDrag:
		_drag(ev.index, ev.position, ev.relative)


func _touch(idx: int, p: Vector2, pressed: bool) -> void:
	if pressed:
		for w in widgets:
			if _visible(w) and _hit(w, p):
				if editing:
					selected = w
					_edit_drag = p - _center(w)
					w.touch = idx
				else:
					w.touch = idx
					w.flash = 1.0
					Controls.press(w.action)
					_apply_axis(w, true)
				queue_redraw()
				get_viewport().set_input_as_handled()
				return
		if editing:
			return
		if p.x < size.x * 0.42 and p.y > size.y * 0.3 and _stick_touch < 0 and not (Controls.context == "vehicle" and Settings.steering_mode != 0):
			_stick_touch = idx
			_stick_base = p
			_stick_pos = p
			queue_redraw()
		else:
			_look_touches[idx] = p
	else:
		for w in widgets:
			if w.touch == idx:
				w.touch = -1
				if editing:
					save_layout()
				else:
					Controls.release(w.action)
					_apply_axis(w, false)
				queue_redraw()
		if idx == _stick_touch:
			_stick_touch = -1
			Controls.touch_move = Vector2.ZERO
			Controls.touch_steer = 0.0
			queue_redraw()
		_look_touches.erase(idx)


func _drag(idx: int, p: Vector2, rel: Vector2) -> void:
	if editing:
		for w in widgets:
			if w.touch == idx:
				w.pos = ((p - _edit_drag) / size).clamp(Vector2(0.03, 0.04), Vector2(0.97, 0.96))
				queue_redraw()
		return
	if idx == _stick_touch:
		var d := p - _stick_base
		var r := STICK_R * _scale()
		if d.length() > r:
			# floating stick follows the finger when pulled past the rim
			_stick_base += d - d.normalized() * r
			d = d.normalized() * r
		_stick_pos = _stick_base + d
		var v := d / r
		Controls.touch_move = Vector2(v.x, -v.y)
		Controls.touch_steer = clampf(v.x * 1.15, -1.0, 1.0)
		queue_redraw()
		return
	if _look_touches.has(idx):
		Controls.look += rel * 1.25
		_look_touches[idx] = p
		return
	# finger slid off a held button onto the screen: keep the button behaviour
	for w in widgets:
		if w.touch == idx and w.shape == 1:
			return


func _apply_axis(w: W, on: bool) -> void:
	match w.action:
		"accel":
			Controls.touch_throttle = 1.0 if on else 0.0
		"brake":
			Controls.touch_brake = 1.0 if on else 0.0
		"steer_l":
			Controls.touch_steer = -1.0 if on else 0.0
		"steer_r":
			Controls.touch_steer = 1.0 if on else 0.0
		"air_up":
			Controls.touch_up = 1.0 if on else 0.0
		"air_down":
			Controls.touch_down = 1.0 if on else 0.0
		"yaw_l":
			Controls.touch_yaw = -1.0 if on else 0.0
		"yaw_r":
			Controls.touch_yaw = 1.0 if on else 0.0


func _process(delta: float) -> void:
	# context switches (on foot / driving / menus) change which buttons exist
	var key := "%s|%d|%s" % [Controls.context, Settings.steering_mode, Controls.using_touch]
	var dirty := key != _drawn_key
	_drawn_key = key
	for w in widgets:
		if w.flash > 0.0:
			w.flash = maxf(0.0, w.flash - delta * 4.0)
			dirty = true
	if dirty or editing:
		queue_redraw()


func release_all() -> void:
	for w in widgets:
		if w.touch >= 0:
			w.touch = -1
			Controls.release(w.action)
			_apply_axis(w, false)
	_stick_touch = -1
	_look_touches.clear()
	Controls.release_all()
	queue_redraw()


func _draw() -> void:
	var a := opacity
	var s := _scale()
	# stick
	if _stick_touch >= 0:
		var r := STICK_R * s
		draw_circle(_stick_base, r, Color(0, 0, 0, 0.22 * a))
		draw_arc(_stick_base, r, 0.0, TAU, 48, Color(1, 1, 1, 0.35 * a), 2.0 * s, true)
		draw_circle(_stick_pos, r * 0.42, Color(1, 1, 1, 0.55 * a))
	elif not editing and Controls.using_touch and (Controls.context == "foot" or Controls.context == "air" or (Controls.context == "vehicle" and Settings.steering_mode == 0)):
		var hint := Vector2(size.x * 0.13, size.y * 0.78)
		draw_arc(hint, STICK_R * s, 0.0, TAU, 48, Color(1, 1, 1, 0.12 * a), 2.0 * s, true)
		draw_circle(hint, STICK_R * s * 0.4, Color(1, 1, 1, 0.1 * a))
	for w in widgets:
		if not _visible(w):
			continue
		var c := _center(w)
		var r := _radius(w)
		var pressed := w.touch >= 0 and not editing
		var fill := Color(0.04, 0.05, 0.07, 0.42 * a)
		if pressed:
			fill = Color(1, 1, 1, 0.28 * a)
		if w.flash > 0.0:
			fill = fill.lerp(Color(1, 1, 1, 0.35 * a), w.flash * 0.6)
		var rim := Color(1, 1, 1, 0.5 * a)
		if editing:
			rim = Color(0.35, 0.8, 1.0, 0.95) if w == selected else Color(1, 1, 1, 0.8)
		if w.shape == 1:
			var rect := Rect2(c - Vector2(r * 0.72, r * 1.05), Vector2(r * 1.44, r * 2.1))
			var sb := StyleBoxFlat.new()
			sb.bg_color = fill
			sb.border_color = rim
			sb.set_border_width_all(int(maxf(1.0, 2.0 * s)))
			sb.set_corner_radius_all(int(r * 0.35))
			draw_style_box(sb, rect)
			if w.icon:
				var isz := r * 0.6
				draw_texture_rect(w.icon, Rect2(c - Vector2(isz, isz) * 0.5 - Vector2(0, r * 0.28), Vector2(isz, isz)), false, Color(1, 1, 1, 0.9 * a))
			var fs := int(r * 0.32)
			if fs >= 4 and w.label != "":
				draw_string(_font, c + Vector2(-r * 0.6, r * 0.55), tr(w.label), HORIZONTAL_ALIGNMENT_CENTER, r * 1.2, fs, Color(1, 1, 1, 0.85 * a))
		else:
			draw_circle(c, r, fill)
			draw_arc(c, r, 0.0, TAU, 48, rim, maxf(1.0, 2.0 * s), true)
			if w.icon:
				var isz := r * 0.95
				draw_texture_rect(w.icon, Rect2(c - Vector2(isz, isz) * 0.5, Vector2(isz, isz)), false, Color(1, 1, 1, 0.92 * a))
			elif w.label != "" and r > 8.0:
				var fs := int(r * 0.62)
				draw_string(_font, c + Vector2(-r, fs * 0.36), tr(w.label), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fs, Color(1, 1, 1, 0.9 * a))
		if editing:
			var fs2 := int(14 * s)
			draw_string(_font, c + Vector2(-60 * s, r + 16 * s), Lang.upper(tr(String(ACTION_NAMES.get(w.action, w.action)))), HORIZONTAL_ALIGNMENT_CENTER, 120 * s, fs2, Color(1, 1, 1, 0.8))


func resize_selected(delta: float) -> void:
	if selected:
		selected.size = clampf(selected.size + delta, 0.6, 1.8)
		save_layout()
		queue_redraw()
