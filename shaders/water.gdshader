shader_type spatial;
render_mode specular_disabled;

// The sea: deep blue looking down, pale sky blue at a glancing angle, and sun glints.
uniform vec3 deep : source_color = vec3(0.07, 0.33, 0.6);
uniform vec3 shallow : source_color = vec3(0.2, 0.6, 0.78);
uniform vec3 horizon : source_color = vec3(0.62, 0.8, 0.95);
uniform sampler2D patch_noise : filter_linear_mipmap, repeat_enable;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_pos.xz;
	float n1 = texture(patch_noise, uv / 37.0 + vec2(TIME * 0.006, 0.0)).r;
	float n2 = texture(patch_noise, uv / 23.0 - vec2(0.0, TIME * 0.008)).r;
	vec3 nrm = normalize(vec3((n1 - 0.5) * 0.25, 1.0, (n2 - 0.5) * 0.25));
	NORMAL = normalize((VIEW_MATRIX * vec4(nrm, 0.0)).xyz);
	float facing = clamp(dot(normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz), vec3(0.0, 1.0, 0.0)), 0.0, 1.0);
	float big = texture(patch_noise, uv / 900.0).r;
	vec3 c = mix(deep, shallow, big * 0.5);
	c = mix(horizon, c, smoothstep(0.0, 0.35, facing));
	ALBEDO = c;
	ROUGHNESS = 0.3;
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * 0.6 * ATTENUATION / PI;
	vec3 h = normalize(LIGHT + VIEW);
	float glint = pow(max(dot(NORMAL, h), 0.0), 600.0);
	SPECULAR_LIGHT += LIGHT_COLOR * smoothstep(0.25, 0.4, glint) * 1.5 * ATTENUATION;
}
