class_name AircraftAudio
extends Node3D
## Engine sound of a helicopter or plane: one synthesised loop per engine type (rotor slap,
## piston engine and propeller, jet roar; tools/audio/aircraft_loops.py) pitched with the rotor /
## engine speed and louder under load. The player's aircraft plays through the Engine bus, others
## positionally (heard much further than cars).

const LOOPS := {"rotor": "res://assets/audio/rotor.wav", "prop": "res://assets/audio/prop.wav", "jet": "res://assets/audio/jet.wav"}
# pitch at zero / full engine speed, level (dB)
const PROFILES := {"rotor": [0.32, 1.0, -2.0], "prop": [0.38, 1.05, -3.0], "jet": [0.42, 1.08, -2.0]}

static var _streams := {}

var v: Vehicle
var positional := false
var _p: Node
var _prof: Array = PROFILES["rotor"]
var _gain := 0.0
var _load := 0.0
var _detune := 1.0


func _init(p_vehicle: Vehicle, p_positional: bool) -> void:
	v = p_vehicle
	positional = p_positional
	name = "AircraftAudio"


func _ready() -> void:
	var kind := String(v.spec.get("engine", "rotor"))
	if not LOOPS.has(kind):
		kind = "rotor"
	_prof = PROFILES[kind]
	if not _streams.has(kind):
		var s: AudioStreamWAV = load(LOOPS[kind])
		if s and s.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			s.loop_end = int(s.get_length() * s.mix_rate)
		_streams[kind] = s
	_detune = 1.0 + ((absi(hash(String(v.spec.get("id", "")))) % 1000) / 1000.0 - 0.5) * 0.06
	if positional:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = Audio.SFX_BUS
		p3.unit_size = 26.0
		p3.max_distance = 420.0
		p3.attenuation_filter_cutoff_hz = 4000.0
		p3.attenuation_filter_db = -14.0
		p3.panning_strength = 0.6
		_p = p3
	else:
		var p2 := AudioStreamPlayer.new()
		p2.bus = Audio.ENGINE_BUS
		_p = p2
	_p.set("stream", _streams[kind])
	_p.set("volume_db", -80.0)
	add_child(_p)


func silent() -> bool:
	return _gain <= 0.0


## Called every physics tick by the vehicle; `active` false fades the sound out.
func update(dt: float, active: bool) -> void:
	var run := active and not v.wrecked and v.spool > 0.02
	_gain = move_toward(_gain, 1.0 if run else 0.0, dt * (2.0 if run else 1.2))
	if _gain <= 0.0:
		if _p.get("playing"):
			_p.call("stop")
		return
	_load = move_toward(_load, clampf(v.load_k, 0.0, 1.0), dt * 2.5)
	var sp := clampf(v.spool, 0.0, 1.0)
	var pitch := lerpf(_prof[0], _prof[1], sp) * _detune * (1.0 + 0.04 * _load)
	var lvl := float(_prof[2]) + lerpf(-16.0, 0.0, sqrt(sp)) + _load * 2.5 + linear_to_db(maxf(_gain, 0.001))
	if not positional:
		lvl -= 3.0
		Audio.engine_lp.cutoff_hz = lerpf(2500.0, 9000.0, sp * (0.7 + 0.3 * _load))
	_p.set("pitch_scale", maxf(pitch, 0.05))
	_p.set("volume_db", lvl)
	if not _p.get("playing"):
		_p.call("play", randf() * 0.9)
