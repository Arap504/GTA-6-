shader_type sky;
// Procedural sky: day/dusk/night gradient, sun & moon, drifting clouds, stars.
// The radiance (reflection/ambient) cubemap pass skips the small details.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.4;
uniform float cloud_dark : hint_range(0.0, 1.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 flash_dir = vec3(0.0, 1.0, 0.0);   // towards the lightning bolt
uniform vec3 moon_dir = vec3(-0.3, 0.6, -0.74);
uniform float horizon_haze : hint_range(0.0, 1.0) = 0.3;
uniform float overcast : hint_range(0.0, 1.0) = 0.0;   // low, even rain-cloud deck
global uniform float night;
global uniform vec4 wind;
global uniform vec3 sun_dir;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 s = normalize(sun_dir);
	float sy = s.y;
	float day = smoothstep(-0.14, 0.22, sy);
	float dusk = 1.0 - smoothstep(0.0, 0.32, abs(sy + 0.03));
	vec2 dh = normalize(d.xz + vec2(1e-4));
	vec2 shz = normalize(s.xz + vec2(1e-4));
	float toward = dot(dh, shz) * 0.5 + 0.5;

	vec3 zen = mix(vec3(0.004, 0.008, 0.024), vec3(0.13, 0.3, 0.68), day);
	vec3 hor = mix(vec3(0.025, 0.035, 0.07), vec3(0.6, 0.74, 0.9), day);
	vec3 dusk_col = mix(vec3(0.75, 0.32, 0.3), vec3(1.0, 0.5, 0.18), toward);
	hor = mix(hor, dusk_col, dusk * (0.3 + 0.7 * toward * toward));
	zen = mix(zen, vec3(0.18, 0.17, 0.36), dusk * 0.45);
	float h = max(d.y, 0.0);
	vec3 col = mix(hor, zen, pow(h, 0.42));
	col = mix(col, hor * 1.05, horizon_haze * (1.0 - smoothstep(0.0, 0.25, h)));
	if (d.y < 0.0) {
		col = mix(hor, hor * vec3(0.32, 0.4, 0.48), min(-d.y * 5.0, 1.0));
	}

	float sd = max(dot(d, s), 0.0);
	float above = smoothstep(-0.22, 0.0, sy);
	col += vec3(1.0, 0.72, 0.42) * pow(sd, 6.0) * (0.18 + 0.7 * dusk) * above;
	col += vec3(1.0, 0.88, 0.7) * pow(sd, 60.0) * 0.5 * above;

	if (!AT_CUBEMAP_PASS) {
		float disk = smoothstep(0.99952, 0.99968, sd);
		col += vec3(1.0, 0.9, 0.75) * disk * 22.0 * smoothstep(-0.02, 0.03, sy);
		if (night > 0.01 && d.y > 0.0) {
			vec3 sp = d * 230.0;
			vec3 cell = floor(sp);
			float r = hash3(cell);
			if (r > 0.984) {
				vec3 cp = cell + 0.5 + (vec3(hash3(cell + 1.3), hash3(cell + 2.7), hash3(cell + 4.1)) - 0.5) * 0.6;
				float tw = 0.65 + 0.35 * sin(TIME * (1.5 + r * 6.0) + r * 50.0);
				col += vec3(0.85, 0.92, 1.0) * smoothstep(0.13, 0.0, length(sp - cp)) * night * tw * (r - 0.984) * 140.0 * smoothstep(0.0, 0.25, d.y);
			}
		}
	}
	vec3 m = normalize(moon_dir);
	float md = dot(d, m);
	if (!AT_CUBEMAP_PASS) {
		float mdisk = smoothstep(0.99965, 0.99978, md);
		float crater = texture(noise_tex, (d.xz - m.xz) * 60.0 + 0.5).r;
		col += vec3(0.86, 0.89, 0.96) * mdisk * (0.55 + 0.45 * crater) * 2.6 * night;
	}
	col += vec3(0.35, 0.45, 0.7) * pow(max(md, 0.0), 24.0) * 0.07 * night;

	if (d.y > 0.0) {
		vec2 cuv = d.xz / (d.y + 0.1) * 0.2 + wind.xy * TIME * 0.0012;
		float n = texture(noise_tex, cuv).r * 0.62 + texture(noise_tex, cuv * 2.6 + 0.31).g * 0.28;
		if (!AT_CUBEMAP_PASS) {
			n += texture(noise_tex, cuv * 7.3 + 0.7).a * 0.1;
		} else {
			n += 0.05;
		}
		float cov = mix(0.78, 0.22, cloud_cover);
		float cl = smoothstep(cov, cov + 0.2, n) * smoothstep(0.0, 0.1, d.y);
		float thick = smoothstep(cov, cov + 0.45, n);
		vec3 lit = mix(vec3(0.05, 0.06, 0.09), vec3(1.0), day);
		lit = mix(lit, vec3(1.0, 0.56, 0.36), dusk * 0.75);
		vec3 ccol = lit * (1.0 - thick * 0.5) * (1.0 - cloud_dark * 0.7);
		ccol += vec3(1.0, 0.78, 0.55) * pow(sd, 5.0) * 0.7 * (1.0 - thick) * above;
		col = mix(col, ccol, cl * 0.94);
	}
	if (overcast > 0.001) {
		// rain deck: an even grey layer under the clouds, lighter towards the horizon, with
		// slow-moving darker rain shafts hanging from it
		// at night the deck glows faintly with the city's lights from below
		vec3 deck_lo = mix(vec3(0.17, 0.13, 0.105), vec3(0.5, 0.53, 0.57), day);
		vec3 deck_hi = mix(vec3(0.055, 0.048, 0.05), vec3(0.3, 0.32, 0.36), day);
		deck_lo = mix(deck_lo, deck_lo * vec3(1.25, 0.95, 0.85), dusk * 0.5);
		vec3 deck = mix(deck_lo, deck_hi, smoothstep(0.0, 0.7, h)) * (1.0 - cloud_dark * 0.35);
		vec2 duv = d.xz / (abs(d.y) + 0.12) * 0.05 + wind.xy * TIME * 0.002;
		float dn = texture(noise_tex, duv).r;
		deck *= 0.82 + 0.36 * dn;
		float az = atan(d.x, d.z);
		float shafts = texture(noise_tex, vec2(az * 0.9 + TIME * 0.002, 0.37)).g;
		deck *= 1.0 - 0.3 * smoothstep(0.45, 0.8, shafts) * (1.0 - smoothstep(0.0, 0.25, h));
		float k = overcast * smoothstep(-0.2, 0.05, d.y);
		if (AT_CUBEMAP_PASS) {
			// reflections: rays bouncing down off the waves see the grey deck (dimmed, as they
			// would mostly meet the sea again), not the clear-sky colour under the horizon
			k = overcast;
			deck *= 1.0 - 0.45 * smoothstep(0.0, -0.3, d.y);
		}
		col = mix(col, deck, k);
	}
	// lightning: the whole deck brightens, most of all around the bolt
	float fd = pow(max(dot(d, normalize(flash_dir)), 0.0), 5.0);
	col += vec3(0.75, 0.8, 1.0) * flash * (0.3 + 1.3 * fd) * (0.4 + 0.6 * h);
	COLOR = col;
}
