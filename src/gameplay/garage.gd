class_name Garage
extends Node
## The player's vehicles: records in Game.owned_vehicles ({model, color, color2, plate, mods,
## where: "street" | "garage" | "impound", pos, yaw, health}), the nodes standing in the world
## for them (spawned near the player, despawned far away, so they are never lost), purchases,
## garage storage and modifications.

const NEAR := 170.0
const FAR := 260.0

var nodes := {}               # plate -> Vehicle
var _t := 0.0
var _wreck_t := {}            # plate -> seconds since wrecked


func _ready() -> void:
	name = "Garage"


static func new_plate() -> String:
	var letters := "ABCDEFGHJKLMNPRSTUVWXYZ"
	return "SB %d%s%s%d" % [randi_range(100, 999), letters[randi() % letters.length()], letters[randi() % letters.length()], randi_range(0, 9)]


func record(plate: String) -> Dictionary:
	for r: Dictionary in Game.owned_vehicles:
		if r.get("plate", "") == plate:
			return r
	return {}


func record_for(v: Vehicle) -> Dictionary:
	if v == null or v.plate == "":
		return {}
	return record(v.plate)


## Adds a vehicle to the player's collection standing at pos (a delivery or the starting car).
func add_vehicle(model: String, color: Color, pos: Vector3, yaw: float, color2 := Color(-1, 0, 0)) -> Dictionary:
	var rec := {"model": model, "color": color, "color2": color2, "plate": new_plate(), "mods": {},
		"where": "street", "pos": pos, "yaw": yaw, "health": 1000.0}
	Game.owned_vehicles.append(rec)
	return rec


func spawn(rec: Dictionary, pos: Vector3, yaw: float) -> Vehicle:
	var c2: Color = rec.get("color2", Color(-1, 0, 0))
	var v := Game.vehicles.spawn(String(rec["model"]), pos, yaw, rec["color"], c2)
	v.persistent = true
	v.owned = true
	v.plate = String(rec["plate"])
	v.health = float(rec.get("health", 1000.0))
	apply_mods(v, rec.get("mods", {}))
	rec["where"] = "street"
	rec["pos"] = pos
	rec["yaw"] = yaw
	nodes[v.plate] = v
	return v


## Remembers where a vehicle is and removes its node (garage storage, far away).
func park(v: Vehicle, where := "street") -> void:
	var rec := record_for(v)
	if rec.is_empty():
		return
	rec["where"] = where
	rec["pos"] = v.global_position
	rec["yaw"] = v.global_rotation.y
	rec["health"] = v.health
	nodes.erase(v.plate)
	v.queue_free()


func sync_all() -> void:
	for plate: String in nodes:
		var v: Vehicle = nodes[plate]
		if is_instance_valid(v):
			var rec := record(plate)
			rec["pos"] = v.global_position
			rec["yaw"] = v.global_rotation.y
			rec["health"] = v.health


func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or Game.player == null or Game.vehicles == null:
		return
	_t = 1.0
	var pp: Vector3 = (Game.player as Node3D).global_position
	if Game.main and Game.main.get("interiors") and Game.main.interiors.current:
		pp = Game.main.interiors.door_pos
	for rec: Dictionary in Game.owned_vehicles:
		var plate: String = rec["plate"]
		var v: Vehicle = nodes.get(plate)
		if v != null and not is_instance_valid(v):
			nodes.erase(plate)
			v = null
		if v != null:
			rec["pos"] = v.global_position
			rec["yaw"] = v.global_rotation.y
			rec["health"] = v.health
			if v.wrecked:
				_wreck_t[plate] = float(_wreck_t.get(plate, 0.0)) + 1.0
				if _wreck_t[plate] > 25.0 and v.driver == null:
					_wreck_t.erase(plate)
					rec["where"] = "impound"
					rec["health"] = 1000.0
					nodes.erase(plate)
					v.queue_free()
					Game.notify.emit(tr("Your %s was towed to Navarro Motors") % String(v.spec.get("name", "vehicle")), "truck")
				continue
			var d := Vector2(v.global_position.x - pp.x, v.global_position.z - pp.z).length()
			if d > FAR and v.driver == null and not (Game.main and Game.main.get("interiors") and Game.main.interiors.holds(v)):
				park(v)
			continue
		if String(rec.get("where", "street")) != "street":
			continue
		var p: Vector3 = rec.get("pos", Vector3.ZERO)
		if Vector2(p.x - pp.x, p.z - pp.z).length() > NEAR:
			continue
		if Game.streamer and not Game.streamer.physics_ready_at(p):
			continue
		var yaw := float(rec.get("yaw", 0.0))
		if not Game.vehicles.near(p, 3.6).is_empty():
			# another car stands where this one was left: the nearest free kerb spot instead
			var alt: Array = Game.main.curb_spots(p, 1, 7.2) if Game.main else []
			if alt.is_empty():
				continue
			p = alt[0][0]
			yaw = alt[0][1]
		# put it back on the ground where it was left
		var space := get_viewport().world_3d.direct_space_state
		var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 6, 0), p - Vector3(0, 12, 0), 1)
		var hit := space.intersect_ray(q)
		if hit:
			spawn(rec, hit["position"] + Vector3(0, 0.25, 0), yaw)


# ------------------------------------------------------------------ modifications
static func apply_mods(v: Vehicle, mods: Dictionary) -> void:
	var s := v.spec
	var eng := int(mods.get("engine", 0))
	v._power = float(s["power"]) * 1000.0 * (1.0 + [0.0, 0.08, 0.16, 0.25][clampi(eng, 0, 3)])
	v._torque = float(s["torque"]) * (1.0 + [0.0, 0.06, 0.12, 0.2][clampi(eng, 0, 3)])
	var br := int(mods.get("brakes", 0))
	v._brake_max = v.mass * 9.81 * 1.05 * float(s["brake"]) * (1.0 + 0.12 * br)
	var ti := int(mods.get("tires", 0))
	v._grip = float(s["grip"]) * (1.0 + 0.05 * ti)
	v.armor_k = 1.0 - 0.2 * clampi(int(mods.get("armor", 0)), 0, 3)
	if mods.has("paint"):
		v.set_paint(mods["paint"], mods.get("paint2", Color(-1, 0, 0)))
	if mods.has("rims") or mods.has("rim_col"):
		set_rims(v, int(mods.get("rims", -1)), mods.get("rim_col", Color(-1, 0, 0)))


static var _rim_cache := {}

## Swaps the wheel meshes for another rim style / colour (cars only).
static func set_rims(v: Vehicle, style: int, col: Color) -> void:
	if v.kind != VehicleSpecs.Body.CAR:
		return
	var s := v.spec
	var cls: String = s["class"]
	if style < 0:
		style = int(s["rims"]) if not (cls in ["Sports", "Super"]) else (1 if s["id"] == "velo" else 3)
	var key := "%s|%d|%s" % [s["id"], style, col.to_html() if col.r >= 0.0 else "stock"]
	var mesh: ArrayMesh = _rim_cache.get(key)
	if mesh == null:
		var tw: float = s["tw"]
		var sidewall := tw * (0.4 if cls in ["Sports", "Super"] else (0.62 if cls in ["SUV", "Pickup"] else 0.52))
		mesh = VehicleMesh.wheel_mesh(float(s["wr"]), tw, sidewall, style)
		var mat: ShaderMaterial = v.model.mat_body
		if col.r >= 0.0:
			mat = v.model.mat_body.duplicate() as ShaderMaterial
			mat.set_shader_parameter("rim_col", col)
		for si in mesh.get_surface_count():
			mesh.surface_set_material(si, mat)
		_rim_cache[key] = mesh
	for w in v.wheels:
		if w.mesh:
			w.mesh.mesh = mesh
