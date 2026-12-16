class_name EngineAudio
extends Node3D
## Engine sound of one vehicle: two synthesised loops per engine type (tools/audio/engine_synth.py),
## eng_<type>_on.wav for the throttle open (harder, brighter pulses) and eng_<type>_off.wav for the
## throttle closed. Each loop is recorded at a firing frequency in the middle of its type's range, so
## the pitch stays within about 0.45x-2.2x. Both follow the engine speed and are blended by load.
## Every model also gets its own detune and tone, so cars of the same engine type differ too.
## The player's vehicle plays through the Engine bus, whose low-pass opens with the load; other
## vehicles play positionally and only a few at a time (the nearest are picked by Vehicle).

const MAX_OTHERS := 2       # positional engines besides the player's

# firing frequency (Hz) each type's loops were made at (printed by engine_synth.py)
const REFS := {"v8": 134.966, "v6": 150.000, "i4": 175.000, "v12": 219.950, "diesel": 91.971, "bike": 170.270, "boat": 109.975}

# per engine type: firing frequency at idle and at the redline (Hz), tone (scales the low-pass), level (dB)
const PROFILES := {
	"v8": [62.0, 295.0, 0.9, 0.0],
	"v6": [70.0, 330.0, 1.0, -1.0],
	"i4": [80.0, 380.0, 1.1, -2.0],
	"v12": [100.0, 470.0, 1.25, -1.0],
	"diesel": [44.0, 180.0, 0.7, -1.0],
	"bike": [80.0, 370.0, 1.3, -1.0],
	"boat": [50.0, 235.0, 0.75, -1.0],
}

static var others := 0
static var _cache := {}

var v: Vehicle
var positional := false
var _on: Node
var _off: Node
var _prof: Array = PROFILES["i4"]
var _detune := 1.0
var _kind := "i4"
var _ref := 175.0
var _tone := 1.0
var _load := 0.0
var _gain := 0.0            # fades the whole engine in and out
var _bounce := 0.0


static func _stream(kind: String, on: bool) -> AudioStream:
	var key := kind + ("_on" if on else "_off")
	if not _cache.has(key):
		var w := load("res://assets/audio/eng_%s.wav" % key) as AudioStreamWAV
		if w and w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(w.get_length() * w.mix_rate)
		_cache[key] = w
	return _cache[key]


func _init(p_vehicle: Vehicle, p_positional: bool) -> void:
	v = p_vehicle
	positional = p_positional
	name = "EngineAudio"
	if positional:
		others += 1


func _ready() -> void:
	var id := String(v.spec.get("id", ""))
	_kind = String(v.spec.get("engine", "i4"))
	if not PROFILES.has(_kind):
		_kind = "i4"
	_prof = PROFILES[_kind]
	_ref = REFS[_kind]
	# a model's own voice: a few per cent of pitch and tone from its name
	var h := absi(hash(id))
	_detune = 1.0 + ((h % 1000) / 1000.0 - 0.5) * 0.2
	_tone = 1.0 + (((h / 1000) % 1000) / 1000.0 - 0.5) * 0.4
	_on = _player(_stream(_kind, true))
	_off = _player(_stream(_kind, false))


func _exit_tree() -> void:
	if positional:
		others -= 1


func _player(s: AudioStream) -> Node:
	var p: Node
	if positional:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = Audio.SFX_BUS
		p3.unit_size = 9.0
		p3.max_distance = 70.0
		p3.attenuation_filter_cutoff_hz = 1800.0
		p3.attenuation_filter_db = -18.0
		p3.panning_strength = 0.7
		p = p3
	else:
		var p2 := AudioStreamPlayer.new()
		p2.bus = Audio.ENGINE_BUS
		p = p2
	p.set("stream", s)
	p.set("volume_db", -80.0)
	add_child(p)
	return p


## Tests: the current mix.
func describe() -> String:
	return "on %.2f/%.0fdB off %.2f/%.0fdB load %.2f" % [_on.get("pitch_scale"), _on.get("volume_db"), _off.get("pitch_scale"), _off.get("volume_db"), _load]


## The sound has faded out (the vehicle may drop this node).
func silent() -> bool:
	return _gain <= 0.0


## Called every physics tick by the vehicle; `active` false fades the engine out.
func update(dt: float, active: bool) -> void:
	var running := active and v.engine_on and not v.wrecked and v.rpm > 50.0
	_gain = move_toward(_gain, 1.0 if running else 0.0, dt * (3.0 if running else 1.6))
	if _gain <= 0.0:
		for p: Node in [_on, _off]:
			if p.get("playing"):
				p.call("stop")
		return
	var idle := float(v.spec.get("idle", 850.0))
	var red := float(v.spec.get("redline", 6500.0))
	var x := clampf((v.rpm - idle) / maxf(red - idle, 1.0), 0.0, 1.05)
	var hz := lerpf(_prof[0], _prof[1], pow(x, 0.85)) * _detune
	# the load: throttle pulling (or revving against the brakes); a gear change cuts it briefly
	var want := clampf(v.load_k, 0.0, 1.0)
	if v.shifting():
		want *= 0.35
	_load = move_toward(_load, want, dt * (7.0 if want > _load else 3.5))
	# rev limiter: the engine speed bounces off the cut
	var lim := 1.0
	if x > 0.95 and _load > 0.5:
		_bounce = fmod(_bounce + dt * 13.0, 1.0)
		lim = 1.0 - 0.04 * _bounce
	else:
		_bounce = 0.0
	hz *= lim
	# the open-throttle loop takes over as the load rises
	var on_w := sqrt(_load)
	var off_w := 1.0 - 0.8 * on_w
	var lvl := float(_prof[3]) + lerpf(-9.0, 0.0, clampf(0.45 * x + 0.55 * _load, 0.0, 1.0)) - (11.0 if positional else 6.0)
	var g := _gain * (0.82 + 0.18 * lim)
	_mix(_on, hz / _ref, lvl, on_w * g)
	_mix(_off, hz / _ref, lvl, off_w * g)
	if not positional and Audio.engine_lp:
		var open := clampf(0.2 + 0.55 * _load + 0.35 * x, 0.0, 1.0)
		Audio.engine_lp.cutoff_hz = lerpf(550.0, 3800.0, open * open) * float(_prof[2]) * _tone


func _mix(p: Node, pitch: float, lvl_db: float, w: float) -> void:
	if w <= 0.003:
		if p.get("playing"):
			p.call("stop")
		return
	p.set("pitch_scale", clampf(pitch, 0.25, 3.5))
	p.set("volume_db", lvl_db + linear_to_db(w))
	if not p.get("playing"):
		p.call("play", randf() * 0.3)
