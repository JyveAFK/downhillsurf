shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, depth_draw_never, blend_mix;

#include "res://addons/noise_terrain/shaders/colour.gdshaderinc"

// A soft dark oval lying on the road under the rider and board, for when the sun casts no real
// shadows (BlobShadow). It fades in tunnels, where there is no sun.
uniform vec3 shade : source_color = vec3(0.1, 0.13, 0.24);
uniform float strength : hint_range(0.0, 1.0) = 0.6;
global uniform float tunnel_dark;

void vertex() {
	// A touch nearer the eye, along the line of sight: bumps and bends in the road don't cut it.
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world = mix(world, CAMERA_POSITION_WORLD, 0.025);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

void fragment() {
	float d = length(UV * 2.0 - 1.0);
	ALBEDO = scene_colour(source_light(shade));
	ALPHA = strength * smoothstep(1.0, 0.15, d) * (1.0 - 0.7 * tunnel_dark);
}
