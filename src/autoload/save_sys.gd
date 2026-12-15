extends Node
## Save / load. A save is Game.to_dict() plus the world state (player position, health, time,
## weather) written as Godot text (var_to_str keeps colours and vectors) to user://save_N.sav.
## Slot 0 is the autosave (also used when sleeping), slots 1-3 are manual. Writes go to a
## temporary file first so a crash mid-write never corrupts a save.

signal saved(slot: int)

const VERSION := 1
const AUTOSAVE_EVERY := 300.0
const SLOTS := 4

var pending := {}          # world state of a loaded save, applied when the game starts
var _auto_t := AUTOSAVE_EVERY


func path(slot: int) -> String:
	return "user://save_%d.sav" % slot


func has_save(slot := 0) -> bool:
	return FileAccess.file_exists(path(slot))


## The most recent slot with a save, or -1.
func latest() -> int:
	var best := -1
	var best_t := -1.0
	for s in SLOTS:
		var i := info(s)
		if not i.is_empty() and float(i.get("stamp", 0.0)) > best_t:
			best_t = float(i["stamp"])
			best = s
	return best


func save_game(slot := 0) -> bool:
	var pl: Player = Game.player
	if pl == null or Game.wenv == null:
		return false
	var main: Node = Game.main
	if main and main.get("garage"):
		main.garage.sync_all()
	var d := Game.to_dict()
	var pos := pl.global_position
	var yaw := pl.facing
	var inter: InteriorManager = main.get("interiors") if main else null
	if pl.indoors and inter and inter.cur_bd:
		# saved inside: continue just outside the door
		var bd := inter.cur_bd
		pos = bd.door + bd.door_dir * 1.4 + Vector3(0, 0.1, 0)
		yaw = atan2(-bd.door_dir.x, -bd.door_dir.z)
	elif pl.state == Player.St.VEHICLE and pl.vehicle:
		pos = pl.vehicle.global_position + Vector3(0, 0.5, 0)
	d["world"] = {"pos": pos, "yaw": yaw, "health": maxf(pl.health, 30.0), "hours": Game.wenv.hours,
		"day": Game.wenv.day, "weather": Game.wenv.weather}
	var district := ""
	if Game.city:
		district = CityStyle.DISTRICT_NAMES[clampi(Game.city.district_at(pos.x, pos.z), 0, CityStyle.DISTRICT_NAMES.size() - 1)]
	d["meta"] = {"version": VERSION, "stamp": Time.get_unix_time_from_system(), "date": Time.get_datetime_string_from_system(false, true),
		"place": district, "cash": Game.cash + Game.bank, "day": Game.wenv.day, "time": Game.wenv.time_string(),
		"chapter": int(Game.story.get("chapter", 0)), "playtime": float(Game.stats.get("playtime", 0.0))}
	var tmp := path(slot) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("save failed: %s" % error_string(FileAccess.get_open_error()))
		return false
	f.store_string(var_to_str(d))
	f.close()
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path(slot)))
	if err != OK:
		push_warning("save rename failed: %s" % error_string(err))
		return false
	_auto_t = AUTOSAVE_EVERY
	saved.emit(slot)
	return true


func load_game(slot := 0) -> bool:
	if not has_save(slot):
		return false
	var v: Variant = str_to_var(FileAccess.get_file_as_string(path(slot)))
	if not (v is Dictionary):
		push_warning("save %d is damaged" % slot)
		return false
	var d: Dictionary = v
	Game.from_dict(d)
	pending = d.get("world", {})
	return true


func info(slot: int) -> Dictionary:
	if not has_save(slot):
		return {}
	var f := FileAccess.open(path(slot), FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = str_to_var(f.get_as_text())
	if not (v is Dictionary):
		return {}
	return (v as Dictionary).get("meta", {})


func delete(slot: int) -> void:
	if has_save(slot):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path(slot)))


func _process(dt: float) -> void:
	var pl: Player = Game.player
	if pl == null or Game.main == null or Game.wenv == null:
		return
	_auto_t -= dt
	if _auto_t > 0.0:
		return
	var inter: InteriorManager = Game.main.get("interiors")
	var busy := inter != null and inter.is_busy()
	if Game.wanted > 0 or busy or pl.health <= 0.0 or not pl.controllable or pl.state == Player.St.SCRIPTED:
		_auto_t = 20.0
		return
	if save_game(0) and Game.main.get("hud"):
		Game.main.hud.toast("Autosaved", "save")
