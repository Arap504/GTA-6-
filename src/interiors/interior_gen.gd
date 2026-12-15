class_name InteriorGen
extends RefCounted
## Furnished interior layouts built with IKit. Local frame: the entrance in the front wall (z = 0)
## at x = 0, rooms extend to -z, the player enters facing -z. Yaw convention as for characters:
## yaw 0 faces -z, PI faces +z (towards the entrance), PI/2 faces -x, -PI/2 faces +x.

const IL := CityStyle.IL
const D := IKit.D
const K := CityStyle.K
const N_IN := Vector3(0, 0, -1)    # inside face of the front wall
const N_BACK := Vector3(0, 0, 1)   # inside face of the back wall
const N_L := Vector3(1, 0, 0)      # inside face of the left wall
const N_R := Vector3(-1, 0, 0)     # inside face of the right wall
const WARM := Color(1.0, 0.86, 0.68)
const NEUTRAL := Color(1.0, 0.95, 0.88)
const COOL := Color(0.92, 0.97, 1.0)

const STORE_THEMES := {
	"Farmacia Solmare": {"accent": Color(0.12, 0.58, 0.36), "catalog": "pharmacy", "fridges": false, "cells": [D.SHELF_BOXES, D.SHELF_BOTTLES]},
	"Volt Electronics": {"accent": Color(0.16, 0.42, 0.95), "catalog": "electronics", "dark": true, "cells": [D.SHELF_BOXES]},
	"Palm Books": {"accent": Color(0.45, 0.28, 0.16), "catalog": "books", "wood": true, "cells": [D.BOOKS]},
	"Flores Marisol": {"accent": Color(0.82, 0.3, 0.45), "catalog": "flowers", "flowers": true, "cells": [D.SHELF_BOXES]},
	"Iron Gym": {},
	"Barber": {},
}
const FOOD_THEMES := {
	"Café Sole": {"catalog": "cafe", "floor": IL.WOOD, "wall": IL.BRICK, "body": Color(0.32, 0.2, 0.13), "top": Color(0.9, 0.89, 0.86), "menu": D.MENU_CAFE, "chair": Color(0.36, 0.24, 0.15), "round": true},
	"Panadería Sol": {"catalog": "bakery", "floor": IL.TILES, "wall": IL.WALLPAPER_A, "body": Color(0.86, 0.8, 0.68), "top": Color(0.5, 0.34, 0.2), "menu": D.MENU_CAFE, "chair": Color(0.55, 0.42, 0.28), "round": true},
	"Marina Café": {"catalog": "cafe", "floor": IL.WOOD, "wall": IL.PLASTER, "body": Color(0.2, 0.4, 0.55), "top": Color(0.92, 0.92, 0.9), "menu": D.MENU_CAFE, "chair": Color(0.85, 0.84, 0.8), "round": true},
	"Burger Bay": {"catalog": "burger", "floor": IL.TILES, "wall": IL.PLASTER, "tint": Color(1.0, 0.86, 0.8), "body": Color(0.7, 0.1, 0.1), "top": Color(0.85, 0.85, 0.86), "menu": D.MENU_FOOD, "chair": Color(0.75, 0.12, 0.1), "booths": true},
	"Tacos Luna": {"catalog": "tacos", "floor": IL.TILES, "wall": IL.PLASTER, "tint": Color(1.0, 0.78, 0.55), "body": Color(0.15, 0.45, 0.42), "top": Color(0.9, 0.7, 0.4), "menu": D.MENU_FOOD, "chair": Color(0.85, 0.45, 0.15)},
	"Pizza Napoli": {"catalog": "pizza", "floor": IL.WOOD, "wall": IL.BRICK, "body": Color(0.18, 0.36, 0.2), "top": Color(0.88, 0.86, 0.82), "menu": D.MENU_FOOD, "chair": Color(0.3, 0.2, 0.12)},
	"Sushi Kai": {"catalog": "sushi", "floor": IL.WOOD, "wall": IL.WALLPAPER_B, "tint": Color(0.55, 0.5, 0.45), "body": Color(0.12, 0.1, 0.09), "top": Color(0.78, 0.62, 0.42), "menu": D.MENU_FOOD, "chair": Color(0.12, 0.1, 0.09)},
}


## Which interior a building gets.
static func layout_for(bd: CityData.Building) -> String:
	if bd.prop_id != "":
		return "cafe" if bd.kind == K.CAFE else "home"
	match bd.poi:
		"cafe", "restaurant":
			return "food"
		"clothing":
			return "clothing"
		"bank":
			return "bank"
		"dealer":
			return "dealer"
		"modshop":
			return "modshop"
		"garage":
			return "garage"
		"club":
			return "club"
		"hospital", "police", "fire", "hotel", "office", "airport":
			return "lobby"
		"warehouse":
			return "warehouse"
		"gas":
			return "store"
		"shop":
			if bd.name == "Iron Gym":
				return "gym"
			if bd.name == "Barber":
				return "barber"
			return "store"
	match bd.kind:
		K.TOWER, K.OFFICE, K.APARTMENT, K.HOTEL, K.TERMINAL, K.HOSPITAL, K.POLICE, K.FIRE:
			return "lobby"
		K.HOUSE, K.VILLA:
			return "house"
		K.WAREHOUSE, K.HANGAR, K.FACTORY:
			return "warehouse"
		K.CAFE, K.RESTAURANT, K.BEACHBAR:
			return "food"
		K.CLOTHING, K.MALL:
			return "clothing"
	return "store"


## Builds the interior for a building. opts: {"owned": bool} for properties.
static func build(bd: CityData.Building, opts := {}) -> Interior:
	var it := Interior.new()
	it.name = "Interior"
	it.layout = layout_for(bd)
	it.bid = bd.id
	it.title = bd.name
	var k := IKit.new()
	var r := RandomNumberGenerator.new()
	r.seed = bd.seed * 31 + 7
	match it.layout:
		"store":
			_store(it, k, r, bd)
		"food", "cafe":
			_food(it, k, r, bd)
		"clothing":
			_clothing(it, k, r, bd)
		"barber":
			_barber(it, k, r)
		"gym":
			_gym(it, k, r)
		"bank":
			_bank(it, k, r)
		"dealer":
			_dealer(it, k, r)
		"modshop", "garage":
			_workshop(it, k, r, it.layout == "modshop")
		"club":
			_club(it, k, r)
		"warehouse":
			_warehouse(it, k, r, bd)
		"home", "house":
			_home(it, k, r, bd, opts)
		_:
			_lobby(it, k, r, bd)
	if bd.prop_id != "" and not bool(opts.get("owned", false)):
		it.point(Vector3(1.4, 0, -2.0), Lang.t("Buy %s  %s") % [bd.name, Game.money_str(bd.price)], "buy_property", bd.prop_id, "key-round", 1.3)
	k.view_height = it.view_height
	k.finish(it)
	return it


# ------------------------------------------------------------------ shared pieces
## Front wall openings. mode: shop (glass door + shop windows), lobby (glass door + glazing),
## home (door + windows), garage (roller shutter + door), solid (door only).
static func _front(W: float, H: float, mode: String) -> Array:
	var c := W * 0.5
	match mode:
		"shop":
			return [[c - 0.9, c + 0.9, 0.0, 2.45, "glass"], [0.45, c - 1.3, 0.45, H - 0.45, "shop"], [c + 1.3, W - 0.45, 0.45, H - 0.45, "shop"]]
		"lobby":
			return [[c - 1.0, c + 1.0, 0.0, 2.6, "glass"], [0.5, c - 1.4, 0.0, H - 0.5, "glass"], [c + 1.4, W - 0.5, 0.0, H - 0.5, "glass"]]
		"home":
			var out := [[c - 0.5, c + 0.5, 0.0, 2.15, "door"]]
			var n := int((c - 1.4) / 2.6)
			for i in n:
				var t := c - 1.6 - 2.6 * i
				out.append([t - 1.6, t, 0.85, 2.35, "window"])
				out.append([W - t, W - t + 1.6, 0.85, 2.35, "window"])
			return out
		"garage":
			return [[c - 2.2, c + 2.2, 0.0, 3.4, "roller"], [c + 3.2, c + 4.2, 0.0, 2.15, "door"]]
	return [[c - 0.5, c + 0.5, 0.0, 2.15, "door"]]


static func _exit_sign(k: IKit, H: float, x := 0.0) -> void:
	var r := IKit.decor_rect(D.EXIT_CLOCK)
	var sub := Rect2(r.position, Vector2(r.size.x, r.size.y * 0.5))
	k.decor(Vector3(x, minf(2.95, H - 0.3), -0.05), N_IN, 0.44, 0.22, D.EXIT_CLOCK, true, 0.4, sub)


static func _mat(k: IKit, x: float, z: float, w := 1.8, d := 1.2) -> void:
	k.box(Vector3(x, 0.006, z), Vector3(w, 0.012, d), Color(0.13, 0.13, 0.14), 0.95)


static func _grid_lights(k: IKit, xs: Array, zs: Array, H: float, size: Vector2, col: Color, energy: float, rng := 7.5, round := false) -> void:
	for x: float in xs:
		for z: float in zs:
			k.ceiling_light(Vector3(x, H, z), size, col, energy, rng, round)


static func _clerk_seed(r: RandomNumberGenerator) -> int:
	return r.randi() % 100000


# ------------------------------------------------------------------ store
static func _store(it: Interior, k: IKit, r: RandomNumberGenerator, bd: CityData.Building) -> void:
	var th: Dictionary = STORE_THEMES.get(bd.name, {"accent": Color(0.1, 0.38, 0.78), "catalog": "store", "fridges": true, "cells": [D.SHELF_BOXES]})
	var W := 12.0
	var Dp := 13.0
	var H := 3.5
	var dark := bool(th.get("dark", false))
	var wood := bool(th.get("wood", false))
	var accent: Color = th["accent"]
	var floor_l: int = IL.WOOD if wood else (IL.CONCRETE if dark else IL.TILES)
	var wall_tint := Color(0.34, 0.35, 0.38) if dark else (Color(0.95, 0.9, 0.82) if wood else Color(0.97, 0.97, 0.96))
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, floor_l, IL.WALLPAPER_A if wood else IL.PLASTER, IL.CEILING,
		{0: _front(W, H, "shop")}, wall_tint, 0.3 if not wood else 0.55)
	_exit_sign(k, H)
	_mat(k, 0.0, -1.0)
	# accent band along the walls
	for wx: float in [-W * 0.5 + 0.012, W * 0.5 - 0.012]:
		k.box(Vector3(wx, 2.75, -Dp * 0.5 - 0.5), Vector3(0.02, 0.3, Dp - 1.0), accent, 0.5)
	k.box(Vector3(0, 2.75, -Dp + 0.012), Vector3(W, 0.3, 0.02), accent, 0.5)
	# counter + clerk
	var frame := Color(0.42, 0.28, 0.16) if wood else (Color(0.16, 0.17, 0.19) if dark else Color(0.84, 0.85, 0.87))
	k.counter(Vector3(3.9, 0, -3.2), Vector3(0.75, 1.0, 3.0), 0.0, accent.darkened(0.25), Color(0.9, 0.9, 0.9) if not dark else Color(0.12, 0.12, 0.13))
	k.register(Vector3(3.9, 1.05, -2.5), PI * 0.5)
	k.shelf(Vector3(5.7, 0, -3.2), PI * 0.5, 3.0, 2.3, 0.5, D.SHELF_BOTTLES if not wood else D.BOOKS, frame)
	it.spot(Vector3(4.85, 0, -3.3), PI * 0.5, "idle", "clerk", _clerk_seed(r))
	it.point(Vector3(2.9, 0, -3.2), Lang.t("Shop  ·  %s") % bd.name, "shop", th["catalog"], "shopping-bag", 1.4)
	var cells: Array = th["cells"]
	if bool(th.get("flowers", false)):
		# flower stands
		for z: float in [-5.5, -8.5]:
			for x: float in [-3.4, 0.0]:
				k.table(Vector3(x, 0, z), 2.2, 1.0, 0.75, Color(0.55, 0.4, 0.26), Color(0.3, 0.22, 0.14))
				for i in 4:
					k.plant(Vector3(x - 0.8 + i * 0.53, 0.75, z + r.randf_range(-0.2, 0.2)), r.randf_range(0.45, 0.7), r.randi())
		for i in 6:
			k.plant(Vector3(-5.3, 0, -3.0 - i * 1.6), r.randf_range(0.9, 1.4), r.randi())
	elif dark:
		# display tables with screens and a TV wall
		for z: float in [-5.4, -8.6]:
			for x: float in [-2.8, 0.6]:
				k.table(Vector3(x, 0, z), 2.0, 1.0, 0.9, Color(0.92, 0.92, 0.93), Color(0.2, 0.2, 0.22))
				k.monitor(Vector3(x - 0.5, 0.9, z), r.randf_range(-0.3, 0.3), 0.5)
				k.monitor(Vector3(x + 0.5, 0.9, z), r.randf_range(-0.3, 0.3) + PI, 0.42)
		k.tv(Vector3(-W * 0.5 + 0.02, 1.75, -5.0), N_L, 1.7)
		k.tv(Vector3(-W * 0.5 + 0.02, 1.75, -8.0), N_L, 1.7)
		k.shelf(Vector3(-W * 0.5 + 0.3, 0, -11.2), -PI * 0.5, 2.6, 2.2, 0.5, D.SHELF_BOXES, frame)
		k.light(Vector3(-4.5, 2.2, -6.5), Color(0.55, 0.7, 1.0), 0.5, 5.0)
	else:
		# aisles of double-sided shelving
		var ci := 0
		for x: float in [-2.6, 0.4]:
			var cell: int = cells[ci % cells.size()]
			ci += 1
			k.shelf(Vector3(x - 0.26, 0, -7.6), PI * 0.5, 5.0, 1.75, 0.5, cell, frame)
			k.shelf(Vector3(x + 0.26, 0, -7.6), -PI * 0.5, 5.0, 1.75, 0.5, cells[ci % cells.size()], frame)
			# end caps
			k.box(Vector3(x, 0.9, -4.98), Vector3(1.0, 1.8, 0.04), frame, 0.5, 0.3)
			k.decor(Vector3(x, 1.95, -4.955), N_BACK, 0.9, 0.3, D.POSTER, false, 0.5, Rect2(IKit.decor_rect(D.POSTER).position + Vector2(0, 0.08), Vector2(0.242, 0.08)))
		if bool(th.get("fridges", false)):
			k.fridge(Vector3(-W * 0.5 + 0.4, 0, -6.6), -PI * 0.5, 2.4)
			k.fridge(Vector3(-W * 0.5 + 0.4, 0, -9.2), -PI * 0.5, 2.4)
		else:
			k.shelf(Vector3(-W * 0.5 + 0.27, 0, -7.9), -PI * 0.5, 5.0, 2.2, 0.5, cells[0], frame)
		it.spot(Vector3(-1.1, 0, -6.6), PI * 0.5, "idle", "customer", r.randi())
		if r.randf() < 0.6:
			it.spot(Vector3(-4.7, 0, -8.4), PI * 0.5, "phone_text", "customer", r.randi())
	if wood:
		k.sofa(Vector3(4.6, 0, -10.6), PI * 0.5, 1.1, Color(0.45, 0.2, 0.14))
		it.seat(Vector3(4.6, 0, -10.6), PI * 0.5)
		k.rug(Vector3(3.6, 0, -10.6), 2.2, 1.6)
	k.shelf(Vector3(-1.5, 0, -Dp + 0.28), PI, 6.0, 2.2, 0.5, cells[cells.size() - 1], frame)
	k.plant(Vector3(-5.3, 0, -1.2), 1.1, r.randi())
	_grid_lights(k, [-2.6, 2.6], [-3.4, -7.4, -11.2], H, Vector2(1.3, 0.3), COOL if not wood else NEUTRAL, 0.85, 7.0)


# ------------------------------------------------------------------ cafes / restaurants
static func _food(it: Interior, k: IKit, r: RandomNumberGenerator, bd: CityData.Building) -> void:
	var th: Dictionary = FOOD_THEMES.get(bd.name, FOOD_THEMES["Café Sole"])
	if bd.prop_id != "":
		th = FOOD_THEMES["Marina Café"]
	var W := 12.0
	var Dp := 12.0
	var H := 3.4
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, th["floor"], th["wall"], IL.CEILING,
		{0: _front(W, H, "shop")}, th.get("tint", Color.WHITE), 0.5)
	_exit_sign(k, H)
	_mat(k, 0.0, -1.0, 1.6, 1.0)
	var body: Color = th["body"]
	var top: Color = th["top"]
	var chair_c: Color = th["chair"]
	# service counter, back counter, machines, menu boards
	k.counter(Vector3(0.6, 0, -9.4), Vector3(6.0, 1.05, 0.8), 0.0, body, top, 0.2)
	k.counter(Vector3(0.6, 0, -Dp + 0.37), Vector3(7.0, 0.92, 0.7), 0.0, body.darkened(0.2), top, 0.3)
	k.box(Vector3(-1.4, 1.2, -Dp + 0.4), Vector3(0.75, 0.52, 0.5), Color(0.75, 0.76, 0.78), 0.25, 1.0)
	k.box(Vector3(-1.4, 1.2, -Dp + 0.64), Vector3(0.6, 0.3, 0.02), Color(0.1, 0.1, 0.1), 0.3, 0.2)
	k.box(Vector3(2.6, 1.12, -Dp + 0.4), Vector3(0.5, 0.36, 0.45), Color(0.15, 0.15, 0.16), 0.3, 0.6)
	k.register(Vector3(2.6, 1.075, -9.3), 0.0)
	# glass display case on the counter
	k.box(Vector3(-0.8, 1.2, -9.25), Vector3(1.6, 0.3, 0.5), Color(0.95, 0.85, 0.6), 0.6)
	k.gl.box(Vector3(-0.8, 1.27, -9.25), Vector3(1.7, 0.44, 0.6))
	k.decor(Vector3(-0.4, 2.35, -Dp + 0.03), N_BACK, 1.45, 1.45, th["menu"], true)
	k.decor(Vector3(2.1, 2.35, -Dp + 0.03), N_BACK, 1.45, 1.45, D.MENU_FOOD if th["menu"] == D.MENU_CAFE else D.MENU_CAFE, true)
	for x: float in [-1.6, 0.6, 2.8]:
		k.pendant(Vector3(x, H, -9.4), 0.9)
	k.light(Vector3(0.6, 2.2, -9.0), WARM, 1.1, 6.5)
	it.spot(Vector3(0.4, 0, -10.25), PI, "idle", "clerk", _clerk_seed(r))
	it.spot(Vector3(-1.4, 0, -10.95), 0.0, "work", "clerk", _clerk_seed(r))
	it.point(Vector3(0.6, 0, -8.4), Lang.t("Order  ·  %s") % bd.name, "food", th["catalog"], "utensils", 1.4)
	# dining room
	var booths := bool(th.get("booths", false))
	var tables := [Vector3(-3.7, 0, -3.3), Vector3(3.7, 0, -3.3), Vector3(-3.7, 0, -6.4), Vector3(0.0, 0, -6.4), Vector3(3.7, 0, -6.4)]
	var npc_left := 2 + r.randi() % 3
	for T: Vector3 in tables:
		if booths and absf(T.x) > 3.0:
			# booth seating against the side walls
			var side := signf(T.x)
			var tc := Vector3(side * 5.0, 0, T.z)
			k.table(tc, 1.2, 0.75, 0.75, top, Color(0.15, 0.15, 0.16))
			for sg: float in [-1.0, 1.0]:
				var sc := tc + Vector3(0, 0, sg * 0.95)
				k.sofa(sc, 0.0 if sg > 0.0 else PI, 1.3, chair_c)
				var npc := npc_left > 0 and r.randf() < 0.45
				if npc:
					npc_left -= 1
				it.seat(sc + Vector3(0, 0, -sg * 0.05), 0.0 if sg > 0.0 else PI, npc, r.randi())
			continue
		k.table(T, 0.72, 0.72, 0.75, top, Color(0.12, 0.12, 0.13), 0.0, bool(th.get("round", false)))
		for sg: float in [-1.0, 1.0]:
			var cp := T + Vector3(0, 0, sg * 0.66)
			var yaw := 0.0 if sg > 0.0 else PI
			k.chair(cp, yaw, chair_c)
			var npc2 := npc_left > 0 and r.randf() < 0.4
			if npc2:
				npc_left -= 1
			it.seat(cp, yaw, npc2, r.randi())
	# window bar with stools
	for sx: float in [-1.0, 1.0]:
		var bx := sx * 3.6
		k.box(Vector3(bx, 1.02, -0.45), Vector3(3.4, 0.05, 0.42), top, 0.3)
		k.box(Vector3(bx, 0.5, -0.3), Vector3(3.4, 1.0, 0.06), body.darkened(0.3), 0.6)
		k.collide(Vector3(bx, 0.52, -0.45), Vector3(3.4, 1.04, 0.42))
		for i in 3:
			k.stool(Vector3(bx - 1.1 + i * 1.1, 0, -0.95), chair_c)
	# decor
	k.picture(Vector3(-W * 0.5 + 0.02, 1.85, -5.0), N_L, 1.1, 0.85, D.PAINT_A)
	k.picture(Vector3(W * 0.5 - 0.02, 1.85, -5.0), N_R, 1.1, 0.85, D.PHOTO_SEA if r.randf() < 0.5 else D.PAINT_B)
	k.plant(Vector3(-5.4, 0, -8.8), 1.2, r.randi())
	k.plant(Vector3(5.4, 0, -8.8), 1.0, r.randi())
	_grid_lights(k, [-3.7, 3.7], [-3.3, -6.4], H, Vector2(0.42, 0.42), WARM, 0.75, 6.0, true)
	it.cam_dist = 2.5


# ------------------------------------------------------------------ clothing
static func _clothing(it: Interior, k: IKit, r: RandomNumberGenerator, bd: CityData.Building) -> void:
	var mall := bd.kind == K.MALL
	var W := 18.0 if mall else 14.0
	var Dp := 16.0 if mall else 14.0
	var H := 4.2 if mall else 3.8
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, IL.MARBLE, IL.PLASTER, IL.CEILING, {0: _front(W, H, "shop")}, Color(0.98, 0.97, 0.95), 0.18)
	_exit_sign(k, H)
	var black := Color(0.08, 0.08, 0.09)
	# racks
	var rows := [-4.2, -7.6] if not mall else [-4.2, -7.4, -10.6]
	for z: float in rows:
		for x: float in [-4.2, 4.2]:
			k.clothes_rack(Vector3(x, 0, z), 0.0, 2.6, r.randi())
	k.clothes_rack(Vector3(-W * 0.5 + 0.45, 0, -Dp * 0.55), PI * 0.5, 4.4, r.randi())
	k.clothes_rack(Vector3(W * 0.5 - 0.45, 0, -Dp * 0.55), PI * 0.5, 4.4, r.randi())
	# centre table with folded stacks
	k.table(Vector3(0, 0, -6.0), 2.4, 1.2, 0.82, Color(0.92, 0.91, 0.88), black)
	for i in 6:
		var c: Color = CharModel.CLOTH_COLS[r.randi() % CharModel.CLOTH_COLS.size()]
		k.box(Vector3(-0.9 + (i % 3) * 0.9, 0.86 + 0.06, -6.25 + (i / 3) * 0.5), Vector3(0.42, 0.12, 0.34), c, 0.95)
	# counter, mirror, fitting rooms
	k.counter(Vector3(0, 0, -Dp + 2.4), Vector3(3.2, 1.0, 0.8), 0.0, black, Color(0.94, 0.94, 0.93), 0.2)
	k.register(Vector3(0.9, 1.05, -Dp + 2.4), 0.0)
	it.spot(Vector3(0, 0, -Dp + 1.6), PI, "idle", "clerk", _clerk_seed(r))
	k.decor(Vector3(W * 0.5 - 0.02, 1.25, -Dp + 3.0), N_R, 0.9, 2.0, D.MIRROR, false, 0.05)
	k.box(Vector3(W * 0.5 - 0.03, 1.25, -Dp + 3.0), Vector3(0.03, 2.08, 0.98), black, 0.4)
	for i in 2:
		var fx := -W * 0.5 + 1.0 + i * 1.6
		k.box(Vector3(fx, 1.2, -Dp + 1.7), Vector3(1.5, 2.4, 0.05), Color(0.62, 0.55, 0.48), 0.95)
		k.box(Vector3(fx + 0.76, 1.2, -Dp + 0.85), Vector3(0.05, 2.4, 1.7), Color(0.95, 0.95, 0.94), 0.6, 0.0, 0.0, true)
	k.decor(Vector3(-2.6, 2.3, -Dp + 0.03), N_BACK, 1.7, 1.7, D.POSTER, true)
	k.decor(Vector3(2.6, 2.3, -Dp + 0.03), N_BACK, 1.7, 1.7, D.POSTER, true)
	k.plant(Vector3(-W * 0.5 + 0.7, 0, -1.2), 1.2, r.randi())
	k.plant(Vector3(W * 0.5 - 0.7, 0, -1.2), 1.2, r.randi())
	it.point(Vector3(0, 0, -Dp + 3.4), "Browse clothes", "clothes", bd.name, "shirt", 1.4)
	it.point(Vector3(-4.2, 0, -3.3), "Browse clothes", "clothes", bd.name, "shirt", 1.1)
	it.point(Vector3(4.2, 0, -3.3), "Browse clothes", "clothes", bd.name, "shirt", 1.1)
	it.spot(Vector3(4.2, 0, -6.8), 0.0, "idle", "customer", r.randi())
	it.spot(Vector3(-W * 0.5 + 1.4, 0, -Dp * 0.55 + 0.6), PI * 0.5, "phone_text", "customer", r.randi())
	_grid_lights(k, [-4.2, 4.2], [-3.6, -8.4, -Dp + 2.2], H, Vector2(0.36, 0.36), NEUTRAL, 0.95, 8.0, true)


# ------------------------------------------------------------------ barber
static func _barber(it: Interior, k: IKit, r: RandomNumberGenerator) -> void:
	var W := 8.0
	var Dp := 9.0
	var H := 3.2
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, IL.TILES, IL.WALLPAPER_A, IL.CEILING, {0: _front(W, H, "shop")}, Color(0.9, 0.95, 0.98), 0.35)
	_exit_sign(k, H)
	for i in 3:
		var z := -2.8 - i * 2.2
		k.decor(Vector3(-W * 0.5 + 0.02, 1.55, z), N_L, 0.9, 1.15, D.MIRROR, false, 0.05)
		k.box(Vector3(-W * 0.5 + 0.03, 1.55, z), Vector3(0.03, 1.23, 0.98), Color(0.1, 0.1, 0.1), 0.4)
		k.box(Vector3(-W * 0.5 + 0.25, 0.88, z), Vector3(0.45, 0.05, 1.3), Color(0.92, 0.92, 0.9), 0.3)
		for b in 3:
			k.cyl(Vector3(-W * 0.5 + 0.2, 0.905, z - 0.35 + b * 0.3), 0.035, 0.2, [Color(0.2, 0.45, 0.8), Color(0.85, 0.3, 0.2), Color(0.9, 0.85, 0.75)][b], 0.3, 0.0, 8)
		# barber chair
		k.cyl(Vector3(-2.7, 0, z), 0.28, 0.08, Color(0.75, 0.76, 0.78), 0.25, 1.0, 12)
		k.cyl(Vector3(-2.7, 0.08, z), 0.07, 0.32, Color(0.75, 0.76, 0.78), 0.25, 1.0, 8)
		k.chair(Vector3(-2.7, 0.0, z), PI * 0.5, Color(0.08, 0.07, 0.07), Color(0.75, 0.76, 0.78))
		if i == 0:
			it.spot(Vector3(-2.7, 0, z), PI * 0.5, "sit", "sitter", r.randi())
			it.spot(Vector3(-2.1, 0, z + 0.55), PI * 0.5, "work", "clerk", _clerk_seed(r))
	it.spot(Vector3(-2.1, 0, -5.55), PI * 0.5, "idle", "clerk", _clerk_seed(r))
	k.sofa(Vector3(W * 0.5 - 0.5, 0, -4.6), PI * 0.5, 2.0, Color(0.15, 0.12, 0.1))
	it.seat(Vector3(W * 0.5 - 0.5, 0, -4.1), PI * 0.5)
	k.table(Vector3(W * 0.5 - 1.5, 0, -4.6), 0.5, 1.0, 0.42, Color(0.3, 0.2, 0.12), Color(0.1, 0.1, 0.1))
	k.picture(Vector3(W * 0.5 - 0.02, 1.9, -7.2), N_R, 0.8, 1.0, D.PHOTO_CITY)
	k.decor(Vector3(0, 1.9, -Dp + 0.03), N_BACK, 1.4, 1.4, D.POSTER, false)
	k.plant(Vector3(W * 0.5 - 0.5, 0, -8.3), 1.0, r.randi())
	it.point(Vector3(-1.6, 0, -5.0), "Get a haircut", "barber", null, "scissors", 1.5)
	_grid_lights(k, [-2.0, 2.0], [-3.0, -7.0], H, Vector2(0.9, 0.3), NEUTRAL, 0.8, 6.0)
	it.cam_dist = 2.3


# ------------------------------------------------------------------ gym
static func _gym(it: Interior, k: IKit, r: RandomNumberGenerator) -> void:
	var W := 14.0
	var Dp := 14.0
	var H := 4.2
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, IL.CONCRETE, IL.BRICK, IL.CEILING, {0: _front(W, H, "shop")}, Color(0.75, 0.75, 0.78), 0.85)
	_exit_sign(k, H)
	# rubber floor
	k.floor_patch(Rect2(-W * 0.5 + 0.2, -13.5, W - 0.4, 11.0), 0.012, IL.CONCRETE, 0.95, 1.2, 0.05, Color(0.3, 0.3, 0.33))
	var steel := Color(0.6, 0.62, 0.64)
	var red := Color(0.65, 0.08, 0.08)
	# treadmills along the front windows
	for x: float in [-5.6, -4.0, 4.0, 5.6]:
		k.block(Vector3(x, 0, -1.9), Vector3(0.8, 0.2, 1.9), Color(0.1, 0.1, 0.11), 0.6, 0.2)
		k.box(Vector3(x, 0.6, -1.05), Vector3(0.08, 1.1, 0.08), steel, 0.3, 0.9)
		k.box(Vector3(x, 1.2, -1.1), Vector3(0.7, 0.3, 0.12), Color(0.12, 0.12, 0.13), 0.3, 0.3)
	# benches and racks
	for z: float in [-6.0, -9.5]:
		for x: float in [-3.5, 1.5]:
			k.block(Vector3(x, 0, z), Vector3(0.35, 0.45, 1.3), red.darkened(0.3), 0.7)
			for sx: float in [-0.7, 0.7]:
				k.box(Vector3(x + sx, 0.75, z - 0.5), Vector3(0.07, 1.5, 0.07), steel, 0.3, 0.9, 0.0, true)
			k.box(Vector3(x, 1.25, z - 0.5), Vector3(1.9, 0.035, 0.035), steel, 0.2, 1.0)
			for sx: float in [-0.85, 0.85]:
				k.box(Vector3(x + sx, 1.25, z - 0.5), Vector3(0.06, 0.42, 0.42), Color(0.08, 0.08, 0.08), 0.6)
	# dumbbell rack + mirror wall
	k.block(Vector3(W * 0.5 - 0.45, 0, -7.5), Vector3(0.6, 0.8, 4.0), Color(0.12, 0.12, 0.13), 0.5, 0.3)
	for i in 10:
		k.cyl(Vector3(W * 0.5 - 0.45, 0.8, -9.3 + i * 0.4), 0.07, 0.12, Color(0.1, 0.1, 0.1), 0.5, 0.2, 8)
	for i in 3:
		k.decor(Vector3(W * 0.5 - 0.02, 1.8, -4.0 - i * 3.2), N_R, 2.8, 1.8, D.MIRROR, false, 0.05)
	k.tv(Vector3(-W * 0.5 + 0.02, 2.4, -7.0), N_L, 1.8)
	k.counter(Vector3(-4.5, 0, -Dp + 1.0), Vector3(2.4, 1.05, 0.8), 0.0, red, Color(0.15, 0.15, 0.16))
	it.spot(Vector3(-4.5, 0, -Dp + 0.45), PI, "idle", "clerk", _clerk_seed(r))
	it.spot(Vector3(1.5, 0, -6.9), 0.0, "work", "customer", r.randi())
	it.spot(Vector3(W * 0.5 - 1.4, 0, -6.0), -PI * 0.5, "idle", "customer", r.randi())
	it.point(Vector3(-4.5, 0, -Dp + 2.0), "Work out  $15", "gym", null, "activity", 1.5)
	it.point(Vector3(-1.0, 0, -7.8), "Work out  $15", "gym", null, "activity", 1.2)
	_grid_lights(k, [-3.5, 3.5], [-3.0, -7.5, -11.5], H, Vector2(1.4, 0.25), COOL, 0.8, 8.0)


# ------------------------------------------------------------------ bank
static func _bank(it: Interior, k: IKit, r: RandomNumberGenerator) -> void:
	var W := 16.0
	var Dp := 14.0
	var H := 4.6
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, IL.MARBLE, IL.PLASTER, IL.CEILING, {0: _front(W, H, "lobby")}, Color(0.96, 0.92, 0.85), 0.15)
	_exit_sign(k, H)
	var wood := Color(0.3, 0.19, 0.11)
	# columns
	for x: float in [-4.5, 4.5]:
		for z: float in [-3.5, -7.5]:
			k.block(Vector3(x, 0, z), Vector3(0.6, H, 0.6), Color(0.93, 0.91, 0.87), 0.3)
	# teller counter with glass screens
	k.counter(Vector3(0, 0, -10.4), Vector3(10.0, 1.1, 0.9), 0.0, wood, Color(0.92, 0.9, 0.86), 0.12)
	for i in 4:
		var x := -3.75 + i * 2.5
		k.gl.box(Vector3(x, 1.6, -10.4), Vector3(2.3, 0.9, 0.02))
		k.monitor(Vector3(x + 0.6, 1.15, -10.6), PI, 0.4)
		if i < 3:
			it.spot(Vector3(x, 0, -11.3), PI, "idle", "clerk", _clerk_seed(r))
	k.decor(Vector3(0, 3.1, -Dp + 0.03), N_BACK, 2.0, 2.0, D.PAINT_B, false)
	k.box(Vector3(0, 3.1, -Dp + 0.02), Vector3(2.12, 2.12, 0.02), Color(0.7, 0.55, 0.25), 0.3, 1.0)
	# waiting area
	k.rug(Vector3(0, 0, -6.0), 4.2, 2.6)
	k.sofa(Vector3(-1.6, 0, -6.0), -PI * 0.5, 2.0, Color(0.16, 0.2, 0.28))
	k.sofa(Vector3(1.6, 0, -6.0), PI * 0.5, 2.0, Color(0.16, 0.2, 0.28))
	it.seat(Vector3(-1.6, 0, -6.0), -PI * 0.5, r.randf() < 0.5, r.randi())
	it.seat(Vector3(1.6, 0, -6.0), PI * 0.5)
	k.table(Vector3(0, 0, -6.0), 1.0, 0.6, 0.4, Color(0.9, 0.9, 0.88), Color(0.7, 0.55, 0.25))
	k.plant(Vector3(-W * 0.5 + 0.8, 0, -9.0), 1.4, r.randi())
	k.plant(Vector3(W * 0.5 - 0.8, 0, -9.0), 1.4, r.randi())
	# ATM inside the lobby
	var ax := -W * 0.5 + 0.4
	k.block(Vector3(ax, 0, -2.6), Vector3(0.6, 1.7, 0.9), Color(0.2, 0.22, 0.25), 0.4, 0.4)
	k.decor(Vector3(ax + 0.31, 1.3, -2.6), N_L, 0.4, 0.3, D.STEEL, true, 0.2, Rect2(IKit.decor_rect(D.STEEL).position, Vector2(0.12, 0.08)))
	it.point(Vector3(ax + 1.0, 0, -2.6), "Use ATM", "bank", "atm", "credit-card", 1.0)["look"] = Vector3(ax, 0, -2.6)
	it.point(Vector3(0, 0, -9.3), "Banking  ·  Banco Solmare", "bank", "bank", "landmark", 1.6)
	it.spot(Vector3(1.0, 0, -9.0), 0.0, "idle", "customer", r.randi())
	_grid_lights(k, [-4.5, 0.0, 4.5], [-5.5, -10.0], H, Vector2(0.5, 0.5), NEUTRAL, 1.0, 9.0, true)
	it.cam_dist = 3.2


# ------------------------------------------------------------------ car dealer
static func _dealer(it: Interior, k: IKit, r: RandomNumberGenerator) -> void:
	var W := 24.0
	var Dp := 18.0
	var H := 5.2
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, IL.MARBLE, IL.PLASTER, IL.CEILING, {0: _front(W, H, "lobby")}, Color(0.97, 0.97, 0.98), 0.12)
	_exit_sign(k, H)
	# podium for the car being looked at
	var pc := Vector3(0, 0, -10.5)
	k.cyl(pc, 3.55, 0.07, Color(0.62, 0.63, 0.66), 0.3, 0.85, 48)
	k.glow_cyl(pc + Vector3(0, 0.07, 0), 3.42, 0.025, Color(0.55, 0.8, 1.0), 2.2, 48)
	k.cyl(pc + Vector3(0, 0.07, 0), 3.32, 0.07, Color(0.86, 0.87, 0.89), 0.12, 0.0, 48)
	k.collide(pc + Vector3(0, 0.07, 0), Vector3(6.8, 0.14, 6.8))
	it.bay = Transform3D(Basis(Vector3.UP, 0.55), pc + Vector3(0, 0.14, 0))
	it.stage_model = "kestrel"
	it.stage_color = Color(0.85, 0.1, 0.08)
	it.cars.append({"model": "velo", "pos": Vector3(-7.5, 0, -6.5), "yaw": -0.6, "color": Color(0.92, 0.92, 0.9)})
	it.cars.append({"model": "terra", "pos": Vector3(7.8, 0, -6.8), "yaw": 0.7, "color": Color(0.1, 0.12, 0.14)})
	it.cars.append({"model": "vantor", "pos": Vector3(-7.0, 0, -13.5), "yaw": 0.4, "color": Color(0.16, 0.3, 0.55)})
	k.decor(Vector3(0, 3.2, -Dp + 0.03), N_BACK, 3.4, 3.4, D.BANNER, true)
	# sales desk
	k.table(Vector3(8.2, 0, -13.8), 1.8, 0.9, 0.76, Color(0.95, 0.95, 0.95), Color(0.1, 0.1, 0.11))
	k.monitor(Vector3(8.2, 0.76, -14.05), PI, 0.5)
	k.chair(Vector3(8.2, 0, -14.7), PI, Color(0.1, 0.1, 0.11))
	k.chair(Vector3(8.0, 0, -12.9), 0.0, Color(0.1, 0.1, 0.11))
	it.spot(Vector3(8.2, 0, -14.7), PI, "sit", "clerk", _clerk_seed(r))
	it.point(Vector3(8.0, 0, -12.2), "Browse vehicles  ·  Solmare Motors", "dealer", null, "car", 1.6)
	it.point(Vector3(0, 0, -6.4), "Browse vehicles", "dealer", null, "car", 1.4)
	k.plant(Vector3(-W * 0.5 + 0.8, 0, -Dp + 0.8), 1.5, r.randi())
	k.plant(Vector3(W * 0.5 - 0.8, 0, -Dp + 0.8), 1.5, r.randi())
	it.spot(Vector3(-5.6, 0, -8.0), -PI * 0.5 - 0.4, "idle", "customer", r.randi())
	_grid_lights(k, [-6.0, 6.0], [-5.0, -12.5], H, Vector2(2.0, 0.4), COOL, 1.1, 11.0)
	k.ceiling_light(Vector3(0, H, -10.5), Vector2(2.4, 0.5), Color(1, 1, 1), 1.3, 9.0)
	it.cam_dist = 3.6


# ------------------------------------------------------------------ mod shop / garage
static func _workshop(it: Interior, k: IKit, r: RandomNumberGenerator, mods: bool) -> void:
	var W := 14.0
	var Dp := 16.0
	var H := 5.0
	var fr := _front(W, H, "garage")
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, IL.CONCRETE, IL.BRICK if mods else IL.CONCRETE, IL.CONCRETE, {0: fr},
		Color(0.8, 0.8, 0.82), 0.75)
	_exit_sign(k, H, 3.7)
	it.drive_in = true
	it.bay = Transform3D(Basis.IDENTITY, Vector3(0, 0.02, -7.2))
	it.entry = Vector3(3.7, 0, -1.4)
	# painted bay lines
	for sx: float in [-1.0, 1.0]:
		k.box(Vector3(sx * 1.6, 0.006, -7.2), Vector3(0.12, 0.012, 7.0), Color(0.9, 0.75, 0.1), 0.7)
	# lift posts
	var blue := Color(0.1, 0.25, 0.6) if mods else Color(0.55, 0.08, 0.06)
	for sx: float in [-1.0, 1.0]:
		k.block(Vector3(sx * 2.4, 0, -7.2), Vector3(0.35, 3.6, 0.35), blue, 0.5, 0.3)
	# tool cabinets along the right wall, shelving along the left
	for i in 4:
		var z := -3.5 - i * 1.4
		k.block(Vector3(W * 0.5 - 0.4, 0, z), Vector3(0.65, 1.0, 1.3), Color(0.7, 0.1, 0.08) if mods else Color(0.15, 0.2, 0.4), 0.4, 0.3)
		for d in 4:
			k.box(Vector3(W * 0.5 - 0.72, 0.15 + d * 0.22, z), Vector3(0.02, 0.02, 1.0), Color(0.75, 0.75, 0.76), 0.3, 1.0)
	k.box(Vector3(W * 0.5 - 0.02, 2.0, -5.6), Vector3(0.03, 1.4, 5.0), Color(0.3, 0.3, 0.32), 0.8)
	for i in 12:
		k.box(Vector3(W * 0.5 - 0.06, 1.6 + (i % 3) * 0.35, -7.6 + (i / 3) * 1.2), Vector3(0.04, 0.22, 0.06), Color(0.2, 0.2, 0.22), 0.3, 1.0)
	for i in 2:
		k.shelf(Vector3(-W * 0.5 + 0.3, 0, -5.0 - i * 3.2), -PI * 0.5, 3.0, 2.6, 0.55, D.SHELF_BOXES, Color(0.25, 0.35, 0.55))
	# tyre stacks
	for i in 3:
		for j in 4:
			k.cyl(Vector3(-W * 0.5 + 0.7 + i * 0.75, j * 0.24, -Dp + 0.8), 0.33, 0.23, Color(0.05, 0.05, 0.05), 0.85, 0.0, 14)
	k.collide(Vector3(-W * 0.5 + 1.45, 0.5, -Dp + 0.8), Vector3(2.3, 1.0, 0.7))
	k.table(Vector3(3.5, 0, -Dp + 0.7), 2.6, 0.8, 0.9, Color(0.5, 0.36, 0.22), Color(0.2, 0.2, 0.22))
	k.picture(Vector3(0, 2.6, -Dp + 0.02), N_BACK, 1.6, 1.0, D.PHOTO_CITY)
	it.spot(Vector3(3.3, 0, -7.0), PI * 0.5, "idle", "clerk", _clerk_seed(r))
	it.spot(Vector3(3.5, 0, -Dp + 1.4), 0.0, "work", "clerk", _clerk_seed(r))
	if mods:
		it.point(Vector3(3.0, 0, -4.8), "Customize vehicle  ·  Auto Mods", "mods", null, "wrench", 1.5)
	else:
		it.point(Vector3(3.0, 0, -4.8), "Vehicle storage  ·  Navarro Motors", "garage", null, "warehouse", 1.5)
	_grid_lights(k, [-3.5, 3.5], [-4.0, -10.5], H, Vector2(1.6, 0.25), COOL, 1.0, 9.0)
	it.cam_dist = 3.4


# ------------------------------------------------------------------ club
static func _club(it: Interior, k: IKit, r: RandomNumberGenerator) -> void:
	var W := 18.0
	var Dp := 16.0
	var H := 5.0
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, IL.TILES, IL.CONCRETE, IL.CONCRETE, {0: _front(W, H, "solid")}, Color(0.32, 0.29, 0.36), 0.2,
		[true, true, true, true], Color(0.13, 0.12, 0.15), Color(0.3, 0.28, 0.34))
	var pink := Color(1.0, 0.2, 0.7)
	var cyan := Color(0.2, 0.75, 1.0)
	# dance floor of lit tiles
	var cols := [pink, Color(0.2, 0.6, 1.0), Color(0.6, 0.25, 1.0), Color(0.1, 0.9, 0.8)]
	for i in 6:
		for j in 5:
			var c: Color = cols[(i * 3 + j * 5 + r.randi() % 2) % cols.size()]
			k._emit(c, 0.9 + r.randf() * 0.8)
			var p := Vector3(-3.0 + i * 1.2, 0.012, -6.0 - j * 1.2)
			k.mb.quad(p + Vector3(-0.56, 0, -0.56), p + Vector3(0.56, 0, -0.56), p + Vector3(0.56, 0, 0.56), p + Vector3(-0.56, 0, 0.56), Vector3.UP,
				Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	# neon lines along the walls
	k._emit(cyan, 2.4)
	k.mb.box(Vector3(0, 3.6, -Dp + 0.04), Vector3(W - 0.3, 0.05, 0.04))
	k.mb.box(Vector3(0, 0.12, -Dp + 0.04), Vector3(W - 0.3, 0.03, 0.03))
	k._emit(pink, 2.4)
	k.mb.box(Vector3(W * 0.5 - 0.04, 2.9, -Dp * 0.5 - 0.3), Vector3(0.04, 0.05, Dp - 0.9))
	k.mb.box(Vector3(-W * 0.5 + 0.04, 3.3, -Dp * 0.5 - 0.3), Vector3(0.04, 0.05, Dp - 0.9))
	k.mb.box(Vector3(0, 4.1, -0.06), Vector3(W - 0.3, 0.05, 0.04))
	# lighting truss over the dance floor with spot cans
	var truss := Color(0.12, 0.12, 0.13)
	for sz: float in [-5.0, -11.6]:
		k.box(Vector3(0, H - 0.7, sz), Vector3(8.0, 0.22, 0.22), truss, 0.4, 0.7)
	for sx: float in [-3.9, 3.9]:
		k.box(Vector3(sx, H - 0.7, -8.3), Vector3(0.22, 0.22, 6.8), truss, 0.4, 0.7)
		k.box(Vector3(sx, H - 0.35, -8.3), Vector3(0.05, 0.5, 0.05), truss, 0.4, 0.7)
	for i in 8:
		var sp := Vector3(-3.0 + float(i % 4) * 2.0, H - 1.05, -5.0 if i < 4 else -11.6)
		k.cyl(sp, 0.13, 0.26, Color(0.08, 0.08, 0.09), 0.4, 0.6, 10)
		k._emit(cols[i % cols.size()], 3.5)
		k.mb.cylinder(sp - Vector3(0, 0.01, 0), 0.1, 0.012, 10)
	# bar with lit shelves
	k.counter(Vector3(-W * 0.5 + 2.0, 0, -8.0), Vector3(0.8, 1.1, 7.0), 0.0, Color(0.08, 0.08, 0.1), Color(0.2, 0.2, 0.24), 0.1)
	k.decor(Vector3(-W * 0.5 + 0.03, 1.8, -6.4), N_L, 2.6, 1.6, D.SHELF_BOTTLES, true)
	k.decor(Vector3(-W * 0.5 + 0.03, 1.8, -9.6), N_L, 2.6, 1.6, D.SHELF_BOTTLES, true)
	k._emit(pink, 2.5)
	k.mb.box(Vector3(-W * 0.5 + 2.42, 1.05, -8.0), Vector3(0.02, 0.04, 7.0))
	for i in 4:
		k.stool(Vector3(-W * 0.5 + 3.0, 0, -5.4 - i * 1.6), Color(0.1, 0.1, 0.12), 0.8)
	it.spot(Vector3(-W * 0.5 + 1.1, 0, -7.6), -PI * 0.5, "work", "clerk", _clerk_seed(r))
	it.point(Vector3(-W * 0.5 + 3.2, 0, -8.8), "Buy a drink  $8", "drink", null, "coffee", 1.3)
	# DJ booth in front of an LED wall
	k.counter(Vector3(0.6, 0, -Dp + 1.3), Vector3(3.0, 1.1, 0.9), 0.0, Color(0.06, 0.06, 0.07), Color(0.1, 0.1, 0.12))
	k._emit(cyan, 2.0)
	k.mb.box(Vector3(0.6, 0.9, -Dp + 1.76), Vector3(2.9, 0.04, 0.02))
	k.monitor(Vector3(0.0, 1.15, -Dp + 1.3), PI, 0.4)
	for i in 14:
		for j in 7:
			var on := r.randf() < 0.85
			var hue := fmod(0.78 + i * 0.025 + j * 0.04 + r.randf() * 0.06, 1.0)
			k._emit(Color.from_hsv(hue, 0.85, 1.0) if on else Color(0.04, 0.04, 0.07), 1.5 if on else 0.3)
			k.mb.box(Vector3(0.6 - 2.08 + i * 0.32, 1.55 + j * 0.32, -Dp + 0.05), Vector3(0.29, 0.29, 0.04))
	it.spot(Vector3(0.6, 0, -Dp + 0.6), PI, "dance", "clerk", _clerk_seed(r))
	# lounge sofas on the right
	for i in 2:
		k.sofa(Vector3(W * 0.5 - 0.5, 0, -5.0 - i * 4.0), PI * 0.5, 2.4, Color(0.3, 0.06, 0.2))
		k.table(Vector3(W * 0.5 - 1.6, 0, -5.0 - i * 4.0), 0.7, 1.2, 0.4, Color(0.1, 0.1, 0.1), Color(0.3, 0.3, 0.3))
		it.seat(Vector3(W * 0.5 - 0.5, 0, -4.4 - i * 4.0), PI * 0.5, true, r.randi())
		it.seat(Vector3(W * 0.5 - 0.5, 0, -5.6 - i * 4.0), PI * 0.5)
	for i in 6:
		var dp := Vector3(-2.4 + r.randf() * 5.4, 0, -6.4 - r.randf() * 4.2)
		it.spot(dp, r.randf() * TAU, "dance", "dancer", r.randi())
	it.point(Vector3(0.6, 0, -8.4), "Dance", "dance", null, "music", 2.0)
	# coloured lights
	k.light(Vector3(-2.0, 3.6, -7.0), pink, 1.6, 8.0)
	k.light(Vector3(3.0, 3.6, -9.0), Color(0.2, 0.5, 1.0), 1.6, 8.0)
	k.light(Vector3(-W * 0.5 + 2.0, 3.0, -8.0), Color(1.0, 0.5, 0.2), 0.9, 6.0)
	k.light(Vector3(W * 0.5 - 2.0, 3.0, -7.0), Color(0.6, 0.25, 1.0), 1.0, 7.0)
	k.light(Vector3(0.6, 2.2, -Dp + 1.6), Color(0.7, 0.3, 1.0), 1.0, 5.0)
	k.light(Vector3(0, 3.0, -2.5), Color(0.9, 0.8, 1.0), 0.6, 6.0)
	it.cam_dist = 3.2


# ------------------------------------------------------------------ warehouse
static func _warehouse(it: Interior, k: IKit, r: RandomNumberGenerator, bd: CityData.Building) -> void:
	var W := 24.0
	var Dp := 22.0
	var H := 8.0
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, IL.CONCRETE, IL.CONCRETE, IL.CONCRETE, {0: _front(W, H, "garage")}, Color(0.78, 0.78, 0.8), 0.8)
	_exit_sign(k, H, 3.7)
	it.entry = Vector3(3.7, 0, -1.4)
	var orange := Color(0.85, 0.38, 0.08)
	var blue := Color(0.15, 0.3, 0.6)
	# pallet racking
	for row in 3:
		var x := -8.0 + row * 6.0
		for lvl in 3:
			var y := 0.15 + lvl * 2.0
			k.box(Vector3(x, y + 0.06, -12.0), Vector3(1.2, 0.12, 12.0), orange, 0.5, 0.4)
			for b in 6:
				if r.randf() < 0.75:
					var bh := r.randf_range(0.7, 1.4)
					k.box(Vector3(x, y + 0.12 + bh * 0.5, -17.0 + b * 2.0), Vector3(1.0, bh, 1.5), Color(0.62, 0.48, 0.32).lightened(r.randf_range(-0.1, 0.1)), 0.9)
		for b in 7:
			k.box(Vector3(x - 0.55, 2.9, -18.0 + b * 2.0), Vector3(0.1, 5.8, 0.1), blue, 0.5, 0.5)
			k.box(Vector3(x + 0.55, 2.9, -18.0 + b * 2.0), Vector3(0.1, 5.8, 0.1), blue, 0.5, 0.5)
		k.collide(Vector3(x, 2.9, -12.0), Vector3(1.3, 5.8, 12.2))
	# crates and a forklift near the door
	for i in 5:
		var cp := Vector3(-8.0 + r.randf() * 5.0, 0, -3.0 - r.randf() * 2.5)
		var s := r.randf_range(0.8, 1.3)
		k.block(cp, Vector3(s, s, s), Color(0.55, 0.42, 0.28), 0.9, 0.0, r.randf() * 0.5)
	k.block(Vector3(6.0, 0, -6.0), Vector3(1.2, 1.2, 2.2), Color(0.9, 0.65, 0.05), 0.5, 0.2)
	k.box(Vector3(6.0, 1.7, -6.3), Vector3(1.1, 0.06, 1.3), Color(0.1, 0.1, 0.1), 0.5)
	for sx: float in [-0.5, 0.5]:
		k.box(Vector3(6.0 + sx, 1.45, -5.7), Vector3(0.05, 0.5, 0.05), Color(0.1, 0.1, 0.1), 0.5, 0.5)
		k.box(Vector3(6.0 + sx * 0.6, 1.1, -7.3), Vector3(0.12, 2.2, 0.12), Color(0.2, 0.2, 0.2), 0.5, 0.5)
		k.box(Vector3(6.0 + sx * 0.6, 0.06, -7.9), Vector3(0.12, 0.05, 1.1), Color(0.3, 0.3, 0.3), 0.4, 0.8)
	# office corner
	k.table(Vector3(9.5, 0, -2.5), 1.6, 0.8, 0.76, Color(0.5, 0.5, 0.52), Color(0.2, 0.2, 0.2))
	k.monitor(Vector3(9.5, 0.76, -2.75), PI, 0.45)
	k.chair(Vector3(9.5, 0, -3.3), PI, Color(0.12, 0.12, 0.13))
	it.spot(Vector3(5.0, 0, -9.0), 0.4, "work", "worker", r.randi())
	if bd.poi == "warehouse":
		it.spot(Vector3(9.5, 0, -3.3), PI, "sit", "worker", r.randi())
	_grid_lights(k, [-5.0, 5.0], [-6.0, -15.0], H, Vector2(1.8, 0.4), COOL, 1.2, 13.0)
	it.cam_dist = 3.4


# ------------------------------------------------------------------ homes
static func _home(it: Interior, k: IKit, r: RandomNumberGenerator, bd: CityData.Building, opts: Dictionary) -> void:
	var owned := bool(opts.get("owned", false))
	var size := 0           # 0 small apartment, 1 condo, 2 penthouse / villa, 3 loft
	match bd.prop_id:
		"prop_northside_condo":
			size = 1
		"prop_beach_penthouse", "prop_palm_villa":
			size = 2
		"prop_harbor_loft":
			size = 3
	if bd.prop_id == "" and bd.kind == K.VILLA:
		size = 2
	var W: float = [9.0, 11.0, 16.0, 14.0][size]
	var Dp: float = [10.0, 11.0, 13.0, 14.0][size]
	var H: float = [2.9, 3.0, 3.6, 4.6][size]
	var floor_l: int = [IL.WOOD, IL.WOOD, IL.MARBLE, IL.CONCRETE][size]
	var wall_l: int = [IL.WALLPAPER_A, IL.PLASTER, IL.PLASTER, IL.BRICK][size]
	var tint: Color = [Color(1, 0.97, 0.92), Color(0.95, 0.96, 0.97), Color(0.98, 0.97, 0.95), Color(0.95, 0.9, 0.86)][size]
	var front := _front(W, H, "home")
	if size == 2:
		front = _front(W, H, "lobby")
		front[0] = [W * 0.5 - 0.5, W * 0.5 + 0.5, 0.0, 2.3, "door"]
	var bd_floor := 0
	if bd.kind in [K.APARTMENT, K.TOWER, K.HOTEL] or bd.prop_id == "prop_beach_penthouse":
		bd_floor = maxi(1, bd.floors - 1) if size == 2 else clampi(bd.floors / 2, 1, 12)
	it.view_height = bd_floor * 3.2
	it.floor_label = (Lang.t("Floor %d") % (bd_floor + 1)) if bd_floor > 0 else ""
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, floor_l, wall_l, IL.CEILING, {0: front}, tint, 0.45 if floor_l == IL.WOOD else 0.2)
	var dark_wood := Color(0.24, 0.16, 0.1)
	var sofa_c: Color = [Color(0.32, 0.36, 0.42), Color(0.55, 0.52, 0.48), Color(0.9, 0.88, 0.84), Color(0.35, 0.22, 0.14)][size]
	# --- living area (front half)
	var lz := -3.4
	k.rug(Vector3(-W * 0.25, 0, lz), 2.8, 2.0)
	k.sofa(Vector3(-W * 0.25, 0, lz + 1.25), 0.0, 2.2, sofa_c)
	it.seat(Vector3(-W * 0.25 - 0.5, 0, lz + 1.2), 0.0, not owned and bd.prop_id == "", r.randi())
	it.seat(Vector3(-W * 0.25 + 0.5, 0, lz + 1.2), 0.0)
	k.table(Vector3(-W * 0.25, 0, lz), 1.1, 0.6, 0.42, dark_wood, dark_wood)
	# TV on a low cabinet facing the sofa
	k.block(Vector3(-W * 0.25, 0, lz - 1.6), Vector3(1.9, 0.5, 0.42), dark_wood, 0.5)
	k.tv(Vector3(-W * 0.25, 1.15, lz - 1.62), N_BACK, 1.3)
	k.plant(Vector3(-W * 0.5 + 0.5, 0, -1.0), 1.0, r.randi())
	# --- dining
	var dx := W * 0.2
	k.table(Vector3(dx, 0, -3.2), 1.4, 0.85, 0.76, Color(0.55, 0.38, 0.22) if size != 2 else Color(0.95, 0.95, 0.94), Color(0.12, 0.12, 0.13))
	for sx: float in [-0.4, 0.4]:
		for sg: float in [-1.0, 1.0]:
			k.chair(Vector3(dx + sx, 0, -3.2 + sg * 0.68), 0.0 if sg > 0.0 else PI, Color(0.2, 0.2, 0.22))
	it.seat(Vector3(dx - 0.4, 0, -2.52), 0.0)
	k.pendant(Vector3(dx, H, -3.2), H - 2.0)
	# --- kitchen along the back-left
	var px := W * 0.5 - 4.6
	var pz := -Dp + 4.4
	var cw := clampf(W - 4.6 - 1.3, 2.0, 3.6)
	var kz := -Dp + 0.32
	var kx := -W * 0.5 + 0.4 + cw * 0.5
	var cab := Color(0.92, 0.92, 0.9) if size != 3 else Color(0.2, 0.22, 0.24)
	k.counter(Vector3(kx, 0, kz), Vector3(cw, 0.88, 0.62), 0.0, cab, Color(0.15, 0.15, 0.16), 0.2)
	k.box(Vector3(kx, 2.05, -Dp + 0.2), Vector3(cw, 0.7, 0.36), cab, 0.4)
	k.box(Vector3(kx - 0.6, 0.92, kz), Vector3(0.55, 0.02, 0.4), Color(0.7, 0.7, 0.72), 0.2, 1.0)
	var fx := -W * 0.5 + 0.4 + cw + 0.45
	k.block(Vector3(fx, 0, -Dp + 0.38), Vector3(0.75, 1.95, 0.7), Color(0.85, 0.86, 0.87), 0.25, 0.6)
	k.light(Vector3(kx, 2.2, kz + 0.8), NEUTRAL, 0.6, 4.5)
	# --- bedroom behind a partition on the back-right
	_partition(k, Vector2(px, -Dp), Vector2(px, pz), H, wall_l, tint, 2.8, 3.8)
	_partition(k, Vector2(px, pz), Vector2(W * 0.5, pz), H, wall_l, tint, -1.0, -1.0)
	var bx := W * 0.5 - 2.3
	var bz := -Dp + 1.15
	k.bed(Vector3(bx, 0, bz + 0.08), 0.0, 1.6, [Color(0.75, 0.78, 0.82), Color(0.85, 0.8, 0.7), Color(0.95, 0.95, 0.95), Color(0.3, 0.35, 0.4)][size])
	for sx: float in [-1.15, 1.15]:
		k.block(Vector3(bx + sx, 0, -Dp + 0.3), Vector3(0.45, 0.5, 0.4), dark_wood, 0.5)
		k.cyl(Vector3(bx + sx, 0.5, -Dp + 0.3), 0.08, 0.3, Color(0.9, 0.85, 0.75), 0.6, 0.0, 10)
	k.light(Vector3(bx, 2.0, bz + 1.0), WARM, 0.55, 4.0)
	k.picture(Vector3(bx, 1.75, -Dp + 0.02), N_BACK, 1.1, 0.7, D.PHOTO_SEA)
	# wardrobe on the partition
	k.block(Vector3(px + 0.36, 0, -Dp + 1.2), Vector3(0.6, 2.1, 1.5), dark_wood, 0.5)
	# pictures in the living room
	k.picture(Vector3(-W * 0.5 + 0.02, 1.7, lz), N_L, 1.0, 0.75, D.PAINT_A if r.randf() < 0.5 else D.PAINT_B)
	k.picture(Vector3(W * 0.5 - 0.02, 1.7, -2.4), N_R, 0.8, 0.6, D.PHOTO_CITY)
	# lights
	k.ceiling_light(Vector3(-W * 0.25, H, lz), Vector2(0.5, 0.5), WARM, 0.8, 6.0, true)
	k.ceiling_light(Vector3(W * 0.2, H, -1.6), Vector2(0.35, 0.35), WARM, 0.5, 5.0, true)
	k.light(Vector3(dx, H - 0.9, -3.2), WARM, 0.6, 4.5)
	if owned:
		it.point(Vector3(bx - 1.3, 0, bz + 0.8), "Sleep  ·  save game", "sleep", 0, "moon", 1.1)["bed"] = [Vector3(bx, 0, bz + 0.08), 0.0]
		it.point(Vector3(px + 1.15, 0, -Dp + 1.2), "Wardrobe", "wardrobe", null, "shirt", 1.0)
		it.point(Vector3(fx, 0, -Dp + 1.3), "Grab a snack", "snack", null, "utensils", 0.9)
	elif bd.prop_id == "":
		# someone's home
		it.spot(Vector3(kx, 0, kz + 0.75), 0.0, "work", "resident", r.randi())
	it.cam_dist = 2.3 if size == 0 else 2.6


## A wall standing in the room (both faces), with an optional doorway [t0, t1] from a.
static func _partition(k: IKit, a: Vector2, b: Vector2, H: float, l: int, tint: Color, t0: float, t1: float) -> void:
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	var th := 0.06
	var L := a.distance_to(b)
	var ops := [] if t0 < 0.0 else [[t0, t1, 0.0, 2.1, "open"]]
	k.wall(a + n * th, b + n * th, 0.0, H, Vector3(n.x, 0, n.y), l, ops, tint, false)
	var ops2 := [] if t0 < 0.0 else [[L - t1, L - t0, 0.0, 2.1, "open"]]
	k.wall(b - n * th, a - n * th, 0.0, H, Vector3(-n.x, 0, -n.y), l, ops2, tint, false)
	var yaw := atan2(-d.y, d.x)
	var spans := [[0.0, L]] if t0 < 0.0 else [[0.0, t0], [t1, L]]
	for sp: Array in spans:
		var m: Vector2 = a + d * ((float(sp[0]) + float(sp[1])) * 0.5)
		k.collide(Vector3(m.x, H * 0.5, m.y), Vector3(float(sp[1]) - float(sp[0]), H, th * 2.0), yaw)
	# top of the doorway / end caps
	k.box(Vector3((a.x + b.x) * 0.5, H - 0.01, (a.y + b.y) * 0.5), Vector3(absf(b.x - a.x) + th * 2.0, 0.02, absf(b.y - a.y) + th * 2.0), tint, 0.9)


# ------------------------------------------------------------------ lobbies
static func _lobby(it: Interior, k: IKit, r: RandomNumberGenerator, bd: CityData.Building) -> void:
	var W := 16.0
	var Dp := 12.0
	var H := 5.0
	var kind := bd.poi
	if kind == "":
		kind = {K.APARTMENT: "apartments", K.TOWER: "office", K.OFFICE: "office", K.HOTEL: "hotel", K.TERMINAL: "airport"}.get(bd.kind, "office")
	var big := kind == "airport"
	if big:
		W = 30.0
		Dp = 20.0
		H = 7.0
	var floor_l := IL.MARBLE
	var wall_l := IL.PLASTER
	var tint := Color(0.96, 0.95, 0.93)
	var accent := Color(0.25, 0.18, 0.12)
	match kind:
		"hospital":
			floor_l = IL.TILES
			tint = Color(0.92, 0.97, 0.97)
			accent = Color(0.1, 0.5, 0.55)
		"police":
			floor_l = IL.TILES
			tint = Color(0.88, 0.9, 0.95)
			accent = Color(0.1, 0.16, 0.32)
		"fire":
			floor_l = IL.CONCRETE
			tint = Color(0.93, 0.9, 0.88)
			accent = Color(0.65, 0.1, 0.08)
		"apartments":
			wall_l = IL.WALLPAPER_B
			tint = Color(0.9, 0.88, 0.85)
		"hotel":
			wall_l = IL.WALLPAPER_B
			accent = Color(0.45, 0.3, 0.12)
	k.room(Rect2(-W * 0.5, -Dp, W, Dp), 0.0, H, floor_l, wall_l, IL.CEILING, {0: _front(W, H, "lobby")}, tint, 0.15 if floor_l == IL.MARBLE else 0.35)
	_exit_sign(k, minf(H, 3.3))
	# reception desk
	var desk := Vector3(0, 0, -Dp + 3.4)
	k.counter(desk, Vector3(4.2, 1.1, 0.9), 0.0, accent, Color(0.92, 0.9, 0.86), 0.15)
	k.monitor(desk + Vector3(0.8, 1.15, -0.15), PI, 0.45)
	it.spot(desk + Vector3(0, 0, -0.8), PI, "idle", "clerk", _clerk_seed(r))
	if kind in ["hospital", "police", "fire"]:
		# backlit sign above the desk: a red cross, or a blue / red service band
		var sc: Color = {"hospital": Color(0.9, 0.08, 0.1), "police": Color(0.15, 0.4, 1.0), "fire": Color(1.0, 0.25, 0.1)}[kind]
		k.box(Vector3(0, 3.1, -Dp + 0.06), Vector3(3.4, 1.0, 0.1), Color(0.96, 0.96, 0.96), 0.4)
		k._emit(sc, 2.2)
		if kind == "hospital":
			k.mb.box(Vector3(0, 3.1, -Dp + 0.12), Vector3(0.7, 0.22, 0.02))
			k.mb.box(Vector3(0, 3.1, -Dp + 0.12), Vector3(0.22, 0.7, 0.02))
		else:
			k.mb.box(Vector3(0, 3.1, -Dp + 0.12), Vector3(3.2, 0.24, 0.02))
		k.light(Vector3(0, 2.6, -Dp + 0.8), sc.lerp(Color.WHITE, 0.6), 0.5, 3.5)
	else:
		k.decor(Vector3(0, 3.0, -Dp + 0.03), N_BACK, 2.4, 1.5, D.PHOTO_CITY, false)
	match kind:
		"hospital":
			it.point(desk + Vector3(0, 0, 1.0), "Treatment  $150", "treat", 150, "heart", 1.5)
		"hotel":
			it.point(desk + Vector3(0, 0, 1.0), "Book a room  $120  ·  sleep & save", "sleep", 120, "hotel", 1.5)
		"airport":
			it.point(desk + Vector3(0, 0, 1.0), "Check-in desk", "info", "All flights out of Solmare are fully booked today.", "plane", 1.5)
		"police":
			it.point(desk + Vector3(0, 0, 1.0), "Front desk", "info", "\"If you have something to report, take a number.\"", "shield", 1.5)
	# elevators on the side walls (not for single-storey public buildings)
	var lift := kind in ["apartments", "office", "hotel", "hospital"] or bd.h > 20.0
	if lift and not big:
		for sx: float in [-1.0, 1.0]:
			var ex := sx * (W * 0.5)
			var nr := N_L if sx < 0.0 else N_R
			for j in 2:
				var ez := -Dp * 0.5 - 1.0 + j * 2.2
				k.elevator_front(Vector3(ex, 0, ez), nr)
			it.point(Vector3(ex - sx * 1.1, 0, -Dp * 0.5 + 0.1), "Elevator", "elevator", null, "layers", 1.3)
	# seating: rows of waiting chairs in public services, sofas elsewhere
	var rows := 3 if big else 1
	if kind in ["hospital", "police", "fire"]:
		rows = 0
		for row in 2:
			for i in 5:
				var cp := Vector3(-W * 0.25 + (i - 2) * 0.62, 0, -3.4 - row * 1.5)
				k.chair(cp, 0.0, accent.lerp(Color(0.2, 0.2, 0.22), 0.3), Color(0.7, 0.71, 0.73))
				it.seat(cp, 0.0, r.randf() < 0.35, r.randi())
	for i in rows:
		var sz := -4.0 - i * 3.5
		k.rug(Vector3(-W * 0.25, 0, sz), 3.6, 2.4)
		k.sofa(Vector3(-W * 0.25 - 1.2, 0, sz), -PI * 0.5, 2.0, Color(0.2, 0.22, 0.25))
		k.sofa(Vector3(-W * 0.25 + 1.2, 0, sz), PI * 0.5, 2.0, Color(0.2, 0.22, 0.25))
		k.table(Vector3(-W * 0.25, 0, sz), 0.8, 1.2, 0.4, Color(0.9, 0.9, 0.88), Color(0.15, 0.15, 0.15))
		it.seat(Vector3(-W * 0.25 - 1.2, 0, sz + 0.45), -PI * 0.5, r.randf() < 0.6, r.randi())
		it.seat(Vector3(-W * 0.25 + 1.2, 0, sz - 0.45), PI * 0.5)
		if big:
			k.sofa(Vector3(W * 0.25, 0, sz), -PI * 0.5, 2.6, Color(0.2, 0.22, 0.25))
			it.seat(Vector3(W * 0.25, 0, sz + 0.5), -PI * 0.5, r.randf() < 0.6, r.randi())
	k.plant(Vector3(-W * 0.5 + 0.9, 0, -1.2), 1.5, r.randi())
	k.plant(Vector3(W * 0.5 - 0.9, 0, -1.2), 1.5, r.randi())
	k.plant(Vector3(W * 0.25, 0, -Dp + 1.0), 1.3, r.randi())
	if kind in ["police", "hospital"]:
		it.spot(Vector3(W * 0.25, 0, -4.5), PI * 0.8, "phone_talk", "customer", r.randi())
	var xs := [-W * 0.3, 0.0, W * 0.3]
	var zs := [-3.5, -Dp + 3.5] if not big else [-4.0, -10.0, -16.0]
	_grid_lights(k, xs, zs, H, Vector2(0.55, 0.55), NEUTRAL if kind != "hospital" else COOL, 1.05, 9.0 if not big else 13.0, true)
	it.cam_dist = 3.2
