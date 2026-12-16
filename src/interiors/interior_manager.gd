class_name InteriorManager
extends Node
## Every "press interact" place in the world: building entrances, ATMs, drive-in workshops,
## rooftop elevators and the points inside interiors (shops, food, clothes, bank, dealer, mods,
## garage, sleep / save, wardrobe, property purchase, seats). Interiors are built on demand in a
## pocket under the city (only one exists at a time), shown through the interior render layer,
## and freed on exit.

const POCKET_Y := -400.0
const DOOR_R := 2.3
const ATM_R := 1.3
const DRIVE_R := 7.0

var main: Node
var current: Interior = null
var cur_bd: CityData.Building = null
var door_pos := Vector3.ZERO
var menu: MenuPanel
var _ui: CanvasLayer
var _yaw := 0.0
var _near := {}
var _scan_t := 0.0
var _busy := false
var _atms: Array[Dictionary] = []
var _veh: Vehicle = null            # the player's vehicle standing in a drive-in interior
var _preview: Vehicle = null        # dealer podium car
var _preview_model := ""
var _preview_col := Color(0.72, 0.04, 0.04)
var _display: Array[Vehicle] = []
var _roof_bd: CityData.Building = null
var _roof_pos := Vector3.ZERO
var _dancing := false
var _look_saved := {}
var _tab := 0
var _mode := ""


func setup(p_main: Node) -> void:
	main = p_main
	name = "Interiors"
	_ui = CanvasLayer.new()
	_ui.layer = 12
	add_child(_ui)
	menu = MenuPanel.new()
	menu.visible = false
	_ui.add_child(menu)
	menu.closed.connect(_on_menu_closed)
	_atms = Game.city.poi_list("atm")
	if Game.wenv:
		Game.wenv.hour_changed.connect(_on_hour)


func holds(v: Vehicle) -> bool:
	return v == _veh and current != null


func is_busy() -> bool:
	return _busy or menu.visible


# ================================================================== scanning & prompts
func _process(dt: float) -> void:
	var pl: Player = Game.player
	if pl == null or main == null or main.hud == null:
		return
	if _busy or menu.visible:
		return
	if pl.state == Player.St.SIT and pl.controllable:
		if Controls.consume("interact") or Controls.move.length() > 0.6 or Controls.consume("jump"):
			pl.stand_up()
			return
	if _dancing and (Controls.move.length() > 0.3 or Controls.consume("interact")):
		_dancing = false
		pl.controllable = true
		pl.model.play("idle", 0.3)
		return
	_scan_t -= dt
	if _scan_t <= 0.0:
		_scan_t = 0.12
		_near = _find_interaction(pl)
		var txt := String(_near.get("text", ""))
		main.hud.interact_text = txt
		main.hud.touch.set_available("interact", txt != "", String(_near.get("icon", "hand")) if txt != "" else "")
	if not _near.is_empty() and pl.controllable and Controls.consume("interact"):
		var n := _near
		_near = {}
		main.hud.interact_text = ""
		_do(n)


func _find_interaction(pl: Player) -> Dictionary:
	if current != null:
		if pl.state != Player.St.GROUND and pl.state != Player.St.VEHICLE:
			return {}
		var lp := current.to_local(pl.global_position)
		var best := {}
		var bd := 1e9
		for p: Dictionary in current.points:
			var q: Vector3 = p["pos"]
			var d := Vector2(q.x - lp.x, q.z - lp.z).length()
			if d < float(p["r"]) and absf(q.y - lp.y) < 1.6 and d < bd:
				if pl.state == Player.St.VEHICLE and String(p["action"]) not in ["mods", "garage", "exit"]:
					continue
				bd = d
				best = p
		return best
	var p := pl.global_position
	if pl.state == Player.St.VEHICLE:
		var v := pl.vehicle
		if v == null or v.speed_kmh() > 12.0:
			return {}
		var b := _drive_in_near(v.global_position)
		if b != null:
			return {"text": tr("Drive in  ·  %s") % b.name, "icon": "wrench" if b.poi == "modshop" else "warehouse", "action": "drive_in", "bd": b}
		return {}
	if pl.state != Player.St.GROUND:
		return {}
	if _roof_bd != null:
		if p.distance_to(_roof_pos) < 1.8:
			return {"text": "Elevator", "icon": "layers", "action": "elevator"}
		if absf(p.y - _roof_pos.y) > 8.0 or Vector2(p.x - _roof_pos.x, p.z - _roof_pos.z).length() > 120.0:
			_roof_bd = null
	for a: Dictionary in _atms:
		var ap: Vector3 = a["pos"]
		if Vector2(ap.x - p.x, ap.z - p.z).length() < ATM_R and absf(ap.y - p.y) < 2.0:
			return {"text": "Use ATM", "icon": "credit-card", "action": "atm"}
	var b2 := _door_near(p)
	if b2 != null:
		var t := tr("Enter  ·  %s") % tr(b2.name)
		if b2.prop_id != "":
			if Game.owns_property(b2.prop_id):
				t = tr("Enter  ·  %s  (home)") % tr(b2.name)
			else:
				t = tr("View  ·  %s  ·  for sale %s") % [tr(b2.name), Game.money_str(b2.price)]
		return {"text": t, "icon": "door-open", "action": "enter", "bd": b2}
	return {}


func _door_near(p: Vector3) -> CityData.Building:
	var city := Game.city
	var c := CityData.chunk_of(p.x, p.z)
	var best: CityData.Building = null
	var best_d := DOOR_R * DOOR_R
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var arr: PackedInt32Array = city.chunk_buildings.get(Vector2i(c.x + dx, c.y + dz), PackedInt32Array())
			for id in arr:
				var b := city.buildings[id]
				if not b.enterable:
					continue
				var d := Vector2(b.door.x - p.x, b.door.z - p.z).length_squared()
				if d < best_d and absf(b.door.y - p.y) < 2.6:
					best = b
					best_d = d
	return best


func _drive_in_near(p: Vector3) -> CityData.Building:
	for type: String in ["modshop", "garage"]:
		for poi: Dictionary in Game.city.poi_list(type):
			var b := Game.city.buildings[int(poi["building"])]
			var q := b.door + b.door_dir * 3.5
			if Vector2(q.x - p.x, q.z - p.z).length() < DRIVE_R:
				return b
	return null


# ================================================================== actions
func _do(n: Dictionary) -> void:
	var pl: Player = Game.player
	var arg: Variant = n.get("arg")
	var act := String(n.get("action", ""))
	if current != null and n.has("look"):
		_face(current.to_global(n["look"]))
	elif current != null and n.has("pos") and act in ["shop", "food", "drink", "bank", "dealer", "gym", "treat", "sleep", "info"]:
		_face_staff(n["pos"])
	match act:
		"enter":
			_enter(n["bd"])
		"drive_in":
			_enter(n["bd"], true)
		"exit":
			_exit()
		"atm":
			_bank_menu(true)
		"elevator":
			_elevator_menu()
		"shop":
			_items_menu(Catalog.shop(String(arg)), current.title if current else "Shop", "Card and cash accepted")
		"food":
			_items_menu(Catalog.food(String(arg)), current.title if current else "Menu", "Order at the counter")
		"drink":
			_items_menu(Catalog.food("bar"), "Bar", "Club Neon")
		"clothes":
			_clothes_menu(false)
		"wardrobe":
			_clothes_menu(true)
		"barber":
			_barber_menu()
		"gym":
			_gym()
		"bank":
			_bank_menu(String(arg) == "atm")
		"dealer":
			_dealer_menu()
		"mods":
			_mods_menu()
		"garage":
			_garage_menu()
		"sleep":
			_sleep(int(arg), n.get("bed", []))
		"snack":
			pl.heal_by(25.0)
			main.hud.toast("A quick snack  ·  health +25", "utensils")
		"treat":
			if pl.health >= 99.0:
				main.hud.toast("You don't need treatment", "heart")
			elif Game.spend(int(arg), "Treatment"):
				pl.heal(true)
		"info":
			main.hud.subtitle(tr(String(arg)), 4.0)
		"dance":
			_dancing = true
			pl.controllable = true
			pl.model.play("dance", 0.3)
			main.hud.toast("Move to stop dancing", "music")
		"buy_property":
			_property_menu(String(arg))
		"sit":
			var a: Array = arg
			pl.sit_at(current.to_global(a[0]), _yaw + float(a[1]))


## Turns the player (and the camera behind them) towards the nearest member of staff.
func _face_staff(lp: Vector3) -> void:
	var best := Vector3.INF
	var bd := 4.5
	for sp: Dictionary in current.spots:
		if sp["role"] != "clerk":
			continue
		var q: Vector3 = sp["pos"]
		var d := Vector2(q.x - lp.x, q.z - lp.z).length()
		if d < bd:
			bd = d
			best = q
	if best != Vector3.INF:
		_face(current.to_global(best))


func _face(target: Vector3) -> void:
	var pl: Player = Game.player
	var dir := target - pl.global_position
	dir.y = 0.0
	if dir.length() < 0.2:
		return
	var yaw := atan2(-dir.x, -dir.z)
	pl.facing = yaw
	pl.model.rotation.y = yaw
	main.cam.yaw = yaw
	main.cam.pitch = -0.14


# ================================================================== enter / exit
func _enter(bd: CityData.Building, by_car := false, at_elevator := false) -> void:
	if Game.wanted > 0:
		main.hud.toast("Lose the police first", "siren")
		return
	if bd.kind in [CityStyle.K.HOUSE, CityStyle.K.VILLA] and bd.prop_id == "" and (Game.wenv.hours > 22.5 or Game.wenv.hours < 7.0):
		main.hud.toast("The door is locked", "lock")
		return
	var pl: Player = Game.player
	var v: Vehicle = pl.vehicle if by_car else null
	if by_car and (v == null or v.kind == VehicleSpecs.Body.BOAT or v.spec.get("siren", false)):
		main.hud.toast("They don't work on this vehicle", "wrench")
		return
	_busy = true
	pl.controllable = false
	main.hud.fade(1.0, 0.35)
	await get_tree().create_timer(0.4).timeout
	_roof_bd = null
	_build(bd)
	var c := current
	if by_car:
		_veh = v
		_set_layers(v, 1 | IKit.LAYER)
		v.linear_velocity = Vector3.ZERO
		v.angular_velocity = Vector3.ZERO
		v.global_transform = c.global_transform * c.bay
		v.reset_physics_interpolation()
		main.cam.set_mode(CamRig.Mode.VEHICLE)
		main.cam.yaw = _yaw
	else:
		var ep := c.entry
		var yaw := _yaw + c.entry_yaw
		if at_elevator:
			for p: Dictionary in c.points:
				if p["action"] == "elevator":
					ep = p["pos"]
					break
		pl.teleport(c.to_global(ep) + Vector3(0, 0.05, 0), yaw)
		main.cam.set_mode(CamRig.Mode.FOOT)
		main.cam.yaw = yaw
		main.cam.pitch = -0.2
	main.cam.indoor = true
	main.cam.dist = c.cam_dist if not by_car else 5.2
	main.cam.camera.cull_mask = IKit.LAYER
	pl.indoors = true
	Game.wenv.indoor = true
	Game.wenv.refresh()
	main.hud.fade(0.0, 0.5)
	main.hud.toast(tr(c.title) + ("  ·  " + c.floor_label if c.floor_label != "" else ""), "map-pin")
	pl.controllable = true
	_busy = false
	if by_car:
		if bd.poi == "modshop":
			_mods_menu()
		else:
			_garage_menu()
	elif c.layout == "house" and bd.prop_id == "":
		main.hud.subtitle(tr("Who are you? This is a private home!"), 3.5, tr("Resident"))


func _build(bd: CityData.Building) -> void:
	_free_current()
	cur_bd = bd
	door_pos = bd.door
	var it := InteriorGen.build(bd, {"owned": Game.owns_property(bd.prop_id)})
	it.point(Vector3(it.entry.x, 0, -0.7), "Exit", "exit", null, "door-open", 1.0)
	_yaw = atan2(bd.door_dir.x, bd.door_dir.z)
	add_child(it)
	it.global_transform = Transform3D(Basis(Vector3.UP, _yaw), Vector3(bd.door.x, POCKET_Y, bd.door.z))
	current = it
	_spawn_people(it)
	for cd: Dictionary in it.cars:
		var dv := Vehicle.create(String(cd["model"]), cd["color"])
		dv.disable_mode = CollisionObject3D.DISABLE_MODE_MAKE_STATIC
		it.add_child(dv)
		dv.transform = Transform3D(Basis(Vector3.UP, float(cd["yaw"])), cd["pos"] + Vector3(0, 0.02, 0))
		dv.freeze = true
		dv.process_mode = Node.PROCESS_MODE_DISABLED
		_set_layers(dv, IKit.LAYER)
		_display.append(dv)
	if it.stage_model != "":
		_place_preview(it.stage_model, it.stage_color)


func _spawn_people(it: Interior) -> void:
	var cap := 4 if Settings.preset == 0 else (7 if Settings.preset == 1 else 10)
	var n := 0
	for s: Dictionary in it.spots:
		if n >= cap:
			break
		n += 1
		var lk := CharModel.random_look(int(s["seed"]))
		var m := CharModel.new()
		it.add_child(m)
		m.setup(lk)
		var pos: Vector3 = s["pos"]
		m.position = pos
		m.rotation.y = float(s["yaw"])
		var clip := String(s["clip"])
		m.play(clip, 0.0, randf_range(0.9, 1.1))
		if m.anim:
			m.anim.seek(randf() * 2.0, true)
		_set_layers(m, IKit.LAYER)


func _exit(to_roof := false) -> void:
	if current == null:
		return
	var pl: Player = Game.player
	_busy = true
	pl.controllable = false
	if pl.state == Player.St.SIT:
		pl.stand_up()
	_dancing = false
	main.hud.fade(1.0, 0.35)
	await get_tree().create_timer(0.4).timeout
	var bd := cur_bd
	var out := bd.door + bd.door_dir * 1.4
	var out_yaw := atan2(-bd.door_dir.x, -bd.door_dir.z)
	_leave_indoor_mode()
	if _veh != null and is_instance_valid(_veh) and pl.vehicle == _veh:
		var vp := bd.door + bd.door_dir * 5.5
		vp.y = Game.city.height_at(vp.x, vp.z) + 0.4
		_veh.place(vp, out_yaw)
		_veh.linear_velocity = Vector3.ZERO
		_set_layers(_veh, 1)
		main.cam.set_mode(CamRig.Mode.VEHICLE)
		main.cam.yaw = out_yaw + PI
	elif to_roof:
		_go_roof(bd)
	else:
		pl.teleport(Vector3(out.x, bd.door.y + 0.05, out.z), out_yaw)
		main.cam.set_mode(CamRig.Mode.FOOT)
		main.cam.yaw = out_yaw
	_veh = null
	_free_current()
	main.hud.fade(0.0, 0.5)
	pl.controllable = true
	_busy = false


func _leave_indoor_mode() -> void:
	var pl: Player = Game.player
	pl.indoors = false
	main.cam.indoor = false
	main.cam.camera.cull_mask = 0xFFFFF & ~IKit.LAYER
	Game.wenv.indoor = false
	Game.wenv.refresh()


func _free_current() -> void:
	for d in _display:
		if is_instance_valid(d):
			d.queue_free()
	_display.clear()
	_clear_preview()
	if current != null:
		current.queue_free()
	current = null


static func _set_layers(n: Node, mask: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = mask
	for c in n.get_children():
		_set_layers(c, mask)


# ================================================================== elevator / roof
func _elevator_menu() -> void:
	var bd := cur_bd if current != null else _roof_bd
	if bd == null:
		return
	var rows: Array = []
	if current == null:
		rows.append({"name": "Lobby", "desc": "Ground floor", "icon": "door-open", "id": "lobby", "action": "Go"})
	if current != null or _roof_bd != null:
		if bd.prop_id != "" and Game.owns_property(bd.prop_id):
			rows.append({"name": "Your apartment", "desc": bd.name, "icon": "house", "id": "home", "action": "Go"})
	if current != null:
		rows.append({"name": "Roof", "desc": tr("%d m above the street") % int(bd.h), "icon": "arrow-up", "id": "roof", "action": "Go"})
	var _ok := func(it: Dictionary) -> void:
		menu.close()
		match String(it["id"]):
			"roof":
				_exit(true)
			"lobby":
				_from_roof(bd, true)
			"home":
				_from_roof(bd, false)
	_open("Elevator", bd.name, rows, _ok)


func _go_roof(bd: CityData.Building) -> void:
	var pl: Player = Game.player
	var top := bd.base_y + bd.h
	var space := pl.get_world_3d().direct_space_state
	var best := Vector3(bd.cx, top + 0.1, bd.cz)
	var fwd := Vector3(bd.door_dir.x, 0, bd.door_dir.z)
	var side := Vector3(-fwd.z, 0, fwd.x)
	var r := minf(bd.sx, bd.sz) * 0.22
	for o: Vector3 in [Vector3.ZERO, fwd * r, -fwd * r, side * r, -side * r]:
		var p := Vector3(bd.cx, 0, bd.cz) + o
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, top + 30.0, p.z), Vector3(p.x, top - 8.0, p.z), 1)
		var hit := space.intersect_ray(q)
		if hit and absf(float(hit["position"].y) - top) < 1.6:
			best = hit["position"]
			break
		elif hit and o == Vector3.ZERO:
			best = hit["position"]
	_roof_bd = bd
	_roof_pos = best
	var yaw := atan2(-bd.door_dir.x, -bd.door_dir.z)
	pl.teleport(best + Vector3(0, 0.1, 0), yaw)
	main.cam.set_mode(CamRig.Mode.FOOT)
	main.cam.yaw = yaw
	main.hud.toast(tr("Roof  ·  %s") % bd.name, "arrow-up")


func _from_roof(bd: CityData.Building, lobby: bool) -> void:
	if lobby or not Game.owns_property(bd.prop_id):
		_enter(bd, false, true)
		return
	_enter(bd, false, false)


# ================================================================== generic menus
func _open(title: String, sub: String, rows: Array, confirm: Callable, select := Callable(), tabs: Array = [], tab_cb := Callable()) -> void:
	var pl: Player = Game.player
	_mode = title
	menu.on_confirm = confirm
	menu.on_select = select
	menu.on_tab = tab_cb
	menu.on_close = Callable()
	menu.set_primary("Buy")
	menu.open(title, sub)
	menu.set_tabs(tabs, _tab)
	menu.set_items(rows)
	Controls.context = "menu"
	Controls.clear_queue()
	pl.controllable = false
	main.hud.interact_text = ""
	main.hud.touch.release_all()
	main.hud.top_right.visible = false


func _on_menu_closed() -> void:
	var pl: Player = Game.player
	main.hud.top_right.visible = true
	if pl.state == Player.St.VEHICLE:
		Controls.context = pl.vehicle.control_context() if pl.vehicle else "vehicle"
	else:
		Controls.context = "foot"
	pl.controllable = true
	_tab = 0
	if main.cam.mode == CamRig.Mode.ORBIT or main.cam.mode == CamRig.Mode.CINEMATIC:
		main.cam.set_mode(CamRig.Mode.VEHICLE if pl.state == Player.St.VEHICLE else CamRig.Mode.FOOT)
		if pl.state != Player.St.VEHICLE:
			main.cam.yaw = pl.facing
	_scan_t = 0.0
	# leaving a drive-in workshop: menus there are the whole visit
	if current != null and current.drive_in and _veh != null and pl.state == Player.St.VEHICLE:
		_exit()


## Buy-and-use list (shops, food, drinks).
func _items_menu(list: Array, title: String, sub: String) -> void:
	var rows: Array = []
	for it: Dictionary in list:
		var row := it.duplicate()
		var item := String(it.get("item", ""))
		if item != "":
			var have := int(Game.inventory.get(item, 0))
			row["desc"] = tr("%s  ·  you have %d") % [tr(String(it["desc"])), have]
			if have >= int(it.get("max", 99)):
				row["tag"] = "FULL"
				row["disabled"] = true
		var flag := String(it.get("flag", ""))
		if flag != "" and Game.flag(flag):
			row["tag"] = "OWNED"
			row["disabled"] = true
		rows.append(row)
	var key := str(cur_bd.id) if cur_bd != null else title
	if main.jobs != null and current != null:
		rows.append({"id": "rob", "name": "Rob the till", "desc": "Grab the cash  ·  the police will be called", "icon": "hand", "price": 0,
			"tag": "" if main.jobs.can_rob(key) else "EMPTY", "disabled": not main.jobs.can_rob(key)})
	var _ok := func(it: Dictionary) -> void:
		if String(it.get("id", "")) == "rob":
			menu.close()
			main.jobs.rob(key, door_pos, 180, 650, 6.0, 3)
			return
		if not Game.spend(int(it["price"])):
			return
		_use_item(it)
		_items_menu(list, title, sub)
	_open(title, sub, rows, _ok)


func _use_item(it: Dictionary) -> void:
	var pl: Player = Game.player
	var msg := tr(String(it["name"]))
	if it.has("heal"):
		pl.heal_by(float(it["heal"]))
		msg += "  ·  " + tr("health +%d") % int(it["heal"])
	if it.has("stamina"):
		pl.stamina = 100.0
	if it.has("item"):
		var k := String(it["item"])
		Game.inventory[k] = int(Game.inventory.get(k, 0)) + 1
		msg += "  ·  " + tr("added to inventory")
	if it.has("flag"):
		Game.set_flag(String(it["flag"]))
	if it.has("fitness"):
		Game.stats["fitness"] = minf(100.0, float(Game.stats.get("fitness", 0.0)) + float(it["fitness"]))
	if it.get("lottery", false):
		var r := randf()
		if r < 0.02:
			Game.add_money(500, "Scratch card jackpot!")
		elif r < 0.17:
			Game.add_money(20, "Scratch card win")
		else:
			msg += "  ·  " + tr("no luck")
	main.hud.toast(msg, String(it.get("icon", "shopping-bag")))


# ------------------------------------------------------------------ bank
func _bank_menu(atm: bool) -> void:
	var rows: Array = []
	rows.append({"name": "Deposit all cash", "desc": "Keep your money safe from muggers and hospital bills", "icon": "banknote", "id": "dep_all", "action": "Deposit", "disabled": Game.cash <= 0})
	for a: int in [100, 500, 1000]:
		rows.append({"name": tr("Deposit %s") % Game.money_str(a), "icon": "banknote", "id": "dep", "amount": a, "action": "Deposit", "disabled": Game.cash < a})
	for a: int in [100, 500, 1000, 5000]:
		rows.append({"name": tr("Withdraw %s") % Game.money_str(a), "icon": "wallet", "id": "wd", "amount": a, "action": "Withdraw", "disabled": Game.bank < a})
	var pp := (Game.player as Node3D).global_position
	var akey := "atm@%d,%d" % [int(pp.x), int(pp.z)]
	if atm and current == null and main.jobs != null:
		rows.append({"name": "Break into the ATM", "desc": "Fast cash  ·  the police will be called", "icon": "hammer", "id": "rob",
			"action": "Rob", "disabled": not main.jobs.can_rob(akey)})
	var _ok := func(it: Dictionary) -> void:
		match String(it["id"]):
			"rob":
				menu.close()
				main.jobs.rob(akey, pp, 250, 900, 8.0, 2)
				return
			"dep_all":
				Game.deposit(Game.cash)
			"dep":
				Game.deposit(int(it["amount"]))
			"wd":
				Game.withdraw(int(it["amount"]))
		var keep := menu.sel
		_bank_menu(atm)
		menu.select(keep)
	_open("ATM" if atm else "Banco Solmare", tr("Cash %s  ·  Balance %s") % [Game.money_str(Game.cash), Game.money_str(Game.bank)], rows, _ok)


# ------------------------------------------------------------------ clothing, wardrobe, barber
func _clothes_menu(wardrobe: bool) -> void:
	_look_saved = Game.player_look.duplicate()
	_style_cam(false)
	_show_clothes(wardrobe, _tab)


func _show_clothes(wardrobe: bool, tab: int) -> void:
	var rows: Array = []
	var lk: Dictionary = Game.player_look
	var cols: Array = CharModel.CLOTH_COLS
	match tab:
		0:
			for t: Array in Catalog.TOPS:
				for ci in cols.size():
					var id := "top:%d:%d" % [int(t[1]), ci]
					var owned := id in Game.owned_clothes
					if wardrobe and not owned:
						continue
					var wearing: bool = int(lk.get("top", -1)) == int(t[1]) and (lk.get("top_col", Color.BLACK) as Color).is_equal_approx(cols[ci])
					rows.append({"id": id, "name": String(t[0]), "desc": _col_name(ci), "color": cols[ci], "price": 0 if owned else int(t[2]),
						"tag": "WEARING" if wearing else ("OWNED" if owned else ""), "kind": "top", "cut": t[1], "col": cols[ci]})
		1:
			var bcols: Array = cols + CharModel.DENIM
			for t: Array in Catalog.BOTTOMS:
				for ci in bcols.size():
					var id := "bottom:%d:%d" % [int(t[1]), ci]
					var owned := id in Game.owned_clothes
					if wardrobe and not owned:
						continue
					var wearing: bool = int(lk.get("bottom", -1)) == int(t[1]) and (lk.get("bottom_col", Color.BLACK) as Color).is_equal_approx(bcols[ci])
					rows.append({"id": id, "name": String(t[0]), "desc": _col_name(ci) if ci < cols.size() else Catalog.DENIM_NAMES[ci - cols.size()],
						"color": bcols[ci], "price": 0 if owned else int(t[2]), "tag": "WEARING" if wearing else ("OWNED" if owned else ""),
						"kind": "bottom", "cut": t[1], "col": bcols[ci]})
		2:
			var scols: Array = CharModel.SHOE_COLS + [cols[3], cols[4], cols[5]]
			for ci in scols.size():
				var id := "shoes:%d" % ci
				var owned := id in Game.owned_clothes
				if wardrobe and not owned:
					continue
				var wearing: bool = (lk.get("shoe_col", Color.BLACK) as Color).is_equal_approx(scols[ci])
				rows.append({"id": id, "name": "Sneakers", "desc": Catalog.SHOE_NAMES[ci] if ci < 4 else _col_name(ci - 1),
					"color": scols[ci], "price": 0 if owned else Catalog.SHOE_PRICE, "tag": "WEARING" if wearing else ("OWNED" if owned else ""),
					"kind": "shoes", "col": scols[ci]})
	if wardrobe and tab == 0:
		rows.push_front({"id": "default", "name": "Everyday outfit", "desc": "Jacket, dark trousers, white sneakers", "icon": "shirt", "price": 0, "kind": "default", "action": "Wear"})
	var title := "Wardrobe" if wardrobe else (current.title if current else "Clothing")
	var _ok := func(it: Dictionary) -> void:
		var id := String(it["id"])
		var owned := id in Game.owned_clothes or id == "default"
		if not owned:
			if not Game.spend(int(it["price"]), String(it["name"])):
				return
			Game.owned_clothes.append(id)
		Game.player_look = _apply_cloth(Game.player_look, it)
		(Game.player as Player).set_look(Game.player_look)
		main.hud.toast(tr("Wearing: %s") % tr(String(it["name"])), "shirt")
		var keep := menu.sel
		_show_clothes(wardrobe, tab)
		menu.select(keep)
	var _sel := func(it: Dictionary) -> void:
		(Game.player as Player).set_look(_apply_cloth(Game.player_look, it))
	var _tabf := func(i: int) -> void:
		_tab = i
		_show_clothes(wardrobe, i)
	_open(title, "Pick an item to try it on", rows, _ok, _sel, ["Tops", "Bottoms", "Shoes"], _tabf)
	menu.set_primary("Buy")
	menu.on_close = func() -> void:
		(Game.player as Player).set_look(Game.player_look)


static func _col_name(ci: int) -> String:
	return Catalog.COLOR_NAMES[ci] if ci < Catalog.COLOR_NAMES.size() else Lang.t("Colour %d") % ci


func _apply_cloth(base: Dictionary, it: Dictionary) -> Dictionary:
	var lk := base.duplicate()
	# shop clothes are made for the tailored body: wearing one leaves the default character model
	lk["npc"] = -1
	match String(it.get("kind", "")):
		"top":
			lk["top"] = int(it["cut"])
			lk["top_col"] = it["col"]
		"bottom":
			lk["bottom"] = int(it["cut"])
			lk["bottom_col"] = it["col"]
		"shoes":
			lk["shoe_col"] = it["col"]
		"hair":
			lk["hair"] = int(it["cut"])
		"hair_col":
			lk["hair_col"] = it["col"]
		"default":
			lk["top"] = CharModel.Top.JACKET
			lk["top_col"] = Color(0.12, 0.13, 0.16)
			lk["bottom"] = CharModel.Bottom.PANTS
			lk["bottom_col"] = Color(0.13, 0.17, 0.27)
			lk["shoe_col"] = Color(0.92, 0.92, 0.9)
			lk["npc"] = CharModel.NPC_PLAYER
	return lk


func _barber_menu() -> void:
	_style_cam(true)
	_show_barber(_tab)


func _show_barber(tab: int) -> void:
	var rows: Array = []
	var lk: Dictionary = Game.player_look
	if tab == 0:
		for h: Array in Catalog.HAIRCUTS:
			var cur := int(lk.get("hair", -1)) == int(h[1])
			rows.append({"id": "hair", "name": String(h[0]), "icon": "scissors", "price": int(h[2]), "tag": "CURRENT" if cur else "",
				"kind": "hair", "cut": h[1], "disabled": cur})
	else:
		for ci in CharModel.HAIR_COLS.size():
			var c: Color = CharModel.HAIR_COLS[ci]
			var cur := (lk.get("hair_col", Color.BLACK) as Color).is_equal_approx(c)
			rows.append({"id": "dye", "name": Catalog.HAIR_COL_NAMES[ci], "desc": "Hair colour", "color": c, "price": Catalog.HAIR_DYE, "tag": "CURRENT" if cur else "",
				"kind": "hair_col", "col": c, "disabled": cur})
	var _ok := func(it: Dictionary) -> void:
		if not Game.spend(int(it["price"]), String(it["name"])):
			return
		Game.player_look = _apply_cloth(Game.player_look, it)
		(Game.player as Player).set_look(Game.player_look)
		main.hud.toast("Fresh look!", "scissors")
		var keep := menu.sel
		_show_barber(tab)
		menu.select(keep)
	var _sel := func(it: Dictionary) -> void:
		(Game.player as Player).set_look(_apply_cloth(Game.player_look, it))
	var _tabf := func(i: int) -> void:
		_tab = i
		_show_barber(i)
	_open("Barber", "Sit back and relax", rows, _ok, _sel, ["Haircut", "Colour"], _tabf)
	menu.on_close = func() -> void:
		(Game.player as Player).set_look(Game.player_look)


## Camera in front of the player for clothes (full body) or the barber (head and shoulders).
## The player turns towards the most open side of the room; the menu covers the right of the
## screen, so the shot keeps them in the left half.
func _style_cam(head: bool) -> void:
	var pl: Player = Game.player
	var p := pl.global_position
	var need := 1.6 if head else 3.1
	var chest := p + Vector3(0, 1.3, 0)
	var space := pl.get_world_3d().direct_space_state
	var best_yaw := pl.facing + PI
	var best_free := -1.0
	for i in 12:
		# start by turning round (away from the counter they walked up to), then fan out
		var yaw := pl.facing + PI + float((i + 1) >> 1) * (1.0 if i % 2 == 1 else -1.0) * TAU / 12.0
		var f := Vector3(-sin(yaw), 0, -cos(yaw))
		var q := PhysicsRayQueryParameters3D.create(chest, chest + f * need, 1 | 16)
		q.exclude = [pl.get_rid()]
		var hit := space.intersect_ray(q)
		var free := need if hit.is_empty() else ((hit["position"] as Vector3) - chest).length()
		if free > best_free + 0.05:
			best_free = free
			best_yaw = yaw
		if free >= need:
			break
	pl.facing = best_yaw
	pl.model.rotation.y = best_yaw
	var f2 := Vector3(-sin(best_yaw), 0, -cos(best_yaw))
	var r2 := Vector3(cos(best_yaw), 0, -sin(best_yaw))
	var dist := clampf(best_free - 0.35, 0.9 if head else 1.6, need - 0.4)
	var eye := p + f2 * dist + Vector3(0, 1.6 if head else 1.25, 0)
	# the camera's right is the player's left: look past them so they sit left of centre
	var at := p + Vector3(0, 1.55 if head else 0.95, 0) - r2 * dist * 0.42
	var to := Transform3D(Basis.looking_at(at - eye, Vector3.UP), eye)
	main.cam.cinematic(main.cam.camera.global_transform, to, 0.6)


# ------------------------------------------------------------------ gym, sleep
func _gym() -> void:
	var pl: Player = Game.player
	var fit := float(Game.stats.get("fitness", 0.0))
	if fit >= 100.0:
		main.hud.toast("You're in peak condition", "activity")
		return
	if not Game.spend(15, "Gym session"):
		return
	_busy = true
	pl.controllable = false
	main.hud.fade(1.0, 0.4)
	await get_tree().create_timer(0.5).timeout
	Game.wenv.hours = fmod(Game.wenv.hours + 1.0, 24.0)
	Game.stats["fitness"] = minf(100.0, fit + 5.0)
	pl.stamina = 100.0
	main.hud.fade(0.0, 0.6)
	main.hud.toast(tr("Workout done  ·  fitness %d / 100") % int(Game.stats["fitness"]), "activity")
	pl.controllable = true
	_busy = false


func _sleep(price: int, bed: Array = []) -> void:
	var pl: Player = Game.player
	if price > 0 and not Game.spend(price, "Hotel room"):
		return
	_busy = true
	pl.controllable = false
	main.hud.interact_text = ""
	main.hud.fade(1.0, 0.6)
	await get_tree().create_timer(0.8).timeout
	var h: float = Game.wenv.hours
	var wake := 8.0 if h > 18.0 or h < 6.0 else fmod(h + 8.0, 24.0)
	if not bed.is_empty() and current != null:
		# lie down and watch the night pass through the window
		var stand := pl.global_position
		var stand_yaw := pl.facing
		var c := current.to_global(bed[0])
		var bb := Basis(Vector3.UP, _yaw + float(bed[1]))
		pl.lie_at(c + bb * Vector3(0, 0.56, 0.12), _yaw + float(bed[1]) + PI)
		var eye := c + bb * Vector3(1.0, 2.0, 2.3)
		var xf := Transform3D(Basis.looking_at(c + bb * Vector3(0, 0.45, -0.25) - eye, Vector3.UP), eye)
		main.cam.cinematic(xf, xf.translated(bb * Vector3(-0.35, -0.12, -0.3)), 3.2)
		main.hud.fade(0.0, 0.5)
		var span := fmod(wake - h + 24.0, 24.0)
		var t := 0.0
		while t < 2.6:
			await get_tree().process_frame
			t += get_process_delta_time()
			Game.wenv.hours = fmod(h + span * smoothstep(0.0, 2.6, t), 24.0)
		main.hud.fade(1.0, 0.45)
		await get_tree().create_timer(0.55).timeout
		if current != null:
			pl.get_up_at(stand, stand_yaw)
			main.cam.set_mode(CamRig.Mode.FOOT)
			main.cam.yaw = stand_yaw
	if wake <= h:
		Game.wenv.day += 1
		Game.day = Game.wenv.day
	Game.wenv.hours = wake
	pl.heal(true)
	pl.stamina = 100.0
	var ok := SaveSys.save_game(0)
	await get_tree().create_timer(0.4).timeout
	main.hud.fade(0.0, 0.8)
	main.hud.toast(tr("Slept until %s  ·  %s") % [Game.wenv.time_string(), tr("game saved") if ok else tr("save failed")], "save" if ok else "circle-alert")
	pl.controllable = true
	_busy = false


# ------------------------------------------------------------------ properties
func _property_menu(id: String) -> void:
	var bd := cur_bd
	var rows := [{"id": "buy", "name": tr("Buy %s") % bd.name, "desc": _prop_desc(id), "price": bd.price, "icon": "key-round"}]
	var _ok := func(_it: Dictionary) -> void:
		if Game.owns_property(id):
			return
		if not Game.spend(bd.price, bd.name):
			return
		Game.owned_properties.append(id)
		if id != "prop_marina_cafe":
			Game.home_property = id
		menu.close()
		main.hud.big_message("PROPERTY PURCHASED", bd.name, UiTheme.MONEY)
		main.hud.toast(tr("%s is yours") % bd.name, "key-round")
		_rebuild()
	_open(bd.name, "For sale", rows, _ok)
	menu.set_info(_prop_desc(id))


static func _prop_desc(id: String) -> String:
	match id:
		"prop_northside_condo":
			return "Two-bedroom condo. Sleep and save, wardrobe, quiet street."
		"prop_beach_penthouse":
			return "Top-floor penthouse above Marisol Beach with sea views."
		"prop_harbor_loft":
			return "Converted harbour warehouse loft. Space for a workshop."
		"prop_palm_villa":
			return "Hillside villa in Palm Mesa with pool and city views."
		"prop_marina_cafe":
			return "A running business: earns $1,500 every day, paid into your bank."
	return "A place to sleep, save and change clothes."


## Rebuilds the current interior in place (after buying the property).
func _rebuild() -> void:
	var pl: Player = Game.player
	var lp := current.to_local(pl.global_position)
	var bd := cur_bd
	_build(bd)
	pl.teleport(current.to_global(lp) + Vector3(0, 0.05, 0), pl.facing)


func _on_hour(h: int) -> void:
	if h == 6 and Game.owns_property("prop_marina_cafe"):
		Game.bank_income(1500, "Marina Café revenue")
		Game.notify.emit("Marina Café earned $1,500 yesterday", "coffee")


# ------------------------------------------------------------------ dealer
func _dealer_menu() -> void:
	_show_dealer(_tab)


func _show_dealer(tab: int) -> void:
	var rows: Array = []
	if tab == 0:
		var ids := Array(VehicleSpecs.ids())
		ids.sort_custom(func(a: String, b: String) -> bool: return int(VehicleSpecs.get_spec(a)["price"]) < int(VehicleSpecs.get_spec(b)["price"]))
		for id: String in ids:
			var s := VehicleSpecs.get_spec(id)
			if int(s["price"]) <= 0 or s["body"] == VehicleSpecs.Body.BIKE:
				continue
			var n := 0
			for r: Dictionary in Game.owned_vehicles:
				if r["model"] == id:
					n += 1
			rows.append({"id": id, "name": String(s["name"]), "desc": tr("%s  ·  %d km/h  ·  %d hp") % [tr(String(s["class"])), int(VehicleSpecs.top_speed_kmh(id)), int(float(s["power"]) * 1.341)],
				"price": int(s["price"]), "tag": (tr("OWNED x%d") % n) if n > 1 else ("OWNED" if n == 1 else ""), "icon": "ship" if s["body"] == VehicleSpecs.Body.BOAT else ("bike" if s["body"] == VehicleSpecs.Body.BIKE else "car"),
				"info": (tr("%s  ·  delivered to the marina") if s["body"] == VehicleSpecs.Body.BOAT else tr("%s  ·  delivered to the street outside")) % String(s["name"])})
	else:
		for p: Array in Catalog.PAINTS:
			rows.append({"id": "paint", "name": String(p[0]), "color": p[1], "price": 0, "action": "Choose colour", "col": p[1],
				"tag": "SELECTED" if (p[1] as Color).is_equal_approx(_preview_col) else ""})
	var _ok := func(it: Dictionary) -> void:
		if String(it["id"]) == "paint":
			_preview_col = it["col"]
			_tab = 0
			_show_dealer(0)
			return
		_buy_vehicle(String(it["id"]))
	var _sel := func(it: Dictionary) -> void:
		if String(it["id"]) == "paint":
			_preview_col = it["col"]
			if _preview:
				_preview.set_paint(_preview_col)
		else:
			_show_preview(String(it["id"]))
	var _tabf := func(i: int) -> void:
		_tab = i
		_show_dealer(i)
	_open("Solmare Motors", "Pick a vehicle to see it on the stage", rows, _ok, _sel, ["Vehicles", "Colour"], _tabf)
	menu.on_close = func() -> void:
		if current != null and current.stage_model != "":
			_place_preview(current.stage_model, current.stage_color)
		else:
			_clear_preview()


func _show_preview(model: String) -> void:
	if current == null:
		return
	_place_preview(model, _preview_col)
	var c := current.to_global(current.bay.origin)
	main.cam.orbit_center = c
	main.cam.orbit_radius = 7.2
	main.cam.orbit_height = 2.4
	main.cam.orbit_look_h = 0.6
	main.cam.mode = CamRig.Mode.ORBIT
	main.cam.orbit_shift = 0.3


## Puts a vehicle on the dealer's stage (replacing the one there).
func _place_preview(model: String, col: Color) -> void:
	if _preview_model != model:
		_clear_preview()
		var s := VehicleSpecs.get_spec(model)
		_preview = Vehicle.create(model, col)
		_preview.disable_mode = CollisionObject3D.DISABLE_MODE_MAKE_STATIC
		current.add_child(_preview)
		var xf := current.bay
		if s["body"] == VehicleSpecs.Body.BOAT:
			xf.origin.y += 0.6
		_preview.transform = xf
		_preview.freeze = true
		_preview.process_mode = Node.PROCESS_MODE_DISABLED
		_set_layers(_preview, IKit.LAYER)
		_preview_model = model
	elif _preview != null:
		_preview.set_paint(col)


func _clear_preview() -> void:
	if _preview != null and is_instance_valid(_preview):
		_preview.queue_free()
	_preview = null
	_preview_model = ""


func _buy_vehicle(model: String) -> void:
	var s := VehicleSpecs.get_spec(model)
	if not Game.spend(int(s["price"]), String(s["name"])):
		return
	var pos: Vector3
	var yaw := 0.0
	if s["body"] == VehicleSpecs.Body.BOAT:
		# delivered to the visitor berth at the marina's pier head
		var xf: Transform3D = main.marina.free_spot(model) if main.marina else Transform3D(Basis(), Marina.VISITOR)
		pos = xf.origin + Vector3(0, 0.2, 0)
		yaw = PI
	else:
		var spots: Array = main.curb_spots(cur_bd.door, 1, 7.2)
		if spots.is_empty():
			pos = cur_bd.door + cur_bd.door_dir * 8.0
		else:
			pos = spots[0][0]
			yaw = spots[0][1]
	var rec: Dictionary = main.garage.add_vehicle(model, _preview_col, pos, yaw)
	menu.close()
	main.hud.big_message("NEW VEHICLE", String(s["name"]), UiTheme.MONEY)
	main.hud.toast(tr("%s  ·  plate %s  ·  %s") % [String(s["name"]), String(rec["plate"]),
		tr("waiting at the marina") if s["body"] == VehicleSpecs.Body.BOAT else tr("parked outside")], "key-round")


# ------------------------------------------------------------------ mod shop
func _mods_menu() -> void:
	var v := _veh
	if v == null or not is_instance_valid(v):
		main.hud.toast("Drive a vehicle into the workshop", "wrench")
		return
	var c := v.global_position
	main.cam.orbit_center = c
	main.cam.orbit_radius = clampf(v.length() * 0.75 + 2.2, 4.6, 5.8)
	main.cam.orbit_height = 2.0
	main.cam.orbit_look_h = 0.5
	main.cam.mode = CamRig.Mode.ORBIT
	main.cam.orbit_shift = 0.3
	_show_mods(_tab)


func _mods_of(v: Vehicle) -> Dictionary:
	var rec: Dictionary = main.garage.record_for(v)
	if rec.is_empty():
		if not v.has_meta("mods"):
			v.set_meta("mods", {})
		return v.get_meta("mods")
	if not rec.has("mods"):
		rec["mods"] = {}
	return rec["mods"]


func _show_mods(tab: int) -> void:
	var v := _veh
	var mods := _mods_of(v)
	var rows: Array = []
	var model := v.vid
	match tab:
		0:
			for p: Array in Catalog.PAINTS:
				var cur := v.paint.is_equal_approx(p[1])
				rows.append({"id": "paint", "name": String(p[0]), "color": p[1], "price": Catalog.paint_price(model), "tag": "CURRENT" if cur else "", "disabled": cur, "col": p[1]})
		1:
			if v.kind == VehicleSpecs.Body.CAR:
				for rm: Array in Catalog.RIMS:
					var cur := int(mods.get("rims", 0)) == int(rm[1])
					rows.append({"id": "rims", "name": String(rm[0]), "desc": "Rims", "icon": "settings", "price": int(rm[2]), "tag": "FITTED" if cur else "", "disabled": cur, "style": rm[1]})
				for rc: Array in Catalog.RIM_COLORS:
					var cur2 := (mods.get("rim_col", Color(-1, 0, 0)) as Color).is_equal_approx(rc[1])
					rows.append({"id": "rim_col", "name": tr("%s rims") % tr(String(rc[0])), "desc": "Rim finish", "color": rc[1], "price": 350, "tag": "FITTED" if cur2 else "", "disabled": cur2, "col": rc[1]})
		2:
			for key: String in Catalog.UPGRADES:
				var u: Dictionary = Catalog.UPGRADES[key]
				var lvl := int(mods.get(key, 0))
				var levels: Array = u["levels"]
				for i in range(1, levels.size()):
					rows.append({"id": "up", "key": key, "level": i, "name": "%s  ·  %s" % [tr(String(u["name"])), tr(String(levels[i]))], "icon": String(u["icon"]),
						"price": int(u["prices"][i]), "tag": "INSTALLED" if i <= lvl else "", "disabled": i != lvl + 1})
		3:
			var rp := Catalog.repair_price(v)
			rows.append({"id": "repair", "name": "Repair body & engine", "desc": tr("Condition %d%%") % int(clampf(v.health / 10.0, 0.0, 100.0)), "icon": "wrench",
				"price": rp, "disabled": v.health >= 999.0 and not v.wrecked})
			rows.append({"id": "wash", "name": "Wash & polish", "icon": "sparkles", "price": 25, "disabled": v.dirt < 0.05})
	var own: bool = not main.garage.record_for(v).is_empty()
	var _ok := func(it: Dictionary) -> void:
		if not Game.spend(int(it["price"]), String(it["name"])):
			return
		match String(it["id"]):
			"paint":
				mods["paint"] = it["col"]
			"rims":
				mods["rims"] = int(it["style"])
			"rim_col":
				mods["rim_col"] = it["col"]
			"up":
				mods[String(it["key"])] = int(it["level"])
			"repair":
				v.repair()
			"wash":
				v.dirt = 0.0
		Garage.apply_mods(v, mods)
		main.hud.toast(tr("%s  ·  done") % tr(String(it["name"])), "wrench")
		var keep := menu.sel
		_show_mods(tab)
		menu.select(keep)
	var _sel := func(it: Dictionary) -> void:
		# live preview of looks
		Garage.apply_mods(v, mods)
		match String(it["id"]):
			"paint":
				v.set_paint(it["col"])
			"rims":
				Garage.set_rims(v, int(it["style"]), mods.get("rim_col", Color(-1, 0, 0)))
			"rim_col":
				Garage.set_rims(v, int(mods.get("rims", -1)), it["col"])
	var _tabf := func(i: int) -> void:
		_tab = i
		_show_mods(i)
	_open("Auto Mods", String(v.spec.get("name", "Vehicle")) + ("" if own else "  ·  " + tr("not your vehicle")), rows, _ok, _sel, ["Paint", "Wheels", "Performance", "Service"], _tabf)
	menu.on_close = func() -> void:
		if is_instance_valid(v):
			Garage.apply_mods(v, mods)
	menu.set_info(String(menu.items[0].get("desc", "")) if not menu.items.is_empty() else "")


# ------------------------------------------------------------------ garage (storage)
func _garage_menu() -> void:
	var pl: Player = Game.player
	var rows: Array = []
	var v := _veh if _veh != null and is_instance_valid(_veh) else null
	if v != null:
		var rec: Dictionary = main.garage.record_for(v)
		if not rec.is_empty():
			rows.append({"id": "store", "name": tr("Store this %s") % String(v.spec["name"]), "desc": tr("Plate %s") % String(rec["plate"]), "icon": "warehouse", "action": "Store"})
		else:
			rows.append({"id": "none", "name": String(v.spec["name"]), "desc": "Only vehicles you own can be stored here", "icon": "lock", "disabled": true})
	for rec: Dictionary in Game.owned_vehicles:
		var s := VehicleSpecs.get_spec(String(rec["model"]))
		if v != null and String(rec["plate"]) == v.plate:
			continue
		var where := String(rec.get("where", "street"))
		var row := {"id": "rec", "plate": rec["plate"], "name": String(s["name"]), "color": rec["color"]}
		match where:
			"garage":
				row["desc"] = tr("Stored here  ·  %s") % rec["plate"]
				row["action"] = "Take out"
				row["price"] = 0
			"impound":
				row["desc"] = tr("Towed here after an accident  ·  %s") % rec["plate"]
				row["action"] = "Pay insurance $250"
				row["price"] = 250
			_:
				row["desc"] = tr("Parked on the street  ·  %s") % rec["plate"]
				row["action"] = "Deliver here $120"
				row["price"] = 120
		if s["body"] == VehicleSpecs.Body.BOAT:
			row["desc"] = tr("Moored at the marina  ·  %s") % rec["plate"]
			row["disabled"] = true
		if v != null and where == "street":
			row["disabled"] = true
		rows.append(row)
	if rows.is_empty():
		rows.append({"id": "none", "name": "No vehicles yet", "desc": "Buy one at Solmare Motors", "icon": "car", "disabled": true})
	var _ok := func(it: Dictionary) -> void:
		match String(it["id"]):
			"store":
				var veh := _veh
				_veh = null
				pl.exit_vehicle()
				await get_tree().create_timer(0.1).timeout
				pl.teleport(current.to_global(current.entry), _yaw)
				main.cam.set_mode(CamRig.Mode.FOOT)
				main.garage.park(veh, "garage")
				main.hud.toast("Vehicle stored", "warehouse")
				menu.close()
			"rec":
				var rec2: Dictionary = main.garage.record(String(it["plate"]))
				if rec2.is_empty():
					return
				var price := int(it.get("price", 0))
				if price > 0 and not Game.spend(price, String(it["action"])):
					return
				var node: Vehicle = main.garage.nodes.get(String(rec2["plate"]))
				if node != null and is_instance_valid(node):
					main.garage.nodes.erase(node.plate)
					node.queue_free()
				var spots: Array = main.curb_spots(cur_bd.door, 1, 7.2)
				if spots.is_empty():
					rec2["pos"] = cur_bd.door + cur_bd.door_dir * 7.0
				else:
					rec2["pos"] = spots[0][0]
					rec2["yaw"] = spots[0][1]
				rec2["where"] = "street"
				rec2["health"] = 1000.0
				main.hud.toast(tr("%s is waiting outside") % String(it["name"]), "key-round")
				menu.close()
				if _veh == null:
					_exit()
	_open("Navarro Motors", "Your vehicles", rows, _ok)


# ================================================================== tests
## Test hook: enter the first building whose name or poi matches.
func test_enter(key: String) -> bool:
	for b in Game.city.buildings:
		if b.enterable and (b.name == key or b.poi == key or b.prop_id == key or InteriorGen.layout_for(b) == key):
			var pl: Player = Game.player
			pl.teleport(b.door + b.door_dir * 1.2 + Vector3(0, 0.1, 0), atan2(-b.door_dir.x, -b.door_dir.z))
			Game.streamer.focus = pl.global_position
			_enter(b)
			return true
	return false


func test_action(action: String) -> bool:
	if current == null:
		return false
	for p: Dictionary in current.points:
		if p["action"] == action:
			var pl: Player = Game.player
			pl.teleport(current.to_global(p["pos"]) + Vector3(0, 0.05, 0), pl.facing)
			_do(p)
			return true
	return false
