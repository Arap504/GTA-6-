// Untextured props (poles, furniture, containers, cranes, trunks...).
// COLOR.rgb = albedo, UV2.x = roughness, UV2.y = metallic (LED strips: UV2 = across, building key),
// UV.x: 0 normal, 1 = emissive at night (bulbs), 2 = always emissive (tunnel/signals housing), 3 = water (pools), 4 = neon
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool far_lod = false;
global uniform float night;
global uniform float wetness;
global uniform sampler2D near_mask; // 32x32: r=1 far LOD visible, r=0 chunk drawn by near LOD

varying float mode;
varying vec3 wp;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	mode = UV.x;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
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
		// LED strip: separate diodes (UV.y = metres along the strip, UV2.x = across), animated
		// per block: running chase, breathing, rainbow chase or steady
		float h = UV2.y;
		float sp = 0.3;
		float cell = UV.y / sp;
		float id = floor(cell);
		vec2 q = vec2(fract(cell) - 0.5, UV2.x - 0.5);
		float dotm = smoothstep(0.36, 0.16, length(q));
		// far away the diodes merge into an even line instead of shimmering
		dotm = mix(dotm, 0.42, smoothstep(0.35, 0.9, fwidth(cell)));
		vec3 nc = col;
		float pat = 1.0;
		if (h < 0.3) {
			pat = 0.2 + 0.8 * step(0.55, fract(id / 10.0 - TIME * 1.2));
		} else if (h < 0.55) {
			pat = 0.55 + 0.45 * sin(TIME * 1.7 + h * 40.0);
		} else if (h < 0.75) {
			float s = fract(id / 24.0 - TIME * 0.35) * 3.0;
			nc = s < 1.0 ? mix(nc, nc.brg, s) : (s < 2.0 ? mix(nc.brg, nc.gbr, s - 1.0) : mix(nc.gbr, nc, s - 2.0));
		}
		float on = dotm * mix(1.0, pat, night);
		em = nc * (0.05 + on * (0.25 + night * 2.6));
		col = mix(vec3(0.04), nc, on * 0.8);
		m = 0.0;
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
