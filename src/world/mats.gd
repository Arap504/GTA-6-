class_name Mats
extends RefCounted
## Shared material library. Call Mats.init() once on the main thread.

static var ready := false
static var building: ShaderMaterial
static var building_far: ShaderMaterial
static var ground: ShaderMaterial
static var ground_far: ShaderMaterial
static var road: ShaderMaterial
static var road_far: ShaderMaterial
static var props: ShaderMaterial
static var props_far: ShaderMaterial
static var foliage: ShaderMaterial
static var foliage_far: ShaderMaterial
static var signs: ShaderMaterial
static var ads: ShaderMaterial
static var ads_far: ShaderMaterial
static var neonglow: ShaderMaterial
static var lightpool: ShaderMaterial
static var lightpool_always: ShaderMaterial
static var wetrefl: ShaderMaterial
static var wetrefl_vehicle: ShaderMaterial
static var bulbs: ShaderMaterial
static var shadow_only: StandardMaterial3D
static var tex_noise: Texture2D
static var tex_misc: Texture2D
static var tex_foliage: Texture2D
static var tex_vehicle: Texture2D
static var tex_faces: Texture2D
static var tex_signs: Texture2D
static var tex_interior: TextureLayered
static var tex_ground: TextureLayered


static func _sm(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	return m


static func init() -> void:
	if ready:
		return
	tex_noise = load("res://assets/textures/noise.png")
	tex_misc = load("res://assets/textures/misc.png")
	tex_foliage = load("res://assets/textures/foliage.png")
	tex_vehicle = load("res://assets/textures/vehicle.png")
	tex_faces = load("res://assets/textures/faces.png")
	tex_signs = load("res://assets/textures/signs.png")
	tex_interior = load("res://assets/textures/interior.png")
	tex_ground = load("res://assets/textures/ground.png")
	var facades: TextureLayered = load("res://assets/textures/facades.png")
	var asphalt: Texture2D = load("res://assets/textures/asphalt.png")

	building = _sm("res://src/shaders/building.gdshader")
	building.set_shader_parameter("facades", facades)
	building_far = building.duplicate()
	building_far.set_shader_parameter("far_lod", true)

	ground = _sm("res://src/shaders/ground.gdshader")
	ground.set_shader_parameter("ground_tex", tex_ground)
	ground.set_shader_parameter("noise_tex", tex_noise)
	ground_far = ground.duplicate()
	ground_far.set_shader_parameter("far_lod", true)

	road = _sm("res://src/shaders/road.gdshader")
	road.set_shader_parameter("asphalt", asphalt)
	road.set_shader_parameter("noise_tex", tex_noise)
	road_far = road.duplicate()
	road_far.set_shader_parameter("far_lod", true)

	props = _sm("res://src/shaders/props.gdshader")
	props_far = props.duplicate()
	props_far.set_shader_parameter("far_lod", true)

	foliage = _sm("res://src/shaders/foliage.gdshader")
	foliage.set_shader_parameter("atlas", tex_foliage)
	foliage_far = foliage.duplicate()
	foliage_far.set_shader_parameter("far_lod", true)

	signs = _sm("res://src/shaders/signs.gdshader")
	signs.set_shader_parameter("atlas", tex_signs)
	ads = _sm("res://src/shaders/ads.gdshader")
	ads.set_shader_parameter("atlas", load("res://assets/textures/ads.png"))
	ads_far = ads.duplicate()
	ads_far.set_shader_parameter("far_lod", true)
	neonglow = _sm("res://src/shaders/neon_glow.gdshader")

	lightpool = _sm("res://src/shaders/lightpool.gdshader")
	lightpool.set_shader_parameter("tex", tex_misc)
	lightpool_always = lightpool.duplicate()
	lightpool_always.set_shader_parameter("always_on", 1.0)
	wetrefl = _sm("res://src/shaders/wet_reflection.gdshader")
	wetrefl_vehicle = wetrefl.duplicate()
	wetrefl_vehicle.set_shader_parameter("always_on", 1.0)

	bulbs = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
varying vec4 icol;
void vertex() { icol = COLOR; }
void fragment() { ALBEDO = icol.rgb * 2.2; }
"""
	bulbs.shader = sh

	shadow_only = StandardMaterial3D.new()
	shadow_only.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ready = true
