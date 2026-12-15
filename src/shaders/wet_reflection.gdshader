// Reflections of lamps and vehicle lights on wet ground: a soft glowing streak stretched from
// below the light towards the camera, peaking where a mirror would show the light. All four
// corners share the light's ground point; the vertex shader spreads them out.
// VERTEX = ground point under the light, UV = corner (x -1..1, y 0..1), UV2.x = light height,
// UV2.y = brightness, COLOR = light colour, NORMAL = the way the light shines (UP = all round).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

global uniform float night;
global uniform float wetness;
uniform float always_on = 0.0;     // vehicle lights: on by day too (switched per instance)
instance uniform vec2 lights = vec2(1.0);   // vehicles: x headlights, y tail lights (COLOR.a picks)

varying vec2 v_uv;
varying float v_k;
varying float v_peak;
varying vec3 v_col;

void vertex() {
	vec3 g = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec2 tc = cam.xz - g.xz;
	float dist = max(length(tc), 0.01);
	vec2 dir = tc / dist;
	vec2 side = vec2(-dir.y, dir.x);
	float hl = max(UV2.x, 0.1);
	float hc = max(cam.y - g.y, 0.25);
	float mirror = dist * hl / (hl + hc);
	float len = clamp(dist * 0.35, 1.0, 12.0) * (0.55 + 0.45 * wetness);
	float a = max(mirror - 0.3 * len, 0.0);
	float b = min(mirror + 0.7 * len, dist - 0.8);
	b = max(b, a + 0.2);
	float along = mix(a, b, UV.y);
	float wid = 0.1 + 0.005 * dist + 0.03 * hl;
	vec2 p = g.xz + dir * along + side * UV.x * wid;
	v_uv = UV;
	v_peak = clamp((mirror - a) / (b - a), 0.0, 1.0);
	float on = max(night, always_on) * mix(lights.y, lights.x, COLOR.a);
	// head and tail lights only shine one way: no reflection seen from behind the light
	vec3 fw = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	if (abs(fw.y) < 0.9) {
		on *= smoothstep(-0.05, 0.45, dot(normalize(fw.xz), dir));
	}
	// Fresnel: wet ground mirrors at grazing angles; looking steeply down (close to the
	// camera) there is little reflection
	float hd = max(dist - along, 0.0);
	float cosv = hc / sqrt(hc * hc + hd * hd);
	float fres = 0.06 + 0.94 * pow(1.0 - cosv, 3.0);
	v_k = on * fres * smoothstep(0.15, 0.6, wetness) * UV2.y * (1.0 - smoothstep(90.0, 150.0, dist));
	v_col = COLOR.rgb;
	VERTEX = v_k > 0.001 ? (VIEW_MATRIX * vec4(p.x, g.y, p.y, 1.0)).xyz : vec3(0.0);
}

void fragment() {
	float across = exp(-v_uv.x * v_uv.x * 3.5);
	float dy = v_uv.y - v_peak;
	float along = exp(-dy * dy * (dy < 0.0 ? 60.0 : 7.0)) * smoothstep(1.0, 0.75, v_uv.y);
	ALBEDO = v_col * across * along * v_k * 1.1;
}
