class_name TrafficSignals
extends RefCounted
## Shared traffic-light timing. Every signalised junction runs the same 32 s cycle with its
## own offset: north-south approaches get green first, east-west second, with an all-red gap.

enum { GREEN, YELLOW, RED }
const CYCLE := 32.0
const COLORS := [Color(1.0, 0.09, 0.05), Color(1.0, 0.55, 0.04), Color(0.12, 1.0, 0.5)]

static var time := 0.0   # advanced by the world clock (pauses with the game)


static func offset(node: int) -> float:
	return float((node * 7919) % 97) / 97.0 * CYCLE


## State for traffic arriving on a road along `axis` (0 = north-south road, 1 = east-west road).
static func state(node: int, axis: int) -> int:
	var t := fmod(time + offset(node), CYCLE)
	if axis == 0:
		if t < 12.0:
			return GREEN
		if t < 15.0:
			return YELLOW
		return RED
	if t >= 16.0 and t < 28.0:
		return GREEN
	if t >= 28.0 and t < 31.0:
		return YELLOW
	return RED


## Seconds until the given approach turns green (0 when green now).
static func wait_time(node: int, axis: int) -> float:
	var t := fmod(time + offset(node), CYCLE)
	var g0 := 0.0 if axis == 0 else 16.0
	var g1 := 12.0 if axis == 0 else 28.0
	if t >= g0 and t < g1:
		return 0.0
	return fposmod(g0 - t, CYCLE)


## Lamp k of a head (0 red, 1 amber, 2 green) is lit?
static func lamp_on(node: int, axis: int, k: int) -> bool:
	var s := state(node, axis)
	return (k == 0 and s == RED) or (k == 1 and s == YELLOW) or (k == 2 and s == GREEN)


## Pedestrians may cross the road along `axis` while the crossing traffic is stopped.
static func walk_ok(node: int, road_axis: int) -> bool:
	return state(node, road_axis) == RED and state(node, 1 - road_axis) != YELLOW


## Seconds of pedestrian phase left for crossing the road along `road_axis` (0 if not walking now).
static func walk_left(node: int, road_axis: int) -> float:
	var base := fmod(time + offset(node), CYCLE)
	var k := 0
	while k < 64:
		if not _walk_at(fmod(base + k * 0.5, CYCLE), road_axis):
			return k * 0.5
		k += 1
	return 32.0


static func _state_at(t: float, axis: int) -> int:
	if axis == 0:
		return GREEN if t < 12.0 else (YELLOW if t < 15.0 else RED)
	if t >= 16.0 and t < 28.0:
		return GREEN
	if t >= 28.0 and t < 31.0:
		return YELLOW
	return RED


static func _walk_at(t: float, road_axis: int) -> bool:
	return _state_at(t, road_axis) == RED and _state_at(t, 1 - road_axis) != YELLOW
