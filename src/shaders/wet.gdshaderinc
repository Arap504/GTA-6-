// Shared wet-weather helpers for the ground and road shaders: rain rings in standing water and a
// cheap mirror reflection for puddles (the mobile renderer has no screen-space reflections).

global uniform float wetness;
global uniform float rain_ripple;   // rain amount where ripples are enabled by the preset (0 = off)
global uniform vec3 sky_refl;       // colour of the sky seen in puddles

float wet_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Expanding rings where drops hit standing water: returns a horizontal normal offset (world xz).
vec2 rain_ripples(vec2 p, float t) {
	vec2 n = vec2(0.0);
	for (int l = 0; l < 2; l++) {
		vec2 q = p * 2.7 + vec2(float(l) * 0.37, float(l) * 0.71);
		vec2 c = floor(q) + float(l) * 41.0;
		vec2 f = fract(q) - 0.5;
		float h = wet_hash(c);
		vec2 off = (vec2(wet_hash(c + 3.1), wet_hash(c + 7.7)) - 0.5) * 0.36;
		float age = fract(t * (0.9 + 0.5 * h) + h * 7.0);
		vec2 dv = f - off;
		float r = length(dv);
		float x = (r - age * 0.3) * 34.0;
		float ring = sin(clamp(x, -3.14159, 3.14159)) * (1.0 - age) * (1.0 - age);
		n += dv / max(r, 0.001) * ring;
	}
	return n * 0.45;
}

// What a puddle mirrors along the reflected view ray R (world): the sky above and darker
// surroundings (buildings, trees) towards the horizon. `enclosed` 0 open land .. 1 street canyon.
vec3 puddle_env(vec3 R, float enclosed) {
	float up = clamp(R.y, 0.0, 1.0);
	vec3 sky = sky_refl * (0.8 + 0.45 * up);
	float wall = (1.0 - smoothstep(0.06, 0.42, up)) * mix(0.45, 0.88, enclosed);
	return mix(sky, sky_refl * 0.16, wall);
}

// Applies standing water to a surface: returns the emission (mirror) and updates the normal,
// albedo, roughness and specular. `pw` = puddle weight 0..1.
vec3 apply_puddle(float pw, vec3 at, vec3 cam, mat4 view, float enclosed, float t,
		inout vec3 normal, inout vec3 albedo, inout float rough, inout float spec) {
	vec3 nw = vec3(0.0, 1.0, 0.0);
	if (rain_ripple > 0.0) {
		vec2 rn = rain_ripples(at.xz, t) * rain_ripple;
		nw = normalize(vec3(rn.x, 1.0, rn.y));
		normal = normalize(mix(normal, (view * vec4(nw, 0.0)).xyz, pw));
	}
	vec3 vdir = normalize(at - cam);
	vec3 R = reflect(vdir, nw);
	// (the base reflectance is lifted above water's 2-3 %: the fake sky here is far dimmer relative
	// to the ground than a real overcast sky, and puddles would otherwise read as black holes)
	float fres = 0.07 + 0.93 * pow(1.0 - clamp(-vdir.y, 0.0, 1.0), 5.0);
	albedo *= 1.0 - 0.45 * pw;
	rough = mix(rough, 0.18, pw);
	spec = mix(spec, 0.12, pw);
	return puddle_env(R, enclosed) * fres * pw;
}
