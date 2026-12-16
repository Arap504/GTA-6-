class_name Speedo
extends Control
## Digital vehicle cluster for the HUD: segmented rev bar, speed, gear and vehicle condition.

var v: Vehicle
var _speed := 0.0
var _rpm := 0.0
var _box: StyleBoxFlat


func _ready() -> void:
	custom_minimum_size = Vector2(300, 118)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box = UiTheme.box(Color(0.02, 0.025, 0.035, 0.6), 18, Color(1, 1, 1, 0.08))


func _process(dt: float) -> void:
	var ok := v != null and is_instance_valid(v)
	visible = ok
	if not ok:
		return
	_speed = lerpf(_speed, v.speed_kmh(), minf(1.0, dt * 8.0))
	var r := v.rpm / maxf(1.0, float(v.spec["redline"]))
	if v.is_aircraft():
		r = v.lever if v.kind == VehicleSpecs.Body.PLANE else v.spool
	_rpm = lerpf(_rpm, r, minf(1.0, dt * 10.0))
	queue_redraw()


func _draw() -> void:
	if v == null or not is_instance_valid(v):
		return
	var w := size.x
	draw_style_box(_box, Rect2(Vector2.ZERO, size))
	var n := 24
	var seg := (w - 40.0) / n
	for i in n:
		var f := float(i) / n
		var col := UiTheme.ACCENT if f < 0.75 else (UiTheme.ACCENT2 if f < 0.9 else UiTheme.DANGER)
		col.a = 0.95 if f < _rpm else 0.13
		draw_rect(Rect2(20.0 + i * seg, 14.0, seg - 3.0, 8.0), col)
	var ft: Font = UiTheme.font_title
	var fs: Font = UiTheme.font_semi
	var txt := str(int(round(_speed)))
	draw_string(ft, Vector2(20, 84), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 60, UiTheme.TEXT)
	var tw := ft.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 60).x
	draw_string(fs, Vector2(28 + tw, 82), tr("KM/H"), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiTheme.TEXT_DIM)
	if v.is_aircraft():
		_draw_air(w)
		return
	var g := "R" if v.gear < 0 else ("N" if v.gear == 0 else str(v.gear))
	if v.kind == VehicleSpecs.Body.BOAT:
		g = "R" if v.gear < 0 else "F"
	var c := Vector2(w - 48, 62)
	draw_arc(c, 25.0, 0.0, TAU, 40, Color(1, 1, 1, 0.16), 3.0, true)
	draw_arc(c, 25.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(_rpm, 0.0, 1.0), 40, UiTheme.ACCENT, 3.0, true)
	var gw := ft.get_string_size(g, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
	draw_string(ft, c + Vector2(-gw * 0.5, 12), g, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, UiTheme.TEXT)
	var hp := clampf(v.health / 1000.0, 0.0, 1.0)
	draw_rect(Rect2(20, 100, w - 104, 5), Color(1, 1, 1, 0.12))
	draw_rect(Rect2(20, 100, (w - 104) * hp, 5), Color(0.36, 0.86, 0.46).lerp(UiTheme.DANGER, 1.0 - hp))
	if v.siren_on:
		draw_string(fs, Vector2(w - 150, 84), tr("SIREN"), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiTheme.DANGER)
	elif v.lights_on:
		draw_string(fs, Vector2(w - 150, 84), tr("LIGHTS"), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiTheme.ACCENT)


## Aircraft: altitude above the ground and climb rate instead of the gear, stall warning.
func _draw_air(w: float) -> void:
	var ft: Font = UiTheme.font_title
	var fs: Font = UiTheme.font_semi
	var alt := str(int(round(v.agl)))
	var aw := ft.get_string_size(alt, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
	draw_string(ft, Vector2(w - 24 - aw, 70), alt, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, UiTheme.TEXT)
	draw_string(fs, Vector2(w - 92, 88), tr("ALT M"), HORIZONTAL_ALIGNMENT_RIGHT, 68, 14, UiTheme.TEXT_DIM)
	var vy := v.linear_velocity.y
	var arrow := "▲" if vy > 0.8 else ("▼" if vy < -0.8 else "•")
	draw_string(fs, Vector2(w - 116, 70), arrow, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiTheme.ACCENT if vy > -4.0 else UiTheme.DANGER)
	var hp := clampf(v.health / 1000.0, 0.0, 1.0)
	draw_rect(Rect2(20, 100, w - 104, 5), Color(1, 1, 1, 0.12))
	draw_rect(Rect2(20, 100, (w - 104) * hp, 5), Color(0.36, 0.86, 0.46).lerp(UiTheme.DANGER, 1.0 - hp))
	if v.stalling and fmod(Time.get_ticks_msec() * 0.002, 1.0) < 0.6:
		draw_string(fs, Vector2(w - 150, 40), tr("STALL"), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiTheme.DANGER)
	elif v.kind == VehicleSpecs.Body.HELI and v.spool < 0.95 and v.engine_on:
		draw_string(fs, Vector2(w - 170, 40), tr("ROTOR %d%%") % int(v.spool * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiTheme.ACCENT2)
