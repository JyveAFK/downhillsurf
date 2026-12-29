shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/toon_light.gdshaderinc"

// Trees, bushes and grass: vertex colours, a gentle sway, and a soft wrap so the
// dark side stays green rather than going grey. INSTANCE_CUSTOM.r tints each instance.
uniform vec3 albedo : source_color = vec3(1.0);
uniform float sway = 0.04;
uniform float sway_height = 6.0;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float t = TIME * 1.3 + world.x * 0.05 + world.z * 0.07;
	float w = clamp(VERTEX.y / sway_height, 0.0, 1.0);
	VERTEX.x += sin(t) * sway * w * sway_height;
	VERTEX.z += cos(t * 0.8) * sway * 0.6 * w * sway_height;
	COLOR.rgb *= mix(0.8, 1.15, INSTANCE_CUSTOM.r);
}

void fragment() {
	ALBEDO = scene_colour(source_light(albedo) * COLOR.rgb);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	BACKLIGHT = vec3(0.25, 0.3, 0.1);
}
