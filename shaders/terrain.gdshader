shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/toon_light.gdshaderinc"

// Painted ground: two grass greens in big patches, darker forest floor, rock on steep or
// dug-out ground, sand by the water, dirt on the road shoulders.
uniform vec3 grass_light : source_color = vec3(0.55, 0.78, 0.25);
uniform vec3 grass_deep : source_color = vec3(0.27, 0.56, 0.2);
uniform vec3 forest_floor : source_color = vec3(0.12, 0.33, 0.16);
uniform vec3 rock_color : source_color = vec3(0.56, 0.53, 0.5);
uniform vec3 sand_color : source_color = vec3(0.9, 0.84, 0.66);
uniform vec3 dirt_color : source_color = vec3(0.62, 0.58, 0.45);
uniform vec3 flower_color : source_color = vec3(0.98, 0.86, 0.35);
uniform sampler2D patch_noise : filter_linear_mipmap, repeat_enable;
// Snow above this height (metres), thinning out on steep rock; very high = none.
uniform float snow_line = 100000.0;
uniform vec3 snow_color : source_color = vec3(0.93, 0.95, 0.99);

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float big = texture(patch_noise, world_pos.xz / 420.0).r;
	float mid = texture(patch_noise, world_pos.xz / 61.0).r;
	float fine = texture(patch_noise, world_pos.xz / 7.3).r;
	vec3 c = mix(source_light(grass_deep), source_light(grass_light), smoothstep(0.3, 0.7, big * 0.7 + mid * 0.3));
	c *= 0.9 + 0.2 * fine;
	c = mix(c, source_light(flower_color), smoothstep(0.78, 0.86, fine * 0.6 + mid * 0.5) * 0.35 * (1.0 - COLOR.g));
	c = mix(c, source_light(forest_floor), smoothstep(0.0, 0.7, COLOR.g));
	float steep = smoothstep(0.78, 0.6, world_normal.y);
	float rock = max(steep, COLOR.r * smoothstep(0.9, 0.75, world_normal.y));
	c = mix(c, source_light(rock_color) * (0.85 + 0.3 * mid), clamp(rock, 0.0, 1.0));
	c = mix(c, source_light(dirt_color) * (0.9 + 0.15 * fine), COLOR.a * 0.85);
	c = mix(c, source_light(sand_color), COLOR.b);
	float snow = smoothstep(snow_line - 40.0, snow_line + 80.0, world_pos.y + (big - 0.5) * 140.0 + (fine - 0.5) * 20.0);
	snow *= 1.0 - 0.75 * smoothstep(0.7, 0.45, world_normal.y);
	c = mix(c, source_light(snow_color) * (0.92 + 0.1 * mid), snow);
	ALBEDO = scene_colour(c);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
