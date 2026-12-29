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
// Ice along the road: red = 0 dry .. 1 sheet ice, one texel every ice_step metres along
// (Course.ice_texture). ice_strength 0 turns it off (the town's roads).
uniform sampler2D ice_tex : filter_linear, repeat_disable;
uniform float ice_step = 4.0;
uniform float ice_count = 1.0;
uniform float ice_strength = 0.0;
uniform vec3 ice_color : source_color = vec3(0.66, 0.75, 0.86);

void fragment() {
	float x = UV.x;
	float s = UV.y;
	float n = texture(patch_noise, vec2(x * 0.11, s * 0.013)).r;
	float lane = centre_line > 0.5 ? half_width * 0.5 : half_width * 0.3;
	float tyre = smoothstep(0.6, 0.0, abs(abs(x) - lane)) * 0.35; // worn lanes
	vec3 c = mix(source_light(asphalt), source_light(asphalt_light), n * 0.7 + tyre * 0.3);
	// Gravel: speckled, with two worn wheel ruts and loose stones towards the edges.
	float grit = texture(patch_noise, vec2(x * 1.7, s * 1.3)).r;
	float rut = smoothstep(0.35, 0.0, abs(abs(x) - half_width * 0.45));
	vec3 g = mix(source_light(gravel_color), source_light(gravel_light), clamp(n * 0.6 + grit * 0.6 - 0.25 + rut * 0.25, 0.0, 1.0));
	g *= 1.0 - 0.12 * smoothstep(half_width - 0.6, half_width + 0.3, abs(x));
	c = mix(c, g, gravel);
	float aa = fwidth(x) * 1.2;
	float edge = (1.0 - smoothstep(0.0, aa + 0.02, abs(abs(x) - (half_width - 0.3)) - 0.09)) * edge_lines;
	float dash = step(fract(s / 12.0), 0.45);
	float centre = (1.0 - smoothstep(0.0, aa + 0.02, abs(x) - 0.07)) * dash * centre_line;
	c = mix(c, source_light(line_color), max(edge, centre) * (1.0 - gravel));
	// Past the asphalt: the sloping edge down into the ground, gravel and dust.
	float verge = smoothstep(half_width + 0.36, half_width + 0.5, abs(x));
	c = mix(c, mix(source_light(verge_color), source_light(verge_color) * 0.85, n), verge);
	// Ice: a pale, glassy sheen in patches, with frost streaks; the lines show through faintly.
	float icy = ice_strength * texture(ice_tex, vec2((s / ice_step + 0.5) / ice_count, 0.5)).r;
	float frost = texture(patch_noise, vec2(x * 0.35, s * 0.06)).r;
	icy *= smoothstep(0.15, 0.45, icy + frost * 0.35 - 0.1) * (1.0 - verge * 0.6);
	float streak = texture(patch_noise, vec2(x * 2.2, s * 0.02)).r;
	// Glassy blue-grey with pale frost streaks, the road and its lines still showing through.
	vec3 ice_c = source_light(ice_color) * (0.9 + 0.12 * streak) + vec3(0.18) * smoothstep(0.62, 0.8, streak);
	c = mix(c, ice_c, icy * 0.6);
	float tunnel = COLOR.r;
	float lamp = pow(max(0.0, cos(s / 12.0 * TAU)), 8.0) * smoothstep(5.0, 0.5, abs(x));
	ALBEDO = scene_colour(c * (1.0 - 0.75 * tunnel));
	EMISSION = scene_colour(vec3(1.0, 0.75, 0.4) * lamp * tunnel * 0.12);
	ROUGHNESS = mix(0.9, 0.25, icy);
	SPECULAR = mix(0.1, 0.5, icy);
}
