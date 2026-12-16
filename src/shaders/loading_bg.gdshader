shader_type canvas_item;
// Loading backdrop: a dark sunset with a striped retro sun on the horizon, a moving neon grid
// floor and a few palm silhouettes. Cheap: one full-screen pass, no textures.
uniform float aspect = 1.7778;

float palm(vec2 p, vec2 base, float h, float lean) {
	// trunk
	float y = (base.y - p.y) / h;
	float tx = base.x + lean * y * y * h;
	float trunk = step(0.0, y) * step(y, 1.0) * step(abs(p.x - tx), 0.006 + 0.004 * (1.0 - y));
	// fronds: thin arcs from the top
	vec2 top = vec2(base.x + lean * h, base.y - h);
	vec2 d = p - top;
	float r = length(d);
	float a = atan(d.y, d.x);
	float fr = 0.0;
	for (int i = 0; i < 7; i++) {
		float ang = -2.9 + float(i) * 0.47;
		float da = abs(mod(a - ang + 3.14159, 6.28318) - 3.14159);
		float droop = r * 0.9;
		fr = max(fr, step(r, h * 0.55) * step(da, 0.11 * (1.0 - r / (h * 0.55)) + 0.02 * droop));
	}
	return max(trunk, fr);
}

void fragment() {
	vec2 uv = UV;
	vec2 p = vec2(uv.x * aspect, uv.y);
	float hor = 0.62;
	vec3 col;
	if (uv.y < hor) {
		float k = uv.y / hor;
		col = mix(vec3(0.03, 0.01, 0.07), vec3(0.32, 0.03, 0.18), pow(k, 1.6));
		col = mix(col, vec3(0.95, 0.32, 0.12), pow(k, 6.0) * 0.8);
		// sun
		vec2 sc = vec2(0.5 * aspect, hor - 0.04);
		float sr = 0.17;
		float sd = length(p - sc);
		float sy = (p.y - (sc.y - sr)) / (2.0 * sr);
		vec3 sun = mix(vec3(1.0, 0.85, 0.35), vec3(1.0, 0.15, 0.35), clamp(sy, 0.0, 1.0));
		float bands = step(0.0, sin((p.y - TIME * 0.02) * 120.0) + 1.6 - sy * 2.6);
		float inside = smoothstep(sr, sr - 0.004, sd) * (sy < 0.45 ? 1.0 : bands);
		col = mix(col, sun, inside);
		col += vec3(1.0, 0.25, 0.3) * 0.25 * exp(-max(sd - sr, 0.0) * 9.0);
		// stars
		vec2 g = floor(p * 140.0);
		float s = fract(sin(dot(g, vec2(12.9898, 78.233))) * 43758.5453);
		col += vec3(step(0.996, s) * (1.0 - k) * (0.5 + 0.5 * sin(TIME * 2.0 + s * 50.0)));
	} else {
		// neon grid floor rushing towards the camera
		float d = (uv.y - hor);
		float z = 0.08 / max(d, 0.001);
		float gx = (p.x - 0.5 * aspect) * z;
		float gz = z + TIME * 0.9;
		float lx = abs(fract(gx * 2.0) - 0.5);
		float lz = abs(fract(gz) - 0.5);
		float w = fwidth(gx * 2.0) * 1.2;
		float wz = fwidth(gz) * 1.2;
		float line = max(smoothstep(w, 0.0, lx - 0.0), smoothstep(wz, 0.0, lz));
		vec3 base = mix(vec3(0.12, 0.02, 0.12), vec3(0.01, 0.0, 0.03), clamp(d * 3.0, 0.0, 1.0));
		col = base + vec3(1.0, 0.18, 0.55) * line * (0.35 + 0.6 * smoothstep(0.0, 0.3, d));
		col += vec3(1.0, 0.3, 0.3) * 0.35 * exp(-d * 30.0);
	}
	// palm silhouettes on both sides
	float pm = palm(p, vec2(0.1 * aspect, 0.74), 0.34, 0.1);
	pm = max(pm, palm(p, vec2(0.17 * aspect, 0.76), 0.24, -0.08));
	pm = max(pm, palm(p, vec2(0.91 * aspect, 0.76), 0.36, -0.12));
	col = mix(col, vec3(0.015, 0.0, 0.025), pm);
	// darken behind the letters and vignette
	col *= 1.0 - 0.25 * exp(-pow((uv.y - 0.47) * 5.0, 2.0)) * smoothstep(0.75, 0.1, abs(uv.x - 0.5));
	vec2 v = uv - 0.5;
	col *= 1.0 - dot(v, v) * 1.1;
	// scanlines
	col *= 0.93 + 0.07 * sin(uv.y * 900.0);
	COLOR = vec4(col, 1.0);
}
