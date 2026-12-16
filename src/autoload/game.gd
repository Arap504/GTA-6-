extends Node
## Persistent game state: money & bank, owned vehicles / properties / clothes, story progress,
## statistics and the protagonist's appearance. Runtime systems register themselves here.

signal money_changed(cash: int, bank: int)
signal notify(text: String, icon: String)
signal state_loaded
## Something the police may care about happened (kind e.g. "hit_pedestrian", severity 1..5).
signal crime(kind: String, pos: Vector3, severity: int)

const PLAYER_NAME := "Kai Navarro"

var player_look := {
	"build": 1, "shape": 0.5, "height": 1.0, "top": CharModel.Top.JACKET, "bottom": CharModel.Bottom.PANTS,
	"hair": CharModel.Hair.SHORT, "skin": Color(0.72, 0.52, 0.38), "hair_col": Color(0.1, 0.07, 0.05),
	"top_col": Color(0.12, 0.13, 0.16), "bottom_col": Color(0.13, 0.17, 0.27), "shoe_col": Color(0.92, 0.92, 0.9),
	"accent_col": Color(0.75, 0.2, 0.15), "face": 4, "npc": CharModel.NPC_PLAYER,
}
var cash := 350
var bank := 1800
var owned_vehicles: Array = []       # [{model, color, plate, mods{}, garage}]
var owned_properties: Array = []     # prop ids
var owned_clothes: Array = []        # clothing item ids
var home_property := ""              # where the player sleeps / saves
var inventory := {}                  # item id -> count (medkit, bouquet ...)
var story := {"chapter": 0, "flags": {}}
var missions_done: Array = []
var side_done: Array = []
var relationships := {"dani": 50, "marco": 50, "lena": 50, "ines": 70}
var contacts: Array = ["ines", "dani"]
var messages: Array = []             # [{from, text, time, read}]
var ledger: Array = []               # recent money movements, newest first: [{t, a, text, k}] (k: in / out / xfer)
var stats := {"distance_walked": 0.0, "distance_driven": 0.0, "playtime": 0.0, "earned": 0, "spent": 0,
	"wanted_max": 0, "photos": 0}
var day := 1
var time_of_day := 9.0
var weather := 0

# runtime references (not saved)
var main: Node
var player: Node
var city: CityData
var streamer: Node
var wenv: Node
var wanted := 0
var vehicles: VehicleManager
var traffic: Node
var peds: Node
var police: Node


func _process(delta: float) -> void:
	if main != null and not get_tree().paused:
		stats["playtime"] = float(stats["playtime"]) + delta


func _log(amount: int, text: String, kind: String) -> void:
	var t := "Day %d %s" % [day, wenv.time_string() if wenv else ""]
	ledger.push_front({"t": t, "a": amount, "text": text, "k": kind})
	if ledger.size() > 40:
		ledger.resize(40)


func add_money(amount: int, reason := "") -> void:
	cash += amount
	if amount > 0:
		stats["earned"] = int(stats["earned"]) + amount
	_log(amount, reason if reason != "" else ("Cash received" if amount >= 0 else "Cash paid"), "in" if amount >= 0 else "out")
	money_changed.emit(cash, bank)
	if reason != "":
		notify.emit(("+$%s  %s" if amount >= 0 else "-$%s  %s") % [_fmt(absi(amount)), tr(reason)], "banknote")


## Pays with cash first, then the bank card. Returns false when the player cannot afford it.
func spend(amount: int, reason := "") -> bool:
	if amount > cash + bank:
		notify.emit("Not enough money", "circle-alert")
		return false
	var from_cash := mini(cash, amount)
	cash -= from_cash
	bank -= amount - from_cash
	stats["spent"] = int(stats["spent"]) + amount
	_log(-amount, reason if reason != "" else "Purchase", "out")
	money_changed.emit(cash, bank)
	if reason != "":
		notify.emit("-$%s  %s" % [_fmt(amount), tr(reason)], "credit-card")
	return true


func deposit(amount: int) -> bool:
	if amount <= 0 or amount > cash:
		return false
	cash -= amount
	bank += amount
	_log(amount, "Cash deposit", "xfer")
	money_changed.emit(cash, bank)
	return true


## Money paid straight into the bank account (business income, refunds).
func bank_income(amount: int, text: String) -> void:
	bank += amount
	stats["earned"] = int(stats["earned"]) + amount
	_log(amount, text, "in")
	money_changed.emit(cash, bank)


func withdraw(amount: int) -> bool:
	if amount <= 0 or amount > bank:
		return false
	bank -= amount
	cash += amount
	_log(-amount, "Cash withdrawal", "xfer")
	money_changed.emit(cash, bank)
	return true


func owns_property(id: String) -> bool:
	return id in owned_properties


func flag(name: String, default: Variant = false) -> Variant:
	return story["flags"].get(name, default)


func set_flag(name: String, value: Variant = true) -> void:
	story["flags"][name] = value


func add_message(from: String, text: String) -> void:
	var t := "Day %d %s" % [day, wenv.time_string() if wenv else ""]
	messages.push_front({"from": from, "text": text, "time": t, "read": false})
	if messages.size() > 60:
		messages.resize(60)
	notify.emit(tr("New message from %s") % tr(Story.contact_name(from)), "message-circle")


func unread_count() -> int:
	var n := 0
	for m in messages:
		if not m["read"]:
			n += 1
	return n


static func _fmt(v: int) -> String:
	var s := str(v)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


static func money_str(v: int) -> String:
	return ("-$" if v < 0 else "$") + _fmt(absi(v))


func to_dict() -> Dictionary:
	return {
		"look": player_look.duplicate(), "cash": cash, "bank": bank, "vehicles": owned_vehicles.duplicate(true),
		"properties": owned_properties.duplicate(), "clothes": owned_clothes.duplicate(), "home": home_property,
		"story": story.duplicate(true), "missions": missions_done.duplicate(), "side": side_done.duplicate(),
		"rel": relationships.duplicate(), "contacts": contacts.duplicate(), "messages": messages.duplicate(true),
		"stats": stats.duplicate(), "day": day, "inventory": inventory.duplicate(), "ledger": ledger.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	player_look = d.get("look", player_look)
	if not player_look.has("npc"):
		player_look["npc"] = CharModel.NPC_PLAYER
	cash = d.get("cash", 350)
	bank = d.get("bank", 1800)
	owned_vehicles = d.get("vehicles", [])
	owned_properties = d.get("properties", [])
	owned_clothes = d.get("clothes", [])
	home_property = d.get("home", "")
	story = d.get("story", {"chapter": 0, "flags": {}})
	missions_done = d.get("missions", [])
	side_done = d.get("side", [])
	relationships = d.get("rel", relationships)
	contacts = d.get("contacts", ["ines", "dani"])
	messages = d.get("messages", [])
	stats = d.get("stats", stats)
	day = d.get("day", 1)
	inventory = d.get("inventory", {})
	ledger = d.get("ledger", [])
	money_changed.emit(cash, bank)
	state_loaded.emit()


func reset_new_game() -> void:
	cash = 350
	bank = 1800
	owned_vehicles = []
	owned_properties = []
	owned_clothes = []
	home_property = ""
	story = {"chapter": 0, "flags": {}}
	missions_done = []
	side_done = []
	relationships = {"dani": 50, "marco": 50, "lena": 50, "ines": 70}
	contacts = ["ines", "dani"]
	messages = []
	stats = {"distance_walked": 0.0, "distance_driven": 0.0, "playtime": 0.0, "earned": 0, "spent": 0, "wanted_max": 0, "photos": 0}
	day = 1
	inventory = {}
	ledger = []
	money_changed.emit(cash, bank)
