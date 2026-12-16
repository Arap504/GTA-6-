class_name VehicleSpecs
extends RefCounted
## Every drivable vehicle: real-world proportions, drivetrain and handling figures (SI units),
## body-shape parameters for the procedural model builder and gameplay data (price, class).
## All makes and models are fictional.

enum Body { CAR, BUS, TRUCK, BIKE, BOAT, HELI, PLANE }
enum Drive { FWD, RWD, AWD }

# Shared defaults; each spec overrides what it needs.
const BASE := {
	"body": Body.CAR, "class": "Sedan", "brand": "", "price": 30000, "doors": 2, "seats": 2,
	"L": 4.6, "W": 1.82, "H": 1.45, "wb": 2.7, "fo": 0.95, "track": 1.56, "wr": 0.33, "tw": 0.225,
	"clear": 0.15, "belt": [0.98, 1.02], "hood": 0.78, "nose": 0.12, "deck": 1.0, "tail": 0.96,
	"ws0": 1.5, "ws1": 2.25, "r1": 3.4, "bk": 3.95, "roof_f": -1.0, "roof_r": -1.0, "tumble": 0.8,
	"gh_inset": 0.9, "crown": 0.035, "corner_f": [0.32, 0.26], "corner_r": [0.26, 0.2], "flare": 0.0,
	"glass_end": -1.0, "bpillar": -1.0, "hip": 0.52, "seat_x": 0.37, "arch_gap": 0.05,
	"cladding": false, "black_pillars": true, "spoiler": 0, "lightbar": "", "taxi": false,
	"livery": "", "pushbar": false, "exhausts": 1, "sedan_c": true, "bed": [], "cab_end": -1.0,
	"box": [], "rims": 0, "two_tone": false,
	"mass": 1500.0, "power": 140.0, "torque": 250.0, "idle": 850.0, "redline": 6500.0,
	"gears": [3.5, 2.1, 1.4, 1.0, 0.8, 0.65], "final": 3.6, "drive": Drive.FWD, "cda": 0.66,
	"downforce": 0.0, "grip": 1.0, "brake": 1.0, "steer": 36.0, "freq": 1.45, "damp": 0.34,
	"travel": 0.17, "cog": 0.55, "arb": 0.6, "siren": false, "engine": "i4",
}

const SPECS := {
	"velo": {"name": "Aurex Velo", "class": "Sports", "brand": "Aurex", "price": 118000, "doors": 2, "seats": 2,
		"L": 4.45, "W": 1.9, "H": 1.27, "wb": 2.6, "fo": 0.98, "track": 1.62, "wr": 0.345, "tw": 0.265,
		"clear": 0.12, "belt": [0.84, 0.9], "hood": 0.64, "nose": 0.13, "deck": 0.93, "tail": 0.88,
		"ws0": 1.42, "ws1": 2.28, "r1": 2.9, "bk": 3.98, "tumble": 0.72, "crown": 0.05,
		"corner_f": [0.38, 0.32], "corner_r": [0.3, 0.26], "flare": 0.035, "glass_end": 3.05, "hip": 0.36,
		"seat_x": 0.38, "spoiler": 1, "exhausts": 2, "sedan_c": true, "arch_gap": 0.035, "rims": 1,
		"mass": 1480.0, "power": 331.0, "torque": 530.0, "redline": 7500.0,
		"gears": [3.6, 2.4, 1.75, 1.35, 1.08, 0.88, 0.72], "final": 3.4, "drive": Drive.RWD, "cda": 0.62,
		"downforce": 0.9, "grip": 1.12, "brake": 1.15, "steer": 34.0, "freq": 1.8, "damp": 0.4,
		"travel": 0.13, "cog": 0.46, "arb": 0.8, "engine": "v8"},
	"kestrel": {"name": "Kestrel GT-R", "class": "Super", "brand": "Kestrel", "price": 385000, "doors": 2, "seats": 2,
		"L": 4.6, "W": 2.0, "H": 1.14, "wb": 2.7, "fo": 1.02, "track": 1.7, "wr": 0.355, "tw": 0.3,
		"clear": 0.1, "belt": [0.76, 0.9], "hood": 0.54, "nose": 0.12, "deck": 0.93, "tail": 0.9,
		"ws0": 1.18, "ws1": 2.08, "r1": 2.62, "bk": 3.82, "tumble": 0.68, "crown": 0.06,
		"corner_f": [0.45, 0.4], "corner_r": [0.34, 0.3], "flare": 0.05, "glass_end": 2.7, "hip": 0.3,
		"seat_x": 0.36, "spoiler": 2, "exhausts": 2, "arch_gap": 0.03, "rims": 2,
		"mass": 1520.0, "power": 520.0, "torque": 770.0, "redline": 8500.0,
		"gears": [3.4, 2.3, 1.75, 1.4, 1.15, 0.95, 0.8], "final": 3.3, "drive": Drive.AWD, "cda": 0.66,
		"downforce": 1.7, "grip": 1.2, "brake": 1.3, "steer": 32.0, "freq": 2.0, "damp": 0.42,
		"travel": 0.11, "cog": 0.4, "arb": 0.9, "engine": "v12"},
	"vantor": {"name": "Vantor Sedan", "class": "Sedan", "brand": "Vantor", "price": 34000, "doors": 4, "seats": 4,
		"L": 4.88, "W": 1.84, "H": 1.45, "wb": 2.84, "fo": 0.98, "track": 1.58, "wr": 0.33, "tw": 0.225,
		"clear": 0.15, "belt": [0.98, 1.03], "hood": 0.8, "deck": 1.04, "tail": 0.99,
		"ws0": 1.52, "ws1": 2.3, "r1": 3.45, "bk": 4.05, "glass_end": 3.78, "bpillar": 2.86,
		"mass": 1540.0, "power": 150.0, "torque": 260.0, "redline": 6500.0, "final": 3.6, "drive": Drive.FWD,
		"cda": 0.62, "grip": 0.98, "brake": 1.0, "steer": 36.0, "freq": 1.4, "damp": 0.32, "cog": 0.55},
	"pico": {"name": "Solara Pico", "class": "Compact", "brand": "Solara", "price": 19500, "doors": 4, "seats": 4,
		"L": 4.06, "W": 1.76, "H": 1.48, "wb": 2.56, "fo": 0.84, "track": 1.53, "wr": 0.315, "tw": 0.205,
		"clear": 0.15, "belt": [0.97, 1.02], "hood": 0.82, "deck": 1.02, "tail": 0.98,
		"ws0": 1.22, "ws1": 2.0, "r1": 3.5, "bk": 3.94, "tumble": 0.82, "glass_end": 3.72, "bpillar": 2.42,
		"sedan_c": false, "corner_f": [0.3, 0.24], "corner_r": [0.16, 0.18], "hip": 0.55,
		"mass": 1180.0, "power": 85.0, "torque": 200.0, "redline": 6300.0, "gears": [3.6, 2.0, 1.35, 1.0, 0.8],
		"final": 3.9, "drive": Drive.FWD, "cda": 0.66, "grip": 0.95, "brake": 0.95, "steer": 38.0, "freq": 1.5},
	"terra": {"name": "Brava Terra", "class": "SUV", "brand": "Brava", "price": 52000, "doors": 4, "seats": 4,
		"L": 4.78, "W": 1.93, "H": 1.74, "wb": 2.86, "fo": 0.92, "track": 1.64, "wr": 0.38, "tw": 0.255,
		"clear": 0.21, "belt": [1.13, 1.19], "hood": 1.0, "nose": 0.14, "deck": 1.2, "tail": 1.14,
		"ws0": 1.42, "ws1": 2.16, "r1": 4.3, "bk": 4.64, "tumble": 0.86, "glass_end": 4.45, "bpillar": 2.78,
		"sedan_c": false, "corner_r": [0.16, 0.18], "hip": 0.72, "seat_x": 0.39, "cladding": true, "arch_gap": 0.07,
		"mass": 2080.0, "power": 250.0, "torque": 450.0, "redline": 6200.0,
		"gears": [4.7, 3.1, 2.1, 1.67, 1.29, 1.0, 0.84, 0.67], "final": 3.2, "drive": Drive.AWD, "cda": 0.95,
		"grip": 0.95, "brake": 0.95, "steer": 35.0, "freq": 1.3, "damp": 0.36, "travel": 0.2, "cog": 0.68, "engine": "v6"},
	"ridge": {"name": "Monarch Ridge", "class": "Pickup", "brand": "Monarch", "price": 47000, "doors": 4, "seats": 4,
		"L": 5.62, "W": 2.03, "H": 1.92, "wb": 3.68, "fo": 0.98, "track": 1.72, "wr": 0.42, "tw": 0.27,
		"clear": 0.24, "belt": [1.3, 1.32], "hood": 1.22, "nose": 0.16, "deck": 1.33, "tail": 1.3,
		"ws0": 1.62, "ws1": 2.3, "r1": 3.32, "bk": 3.46, "tumble": 0.88, "glass_end": 3.36, "bpillar": 2.6,
		"sedan_c": false, "corner_f": [0.22, 0.18], "corner_r": [0.08, 0.08], "hip": 0.88, "seat_x": 0.4,
		"bed": [3.52, 1.33, 0.98], "cladding": true, "arch_gap": 0.08, "crown": 0.02,
		"mass": 2350.0, "power": 290.0, "torque": 560.0, "redline": 5800.0, "gears": [4.5, 2.9, 1.9, 1.45, 1.0, 0.75],
		"final": 3.55, "drive": Drive.RWD, "cda": 1.25, "grip": 0.9, "brake": 0.9, "steer": 34.0, "freq": 1.2,
		"damp": 0.36, "travel": 0.22, "cog": 0.78, "engine": "v8"},
	"cab": {"name": "Vantor Cab", "class": "Service", "brand": "Vantor", "price": 0, "base": "vantor",
		"taxi": true, "paint": Color(0.96, 0.74, 0.08)},
	"police": {"name": "Vantor Interceptor", "class": "Emergency", "brand": "Vantor", "price": 0, "base": "vantor",
		"lightbar": "police", "livery": "police", "pushbar": true, "siren": true, "paint": Color(0.06, 0.06, 0.07),
		"paint2": Color(0.95, 0.95, 0.96), "power": 230.0, "torque": 380.0, "drive": Drive.AWD, "grip": 1.03,
		"brake": 1.08, "engine": "v6", "rims": 3},
	"police_suv": {"name": "Brava Pursuit", "class": "Emergency", "brand": "Brava", "price": 0, "base": "terra",
		"lightbar": "police", "livery": "police", "pushbar": true, "siren": true, "paint": Color(0.06, 0.06, 0.07),
		"paint2": Color(0.95, 0.95, 0.96), "power": 300.0, "torque": 540.0, "grip": 1.0, "brake": 1.05, "rims": 3},
	"cargo": {"name": "Tessaro Cargo", "class": "Van", "brand": "Tessaro", "price": 29000, "doors": 2, "seats": 2,
		"L": 5.4, "W": 2.02, "H": 2.35, "wb": 3.3, "fo": 0.95, "track": 1.7, "wr": 0.36, "tw": 0.235,
		"clear": 0.18, "belt": [1.15, 1.2], "hood": 1.0, "nose": 0.14, "deck": 1.2, "tail": 1.15,
		"ws0": 0.98, "ws1": 1.72, "r1": 5.28, "bk": 5.36, "tumble": 0.94, "gh_inset": 0.95, "glass_end": 1.95,
		"sedan_c": false, "corner_f": [0.3, 0.3], "corner_r": [0.08, 0.1], "hip": 0.92, "seat_x": 0.45,
		"crown": 0.02, "arch_gap": 0.06,
		"mass": 2300.0, "power": 120.0, "torque": 380.0, "redline": 4800.0, "gears": [4.1, 2.4, 1.5, 1.0, 0.8, 0.65],
		"final": 3.9, "drive": Drive.RWD, "cda": 1.9, "grip": 0.85, "brake": 0.85, "steer": 36.0, "freq": 1.3,
		"damp": 0.36, "travel": 0.18, "cog": 0.85, "engine": "diesel"},
	"ambulance": {"name": "Tessaro Medic", "class": "Emergency", "brand": "Tessaro", "price": 0, "base": "cargo",
		"body": Body.TRUCK, "H": 2.7, "cab_end": 2.35, "box": [2.4, 5.45, 2.78, 2.08], "lightbar": "ambulance",
		"livery": "ambulance", "siren": true, "paint": Color(0.97, 0.97, 0.97), "paint2": Color(0.86, 0.2, 0.08),
		"L": 5.6, "glass_end": 1.95, "mass": 3100.0, "power": 140.0},
	"bus": {"name": "Metro Citiline", "class": "Bus", "brand": "Metro", "price": 0, "body": Body.BUS, "doors": 2,
		"seats": 1, "L": 12.0, "W": 2.55, "H": 3.15, "wb": 5.95, "fo": 2.7, "track": 2.1, "wr": 0.5, "tw": 0.3,
		"clear": 0.28, "belt": [1.2, 1.2], "hood": 1.1, "nose": 0.1, "deck": 1.2, "tail": 1.15,
		"ws0": 0.06, "ws1": 0.32, "r1": 11.85, "bk": 11.96, "tumble": 0.97, "gh_inset": 0.985, "crown": 0.03,
		"corner_f": [0.25, 0.25], "corner_r": [0.2, 0.2], "glass_end": 11.6, "hip": 1.25, "seat_x": 0.75,
		"sedan_c": false, "black_pillars": true, "livery": "bus", "paint": Color(0.92, 0.93, 0.94),
		"paint2": Color(0.1, 0.45, 0.62), "arch_gap": 0.08,
		"mass": 12500.0, "power": 220.0, "torque": 1200.0, "redline": 2600.0, "idle": 600.0,
		"gears": [3.4, 1.9, 1.4, 1.0, 0.75], "final": 5.2, "drive": Drive.RWD, "cda": 6.5, "grip": 0.8,
		"brake": 0.7, "steer": 42.0, "freq": 1.1, "damp": 0.4, "travel": 0.16, "cog": 1.1, "engine": "diesel"},
	"boxtruck": {"name": "Hauler 7500", "class": "Truck", "brand": "Atlas", "price": 0, "body": Body.TRUCK,
		"doors": 2, "seats": 2, "L": 8.0, "W": 2.5, "H": 3.5, "wb": 4.6, "fo": 1.25, "track": 2.0, "wr": 0.48,
		"tw": 0.28, "clear": 0.3, "belt": [1.55, 1.55], "hood": 1.25, "nose": 0.12, "deck": 1.55, "tail": 1.5,
		"ws0": 0.32, "ws1": 0.82, "r1": 2.14, "bk": 2.2, "tumble": 0.92, "gh_inset": 0.95, "glass_end": 1.7,
		"roof_f": 2.75, "roof_r": 2.78, "cab_end": 2.22, "box": [2.35, 7.95, 3.5, 2.5], "sedan_c": false,
		"corner_f": [0.25, 0.25], "corner_r": [0.05, 0.05], "hip": 1.45, "seat_x": 0.58, "crown": 0.02,
		"paint": Color(0.9, 0.9, 0.9), "arch_gap": 0.08,
		"mass": 7800.0, "power": 180.0, "torque": 800.0, "redline": 2800.0, "idle": 600.0,
		"gears": [5.0, 3.0, 1.9, 1.3, 1.0, 0.78], "final": 4.6, "drive": Drive.RWD, "cda": 7.0, "grip": 0.8,
		"brake": 0.75, "steer": 40.0, "freq": 1.1, "damp": 0.42, "travel": 0.16, "cog": 1.2, "engine": "diesel"},
	"firetruck": {"name": "Atlas Fire Engine", "class": "Emergency", "brand": "Atlas", "price": 0, "base": "boxtruck",
		"L": 9.4, "wb": 4.9, "fo": 1.5, "H": 3.3, "r1": 3.1, "bk": 3.16, "cab_end": 3.18, "glass_end": 2.85,
		"bpillar": 1.75, "doors": 4, "box": [3.25, 9.35, 3.05, 2.5], "lightbar": "fire", "livery": "fire",
		"siren": true, "paint": Color(0.72, 0.05, 0.05), "paint2": Color(0.95, 0.95, 0.95), "roof_f": 3.0,
		"roof_r": 3.02, "mass": 14000.0, "power": 330.0, "torque": 1500.0},
	"vela": {"name": "Vela 900 R", "class": "Motorcycle", "brand": "Vela", "price": 16500, "body": Body.BIKE,
		"doors": 0, "seats": 1, "L": 2.08, "W": 0.74, "H": 1.15, "wb": 1.42, "fo": 0.36, "track": 0.0,
		"wr": 0.31, "tw": 0.18, "clear": 0.13, "hip": 0.88,
		"mass": 280.0, "power": 85.0, "torque": 98.0, "idle": 1300.0, "redline": 11500.0,
		"gears": [2.6, 1.9, 1.55, 1.3, 1.13, 1.0], "final": 5.0, "drive": Drive.RWD, "cda": 0.36,
		"grip": 1.1, "brake": 1.0, "steer": 30.0, "freq": 1.8, "damp": 0.45, "travel": 0.12, "cog": 0.62,
		"engine": "bike"},
	"marlin": {"name": "Marlin 26", "class": "Boat", "brand": "Marlin", "price": 89000, "body": Body.BOAT,
		"doors": 0, "seats": 2, "L": 7.8, "W": 2.55, "H": 1.7, "mass": 2300.0, "power": 260.0,
		"redline": 5800.0, "hip": 0.95, "engine": "boat", "paint2": Color(0.93, 0.93, 0.92)},
	"jetski": {"name": "Riptide RX", "class": "Boat", "brand": "Riptide", "price": 14500, "body": Body.BOAT,
		"doors": 0, "seats": 2, "L": 3.3, "W": 1.18, "H": 1.1, "mass": 420.0, "power": 95.0, "idle": 1500.0,
		"redline": 7800.0, "hip": 0.66, "engine": "boat", "jet": true, "turn": 1.5, "yaw_damp": 0.0,
		"paint2": Color(0.96, 0.96, 0.95), "paints": [Color(0.9, 0.12, 0.3), Color(0.1, 0.55, 0.85), Color(0.95, 0.75, 0.1), Color(0.12, 0.8, 0.5), Color(0.08, 0.08, 0.1)]},
	"cruiser": {"name": "Solvane 40 Sport", "class": "Boat", "brand": "Solvane", "price": 520000, "body": Body.BOAT,
		"doors": 0, "seats": 2, "L": 12.6, "W": 3.85, "H": 3.0, "mass": 9500.0, "power": 520.0, "idle": 700.0,
		"redline": 3800.0, "hip": 0.95, "engine": "boat", "fly": false, "buoy_d": 0.42, "yaw_damp": 6.0,
		"paint2": Color(0.94, 0.94, 0.93), "paints": [Color(0.95, 0.95, 0.94), Color(0.12, 0.14, 0.17), Color(0.66, 0.68, 0.7), Color(0.05, 0.13, 0.3)]},
	"yacht": {"name": "Solvane 52 Fly", "class": "Boat", "brand": "Solvane", "price": 1450000, "body": Body.BOAT,
		"doors": 0, "seats": 4, "L": 15.9, "W": 4.5, "H": 5.0, "mass": 24000.0, "power": 820.0, "idle": 600.0,
		"redline": 2500.0, "hip": 0.95, "engine": "diesel", "fly": true, "buoy_d": 0.5, "yaw_damp": 10.0,
		"paint2": Color(0.94, 0.94, 0.93), "paints": [Color(0.95, 0.95, 0.94), Color(0.04, 0.09, 0.2), Color(0.2, 0.22, 0.25), Color(0.62, 0.64, 0.66)]},
	# aircraft: "power" drives the rotor / propeller (kW), "thrust" is the static thrust (N), wing
	# area "wing_s" (m2), lift slope "cla" (per rad) from "cl0" up to the stall angle "stall" (deg),
	# drag "cd0" + "k" CL2; "vmax" (km/h) is what the dealer lists
	"vireo": {"name": "Aerivo H4 Vireo", "class": "Aircraft", "brand": "Aerivo", "price": 985000, "body": Body.HELI,
		"doors": 2, "seats": 2, "L": 9.9, "W": 2.3, "H": 3.3, "mass": 1650.0, "power": 480.0, "idle": 0.0,
		"redline": 1.0, "engine": "rotor", "vmax": 235.0, "cda": 3.0, "grip": 1.4, "brake": 1.6, "steer": 0.0,
		"freq": 2.4, "damp": 0.55, "travel": 0.09, "arb": 0.0, "hip": 0.9,
		"paint2": Color(0.1, 0.1, 0.11), "paints": [Color(0.92, 0.92, 0.93), Color(0.05, 0.12, 0.3), Color(0.62, 0.05, 0.06), Color(0.12, 0.13, 0.14), Color(0.95, 0.62, 0.08)]},
	"linnet": {"name": "Aerivo P2 Linnet", "class": "Aircraft", "brand": "Aerivo", "price": 420000, "body": Body.PLANE,
		"doors": 2, "seats": 3, "L": 8.3, "W": 11.0, "H": 2.9, "mass": 1100.0, "power": 135.0, "thrust": 3300.0,
		"idle": 0.0, "redline": 1.0, "engine": "prop", "vmax": 235.0, "wing_s": 16.2, "cl0": 0.32, "cla": 5.0,
		"stall": 15.0, "cd0": 0.034, "k": 0.055, "grip": 1.0, "brake": 0.5, "steer": 32.0, "freq": 1.7,
		"damp": 0.5, "travel": 0.14, "arb": 0.0, "hip": 0.9,
		"paint2": Color(0.62, 0.05, 0.06), "paints": [Color(0.95, 0.95, 0.94), Color(0.93, 0.9, 0.82)]},
	"corsa": {"name": "Aerivo J7 Corsa", "class": "Aircraft", "brand": "Aerivo", "price": 6800000, "body": Body.PLANE,
		"doors": 1, "seats": 2, "L": 16.6, "W": 15.6, "H": 4.9, "mass": 8400.0, "power": 0.0, "thrust": 30000.0,
		"jet": true, "idle": 0.0, "redline": 1.0, "engine": "jet", "vmax": 780.0, "wing_s": 31.0, "cl0": 0.45,
		"cla": 5.2, "stall": 16.0, "cd0": 0.022, "k": 0.045, "grip": 1.0, "brake": 0.9, "steer": 40.0,
		"freq": 1.5, "damp": 0.5, "travel": 0.2, "arb": 0.0, "hip": 0.9,
		"paint2": Color(0.08, 0.12, 0.22), "paints": [Color(0.95, 0.95, 0.95), Color(0.78, 0.79, 0.8)]},
}

const COLORS := [
	Color(0.92, 0.92, 0.93), Color(0.04, 0.04, 0.05), Color(0.56, 0.57, 0.59), Color(0.3, 0.31, 0.33),
	Color(0.58, 0.04, 0.05), Color(0.04, 0.13, 0.38), Color(0.08, 0.22, 0.15), Color(0.74, 0.7, 0.62),
	Color(0.85, 0.38, 0.04), Color(0.95, 0.76, 0.08), Color(0.2, 0.4, 0.62), Color(0.36, 0.08, 0.24),
	Color(0.76, 0.77, 0.79), Color(0.12, 0.14, 0.17), Color(0.5, 0.0, 0.02), Color(0.03, 0.3, 0.42)]

static var _cache := {}


## Resolved spec (defaults + base model + overrides), cached.
static func get_spec(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var src: Dictionary = SPECS.get(id, SPECS["vantor"])
	var s := BASE.duplicate(true)
	if src.has("base"):
		s.merge(get_spec(src["base"]), true)
	s.merge(src, true)
	s["id"] = id
	if s["roof_f"] < 0.0:
		s["roof_f"] = s["H"]
	if s["roof_r"] < 0.0:
		s["roof_r"] = s["H"] - 0.03
	if s["bpillar"] < 0.0:
		s["bpillar"] = lerpf(s["ws1"], s["glass_end"], 0.62) if s["doors"] == 2 else lerpf(s["ws0"], s["glass_end"], 0.5)
	_cache[id] = s
	return s


static func is_aircraft(id: String) -> bool:
	var b := int(get_spec(id)["body"])
	return b == Body.HELI or b == Body.PLANE


static func ids() -> PackedStringArray:
	return PackedStringArray(SPECS.keys())


static func top_speed_kmh(id: String) -> float:
	var s := get_spec(id)
	if s.has("vmax"):
		return float(s["vmax"])
	if int(s["body"]) == Body.BOAT:
		# thrust power 0.62 P against the hull drag of Vehicle._boat_forces
		var pb: float = s["power"] * 1000.0 * 0.62
		var k: float = s["mass"] / 2300.0
		var vb := 20.0
		for i in 40:
			var f := k * (8.0 * vb * vb * vb + 50.0 * vb * vb) - pb
			var df := k * (24.0 * vb * vb + 100.0 * vb)
			vb = maxf(1.0, vb - f / df)
		return vb * 3.6
	var p: float = s["power"] * 1000.0 * 0.85
	# drag power + rolling resistance = engine power (solve by iteration)
	var v := 30.0
	for i in 30:
		var need: float = 0.5 * 1.225 * s["cda"] * v * v * v + 0.012 * s["mass"] * 9.81 * v
		v *= pow(p / need, 0.33)
	var gears: Array = s["gears"]
	var gear_max: float = s["redline"] * TAU / 60.0 / (gears[gears.size() - 1] * s["final"]) * s.get("wr", 0.33)
	return minf(v, gear_max) * 3.6
