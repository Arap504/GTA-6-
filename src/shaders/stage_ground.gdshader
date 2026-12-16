// Loading-screen city ground: the boulevard along x (lanes, dashes, edge lines), cross streets
// every 120 m, sidewalks, and paving behind them. Wet-looking (glossy) at night.
shader_type spatial;

uniform float night = 0.0;
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float az = abs(wp.z);
	float cx = abs(mod(wp.x + 60.0, 120.0) - 60.0);
	float road = max(step(az, 7.0), step(cx, 7.0) * step(az, 200.0));
	float walk = (1.0 - road) * max(step(az, 11.0), step(cx, 11.0));
	vec3 asphalt = vec3(0.07, 0.07, 0.08);
	vec3 pave = vec3(0.32, 0.31, 0.3);
	vec3 col = mix(vec3(0.22, 0.21, 0.2), pave, walk);
	col = mix(col, asphalt, road);
	// markings on the boulevard (not inside the junctions)
	float along = step(az, 7.0) * step(7.5, cx);
	float dash = step(az, 0.12) * step(0.5, fract(wp.x / 6.0));
	float edge = step(abs(az - 6.5), 0.08);
	float lane = step(abs(az - 3.5), 0.06) * step(0.6, fract(wp.x / 4.0));
	col = mix(col, vec3(0.9, 0.75, 0.3), dash * along);
	col = mix(col, vec3(0.85), max(edge, lane) * along);
	// zebra crossings at the junction mouths
	float zebra = step(az, 6.5) * step(abs(cx - 9.0), 1.6) * step(0.5, fract(wp.z / 1.2));
	col = mix(col, vec3(0.85), zebra);
	ALBEDO = col;
	ROUGHNESS = mix(0.9, 0.25 - night * 0.1, road);
	METALLIC = road * night * 0.35;
}
