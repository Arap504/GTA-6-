class_name Services
extends Node
## Things the phone can order: a taxi ride to a destination (fast travel with the screen faded
## out while the world streams in around the drop-off), and the mechanic delivering one of the
## player's vehicles to the nearest kerb.

const TAXI_BASE := 18
const TAXI_PER_KM := 9
const DELIVERY_FEE := 150
const IMPOUND_FEE := 350

var main: Node
var busy := false            # a taxi ride is under way (screen faded, player moved)
var delivering := false      # the mechanic is bringing a vehicle


func setup(p_main: Node) -> void:
	main = p_main
	name = "Services"


static func taxi_fare(from: Vector3, to: Vector3) -> int:
	return TAXI_BASE + int(Vector2(to.x - from.x, to.z - from.z).length() / 1000.0 * TAXI_PER_KM)


## Why a taxi cannot come right now ("" when it can).
func taxi_blocked() -> String:
	var pl: Player = Game.player
	if busy:
		return "A ride is already on its way"
	if Game.wanted > 0:
		return "No driver will pick you up while the police are after you"
	if pl == null or pl.state != Player.St.GROUND:
		return "Get out of the vehicle first" if pl != null and pl.state == Player.St.VEHICLE else "Not right now"
	if pl.indoors:
		return "Step outside first"
	return ""


func taxi(to: Vector3, label: String) -> void:
	var why := taxi_blocked()
	if why != "":
		Game.notify.emit(why, "circle-alert")
		return
	var pl: Player = Game.player
	var fare := taxi_fare(pl.global_position, to)
	if Game.cash + Game.bank < fare:
		Game.notify.emit(tr("Not enough money for the fare (%s)") % Game.money_str(fare), "circle-alert")
		return
	busy = true
	main.hud.toast("Solmare Cabs  ·  a driver is on the way", "car")
	await get_tree().create_timer(1.2).timeout
	main.hud.fade(1.0, 0.7)
	await get_tree().create_timer(0.8).timeout
	pl.controllable = false
	pl.velocity = Vector3.ZERO
	# drop-off: the pavement nearest to the destination
	var drop := to
	var g: RoadGraph = Game.traffic.get("graph") if Game.traffic != null else null
	if g != null:
		var w := g.nearest_walk(to, 120.0)
		if w >= 0:
			drop = g.w_pos[w]
	var yaw := atan2(-(to.x - drop.x), -(to.z - drop.z)) if Vector2(to.x - drop.x, to.z - drop.z).length() > 0.5 else pl.facing
	pl.set_collision_enabled(false)
	pl.teleport(drop + Vector3(0, 1.0, 0), yaw)
	main.streamer.focus = drop
	var t := 0.0
	while not main.streamer.physics_ready_at(drop) and t < 12.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		pl.global_position = drop + Vector3(0, 1.0, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := pl.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(drop + Vector3(0, 20, 0), drop - Vector3(0, 20, 0), 1)
	var hit := space.intersect_ray(q)
	var p := drop
	if hit:
		p = hit["position"] + Vector3(0, 0.05, 0)
	pl.teleport(p, yaw)
	pl.set_collision_enabled(true)
	main.cam.yaw = yaw
	# the ride takes a while
	var km := Vector2(to.x - drop.x, to.z - drop.z).length() / 1000.0
	if Game.wenv:
		Game.wenv.hours = fmod(Game.wenv.hours + 0.1 + km * 0.05, 24.0)
	Game.spend(fare, "Solmare Cabs")
	stats_add("taxi_rides", 1)
	await get_tree().create_timer(0.3).timeout
	main.hud.fade(0.0, 0.8)
	pl.controllable = true
	main.hud.toast(tr("Dropped off") + "  ·  " + tr(label), "map-pin")
	busy = false


static func stats_add(key: String, v: int) -> void:
	Game.stats[key] = int(Game.stats.get(key, 0)) + v


static func delivery_fee(rec: Dictionary) -> int:
	return IMPOUND_FEE if String(rec.get("where", "street")) == "impound" else DELIVERY_FEE


## Why a vehicle cannot be delivered right now ("" when it can).
func delivery_blocked(rec: Dictionary) -> String:
	var pl: Player = Game.player
	if delivering or busy:
		return "The mechanic is busy, try again in a moment"
	if pl == null or pl.indoors:
		return "Step outside first"
	var v: Vehicle = main.garage.nodes.get(String(rec["plate"]))
	if v != null and is_instance_valid(v):
		if v == pl.vehicle:
			return "You're sitting in it"
		if v.global_position.distance_to(pl.global_position) < 60.0:
			return "It's right here"
	return ""


func deliver(rec: Dictionary) -> void:
	var why := delivery_blocked(rec)
	if why != "":
		Game.notify.emit(why, "circle-alert")
		return
	var fee := delivery_fee(rec)
	if not Game.spend(fee, "Navarro Garage delivery"):
		return
	delivering = true
	var nm := String(VehicleSpecs.get_spec(String(rec["model"])).get("name", "vehicle"))
	main.hud.toast(tr("Navarro Garage  ·  your %s is on its way") % nm, "truck")
	await get_tree().create_timer(4.0).timeout
	var pl: Player = Game.player
	var v: Vehicle = main.garage.nodes.get(String(rec["plate"]))
	if v != null and is_instance_valid(v):
		main.garage.park(v, "street")
	var spots: Array = main.curb_spots(pl.global_position, 4, 7.4)
	if spots.is_empty():
		delivering = false
		Game.bank_income(fee, "Navarro Garage refund")
		Game.notify.emit("The driver couldn't find a spot here. Fee refunded", "circle-alert")
		return
	var sp: Array = spots[mini(2, spots.size() - 1)]
	rec["health"] = 1000.0 if String(rec.get("where", "")) == "impound" else float(rec.get("health", 1000.0))
	rec["where"] = "street"
	var nv: Vehicle = main.garage.spawn(rec, sp[0] + Vector3(0, 0.3, 0), sp[1])
	nv.health = maxf(nv.health, 300.0)
	delivering = false
	main.hud.toast(tr("Your %s is parked nearby") % nm, "car")
