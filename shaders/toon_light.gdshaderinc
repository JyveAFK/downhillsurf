// Anime-style lighting shared by the world's materials: a soft two-step light/shadow edge,
// shadows left to the (bluish) sky light, and a thin warm rim towards the sun.
// Include after declaring `shader_type spatial;`.
// It brings in source_light() and scene_colour(), which keep colours the same on the web's
// renderer: put the first round every source_color uniform or texture, the second round ALBEDO
// and EMISSION. On the desktop they change nothing.
#include "res://addons/noise_terrain/shaders/colour.gdshaderinc"

uniform float toon_edge : hint_range(0.01, 0.5) = 0.12;
uniform float toon_mid : hint_range(0.0, 1.0) = 0.35;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.18;
uniform float sun_amount : hint_range(0.0, 1.0) = 1.0; // 0 = lit by the sky only (tunnel insides)

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// The sun's shadow edge is sharpened; lamps fade softly with distance.
	float shadow = LIGHT_IS_DIRECTIONAL ? smoothstep(0.15, 0.6, ATTENUATION) : ATTENUATION;
	float band = smoothstep(-0.05, -0.05 + toon_edge, ndl) * toon_mid
		+ smoothstep(0.12, 0.12 + toon_edge, ndl) * (1.0 - toon_mid);
	DIFFUSE_LIGHT += LIGHT_COLOR * band * shadow * sun_amount / PI;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	rim *= smoothstep(-0.2, 0.4, dot(-VIEW, LIGHT));
	SPECULAR_LIGHT += LIGHT_COLOR * rim * rim_strength * shadow * sun_amount / PI;
}
