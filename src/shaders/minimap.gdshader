shader_type canvas_item;
// Round minimap: samples the pre-rendered city map around the player, rotated with the camera,
// with a soft vignette, a dark rim and a red / blue flash while wanted.

uniform sampler2D map_tex : filter_linear_mipmap, repeat_disable;
uniform vec2 center = vec2(0.5);     // map UV under the player
uniform float rot = 0.0;             // camera yaw
uniform float span = 0.03;           // map UV from the centre to the rim
uniform vec4 sea : source_color = vec4(0.03, 0.075, 0.13, 1.0);
uniform vec4 alert : source_color = vec4(0.0);   // rim tint (alpha = strength)
uniform float opacity = 1.0;

void fragment() {
	vec2 l = UV * 2.0 - 1.0;
	float r = length(l);
	float c = cos(rot);
	float s = sin(rot);
	vec2 w = vec2(l.x * c + l.y * s, -l.x * s + l.y * c);
	vec2 uv = center + w * span;
	vec3 col = texture(map_tex, uv).rgb;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		col = sea.rgb;
	}
	col *= mix(1.0, 0.7, smoothstep(0.5, 1.0, r));
	float aa = max(fwidth(r), 0.002) * 1.5;
	float inside = 1.0 - smoothstep(1.0 - aa, 1.0, r);
	float rim = smoothstep(0.935 - aa, 0.935, r);
	vec3 rim_col = mix(vec3(0.02, 0.025, 0.035), alert.rgb, alert.a);
	col = mix(col, rim_col, rim * 0.85);
	COLOR = vec4(col, inside * opacity);
}
