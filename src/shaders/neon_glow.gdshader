// Soft halo round neon strips: additive quads, UV.y runs across the halo (0 edge, 0.5 the tube).
// Same animation as the tubes in props.gdshader (chase / breathe / colour cycle / steady per block).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

global uniform float night;
varying vec3 wp;

void vertex() {
	if (night < 0.02) {
		VERTEX = vec3(0.0);
	}
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float h = hash(floor(wp.xz / 40.0));
	vec3 col = COLOR.rgb;
	float pat = 1.0;
	if (h < 0.3) {
		pat = 0.3 + 0.7 * pow(0.5 + 0.5 * sin((wp.x + wp.z) * 0.45 + wp.y * 0.55 - TIME * 4.0), 2.0);
	} else if (h < 0.55) {
		pat = 0.55 + 0.45 * sin(TIME * 1.7 + h * 40.0);
	} else if (h < 0.75) {
		float s = fract(TIME * 0.12 + h * 7.0) * 3.0;
		col = s < 1.0 ? mix(col, col.brg, s) : (s < 2.0 ? mix(col.brg, col.gbr, s - 1.0) : mix(col.gbr, col, s - 2.0));
	}
	float a = 1.0 - abs(UV.y * 2.0 - 1.0);
	a = a * a * a;
	float fade = 1.0 - smoothstep(150.0, 400.0, length(VERTEX));
	// fade out where the halo is seen edge-on or right in front of the camera (it would smear
	// into a beam)
	fade *= smoothstep(0.3, 0.75, abs(dot(NORMAL, VIEW))) * smoothstep(4.0, 12.0, length(VERTEX));
	ALBEDO = col * a * night * pat * 0.45 * fade;
}
