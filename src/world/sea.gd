class_name Sea
extends RefCounted
## The ocean surface shared by the water shader (vertex waves) and boat physics (buoyancy): four
## swell trains with deep-water dispersion (w = sqrt(g k)), running in from the open sea. The
## sea state follows the wind: a low swell in calm weather, metre-high rollers in rain and steep,
## sharp-crested two-metre waves in a storm. Waves die down in shallow water near the shore, so
## the marina stays fairly calm. water.gdshader repeats these constants: keep both in step.

# per wave: wave vector (rad/m, x and z), angular frequency (rad/s), share of the amplitude, phase.
# Each frequency is a whole number of turns per ROLLOVER, so the clock wraps without a jump.
const K := [Vector2(0.01370, -0.08618), Vector2(0.09813, -0.10374), Vector2(-0.07152, -0.22145), Vector2(0.40220, -0.11704)]
const W := [0.925025, 1.183333, 1.511455, 2.026327]
const A := [0.40, 0.27, 0.19, 0.14]
const PH := [0.0, 1.7, 4.1, 2.9]
const ROLLOVER := 3600.0

static var time := 0.0          # wave clock (s), shared with the shader as `sea_time`
static var amp := 0.15          # amplitude in open water (m)
static var sharp := 1.0         # crest sharpness: 1 = sine .. 2.2 = steep storm waves
static var state := 0.0         # sea state 0 calm .. 1 storm


## Advances the clock and follows the wind (0..1); pushes the shader globals.
static func update(dt: float, wind: float) -> void:
	time = fmod(time + dt, ROLLOVER)
	var target := clampf((wind - 0.25) / 0.75, 0.0, 1.0)
	state = move_toward(state, target, dt * 0.02)
	amp = 0.12 + 1.9 * pow(state, 1.6)
	sharp = 1.0 + 1.2 * state
	RenderingServer.global_shader_parameter_set("sea", Vector4(time, amp, sharp, state))


## Jumps straight to the sea state of `wind` (game start, weather picked instantly).
static func settle(wind: float) -> void:
	state = clampf((wind - 0.25) / 0.75, 0.0, 1.0)
	update(0.0, wind)


## How much of the open-sea swell reaches water `depth` metres deep.
static func depth_k(depth: float) -> float:
	return smoothstep(0.5, 16.0, depth)


## Height of the sea surface at (x, z) relative to sea level, in open water (no shore damping).
static func wave(x: float, z: float) -> float:
	var h := 0.25 * (sharp - 1.0)       # keeps the mean level at 0 when the crests sharpen
	for i in 4:
		var k: Vector2 = K[i]
		var s := sin(k.x * x + k.y * z - float(W[i]) * time + float(PH[i]))
		h += float(A[i]) * (2.0 * pow((s + 1.0) * 0.5, sharp) - 1.0)
	return h * amp
