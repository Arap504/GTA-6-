extends Node
## Interface language: English or Turkish. The text in the code is English; the Turkish
## catalogue (LangTr.STRINGS) is registered with Godot's TranslationServer, so Labels and Buttons
## switch language on their own, and formatted or hand-drawn text goes through tr() (or Lang.t()
## where there is no node at hand). Place, street, brand and people's names stay as they are.

signal changed

const CODES := ["en", "tr"]
const NAMES := ["English", "Türkçe"]

var code := "en"


func _init() -> void:
	var cat := Translation.new()
	cat.locale = "tr"
	var d: Dictionary = LangTr.STRINGS
	for k: String in d:
		cat.add_message(k, String(d[k]))
	TranslationServer.add_translation(cat)


## The device's language when the player has not picked one: Turkish devices start in Turkish.
static func device_default() -> String:
	return "tr" if OS.get_locale_language() == "tr" else "en"


func set_language(c: String) -> void:
	code = c if c in CODES else "en"
	TranslationServer.set_locale(code)
	changed.emit()


func index() -> int:
	return maxi(0, CODES.find(code))


static func t(s: String) -> String:
	return String(TranslationServer.translate(s))


static func is_tr() -> bool:
	return TranslationServer.get_locale().begins_with("tr")


## Upper case that knows the Turkish dotted and dotless i (i → İ, ı → I).
static func upper(s: String) -> String:
	if is_tr():
		s = s.replace("i", "İ").replace("ı", "I")
	return s.to_upper()


## Decimal separator of the language (1.5 km / 1,5 km).
static func dec(s: String) -> String:
	return s.replace(".", ",") if is_tr() else s
