shader_type spatial;
// Ocean / harbour water. Opaque (cheap on tile GPUs); depth below the surface comes from a
// small world depth texture so shallow water shows sand, turquoise and shore foam. The swell
// (heights, slopes, whitecaps) is the Sea model that boats float on.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : filter_linear, repeat_disable;   // r = water depth / 32 m
uniform vec3 deep_color : source_color = vec3(0.015, 0.075, 0.11);
uniform vec3 shallow_color : source_color = vec3(0.05, 0.36, 0.38);
uniform vec3 sand_color : source_color = vec3(0.66, 0.6, 0.45);
global uniform float night;
global uniform vec4 wind;
global uniform vec4 sea;        // Sea: x wave clock (s), y amplitude (m), z crest sharpness, w sea state 0..1

// the swell trains of Sea (sea.gd): wave vector, angular frequency, share of the amplitude, phase
const vec2 K0 = vec2(0.01370, -0.08618);
const vec2 K1 = vec2(0.09813, -0.10374);
const vec2 K2 = vec2(-0.07152, -0.22145);
const vec2 K3 = vec2(0.40220, -0.11704);
const vec4 WW = vec4(0.925025, 1.183333, 1.511455, 2.026327);
const vec4 WA = vec4(0.40, 0.27, 0.19, 0.14);
const vec4 WP = vec4(0.0, 1.7, 4.1, 2.9);

varying vec3 wpos;
varying float depth;
varying float cam_dist;
varying vec2 v_slope;
varying float v_crest;

float water_depth(vec2 xz) {
	vec2 uv = (xz + 2048.0) / 4096.0;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return 40.0;
	}
	return textureLod(depth_tex, uv, 0.0).r * 32.0;
}

// one swell train: x height (zero mean), yz slope
vec3 swell(vec2 k, float w, float a, float ph, vec2 xz) {
	float t = dot(k, xz) - w * sea.x + ph;
	float u = max((sin(t) + 1.0) * 0.5, 1e-4);
	float p = sea.z;
	float hp = 2.0 * pow(u, p) - 1.0 + 0.25 * (p - 1.0);
	return vec3(hp, k * (p * pow(u, p - 1.0) * cos(t))) * a;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth = water_depth(wpos.xz);
	cam_dist = length(wpos - CAMERA_POSITION_WORLD);
	// the mesh gets coarser away from the camera: shorter waves fade out first there
	vec4 wf = vec4(1.0 - smoothstep(200.0, 450.0, cam_dist), 1.0 - smoothstep(110.0, 240.0, cam_dist),
		1.0 - smoothstep(60.0, 140.0, cam_dist), 1.0 - smoothstep(28.0, 70.0, cam_dist));
	vec3 r = swell(K0, WW.x, WA.x, WP.x, wpos.xz) * wf.x + swell(K1, WW.y, WA.y, WP.y, wpos.xz) * wf.y
		+ swell(K2, WW.z, WA.z, WP.z, wpos.xz) * wf.z + swell(K3, WW.w, WA.w, WP.w, wpos.xz) * wf.w;
	float k = sea.y * smoothstep(0.5, 16.0, depth);
	VERTEX.y += r.x * k;
	wpos.y += r.x * k;
	v_slope = r.yz * k;
	v_crest = r.x * smoothstep(0.5, 16.0, depth);
}

void fragment() {
	float t = TIME;
	vec2 drift = wind.xy * 0.004;
	vec3 n1 = texture(normal_tex, wpos.xz / 21.0 + vec2(t * 0.011, t * 0.006) + drift * t).rgb * 2.0 - 1.0;
	vec3 n2 = texture(normal_tex, wpos.xz / 7.5 + vec2(-t * 0.017, t * 0.012)).rgb * 2.0 - 1.0;
	float storm = sea.w;
	float detail = (0.55 + storm * 0.8) / (1.0 + cam_dist * 0.004);
	vec2 slope = (n1.xy + n2.xy * 0.6) * detail;
	vec3 nw = normalize(vec3(slope.x - v_slope.x, 1.0, slope.y - v_slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);

	float d = depth;
	vec3 col = mix(deep_color, shallow_color, exp(-d * 0.3));
	col = mix(col, sand_color * 0.75, exp(-d * 1.8) * 0.85);
	// rough seas turn grey-green
	col = mix(col, vec3(0.035, 0.065, 0.07), storm * 0.55 * smoothstep(1.0, 8.0, d));
	float fn = texture(noise_tex, wpos.xz / 6.0 + vec2(t * 0.02, -t * 0.01)).g;
	float band = sin(d * 5.5 - t * 1.4 + fn * 3.0) * 0.5 + 0.5;
	float foam = smoothstep(0.8, 1.0, band) * exp(-d * 1.3) * fn * 1.6;
	foam += smoothstep(0.4, 0.0, d) * (0.4 + fn * 0.6);
	// wind-blown foam streaks, thickest on the wave crests
	foam += storm * smoothstep(0.62, 0.8, texture(noise_tex, wpos.xz / 11.0 + t * 0.03).r) * (0.12 + 0.4 * smoothstep(0.0, 0.6, v_crest));
	// whitecaps break on the crests of the bigger waves
	foam += smoothstep(0.42, 0.9, v_crest) * smoothstep(0.25, 0.8, storm) * (0.35 + fn * 0.9);
	foam = clamp(foam, 0.0, 1.0);
	ALBEDO = mix(col, vec3(0.88, 0.9, 0.92), foam);
	ROUGHNESS = mix(0.035 + storm * 0.2, 0.7, foam);
	METALLIC = 0.0;
	SPECULAR = 0.55;
}
