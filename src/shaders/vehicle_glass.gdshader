shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
// Tinted automotive glass: Fresnel-weighted opacity so interiors read through side windows
// while grazing angles mirror the sky. Shares the dent deformation with the body.

#include "res://src/shaders/vehicle_dent.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.045, 0.06, 0.065);

void vertex() {
	vec3 nrm = NORMAL;
	VERTEX = dents(VERTEX, nrm);
	NORMAL = nrm;
}

void fragment() {
	if (misc.y > 0.5) {
		discard;
	}
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	ALBEDO = tint;
	ROUGHNESS = 0.03;
	METALLIC = 0.0;
	SPECULAR = 0.85;
	ALPHA = mix(0.3, 0.95, fres);
}
