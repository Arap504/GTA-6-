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
	_rpm = lerpf(_rpm, v.rpm / maxf(1.0, float(v.spec["redline"])), minf(1.0, dt * 10.0))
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
