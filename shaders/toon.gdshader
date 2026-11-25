shader_type spatial;

#include "res://shaders/toon_light.gdshaderinc"

// Plain toon material for props, rider and buildings. Uses vertex colours when present
// (COLOR is white otherwise) times `albedo`.
uniform vec3 albedo : source_color = vec3(1.0);
uniform float darken_in_tunnel : hint_range(0.0, 1.0) = 0.0;
uniform vec3 emission : source_color = vec3(0.0);
global uniform float tunnel_dark;

void fragment() {
	ALBEDO = albedo * COLOR.rgb * (1.0 - 0.7 * tunnel_dark * darken_in_tunnel);
	EMISSION = emission;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
