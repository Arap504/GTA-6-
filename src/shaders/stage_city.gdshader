// Loading-screen city: building facades with procedural windows (lit by night), per-instance tint.
shader_type spatial;

uniform float night = 0.0;
varying vec3 wp;
varying vec3 wn;

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 base = COLOR.rgb;
	float side = step(abs(wn.y), 0.5);
	vec2 uv = abs(wn.x) > 0.5 ? wp.zy : wp.xy;
	vec2 cell = uv / vec2(2.6, 3.3);
	vec2 f = fract(cell);
	vec2 id = floor(cell);
	float win = step(0.16, f.x) * step(f.x, 0.84) * step(0.22, f.y) * step(f.y, 0.82) * side * step(4.0, wp.y);
	// shop fronts: a glass band at street level
	float shop = side * step(0.6, wp.y) * step(wp.y, 3.4);
	float lit = step(0.62 - night * 0.3, h(id + vec2(COLOR.a * 91.0, 0.0)));
	vec3 glass = vec3(0.06, 0.08, 0.11);
	ALBEDO = mix(base, glass, max(win * 0.9, shop * 0.8));
	ROUGHNESS = mix(0.85, 0.12, max(win, shop));
	METALLIC = max(win, shop) * 0.4;
	vec3 warm = mix(vec3(1.0, 0.78, 0.5), vec3(0.75, 0.85, 1.0), step(0.7, h(id * 1.3)));
	EMISSION = win * lit * warm * (0.15 + night * 2.4) + shop * vec3(1.0, 0.85, 0.6) * (0.1 + night * 1.6);
}
