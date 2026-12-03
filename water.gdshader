shader_type spatial;
// The river's surface: green-blue, smooth and shiny so it catches the sun, with
// ripples that drift slowly. Drawn from both sides.
render_mode cull_disabled;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	float ripple = noise(world_position.xz * 3.0 + vec2(TIME * 0.6, TIME * 0.2));
	ALBEDO = vec3(0.07, 0.30, 0.33) * (0.85 + 0.3 * ripple);
	ROUGHNESS = 0.12;
	SPECULAR = 0.8;
}
