class_name Story
extends RefCounted
## Cast & contacts of the original story (Solmare Bay).

const CONTACTS := {
	"ines": {"name": "Aunt Inés", "role": "Family"},
	"dani": {"name": "Dani Ruiz", "role": "Old friend"},
	"marco": {"name": "Marco \"Silk\" Valente", "role": "Club owner"},
	"lena": {"name": "Det. Lena Ortiz", "role": "SBPD"},
	"kessler": {"name": "Victor Kessler", "role": "Kessler Group"},
	"garage": {"name": "Navarro Garage", "role": "Mechanic"},
	"bank": {"name": "Solmare Savings", "role": "Bank"},
}


static func contact_name(id: String) -> String:
	return CONTACTS.get(id, {"name": id})["name"]
