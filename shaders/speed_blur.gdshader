shader_type canvas_item;

// Soft radial motion blur towards the screen edges, stronger with speed.
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float strength = 0.0;
uniform vec2 focus = vec2(0.5, 0.45);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - focus;
	float edge = smoothstep(0.12, 0.6, length(d * vec2(1.6, 1.0)));
	vec3 acc = vec3(0.0);
	float amount = strength * edge * 0.035;
	for (int i = 0; i < 8; i++) {
		float t = float(i) / 7.0;
		acc += textureLod(screen, uv - d * amount * t, 0.0).rgb;
	}
	COLOR = vec4(acc / 8.0, 1.0);
}
