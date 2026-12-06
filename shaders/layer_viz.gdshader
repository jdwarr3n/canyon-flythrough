shader_type spatial;
// layer-viz: colours the real canyon by rock layer, and peels layers off the top.
//
// The layers are six surfaces from tools/fit_layers.py: the top of the rock, then the
// five boundaries between the six layers. A point of ground is in the layer whose
// boundaries it lies between.
//
// Peeling: with `peeled` layers taken off, the ground is cut down to the top of the
// next layer wherever it stood higher. Ground already below that is left alone.

uniform sampler2D upper : filter_linear, repeat_disable;   // surfaces 0 to 3, in Godot units
uniform sampler2D lower : filter_linear, repeat_disable;   // surfaces 4 and 5
uniform vec2 map_size = vec2(3000.0, 2000.0);   // columns and rows of the terrain
uniform int peeled = 0;                          // how many layers are taken off the top
uniform vec4 colours[6] : source_color;          // one colour for each layer, top to bottom
uniform float metres_per_unit = 30.0;

varying vec3 world_position;
varying float was_cut;   // 1 where the ground here was cut down by peeling

void vertex() {
	vec2 uv = VERTEX.xz / map_size;
	vec4 high = textureLod(upper, uv, 0.0);
	vec4 low = textureLod(lower, uv, 0.0);
	// The top of the first layer left: surface number `peeled`.
	float top = high.r;
	if (peeled == 1) top = high.g;
	if (peeled == 2) top = high.b;
	if (peeled == 3) top = high.a;
	if (peeled == 4) top = low.r;
	if (peeled == 5) top = low.g;
	was_cut = 0.0;
	if (peeled > 0 && VERTEX.y > top) {
		VERTEX.y = top;
		NORMAL = vec3(0.0, 1.0, 0.0);   // the boundaries are close to level
		was_cut = 1.0;
	}
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_position.xz / map_size;
	vec4 high = texture(upper, uv);
	vec4 low = texture(lower, uv);
	// Which layer: count the boundaries above this point. A metre of slack puts
	// ground lying exactly on a boundary into the layer below it.
	float height = world_position.y - 1.0 / metres_per_unit;
	int layer = 0;
	if (high.g > height) layer = 1;
	if (high.b > height) layer = 2;
	if (high.a > height) layer = 3;
	if (low.r > height) layer = 4;
	if (low.g > height) layer = 5;
	vec3 colour = colours[layer].rgb;

	// A dark line where a boundary meets the ground, so the contacts show on the walls.
	float metres = world_position.y * metres_per_unit;
	float nearest = 1e9;
	nearest = min(nearest, abs(metres - high.g * metres_per_unit));
	nearest = min(nearest, abs(metres - high.b * metres_per_unit));
	nearest = min(nearest, abs(metres - high.a * metres_per_unit));
	nearest = min(nearest, abs(metres - low.r * metres_per_unit));
	nearest = min(nearest, abs(metres - low.g * metres_per_unit));
	if (was_cut < 0.5) {
		colour *= mix(0.45, 1.0, smoothstep(3.0, 9.0, nearest));
	}
	// Thin stripes every 40 m of height, to show the shape of the walls.
	colour *= 0.94 + 0.06 * sin(metres / 6.5);

	ALBEDO = colour;
	ROUGHNESS = 1.0;
}
