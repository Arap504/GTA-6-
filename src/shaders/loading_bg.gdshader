shader_type canvas_item;
// Loading key art: three slanted panels of in-game scenes drawn in an inked, poster-like style
// (posterised colour, ink outlines, sunset duotone, halftone in the shadows). Each panel slowly
// pans and every so often a new scene sweeps in across it. One full-screen pass.
uniform sampler2D s0a : filter_linear, repeat_disable;
uniform sampler2D s0b : filter_linear, repeat_disable;
uniform sampler2D s1a : filter_linear, repeat_disable;
uniform sampler2D s1b : filter_linear, repeat_disable;
uniform sampler2D s2a : filter_linear, repeat_disable;
uniform sampler2D s2b : filter_linear, repeat_disable;
uniform vec3 wipe = vec3(1.0);
uniform vec3 age = vec3(0.0);     // running clock per panel (slow pan and push)
uniform float aspect = 1.7778;

float lum(vec3 c) { return dot(c, vec3(0.3, 0.55, 0.15)); }

vec3 ink(sampler2D tx, vec2 uv, vec2 frag) {
	vec2 px = vec2(1.6 / 960.0, 1.6 / 540.0);
	vec3 c = texture(tx, uv).rgb;
	float l = lum(c);
	float gx = lum(texture(tx, uv + vec2(px.x, 0)).rgb) - lum(texture(tx, uv - vec2(px.x, 0)).rgb);
	float gy = lum(texture(tx, uv + vec2(0, px.y)).rgb) - lum(texture(tx, uv - vec2(0, px.y)).rgb);
	float edge = smoothstep(0.06, 0.2, length(vec2(gx, gy)));
	// boost and posterise
	c = pow(c, vec3(0.85)) * 1.15;
	c = floor(c * 6.0 + 0.5) / 6.0;
	// sunset duotone over it
	vec3 duo = l < 0.5 ? mix(vec3(0.07, 0.02, 0.16), vec3(0.95, 0.18, 0.45), l * 2.0)
		: mix(vec3(0.95, 0.18, 0.45), vec3(1.0, 0.86, 0.45), (l - 0.5) * 2.0);
	c = mix(c, duo, 0.38);
	// halftone dots in the shadows
	vec2 cell = fract(frag / 6.0) - 0.5;
	float dotr = (1.0 - smoothstep(0.0, 0.45, l)) * 0.5;
	c *= 1.0 - 0.35 * step(length(cell), dotr);
	return c * (1.0 - edge * 0.85);
}

vec3 panel(int i, vec2 uv, float center, vec2 frag) {
	float a = i == 0 ? age.x : (i == 1 ? age.y : age.z);
	float w = i == 0 ? wipe.x : (i == 1 ? wipe.y : wipe.z);
	float ph = float(i) * 2.1;
	float zoom = 1.14 + 0.05 * sin(a * 0.17 + ph);
	vec2 suv = vec2(uv.x - center + 0.5, uv.y);
	suv = (suv - 0.5) / zoom + 0.5 + vec2(0.035 * sin(a * 0.11 + ph), 0.015 * cos(a * 0.13 + ph));
	// a diagonal sweep reveals the new scene, with a hot line on its edge
	float k = (1.0 - uv.y) * 0.6 + (uv.x - center) * 1.5 + 0.3;
	float front = w * 1.6 - 0.3;
	vec3 c;
	if (k < front) {
		c = i == 0 ? ink(s0b, suv, frag) : (i == 1 ? ink(s1b, suv, frag) : ink(s2b, suv, frag));
	} else {
		c = i == 0 ? ink(s0a, suv, frag) : (i == 1 ? ink(s1a, suv, frag) : ink(s2a, suv, frag));
	}
	float line = exp(-abs(k - front) * 60.0) * step(w, 0.999);
	c += vec3(1.0, 0.55, 0.3) * line * 1.5;
	return c;
}

void fragment() {
	vec2 uv = UV;
	vec2 frag = FRAGCOORD.xy;
	float xs = uv.x + (0.5 - uv.y) * 0.16;   // slanted panel borders
	float b1 = 0.345;
	float b2 = 0.655;
	float gap = 0.006;
	vec3 col;
	int i = xs < b1 ? 0 : (xs < b2 ? 1 : 2);
	float center = i == 0 ? 0.17 : (i == 1 ? 0.5 : 0.83);
	col = panel(i, uv, center, frag);
	// borders between the panels: dark gutter with a neon edge
	float d = min(abs(xs - b1), abs(xs - b2));
	col = mix(col, vec3(0.02, 0.0, 0.04), smoothstep(gap, gap * 0.6, d));
	col += vec3(1.0, 0.25, 0.5) * exp(-max(d - gap, 0.0) * 400.0) * 0.6 * step(gap * 0.6, d);
	// dark band behind the title, bottom shade for the small print, vignette
	col *= 1.0 - 0.55 * exp(-pow((uv.y - 0.47) * 4.5, 2.0));
	col *= 1.0 - 0.7 * smoothstep(0.72, 1.0, uv.y);
	vec2 v = uv - 0.5;
	col *= 1.0 - dot(v * vec2(1.0, 1.3), v * vec2(1.0, 1.3)) * 1.0;
	// grain
	float g = fract(sin(dot(frag + TIME * 61.0, vec2(12.9898, 78.233))) * 43758.5453);
	col += (g - 0.5) * 0.04;
	// letterbox
	float bar = 0.05;
	if (uv.y < bar || uv.y > 1.0 - bar) col = vec3(0.0);
	col += vec3(1.0, 0.25, 0.45) * 0.7 * (step(abs(uv.y - bar), 0.0015) + step(abs(uv.y - (1.0 - bar)), 0.0015));
	COLOR = vec4(col, 1.0);
}
