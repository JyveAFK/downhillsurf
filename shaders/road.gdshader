shader_type spatial;

#include "res://shaders/toon_light.gdshaderinc"

// UV.x = metres across the road (0 = centre), UV.y = metres along it.
// COLOR.r = 1 inside tunnels (darker, with lamp glows).
uniform vec3 asphalt : source_color = vec3(0.36, 0.37, 0.42);
uniform vec3 asphalt_light : source_color = vec3(0.46, 0.47, 0.52);
uniform vec3 line_color : source_color = vec3(0.95, 0.95, 0.92);
uniform float half_width = 3.6;
uniform vec3 verge_color : source_color = vec3(0.58, 0.55, 0.47);
// 1 = dashed centre line (two lanes), 0 = none.
uniform float centre_line = 1.0;
// 1 = white edge lines.
uniform float edge_lines = 1.0;
// 1 = a pale gravel path instead of asphalt.
uniform float gravel = 0.0;
uniform vec3 gravel_color : source_color = vec3(0.78, 0.72, 0.6);
uniform vec3 gravel_light : source_color = vec3(0.88, 0.83, 0.72);
uniform sampler2D patch_noise : filter_linear_mipmap, repeat_enable;

void fragment() {
	float x = UV.x;
	float s = UV.y;
	float n = texture(patch_noise, vec2(x * 0.11, s * 0.013)).r;
	float lane = centre_line > 0.5 ? half_width * 0.5 : half_width * 0.3;
	float tyre = smoothstep(0.6, 0.0, abs(abs(x) - lane)) * 0.35; // worn lanes
	vec3 c = mix(asphalt, asphalt_light, n * 0.7 + tyre * 0.3);
	// Gravel: speckled, with two worn wheel ruts and loose stones towards the edges.
	float grit = texture(patch_noise, vec2(x * 1.7, s * 1.3)).r;
	float rut = smoothstep(0.35, 0.0, abs(abs(x) - half_width * 0.45));
	vec3 g = mix(gravel_color, gravel_light, clamp(n * 0.6 + grit * 0.6 - 0.25 + rut * 0.25, 0.0, 1.0));
	g *= 1.0 - 0.12 * smoothstep(half_width - 0.6, half_width + 0.3, abs(x));
	c = mix(c, g, gravel);
	float aa = fwidth(x) * 1.2;
	float edge = (1.0 - smoothstep(0.0, aa + 0.02, abs(abs(x) - (half_width - 0.3)) - 0.09)) * edge_lines;
	float dash = step(fract(s / 12.0), 0.45);
	float centre = (1.0 - smoothstep(0.0, aa + 0.02, abs(x) - 0.07)) * dash * centre_line;
	c = mix(c, line_color, max(edge, centre) * (1.0 - gravel));
	// Past the asphalt: the sloping edge down into the ground, gravel and dust.
	float verge = smoothstep(half_width + 0.36, half_width + 0.5, abs(x));
	c = mix(c, mix(verge_color, verge_color * 0.85, n), verge);
	float tunnel = COLOR.r;
	float lamp = pow(max(0.0, cos(s / 12.0 * TAU)), 8.0) * smoothstep(5.0, 0.5, abs(x));
	ALBEDO = c * (1.0 - 0.75 * tunnel);
	EMISSION = vec3(1.0, 0.75, 0.4) * lamp * tunnel * 0.12;
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
}
