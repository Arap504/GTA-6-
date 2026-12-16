shader_type canvas_item;
// Studio intro: warm film light leaks drifting over black (amber, red, magenta, violet), a slow
// build-up and a bright flare that opens onto the studio logo. `t` is the intro clock in seconds.

uniform float t = 0.0;
uniform float flare_t = 4.0;   // the flare peaks here
uniform float after = 0.22;    // leak strength left behind the logo

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + 7.1; a *= 0.5; }
	return v;
}

void fragment() {
	vec2 uv = UV;
	float asp = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 p = vec2(uv.x / asp, uv.y);
	// soft vertical light bands sweeping sideways, warped by slow noise
	float w = fbm(vec2(p.x * 1.6 + t * 0.12, p.y * 0.7 - t * 0.05));
	float band1 = smoothstep(0.55, 0.0, abs(uv.x - (0.15 + 0.5 * fract(t * 0.07)) + (w - 0.5) * 0.5));
	float band2 = smoothstep(0.45, 0.0, abs(uv.x - (0.95 - 0.6 * fract(t * 0.05 + 0.3)) + (w - 0.5) * 0.6));
	float blob = fbm(p * 1.3 + vec2(t * 0.09, -t * 0.06));
	vec3 amber = vec3(1.0, 0.45, 0.08);
	vec3 red = vec3(0.75, 0.08, 0.03);
	vec3 magenta = vec3(0.85, 0.1, 0.55);
	vec3 violet = vec3(0.45, 0.15, 0.95);
	vec3 col = amber * band1 * (0.6 + blob) + red * pow(blob, 2.0) * 0.9;
	float m = smoothstep(2.0, 3.6, t);   // the colour turns to magenta / violet before the flare
	col = mix(col, magenta * band2 * (0.5 + blob) + violet * pow(1.0 - uv.y, 3.0) * band2 * 0.6, m * 0.7);
	// flicker like a film gate, a slow build-up from black
	float flick = 0.85 + 0.15 * noise(vec2(t * 9.0, 0.0));
	float build = smoothstep(0.0, 1.2, t);
	// the flare: a hot horizontal streak that blooms to fill the frame, then settles behind the logo
	float ft = t - flare_t;
	float flare = exp(-ft * ft * 6.0);
	float streak = exp(-pow((uv.y - 0.46) * 9.0, 2.0)) * smoothstep(1.4, 0.0, abs(ft));
	vec3 hot = vec3(1.0, 0.78, 0.5);
	float leak = (t < flare_t) ? 1.0 : mix(1.0, after, smoothstep(0.0, 1.2, ft));
	col = col * flick * build * leak + hot * (streak * 1.6 + flare * 1.1);
	// film grain and a vignette
	col += (hash(uv * 900.0 + fract(t * 23.0)) - 0.5) * 0.04;
	col *= 1.0 - 0.6 * pow(length(uv - 0.5) * 1.25, 2.4);
	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
