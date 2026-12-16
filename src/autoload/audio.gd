extends Node
## Audio front-end. Weather ambience: a recorded rain loop, wind, and thunder that arrives
## after the flash (sound travels 343 m/s). Indoors, in tunnels and inside cars the weather is
## muffled through a low-pass on its bus; in a car the rain drums on the roof (louder, duller).
## Engines play through their own bus (EngineAudio). One-shot effects (crashes, cars passing by)
## play in 3D through play_at / play_on; the theme music plays on the Music bus.

const SFX_BUS := "SFX"
const WEATHER_BUS := "Weather"
const ENGINE_BUS := "Engine"
const SPEED_OF_SOUND := 343.0
const MUSIC_BUS := "Music"
const SFX := {"crash": "res://assets/audio/crash.ogg", "pass": "res://assets/audio/car_pass.ogg", "splash": "res://assets/audio/splash.ogg"}
const POOL := 8

var _rain: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _thunder: Array[AudioStreamPlayer] = []
var _thunder_streams: Array[AudioStream] = []
var _thunder_next := 0
var _lp: AudioEffectLowPassFilter
var _cutoff := 20000.0
var engine_lp: AudioEffectLowPassFilter     # tone of the player's engine (EngineAudio)
var _lin := {}            # player -> current linear volume
var _sfx := {}            # name -> AudioStream
var _pool: Array[AudioStreamPlayer3D] = []
var _music: AudioStreamPlayer
var _music_tw: Tween
var _follow := {}        # pooled player -> node it follows
var _chase: AudioStreamPlayer   # police-chase music: fades in while wanted, out once lost
var _chase_v := 0.0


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
	for k: String in SFX:
		_sfx[k] = load(SFX[k])
	for i in POOL:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = SFX_BUS
		p3.unit_size = 12.0
		p3.max_distance = 260.0
		p3.attenuation_filter_cutoff_hz = 6000.0
		p3.attenuation_filter_db = -12.0
		add_child(p3)
		_pool.append(p3)
	_music = AudioStreamPlayer.new()
	_music.bus = MUSIC_BUS
	var ms: AudioStreamOggVorbis = load("res://assets/audio/music_theme.ogg")
	ms.loop = true
	ms.loop_offset = 9.8     # after the opening, loop back into the action section
	_music.stream = ms
	add_child(_music)
	_chase = AudioStreamPlayer.new()
	_chase.bus = MUSIC_BUS
	var cs: AudioStreamOggVorbis = load("res://assets/audio/music_chase.ogg")
	cs.loop = true
	_chase.stream = cs
	_chase.volume_db = -80.0
	add_child(_chase)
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
	if AudioServer.get_bus_index(MUSIC_BUS) < 0:
		AudioServer.add_bus()
		var m := AudioServer.bus_count - 1
		AudioServer.set_bus_name(m, MUSIC_BUS)
		AudioServer.set_bus_send(m, "Master")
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
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(MUSIC_BUS), linear_to_db(maxf(Settings.music_vol, 0.0001)))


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


## A one-shot sound in the world at `pos`.
func play_at(name: String, pos: Vector3, vol := 1.0) -> void:
	var st: AudioStream = _sfx.get(name)
	if st == null or not is_inside_tree():
		return
	var p := _free_player()
	if p == null:
		return
	p.global_position = pos
	_start(p, st, vol)


## A one-shot sound that follows `node` (a car driving past). Returns false when none is free.
func play_on(name: String, node: Node3D, vol := 1.0) -> bool:
	var st: AudioStream = _sfx.get(name)
	if st == null or node == null or not node.is_inside_tree():
		return false
	var p := _free_player()
	if p == null:
		return false
	p.global_position = node.global_position
	_follow[p] = node
	_start(p, st, vol)
	return true


func playing_count(name: String) -> int:
	var n := 0
	for p in _pool:
		if p.playing and p.stream == _sfx.get(name):
			n += 1
	return n


func _process(dt: float) -> void:
	_update_chase(dt)
	if _follow.is_empty():
		return
	for p: AudioStreamPlayer3D in _follow.keys():
		var n: Node3D = _follow[p]
		if not p.playing:
			_follow.erase(p)
		elif not is_instance_valid(n) or not n.is_inside_tree():
			p.stop()
			_follow.erase(p)
		else:
			p.global_position = n.global_position + Vector3(0, 0.6, 0)


func _update_chase(dt: float) -> void:
	var on := Game.wanted > 0 and Game.player != null and not get_tree().paused
	var target := 0.0
	if on:
		target = 0.55 + 0.09 * float(mini(Game.wanted, 5))
	# slow swell when the police arrive, slower fade once they are lost
	var rate := 0.25 if target > _chase_v else 0.12
	_chase_v = move_toward(_chase_v, target, rate * dt)
	if _chase_v > 0.001:
		if not _chase.playing:
			_chase.play()
		_chase.volume_db = linear_to_db(_chase_v)
	elif _chase.playing:
		_chase.stop()


func _free_player() -> AudioStreamPlayer3D:
	for p in _pool:
		if not p.playing:
			_follow.erase(p)
			return p
	return null


func _start(p: AudioStreamPlayer3D, st: AudioStream, vol: float) -> void:
	p.stream = st
	p.volume_db = linear_to_db(maxf(vol, 0.001)) if vol > 0.0 else vol
	p.pitch_scale = randf_range(0.92, 1.08)
	p.play()


## Theme music: fades in (from the start of the track) or keeps playing.
func music_play(fade := 1.0) -> void:
	if _music_tw:
		_music_tw.kill()
	if not _music.playing:
		_music.volume_db = -40.0
		_music.play()
	_music_tw = create_tween()
	_music_tw.tween_property(_music, "volume_db", 0.0, fade)


func music_stop(fade := 2.0) -> void:
	if not _music.playing:
		return
	if _music_tw:
		_music_tw.kill()
	_music_tw = create_tween()
	_music_tw.tween_property(_music, "volume_db", -60.0, fade)
	_music_tw.tween_callback(_music.stop)


func play_ui(_name: String) -> void:
	pass
