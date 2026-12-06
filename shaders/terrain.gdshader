shader_type spatial;
// Colours the terrain like canyon rock. The colour is worked out on the graphics
// card for every pixel, from two things: which rock layer the point is in and how
// steep the ground is there. Nothing is stored in the mesh, so the look can change
// without rebuilding the triangles.
//
// The heights come from the ground texture on the graphics card, not from the mesh,
// so the terrain moves as the erosion cuts it. As the ground sinks through the rock
// layers, the colours show which layer is now at the surface.

// Metres of real height per Godot unit of height. main.gd sets it.
uniform float metres_per_unit = 30.0;
uniform sampler2D ground : filter_nearest, repeat_disable;   // ground height, in Godot units

// The rock layers estimated from the real canyon (see layer-notes.md): six surfaces,
// the top of the rock and then the five boundaries between the six layers. The rock
// colours follow them. With show_layers on, which main.gd switches with the B key,
// the ground is drawn in the plain layer colours of layer-viz instead.
uniform bool show_layers = false;
uniform sampler2D layers_upper : filter_linear, repeat_disable;   // surfaces 0 to 3, in Godot units
uniform sampler2D layers_lower : filter_linear, repeat_disable;   // surfaces 4 and 5
uniform vec2 map_size = vec2(3000.0, 2000.0);   // columns and rows of the terrain
uniform vec4 layer_colours[6] : source_color;   // one colour for each layer, top to bottom

varying vec3 world_position;
varying vec3 world_normal;

float ground_at(ivec2 at) {
	return texelFetch(ground, clamp(at, ivec2(0), textureSize(ground, 0) - 1), 0).r;
}

void vertex() {
	// The terrain mesh puts sample (column, row) at x = column, z = row. The normal
	// comes from the slope to the four neighbours.
	ivec2 at = ivec2(round(VERTEX.xz));
	VERTEX.y = ground_at(at);
	NORMAL = normalize(vec3(
		ground_at(at + ivec2(-1, 0)) - ground_at(at + ivec2(1, 0)),
		2.0,
		ground_at(at + ivec2(0, -1)) - ground_at(at + ivec2(0, 1))));
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// A repeatable "random" number from 0 to 1 for each grid point.
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Smooth noise from 0 to 1: random values at grid points, blended in between.
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Blends from one layer's colour to the next around a boundary height, in metres.
vec3 layer(vec3 below, vec3 above, float boundary, float metres) {
	return mix(below, above, smoothstep(boundary - 20.0, boundary + 20.0, metres));
}

void fragment() {
	vec2 place = world_position.xz;
	float metres = world_position.y * metres_per_unit;

	// The five boundaries between the six rock layers here, as heights in metres:
	// the bottoms of layers A, B, C, D and E.
	vec4 high = texture(layers_upper, place / map_size);
	vec4 low = texture(layers_lower, place / map_size);

	// Wavy layer edges: nudge the height up and down by about 50 m before choosing a layer.
	float wavy = metres + (noise(place * 0.04) - 0.5) * 100.0;

	// The rock colours, from the lowest layer up. These are the six layers the
	// erosion uses, so a colour change on a wall is a change of rock.
	// F is kept light: a dark rock here looks like deep water from the air.
	vec3 rock = vec3(0.60, 0.50, 0.48);                                             // F, inner gorge: grey-pink rock
	rock = layer(rock, vec3(0.50, 0.43, 0.33), low.g * metres_per_unit, wavy);      // E, ledge: brown and olive
	rock = layer(rock, vec3(0.62, 0.30, 0.22), low.r * metres_per_unit, wavy);      // D, main cliff: red
	rock = layer(rock, vec3(0.72, 0.42, 0.28), high.a * metres_per_unit, wavy);     // C, the bench: rust
	rock = layer(rock, vec3(0.87, 0.79, 0.63), high.b * metres_per_unit, wavy);     // B, upper cliff: cream sandstone
	rock = layer(rock, vec3(0.76, 0.70, 0.58), high.g * metres_per_unit, wavy);     // A, rim cap: grey-tan

	// Thin stripes inside each layer, about every 40 m of height.
	rock *= 0.93 + 0.07 * sin(wavy / 6.5);

	// Flat ground is covered in dust and, high up, in forest. Cliffs show bare rock.
	float flatness = smoothstep(0.80, 0.97, world_normal.y);
	vec3 dust = mix(rock, vec3(0.74, 0.63, 0.48), 0.6);
	float forest = smoothstep(1900.0, 2300.0, metres) * (0.5 + 0.5 * noise(place * 0.15));
	vec3 flat_ground = mix(dust, vec3(0.30, 0.36, 0.24), forest * 0.8);
	vec3 colour = mix(rock * 0.85, flat_ground, flatness);

	// A little blotchiness so large areas are not one flat colour.
	colour *= 0.88 + 0.24 * noise(place * 0.6);

	if (show_layers) {
		// The plain layer colours of layer-viz, with sharp edges. Which layer: count
		// the boundaries above this point. A metre of slack puts ground lying exactly
		// on a boundary into the layer below it.
		float height = world_position.y - 1.0 / metres_per_unit;
		int in_layer = 0;
		if (high.g > height) in_layer = 1;
		if (high.b > height) in_layer = 2;
		if (high.a > height) in_layer = 3;
		if (low.r > height) in_layer = 4;
		if (low.g > height) in_layer = 5;
		// The same thin stripes, to show the shape of the walls.
		colour = layer_colours[in_layer].rgb * (0.94 + 0.06 * sin(metres / 6.5));
	}

	ALBEDO = colour;
	ROUGHNESS = 1.0;
}
