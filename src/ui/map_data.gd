class_name MapData
extends Node
## The 2D map of Solmare Bay, rendered once after the city is generated: a 2048 px texture over the
## 6144 m world (north = -z = up) with sea, beaches, hill shading, blocks, roads and building
## footprints. Shared by the minimap and the full-screen map, together with the list of places.

signal built

const SIZE := 2048
const WORLD := 6144.0
const PX := SIZE / WORLD           # texture pixels per metre

const C_SIDEWALK := Color(0.215, 0.225, 0.245)
const C_LOT := Color(0.18, 0.19, 0.205)
const C_PARK := Color(0.13, 0.235, 0.15)
const C_PLAZA := Color(0.25, 0.25, 0.26)
const C_PARKING := Color(0.2, 0.205, 0.22)
const C_BUILDING := Color(0.27, 0.28, 0.31)
const C_TALL := Color(0.31, 0.32, 0.36)
const C_SHADOW := Color(0.05, 0.06, 0.08, 0.55)
const ROAD_COL := [Color(0.38, 0.4, 0.44), Color(0.46, 0.48, 0.52), Color(0.56, 0.58, 0.62), Color(0.8, 0.62, 0.32),
	Color(0.47, 0.47, 0.5), Color(0.35, 0.36, 0.39), Color(0.5, 0.5, 0.55, 0.55), Color(0.62, 0.64, 0.68)]

## Map categories: [name, icon, colour]
const CATS := {
	"home": ["Home", "house", Color(0.45, 0.92, 0.55)],
	"property": ["Property for sale", "key-round", Color(1.0, 0.8, 0.35)],
	"food": ["Food", "utensils", Color(1.0, 0.62, 0.3)],
	"cafe": ["Café", "coffee", Color(0.95, 0.7, 0.45)],
	"shop": ["Shop", "shopping-bag", Color(0.9, 0.5, 0.9)],
	"clothing": ["Clothing", "shirt", Color(1.0, 0.45, 0.7)],
	"barber": ["Barber", "scissors", Color(0.85, 0.6, 1.0)],
	"gym": ["Gym", "activity", Color(0.55, 0.9, 0.6)],
	"pharmacy": ["Pharmacy", "cross", Color(0.4, 0.95, 0.6)],
	"hospital": ["Hospital", "hospital", Color(1.0, 0.36, 0.36)],
	"police": ["Police", "shield", Color(0.4, 0.62, 1.0)],
	"fire": ["Fire station", "siren", Color(1.0, 0.45, 0.25)],
	"bank": ["Bank", "landmark", Color(0.45, 0.92, 0.55)],
	"atm": ["ATM", "dollar-sign", Color(0.45, 0.92, 0.55)],
	"gas": ["Gas station", "fuel", Color(1.0, 0.85, 0.3)],
	"dealer": ["Car dealer", "car", Color(0.36, 0.78, 1.0)],
	"modshop": ["Auto Mods", "wrench", Color(1.0, 0.6, 0.25)],
	"garage": ["Garage", "warehouse", Color(0.7, 0.75, 0.82)],
	"club": ["Night club", "music", Color(0.75, 0.45, 1.0)],
	"hotel": ["Hotel", "hotel", Color(0.6, 0.8, 1.0)],
	"airport": ["Airport", "plane", Color(0.75, 0.85, 1.0)],
	"marina": ["Marina", "ship", Color(0.4, 0.85, 1.0)],
	"office": ["Kessler Tower", "building-2", Color(0.8, 0.82, 0.9)],
	"warehouse": ["Pier 9", "briefcase", Color(0.75, 0.75, 0.75)],
	"business": ["Business", "briefcase", Color(1.0, 0.8, 0.35)],
}

const GRID_C := 64.0               # cell size of the road segment index (m)

var tex: Texture2D
## {pos: Vector3 (door), name, cat, bid, prop_id}
var places: Array[Dictionary] = []
var city: CityData
var edge_len := PackedFloat32Array()
## [name, position] of each district, for the map labels
var district_labels: Array = []
var _seg_grid := {}                # Vector2i -> Array of (edge << 10 | segment)


static func to_px(p: Vector3) -> Vector2:
	return Vector2((p.x + WORLD * 0.5) * PX, (p.z + WORLD * 0.5) * PX)


static func to_world(px: Vector2) -> Vector3:
	return Vector3(px.x / PX - WORLD * 0.5, 0.0, px.y / PX - WORLD * 0.5)


static func cat_icon(cat: String) -> String:
	return String(CATS.get(cat, ["", "map-pin", Color.WHITE])[1])


static func cat_color(cat: String) -> Color:
	return CATS.get(cat, ["", "map-pin", Color.WHITE])[2]


static func cat_name(cat: String) -> String:
	return Lang.t(String(CATS.get(cat, ["Place", "map-pin", Color.WHITE])[0]))


func build(p_city: CityData) -> void:
	city = p_city
	_build_places()
	_index_roads()
	_find_district_labels()
	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	add_child(vp)
	var base := ColorRect.new()
	base.size = Vector2(SIZE, SIZE)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/shaders/map_base.gdshader")
	var hm_img := Image.create_from_data(CityData.HM_N, CityData.HM_N, false, Image.FORMAT_RF, city.hm.to_byte_array())
	hm_img.convert(Image.FORMAT_RH)
	mat.set_shader_parameter("hm", ImageTexture.create_from_image(hm_img))
	mat.set_shader_parameter("cells", float(CityData.HM_N - 1))
	mat.set_shader_parameter("cell_m", CityData.CELL)
	var u0 := to_px(Vector3(city.urban_x0, 0, city.urban_z0)) / SIZE
	var u1 := to_px(Vector3(city.urban_x1, 0, city.urban_z1)) / SIZE
	mat.set_shader_parameter("urban_rect", Vector4(u0.x, u0.y, u1.x, u1.y))
	mat.set_shader_parameter("beach_v", (city.urban_z1 + 8.0 + WORLD * 0.5) / WORLD)
	mat.set_shader_parameter("beach_v2", (980.0 + WORLD * 0.5) / WORLD)
	mat.set_shader_parameter("beach_u", (CityData.QUAY_X + WORLD * 0.5) / WORLD)
	base.material = mat
	vp.add_child(base)
	var d := _Painter.new()
	d.city = city
	vp.add_child(d)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	img.convert(Image.FORMAT_RGB8)
	img.generate_mipmaps()
	img.convert(Image.FORMAT_RGB565)
	tex = ImageTexture.create_from_image(img)
	built.emit()


## Places of interest by category, nearest first from p (cat "" = every category).
func nearest(cat: String, p: Vector3, n := 1) -> Array[Dictionary]:
	var arr: Array[Dictionary] = []
	for pl in places:
		if cat == "" or pl["cat"] == cat:
			arr.append(pl)
	arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["pos"] as Vector3).distance_squared_to(p) < (b["pos"] as Vector3).distance_squared_to(p))
	return arr.slice(0, n)


# ------------------------------------------------------------------ road queries
static func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor((x + WORLD * 0.5) / GRID_C)), int(floor((z + WORLD * 0.5) / GRID_C)))


func _index_roads() -> void:
	var ne := city.edge_pts.size()
	edge_len.resize(ne)
	_seg_grid.clear()
	for e in ne:
		var P: PackedVector3Array = city.edge_pts[e]
		var L := 0.0
		for i in P.size() - 1:
			var a := P[i]
			var b := P[i + 1]
			L += Vector2(b.x - a.x, b.z - a.z).length()
			var c0 := _cell(minf(a.x, b.x) - 6.0, minf(a.z, b.z) - 6.0)
			var c1 := _cell(maxf(a.x, b.x) + 6.0, maxf(a.z, b.z) + 6.0)
			for cx in range(c0.x, c1.x + 1):
				for cz in range(c0.y, c1.y + 1):
					var k := Vector2i(cx, cz)
					var l: Array = _seg_grid.get(k, [])
					if l.is_empty():
						_seg_grid[k] = l
					l.append((e << 10) | i)
		edge_len[e] = L


## The road centreline point nearest to p: [edge, segment, t, distance, arc length along the
## edge, point]. edge is -1 when no road lies within max_d.
func nearest_edge(p: Vector3, max_d := 150.0) -> Array:
	var best: Array = [-1, 0, 0.0, max_d, 0.0, p]
	var c0 := _cell(p.x - max_d, p.z - max_d)
	var c1 := _cell(p.x + max_d, p.z + max_d)
	var q := Vector2(p.x, p.z)
	for cx in range(c0.x, c1.x + 1):
		for cz in range(c0.y, c1.y + 1):
			for code: int in _seg_grid.get(Vector2i(cx, cz), []):
				var e := code >> 10
				var i := code & 1023
				var P: PackedVector3Array = city.edge_pts[e]
				var a := Vector2(P[i].x, P[i].z)
				var ab := Vector2(P[i + 1].x, P[i + 1].z) - a
				var l2 := ab.length_squared()
				var t := 0.0 if l2 < 0.0001 else clampf((q - a).dot(ab) / l2, 0.0, 1.0)
				var d := (a + ab * t).distance_to(q)
				if d < float(best[3]):
					best = [e, i, t, d, 0.0, p]
	var be: int = best[0]
	if be >= 0:
		var P2: PackedVector3Array = city.edge_pts[be]
		var s := 0.0
		var bi: int = best[1]
		for k in bi:
			s += Vector2(P2[k + 1].x - P2[k].x, P2[k + 1].z - P2[k].z).length()
		s += Vector2(P2[bi + 1].x - P2[bi].x, P2[bi + 1].z - P2[bi].z).length() * float(best[2])
		best[4] = s
		best[5] = P2[bi].lerp(P2[bi + 1], float(best[2]))
	return best


## Name of the street at p ("" away from roads).
func street_at(p: Vector3, max_d := 40.0) -> String:
	var r := nearest_edge(p, max_d)
	return "" if int(r[0]) < 0 else city.edge_name[int(r[0])]


func district_name(p: Vector3) -> String:
	return Lang.t(CityStyle.DISTRICT_NAMES[city.district_at(p.x, p.z)])


## Upper-case district name: Turkish rules only for translated names (English names keep "i" → "I").
func district_upper(p: Vector3) -> String:
	var en: String = CityStyle.DISTRICT_NAMES[city.district_at(p.x, p.z)]
	var t := Lang.t(en)
	return Lang.upper(t) if t != en else en.to_upper()


func _find_district_labels() -> void:
	var sum := {}
	for bd in city.buildings:
		var d := city.district_at(bd.cx, bd.cz)
		var acc: Vector3 = sum.get(d, Vector3.ZERO)
		sum[d] = acc + Vector3(bd.cx, 1.0, bd.cz)
	district_labels.clear()
	for d: int in sum:
		var a: Vector3 = sum[d]
		if a.y < 4.0 or d == CityStyle.D.OCEAN:
			continue
		district_labels.append([CityStyle.DISTRICT_NAMES[d], Vector3(a.x / a.y, 0.0, a.z / a.y)])


func _build_places() -> void:
	places.clear()
	for p: Dictionary in city.pois:
		var type := String(p["type"])
		var name := String(p.get("name", ""))
		var cat := type
		match type:
			"restaurant":
				cat = "food"
			"cafe":
				cat = "cafe"
			"shop":
				cat = {"Farmacia Solmare": "pharmacy", "Iron Gym": "gym", "Barber": "barber", "Volt Electronics": "shop",
					"Palm Books": "shop", "Flores Marisol": "shop", "QuickStop 24/7": "shop"}.get(name, "shop")
			"property":
				cat = "business" if String(p.get("prop_id", "")) == "prop_marina_cafe" else "property"
		places.append({"pos": p["pos"], "name": name, "cat": cat, "bid": int(p.get("building", -1)),
			"prop_id": String(p.get("prop_id", ""))})


## Draws the vector layer (blocks, paved areas, roads, buildings) into the map viewport.
class _Painter:
	extends Node2D
	var city: CityData

	func _px(x: float, z: float) -> Vector2:
		return Vector2((x + WORLD * 0.5) * PX, (z + WORLD * 0.5) * PX)

	func _rect(x0: float, z0: float, x1: float, z1: float, c: Color) -> void:
		var a := _px(x0, z0)
		var b := _px(x1, z1)
		draw_rect(Rect2(a, b - a), c)

	func _draw() -> void:
		# city blocks: sidewalk ring and the lot by use
		for b: CityData.Block in city.blocks:
			_rect(b.ox0, b.oz0, b.ox1, b.oz1, C_SIDEWALK)
			var c := C_LOT
			match b.kind:
				1:
					c = C_PARK
				2:
					c = C_PLAZA
				3:
					c = C_PARKING
				4:
					c = C_PARK.lerp(C_LOT, 0.4)
			_rect(b.x0, b.z0, b.x1, b.z1, c)
		# harbour apron, boardwalk, airport
		_rect(city.urban_x1, city.urban_z0, CityData.QUAY_X, 640.0, C_PLAZA.darkened(0.1))
		_rect(-1200.0, city.urban_z1, 1120.0, city.urban_z1 + 8.0, Color(0.36, 0.3, 0.22))
		_rect(1712.0, 800.0, 1840.0, 960.0, C_PLAZA)
		_rect(1840.0, 600.0, 1888.0, 1304.0, Color(0.23, 0.235, 0.25))
		for k in 22:
			var z := 620.0 + k * 31.0
			_rect(1859.0, z, 1861.0, z + 16.0, Color(0.85, 0.85, 0.85))
		_rect(1568.0, 816.0, 1608.0, 944.0, C_PARKING)
		# roads: dark casing first, then the surfaces, junction plates on top
		var ne := city.edge_pts.size()
		for pass_i in 2:
			for e in ne:
				var cls: int = city.edge_cls[e]
				var P: PackedVector3Array = city.edge_pts[e]
				if P.size() < 2:
					continue
				var w := CityStyle.road_half_width(cls) * 2.0 * PX
				var pts := PackedVector2Array()
				for q in P:
					pts.append(_px(q.x, q.z))
				if pass_i == 0:
					if cls != CityStyle.RC.TUNNEL:
						draw_polyline(pts, Color(0.06, 0.07, 0.09, 0.9), w + 2.5, true)
				elif cls == CityStyle.RC.TUNNEL:
					_dashed(pts, ROAD_COL[cls], w)
				else:
					draw_polyline(pts, ROAD_COL[cls], w, true)
		for n in city.node_pos.size():
			var r := 0.0
			var top := 0
			for e: int in city.node_edges[n]:
				var cls2: int = city.edge_cls[e]
				if cls2 == CityStyle.RC.TUNNEL:
					continue
				r = maxf(r, CityStyle.road_half_width(cls2))
				top = maxi(top, cls2 if cls2 <= CityStyle.RC.BOULEVARD else 0)
			if r > 0.0 and city.node_edges[n].size() > 1:
				var p := city.node_pos[n]
				draw_circle(_px(p.x, p.z), r * PX * 1.02, ROAD_COL[top])
		# buildings with a soft drop shadow
		for bd in city.buildings:
			var hx := bd.sx * 0.5
			var hz := bd.sz * 0.5
			var bs := Basis(Vector3.UP, bd.yaw)
			var poly := PackedVector2Array()
			for c2: Vector2 in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
				var q := bs * Vector3(c2.x, 0, c2.y)
				poly.append(_px(bd.cx + q.x, bd.cz + q.z))
			var off := Vector2(1.0, 1.0) * clampf(bd.h / 40.0, 0.6, 3.0)
			var sh := PackedVector2Array()
			for v in poly:
				sh.append(v + off)
			draw_colored_polygon(sh, C_SHADOW)
			var col := C_TALL if bd.h > 45.0 else C_BUILDING
			if bd.poi in ["hospital", "police", "fire"]:
				col = col.lerp(Color(0.42, 0.36, 0.36), 0.35)
			draw_colored_polygon(poly, col)

	func _dashed(pts: PackedVector2Array, c: Color, w: float) -> void:
		var on := true
		var acc := 0.0
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var L := a.distance_to(b)
			var t := 0.0
			while t < L:
				var step := minf(6.0 - acc, L - t)
				if on:
					draw_line(a.lerp(b, t / L), a.lerp(b, (t + step) / L), c, w)
				t += step
				acc += step
				if acc >= 6.0:
					acc = 0.0
					on = not on
