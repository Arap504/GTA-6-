class_name UiTest
extends Node
## Scripted UI test (argument ui=step,step,...): runs while the game may be paused, one step
## every ~1.6 s, with a screenshot before each next step. Steps:
##   phone:<app>  map  mapzoom:<z>  mapcat:<cat>  mapsel:<cat>  maproute  map3d  mappan:<dx>:<dy>
##   gps:<cat>    photo  shoot  filter  close  edit  wait  taxi:<cat>  deliver  scroll:<px>  lang:<code>
##   weather:<settings mode 0..5>

var steps: Array = []
var out_dir := "user://shots"
var _i := -1
var _next := 0
var _shot := 0
var _start := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "UiTest"


func _process(_dt: float) -> void:
	var main := Game.main
	if main == null or int(main.get("phase")) != 4 or main.hud == null or main.hud.overlay == null:
		return
	var now := Time.get_ticks_msec()
	if _start == 0:
		_start = now
		_next = now + 3000
		return
	if now < _next:
		return
	if _i >= 0:
		_capture()
	_i += 1
	if _i >= steps.size():
		printerr("ui test done")
		get_tree().quit()
		return
	var st := String(steps[_i])
	_run(st)
	printerr("ui step ", _i, " ", st)
	_next = now + (3200 if st.begins_with("taxi") or st == "deliver" else 1700)


func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var path := "%s/ui_%02d.png" % [out_dir, _shot]
	get_viewport().get_texture().get_image().save_png(path)
	var g: Gps = Game.main.gps
	var pl: Player = Game.player
	printerr("saved ", path, " paused ", get_tree().paused, " gps ", g.active, " route ", g.route.size(), " rem ", int(g.remaining),
		" next ", Gps.turn_text(g.next) if not g.next.is_empty() else "-", " in ", int(g.next_dist), " pos ", pl.global_position.round(), " cash ", Game.cash, " bank ", Game.bank)
	_shot += 1
	if Lang.is_tr():
		scan_text(get_tree().root)


static var _tr_words := {}


## Every word used in the Turkish texts (so translated text is not reported).
static func _known_tr_words() -> Dictionary:
	if _tr_words.is_empty():
		var rx := RegEx.create_from_string("[a-zçğıöşüâî]{2,}")
		for v: String in LangTr.STRINGS.values():
			for m in rx.search_all(v.to_lower()):
				_tr_words[m.get_string()] = true
	return _tr_words


## Turkish test runs: lists visible text that looks like untranslated English (proper names excluded).
static func scan_text(n: Node) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	var t := ""
	if n is Label:
		t = (n as Label).text
	elif n is Button:
		t = (n as Button).text
	if t != "" and String(TranslationServer.translate(t)) == t:
		var words := RegEx.create_from_string("[A-Za-zçğıöşüâîÇĞİÖŞÜÂÎ]+")
		var known := _known_tr_words()
		for m in words.search_all(t):
			var w := m.get_string()
			if w.length() >= 3 and w == w.to_lower() and not known.has(w):
				printerr("untranslated? ", n.get_path(), "  \"", t.replace("\n", " / "), "\"")
				break
	for c in n.get_children():
		scan_text(c)


func _run(st: String) -> void:
	var main := Game.main
	var hud: Hud = main.hud
	var parts := st.split(":")
	var cmd := parts[0]
	var arg := parts[1] if parts.size() > 1 else ""
	var map: MapData = main.map
	var gps: Gps = main.gps
	match cmd:
		"phone":
			if hud.phone.visible:
				hud.phone.test_open(arg)
			else:
				hud.open_phone(arg if arg != "" else "home")
		"map":
			hud.open_map()
		"mapzoom":
			hud.map_view.zoom = float(arg)
			hud.map_view._canvas.queue_redraw()
		"mappan":
			hud.map_view._pan(Vector2(float(arg), float(parts[2]) if parts.size() > 2 else 0.0))
		"mapcat":
			hud.map_view._show_cat(arg)
		"mapsel":
			var arr := map.nearest(arg, Game.player.global_position, 1)
			if not arr.is_empty():
				hud.map_view._select(arr[0], true)
		"maproute":
			hud.map_view._route_to_sel()
		"map3d":
			hud.map_view._toggle_3d()
		"gps":
			var arr2 := map.nearest(arg, Game.player.global_position, 1)
			if not arr2.is_empty():
				gps.set_target(arr2[0]["pos"], String(arr2[0]["name"]), arg)
				printerr("route to ", arr2[0]["name"], " pts ", gps.route.size(), " len ", int(gps.remaining), " turns ", gps.turns.size())
				for t: Dictionary in gps.turns:
					printerr("   ", int(t["s"]), " m  ", Gps.turn_text(t))
		"photo":
			hud.close_overlays()
			hud.open_photo(true)
		"shoot":
			hud.photo.take_photo()
		"filter":
			hud.photo._set_filter((hud.photo._filter + 1) % PhotoMode.FILTERS.size())
		"orbit":
			hud.photo._orbit(Vector2(float(arg), 0))
		"close":
			hud.close_overlays()
		"edit":
			hud.edit_layout()
		"editdone":
			hud._end_layout()
		"taxi":
			var arr3 := map.nearest(arg, Game.player.global_position, 1)
			if not arr3.is_empty():
				hud.close_overlays()
				main.services.taxi(arr3[0]["pos"], String(arr3[0]["name"]))
		"deliver":
			hud.close_overlays()
			if not Game.owned_vehicles.is_empty():
				main.services.deliver(Game.owned_vehicles[0])
		"press":
			Controls.press(arg)
			Controls.release(arg)
		"wait":
			pass
		"doors":
			# opens every door of the nearest vehicle and orbits the camera around it
			var v: Vehicle = null
			var vd := 1e9
			for c: Vehicle in Game.vehicles.near(Game.player.global_position, 40.0):
				var dd := c.global_position.distance_to(Game.player.global_position)
				if dd < vd and c.door_goal.size() > 0:
					vd = dd
					v = c
			if v != null:
				for k in v.door_goal.size():
					v.set_door(k, true)
				main.cam.orbit_center = v.global_position
				main.cam.orbit_radius = 6.5
				main.cam.orbit_height = 2.6
				main.cam.orbit_look_h = 0.6
				main.cam.mode = CamRig.Mode.ORBIT
				main.cam.yaw = v.global_rotation.y + float(arg) * 0.0174533
		"lang":
			Lang.set_language(arg)   # live switch, as the Settings row does (not saved)
		"weather":
			# as the Settings weather row does, without saving
			Settings.weather_mode = int(arg)
			Game.wenv.apply_weather_mode(int(arg))
		"scroll":
			# scrolls every visible scroll list (phone apps, menus) to the given offset
			for sc: Node in get_tree().root.find_children("*", "ScrollContainer", true, false):
				if (sc as ScrollContainer).is_visible_in_tree():
					(sc as ScrollContainer).scroll_vertical = int(arg)
