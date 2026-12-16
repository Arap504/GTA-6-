// GPU-skinned pedestrians drawn with MultiMesh.
// Mesh CUSTOM0 = (bone a, bone b, weight of a, slot + 16 * prop flag). Props: 1 phone, 2 bag, 4 umbrella.
// INSTANCE_CUSTOM = (frame row A, frame row B, blend A->B, unused).
// Instance colour (arrives multiplied into COLOR; the mesh has no vertex colours) = packed palette indices: r = skin + 40 hair, g = top + 40 bottom,
// b = shoes + 40 accent, a = face + 16 * props carried.
// Bone matrices: bone_tex, 3 texels (matrix rows) per bone, one row per animation frame.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform highp sampler2D bone_tex : filter_nearest, repeat_disable;
uniform sampler2D faces : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D npc_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 pal[36];
uniform float wet = 0.0;

varying flat int slot;
varying vec3 vcol;
varying flat float face;

void vertex() {
	int fa = int(INSTANCE_CUSTOM.x + 0.5);
	int fb = int(INSTANCE_CUSTOM.y + 0.5);
	float bl = INSTANCE_CUSTOM.z;
	int b0 = int(CUSTOM0.x + 0.5) * 3;
	int b1 = int(CUSTOM0.y + 0.5) * 3;
	float w0 = CUSTOM0.z;
	int code = int(CUSTOM0.w + 0.5);
	int prop = code / 16;
	int sl = code - prop * 16;

	vec4 r0 = texelFetch(bone_tex, ivec2(b0, fa), 0);
	vec4 r1 = texelFetch(bone_tex, ivec2(b0 + 1, fa), 0);
	vec4 r2 = texelFetch(bone_tex, ivec2(b0 + 2, fa), 0);
	if (w0 < 0.999) {
		float w1 = 1.0 - w0;
		r0 = r0 * w0 + texelFetch(bone_tex, ivec2(b1, fa), 0) * w1;
		r1 = r1 * w0 + texelFetch(bone_tex, ivec2(b1 + 1, fa), 0) * w1;
		r2 = r2 * w0 + texelFetch(bone_tex, ivec2(b1 + 2, fa), 0) * w1;
	}
	if (bl > 0.002) {
		vec4 q0 = texelFetch(bone_tex, ivec2(b0, fb), 0);
		vec4 q1 = texelFetch(bone_tex, ivec2(b0 + 1, fb), 0);
		vec4 q2 = texelFetch(bone_tex, ivec2(b0 + 2, fb), 0);
		if (w0 < 0.999) {
			float w1 = 1.0 - w0;
			q0 = q0 * w0 + texelFetch(bone_tex, ivec2(b1, fb), 0) * w1;
			q1 = q1 * w0 + texelFetch(bone_tex, ivec2(b1 + 1, fb), 0) * w1;
			q2 = q2 * w0 + texelFetch(bone_tex, ivec2(b1 + 2, fb), 0) * w1;
		}
		r0 = mix(r0, q0, bl);
		r1 = mix(r1, q1, bl);
		r2 = mix(r2, q2, bl);
	}
	vec4 p = vec4(VERTEX, 1.0);
	VERTEX = vec3(dot(r0, p), dot(r1, p), dot(r2, p));
	vec3 nn = NORMAL;
	NORMAL = normalize(vec3(dot(r0.xyz, nn), dot(r1.xyz, nn), dot(r2.xyz, nn)));

	int ia = int(COLOR.a + 0.5);
	int props = ia / 16;
	face = float(ia - props * 16);
	if (prop > 0 && (props & prop) == 0) {
		VERTEX = vec3(0.0);
	}
	int pr = int(COLOR.r + 0.5);
	int pg = int(COLOR.g + 0.5);
	int pb = int(COLOR.b + 0.5);
	vec3 c = pal[pr - (pr / 40) * 40].rgb;               // skin (also face)
	if (sl == 1) {
		c = pal[pg - (pg / 40) * 40].rgb;
	} else if (sl == 2) {
		c = pal[pg / 40].rgb;
	} else if (sl == 3) {
		c = pal[pb - (pb / 40) * 40].rgb;
	} else if (sl == 4) {
		c = pal[pr / 40].rgb;
	} else if (sl == 6) {
		c = pal[pb / 40].rgb;
	} else if (sl == 10) {
		// umbrella cloth: mostly black, every third one in the person's accent colour
		c = (int(face) % 3 == 0) ? pal[pb / 40].rgb * 0.85 : vec3(0.022, 0.022, 0.027);
	} else if (sl >= 8 && sl != 12) {
		c = vec3(0.012);
	}
	vcol = c;
	slot = sl;
}

void fragment() {
	vec3 c = vcol;
	float rough = 0.55;
	float spec = 0.35;
	float n = texture(noise_tex, UV * 3.0).b;
	if (slot == 1) {
		c *= 0.9 + 0.15 * n;
		rough = 0.88;
		spec = 0.2;
	} else if (slot == 2) {
		c *= 0.88 + 0.16 * n;
		rough = 0.9;
		spec = 0.2;
	} else if (slot == 3) {
		rough = 0.45;
		spec = 0.4;
	} else if (slot == 4) {
		float strand = texture(noise_tex, vec2(UV.x * 18.0, UV.y * 1.5)).b;
		c *= 0.75 + 0.45 * strand;
		rough = 0.6;
		spec = 0.45;
	} else if (slot == 6) {
		rough = 0.5;
	} else if (slot == 5) {
		if (UV.x >= 0.0 && UV.y >= 0.0 && UV.x <= 1.0 && UV.y <= 1.0) {
			float fi = floor(face + 0.5);
			vec2 cell = vec2(mod(fi, 4.0), floor(fi / 4.0));
			vec4 f = texture(faces, (cell + UV) / 4.0);
			c = mix(c, f.rgb, f.a);
			rough = mix(rough, 0.3, f.a * 0.5);
		}
	} else if (slot == 10) {
		rough = 0.3;
		spec = 0.5;
	} else if (slot >= 8) {
		rough = 0.2;
		spec = 0.6;
		if (slot == 9) {
			EMISSION = vec3(0.16, 0.24, 0.32);
		}
	}
	if (slot == 0 || slot == 5) {
		c *= 0.94 + 0.08 * n;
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
