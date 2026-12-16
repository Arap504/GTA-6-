class_name Jobs
extends Node
## Side jobs started from the phone's Jobs app: taxi fares (pick up a waiting passenger, drive
## them across town) and courier runs (collect a parcel at a shop, deliver it before the clock
## runs out). One job at a time; the GPS guides each leg and the HUD objective shows the task.
## Also the robberies: emptying a shop till or breaking into an ATM pays cash and calls the police.

enum Kind { NONE, TAXI, COURIER }
enum Leg { PICKUP, DROPOFF }

var main: Node
var kind := Kind.NONE
var leg := Leg.PICKUP
var pickup := Vector3.ZERO
var dropoff := Vector3.ZERO
var pay := 0
var timer := 0.0            # courier time left (s)
var _fare_t := 0.0          # time spent on the current fare
var _away_t := 0.0          # time out of a vehicle during a taxi job
var _pass: CharModel = null
var _next_t := -1.0
var _rng := RandomNumberGenerator.new()


func setup(p_main: Node) -> void:
	main = p_main
	name = "Jobs"
	_rng.randomize()


func list() -> Array:
	return [
		{"name": "Taxi driver", "desc": "Pick up passengers and drive them across town. Needs a car.", "icon": "car", "pay": 120, "start": start_taxi},
		{"name": "Courier", "desc": "Collect parcels and deliver them before time runs out.", "icon": "truck", "pay": 160, "start": start_courier},
	]


func active() -> bool:
	return kind != Kind.NONE


# ------------------------------------------------------------------ places
func _walk_near(from: Vector3, dmin: float, dmax: float) -> Vector3:
	var g: RoadGraph = Game.traffic.get("graph") if Game.traffic != null else null
	for _i in 40:
		var a := _rng.randf() * TAU
		var d := _rng.randf_range(dmin, dmax)
		var q := from + Vector3(cos(a) * d, 0, sin(a) * d)
		if Game.city.land_sdf(q.x, q.z) < 20.0:
			continue
		if g != null:
			var w := g.nearest_walk(q, 120.0)
			if w >= 0:
				return g.w_pos[w]
	return from + Vector3(dmin, 0, 0)


func _shop_near(from: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var bd := 1e12
	for t: String in ["shop", "cafe", "gas", "warehouse"]:
		for poi: Dictionary in Game.city.poi_list(t):
			var b: CityData.Building = Game.city.buildings[int(poi["building"])]
			var d := b.door.distance_squared_to(from) * _rng.randf_range(0.6, 1.4)
			if d < bd and d > 3600.0:
				bd = d
				best = b.door + b.door_dir * 2.0
	return best if bd < 1e12 else _walk_near(from, 200.0, 500.0)


# ------------------------------------------------------------------ start / end
func start_taxi() -> void:
	var pl: Player = Game.player
	if pl == null or pl.vehicle == null or pl.vehicle.is_aircraft() or pl.vehicle.kind in [VehicleSpecs.Body.BOAT, VehicleSpecs.Body.BIKE]:
		main.hud.toast("Get in a car to drive a taxi", "car")
		return
	_begin(Kind.TAXI)
	_new_fare()


func start_courier() -> void:
	_begin(Kind.COURIER)
	_new_parcel()


func _begin(k: int) -> void:
	cancel(false)
	kind = k
	main.hud.toast("Job started  ·  open the phone to stop", "flag")


func cancel(say := true) -> void:
	if kind == Kind.NONE:
		return
	kind = Kind.NONE
	_next_t = -1.0
	_free_passenger()
	main.gps.clear()
	main.hud.objective("")
	if say:
		main.hud.toast("Job ended", "flag")


func _free_passenger() -> void:
	if _pass != null and is_instance_valid(_pass):
		_pass.queue_free()
	_pass = null


func _new_fare() -> void:
	var p := (Game.player as Node3D).global_position
	pickup = _walk_near(p, 220.0, 650.0)
	leg = Leg.PICKUP
	_free_passenger()
	_pass = CharModel.new()
	main.add_child(_pass)
	_pass.setup(CharModel.random_look(_rng.randi()))
	_pass.global_position = pickup
	_pass.play("idle")
	main.gps.set_target(pickup, tr("Passenger"), "job")
	main.hud.objective(tr("Pick up the passenger"))


func _new_parcel() -> void:
	var p := (Game.player as Node3D).global_position
	pickup = _shop_near(p)
	leg = Leg.PICKUP
	main.gps.set_target(pickup, tr("Parcel"), "job")
	main.hud.objective(tr("Collect the parcel"))


# ------------------------------------------------------------------ tick
func _process(dt: float) -> void:
	if kind == Kind.NONE or main == null or main.hud == null:
		return
	var pl: Player = Game.player
	if pl == null:
		return
	if _next_t > 0.0:
		_next_t -= dt
		if _next_t <= 0.0:
			_next_t = -1.0
			if kind == Kind.TAXI:
				_new_fare()
			else:
				_new_parcel()
		return
	if Game.wanted >= 2:
		cancel(false)
		main.hud.toast("Job lost  ·  the police are after you", "circle-alert")
		return
	var p := pl.global_position
	var v := pl.vehicle
	var slow := v == null or v.speed_kmh() < 10.0
	_fare_t += dt
	if kind == Kind.TAXI:
		if v == null:
			_away_t += dt
			if _away_t > 25.0:
				cancel(false)
				main.hud.toast("Job lost  ·  you left the taxi", "circle-alert")
			return
		_away_t = 0.0
		if leg == Leg.PICKUP:
			if _pass != null:
				_pass.look_at(Vector3(p.x, _pass.global_position.y, p.z), Vector3.UP, true)
			if _flat(p, pickup) < 12.0 and slow:
				_free_passenger()
				dropoff = _walk_near(pickup, 700.0, 1800.0)
				pay = 25 + int(_flat(pickup, dropoff) / 1000.0 * 60.0)
				timer = _flat(pickup, dropoff) / 10.0 + 40.0
				_fare_t = 0.0
				leg = Leg.DROPOFF
				main.gps.set_target(dropoff, tr("Drop-off"), "job")
				main.hud.toast("Passenger on board", "user")
		else:
			main.hud.objective(tr("Drive the passenger  ·  fare %s") % Game.money_str(pay))
			if _flat(p, dropoff) < 14.0 and slow:
				var tip := int(pay * 0.35) if _fare_t < timer else 0
				Game.add_money(pay + tip, "Taxi fare")
				main.hud.toast(tr("Fare paid %s") % Game.money_str(pay) + ("  ·  " + tr("tip %s") % Game.money_str(tip) if tip > 0 else ""), "banknote")
				_done()
	else:
		if leg == Leg.PICKUP:
			if _flat(p, pickup) < (8.0 if v == null else 12.0) and slow:
				dropoff = _walk_near(pickup, 600.0, 1600.0)
				var d := _flat(pickup, dropoff)
				pay = 40 + int(d / 1000.0 * 70.0)
				timer = d / 9.0 + 45.0
				leg = Leg.DROPOFF
				main.gps.set_target(dropoff, tr("Delivery"), "job")
				main.hud.toast("Parcel collected", "briefcase")
		else:
			timer -= dt
			main.hud.objective(tr("Deliver the parcel  ·  %d s") % maxi(0, int(timer)))
			if timer <= 0.0:
				main.hud.toast("Too late  ·  the delivery was cancelled", "timer")
				_done()
			elif _flat(p, dropoff) < (8.0 if v == null else 12.0) and slow:
				Game.add_money(pay, "Courier delivery")
				main.hud.toast(tr("Delivered  ·  %s") % Game.money_str(pay), "banknote")
				_done()


func _done() -> void:
	main.gps.clear()
	main.hud.objective(tr("Waiting for the next job..."))
	_next_t = 4.0


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# ------------------------------------------------------------------ robberies
## Can this place (building id, or "atm@x,z") be robbed today?
func can_rob(key: String) -> bool:
	return int(Game.flag("robbed_" + key, 0)) != Game.day


## Holds the player still for a few seconds while the cash is taken, then pays and calls the police.
func rob(key: String, crime_pos: Vector3, lo: int, hi: int, secs: float, sev: int) -> void:
	var pl: Player = Game.player
	if pl == null or not can_rob(key):
		return
	Game.set_flag("robbed_" + key, Game.day)
	pl.controllable = false
	main.hud.toast("Robbery!  ·  hold on...", "hand")
	Game.crime.emit("robbery", crime_pos, sev)
	var t := 0.0
	while t < secs:
		main.hud.objective(tr("Taking the cash  ·  %d%%") % int(t / secs * 100.0))
		await get_tree().create_timer(0.25).timeout
		t += 0.25
	main.hud.objective("")
	pl.controllable = true
	var got := _rng.randi_range(lo, hi)
	Game.add_money(got, "Robbery")
	Game.stats["robberies"] = int(Game.stats.get("robberies", 0)) + 1
	main.hud.toast(tr("You got %s  ·  get away!") % Game.money_str(got), "banknote")
