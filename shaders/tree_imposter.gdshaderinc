// A distant tree drawn as an imposter: a flat card, cut to the tree's outline, showing pictures
// of the tree baked from many sides (NoisyTerrain's TreeImpostorBaker). Shared by
// tree_imposter.gdshader (the built-in trees' anime light) and tree_imposter_plain.gdshader (your
// own tree models, with the standard light). INSTANCE_CUSTOM.r tints each tree, and it sways,
// just as in foliage.gdshader, so it matches the model it takes over from.

#include "res://addons/noise_terrain/impostor/tree_impostor.gdshaderinc"
#include "res://addons/noise_terrain/shaders/colour.gdshaderinc"

// The baked normals, which are stored as sRGB colours. Read as they are and decoded here (not
// with source_color, as the addon's imp_normal() does): the Compatibility renderer hands a
// source_color texture over undecoded, which would light the trees wrongly there.
uniform sampler2D normal_atlas : filter_linear_mipmap, repeat_disable;
uniform float fade_start = 120.0; // Metres from the camera: the imposter dissolves in between these two.
uniform float fade_end = 150.0;
uniform float sway = 0.0;
uniform float sway_height = 1.0;
uniform float tint_amount : hint_range(0.0, 1.0) = 1.0;

varying flat float tint;
varying flat float shown;
varying flat vec4 cells;
varying flat vec2 cell2;
varying flat vec3 weights;
varying vec3 local;
// Turns the tree's normals to the world's. Worked out per tree in vertex(), as in fragment()
// MODEL_MATRIX is the whole MultiMesh's: without this every tree is lit as if it were not turned.
varying flat vec3 turn_x;
varying flat vec3 turn_y;
varying flat vec3 turn_z;

vec4 baked_normal(vec2 cell) {
	vec2 uv = imp_cell_uv(cell, local);
	if (uv.x < 0.0) {
		return vec4(0.0);
	}
	vec4 t = texture(normal_atlas, uv);
	vec3 c = min(t.rgb / max(t.a, 0.001), vec3(1.0)); // The background is black: take it out again.
	return vec4(mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)) * t.a, t.a);
}

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	shown = smoothstep(fade_start, fade_end, distance(base, CAMERA_POSITION_WORLD));
	tint = mix(1.0, mix(0.8, 1.15, INSTANCE_CUSTOM.r), tint_amount);
	if (shown <= 0.0) {
		VERTEX = vec3(0.0); // The model is drawn here: collapse to a point, so nothing is.
	} else {
		vec3 centre = (MODEL_MATRIX * vec4(impostor_center, 1.0)).xyz;
		mat3 m = mat3(MODEL_MATRIX);
		turn_x = m[0] / dot(m[0], m[0]);
		turn_y = m[1] / dot(m[1], m[1]);
		turn_z = m[2] / dot(m[2], m[2]);
		vec3 d = imp_view_dir((CAMERA_POSITION_WORLD - centre) * mat3(turn_x, turn_y, turn_z));
		vec4 fc;
		vec2 fc2;
		vec3 fw;
		imp_frames(d, fc, fc2, fw);
		cells = fc;
		cell2 = fc2;
		weights = fw;
		local = imp_card_point(d, imp_corner(UV, imp_layout_frame(d)));
		VERTEX = impostor_center + local * impostor_radius;
		float t = TIME * 1.3 + base.x * 0.05 + base.z * 0.07;
		float w = clamp(VERTEX.y / sway_height, 0.0, 1.0);
		VERTEX.x += sin(t) * sway * w * sway_height;
		VERTEX.z += cos(t * 0.8) * sway * 0.6 * w * sway_height;
		NORMAL = normalize(d * 0.5 + vec3(0.0, 1.0, 0.0));
	}
}

void fragment() {
	// A fixed screen pattern to dissolve by (interleaved gradient noise).
	if (fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) >= shown) {
		discard;
	}
	vec4 t = imp_sample(local, cells, cell2, weights);
	// Sharpen the edge, so small distant trees keep their shape.
	if ((t.a - 0.5) / max(fwidth(t.a), 0.0001) + 0.5 < 0.5) {
		discard;
	}
	ALBEDO = scene_colour(source_light(t.rgb / max(t.a, 0.001)) * tint);
	vec4 b = baked_normal(cells.xy) * weights.x + baked_normal(cells.zw) * weights.y + baked_normal(cell2) * weights.z;
	vec3 n = b.rgb / max(b.a, 0.001) * 2.0 - 1.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(turn_x * n.x + turn_y * n.y + turn_z * n.z, 0.0)).xyz);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
