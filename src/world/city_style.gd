class_name CityStyle
extends RefCounted
## Static style tables shared by the generator, chunk builder, map and UI.

# Facade texture array layers (must match tools/gen_textures.py FACADE_STYLES):
# [name, bay width m, floor height m]
const FACADES := [
	["glass_teal", 3.0, 3.8], ["glass_dark", 3.0, 3.8], ["office_ribbon", 3.6, 3.8],
	["office_stone", 3.0, 3.6], ["apt_brick", 3.2, 3.0], ["apt_stucco_balcony", 3.6, 3.0],
	["apt_modern", 3.6, 3.0], ["villa_shutters", 3.0, 3.2], ["villa_glass", 4.0, 3.4],
	["industrial_metal", 4.0, 4.0], ["warehouse_brick", 4.0, 4.5], ["hotel_pastel", 3.4, 3.2],
	["hospital_panel", 3.6, 3.6], ["shop_glass", 5.0, 4.5], ["shop_brick", 5.0, 4.5],
	["garage_door", 5.0, 4.5],
]
enum F { GLASS_TEAL, GLASS_DARK, OFFICE_RIBBON, OFFICE_STONE, APT_BRICK, APT_BALCONY, APT_MODERN,
	VILLA_SHUTTERS, VILLA_GLASS, INDUSTRIAL, WAREHOUSE, HOTEL, HOSPITAL, SHOP_GLASS, SHOP_BRICK, GARAGE }

# Ground texture array layers (tools/gen_textures.py gen_ground)
enum GL { GRASS, SAND, ROCK, DIRT, SIDEWALK, PAVERS, CONCRETE, GRAVEL_ROOF, TILE_ROOF, WOOD }

# Interior texture array layers
enum IL { WOOD, CARPET, MARBLE, TILES, WALLPAPER_A, WALLPAPER_B, PLASTER, CEILING, BRICK, CONCRETE }

# Building kinds
enum K { TOWER, OFFICE, APARTMENT, HOUSE, VILLA, SHOP, MALL, HOTEL, HOSPITAL, POLICE, FIRE, GAS,
	WAREHOUSE, FACTORY, RESTAURANT, CAFE, BANK, CLUB, DEALER, MODSHOP, GARAGE, TERMINAL, HANGAR,
	CONTROL_TOWER, LIGHTHOUSE, BEACHBAR, CLOTHING, ELECTRONICS, SUPERMARKET, PARKING }

const KIND_NAMES := ["Tower", "Office", "Apartments", "House", "Villa", "Shop", "Mall", "Hotel",
	"Hospital", "Police Station", "Fire Station", "Gas Station", "Warehouse", "Factory", "Restaurant",
	"Cafe", "Bank", "Nightclub", "Car Dealership", "Mod Shop", "Garage", "Airport Terminal", "Hangar",
	"Control Tower", "Lighthouse", "Beach Bar", "Clothing Store", "Electronics", "Supermarket", "Parking"]

# Sign atlas indices (tools/gen_textures.py SIGNS order)
enum S { CAFE_SOLE, MARKET, PHARMACY, BANK, HOTEL, POLICE, HOSPITAL, FIRE, FUEL, BURGER, TACOS,
	BOUTIQUE, AUTOMODS, DEALER, NAVARRO, CLUB, ATM, PIZZA, ELECTRONICS, GYM, BARBER, BOOKS, SUSHI,
	BAKERY, MARINA_CAFE, KESSLER, AIRPORT, TERMINAL, HARBOR, FLOWERS, OPEN247, PARKING }

# Districts
enum D { DOWNTOWN, MIDTOWN, HARBOR, BEACH, WESTBROOK, NORTHSIDE, PALM_MESA, NORTHWOOD, AIRPORT, OCEAN, KEYS, VALLE }
const DISTRICT_NAMES := ["Crown Point", "Mercado", "Iron Harbor", "Marisol Beach", "Westbrook",
	"Northside", "Palm Mesa", "Northwood", "Solmare Intl Airport", "Pacific Ocean", "Cypress Keys", "Valle Dorado"]
const DISTRICT_COLORS := [Color(0.33, 0.45, 0.62), Color(0.55, 0.42, 0.62), Color(0.45, 0.45, 0.42),
	Color(0.85, 0.72, 0.45), Color(0.45, 0.6, 0.42), Color(0.52, 0.55, 0.6), Color(0.62, 0.55, 0.4),
	Color(0.3, 0.5, 0.3), Color(0.5, 0.52, 0.56), Color(0.1, 0.25, 0.4), Color(0.36, 0.48, 0.3), Color(0.72, 0.6, 0.32)]

# Neon trim colours (hot pink, cyan, violet, mint, sunset orange, aqua blue)
const NEON := [Color(1.0, 0.05, 0.5), Color(0.0, 0.85, 1.0), Color(0.55, 0.12, 1.0), Color(0.1, 1.0, 0.45),
	Color(1.0, 0.38, 0.05), Color(0.08, 0.4, 1.0)]

# Road classes: lanes per direction, lane width, median width, sidewalk width, speed limit (m/s)
enum RC { LOCAL, AVENUE, BOULEVARD, HIGHWAY, HILL, SERVICE, TUNNEL, BRIDGE }
const RC_LANES := [1, 2, 3, 2, 1, 1, 2, 2]
const RC_LANE_W := [3.4, 3.3, 3.4, 3.6, 3.4, 3.4, 3.5, 3.6]
const RC_MEDIAN := [0.0, 0.0, 3.0, 1.0, 0.0, 0.0, 0.6, 1.0]
const RC_SIDEWALK := [3.0, 3.5, 4.0, 0.0, 0.0, 0.0, 0.0, 0.0]
const RC_SPEED := [13.9, 16.7, 19.4, 25.0, 15.0, 11.0, 22.0, 25.0]
const RC_NAMES := ["Street", "Avenue", "Boulevard", "Highway", "Drive", "Service Rd", "Tunnel", "Bridge"]

static func road_half_width(cls: int) -> float:
	return RC_LANES[cls] * RC_LANE_W[cls] + RC_MEDIAN[cls] * 0.5 + (0.6 if RC_SIDEWALK[cls] <= 0.0 else 0.0)

static func facade_bay(style: int) -> float:
	return FACADES[style][1]

static func facade_floor(style: int) -> float:
	return FACADES[style][2]

# Vehicle paint palette (realistic car colours)
const CAR_COLORS := [
	Color(0.92, 0.92, 0.93), Color(0.05, 0.05, 0.06), Color(0.55, 0.56, 0.58), Color(0.35, 0.36, 0.38),
	Color(0.62, 0.05, 0.06), Color(0.05, 0.16, 0.42), Color(0.10, 0.26, 0.18), Color(0.78, 0.74, 0.66),
	Color(0.85, 0.42, 0.06), Color(0.95, 0.78, 0.1), Color(0.24, 0.42, 0.62), Color(0.4, 0.12, 0.3),
	Color(0.75, 0.76, 0.78), Color(0.15, 0.17, 0.2)]

const SKIN_TONES := [Color(0.98, 0.84, 0.74), Color(0.93, 0.76, 0.62), Color(0.85, 0.64, 0.5),
	Color(0.72, 0.52, 0.38), Color(0.58, 0.4, 0.28), Color(0.43, 0.29, 0.2), Color(0.32, 0.21, 0.15)]
const HAIR_COLORS := [Color(0.06, 0.05, 0.05), Color(0.18, 0.12, 0.08), Color(0.32, 0.2, 0.12),
	Color(0.55, 0.38, 0.2), Color(0.78, 0.65, 0.42), Color(0.6, 0.6, 0.6), Color(0.45, 0.15, 0.08)]
const CLOTH_COLORS := [Color(0.9, 0.9, 0.9), Color(0.1, 0.1, 0.12), Color(0.2, 0.3, 0.55), Color(0.55, 0.1, 0.12),
	Color(0.15, 0.4, 0.25), Color(0.85, 0.7, 0.3), Color(0.45, 0.3, 0.2), Color(0.6, 0.62, 0.65),
	Color(0.92, 0.5, 0.55), Color(0.3, 0.6, 0.75), Color(0.35, 0.35, 0.4), Color(0.75, 0.55, 0.4),
	Color(0.12, 0.18, 0.32), Color(0.95, 0.85, 0.7)]
