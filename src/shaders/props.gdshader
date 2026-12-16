// Untextured props (poles, furniture, containers, cranes, trunks...).
// COLOR.rgb = albedo, UV2.x = roughness, UV2.y = metallic,
// UV.x: 0 normal, 1 = emissive at night (bulbs), 2 = always emissive (tunnel/signals housing), 3 = water (pools), 4 = neon
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool far_lod = false;
global uniform float night;
global uniform float wetness;
global uniform sampler2D near_mask; // 32x32: r=1 far LOD visible, r=0 chunk drawn by near LOD

varying float mode;

void vertex() {
	mode = UV.x;
	if (far_lod && texelFetch(near_mask, ivec2(round(CUSTOM0.xy * 255.0)), 0).r < 0.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec3 col = COLOR.rgb;
	float r = UV2.x;
	float m = UV2.y;
	vec3 em = vec3(0.0);
	if (mode > 3.5) {
		// neon trim: saturated glow at night, a faint pastel glow by day
		em = col * (0.12 + night * 1.15);
		r = 0.3;
	} else if (mode > 0.5 && mode < 1.5) {
		em = col * night * 2.4;
	} else if (mode > 1.5 && mode < 2.5) {
		em = col * 1.6;
	} else if (mode > 2.5) {
		r = 0.03;
		m = 0.0;
	}
	ALBEDO = col * (1.0 - wetness * 0.2);
	ROUGHNESS = mix(r, r * 0.4, wetness);
	METALLIC = m;
	EMISSION = em;
}
