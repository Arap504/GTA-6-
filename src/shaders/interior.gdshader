shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Interiors: architecture, furniture and decor in one material (one draw call per interior).
// UV2.x selects the mode:
//   0..15  interior texture array layer (CityStyle.IL), UV = tiling coordinates, UV2.y = roughness
//   20     decor atlas (UV = atlas coordinates), UV2.y = roughness
//   21     decor atlas, self-lit (screens, menu boards, signs)
//   30     emissive colour (light fixtures, LEDs), UV2.y = strength
//   40     window: the city outside (sky, skyline, lit windows at night) with parallax
//   50     plain colour (furniture), UV2.y = roughness, UV.x = metallic
// COLOR.rgb tints, COLOR.a is baked occlusion.

uniform sampler2DArray layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D decor : source_color, filter_linear_mipmap_anisotropic;
uniform float view_height = 0.0;   // eye height above the street (upper floors look down on the city)
global uniform float night;

varying flat float mode;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	mode = UV2.x;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash1(float x) {
	return fract(sin(x * 127.1 + 1.7) * 43758.5453);
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// What a window looks out on: a street of buildings across the road under the sky.
vec3 outside(vec3 dir, vec3 n_out, vec3 p) {
	float dn = max(dot(dir, n_out), 0.06);
	vec3 t_ax = normalize(cross(vec3(0.0, 1.0, 0.0), n_out));
	float elev = dir.y;
	vec3 sky_day = mix(vec3(0.86, 0.9, 0.94), vec3(0.45, 0.64, 0.92), clamp(elev * 2.2 + 0.15, 0.0, 1.0));
	vec3 sky_night = mix(vec3(0.06, 0.07, 0.11), vec3(0.012, 0.016, 0.035), clamp(elev * 2.0, 0.0, 1.0));
	vec3 sky = mix(sky_day, sky_night, night);
	vec3 col = sky;
	// a far row (120 m) and a near row (55 m) of buildings
	for (int row = 0; row < 2; row++) {
		float D = row == 0 ? 120.0 : 55.0;
		vec3 hit = p + dir * (D / dn);
		float u = dot(hit, t_ax) + float(row) * 37.0;
		float h = hit.y - p.y + view_height + 1.4;
		float wcol = row == 0 ? 26.0 : 19.0;
		float cid = floor(u / wcol) + float(row) * 91.0;
		float bh = (row == 0 ? 30.0 : 10.0) + hash1(cid) * (row == 0 ? 90.0 : 34.0);
		float solid = step(fract(u / wcol), 0.86);
		if (h > 0.0 && h < bh && solid > 0.5) {
			float shade = hash1(cid + 5.0);
			vec3 bday = mix(vec3(0.52, 0.56, 0.62), vec3(0.74, 0.7, 0.62), shade);
			vec3 bcol = mix(bday, vec3(0.025, 0.03, 0.045), night);
			vec2 wc = vec2(u / 2.6, h / 3.3);
			vec2 wf = fract(wc);
			float win = step(0.22, wf.x) * step(wf.x, 0.78) * step(0.28, wf.y) * step(wf.y, 0.82);
			float lit = step(0.58, hash2(floor(wc) + vec2(cid, 0.0)));
			vec3 wday = vec3(0.3, 0.36, 0.44) * (0.8 + 0.4 * hash2(floor(wc) + 3.0));
			vec3 wnight = vec3(1.0, 0.78, 0.48) * 1.7 * lit;
			bcol = mix(bcol, mix(wday, wnight, night), win);
			col = mix(bcol, sky, row == 0 ? 0.42 : 0.16);
		}
		if (h <= 0.0) {
			// the street below (upper floors)
			vec3 gday = vec3(0.36, 0.37, 0.38);
			vec3 gnight = vec3(0.025, 0.025, 0.03) + vec3(1.0, 0.7, 0.4) * 0.35 * step(0.92, hash2(floor(hit.xz / 6.0)));
			col = mix(mix(gday, gnight, night), sky, 0.25);
		}
	}
	return col;
}

void fragment() {
	vec3 tint = COLOR.rgb;
	float ao = COLOR.a;
	float r = UV2.y;
	if (mode < 15.5) {
		vec3 t = texture(layers, vec3(UV, mode)).rgb;
		ALBEDO = t * tint * ao;
		ROUGHNESS = r;
	} else if (mode < 20.5) {
		ALBEDO = texture(decor, UV).rgb * tint * ao;
		ROUGHNESS = r;
	} else if (mode < 21.5) {
		vec3 t = texture(decor, UV).rgb;
		ALBEDO = t * 0.12;
		EMISSION = t * tint * 1.35;
		ROUGHNESS = 0.15;
	} else if (mode < 30.5) {
		ALBEDO = tint * 0.25;
		EMISSION = tint * r;
		ROUGHNESS = 0.5;
	} else if (mode < 40.5) {
		vec3 dir = normalize(wpos - CAMERA_POSITION_WORLD);
		vec3 o = outside(dir, -wnrm, wpos);
		ALBEDO = vec3(0.0);
		EMISSION = o * mix(1.15, 1.0, night);
		ROUGHNESS = 0.04;
		SPECULAR = 0.7;
	} else {
		ALBEDO = tint * ao;
		ROUGHNESS = r;
		METALLIC = UV.x;
	}
}
