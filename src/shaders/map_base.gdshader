shader_type canvas_item;
// Base layer of the 2D map: sea with depth shading, beaches, land with hill shading and
// vegetation on the slopes, faint contour lines. Rendered once into the map texture.

uniform sampler2D hm : filter_linear, repeat_disable;   // terrain heights (HM_N x HM_N, metres)
uniform float cells = 512.0;                           // HM_N - 1
uniform float cell_m = 8.0;
uniform vec4 deep : source_color = vec4(0.03, 0.075, 0.13, 1.0);
uniform vec4 shallow : source_color = vec4(0.065, 0.17, 0.25, 1.0);
uniform vec4 foam : source_color = vec4(0.2, 0.32, 0.4, 1.0);
uniform vec4 sand : source_color = vec4(0.42, 0.38, 0.29, 1.0);
uniform vec4 land : source_color = vec4(0.145, 0.15, 0.16, 1.0);
uniform vec4 forest : source_color = vec4(0.11, 0.19, 0.13, 1.0);
uniform vec4 rock : source_color = vec4(0.24, 0.23, 0.22, 1.0);
uniform vec4 grass : source_color = vec4(0.12, 0.165, 0.125, 1.0);
uniform vec4 urban_rect = vec4(0.0);   // x0, z0, x1, z1 in UV: flat city ground
uniform float beach_v = 2.0;
uniform float beach_v2 = 2.0;          // ... and north of which (the keys beyond) it is not           // UV.y south of which the low ground is beach sand
uniform float beach_u = 2.0;           // ...west of this UV.x (the mainland shore, not the airport)

float H(vec2 t) {
	return texture(hm, t).r;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	// texel centres of the height texture sit on the terrain grid vertices
	float n = cells + 1.0;
	vec2 t = (UV * cells + 0.5) / n;
	float h = H(t);
	float e = 1.0 / n;
	float dx = (H(t + vec2(e, 0.0)) - H(t - vec2(e, 0.0))) / (2.0 * cell_m);
	float dz = (H(t + vec2(0.0, e)) - H(t - vec2(0.0, e))) / (2.0 * cell_m);
	vec3 nr = normalize(vec3(-dx, 1.0, -dz));
	float shade = dot(nr, normalize(vec3(-0.6, 1.0, -0.8)));
	vec3 col;
	if (h < -0.15) {
		float d = clamp(-h / 22.0, 0.0, 1.0);
		col = mix(shallow.rgb, deep.rgb, sqrt(d));
		col = mix(foam.rgb, col, smoothstep(0.0, 1.2, -h));
	} else {
		float slope = length(vec2(dx, dz));
		bool urban = UV.x > urban_rect.x && UV.x < urban_rect.z && UV.y > urban_rect.y && UV.y < urban_rect.w;
		float veg = smoothstep(4.0, 14.0, h) * (1.0 - smoothstep(0.7, 1.2, slope));
		col = mix(urban ? land.rgb : grass.rgb, forest.rgb, veg);
		col = mix(col, rock.rgb, smoothstep(0.55, 1.0, slope) * 0.7);
		// beaches: low ground right at the water, the whole strip on the south shore
		float sand_h = (UV.y > beach_v && UV.y < beach_v2 && UV.x < beach_u) ? 3.45 : 2.4;
		col = mix(sand.rgb, col, smoothstep(sand_h - 0.9, sand_h, h));
		col *= 0.72 + 0.5 * clamp(shade, 0.0, 1.0);
		// faint contours every 10 m on the hills
		float c = abs(fract(h / 10.0 + 0.5) - 0.5) * 10.0;
		float w = fwidth(h) * 1.2 + 0.0001;
		col *= mix(0.9, 1.0, smoothstep(0.0, w, c) + (1.0 - smoothstep(6.0, 10.0, h)));
	}
	// dither against banding (the texture is stored at 16 bit)
	col += (hash(FRAGCOORD.xy) - 0.5) / 64.0;
	COLOR = vec4(col, 1.0);
}
