// Building facades: texture-array facade modules, reflective glass, night window lights,
// baked ambient occlusion in vertex alpha, rain wetness, far-LOD near-camera collapse.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2DArray facades : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool far_lod = false;
global uniform float night;
global uniform float wetness;
global uniform sampler2D near_mask; // 32x32: r=1 far LOD visible, r=0 chunk drawn by near LOD

varying float layer;
varying float bseed;
varying float vlit;

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	layer = UV2.x;
	bseed = UV2.y;
	// CUSTOM0.xy = chunk index / 255. Collapse geometry of chunks that the near LOD already draws.
	if (far_lod && texelFetch(near_mask, ivec2(round(CUSTOM0.xy * 255.0)), 0).r < 0.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec4 tex = texture(facades, vec3(UV, layer));
	float glass = tex.a;
	vec3 wall = tex.rgb * COLOR.rgb;
	float ao = COLOR.a;
	vec2 cell = floor(UV);
	float h = hash2(cell + vec2(bseed * 37.0, bseed * 11.0));
	float hb = hash2(vec2(bseed * 3.7, 1.3));
	// UV2.y >= 2: shop / lobby band (mostly lit at night); towers vary per building
	float lit_ratio = bseed > 1.5 ? 0.85 : (0.06 + 0.26 * night) * (0.35 + 1.3 * hb);
	float lit = step(h, lit_ratio) * smoothstep(0.2, 0.7, night);
	vec3 glass_col = tex.rgb * mix(0.32, 0.1, night);
	ALBEDO = mix(wall * (1.0 - wetness * 0.22), glass_col, glass) * ao;
	ROUGHNESS = mix(mix(0.88, 0.55, wetness), 0.05, glass);
	METALLIC = glass * 0.2;
	SPECULAR = mix(0.35, 0.75, glass);
	float k = fract(h * 13.7);
	vec3 warm = vec3(1.0, 0.66, 0.36);
	vec3 neutral = vec3(1.0, 0.82, 0.6);
	vec3 cool = vec3(0.7, 0.82, 1.0);
	vec3 wc = k < 0.45 ? warm : (k < 0.8 ? neutral : cool);
	if (k > 0.96) {
		wc = vec3(0.35, 0.5, 1.0); // television glow
	}
	float dim = 0.45 + 0.55 * fract(h * 7.31);
	// fake interior: brighter ceiling, darker sill
	float fy = fract(-UV.y);
	float grad = 0.55 + 0.45 * smoothstep(0.1, 0.9, 1.0 - fy);
	EMISSION = wc * glass * lit * dim * grad * 0.95;
}
