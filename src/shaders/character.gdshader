// Skinned characters. Vertex COLOR.r = material slot (0 skin, 1 top, 2 bottom, 3 shoes, 4 hair,
// 5 head/face, 6 accent, 7 eyes-dark). Colours come from per-instance uniforms so one mesh variant
// serves many different people.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D faces : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D npc_atlas : source_color, filter_linear_mipmap, repeat_disable;
instance uniform vec4 skin_col : source_color = vec4(0.78, 0.58, 0.45, 1.0);
instance uniform vec4 top_col : source_color = vec4(0.2, 0.3, 0.5, 1.0);
instance uniform vec4 bottom_col : source_color = vec4(0.15, 0.15, 0.2, 1.0);
instance uniform vec4 shoe_col : source_color = vec4(0.1, 0.1, 0.1, 1.0);
instance uniform vec4 hair_col : source_color = vec4(0.12, 0.08, 0.05, 1.0);
instance uniform vec4 accent_col : source_color = vec4(0.8, 0.2, 0.2, 1.0);
instance uniform float face_idx = 0.0;
instance uniform float wet = 0.0;

varying flat int slot;
varying vec3 lpos;

void vertex() {
	slot = int(COLOR.r * 255.0 + 0.5);
	lpos = VERTEX;
}

void fragment() {
	vec3 c = skin_col.rgb;
	float rough = 0.55;
	float spec = 0.35;
	float n = texture(noise_tex, UV * 3.0).b;
	if (slot == 1) {
		c = top_col.rgb * (0.9 + 0.15 * n);
		rough = 0.88;
		spec = 0.2;
	} else if (slot == 2) {
		c = bottom_col.rgb * (0.88 + 0.16 * n);
		rough = 0.9;
		spec = 0.2;
	} else if (slot == 3) {
		c = shoe_col.rgb;
		rough = 0.45;
		spec = 0.4;
	} else if (slot == 4) {
		float strand = texture(noise_tex, vec2(UV.x * 18.0, UV.y * 1.5)).b;
		c = hair_col.rgb * (0.75 + 0.45 * strand);
		rough = 0.6;
		spec = 0.45;
	} else if (slot == 6) {
		c = accent_col.rgb;
		rough = 0.5;
	} else if (slot == 5) {
		if (UV.x >= 0.0 && UV.y >= 0.0 && UV.x <= 1.0 && UV.y <= 1.0) {
			float fi = floor(face_idx + 0.5);
			vec2 cell = vec2(mod(fi, 4.0), floor(fi / 4.0));
			vec4 f = texture(faces, (cell + UV) / 4.0);
			c = mix(c, f.rgb, f.a);
			rough = mix(rough, 0.3, f.a * 0.5);
		}
	}
	if (slot == 0 || slot == 5) {
		c *= 0.94 + 0.08 * n;
		// soft subsurface-like warmth
		BACKLIGHT = c * 0.25;
	}
	if (slot == 12) {
		// textured NPC-pack character (thin clothing shells: draw both sides)
		if (!FRONT_FACING) {
			NORMAL = -NORMAL;
		}
		c = texture(npc_atlas, UV).rgb;
		rough = 0.75;
		spec = 0.3;
	}
	ALBEDO = c * (1.0 - wet * 0.25);
	ROUGHNESS = mix(rough, 0.25, wet * 0.6);
	SPECULAR = spec;
}
