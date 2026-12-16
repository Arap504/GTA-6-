// Billboards (LED screens): UV = 0..1 over the board, UV2.x = first ad (cell of the 2x4 ad atlas),
// UV2.y = phase. Every few seconds the board turns to the next ad slat by slat (like a tri-vision
// sign); a light sweep runs across it, the LED grid shows up close. Bright by day, glowing at night.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool far_lod = false;
global uniform float night;
global uniform float wetness;
global uniform sampler2D near_mask;

void vertex() {
	if (far_lod && texelFetch(near_mask, ivec2(round(CUSTOM0.xy * 255.0)), 0).r < 0.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec2 g = vec2(2.0, 4.0);
	float ph = UV2.y;
	float T = TIME / 7.0 + ph;
	float k = floor(T);
	float f = fract(T);
	float slat = floor(UV.x * 12.0);
	float at = 0.84 + slat * 0.01;
	float idx = mod(UV2.x + k + step(at, f), 8.0);
	float shade = smoothstep(0.0, 0.025, abs(f - at));
	vec2 lp = clamp(UV, vec2(0.006), vec2(0.994));
	vec2 auv = (vec2(mod(idx, 2.0), floor(idx / 2.0)) + lp) / g;
	vec3 c = textureGrad(atlas, auv, dFdx(UV / g), dFdy(UV / g)).rgb;
	vec2 px = fract(lp * vec2(160.0, 80.0));
	float grid = smoothstep(0.0, 0.2, min(px.x, px.y)) * smoothstep(1.0, 0.8, max(px.x, px.y));
	float near = clamp(1.0 - length(VERTEX) / 45.0, 0.0, 1.0);
	c *= shade * mix(1.0, 0.7 + 0.3 * grid, near);
	float sw = fract(TIME * 0.09 + ph * 3.1) * 2.2 - 0.6;
	float sweep = smoothstep(0.07, 0.0, abs(UV.x + UV.y * 0.25 - sw));
	ALBEDO = c * 0.3;
	ROUGHNESS = mix(0.35, 0.12, wetness);
	SPECULAR = 0.5;
	EMISSION = c * (0.55 + night * 1.45) + vec3(sweep * (0.18 + night * 0.3));
}
