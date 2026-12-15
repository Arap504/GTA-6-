class_name LensDrops
extends CanvasLayer
## Raindrops on the camera lens in third person. A couple of dozen soft beads land where the lens
## faces the rain, some run down leaving a wet trail, the airflow pushes them aside at speed, and
## they dry off within seconds. All of them are rects of one Control drawn with one material
## (lens_drop.gdshader), so they batch into a single draw call; the layer hides when empty.

const MAX := 26


class Drop:
	var pos := Vector2.ZERO      # bead centre, canvas pixels
	var r := 10.0                # bead radius, canvas pixels
	var age := 0.0
	var life := 4.0
	var run_at := 99.0           # age at which it starts running down
	var run := 0.0               # trail length 0..1
	var vy := 0.0
	var seed := 0.0
	var soft := 0.5


var _canvas: Control
var _mat: ShaderMaterial
var _drops: Array[Drop] = []
var _acc := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	layer = 1     # over the world, under the HUD (10) and menus
	_rng.randomize()
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://src/shaders/lens_drop.gdshader")
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.material = _mat
	_canvas.draw.connect(_draw_drops)
	add_child(_canvas)
	visible = false


## rain: 0..1 reaching the lens (0 when sheltered, indoors, in the cockpit or switched off);
## exposure: how squarely the lens faces the falling rain; speed: camera speed in m/s;
## lit: the rain light colour (sky / street tones of the beads).
func update(dt: float, rain: float, exposure: float, speed: float, lit: Color) -> void:
	if rain > 0.02:
		_acc += dt * rain * 8.0 * exposure
		while _acc >= 1.0:
			_acc -= 1.0
			if _drops.size() < MAX:
				_spawn()
	else:
		_acc = 0.0
	if _drops.is_empty():
		visible = false
		return
	var sz := _canvas.size
	var u := sz.y / 960.0
	var blow := maxf(speed - 6.0, 0.0)
	var i := _drops.size() - 1
	while i >= 0:
		var d := _drops[i]
		# out of the rain they dry off quicker; the airflow strips them at speed
		d.age += dt * (1.0 + (0.8 if rain <= 0.02 else 0.0) + blow * 0.06)
		if d.age > d.run_at:
			d.vy = minf(d.vy + dt * 9.5 * d.r, 280.0 * u)   # big drops run faster
			d.pos.y += d.vy * dt
			d.run = minf(1.0, d.run + dt * 1.6)
		if blow > 0.0:
			# pushed out from the middle of the picture, faster for big drops
			var side := signf(d.pos.x - sz.x * 0.5)
			d.pos.x += side * blow * 9.0 * u * dt * (0.5 + d.r / (24.0 * u))
		if d.age >= d.life or d.pos.y - d.r * 4.0 > sz.y or d.pos.x < -d.r or d.pos.x > sz.x + d.r:
			_drops.remove_at(i)
		i -= 1
	visible = not _drops.is_empty()
	if visible:
		var sky := Color(lit.r * 1.3 + 0.05, lit.g * 1.3 + 0.05, lit.b * 1.3 + 0.06)
		_mat.set_shader_parameter("sky_col", Vector3(sky.r, sky.g, sky.b))
		_mat.set_shader_parameter("ground_col", Vector3(lit.r * 0.28, lit.g * 0.29, lit.b * 0.3))
		_canvas.queue_redraw()


## Wipe the lens at once (camera cuts, interiors).
func clear() -> void:
	_drops.clear()
	_acc = 0.0
	visible = false


func _spawn() -> void:
	var sz := _canvas.size
	var u := sz.y / 960.0
	var d := Drop.new()
	d.r = lerpf(7.0, 36.0, pow(_rng.randf(), 1.8)) * u
	d.pos = Vector2(_rng.randf() * sz.x, _rng.randf_range(-0.05, 0.95) * sz.y)
	d.life = _rng.randf_range(2.6, 6.5)
	if _rng.randf() < 0.35 and d.r > 9.0 * u:
		d.run_at = _rng.randf_range(0.4, 2.4)
	d.seed = _rng.randf()
	d.soft = _rng.randf_range(0.2, 1.0)
	_drops.append(d)


func _draw_drops() -> void:
	for d in _drops:
		var a := smoothstep(0.0, 0.06, d.age) * (1.0 - smoothstep(d.life - 1.4, d.life, d.age))
		var k := 1.0 + 1.5 * d.run
		var h := 2.0 * d.r * k
		_canvas.draw_rect(Rect2(d.pos.x - d.r, d.pos.y + d.r - h, 2.0 * d.r, h), Color(d.seed, d.run, d.soft, a))
