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
