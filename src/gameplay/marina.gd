class_name Marina
extends Node
## Solmare Marina: the boats moored along the finger piers. They are real vehicles (walk up to
## one on the pier and take the helm), spawned while the player is near the marina and tied up on
## their berths, riding the swell kinematically (Vehicle.moor). A boat taken out leaves its berth
## empty until the marina is next rebuilt (after the player has been far away). The pier head is
## the visitor berth: purchased boats are delivered there.

const CENTER := Vector3(880, 0, 925)
const NEAR := 430.0
const FAR := 560.0
const WALK_X := 880.0
const WALK_HALF := 2.0
const FINGER_HALF := 0.8
const VISITOR := Vector3(880, 0, 999)

const MODELS := {"yacht": [15.9, 4.5, 1.25], "cruiser": [12.6, 3.85, 1.05], "marlin": [7.8, 2.55, 0.65], "jetski": [3.3, 1.18, 0.3]}   # L, beam, draft

var berths: Array[Dictionary] = []    # {pos, yaw, model, color, v: Vehicle, taken: bool}
var _active := false
var _queue: Array[int] = []
var _t := 0.0


func _ready() -> void:
	name = "Marina"


func setup(city: CityData) -> void:
	berths.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var zm := 870.0
	while zm < 990.0:
		for sd: float in [-1.0, 1.0]:
			for side: float in [-1.0, 1.0]:
				var depth := -city.height_at(WALK_X + sd * 9.0, zm + side * 4.0)
				var pick := ""
				var r := rng.randf()
				if depth > 4.6:
					pick = "yacht" if r < 0.55 else ("cruiser" if r < 0.85 else "")
				elif depth > 2.8:
					pick = "cruiser" if r < 0.45 else ("marlin" if r < 0.8 else "")
				elif depth > 1.5:
					pick = "marlin" if r < 0.45 else "jetski"
				elif depth > 0.7:
					pick = "jetski"
				if pick == "":
					continue
				var dim: Array = MODELS[pick]
				var L: float = dim[0]
				var beam: float = dim[1]
				var x := WALK_X + sd * (WALK_HALF + 0.8 + L * 0.5)
				var z := zm + side * (FINGER_HALF + 0.45 + beam * 0.5)
				var ok := true
				for f: float in [-0.42, 0.0, 0.42]:
					if city.height_at(x + sd * f * L, z) > -(float(dim[2]) + 0.3):
						ok = false
				if not ok:
					continue
				var sp := VehicleSpecs.get_spec(pick)
				var pal: Array = sp.get("paints", VehicleSpecs.COLORS)
				var col: Color = pal[rng.randi() % pal.size()]
				# where to stand on the finger pier to board it (tests)
				var stand := Vector3(x - sd * 0.5, 1.15, zm + side * 0.45)
				berths.append({"pos": Vector3(x, 0, z), "yaw": -PI * 0.5 * sd, "model": pick, "color": col, "v": null,
					"taken": false, "stand": stand})
		zm += 16.0


## A clear spot at the pier head for a delivered boat: transform on the water (bow out to sea).
func free_spot(model: String) -> Transform3D:
	var dim: Array = MODELS.get(model, [8.0, 2.6, 0.7])
	var L: float = dim[0]
	for k in 7:
		var dx := [0.0, -11.0, 11.0, -22.0, 22.0, -33.0, 33.0][k] as float
		var p := VISITOR + Vector3(dx, 0, L * 0.5 - 3.0)
		var busy := false
		if Game.vehicles:
			for v: Vehicle in Game.vehicles.near(p, L * 0.5 + 6.0):
				busy = true
		if not busy:
			return Transform3D(Basis(Vector3.UP, PI), p)
	return Transform3D(Basis(Vector3.UP, PI), VISITOR + Vector3(0, 0, 30))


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
		for i in berths.size():
			berths[i]["taken"] = false
			if berths[i]["v"] == null:
				_queue.append(i)
	elif _active and d > FAR:
		_active = false
		_queue.clear()
		for b in berths:
			var v: Vehicle = b["v"]
			if v != null and is_instance_valid(v) and v.driver == null:
				v.queue_free()
			b["v"] = null
	if _active:
		for b in berths:
			var v: Vehicle = b["v"]
			if v == null:
				continue
			if not is_instance_valid(v):
				b["v"] = null
				b["taken"] = true
			elif v.driver != null or not v.moored or v.berth.origin.distance_to(b["pos"]) > 2.0:
				# taken out: it is an ordinary boat now, recycled when left far away
				v.persistent = false
				b["v"] = null
				b["taken"] = true


func _spawn(i: int) -> void:
	var b := berths[i]
	if b["v"] != null or b["taken"] or not _active:
		return
	var v := Game.vehicles.spawn(String(b["model"]), b["pos"], float(b["yaw"]), b["color"])
	v.persistent = true
	v.moor(Transform3D(Basis(Vector3.UP, float(b["yaw"])), b["pos"]))
	b["v"] = v


## Spawns every berth boat right away (tests, arriving at the marina by teleport).
func activate_now() -> void:
	_active = true
	_queue.clear()
	for i in berths.size():
		_spawn(i)


## The berth boat nearest to p (tests).
func nearest(p: Vector3, model := "") -> Dictionary:
	var best := {}
	var bd := INF
	for b in berths:
		var v: Vehicle = b["v"]
		if v == null or not is_instance_valid(v) or (model != "" and v.vid != model):
			continue
		var d := v.global_position.distance_to(p)
		if d < bd:
			bd = d
			best = b
	return best
