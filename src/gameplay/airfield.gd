class_name Airfield
extends Node
## Solmare International's general-aviation apron: helicopters on their pads and light planes
## and a business jet parked by the runway. They are real vehicles (walk up, climb in, fly),
## spawned while the player is near the airport. One taken away leaves its stand empty until the
## apron is next rebuilt (after the player has been far away). Purchased aircraft are delivered
## to the free stands.

const CENTER := Vector3(1770, 0, 880)
const NEAR := 520.0
const FAR := 660.0

# model, x, z, yaw (facing the runway: east)
const STANDS := [
	["vireo", 1726.0, 875.0, -PI * 0.5], ["vireo", 1726.0, 891.0, -PI * 0.5],
	["linnet", 1742.0, 813.0, -PI * 0.5], ["linnet", 1724.0, 813.0, -PI * 0.5],
	["corsa", 1806.0, 949.0, -PI * 0.5],
]
const DELIVERY := [[1750.0, 881.0], [1815.0, 881.0], [1800.0, 813.0], [1735.0, 949.0]]

var stands: Array[Dictionary] = []    # {pos, yaw, model, color, v: Vehicle, taken: bool}
var _active := false
var _queue: Array[int] = []
var _t := 0.0


func _ready() -> void:
	name = "Airfield"


func setup(city: CityData) -> void:
	stands.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7311
	for s: Array in STANDS:
		var id: String = s[0]
		var pal: Array = VehicleSpecs.get_spec(id).get("paints", VehicleSpecs.COLORS)
		var p := Vector3(float(s[1]), city.height_at(float(s[1]), float(s[2])), float(s[2]))
		stands.append({"pos": p, "yaw": float(s[3]), "model": id, "color": pal[rng.randi() % pal.size()], "v": null, "taken": false})


## A free stand on the apron for a delivered aircraft: [position, yaw].
func free_spot() -> Array:
	for d: Array in DELIVERY:
		var p := Vector3(float(d[0]), CityData.BASE_H + 0.2, float(d[1]))
		if Game.vehicles == null or Game.vehicles.near(p, 9.0).is_empty():
			return [p, -PI * 0.5]
	return [Vector3(1760.0, CityData.BASE_H + 0.2, 975.0), -PI * 0.5]


func _process(dt: float) -> void:
	if not _queue.is_empty():
		_spawn(_queue.pop_back())
	_t -= dt
	if _t > 0.0 or Game.player == null or Game.vehicles == null:
		return
	_t = 1.0
	var pp: Vector3 = (Game.player as Node3D).global_position
	if Game.main and Game.main.get("interiors") and Game.main.interiors.current:
		pp = Game.main.interiors.door_pos
	var d := Vector2(pp.x - CENTER.x, pp.z - CENTER.z).length()
	if not _active and d < NEAR:
		_active = true
		_queue.clear()
		for i in stands.size():
			stands[i]["taken"] = false
			if stands[i]["v"] == null:
				_queue.append(i)
	elif _active and d > FAR:
		_active = false
		_queue.clear()
		for s in stands:
			var v: Vehicle = s["v"]
			if v != null and is_instance_valid(v) and v.driver == null and v.global_position.distance_to(s["pos"]) < 3.0:
				v.queue_free()
			elif v != null and is_instance_valid(v):
				v.persistent = false
			s["v"] = null
	if _active:
		for s in stands:
			var v: Vehicle = s["v"]
			if v == null:
				continue
			if not is_instance_valid(v):
				s["v"] = null
				s["taken"] = true
			elif v.driver != null or v.global_position.distance_to(s["pos"]) > 4.0:
				# taken away: an ordinary vehicle now, recycled when left far away
				v.persistent = false
				s["v"] = null
				s["taken"] = true


func _spawn(i: int) -> void:
	var s := stands[i]
	if s["v"] != null or s["taken"] or not _active:
		return
	var v := Game.vehicles.spawn(String(s["model"]), s["pos"], float(s["yaw"]), s["color"])
	v.persistent = true
	s["v"] = v


## Spawns every stand right away (tests, arriving by teleport).
func activate_now() -> void:
	_active = true
	_queue.clear()
	for i in stands.size():
		_spawn(i)


## The parked aircraft nearest to p (tests).
func nearest(p: Vector3, model := "") -> Vehicle:
	var best: Vehicle = null
	var bd := INF
	for s in stands:
		var v: Vehicle = s["v"]
		if v == null or not is_instance_valid(v) or (model != "" and v.vid != model):
			continue
		var d := v.global_position.distance_to(p)
		if d < bd:
			bd = d
			best = v
	return best
