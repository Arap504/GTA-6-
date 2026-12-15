class_name Story
extends RefCounted
## Cast & contacts of the original story (Solmare Bay), phone call lines and chapter titles.

const CONTACTS := {
	"ines": {"name": "Aunt Inés", "role": "Family", "col": Color(0.95, 0.55, 0.45)},
	"dani": {"name": "Dani Ruiz", "role": "Old friend", "col": Color(0.35, 0.7, 1.0)},
	"marco": {"name": "Marco \"Silk\" Valente", "role": "Club owner", "col": Color(0.75, 0.45, 1.0)},
	"lena": {"name": "Det. Lena Ortiz", "role": "SBPD", "col": Color(0.45, 0.62, 1.0)},
	"kessler": {"name": "Victor Kessler", "role": "Kessler Group", "col": Color(0.8, 0.8, 0.85)},
	"garage": {"name": "Navarro Garage", "role": "Mechanic  ·  vehicle delivery", "col": Color(1.0, 0.6, 0.25), "service": true},
	"taxi": {"name": "Solmare Cabs", "role": "Taxi  ·  24/7", "col": Color(1.0, 0.82, 0.25), "service": true},
	"bank": {"name": "Solmare Savings", "role": "Bank", "col": Color(0.35, 0.85, 0.55), "service": true},
}

## Small talk when the player calls someone outside a story moment.
const CALLS := {
	"ines": [
		"Kai! Did you eat today? Don't answer, I know you didn't. Come by the bakery this weekend.",
		"The bakery is doing fine, mijo. Your uncle would be proud of you for coming back.",
		"Stay out of trouble. This city smiles at you right before it bites.",
	],
	"dani": [
		"Kai, my man! Still in one piece? Good. I might have some work for you soon.",
		"Can't talk, I'm under a car with grease up to my elbows. Later!",
		"You hear what happened down at the harbour? Kessler's people are everywhere lately.",
	],
	"marco": [
		"Silk speaking. If it's about the job, it isn't ready. If it's about a table, it's on the house.",
		"Come by the club some night. The music is better than the company.",
	],
	"lena": [
		"Ortiz. ...Navarro? Whatever you're calling about, the answer is probably no.",
		"I'm on shift. Keep your nose clean and we'll get along fine.",
	],
	"kessler": [
		"You've reached the office of Victor Kessler. Mr. Kessler does not take unscheduled calls.",
	],
	"bank": [
		"Solmare Savings. Your balance and recent activity are in the Bank app. Have a pleasant day.",
	],
}

const CHAPTERS := [
	["Homecoming", "Settle into the Westbrook apartment and look up old friends."],
	["Old Debts", "Dani needs a hand at the garage."],
	["Silk", "Find out what Marco Valente wants with you."],
	["Tide Turns", "The Kessler Group is buying up the harbour."],
	["Solmare Bay", "Decide who you stand with."],
]


static func contact_name(id: String) -> String:
	return CONTACTS.get(id, {"name": id})["name"]


static func contact_color(id: String) -> Color:
	return CONTACTS.get(id, {}).get("col", UiTheme.ACCENT)


static func initials(id: String) -> String:
	var n := Lang.t(contact_name(id)).replace("\"", "")
	var parts := n.split(" ", false)
	if parts.size() >= 2 and parts[0].ends_with("."):
		parts.remove_at(0)
	var s := ""
	for i in mini(2, parts.size()):
		s += parts[i].substr(0, 1)
	return s.to_upper()


static func call_line(id: String) -> String:
	var arr: Array = CALLS.get(id, ["..."])
	return String(arr[randi() % arr.size()])


static func chapter(n: int) -> Array:
	return CHAPTERS[clampi(n, 0, CHAPTERS.size() - 1)]
