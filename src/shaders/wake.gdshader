shader_type spatial;
// Boat wake foam (BoatWake): a ribbon lying on the sea. Its vertices ride the same swell as
// water.gdshader (keep the wave constants in step with sea.gd), so the foam follows the waves.
// The mesh is built in world space. COLOR: r foam strength, g age 0..1, b 1 on the bow-wave arms,
// a shallow-water damping of the swell (Sea.depth_k); UV.x runs across the ribbon, UV.y is metres
// along the track.
render_mode blend_mix, depth_draw_never, cull_disabled, world_vertex_coords, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
global uniform vec4 sea;        // Sea: x wave clock (s), y amplitude (m), z crest sharpness, w sea state 0..1

const vec2 K0 = vec2(0.01370, -0.08618);
const vec2 K1 = vec2(0.09813, -0.10374);
const vec2 K2 = vec2(-0.07152, -0.22145);
const vec2 K3 = vec2(0.40220, -0.11704);
const vec4 WW = vec4(0.925025, 1.183333, 1.511455, 2.026327);
const vec4 WA = vec4(0.40, 0.27, 0.19, 0.14);
const vec4 WP = vec4(0.0, 1.7, 4.1, 2.9);

varying vec3 wpos;

vec3 swell(vec2 k, float w, float a, float ph, vec2 xz) {
	float t = dot(k, xz) - w * sea.x + ph;
	float u = max((sin(t) + 1.0) * 0.5, 1e-4);
	float p = sea.z;
	float hp = 2.0 * pow(u, p) - 1.0 + 0.25 * (p - 1.0);
	return vec3(hp, k * (p * pow(u, p - 1.0) * cos(t))) * a;
}

void vertex() {
	vec3 w = VERTEX;
	float cam_dist = length(w - CAMERA_POSITION_WORLD);
	// the same distance fade of the short waves as the water mesh
	vec4 wf = vec4(1.0 - smoothstep(200.0, 450.0, cam_dist), 1.0 - smoothstep(110.0, 240.0, cam_dist),
		1.0 - smoothstep(60.0, 140.0, cam_dist), 1.0 - smoothstep(28.0, 70.0, cam_dist));
	vec3 r = swell(K0, WW.x, WA.x, WP.x, w.xz) * wf.x + swell(K1, WW.y, WA.y, WP.y, w.xz) * wf.y
		+ swell(K2, WW.z, WA.z, WP.z, w.xz) * wf.z + swell(K3, WW.w, WA.w, WP.w, w.xz) * wf.w;
	float k = sea.y * COLOR.a;
	w.y = r.x * k;                  // sea level is y = 0
	NORMAL = normalize(vec3(-r.y * k, 1.0, -r.z * k));
	wpos = w;
	// pulled towards the camera along the view ray: stays put on screen but never sinks into the
	// coarser water mesh
	vec3 to = w - CAMERA_POSITION_WORLD;
	float d = max(length(to), 0.001);
	VERTEX = w - to / d * min(0.06 + d * 0.006, d * 0.5);
}

void fragment() {
	float age = COLOR.g;
	float arm = COLOR.b;
	// world-anchored noise: the foam drifts with the water, not with the boat
	float n1 = texture(noise_tex, wpos.xz * 0.11 + vec2(TIME * 0.004, -TIME * 0.003)).r;
	float n2 = texture(noise_tex, wpos.xz * 0.37 + vec2(-TIME * 0.009, TIME * 0.007)).g;
	// streaks drawn out along the track (UV.y: metres the boat had travelled)
	float sk = texture(noise_tex, vec2(UV.x * 0.7 + n1 * 0.2, UV.y * 0.012)).g;
	float n = n1 * 0.3 + n2 * 0.4 + sk * 0.3;
	float edge = 1.0 - abs(UV.x * 2.0 - 1.0);
	float prof = smoothstep(0.0, 0.75, edge);
	// fresh foam is nearly solid; it breaks up into lace and streaks as it ages
	float th = mix(0.26, 0.7, sqrt(age)) + arm * 0.06;
	float foam = smoothstep(th, th + 0.12, n + prof * 0.1 - 0.05);
	// the churned water under it is full of bubbles: a paler turquoise band
	float aer = (0.32 + 0.3 * n) * (1.0 - 0.5 * age) * (1.0 - 0.6 * arm);
	float s = COLOR.r * prof;
	ALBEDO = mix(vec3(0.2, 0.47, 0.5), vec3(0.86, 0.89, 0.91), foam);
	ALPHA = clamp(s * max(aer, foam * 0.92), 0.0, 1.0);
	ROUGHNESS = mix(0.2, 0.72, foam);
	SPECULAR = 0.4;
}
