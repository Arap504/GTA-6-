class_name Minimap
extends Control
## Round HUD minimap. The pre-rendered city map is sampled by a shader around the player and
## turned with the camera; the GPS route, places, the player's vehicles, police (when wanted or
## with the scanner), the destination (kept on the rim when far) and a north marker are drawn
## on top. Zooms out with speed. Tap it to open the full map.

signal tapped

const DIAM := 236.0
const BASE_ICONS := ["home", "property", "business", "hospital", "police", "bank", "clothing", "barber", "gym",
	"gas", "dealer", "modshop", "garage", "club", "hotel", "airport", "marina", "office", "warehouse"]

var map: MapData
var gps: Gps
var radius_m := 110.0
var center := Vector3.ZERO
var yaw := 0.0
var facing := 0.0
var extra_blips: Array = []        # [{pos, icon, color, rim}] from other systems (missions)
var _disc: ColorRect
var _ov: Control
var _mat: ShaderMaterial
var _label: Label
var _blips: Array = []             # [pos, texture, colour, rim]
var _blip_t := 0.0
var _label_t := 0.0
var _flash := 0.0
var _tex := {}
var _font: Font
var _was_indoors := false


func _ready() -> void:
	size = Vector2(DIAM, DIAM)
	process_priority = 100   # after the camera rig has moved this frame: no rotation lag
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = load("res://assets/fonts/Rajdhani-Bold.ttf")
	_disc = ColorRect.new()
	_disc.size = size
	_disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://src/shaders/minimap.gdshader")
	_disc.material = _mat
	add_child(_disc)
	_ov = Control.new()
	_ov.size = size
	_ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ov.draw.connect(_draw_overlay)
	add_child(_ov)
	_label = UiTheme.label("", 17, UiTheme.TEXT, UiTheme.font_semi)
	_label.position = Vector2(4, DIAM + 20)
	_label.size = Vector2(DIAM + 60, 24)
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_label.clip_text = true
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	visible = false


func set_map(m: MapData, g: Gps) -> void:
	map = m
	gps = g
	_mat.set_shader_parameter("map_tex", m.tex)
	visible = Settings.minimap


func _icon(name: String) -> Texture2D:
	var t: Texture2D = _tex.get(name)
	if t == null:
		t = UiTheme.icon(name)
		_tex[name] = t
	return t


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed:
		if (ev.position - size * 0.5).length() < DIAM * 0.5:
			tapped.emit()
			accept_event()


func _process(dt: float) -> void:
	if map == null or map.tex == null:
		return
	visible = Settings.minimap
	if not visible:
		return
	var pl: Player = Game.player
	if pl == null:
		return
	var indoors := pl.indoors and Game.main != null and Game.main.get("interiors") != null
	var speed := 0.0
	if indoors:
		center = Game.main.interiors.door_pos
	else:
		center = pl.global_position
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam:
			var f := -cam.global_basis.z
			if Vector2(f.x, f.z).length() > 0.05:
				yaw = atan2(-f.x, -f.z)
		facing = pl.facing
		if pl.state == Player.St.VEHICLE and pl.vehicle:
			speed = pl.vehicle.linear_velocity.length()
			facing = pl.vehicle.global_rotation.y
	var want := 135.0 if speed < 3.0 else lerpf(180.0, 380.0, clampf((speed - 3.0) / 30.0, 0.0, 1.0))
	radius_m = lerpf(radius_m, want, minf(1.0, dt * 1.5))
	_mat.set_shader_parameter("center", MapData.to_px(center) / MapData.SIZE)
	_mat.set_shader_parameter("rot", yaw)
	_mat.set_shader_parameter("span", radius_m / 0.93 / MapData.WORLD)
	_mat.set_shader_parameter("opacity", clampf(Settings.hud_opacity + 0.15, 0.5, 1.0))
	var wanted := Game.wanted
	_flash += dt
	if wanted > 0:
		var red := fmod(_flash, 0.7) < 0.35
		_mat.set_shader_parameter("alert", Color(0.95, 0.15, 0.15, 0.9) if red else Color(0.2, 0.4, 1.0, 0.9))
	else:
		_mat.set_shader_parameter("alert", Color(0, 0, 0, 0))
	_blip_t -= dt
	if _blip_t <= 0.0:
		_blip_t = 0.33
		_collect_blips(indoors)
	_label_t -= dt
	if _label_t <= 0.0 or indoors != _was_indoors:
		_label_t = 0.5
		_was_indoors = indoors
		if indoors:
			var bd: CityData.Building = Game.main.interiors.cur_bd
			_label.text = tr("INDOORS") + "  ·  " + (bd.name if bd else "")
		else:
			var st := map.street_at(center, 30.0)
			_label.text = map.district_upper(center) + ("  ·  " + st if st != "" else "")
	_ov.queue_redraw()


func _collect_blips(indoors: bool) -> void:
	_blips.clear()
	var r2 := (radius_m * 1.1) * (radius_m * 1.1)
	var guide: bool = Game.flag("city_guide")
	for p: Dictionary in map.places:
		var cat := String(p["cat"])
		if not guide and cat not in BASE_ICONS:
			continue
		if cat == "property" and Game.owns_property(String(p["prop_id"])):
			cat = "home"
		var q: Vector3 = p["pos"]
		if Vector2(q.x - center.x, q.z - center.z).length_squared() < r2:
			_blips.append([q, _icon(MapData.cat_icon(cat)), MapData.cat_color(cat), false])
	# the player's vehicles
	if Game.main and Game.main.get("garage"):
		var tracker: bool = Game.flag("tracker")
		for rec: Dictionary in Game.owned_vehicles:
			if String(rec.get("where", "street")) != "street":
				continue
			var v: Vehicle = Game.main.garage.nodes.get(String(rec["plate"]))
			if v != null and is_instance_valid(v) and v == (Game.player as Player).vehicle:
				continue
			var vp: Vector3 = v.global_position if v != null and is_instance_valid(v) else rec.get("pos", Vector3.ZERO)
			if tracker or Vector2(vp.x - center.x, vp.z - center.z).length_squared() < r2:
				_blips.append([vp, _icon("car"), Color(0.55, 0.85, 1.0), tracker])
	# police: always while wanted, with the scanner at any time
	if not indoors and Game.police and (Game.wanted > 0 or Game.flag("scanner")):
		var pol: Police = Game.police
		for v in pol.unit_vehicles():
			if is_instance_valid(v):
				_blips.append([v.global_position, null, Color(1, 0.2, 0.2), false])
	for b: Dictionary in extra_blips:
		_blips.append([b["pos"], _icon(String(b.get("icon", "map-pin"))), b.get("color", UiTheme.ACCENT2), bool(b.get("rim", true))])


func _to_local(p: Vector3) -> Vector2:
	var dx := p.x - center.x
	var dz := p.z - center.z
	var c := cos(yaw)
	var s := sin(yaw)
	var k := DIAM * 0.5 * 0.93 / radius_m
	return Vector2(dx * c - dz * s, dx * s + dz * c) * k


func _draw_overlay() -> void:
	var R := DIAM * 0.5
	var ctr := Vector2(R, R)
	var rin := R * 0.93
	# GPS route
	if gps != null and gps.active and gps.route.size() > 1:
		var segs := PackedVector2Array()
		var i0 := maxi(0, gps._seg)
		var lim := gps.progress + radius_m * 5.0
		var prev := _to_local(Game.player.global_position if not (Game.player as Player).indoors else center)
		if i0 + 1 < gps.route.size():
			prev = _to_local(gps.route[i0])
		for i in range(i0 + 1, gps.route.size()):
			var cur := _to_local(gps.route[i])
			var cl := _clip(prev, cur, rin - 3.0)
			if cl.size() == 2:
				segs.append(cl[0] + ctr)
				segs.append(cl[1] + ctr)
			prev = cur
			if gps.route_s[i] > lim:
				break
		if segs.size() >= 2:
			_ov.draw_multiline(segs, Color(0.02, 0.05, 0.1, 0.85), 8.0, true)
			_ov.draw_multiline(segs, Color(0.62, 0.45, 1.0), 4.5, true)
	# places, vehicles, police
	var blink := fmod(_flash, 0.7) < 0.35
	for b: Array in _blips:
		var lp := _to_local(b[0])
		var on_rim := false
		if lp.length() > rin - 12.0:
			if not b[3]:
				continue
			lp = lp.normalized() * (rin - 12.0)
			on_rim = true
		var pos := lp + ctr
		var tex: Texture2D = b[1]
		var col: Color = b[2]
		if tex == null:
			var pc := Color(1, 0.2, 0.2) if blink else Color(0.25, 0.45, 1.0)
			_ov.draw_circle(pos, 6.0, Color(0, 0, 0, 0.6))
			_ov.draw_circle(pos, 4.5, pc)
			continue
		_ov.draw_circle(pos, 12.5, Color(0.02, 0.03, 0.05, 0.85 if not on_rim else 0.7))
		_ov.draw_arc(pos, 12.5, 0.0, TAU, 24, Color(col.r, col.g, col.b, 0.75), 1.5, true)
		_ov.draw_texture_rect(tex, Rect2(pos - Vector2(8, 8), Vector2(16, 16)), false, col)
	# destination
	if gps != null and gps.active:
		var lp2 := _to_local(gps.target)
		var far := lp2.length() > rin - 12.0
		if far:
			lp2 = lp2.normalized() * (rin - 12.0)
		var tp := lp2 + ctr
		_ov.draw_circle(tp, 13.0, Color(0.02, 0.03, 0.05, 0.9))
		_ov.draw_circle(tp, 9.5, Color(0.62, 0.45, 1.0))
		_ov.draw_texture_rect(_icon("map-pin"), Rect2(tp - Vector2(7, 7), Vector2(14, 14)), false, Color.WHITE)
	# north
	var n := Vector2(sin(yaw), -cos(yaw)) * (rin - 2.0) + ctr
	_ov.draw_circle(n, 11.0, Color(0.02, 0.03, 0.05, 0.92))
	_ov.draw_string(_font, n + Vector2(-8, 6), "K" if Lang.is_tr() else "N", HORIZONTAL_ALIGNMENT_CENTER, 16, 16, Color(1, 1, 1, 0.95))
	# the player
	var a := yaw - facing
	var tri := PackedVector2Array([Vector2(0, -12), Vector2(8.5, 9), Vector2(0, 4.5), Vector2(-8.5, 9)])
	var out := PackedVector2Array()
	for v in tri:
		out.append(v.rotated(a) + ctr)
	var outline := PackedVector2Array()
	for v in tri:
		outline.append((v * 1.35).rotated(a) + ctr)
	_ov.draw_colored_polygon(outline, Color(0.02, 0.03, 0.05, 0.85))
	_ov.draw_colored_polygon(out, Color(1, 1, 1))


## Part of segment a-b inside the circle of radius r around the origin ([] when outside).
static func _clip(a: Vector2, b: Vector2, r: float) -> PackedVector2Array:
	var d := b - a
	var A := d.dot(d)
	var C := a.dot(a) - r * r
	if A < 0.000001:
		return PackedVector2Array() if C > 0.0 else PackedVector2Array([a, b])
	var B := 2.0 * a.dot(d)
	var disc := B * B - 4.0 * A * C
	if disc <= 0.0:
		return PackedVector2Array()
	var sq := sqrt(disc)
	var t0 := maxf((-B - sq) / (2.0 * A), 0.0)
	var t1 := minf((-B + sq) / (2.0 * A), 1.0)
	if t0 >= t1:
		return PackedVector2Array()
	return PackedVector2Array([a + d * t0, a + d * t1])
