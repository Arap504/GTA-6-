shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
// Tinted automotive glass: Fresnel-weighted opacity so interiors read through side windows
// while grazing angles mirror the sky. Shares the dent deformation with the body.
// In the wet, rain beads cover the glass: spherical drops in model-space cells cut by the glass
// surface (so they stick to the car on any window), shaded as small lenses (dark rim, sky refracted
// into the lower half, a tilted normal for highlights). The wiper blades clear the windshield and
// the beads come back at random as rain keeps falling.

#include "res://src/shaders/vehicle_dent.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.045, 0.06, 0.065);

global uniform float wetness;
global uniform float rain_now;
global uniform vec3 sky_refl;

varying vec3 v_lp;
varying vec3 v_ln;

void vertex() {
	v_lp = VERTEX;
	v_ln = NORMAL;
	vec3 nrm = NORMAL;
	VERTEX = dents(VERTEX, nrm);
	NORMAL = nrm;
}

vec4 hash43(vec3 p) {
	vec4 p4 = fract(vec4(p.xyzx) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	p4 += dot(p4, p4.wzxy + 33.33);
	return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}

// Seconds since a wiper blade last swept model-space point p (1e4 = never).
float since_wipe(vec3 p, vec3 n) {
	if (wiper.x > 999.0 && wiper.y == 0.0) {
		return 1e4;
	}
	vec3 wn = ws_normal();
	vec3 q = p - ws_base.xyz;
	if (dot(n, wn) < 0.7 || abs(dot(q, wn)) > 0.09) {
		return 1e4;
	}
	vec2 ck = wiper_clock();
	vec2 w = vec2(q.x, dot(q, ws_up.xyz) + WIPER_DROP);
	float best = 1e4;
	for (int k = 0; k < 2; k++) {
		vec2 d = w - vec2(k == 0 ? wiper_geo.x : wiper_geo.y, 0.0);
		float reach = k == 0 ? wiper_geo.z : wiper_geo.w;
		float r = length(d);
		float phi = atan(d.y, -d.x);
		if (r < reach * 0.3 || r > reach || phi < 0.0 || phi > WIPER_SWEEP) {
			continue;
		}
		if (ck.y <= 0.0) {
			best = min(best, ck.x + 0.5);
			continue;
		}
		// theta(c) = SWEEP (1 - cos(2 pi c / z)) / 2 for c < z: the blade crosses phi on the way up at
		// c1 and on the way down at z - c1
		float c1 = acos(1.0 - 2.0 * phi / WIPER_SWEEP) * (wiper.z / 6.2831853);
		float c2 = wiper.z - c1;
		float c = fract(ck.x / ck.y);
		float dc = c >= c2 ? c - c2 : (c >= c1 ? c - c1 : c + 1.0 - c2);
		float t = dc * ck.y;
		if (wiper.y > 0.0 && t > ck.x) {
			t = ck.x + wiper.w;      // not reached yet in this run
		}
		best = min(best, t);
	}
	return best;
}

// One layer of beads. Each model-space cell holds at most one spherical drop kept inside the cell,
// and the glass surface cuts it into a disc. Returns xyz = offset from the disc centre in units of
// its radius (in the glass plane), w = coverage.
vec4 bead(vec3 p, vec3 n, float cell, float seed, float since, float fill, float cover) {
	vec3 g = p / cell + seed;
	vec3 id = floor(g);
	vec4 h = hash43(id);
	float rd = mix(0.14, 0.38, h.w * h.w * h.w);
	vec3 dv = fract(g) - 0.5 - (h.xyz - 0.5) * (1.0 - 2.0 * rd);
	float hn = dot(dv, n);
	float rr = rd * rd - hn * hn;
	if (rr <= 0.0) {
		return vec4(0.0);
	}
	vec3 vt = (dv - n * hn) * inversesqrt(rr);
	float rho = length(vt);
	if (rho >= 1.0) {
		return vec4(0.0);
	}
	// beads come and go on slow random cycles (merging, running off); how many are present at once
	// follows how wet the car is. After a wiper pass each comes back within `fill` seconds.
	vec4 h2 = fract(h.wzyx * 17.31 + h.yxwz * 5.77);
	float life = fract(TIME / mix(7.0, 17.0, h2.x) + h2.y);
	float on = smoothstep(0.0, 0.012, life) * smoothstep(cover, cover - 0.05, life);
	on *= smoothstep(h2.z * fill, h2.z * fill + 0.12, since);
	return vec4(vt, on * smoothstep(1.0, 0.8, rho));
}

void fragment() {
	if (misc.y > 0.5) {
		discard;
	}
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	vec3 alb = tint;
	float alpha = mix(0.3, 0.95, fres);
	vec3 em = vec3(0.0);
	float near = 1.0 - smoothstep(12.0, 26.0, length(VERTEX));
	float cover = clamp(wetness * 1.3 - 0.1, 0.0, 0.9);
	if (cover > 0.0 && near > 0.0) {
		vec3 n = normalize(v_ln);
		float since = since_wipe(v_lp, n);
		float fill = rain_now > 0.02 ? 1.3 / max(rain_now, 0.12) : 1e4;
		vec4 b = bead(v_lp, n, 0.05, 0.0, since, fill, cover);
		vec4 b2 = bead(v_lp, n, 0.021, 11.7, since, fill, cover * 0.85);
		if (b2.w > b.w) {
			b = b2;
		}
		float m = b.w * near;
		if (m > 0.004) {
			float rho = length(b.xyz);
			mat3 l2v = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX);
			vec3 tv = normalize(l2v * b.xyz + vec3(1e-5)) * rho * (FRONT_FACING ? 1.0 : -1.0);
			vec3 bumped = normalize(NORMAL * sqrt(max(1.0 - rho * rho * 0.9, 0.0)) + tv * 1.3);
			NORMAL = normalize(mix(NORMAL, bumped, m));
			// a bead is a tiny lens: the sky above shows upside down in its lower half
			vec3 up_l = normalize(vec3(MODEL_MATRIX[0][1], MODEL_MATRIX[1][1], MODEL_MATRIX[2][1]));
			float low = clamp(0.45 - dot(b.xyz, up_l) * 0.9, 0.0, 1.0);
			em += sky_refl * (0.12 + 0.88 * low * low) * (1.0 - 0.55 * rho) * m * 0.75;
			float rim = smoothstep(0.5, 0.97, rho);
			alb *= 1.0 - 0.7 * m * rim;
			alpha = mix(alpha, max(alpha, 0.42 + 0.5 * rim), m);
		}
	}
	ALBEDO = alb;
	ROUGHNESS = 0.03;
	METALLIC = 0.0;
	SPECULAR = 0.85;
	ALPHA = alpha;
	EMISSION = em;
}
