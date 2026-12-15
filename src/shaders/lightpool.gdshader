// Cheap fake street-light pools / headlight glow: additive soft discs on the ground.
// Fog is off: the engine would add the fog colour to these additive quads (grey squares in rain
// and fog even when the lamps are off); the glow fades with distance instead. When the light is
// off the quad collapses so it costs no fill rate by day.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, shadows_disabled, fog_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float always_on = 0.0;
global uniform float night;
global uniform float wetness;

void vertex() {
	if (max(night, always_on) < 0.002) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	float a = texture(tex, UV).a;
	float k = max(night, always_on);
	// wet ground scatters less light (the reflection streaks take over)
	ALBEDO = COLOR.rgb * a * k * (0.4 - wetness * 0.12) * (1.0 - smoothstep(90.0, 320.0, length(VERTEX)));
}
