// Loading-screen artwork, drawn procedurally (no textures): four poster scenes of the game's
// places, slowly panning (parallax layers), crossfading from one to the next.
// 0 sunset over Marisol Beach: striped sun, sea, skyline, palms
// 1 neon night downtown: stars, lit towers, neon reflections in the bay
// 2 dawn over Cypress Keys: mist, cypress silhouettes, still water
// 3 dusk at the airfield: jet with contrail, runway lights
shader_type canvas_item;

uniform float aspect = 1.777;
uniform float card_a = 0.0;
uniform float card_b = 1.0;
uniform float mix_ab = 0.0;
uniform float pan = 0.0;        // 0..1 across a card's life
uniform float dim = 0.0;

float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
}

// skyline mask at x (y measured up from the horizon line): returns 1 inside a building, window id in w
float skyline(float x, float y, float n, float hmax, float seed, out vec2 w) {
	float c = floor(x * n);
	float fx = fract(x * n);
	float hh = (0.25 + 0.75 * pow(h1(c + seed), 2.0)) * hmax;
	if (h1(c * 3.1 + seed) > 0.85) hh *= 1.5;       // the odd tower
	float gap = step(0.06, fx) * step(fx, 0.94);
	w = vec2(floor(fx * 5.0), floor(y * n * 6.0)) + c * 17.0;
	return step(0.0, y) * step(y, hh) * gap;
}

// palm silhouette: base at b, height s
float palm(vec2 p, vec2 b, float s, float lean) {
	vec2 q = (p - b) / s;
	// trunk: a gentle curve
	float tx = lean * q.y * q.y;
	float trunk = step(abs(q.x - tx), 0.022 * (1.15 - q.y * 0.5)) * step(0.0, q.y) * step(q.y, 1.0);
	vec2 top = vec2(lean, 1.0);
	vec2 r = q - top;
	float m = trunk;
	for (int i = 0; i < 7; i++) {
		float a = -2.6 + float(i) * 0.75 + 0.15 * sin(float(i) * 2.3);
		vec2 d = vec2(cos(a), sin(a));
		float along = dot(r, d);
		// droop: the frond bends down with distance from the crown
		float drop = r.y + 0.6 * along * along;
		float len = 0.42;
		float wdt = 0.05 * sin(clamp(along / len, 0.0, 1.0) * 3.14159);
		float bent = abs(dot(vec2(r.x, drop), vec2(-d.y, d.x)));
		m = max(m, step(0.0, along) * step(along, len) * step(bent, wdt + 0.004));
	}
	return clamp(m, 0.0, 1.0);
}

float cypress(vec2 p, vec2 b, float s) {
	vec2 q = (p - b) / s;
	float w = 0.13 * (1.0 - q.y) * (0.75 + 0.25 * noise(vec2(q.y * 18.0, b.x * 9.0)));
	float tree = step(abs(q.x), w) * step(0.0, q.y) * step(q.y, 1.0);
	float trunk = step(abs(q.x), 0.012) * step(-0.12, q.y) * step(q.y, 0.05);
	return max(tree, trunk);
}

vec3 scene(vec2 uv, int id, float t) {
	// uv: x 0..aspect, y 0 (top) .. 1 (bottom)
	float horizon = 0.62;
	float y = uv.y;
	vec3 col;
	if (id == 0) {
		// --- sunset over the beach
		float g = clamp((horizon - y) / horizon, 0.0, 1.0);
		col = mix(vec3(1.0, 0.55, 0.32), vec3(0.98, 0.32, 0.45), smoothstep(0.0, 0.35, g));
		col = mix(col, vec3(0.32, 0.12, 0.42), smoothstep(0.35, 1.0, g));
		vec2 sc = vec2(aspect * 0.62 - t * 0.04, horizon - 0.16);
		float sd = length((uv - sc) * vec2(1.0, 1.0));
		float stripes = step(0.5, fract((uv.y - sc.y) * 38.0 + 0.2)) + step(uv.y, sc.y + 0.02);
		float sun = step(sd, 0.17) * clamp(stripes, 0.0, 1.0);
		col = mix(col, mix(vec3(1.0, 0.92, 0.45), vec3(1.0, 0.45, 0.4), clamp((uv.y - sc.y + 0.17) / 0.34, 0.0, 1.0)), sun);
		col += vec3(1.0, 0.5, 0.3) * 0.35 * exp(-sd * 5.0);
		// skyline far away
		vec2 w;
		float sk = skyline(uv.x + t * 0.03, horizon - y, 9.0, 0.16, 3.0, w);
		col = mix(col, vec3(0.27, 0.1, 0.33), sk);
		// sea with the sun's glitter
		if (y > horizon) {
			float d = (y - horizon) / (1.0 - horizon);
			col = mix(vec3(0.55, 0.22, 0.45), vec3(0.12, 0.05, 0.2), d);
			float gl = step(0.55, noise(vec2(uv.x * 30.0, y * 160.0 + t * 0.0) + vec2(TIME * 0.6, 0.0)));
			float band = exp(-pow((uv.x - sc.x) * (3.5 - d * 2.0), 2.0));
			col += vec3(1.0, 0.7, 0.4) * gl * band * (1.0 - d) * 0.8;
		}
		// beach
		float beach = step(0.86 + 0.02 * sin(uv.x * 3.0), y);
		col = mix(col, vec3(0.2, 0.08, 0.18), beach);
		// palms in front (faster parallax)
		float px = uv.x + t * 0.12;
		float pm = max(palm(vec2(px, 1.0 - y), vec2(0.25, 0.0), 0.62, 0.12), palm(vec2(px, 1.0 - y), vec2(0.42, 0.0), 0.48, -0.1));
		pm = max(pm, palm(vec2(px, 1.0 - y), vec2(aspect * 0.95, 0.0), 0.7, -0.14));
		col = mix(col, vec3(0.06, 0.02, 0.08), pm);
	} else if (id == 1) {
		// --- neon night downtown
		float g = clamp((horizon - y) / horizon, 0.0, 1.0);
		col = mix(vec3(0.35, 0.1, 0.45), vec3(0.03, 0.03, 0.12), smoothstep(0.0, 0.8, g));
		float st = step(0.996, h2(floor(uv * 300.0))) * g;
		col += vec3(st) * (0.6 + 0.4 * sin(TIME * 3.0 + uv.x * 50.0));
		vec2 w;
		float x = uv.x + t * 0.05;
		float back = skyline(x * 0.8, horizon - y, 11.0, 0.32, 7.0, w);
		col = mix(col, vec3(0.08, 0.05, 0.16), back);
		vec2 w2;
		float front = skyline(x, horizon - y, 7.0, 0.42, 11.0, w2);
		vec3 win = mix(vec3(1.0, 0.35, 0.75), vec3(0.3, 0.85, 1.0), step(0.5, h2(w2 * 0.37)));
		float lit = step(0.55, h2(w2)) * step(0.2, fract((horizon - y) * 7.0 * 6.0)) * step(0.25, fract(x * 7.0 * 5.0));
		col = mix(col, vec3(0.03, 0.02, 0.07) + win * lit * 0.9, front);
		if (y > horizon) {
			// reflections, rippled
			float d = (y - horizon);
			float rx = x + 0.004 * sin(y * 220.0 + TIME * 2.0);
			vec2 w3;
			float refl = skyline(rx, d * 1.4, 7.0, 0.42, 11.0, w3);
			vec3 rc = mix(vec3(1.0, 0.35, 0.75), vec3(0.3, 0.85, 1.0), step(0.5, h2(w3 * 0.37)));
			col = mix(vec3(0.05, 0.03, 0.12), vec3(0.01, 0.01, 0.04), d * 2.0);
			col += rc * refl * step(0.55, h2(w3)) * 0.35 * (1.0 - d * 2.0);
			col += vec3(1.0, 0.3, 0.7) * 0.12 * exp(-d * 9.0);
		}
		// neon glow at the horizon
		col += vec3(0.9, 0.2, 0.6) * 0.18 * exp(-abs(y - horizon) * 14.0);
	} else if (id == 2) {
		// --- dawn over the keys
		float g = clamp((horizon - y) / horizon, 0.0, 1.0);
		col = mix(vec3(1.0, 0.84, 0.6), vec3(0.55, 0.72, 0.78), smoothstep(0.0, 0.9, g));
		vec2 sc = vec2(aspect * 0.3 + t * 0.03, horizon - 0.05);
		col += vec3(1.0, 0.85, 0.55) * 0.6 * exp(-length(uv - sc) * 6.0);
		col = mix(col, vec3(1.0, 0.97, 0.88), step(length(uv - sc), 0.06));
		float x = uv.x + t * 0.06;
		float far = 0.0;
		for (int i = 0; i < 9; i++) {
			float bx = float(i) * 0.25 + h1(float(i)) * 0.12;
			far = max(far, cypress(vec2(fract(x * 0.5) * 2.4, horizon - y), vec2(bx, -0.005), 0.13 + 0.1 * h1(float(i) + 5.0)));
		}
		col = mix(col, vec3(0.45, 0.55, 0.5), far * 0.75);
		if (y > horizon) {
			float d = y - horizon;
			col = mix(vec3(0.85, 0.8, 0.66), vec3(0.25, 0.35, 0.33), smoothstep(0.0, 0.35, d));
			col += vec3(1.0, 0.9, 0.7) * 0.4 * exp(-pow((uv.x - sc.x) * 4.0, 2.0)) * step(0.5, noise(vec2(uv.x * 40.0, y * 200.0 + TIME)));
		}
		// mist
		col = mix(col, vec3(0.95, 0.92, 0.86), 0.35 * exp(-abs(y - horizon) * 10.0) * (0.7 + 0.3 * noise(vec2(uv.x * 3.0 + TIME * 0.05, y * 8.0))));
		float near = 0.0;
		float x2 = uv.x + t * 0.16;
		near = max(near, cypress(vec2(x2, 1.0 - y), vec2(0.18, 0.18), 0.75));
		near = max(near, cypress(vec2(x2, 1.0 - y), vec2(0.36, 0.2), 0.5));
		near = max(near, cypress(vec2(x2, 1.0 - y), vec2(aspect * 0.92, 0.16), 0.85));
		col = mix(col, vec3(0.08, 0.12, 0.1), near);
		col = mix(col, vec3(0.07, 0.1, 0.08), step(0.9 + 0.015 * sin(uv.x * 9.0), y));
	} else {
		// --- dusk at the airfield
		float g = clamp((horizon - y) / horizon, 0.0, 1.0);
		col = mix(vec3(0.98, 0.6, 0.38), vec3(0.15, 0.22, 0.45), smoothstep(0.0, 0.7, g));
		col = mix(col, vec3(0.05, 0.08, 0.2), smoothstep(0.7, 1.0, g));
		// clouds
		float cl = noise(vec2(uv.x * 2.5 + TIME * 0.01, y * 9.0)) * noise(vec2(uv.x * 6.0, y * 20.0));
		col = mix(col, vec3(1.0, 0.7, 0.6), smoothstep(0.25, 0.5, cl) * g * 0.5);
		// jet climbing with its contrail
		vec2 jp = vec2(mix(-0.2, aspect + 0.2, fract(TIME * 0.035)), 0.42 - 0.25 * fract(TIME * 0.035));
		vec2 dir = normalize(vec2(1.0, -0.25 / (aspect + 0.4)));
		vec2 r = uv - jp;
		float al = dot(r, dir);
		float sd = dot(r, vec2(-dir.y, dir.x));
		float trail = step(al, 0.0) * exp(al * 2.0) * exp(-pow(sd / (0.004 - al * 0.02), 2.0));
		col = mix(col, vec3(1.0, 0.92, 0.9), clamp(trail, 0.0, 0.8));
		float body = step(abs(sd), 0.006) * step(-0.05, al) * step(al, 0.02);
		float wing = step(abs(al + 0.015), 0.009) * step(abs(sd), 0.035);
		col = mix(col, vec3(0.05, 0.05, 0.08), max(body, wing));
		// tower and hangars
		vec2 w;
		float hg = skyline(uv.x * 0.6 + t * 0.03, horizon - y, 5.0, 0.07, 21.0, w);
		col = mix(col, vec3(0.08, 0.08, 0.14), hg);
		float tower = step(abs(uv.x - aspect * 0.78 + t * 0.03), 0.012) * step(horizon - 0.28, y) * step(y, horizon);
		tower = max(tower, step(abs(uv.x - aspect * 0.78 + t * 0.03), 0.035) * step(horizon - 0.32, y) * step(y, horizon - 0.26));
		col = mix(col, vec3(0.06, 0.06, 0.12), tower);
		if (y > horizon) {
			col = vec3(0.07, 0.07, 0.12);
			// runway in perspective with edge lights
			float d = (y - horizon) / (1.0 - horizon);
			float cx = aspect * 0.5;
			float half_w = 0.02 + d * 0.9;
			float onr = step(abs(uv.x - cx), half_w);
			col = mix(col, vec3(0.14, 0.14, 0.18), onr);
			float z = 1.0 / (d + 0.02);
			float dash = step(0.5, fract(z * 0.8 - TIME * 0.0)) * step(abs(uv.x - cx), 0.002 + d * 0.012);
			col = mix(col, vec3(0.9), dash * onr);
			float lights = step(abs(abs(uv.x - cx) - half_w), 0.003 + d * 0.01) * step(0.6, fract(z * 1.5));
			col += vec3(1.0, 0.8, 0.4) * lights * (0.8 + 0.2 * sin(TIME * 8.0));
		}
	}
	return col;
}

void fragment() {
	vec2 uv = vec2(UV.x * aspect, UV.y);
	// slow push-in
	vec2 c = vec2(aspect * 0.5, 0.5);
	uv = c + (uv - c) * (1.0 - 0.05 * pan);
	vec3 a = scene(uv, int(card_a), pan);
	vec3 col = a;
	if (mix_ab > 0.001) {
		vec3 b = scene(uv, int(card_b), 0.0);
		col = mix(a, b, mix_ab);
	}
	// grade: vignette, letterbox shade at the bottom for the text, grain
	float v = length((UV - 0.5) * vec2(1.0, 0.8));
	col *= 1.0 - 0.55 * smoothstep(0.35, 0.95, v);
	col *= 1.0 - 0.55 * smoothstep(0.55, 1.0, UV.y);
	col += (h2(UV * 900.0 + fract(TIME) * 37.0) - 0.5) * 0.035;
	col *= 1.0 - dim;
	COLOR = vec4(col, 1.0);
}
