class_name Interior
extends Node3D
## One built interior (see InteriorGen). Local frame: the entrance at the origin in the front wall,
## the rooms extend to -z, the player enters facing -z.

var layout := ""
var bid := -1
var title := ""
var entry := Vector3(0, 0, -1.4)
var entry_yaw := 0.0
var points: Array[Dictionary] = []     # {pos, r, text, icon, action, arg}
var spots: Array[Dictionary] = []      # NPCs: {pos, yaw, clip, role, seed}
var cars: Array[Dictionary] = []       # display / workshop vehicles: {model, pos, yaw, color}
var bay := Transform3D()               # drive-in interiors: where the player's car stands
var drive_in := false
var stage_model := ""                   # dealer: vehicle shown on the stage when nobody is browsing
var stage_color := Color.WHITE
var view_height := 0.0
var cam_dist := 2.6
var floor_label := ""


## An interaction point. Set "look" on the returned entry to turn the player towards a machine.
func point(pos: Vector3, text: String, action: String, arg: Variant = null, icon := "hand", r := 1.25) -> Dictionary:
	var d := {"pos": pos, "r": r, "text": text, "icon": icon, "action": action, "arg": arg}
	points.append(d)
	return d


func spot(pos: Vector3, yaw: float, clip := "idle", role := "customer", seed := 0) -> void:
	spots.append({"pos": pos, "yaw": yaw, "clip": clip, "role": role, "seed": seed})


## A chair or sofa seat the player can use (also a place NPCs may sit).
func seat(pos: Vector3, yaw: float, npc := false, seed := 0) -> void:
	if npc:
		spot(pos, yaw, "sit", "sitter", seed)
	else:
		point(pos + Vector3(-sin(yaw), 0, -cos(yaw)) * 0.45, "Sit down", "sit", [pos, yaw], "user", 0.7)
