// Ground: terrain splat (grass/sand/rock/dirt weights in vertex colour) when UV2.x < 0,
// otherwise a single paved layer (sidewalk, plaza, concrete, roof, deck) tinted by vertex colour.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2DArray ground_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform bool far_lod = false;
global uniform float wetness;
global uniform sampler2D near_mask; // 32x32: r=1 far LOD visible, r=0 chunk drawn by near LOD

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (far_lod && texelFetch(near_mask, ivec2(round(CUSTOM0.xy * 255.0)), 0).r < 0.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec3 col;
	float rough;
	float macro = texture(noise_tex, wpos.xz / 310.0).r;
	if (UV2.x < 0.0) {
		// biplanar: project steep faces sideways so cliffs are not stretched
		vec3 wn = abs((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec2 pr = wn.y > 0.62 ? wpos.xz : (wn.x > wn.z ? wpos.zy : wpos.xy);
		vec2 uvt = pr / 7.0;
		vec4 w = COLOR;
		vec4 c = texture(ground_tex, vec3(uvt, 0.0)) * w.r;
		c += texture(ground_tex, vec3(uvt * 0.8, 1.0)) * w.g;
		c += texture(ground_tex, vec3(uvt * 0.45, 2.0)) * w.b;
		c += texture(ground_tex, vec3(uvt, 3.0)) * w.a;
		float tot = max(w.r + w.g + w.b + w.a, 0.001);
		c /= tot;
		col = c.rgb * (0.82 + 0.36 * macro);
		rough = c.a;
	} else {
		vec4 c = texture(ground_tex, vec3(UV, UV2.x));
		float m2 = texture(noise_tex, wpos.xz / 41.0).g;
		col = c.rgb * COLOR.rgb * (0.8 + 0.28 * macro) * (0.86 + 0.24 * m2);
		rough = c.a;
	}
	float puddle = smoothstep(0.58, 0.72, texture(noise_tex, wpos.xz / 21.0).g);
	col *= 1.0 - 0.32 * wetness;
	ROUGHNESS = mix(rough, 0.07, wetness * (0.35 + 0.65 * puddle));
	ALBEDO = col;
	SPECULAR = 0.4;
}
