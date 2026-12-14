shader_type spatial;
// Ocean / harbour water. Opaque (cheap on tile GPUs); depth below the surface comes from a
// small world depth texture so shallow water shows sand, turquoise and shore foam.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : filter_linear, repeat_disable;   // r = water depth / 32 m
uniform vec3 deep_color : source_color = vec3(0.015, 0.075, 0.11);
uniform vec3 shallow_color : source_color = vec3(0.05, 0.36, 0.38);
uniform vec3 sand_color : source_color = vec3(0.66, 0.6, 0.45);
uniform float wave_amp = 0.3;
uniform float storm = 0.0;
uniform bool waves = true;
global uniform float night;
global uniform vec4 wind;

varying vec3 wpos;
varying float depth;
varying float cam_dist;

float water_depth(vec2 xz) {
	vec2 uv = (xz + 2048.0) / 4096.0;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return 40.0;
	}
	return textureLod(depth_tex, uv, 0.0).r * 32.0;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	depth = water_depth(wpos.xz);
	cam_dist = length(wpos - CAMERA_POSITION_WORLD);
	if (waves) {
		float a = wave_amp * (1.0 + storm * 2.0) * smoothstep(0.2, 5.0, depth) * (1.0 - smoothstep(120.0, 380.0, cam_dist));
		float t = TIME;
		float w = sin(dot(wpos.xz, vec2(0.061, 0.093)) + t * 1.05) * 0.5
			+ sin(dot(wpos.xz, vec2(-0.117, 0.047)) + t * 1.62) * 0.3
			+ sin(dot(wpos.xz, vec2(0.19, -0.153)) + t * 2.21) * 0.2;
		VERTEX.y += w * a;
		wpos.y += w * a;
	}
}

void fragment() {
	float t = TIME;
	vec2 drift = wind.xy * 0.004;
	vec3 n1 = texture(normal_tex, wpos.xz / 21.0 + vec2(t * 0.011, t * 0.006) + drift * t).rgb * 2.0 - 1.0;
	vec3 n2 = texture(normal_tex, wpos.xz / 7.5 + vec2(-t * 0.017, t * 0.012)).rgb * 2.0 - 1.0;
	float detail = (0.55 + storm * 0.8) / (1.0 + cam_dist * 0.004);
	vec2 slope = (n1.xy + n2.xy * 0.6) * detail;
	vec3 nw = normalize(vec3(slope.x, 1.0, slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);

	float d = depth;
	vec3 col = mix(deep_color, shallow_color, exp(-d * 0.3));
	col = mix(col, sand_color * 0.75, exp(-d * 1.8) * 0.85);
	float fn = texture(noise_tex, wpos.xz / 6.0 + vec2(t * 0.02, -t * 0.01)).g;
	float band = sin(d * 5.5 - t * 1.4 + fn * 3.0) * 0.5 + 0.5;
	float foam = smoothstep(0.8, 1.0, band) * exp(-d * 1.3) * fn * 1.6;
	foam += smoothstep(0.4, 0.0, d) * (0.4 + fn * 0.6);
	foam += storm * smoothstep(0.62, 0.8, texture(noise_tex, wpos.xz / 11.0 + t * 0.03).r) * 0.5;
	foam = clamp(foam, 0.0, 1.0);
	ALBEDO = mix(col, vec3(0.88, 0.9, 0.92), foam);
	ROUGHNESS = mix(0.035 + storm * 0.12, 0.7, foam);
	METALLIC = 0.0;
	SPECULAR = 0.55;
}
