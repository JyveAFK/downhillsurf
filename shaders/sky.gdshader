shader_type sky;

#include "res://addons/noise_terrain/shaders/colour.gdshaderinc"
// Bright anime sky: deep blue overhead, pale near the horizon, a warm sun. At night the
// light is the moon (a pale disc) and the stars come out.
uniform vec3 zenith : source_color = vec3(0.12, 0.38, 0.85);
uniform vec3 horizon : source_color = vec3(0.68, 0.84, 0.97);
uniform vec3 below : source_color = vec3(0.55, 0.7, 0.85);
uniform vec3 sun_tint : source_color = vec3(1.0, 0.92, 0.75);
uniform float stars = 0.0;
uniform float moon = 0.0;

float hash(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	float y = EYEDIR.y;
	vec3 c = mix(source_light(horizon), source_light(zenith), pow(clamp(y, 0.0, 1.0), 0.55));
	c = mix(c, source_light(below), smoothstep(0.0, -0.1, y));
	if (stars > 0.0) {
		vec3 q = EYEDIR * 260.0;
		vec3 cell = floor(q);
		float h = hash(cell);
		float d = length(fract(q) - 0.5);
		float twinkle = 0.7 + 0.3 * sin(TIME * (1.5 + h * 3.0) + h * 40.0);
		float star = step(0.985, h) * smoothstep(0.3, 0.05, d) * twinkle * (0.4 + 2.5 * (h - 0.985) / 0.015);
		c += vec3(0.85, 0.9, 1.0) * star * stars * smoothstep(0.0, 0.18, y);
		// A faint glow of the far-off town lights along the horizon.
		c += vec3(0.25, 0.18, 0.12) * stars * exp(-abs(y) * 30.0) * 0.25;
	}
	if (LIGHT0_ENABLED) {
		float d = dot(EYEDIR, LIGHT0_DIRECTION);
		if (moon > 0.5) {
			c += source_light(sun_tint) * (pow(max(d, 0.0), 400.0) * 0.25 + pow(max(d, 0.0), 30.0) * 0.06);
			float disc = smoothstep(0.99985, 0.99989, d);
			float mottle = hash(floor(EYEDIR * 4000.0)) * 0.08;
			c = mix(c, vec3(0.92, 0.94, 1.0) * (1.4 - mottle), disc);
		} else {
			c += source_light(sun_tint) * (pow(max(d, 0.0), 300.0) * 0.6 + pow(max(d, 0.0), 12.0) * 0.18);
			c = mix(c, vec3(1.0, 0.98, 0.9) * 3.0, smoothstep(0.9993, 0.9996, d));
		}
	}
	COLOR = scene_colour(c);
}
