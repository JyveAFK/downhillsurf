shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

#include "res://addons/noise_terrain/shaders/colour.gdshaderinc"
// Fluffy anime cumulus: each cloud is a cluster of round puffs. Lit by hand in three soft
// bands from the sun, greyer and bluer towards the flat base, with a bright silver rim.
uniform vec3 lit_color : source_color = vec3(1.0, 0.99, 0.95);
uniform vec3 mid_color : source_color = vec3(0.86, 0.89, 0.96);
uniform vec3 shade_color : source_color = vec3(0.62, 0.68, 0.84);
uniform vec3 haze_color : source_color = vec3(0.7, 0.84, 0.97);
uniform float base_height = 0.0; // local y of the flat base
uniform float cloud_height = 300.0;
uniform sampler2D patch_noise : filter_linear_mipmap, repeat_enable;
global uniform vec3 sun_direction;

varying vec3 local_pos;
varying vec3 world_pos;

void vertex() {
	local_pos = VERTEX;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (local_pos.y < base_height) {
		discard;
	}
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float bump = texture(patch_noise, world_pos.xz / 160.0 + world_pos.y / 230.0).r - 0.5;
	float l = dot(n, normalize(sun_direction)) + bump * 0.5;
	vec3 c = mix(source_light(shade_color), source_light(mid_color), smoothstep(-0.35, -0.15, l));
	c = mix(c, source_light(lit_color), smoothstep(0.1, 0.3, l));
	float up = clamp((local_pos.y - base_height) / cloud_height, 0.0, 1.0);
	c = mix(c * vec3(0.88, 0.9, 0.97), c, smoothstep(0.0, 0.45, up));
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float rim = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.0);
	c += vec3(0.12, 0.1, 0.06) * rim * smoothstep(-0.3, 0.5, dot(-v, normalize(sun_direction)));
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	c = mix(c, source_light(haze_color), smoothstep(4000.0, 16000.0, dist) * 0.55);
	ALBEDO = scene_colour(c);
}
