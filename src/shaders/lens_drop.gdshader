// Raindrops on the camera lens (LensDrops): one soft, out-of-focus water bead per rect, drawn
// without reading the screen (no extra copy pass on tiled mobile GPUs). Like a tiny lens the bead
// shows the world upside down: bright sky in its lower half, the darker street above, a glint and
// a dark rim. A running drop is the same bead at the bottom of a taller rect with a wet trail
// above it.
// COLOR carries the drop: r = seed, g = run (0 beaded .. 1 trail of 1.5 bead widths),
// b = defocus, a = opacity.
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform vec3 sky_col = vec3(0.65, 0.7, 0.75);
uniform vec3 ground_col = vec3(0.12, 0.13, 0.14);

void fragment() {
	vec4 c = COLOR;
	float k = 1.0 + 1.5 * c.g;
	float soft = mix(0.12, 0.38, c.b);
	// in bead radii, y down; the bead centre sits one radius above the bottom edge
	vec2 q = vec2(UV.x * 2.0 - 1.0, (UV.y * 2.0 - 1.0) * k);
	vec2 b = q - vec2(0.0, k - 1.0);
	// slightly irregular outline
	float wob = 0.05 * sin(atan(b.y, b.x) * 3.0 + c.r * 40.0);
	float d = length(b) - 1.0 + wob;
	float bead = smoothstep(0.0, -soft, d);
	// trail: a thin film tapering towards the top
	float tw = 0.36 * smoothstep(-k, k - 1.0, q.y) * step(q.y, k - 1.0);
	float trail = smoothstep(0.0, -0.25, abs(q.x) - tw) * c.g;

	float t = clamp(b.y, -1.0, 1.0);
	vec3 col = mix(ground_col, sky_col, smoothstep(-0.55, 0.75, t));
	float rim = smoothstep(-0.5, -0.06, d) * bead;
	col *= 1.0 - 0.55 * rim;
	// glint up-left and the bright crescent the bead focuses at its bottom
	float glint = smoothstep(0.26, 0.02, length(b - vec2(-0.34, -0.44)));
	float cres = smoothstep(0.22, 0.0, abs(length(b * vec2(1.25, 1.0) + vec2(0.0, 0.12)) - 0.7)) * smoothstep(0.15, 0.7, t);
	col += (sky_col + 0.25) * (glint * 0.95 + cres * 0.3) * (1.0 - 0.6 * c.b);
	// defocus lowers contrast
	col = mix(col, mix(ground_col, sky_col, 0.5), 0.35 * c.b);

	float a = bead * (0.3 + 0.38 * rim + 0.5 * glint);
	a = max(a, trail * 0.28 * (1.0 - bead));
	COLOR = vec4(col, a * c.a);
}
