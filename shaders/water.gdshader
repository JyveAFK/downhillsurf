shader_type spatial;
render_mode specular_disabled;

#include "res://addons/noise_terrain/shaders/colour.gdshaderinc"
// The sea: deep, bright blue looking down, pale sky blue at a glancing angle, a shining
// sun path, turquoise shallows, and soft white foam lines rolling in to break on the shore.
uniform vec3 deep : source_color = vec3(0.02, 0.26, 0.64);
uniform vec3 shallow : source_color = vec3(0.08, 0.45, 0.8);
uniform vec3 horizon : source_color = vec3(0.6, 0.8, 0.96);
uniform vec3 turquoise : source_color = vec3(0.16, 0.72, 0.8);
uniform vec3 foam_color : source_color = vec3(0.97, 0.98, 1.0);
uniform sampler2D patch_noise : filter_linear_mipmap, repeat_enable;
// Metres out from the shore (0..1 of 60 m) along the main coast, over coast_rect
// (world x, z, width, depth). Outside it the sea is open.
uniform sampler2D coast_tex : filter_linear, repeat_disable;
uniform vec4 coast_rect = vec4(0.0, 0.0, 1.0, 1.0);
// Where the town is now (it moves): its shore is worked out here from Town.shore().
uniform vec3 town_offset = vec3(0.0, 0.0, 100000.0);
// How fast the foam lines roll in, and how far apart they are (metres).
uniform float wave_speed = 0.11;
uniform float wave_spacing = 16.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float town_shore(float z) {
	return 30.0 + 0.42 * z + 70.0 * sin(z / 230.0);
}

// Metres from the waterline (large out at sea).
float shore_distance(vec2 p) {
	float d = 1000.0;
	vec2 uv = (p - coast_rect.xy) / coast_rect.zw;
	if (uv.x > 0.0 && uv.y > 0.0 && uv.x < 1.0 && uv.y < 1.0) {
		float t = texture(coast_tex, uv).r;
		if (t < 0.99) {
			d = t * 60.0;
		}
	}
	vec2 l = p - town_offset.xz;
	if (l.y < 70.0 && l.y > -1880.0 && l.x > -1680.0) {
		float slope = 0.42 + 70.0 / 230.0 * cos(l.y / 230.0);
		// The town's beach meets the water about 7 m out from its shore line.
		float dt = (l.x - town_shore(l.y)) / sqrt(1.0 + slope * slope) - 7.0;
		d = min(d, max(dt, 0.0));
	}
	return d;
}

void fragment() {
	vec2 uv = world_pos.xz;
	float n1 = texture(patch_noise, uv / 37.0 + vec2(TIME * 0.006, 0.0)).r;
	float n2 = texture(patch_noise, uv / 23.0 - vec2(0.0, TIME * 0.008)).r;
	vec3 nrm = normalize(vec3((n1 - 0.5) * 0.35, 1.0, (n2 - 0.5) * 0.35));
	NORMAL = normalize((VIEW_MATRIX * vec4(nrm, 0.0)).xyz);
	float facing = clamp(dot(normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz), vec3(0.0, 1.0, 0.0)), 0.0, 1.0);
	float big = texture(patch_noise, uv / 900.0).r;
	vec3 c = mix(source_light(deep), source_light(shallow), big * 0.5);

	// Shallows and surf near the shore.
	float d = shore_distance(uv);
	float near = 1.0 - smoothstep(0.0, 70.0, d);
	c = mix(c, source_light(turquoise), near * 0.6);
	c = mix(source_light(horizon), c, smoothstep(0.0, 0.35, facing));
	float wobble = texture(patch_noise, uv / 70.0).r;
	float f = fract(d / wave_spacing + TIME * wave_speed + wobble * 0.8);
	// A sharp front facing the shore with a soft trail behind it, broken up along its length.
	float crest = smoothstep(0.0, 0.035, f) * (1.0 - smoothstep(0.035, 0.24, f));
	float broken = smoothstep(0.38, 0.62, texture(patch_noise, uv / 33.0 + vec2(TIME * 0.012, TIME * 0.004)).r + 0.12);
	crest *= broken * (1.0 - smoothstep(12.0, 52.0, d)) * smoothstep(0.5, 4.0, d);
	// A ring of white water where the waves break on the sand.
	float rim = 1.0 - smoothstep(0.6, 3.0 + 3.0 * wobble + 1.5 * sin(TIME * 0.7 + uv.x * 0.05), d);
	float foam = clamp(max(crest * 0.9, rim * 0.95), 0.0, 1.0);
	ALBEDO = scene_colour(mix(c, source_light(foam_color), foam));
	// Foam is matt; the water shines.
	ROUGHNESS = mix(0.3, 1.0, foam);
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * 0.6 * ATTENUATION / PI;
	float shine = clamp((1.0 - ROUGHNESS) / 0.7, 0.0, 1.0);
	vec3 h = normalize(LIGHT + VIEW);
	float nh = max(dot(NORMAL, h), 0.0);
	// A broad sheen for the sun's path, and sharp sparkles on the ripples.
	float sheen = pow(nh, 80.0) * 0.55;
	float sparkle = smoothstep(0.25, 0.45, pow(nh, 900.0)) * 3.0;
	SPECULAR_LIGHT += LIGHT_COLOR * (sheen + sparkle) * ATTENUATION * shine;
}
