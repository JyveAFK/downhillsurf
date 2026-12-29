shader_type spatial;
render_mode cull_disabled, specular_disabled;

#include "res://addons/noise_terrain/shaders/colour.gdshaderinc"
// Birds in flight: the wings (|x| > the body) flap up and down; now and then a bird glides.
// INSTANCE_CUSTOM.r = phase, .g = flap speed (beats a second), .b = how much it glides.
uniform float flap = 0.55;

void vertex() {
	float ph = INSTANCE_CUSTOM.r * 6.2832;
	float beat = INSTANCE_CUSTOM.g;
	float glide = smoothstep(0.2, 0.8, sin(TIME * 0.45 + ph) * 0.5 + 0.5) * INSTANCE_CUSTOM.b;
	float wing = abs(VERTEX.x);
	VERTEX.y += wing * sin(TIME * beat * 6.2832 + ph) * flap * (1.0 - glide) + wing * 0.12 * glide;
}

void fragment() {
	ALBEDO = scene_colour(COLOR.rgb);
	ROUGHNESS = 1.0;
}
