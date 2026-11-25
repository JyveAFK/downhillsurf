shader_type sky;

// Bright anime sky: deep blue overhead, pale near the horizon, a warm sun.
uniform vec3 zenith : source_color = vec3(0.12, 0.38, 0.85);
uniform vec3 horizon : source_color = vec3(0.68, 0.84, 0.97);
uniform vec3 below : source_color = vec3(0.55, 0.7, 0.85);
uniform vec3 sun_tint : source_color = vec3(1.0, 0.92, 0.75);

void sky() {
	float y = EYEDIR.y;
	vec3 c = mix(horizon, zenith, pow(clamp(y, 0.0, 1.0), 0.55));
	c = mix(c, below, smoothstep(0.0, -0.1, y));
	if (LIGHT0_ENABLED) {
		float d = dot(EYEDIR, LIGHT0_DIRECTION);
		c += sun_tint * (pow(max(d, 0.0), 300.0) * 0.6 + pow(max(d, 0.0), 12.0) * 0.18);
		c = mix(c, vec3(1.0, 0.98, 0.9) * 3.0, smoothstep(0.9993, 0.9996, d));
	}
	COLOR = c;
}
