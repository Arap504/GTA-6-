class_name Catalog
extends RefCounted
## What every shop sells and what it costs. Items heal ("heal"), go into the inventory ("item"),
## or unlock a feature flag ("flag").

const SHOPS := {
	"store": [
		{"id": "water", "name": "Bottled water", "desc": "Health +10", "price": 2, "heal": 10, "icon": "coffee"},
		{"id": "chips", "name": "Sea-salt chips", "desc": "Health +12", "price": 3, "heal": 12, "icon": "shopping-bag"},
		{"id": "sandwich", "name": "Club sandwich", "desc": "Health +30", "price": 7, "heal": 30, "icon": "utensils"},
		{"id": "energy", "name": "Voltage energy drink", "desc": "Health +8, stamina refilled", "price": 4, "heal": 8, "stamina": 100, "icon": "zap"},
		{"id": "medkit", "name": "First aid kit", "desc": "Carry up to 3. Heals fully when used", "price": 60, "item": "medkit", "max": 3, "icon": "cross"},
		{"id": "lottery", "name": "Scratch card", "desc": "1 in 6 wins up to $500", "price": 5, "lottery": true, "icon": "star"},
	],
	"pharmacy": [
		{"id": "bandage", "name": "Bandages", "desc": "Health +30", "price": 15, "heal": 30, "icon": "cross"},
		{"id": "painkillers", "name": "Painkillers", "desc": "Health +18", "price": 9, "heal": 18, "icon": "heart"},
		{"id": "medkit", "name": "First aid kit", "desc": "Carry up to 3. Heals fully when used", "price": 55, "item": "medkit", "max": 3, "icon": "cross"},
		{"id": "vitamins", "name": "Vitamin pack", "desc": "Fitness +2", "price": 20, "fitness": 2, "icon": "activity"},
		{"id": "water", "name": "Bottled water", "desc": "Health +10", "price": 2, "heal": 10, "icon": "coffee"},
	],
	"electronics": [
		{"id": "scanner", "name": "Police scanner", "desc": "Police units show on your map", "price": 1500, "flag": "scanner", "icon": "radio"},
		{"id": "tracker", "name": "Vehicle tracker", "desc": "Your vehicles show on your map", "price": 600, "flag": "tracker", "icon": "locate-fixed"},
		{"id": "phone_pro", "name": "Nova X2 smartphone", "desc": "Sharper camera, premium finish", "price": 899, "flag": "phone_pro", "icon": "smartphone"},
		{"id": "headphones", "name": "Wireless headphones", "desc": "Radio plays on foot too", "price": 129, "flag": "headphones", "icon": "music"},
		{"id": "dashcam", "name": "Dashcam", "desc": "Photo mode from any vehicle", "price": 220, "flag": "dashcam", "icon": "camera"},
	],
	"books": [
		{"id": "guide", "name": "Solmare city guide", "desc": "Every shop and service marked on your map", "price": 25, "flag": "city_guide", "icon": "map"},
		{"id": "novel", "name": "Paperback novel", "desc": "\"The Long Tide\" - a harbour noir", "price": 12, "item": "novel", "max": 5, "icon": "folder-open"},
		{"id": "mechanics", "name": "Car mechanics manual", "desc": "Repairs at Auto Mods cost 25% less", "price": 80, "flag": "mechanic", "icon": "wrench"},
	],
	"flowers": [
		{"id": "bouquet", "name": "Bouquet of roses", "desc": "A gift - someone will appreciate it", "price": 35, "item": "bouquet", "max": 3, "icon": "heart"},
		{"id": "orchid", "name": "Potted orchid", "desc": "Brightens up your home", "price": 48, "flag": "orchid", "icon": "sparkles"},
	],
}

const FOOD := {
	"cafe": [
		{"id": "espresso", "name": "Espresso", "desc": "Health +8", "price": 3, "heal": 8, "icon": "coffee"},
		{"id": "cappuccino", "name": "Cappuccino", "desc": "Health +10", "price": 4, "heal": 10, "icon": "coffee"},
		{"id": "croissant", "name": "Butter croissant", "desc": "Health +16", "price": 4, "heal": 16, "icon": "utensils"},
		{"id": "panini", "name": "Caprese panini", "desc": "Health +32", "price": 8, "heal": 32, "icon": "utensils"},
		{"id": "cheesecake", "name": "Lemon cheesecake", "desc": "Health +20", "price": 6, "heal": 20, "icon": "utensils"},
	],
	"bakery": [
		{"id": "bread", "name": "Pan de campo", "desc": "Health +15", "price": 3, "heal": 15, "icon": "utensils"},
		{"id": "empanada", "name": "Beef empanada", "desc": "Health +26", "price": 5, "heal": 26, "icon": "utensils"},
		{"id": "churros", "name": "Churros & chocolate", "desc": "Health +20", "price": 5, "heal": 20, "icon": "utensils"},
		{"id": "cafe_leche", "name": "Café con leche", "desc": "Health +10", "price": 3, "heal": 10, "icon": "coffee"},
	],
	"burger": [
		{"id": "classic", "name": "Bay Classic burger", "desc": "Health +40", "price": 8, "heal": 40, "icon": "utensils"},
		{"id": "double", "name": "Double Tide burger", "desc": "Health +60", "price": 12, "heal": 60, "icon": "utensils"},
		{"id": "fries", "name": "Fries", "desc": "Health +15", "price": 4, "heal": 15, "icon": "utensils"},
		{"id": "shake", "name": "Vanilla shake", "desc": "Health +12", "price": 5, "heal": 12, "icon": "coffee"},
	],
	"tacos": [
		{"id": "al_pastor", "name": "Tacos al pastor (3)", "desc": "Health +38", "price": 9, "heal": 38, "icon": "utensils"},
		{"id": "burrito", "name": "Carnitas burrito", "desc": "Health +55", "price": 11, "heal": 55, "icon": "utensils"},
		{"id": "elote", "name": "Elote", "desc": "Health +14", "price": 4, "heal": 14, "icon": "utensils"},
		{"id": "horchata", "name": "Horchata", "desc": "Health +8", "price": 3, "heal": 8, "icon": "coffee"},
	],
	"pizza": [
		{"id": "margherita", "name": "Pizza margherita", "desc": "Health +50", "price": 11, "heal": 50, "icon": "utensils"},
		{"id": "slice", "name": "Slice of diavola", "desc": "Health +22", "price": 5, "heal": 22, "icon": "utensils"},
		{"id": "tiramisu", "name": "Tiramisu", "desc": "Health +18", "price": 6, "heal": 18, "icon": "utensils"},
		{"id": "soda", "name": "Aranciata", "desc": "Health +6", "price": 3, "heal": 6, "icon": "coffee"},
	],
	"sushi": [
		{"id": "nigiri", "name": "Nigiri set", "desc": "Health +42", "price": 16, "heal": 42, "icon": "utensils"},
		{"id": "maki", "name": "Spicy tuna maki", "desc": "Health +30", "price": 11, "heal": 30, "icon": "utensils"},
		{"id": "miso", "name": "Miso soup", "desc": "Health +12", "price": 4, "heal": 12, "icon": "coffee"},
		{"id": "matcha", "name": "Iced matcha", "desc": "Health +8", "price": 5, "heal": 8, "icon": "coffee"},
	],
	"bar": [
		{"id": "mojito", "name": "Mojito", "desc": "The night is young", "price": 8, "heal": 4, "drunk": 0.35, "icon": "coffee"},
		{"id": "beer", "name": "Solmare lager", "desc": "Brewed down the coast", "price": 6, "heal": 3, "drunk": 0.25, "icon": "coffee"},
		{"id": "soda", "name": "Lime soda", "desc": "Stay sharp", "price": 4, "heal": 6, "icon": "coffee"},
	],
}

# ------------------------------------------------------------------ clothing
const TOPS := [["T-shirt", CharModel.Top.TEE, 35], ["Long-sleeve shirt", CharModel.Top.LONG, 55],
	["Tank top", CharModel.Top.TANK, 30], ["Jacket", CharModel.Top.JACKET, 160]]
const BOTTOMS := [["Trousers", CharModel.Bottom.PANTS, 65], ["Shorts", CharModel.Bottom.SHORTS, 40],
	["Skirt", CharModel.Bottom.SKIRT, 55]]
const SHOE_PRICE := 85
## Names of CharModel.CLOTH_COLS, DENIM, SHOE_COLS and HAIR_COLS, index for index.
const COLOR_NAMES := ["Black", "White", "Navy", "Burgundy", "Olive", "Stone", "Camel", "Ocean", "Tangerine", "Silver",
	"Plum", "Mustard", "Rose", "Teal"]
const DENIM_NAMES := ["Mid-wash denim", "Dark denim", "Light denim", "Black denim", "Khaki"]
const SHOE_NAMES := ["Black", "White", "Brown leather", "Navy"]
const HAIR_COL_NAMES := ["Black", "Dark brown", "Chestnut", "Light brown", "Blonde", "Grey", "Auburn"]
const HAIRCUTS := [["Buzz cut", CharModel.Hair.BUZZ, 15], ["Short", CharModel.Hair.SHORT, 25], ["Long", CharModel.Hair.LONG, 40],
	["Bun", CharModel.Hair.BUN, 35], ["Shaved", CharModel.Hair.BALD, 15], ["Cap", CharModel.Hair.CAP, 30]]
const HAIR_DYE := 20

# ------------------------------------------------------------------ vehicle modifications
const PAINTS := [["Onyx black", Color(0.02, 0.02, 0.025)], ["Glacier white", Color(0.92, 0.92, 0.9)],
	["Silver", Color(0.62, 0.63, 0.65)], ["Gunmetal", Color(0.22, 0.23, 0.25)], ["Racing red", Color(0.72, 0.04, 0.04)],
	["Sunset orange", Color(0.95, 0.38, 0.05)], ["Solar yellow", Color(0.95, 0.75, 0.05)], ["Lime", Color(0.45, 0.75, 0.1)],
	["British green", Color(0.05, 0.22, 0.12)], ["Bay teal", Color(0.02, 0.45, 0.48)], ["Ocean blue", Color(0.04, 0.2, 0.62)],
	["Midnight blue", Color(0.03, 0.05, 0.16)], ["Royal purple", Color(0.28, 0.08, 0.45)], ["Rose pink", Color(0.85, 0.35, 0.5)],
	["Bronze", Color(0.45, 0.3, 0.14)], ["Desert sand", Color(0.72, 0.62, 0.45)]]
const RIMS := [["Stock multi-spoke", 0, 0], ["Split five-spoke", 1, 900], ["Mesh", 2, 1200], ["Turbine", 3, 1600]]
const RIM_COLORS := [["Silver", Color(0.72, 0.73, 0.75)], ["Gloss black", Color(0.06, 0.06, 0.07)],
	["Gunmetal", Color(0.25, 0.26, 0.28)], ["Bronze", Color(0.5, 0.36, 0.16)], ["Gold", Color(0.75, 0.58, 0.2)],
	["White", Color(0.9, 0.9, 0.9)], ["Red", Color(0.7, 0.06, 0.05)]]
const UPGRADES := {
	"engine": {"name": "Engine tuning", "levels": ["Stock", "Street (+8% power)", "Sport (+16% power)", "Race (+25% power)"], "prices": [0, 2500, 6000, 12500], "icon": "gauge"},
	"brakes": {"name": "Brakes", "levels": ["Stock", "Street", "Sport", "Race"], "prices": [0, 1200, 2800, 5500], "icon": "shield"},
	"tires": {"name": "Tyres", "levels": ["Stock", "Sport compound", "Semi-slick"], "prices": [0, 1500, 3600], "icon": "refresh-cw"},
	"armor": {"name": "Body reinforcement", "levels": ["None", "20% stronger", "40% stronger", "60% stronger"], "prices": [0, 3000, 7000, 12000], "icon": "shield"},
}


## Any shop or menu item by id ({} when unknown).
static func find_item(id: String) -> Dictionary:
	for lists: Dictionary in [SHOPS, FOOD]:
		for k: String in lists:
			for it: Dictionary in lists[k]:
				if String(it["id"]) == id:
					return it
	return {}


static func shop(id: String) -> Array:
	return SHOPS.get(id, SHOPS["store"])


static func food(id: String) -> Array:
	return FOOD.get(id, FOOD["cafe"])


static func paint_price(model: String) -> int:
	return 400 if int(VehicleSpecs.get_spec(model).get("price", 30000)) < 100000 else 1200


static func repair_price(v: Vehicle) -> int:
	var base := int(maxf(0.0, 1000.0 - v.health) * 1.2) + 60
	if Game.flag("mechanic"):
		base = int(base * 0.75)
	return base
