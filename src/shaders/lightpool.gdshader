// Cheap fake street-light pools / headlight glow: additive soft discs on the ground.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, shadows_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float always_on = 0.0;
global uniform float night;
global uniform float wetness;

void fragment() {
	float a = texture(tex, UV).a;
	float k = max(night, always_on);
	// wet ground scatters less light (the reflection streaks take over)
	ALBEDO = COLOR.rgb * a * k * (0.4 - wetness * 0.12);
}
