shader_type canvas_item;
// Rounded-rectangle mask for a TextureRect (the phone screen wallpaper).

uniform vec2 rect_size = vec2(422.0, 812.0);   // logical px
uniform float radius = 46.0;

void fragment() {
	vec2 p = UV * rect_size;
	vec2 h = rect_size * 0.5;
	vec2 q = abs(p - h) - (h - vec2(radius));
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	vec4 c = texture(TEXTURE, UV);
	c.a *= clamp(0.5 - d, 0.0, 1.0);
	COLOR = c;
}
