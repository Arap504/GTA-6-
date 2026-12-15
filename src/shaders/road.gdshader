// Asphalt with procedural markings (no decal geometry -> no z-fighting, one draw call).
// UV.x = lateral offset from centreline (m), UV.y = distance along road (m)
// UV2.x = lanes per direction, UV2.y = lane width (m) (runway mode: UV2 = half width, length)
// COLOR.r = median width / 10, COLOR.g = edge lines, COLOR.a = light (tunnel darkening)
// COLOR.b = marking mode: 0 normal, 0.25 crosswalk + stop line (u<0), 0.5 runway,
//           0.75 crosswalk + stop line (u>0), 1 none
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D asphalt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform bool far_lod = false;
global uniform sampler2D near_mask; // 32x32: r=1 far LOD visible, r=0 chunk drawn by near LOD

varying vec3 wpos;

#include "res://src/shaders/wet.gdshaderinc"

float band(float x, float c, float w, float aa) {
	return 1.0 - smoothstep(w * 0.5 - aa, w * 0.5 + aa, abs(x - c));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// CUSTOM0.xy = chunk index / 255. Collapse geometry of chunks that the near LOD already draws.
	if (far_lod && texelFetch(near_mask, ivec2(round(CUSTOM0.xy * 255.0)), 0).r < 0.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec4 a = texture(asphalt, wpos.xz / 6.5);
	float macro = texture(noise_tex, wpos.xz / 140.0).r;
	vec3 col = a.rgb * (0.86 + 0.28 * macro);
	float rough = a.a;
	float white = 0.0;
	float yel = 0.0;
	float mode = COLOR.b;
	float u = UV.x;
	float v = UV.y;
	float au = abs(u);
	float lanes = UV2.x;
	float lw = UV2.y;
	float hm = COLOR.r * 5.0;
	float aa = max(fwidth(u), 0.01);
	float wear = 0.72 + 0.28 * texture(noise_tex, wpos.xz / 3.0).b;
	if (mode < 0.12) {
		// regular road: centre line / median, dashed lane lines, edge lines
		if (hm < 0.05) {
			yel = band(au, 0.13, 0.12, aa);
		} else {
			yel = band(au, hm + 0.18, 0.13, aa);
			col = mix(col, vec3(0.5, 0.5, 0.47), step(au, hm));
		}
		float dash = step(fract(v / 9.0), 0.36);
		float wl = 0.0;
		for (int k = 1; k < 4; k++) {
			if (float(k) < lanes) {
				wl = max(wl, band(au, hm + float(k) * lw, 0.13, aa) * dash);
			}
		}
		float edge = COLOR.g * band(au, hm + lanes * lw - 0.28, 0.15, aa);
		white = max(wl, edge);
		float g = smoothstep(hm + lanes * lw - 0.6, hm + lanes * lw, au) * (1.0 - COLOR.g);
		col *= 1.0 - 0.25 * g;
	} else if (mode < 0.37 || (mode > 0.62 && mode < 0.87)) {
		// crosswalk (zebra) next to an intersection + stop line on the approach side
		float half_w = hm + lanes * lw;
		float zebra = step(0.6, v) * step(v, 3.6) * step(fract(u / 1.1 + 0.25), 0.5) * step(au, half_w - 0.35);
		float side = mode < 0.5 ? -1.0 : 1.0;
		float stopl = step(4.05, v) * step(v, 4.5) * step(0.0, u * side) * step(au, half_w - 0.3) * step(0.2, au);
		white = max(zebra, stopl);
		if (hm < 0.05) {
			yel = band(au, 0.13, 0.12, aa) * step(3.9, v);
		}
	} else if (mode < 0.62) {
		// runway: centreline dashes, edge lines, threshold bars, touchdown zone
		float len = UV2.y;
		float d_end = min(v, len - v);
		float centre = band(au, 0.0, 0.9, aa) * step(fract(v / 50.0), 0.6) * step(60.0, d_end);
		float edge = band(au, lanes - 1.2, 0.9, aa);
		float thr = step(6.0, d_end) * step(d_end, 36.0) * step(fract(au / 3.6), 0.55) * step(au, lanes - 3.0) * step(1.8, au);
		float tdz = step(150.0, d_end) * step(d_end, 172.0) * band(au, 9.0, 3.0, aa);
		white = max(max(centre, edge), max(thr, tdz));
	}
	white *= wear;
	yel *= wear;
	col = mix(col, vec3(0.82, 0.62, 0.12), yel);
	col = mix(col, vec3(0.86), white);
	rough = mix(rough, 0.55, max(white, yel));
	col *= COLOR.a;
	float spec = 0.5;
	if (wetness > 0.01) {
		// wet asphalt: darker with a sheen; standing water in dips and along the kerbs
		col *= 1.0 - 0.42 * wetness;
		rough = mix(rough, 0.28, wetness);
		float pn = texture(noise_tex, wpos.xz / 17.0).g;
		float gutter = smoothstep(0.75, 0.0, abs(au - (hm + lanes * lw) + 0.45)) * (1.0 - COLOR.g) * step(mode, 0.12);
		float pw = smoothstep(0.55, 0.7, pn + gutter * 0.22) * smoothstep(0.3, 0.75, wetness);
		if (pw > 0.005) {
			vec3 nrm = NORMAL;
			EMISSION = apply_puddle(pw, wpos, CAMERA_POSITION_WORLD, VIEW_MATRIX, 1.0 - COLOR.g, TIME,
				nrm, col, rough, spec);
			NORMAL = nrm;
		}
	}
	ROUGHNESS = rough;
	ALBEDO = col;
	SPECULAR = spec;
}
