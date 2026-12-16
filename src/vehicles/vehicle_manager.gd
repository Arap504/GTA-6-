class_name VehicleManager
extends Node3D
## Owns every full-physics vehicle in the world: spawning, queries (nearest enterable vehicle,
## area searches), freezing vehicles whose ground collision is not streamed in, and recycling
## abandoned vehicles far from the player. Cheap traffic proxies live in the traffic system and
## are promoted to full vehicles through spawn().

const RECYCLE_DIST := 420.0

var list: Array[Vehicle] = []
var _scan_i := 0


func _ready() -> void:
	Game.vehicles = self


func spawn(id: String, pos: Vector3, yaw: float, paint := Color(-1, 0, 0), paint2 := Color(-1, 0, 0)) -> Vehicle:
	# ambient parked / rail cars standing where this one goes would end up underneath it
	var tr := Game.traffic as Traffic
	if tr != null:
		tr.clear_area(pos, 4.2)
	var v := Vehicle.create(id, paint, paint2)
	add_child(v)
	v.place(pos, yaw)
	list.append(v)
	v.tree_exiting.connect(_on_gone.bind(v))
	if Game.streamer and not Game.streamer.physics_ready_at(pos):
		v.freeze = true
	return v


## Spawn with a full transform (traffic promotion keeps pitch / exact placement).
func spawn_xf(id: String, xf: Transform3D, paint := Color(-1, 0, 0), paint2 := Color(-1, 0, 0)) -> Vehicle:
	var v := Vehicle.create(id, paint, paint2)
	add_child(v)
	v.global_transform = xf
	v.reset_physics_interpolation()
	list.append(v)
	v.tree_exiting.connect(_on_gone.bind(v))
	return v


func _on_gone(v: Vehicle) -> void:
	list.erase(v)


func near(p: Vector3, r: float) -> Array[Vehicle]:
	var out: Array[Vehicle] = []
	var r2 := r * r
	for v in list:
		if v.global_position.distance_squared_to(p) < r2:
			out.append(v)
	return out


## Closest usable vehicle whose body is within `reach` metres of `p` (box distance).
func find_enterable(p: Vector3, reach := 2.4) -> Vehicle:
	var best: Vehicle = null
	var bd := reach
	for v in list:
		if v.wrecked or v.driver != null:
			continue
		if v.global_position.distance_squared_to(p) > pow(v.length() * 0.5 + reach + 2.0, 2.0):
			continue
		var lp := v.global_transform.affine_inverse() * p
		var he := v.model.half_ext
		var q := Vector3(maxf(absf(lp.x) - he.x, 0.0), maxf(absf(lp.y - he.y) - he.y, 0.0), maxf(absf(lp.z) - he.z, 0.0))
		var d := q.length()
		if d < bd:
			bd = d
			best = v
	return best


func _physics_process(_dt: float) -> void:
	if list.is_empty():
		return
	var focus := Vector3.ZERO
	if Game.player:
		focus = (Game.player as Node3D).global_position
	# a few vehicles per tick: freeze where the ground has no collision, recycle far ones
	var n := mini(list.size(), 6)
	for k in n:
		_scan_i = (_scan_i + 1) % list.size()
		var v := list[_scan_i]
		if v.moored:
			if not v.persistent and v.global_position.distance_to(focus) > RECYCLE_DIST:
				v.queue_free()
			continue
		if v.driver != null:
			if v.freeze:
				v.freeze = false
			continue
		var d := v.global_position.distance_to(focus)
		if not v.persistent and d > RECYCLE_DIST:
			v.queue_free()
			continue
		var ok: bool = Game.streamer == null or Game.streamer.physics_ready_at(v.global_position)
		if v.kind == VehicleSpecs.Body.BOAT:
			ok = d < 260.0
		if not ok and not v.freeze:
			v.freeze = true
		elif ok and v.freeze:
			v.freeze = false
			v.sleeping = false
