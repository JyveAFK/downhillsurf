shader_type spatial;

#include "res://shaders/toon_light.gdshaderinc"

// Plain toon material for props, rider and buildings. Uses vertex colours when present
// (COLOR is white otherwise) times `albedo`.
uniform vec3 albedo : source_color = vec3(1.0);
uniform float darken_in_tunnel : hint_range(0.0, 1.0) = 0.0;
uniform vec3 emission : source_color = vec3(0.0);
global uniform float tunnel_dark;
// 0 by day, 1 at night: windows (vertex alpha about 0.5) light up, most of them.
global uniform float night_lights;

void fragment() {
	vec3 c = source_light(albedo) * COLOR.rgb * (1.0 - 0.7 * tunnel_dark * darken_in_tunnel);
	vec3 glow = source_light(emission);
	if (night_lights > 0.0 && COLOR.a > 0.3 && COLOR.a < 0.7) {
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 cell = floor(wp / 2.2);
		float h = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		float on = step(0.3, h) * smoothstep(0.0, 0.6, night_lights);
		vec3 warm = mix(vec3(1.0, 0.72, 0.38), vec3(1.0, 0.85, 0.6), h);
		glow += warm * on * 1.6;
		c = mix(c, warm * 0.6, on);
	}
	ALBEDO = scene_colour(c);
	EMISSION = scene_colour(glow);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
