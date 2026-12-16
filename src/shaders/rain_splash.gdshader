// Rain splashes: small upright quads on the ground around (and mostly ahead of) the camera.
// Each one replays a short life (spray crown + spreading ring) and jumps to a new random spot
// every cycle. Ground height comes from the terrain height texture; on the sea only rings show.
// CUSTOM0.xy = random seed, CUSTOM0.z = random phase, CUSTOM0.w = random cull value.
// VERTEX.xy = quad corner (x -1..1, y -0.25..1).
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform float intensity = 0.0;
uniform float box = 26.0;
uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform float world_half = 3072.0;
uniform vec3 tint : source_color = vec3(0.72, 0.76, 0.82);
uniform float opacity = 0.55;

varying vec2 v_uv;
varying float v_age;
varying float v_alpha;
varying float v_sea;
varying float v_rnd;

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

void vertex() {
	vec4 sd = CUSTOM0;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	float period = 0.42 + 0.3 * sd.x;
	float life = TIME / period + sd.z * 7.0;
	float cyc = floor(life);
	float age = fract(life);
	vec2 r = hash22(sd.xy * 311.7 + cyc * vec2(0.7313, 1.3719));
	vec3 fwd = -INV_VIEW_MATRIX[2].xyz;
	vec2 f2 = fwd.xz / max(length(fwd.xz), 0.001);
	vec2 org = cam.xz + f2 * box * 0.3 - vec2(box * 0.5);
	vec2 pxz = org + mod(r * box - org, vec2(box));
	float h = textureLod(height_tex, (pxz + world_half) / (2.0 * world_half), 0.0).r;
	float sea = step(h, 0.05);
	float y = sea > 0.5 ? 0.02 : h + 0.03;
	vec3 base = vec3(pxz.x, y, pxz.y);
	vec3 tc = cam - base;
	float d = length(tc);
	vec3 right = normalize(vec3(tc.z, 0.0, -tc.x) + vec3(1e-4, 0.0, 0.0));
	float s = 0.17 + 0.1 * r.y;
	vec3 world = base + right * VERTEX.x * s * 1.3 + vec3(0.0, VERTEX.y * s * 1.1, 0.0);
	float on = step(sd.w, intensity);
	float fade = (1.0 - smoothstep(box * 0.32, box * 0.5, length(pxz - cam.xz))) * smoothstep(0.6, 2.0, d);
	// below the camera's eye only (splashes on a roof above would float)
	fade *= step(y, cam.y + 0.5);
	v_alpha = on * fade;
	v_uv = VERTEX.xy;
	v_age = age;
	v_sea = sea;
	v_rnd = r.x;
	VERTEX = on * fade > 0.0 ? (VIEW_MATRIX * vec4(world, 1.0)).xyz : vec3(0.0);
}

void fragment() {
	float a = v_age;
	// ring spreading on the ground (seen in perspective as a flat ellipse)
	vec2 e = vec2(v_uv.x, v_uv.y * 3.6);
	float rr = 0.15 + a * 0.85;
	float ring = smoothstep(0.1, 0.0, abs(length(e) - rr)) * (1.0 - a) * (1.0 - a);
	// spray crown: a few droplets thrown up and out, falling back
	float drops = 0.0;
	if (v_sea < 0.5 && a < 0.7) {
		float t = a / 0.7;
		for (int i = 0; i < 5; i++) {
			float k = float(i) - 2.0;
			float sp = k * 0.36 + (fract(v_rnd * 7.3 + float(i) * 0.37) - 0.5) * 0.2;
			vec2 c = vec2(sp * t * 1.2, (0.5 + 0.5 * (1.0 - abs(k) * 0.3)) * 3.2 * t * (1.0 - t));
			drops += smoothstep(0.085, 0.03, length((v_uv - c) * vec2(1.0, 0.8)));
		}
		drops *= 1.0 - t;
	}
	ALBEDO = tint;
	ALPHA = clamp((ring * 0.8 + drops * 1.2) * v_alpha * opacity, 0.0, 1.0);
}
