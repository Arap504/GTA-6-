// Alpha-tested foliage cards with wind sway. COLOR.rgb = tint, COLOR.a = sway weight.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform bool far_lod = false;
global uniform vec4 wind;
global uniform float wetness;
global uniform sampler2D near_mask; // 32x32: r=1 far LOD visible, r=0 chunk drawn by near LOD

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (far_lod && texelFetch(near_mask, ivec2(round(CUSTOM0.xy * 255.0)), 0).r < 0.5) {
		VERTEX = vec3(0.0);
	} else {
		float t = TIME * (1.0 + wind.z * 1.5);
		float s = sin(t * 1.6 + w.x * 0.13 + w.z * 0.11) * 0.6 + sin(t * 3.3 + w.x * 0.37) * 0.25;
		VERTEX.xz += wind.xy * s * COLOR.a * (0.08 + wind.z * 0.5);
		VERTEX.y += cos(t * 2.1 + w.z * 0.2) * COLOR.a * 0.04 * (0.3 + wind.z);
	}
}

void fragment() {
	vec4 c = texture(atlas, UV);
	ALBEDO = c.rgb * COLOR.rgb * (1.0 - wetness * 0.15);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ROUGHNESS = 0.85;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
