extends Node
## Audio front-end. Weather ambience: a recorded rain loop, wind, and thunder that arrives
## after the flash (sound travels 343 m/s). Indoors, in tunnels and inside cars the weather is
## muffled through a low-pass on its bus; in a car the rain drums on the roof (louder, duller).
## Engines play through their own bus (EngineAudio). (Other sound effects are routed through
## play_at / play_ui, which are wired up later.)

const SFX_BUS := "SFX"
const WEATHER_BUS := "Weather"
const ENGINE_BUS := "Engine"
const SPEED_OF_SOUND := 343.0

var _rain: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _thunder: Array[AudioStreamPlayer] = []
var _thunder_streams: Array[AudioStream] = []
var _thunder_next := 0
var _lp: AudioEffectLowPassFilter
var _cutoff := 20000.0
var engine_lp: AudioEffectLowPassFilter     # tone of the player's engine (EngineAudio)
var _lin := {}            # player -> current linear volume


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	_rain = _loop("res://assets/audio/rain.ogg")
	_wind = _loop("res://assets/audio/wind.ogg")
	for n in ["thunder_near", "thunder_mid", "thunder_far"]:
		_thunder_streams.append(load("res://assets/audio/%s.ogg" % n))
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = WEATHER_BUS
		add_child(p)
		_thunder.append(p)
	Settings.changed.connect(_apply_volumes)
	_apply_volumes()


func _setup_buses() -> void:
	if AudioServer.get_bus_index(SFX_BUS) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, SFX_BUS)
		AudioServer.set_bus_send(i, "Master")
	if AudioServer.get_bus_index(WEATHER_BUS) < 0:
		AudioServer.add_bus()
		var w := AudioServer.bus_count - 1
		AudioServer.set_bus_name(w, WEATHER_BUS)
		AudioServer.set_bus_send(w, SFX_BUS)
		_lp = AudioEffectLowPassFilter.new()
		_lp.cutoff_hz = _cutoff
		_lp.resonance = 0.5
		AudioServer.add_bus_effect(w, _lp)
	if AudioServer.get_bus_index(ENGINE_BUS) < 0:
		AudioServer.add_bus()
		var e := AudioServer.bus_count - 1
		AudioServer.set_bus_name(e, ENGINE_BUS)
		AudioServer.set_bus_send(e, SFX_BUS)
		engine_lp = AudioEffectLowPassFilter.new()
		engine_lp.cutoff_hz = 4000.0
		engine_lp.resonance = 0.6
		AudioServer.add_bus_effect(e, engine_lp)


func _apply_volumes() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(SFX_BUS), linear_to_db(maxf(Settings.sfx_vol, 0.0001)))


func _loop(path: String) -> AudioStreamPlayer:
	var s: AudioStream = load(path)
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = WEATHER_BUS
	p.volume_db = -80.0
	add_child(p)
	_lin[p] = 0.0
	return p


## Called every frame by WorldEnv. rain/wind 0..1; `muffle` 0 open air, 1 indoors.
func weather(rain: float, wind: float, muffle: float, in_car: bool, dt: float) -> void:
	var outside := 1.0 - muffle * 0.6
	# drizzle is a soft hiss, a downpour the full roar; in a car the drops drum on the roof
	var level := pow(clampf(rain * 1.5, 0.0, 1.0), 0.8)
	_fade(_rain, level * outside * (1.25 if in_car else 0.9), dt)
	_fade(_wind, (0.12 + smoothstep(0.3, 1.0, wind) * 0.6) * (1.0 - muffle * 0.75) * (0.6 if in_car else 1.0), dt)
	var want := lerpf(5500.0, 20000.0, smoothstep(0.15, 0.7, rain))
	if muffle > 0.0:
		want = minf(want, lerpf(20000.0, 700.0, muffle))
	if in_car:
		want = minf(want, 1100.0)
	_cutoff = lerpf(_cutoff, want, minf(1.0, dt * 4.0))
	if _lp:
		_lp.cutoff_hz = _cutoff


func _fade(p: AudioStreamPlayer, target: float, dt: float) -> void:
	var v: float = _lin[p]
	v = move_toward(v, target, dt * 0.6)
	_lin[p] = v
	if v <= 0.002:
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(v)
	if not p.playing:
		p.play(randf() * 4.0)


## A lightning strike `distance` metres away: the thunder arrives distance / 343 s later.
func thunder(distance: float) -> void:
	var delay := distance / SPEED_OF_SOUND
	get_tree().create_timer(delay, true).timeout.connect(_play_thunder.bind(distance))


func _play_thunder(distance: float) -> void:
	var p := _thunder[_thunder_next]
	_thunder_next = (_thunder_next + 1) % _thunder.size()
	var idx := 0 if distance < 700.0 else (1 if distance < 1500.0 else 2)
	p.stream = _thunder_streams[idx]
	p.volume_db = [-1.0, -4.0, -6.0][idx] - maxf(0.0, distance - 400.0) / 450.0
	p.pitch_scale = randf_range(0.88, 1.08)
	p.play()


func play_at(_name: String, _pos: Vector3, _vol_db := 0.0) -> void:
	pass


func play_ui(_name: String) -> void:
	pass
