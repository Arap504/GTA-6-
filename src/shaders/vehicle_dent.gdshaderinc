// Shared per-vehicle instance state + collision-dent deformation for vehicle body and glass.
// Every vehicle shader includes this first so instance uniform indices match between materials
// that share one GeometryInstance (body + glass surfaces of the same mesh).
instance uniform vec4 dent0 = vec4(0.0);
instance uniform vec4 dent1 = vec4(0.0);
instance uniform vec4 dent2 = vec4(0.0);
instance uniform vec4 dent3 = vec4(0.0);
instance uniform vec3 paint_col : source_color = vec3(0.6, 0.6, 0.62);
instance uniform vec3 paint2_col : source_color = vec3(0.92, 0.92, 0.93);
instance uniform vec4 lights = vec4(0.0);   // x head 0/1/2, y brake, z indicator bits (1 L, 2 R), w reverse
instance uniform vec4 misc = vec4(0.0);     // x dirt, y burnt, z siren, w engine running
instance uniform float metallic_paint = 0.45;
// Wipers. y > 0: running, x = seconds since this run started, y = cycle period, z = share of the
// cycle spent sweeping (1 = continuous, less = intermittent), w = seconds the glass went unwiped
// before the run. y < 0: free running on TIME (traffic), period -y, x = phase offset in seconds.
// y = 0: parked, x = seconds since parking.
instance uniform vec4 wiper = vec4(1000.0, 0.0, 1.0, 0.0);

// Windshield frame in model space (per model): base = bottom centre of the glass, w = half width;
// up = unit vector up the glass, w = slant length; wiper_geo = pivot offsets across the car (driver,
// passenger) and blade reach. The pivots sit just below the glass on the cowl.
uniform vec4 ws_base = vec4(0.0, 1.0, -0.8, 0.6);
uniform vec4 ws_up = vec4(0.0, 0.53, 0.85, 0.9);
uniform vec4 wiper_geo = vec4(0.0);
const float WIPER_SWEEP = 1.6;
const float WIPER_DROP = 0.035;

vec3 ws_normal() {
	return vec3(0.0, ws_up.z, -ws_up.y);
}

vec3 wiper_pivot(int k) {
	return ws_base.xyz + vec3(k == 0 ? wiper_geo.x : wiper_geo.y, 0.0, 0.0) - ws_up.xyz * WIPER_DROP;
}

// Seconds into the current wiper cycle (and the cycle period); period 0 when parked.
vec2 wiper_clock() {
	if (wiper.y > 0.0) {
		return vec2(wiper.x, wiper.y);
	}
	if (wiper.y < 0.0) {
		return vec2(TIME + wiper.x, -wiper.y);
	}
	return vec2(wiper.x, 0.0);
}

float wiper_angle() {
	vec2 ck = wiper_clock();
	if (ck.y <= 0.0) {
		return 0.0;
	}
	float c = fract(ck.x / ck.y);
	if (c >= wiper.z) {
		return 0.0;
	}
	return WIPER_SWEEP * 0.5 * (1.0 - cos(6.2831853 * c / wiper.z));
}

vec3 rot_axis(vec3 v, vec3 k, float a) {
	float c = cos(a);
	float s = sin(a);
	return v * c + cross(k, v) * s + k * dot(k, v) * (1.0 - c);
}

vec3 apply_dent(vec3 p, vec4 d, inout vec3 nrm) {
	if (d.w <= 0.0) {
		return p;
	}
	vec3 dv = p - d.xyz;
	float dist = length(dv);
	float f = 1.0 - clamp(dist / 0.75, 0.0, 1.0);
	f = f * f * (3.0 - 2.0 * f);
	if (f <= 0.0) {
		return p;
	}
	vec3 inward = normalize(vec3(-d.x, 0.7 - d.y, -d.z * 0.55) + vec3(0.0, 0.0001, 0.0));
	float crumple = sin(p.x * 23.0 + p.z * 17.0) * sin(p.y * 29.0 + p.x * 11.0);
	p += inward * f * d.w * (1.0 + 0.4 * crumple);
	nrm = normalize(nrm + (dv / max(dist, 0.001)) * f * d.w * 2.2 + vec3(crumple, -crumple, crumple) * f * d.w * 1.5);
	return p;
}

vec3 dents(vec3 p, inout vec3 nrm) {
	p = apply_dent(p, dent0, nrm);
	p = apply_dent(p, dent1, nrm);
	p = apply_dent(p, dent2, nrm);
	p = apply_dent(p, dent3, nrm);
	return p;
}
