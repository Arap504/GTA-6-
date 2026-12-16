class_name Fx
extends RefCounted
## Shared particle effects (engine smoke, fire, explosions, dust) built from one procedural
## soft-dot texture. Particle counts stay small: tile-based mobile GPUs pay for every
## overdrawn transparent pixel, so effects use few, large, short-lived quads.

static var _dot: Texture2D
static var _smoke_draw: QuadMesh
static var _fire_draw: QuadMesh
static var _spray_draw: QuadMesh


static func dot_texture() -> Texture2D:
	if _dot == null:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var d := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / (n * 0.5)
				var a := clampf(1.0 - d, 0.0, 1.0)
				a = a * a * (3.0 - 2.0 * a)
				img.set_pixel(x, y, Color(1, 1, 1, a))
		img.generate_mipmaps()
		_dot = ImageTexture.create_from_image(img)
	return _dot


static func _quad(additive: bool) -> QuadMesh:
	var q := QuadMesh.new()
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = dot_texture()
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.disable_fog = true   # fog would add its colour to additive quads
	else:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		m.roughness = 1.0
	q.material = m
	return q


static func _ramp(cols: Array, offs: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offs)
	g.colors = PackedColorArray(cols)
	var t := GradientTexture1D.new()
	t.gradient = g
	t.width = 64
	return t


static func _grow(a: float, b: float) -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0, a))
	c.add_point(Vector2(1, b))
	var t := CurveTexture.new()
	t.curve = c
	return t


## Rising smoke plume (damaged engines, wrecks). `dark` 0 = white steam .. 1 = black smoke.
static func smoke(amount := 12, dark := 0.4, size := 1.0) -> GPUParticles3D:
	if _smoke_draw == null:
		_smoke_draw = _quad(false)
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 2.4
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 9, 8))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 16.0
	pm.initial_velocity_min = 0.7
	pm.initial_velocity_max = 1.5
	pm.gravity = Vector3(0.25, 0.7, 0.0)
	pm.damping_min = 0.3
	pm.damping_max = 0.6
	pm.scale_min = 0.55 * size
	pm.scale_max = 1.0 * size
	pm.scale_curve = _grow(0.45, 2.4)
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25
	var c := lerpf(0.75, 0.08, dark)
	pm.color_ramp = _ramp([Color(c, c, c, 0.0), Color(c, c, c, 0.5), Color(c * 1.1, c * 1.1, c * 1.1, 0.0)], [0.0, 0.15, 1.0])
	p.process_material = pm
	p.draw_pass_1 = _smoke_draw
	return p


## Exhaust smoke (an engine revved hard at a standstill): grey puffs blown out backwards from
## the tailpipe that swell, drift up and thin out. Emission follows amount_ratio.
static func exhaust(amount := 30) -> GPUParticles3D:
	if _smoke_draw == null:
		_smoke_draw = _quad(false)
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 2.0
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-3, -1, -2), Vector3(6, 5, 9))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.12, 1)       # out of the pipe, backwards (vehicles face -z)
	pm.spread = 14.0
	pm.initial_velocity_min = 3.2
	pm.initial_velocity_max = 5.5
	pm.gravity = Vector3(0, 0.8, 0)
	pm.damping_min = 2.0
	pm.damping_max = 3.0
	pm.scale_min = 0.45
	pm.scale_max = 0.7
	pm.scale_curve = _grow(0.35, 4.2)
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.03
	pm.color_ramp = _ramp([Color(0.8, 0.8, 0.82, 0.0), Color(0.78, 0.79, 0.81, 0.62), Color(0.86, 0.87, 0.88, 0.25), Color(0.9, 0.9, 0.91, 0.0)], [0.0, 0.06, 0.5, 1.0])
	p.process_material = pm
	p.draw_pass_1 = _smoke_draw
	return p


## Spray thrown up behind the tyres on a wet road: short-lived mist that hangs in the air and is
## left behind by the car. `half_w` spans the emitting width (both rear wheels). Unshaded: the
## owner tints it with the rain light (ParticleProcessMaterial.color), like the rain itself.
static func spray(amount: int, half_w: float) -> GPUParticles3D:
	if _spray_draw == null:
		_spray_draw = _quad(false)
		(_spray_draw.material as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 1.0
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-half_w - 3.0, -1.0, -3.0), Vector3(half_w * 2.0 + 6.0, 5.0, 28.0))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.4, 1)       # backwards (vehicles face -z) and up
	pm.spread = 22.0
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 5.0
	pm.inherit_velocity_ratio = 0.35
	pm.gravity = Vector3(0, -1.5, 0)
	pm.damping_min = 2.5
	pm.damping_max = 4.0
	pm.scale_min = 0.6
	pm.scale_max = 1.1
	pm.scale_curve = _grow(0.45, 2.8)
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(half_w, 0.05, 0.15)
	pm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.42), Color(1, 1, 1, 0.0)], [0.0, 0.1, 1.0])
	p.process_material = pm
	p.draw_pass_1 = _spray_draw
	return p


## White water thrown out to one side (+x) at the bow of a boat under way, and in heavy bursts
## when the bow slams into a wave. Mirror it for the other side by turning the node 180 degrees
## about y. Emission follows amount_ratio; the owner tints it with the light.
static func bow_spray(amount: int, length: float) -> GPUParticles3D:
	if _spray_draw == null:
		_spray_draw = _quad(false)
		(_spray_draw.material as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 1.2
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-14.0, -3.0, -length - 30.0), Vector3(28.0, 11.0, length * 2.0 + 60.0))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(1.0, 0.75, 0.1)
	pm.spread = 32.0
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 5.0
	pm.inherit_velocity_ratio = 0.7
	pm.gravity = Vector3(0, -7.5, 0)
	pm.damping_min = 1.2
	pm.damping_max = 2.2
	pm.scale_min = 0.35
	pm.scale_max = 0.8
	pm.scale_curve = _grow(0.4, 3.2)
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.1, 0.08, length * 0.5)
	pm.color_ramp = _ramp([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.42), Color(1, 1, 1, 0.16), Color(1, 1, 1, 0.0)], [0.0, 0.06, 0.4, 1.0])
	p.process_material = pm
	p.draw_pass_1 = _spray_draw
	return p


## Flames (vehicle fires).
static func fire(amount := 14, size := 1.0) -> GPUParticles3D:
	if _fire_draw == null:
		_fire_draw = _quad(true)
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 0.7
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 6, 6))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 12.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.4
	pm.gravity = Vector3(0, 1.5, 0)
	pm.scale_min = 0.6 * size
	pm.scale_max = 1.1 * size
	pm.scale_curve = _grow(1.0, 0.25)
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.45, 0.1, 0.45) * size
	pm.color_ramp = _ramp([Color(1.0, 0.85, 0.45, 0.0), Color(1.0, 0.62, 0.18, 0.9), Color(0.9, 0.22, 0.04, 0.6), Color(0.3, 0.06, 0.02, 0.0)],
		[0.0, 0.12, 0.55, 1.0])
	p.process_material = pm
	p.draw_pass_1 = _fire_draw
	return p


## One-shot explosion: fireball, smoke burst and a short light flash. Frees itself.
static func explosion(parent: Node, at: Vector3, scale := 1.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = at
	var fb := fire(28, 1.6 * scale)
	fb.one_shot = true
	fb.explosiveness = 0.92
	fb.lifetime = 0.9
	var fpm := fb.process_material as ParticleProcessMaterial
	fpm.direction = Vector3(0, 1, 0)
	fpm.spread = 80.0
	fpm.initial_velocity_min = 3.0 * scale
	fpm.initial_velocity_max = 7.0 * scale
	fpm.damping_min = 4.0
	fpm.damping_max = 6.0
	root.add_child(fb)
	var sm := smoke(18, 0.85, 1.8 * scale)
	sm.one_shot = true
	sm.explosiveness = 0.8
	sm.lifetime = 3.2
	var spm := sm.process_material as ParticleProcessMaterial
	spm.spread = 70.0
	spm.initial_velocity_min = 1.5
	spm.initial_velocity_max = 4.0
	root.add_child(sm)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 9.0
	light.omni_range = 16.0 * scale
	light.shadow_enabled = false
	root.add_child(light)
	fb.emitting = true
	sm.emitting = true
	var tw := root.create_tween()
	tw.tween_property(light, "light_energy", 0.0, 0.7)
	tw.tween_interval(3.0)
	tw.tween_callback(root.queue_free)
