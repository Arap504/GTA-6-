// Rain streaks: every drop is one camera-facing quad animated entirely on the GPU. Drops live in
// two boxes around the camera (a dense near box and a sparse wide one for depth) and wrap at the
// box faces, so they stay fixed in the world while the camera moves. The streak is drawn along
// the drop's velocity relative to the camera: driving fast slants the rain towards the lens.
// CUSTOM0.xyz = random position in the box (0..1), CUSTOM0.w = random cull value (0..1).
// VERTEX.x = side (-1..1), VERTEX.y = 0 at the drop's head .. 1 at the end of its tail.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform float intensity = 0.0;          // share of drops drawn (0..1)
uniform float near_box = 16.0;          // horizontal size of the near box (m)
uniform float far_box = 44.0;           // ... of the wide box
uniform float far_share = 0.4;          // share of drops in the wide box
uniform float box_h = 15.0;
uniform float fall_speed = 9.5;         // m/s
uniform vec3 wind_vel = vec3(0.0);      // horizontal drift (m/s)
uniform vec3 cam_vel = vec3(0.0);       // camera velocity (m/s)
uniform float px_k = 0.0016;            // world size of one pixel at 1 m from the camera
uniform float near_fade = 1.3;          // drops closer than this fade out (cockpit: cabin)
uniform vec3 tint : source_color = vec3(0.7, 0.74, 0.8);
uniform float opacity = 0.5;

varying float v_alpha;
varying vec2 v_uv;

void vertex() {
	vec4 sd = CUSTOM0;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	float far_l = step(fract(sd.x * 13.71 + sd.z * 7.37 + sd.y * 3.17), far_share);
	float bw = mix(near_box, far_box, far_l);
	float bh = box_h * mix(1.0, 1.5, far_l);
	float spd = fall_speed * (0.84 + 0.32 * fract(sd.y * 17.3 + sd.w * 3.1));
	vec3 vel = vec3(wind_vel.x, -spd, wind_vel.z);
	vec3 org = cam - vec3(bw * 0.5, bh * 0.42, bw * 0.5);
	vec3 bsize = vec3(bw, bh, bw);
	vec3 p = org + mod(sd.xyz * bsize + vel * TIME - org, bsize);
	vec3 rel = vel - cam_vel;
	float rl = length(rel);
	vec3 dir = rel / max(rl, 0.001);
	float len = clamp(rl * 0.07, 0.55, 2.0);
	vec3 mid = p - dir * len * VERTEX.y;
	vec3 to_cam = cam - mid;
	float d = length(to_cam);
	vec3 side = cross(dir, to_cam / max(d, 0.001));
	float sl = length(side);
	side = sl > 0.0001 ? side / sl : vec3(1.0, 0.0, 0.0);
	float w0 = mix(0.0095, 0.024, far_l);
	float w = max(w0, d * px_k * 1.6);
	vec3 world = mid + side * VERTEX.x * w;
	// fades: drop culling by rain amount, the box faces (wrapping), the lens
	float on = step(sd.w, intensity);
	vec3 q = (p - org) / bsize;
	float edge = max(abs(q.x - 0.5), abs(q.z - 0.5)) * 2.0;
	float fade = (1.0 - smoothstep(0.72, 1.0, edge)) * smoothstep(0.0, 0.1, q.y) * (1.0 - smoothstep(0.86, 1.0, q.y));
	fade *= smoothstep(near_fade * 0.3, near_fade, d) * mix(0.4, 1.0, smoothstep(1.5, 6.0, d));
	v_alpha = on * fade * max(w0 / w, 0.4) * mix(1.0, 0.8, far_l);
	v_uv = VERTEX.xy;
	VERTEX = on > 0.5 ? (VIEW_MATRIX * vec4(world, 1.0)).xyz : vec3(0.0);
}

void fragment() {
	float across = 1.0 - v_uv.x * v_uv.x;
	float along = smoothstep(0.0, 0.1, v_uv.y) * (1.0 - smoothstep(0.6, 1.0, v_uv.y));
	ALBEDO = tint;
	ALPHA = clamp(v_alpha * across * along * opacity, 0.0, 1.0);
}
