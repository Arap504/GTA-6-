shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// Vehicle body: one draw call for paint, trim, chrome, tyres, rims, interior, lights, plates and
// decals. UV2.x = slot (VMesh.Slot), UV2.y = baked occlusion. Per-vehicle state comes from
// instance uniforms (or INSTANCE_CUSTOM for multimesh traffic when use_mm is set).

#include "res://src/shaders/vehicle_dent.gdshaderinc"

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 interior_col : source_color = vec3(0.07, 0.07, 0.075);
uniform vec3 seat_col : source_color = vec3(0.13, 0.12, 0.115);
uniform vec3 rim_col : source_color = vec3(0.72, 0.73, 0.75);
uniform vec4 livery_a = vec4(0.0);
uniform vec4 livery_b = vec4(0.0);
uniform bool use_mm = false;

global uniform float night;
global uniform float wetness;
global uniform vec3 sky_refl;


varying flat int slot;
varying float ao;
varying vec3 lp;
varying vec3 v_paint;
varying flat vec4 v_lights;
varying flat vec4 v_misc;

void vertex() {
	slot = int(UV2.x + 0.5);
	ao = UV2.y;
	lp = VERTEX;
	v_paint = paint_col;
	v_lights = lights;
	v_misc = misc;
	if (use_mm) {
		v_paint = INSTANCE_CUSTOM.rgb;
		float bits = INSTANCE_CUSTOM.a;
		v_lights = vec4(mod(bits, 2.0), mod(floor(bits / 2.0), 2.0), mod(floor(bits / 4.0), 4.0), mod(floor(bits / 16.0), 2.0));
		v_misc = vec4(0.0, 0.0, mod(floor(bits / 32.0), 2.0), 1.0);
	} else {
		if (slot == 25 || slot == 26) {
			// wiper arm + blade: swing about the pivot on the windshield normal
			float a = wiper_angle();
			if (a > 0.0) {
				vec3 piv = wiper_pivot(slot - 25);
				vec3 k = ws_normal();
				VERTEX = piv + rot_axis(VERTEX - piv, k, a);
				NORMAL = rot_axis(NORMAL, k, a);
			}
		}
		vec3 nrm = NORMAL;
		VERTEX = dents(VERTEX, nrm);
		NORMAL = nrm;
	}
}

bool inbox(vec3 p, vec4 b) {
	return p.z > b.x && p.z < b.y && p.y > b.z && p.y < b.w;
}

void fragment() {
	vec3 alb = vec3(0.5);
	float rough = 0.5;
	float metal = 0.0;
	float cc = 0.0;
	float spec = 0.5;
	vec3 em = vec3(0.0);
	bool exterior = true;
	vec3 paint = v_paint;
	if (inbox(lp, livery_a) || inbox(lp, livery_b)) {
		paint = paint2_col;
	}
	float head = v_lights.x;
	int ind = int(v_lights.z + 0.5);
	float blink = step(0.5, fract(TIME * 1.45));
	float engine = v_misc.w;
	switch (slot) {
		case 0:
			alb = paint; rough = 0.22; metal = metallic_paint; cc = 1.0;
			break;
		case 1:
			alb = paint2_col; rough = 0.25; metal = 0.25; cc = 1.0;
			break;
		case 2:
			alb = vec3(0.022, 0.022, 0.025); rough = 0.55;
			break;
		case 3:
			alb = vec3(0.82, 0.82, 0.84); rough = 0.08; metal = 1.0;
			break;
		case 4: {
			vec3 t4 = texture(atlas, UV).rgb;
			alb = t4 * 0.85; rough = 0.88; spec = 0.3;
			break; }
		case 5:
			alb = rim_col; rough = 0.24; metal = 0.9;
			break;
		case 6:
			alb = interior_col * (0.85 + 0.3 * texture(noise_tex, lp.xz * 3.0 + lp.y).r); rough = 0.75; exterior = false;
			break;
		case 7: {
			vec3 t7 = texture(atlas, UV).rgb;
			alb = seat_col * (0.6 + t7 * 3.2); rough = 0.55; exterior = false;
			break; }
		case 8:
			alb = vec3(0.38, 0.36, 0.34); rough = 0.95; exterior = false;
			break;
		case 9: {
			vec3 t9 = texture(atlas, UV).rgb;
			alb = t9 * 0.55 + 0.15; rough = 0.05; metal = 0.65;
			float hl = head > 0.5 ? (head > 1.5 ? 10.0 : 6.5) : engine * 0.9;
			em = vec3(1.0, 0.96, 0.9) * hl * (0.35 + 0.65 * t9.r);
			break; }
		case 10: {
			vec3 t10 = texture(atlas, UV).rgb;
			alb = t10 * 0.7; rough = 0.08;
			float on = (head > 0.5 ? 1.0 : 0.0) + v_lights.y * 4.0;
			em = vec3(1.0, 0.03, 0.02) * on * (0.4 + t10.r) * 1.6;
			break; }
		case 11: {
			alb = vec3(0.45, 0.22, 0.03); rough = 0.1;
			int bit = lp.x < 0.0 ? 1 : 2;
			float on = ((ind & bit) != 0) ? blink : 0.0;
			em = vec3(1.0, 0.45, 0.04) * on * 6.0;
			break; }
		case 12:
			alb = vec3(0.6); rough = 0.1; em = vec3(1.0) * v_lights.w * 3.5;
			break;
		case 13: {
			vec3 t13 = texture(atlas, UV).rgb;
			alb = t13; rough = 0.4; em = t13 * night * 0.3 * step(0.5, head);
			break; }
		case 14: {
			alb = texture(atlas, UV).rgb * 0.7; rough = 0.35; metal = 0.5;
			break; }
		case 15: {
			bool red = lp.x < 0.0;
			float ph = fract(TIME * 2.1 + (red ? 0.0 : 0.5));
			float f = ((ph < 0.12) || (ph > 0.22 && ph < 0.34)) ? 1.0 : 0.0;
			f *= v_misc.z;
			alb = red ? vec3(0.45, 0.02, 0.02) : vec3(0.02, 0.05, 0.45); rough = 0.1;
			em = (red ? vec3(1.0, 0.05, 0.03) : vec3(0.06, 0.25, 1.0)) * f * 11.0;
			break; }
		case 16:
			alb = vec3(0.028); rough = 0.92; exterior = false;
			break;
		case 17: {
			vec3 t17 = texture(atlas, UV).rgb;
			alb = t17; rough = 0.25; cc = 1.0;
			break; }
		case 18: {
			vec3 t18 = texture(atlas, UV).rgb;
			alb = t18 * 0.25; rough = 0.2; exterior = false;
			em = t18 * (0.35 + night * 1.2) * engine * 1.4;
			break; }
		case 19:
			alb = vec3(0.05); rough = 0.02; metal = 1.0;
			break;
		case 20:
			alb = vec3(0.3, 0.29, 0.28); rough = 0.45; metal = 0.85;
			break;
		case 21: {
			vec3 t21 = texture(atlas, UV).rgb;
			alb = t21; rough = 0.4; em = t21 * (night * 1.6 + 0.04);
			break; }
		case 22: {
			float cf = step(0.5, fract((lp.x + lp.z) * 45.0)) * step(0.5, fract((lp.x - lp.z) * 45.0));
			alb = vec3(0.035 + 0.035 * cf); rough = 0.22; cc = 1.0;
			break; }
		case 23:
			alb = vec3(0.5, 0.34, 0.2) * (0.82 + 0.18 * sin(lp.x * 70.0)); rough = 0.6;
			break;
		case 24: {
			vec3 c = lp.x < -0.05 ? vec3(1.0, 0.05, 0.03) : (lp.x > 0.05 ? vec3(0.05, 1.0, 0.25) : vec3(1.0));
			alb = c * 0.3; rough = 0.1; em = c * (night * 5.0 + 0.3);
			break; }
		case 25:
		case 26:
			alb = vec3(0.02, 0.02, 0.022); rough = 0.5;
			break;
		case 27: {
			// boat hull by height above the design waterline: antifouling, boot stripe, topside paint
			if (lp.y < 0.05) {
				alb = vec3(0.045, 0.06, 0.1); rough = 0.7;
			} else if (lp.y < 0.17) {
				alb = vec3(0.028, 0.03, 0.034); rough = 0.18; cc = 1.0;
			} else {
				alb = paint; rough = 0.16; metal = metallic_paint * 0.5; cc = 1.0;
			}
			break; }
		case 28:
			// gelcoat (boat decks and superstructure) in the second colour
			alb = paint2_col; rough = 0.2; cc = 0.7;
			break;
		case 29: {
			// tinted boat glazing: near-black glass that mirrors the sky towards grazing angles
			float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
			alb = vec3(0.012, 0.018, 0.024); rough = 0.05; spec = 0.9;
			em = sky_refl * (0.05 + 0.55 * fr) * (1.0 - 0.85 * night);
			break; }
	}
	if (exterior) {
		float nz = texture(noise_tex, lp.xz * 0.9 + vec2(lp.y * 0.3)).r;
		float dm = clamp(v_misc.x * smoothstep(0.95, 0.12, lp.y) * (0.4 + nz) * 1.3, 0.0, 0.9);
		alb = mix(alb, vec3(0.3, 0.26, 0.2), dm);
		rough = mix(rough, 0.85, dm);
		cc *= 1.0 - dm;
		rough = mix(rough, rough * 0.4, wetness * (1.0 - dm));
		// soaked paint looks deeper and every outer surface gets a film of water
		alb *= 1.0 - 0.1 * wetness * (1.0 - dm);
		cc = max(cc, 0.6 * wetness * (1.0 - dm));
	}
	float br = v_misc.y;
	if (br > 0.0) {
		alb = mix(alb, vec3(0.03, 0.026, 0.024) * (0.5 + texture(noise_tex, lp.xz * 2.0).g), br);
		rough = mix(rough, 0.92, br);
		metal *= 1.0 - br;
		cc *= 1.0 - br;
		em *= 1.0 - br;
	}
	ALBEDO = alb * mix(1.0, ao, 0.55);
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	CLEARCOAT = cc;
	CLEARCOAT_ROUGHNESS = 0.04;
	EMISSION = em;
}
