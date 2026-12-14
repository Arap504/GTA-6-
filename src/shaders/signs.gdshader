// Shop signs / billboards from the sign atlas; they glow at night (neon/backlit).
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
global uniform float night;

void fragment() {
	vec4 c = texture(atlas, UV);
	ALBEDO = c.rgb;
	ROUGHNESS = 0.45;
	EMISSION = c.rgb * night * 1.4;
}
