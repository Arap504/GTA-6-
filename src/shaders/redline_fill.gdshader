shader_type canvas_item;
// Fill for the REDLINE I wordmark (on a CanvasGroup): the white letters drawn by the group are
// recoloured with flowing red-to-orange heat streaks, brighter at the top of the letters.

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float t = 0.0;
uniform float top = 0.4;      // screen v of the letters' top and bottom
uniform float bottom = 0.6;

void fragment() {
	vec4 c = textureLod(screen_texture, SCREEN_UV, 0.0);
	if (c.a < 0.002) {
		discard;
	}
	vec2 p = SCREEN_UV;
	float ly = clamp((p.y - top) / max(bottom - top, 0.001), 0.0, 1.0);
	float w = sin(p.x * 6.0 + t * 0.9 + sin(p.y * 22.0 - t * 1.1) * 1.4) + 0.5 * sin(p.x * 13.0 - t * 1.7 + ly * 3.0);
	float streak = 0.5 + 0.5 * sin(ly * 26.0 + w * 2.2 - t * 2.4);
	vec3 deep = vec3(0.30, 0.0, 0.04);
	vec3 red = vec3(0.92, 0.06, 0.07);
	vec3 orange = vec3(1.0, 0.42, 0.08);
	vec3 hot = vec3(1.0, 0.78, 0.55);
	float g = clamp(0.5 + 0.35 * w + 0.35 * (0.5 - ly), 0.0, 1.0);
	vec3 col = mix(deep, red, smoothstep(0.05, 0.55, g));
	col = mix(col, orange, smoothstep(0.55, 0.95, g));
	col = mix(col, hot, pow(streak, 10.0) * 0.45 * (1.0 - ly));
	col *= 0.7 + 0.45 * streak;
	col *= mix(1.15, 0.55, ly);
	// a bright glint sweeping across now and then
	float sweep = fract(t * 0.12) * 2.6 - 0.8;
	col += hot * smoothstep(0.06, 0.0, abs(p.x - sweep - (ly - 0.5) * 0.08)) * 0.7;
	COLOR = vec4(col * c.rgb, c.a);
}
