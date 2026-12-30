shader_type spatial;

#include "res://shaders/toon_light.gdshaderinc"

// Hair that ripples in the riding wind. Put it on your hair mesh (a ShaderMaterial with
// this shader), with your texture in `albedo_texture`.
//
// The roots stay put and the tips move: paint a root-to-tip weight into the mesh's vertex
// colour red channel, 0 (black) at the roots and 1 (white) at the tips. `weight_source`
// picks another channel instead. The rider sets the wind (`rider_wind`: the direction it
// blows in world space, and its strength 0..1 from the riding speed) every frame, so the
// hair streams back and ripples a little at speed, and just hangs and breathes when still.
//
// The amounts are in metres, whatever units the mesh itself is in.

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, hint_default_white;
uniform vec4 albedo : source_color = vec4(1.0);
// Pixels below this alpha are cut out (for strand cards); 0 = off.
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.0;
// Where the root-to-tip weight comes from: 0 vertex colour red, 1 vertex colour alpha,
// 2 UV2 y, 3 UV y (1 - v if `flip_weight`).
uniform int weight_source : hint_range(0, 3) = 0;
uniform bool flip_weight = false;
// How far the tips are pushed back by the wind at full speed.
uniform float stream_amount = 0.04;
// Size and speed of the ripples running down the hair at full speed.
uniform float ripple_amount = 0.012;
uniform float ripple_speed = 9.0;
uniform float ripple_length = 0.12;
// A slow, tiny sway when still.
uniform float idle_amount = 0.004;
// Multiplies the hair's colour when you also use vertex colour for colour (0 = ignore
// vertex colour for colour, for when it only holds the weight).
uniform float vertex_color_tint : hint_range(0.0, 1.0) = 0.0;
uniform float darken_in_tunnel : hint_range(0.0, 1.0) = 1.0;

global uniform vec4 rider_wind;
global uniform float tunnel_dark;

float hair_weight(vec4 col, vec2 uv, vec2 uv2) {
	float w = col.r;
	if (weight_source == 1) { w = col.a; }
	else if (weight_source == 2) { w = uv2.y; }
	else if (weight_source == 3) { w = uv.y; }
	if (flip_weight) { w = 1.0 - w; }
	return clamp(w, 0.0, 1.0);
}

void vertex() {
	float w = hair_weight(COLOR, UV, UV2);
	w = w * w; // tips move most, the base stays nearly still
	vec3 wind_world = rider_wind.xyz;
	float strength = clamp(rider_wind.w, 0.0, 1.0);
	vec3 wind = (inverse(MODEL_MATRIX) * vec4(wind_world, 0.0)).xyz;
	float wl = length(wind);
	wind = wl > 0.0001 ? wind / wl : vec3(0.0, 0.0, 1.0);
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 side = normalize(cross(wind, up) + vec3(0.0001));
	float size = max(length(MODEL_MATRIX[0].xyz), 0.000001); // metres for one unit of the mesh
	float phase = TIME * ripple_speed - dot(VERTEX * size, -wind) / max(ripple_length, 0.001);
	float ripple = sin(phase) + 0.5 * sin(phase * 1.7 + 1.3);
	vec3 offset = wind * stream_amount * strength * (0.8 + 0.2 * sin(TIME * 2.3));
	offset += (side * 0.7 + up * 0.5) * ripple * ripple_amount * strength;
	offset += (side * sin(TIME * 1.1 + VERTEX.y * size * 3.0) + wind * 0.5 * sin(TIME * 0.7)) * idle_amount * (1.0 - strength);
	VERTEX += offset * w / size;
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	tex = vec4(source_light(tex.rgb) * source_light(albedo.rgb), tex.a * albedo.a);
	vec3 tint = mix(vec3(1.0), COLOR.rgb, vertex_color_tint);
	ALBEDO = scene_colour(tex.rgb * tint * (1.0 - 0.7 * tunnel_dark * darken_in_tunnel));
	if (alpha_scissor > 0.0) {
		ALPHA = tex.a;
		ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	}
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
