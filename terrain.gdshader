shader_type spatial;
// Colours the terrain like canyon rock. The colour is worked out on the graphics
// card for every pixel, from two things: how high the point is and how steep the
// ground is there. Nothing is stored in the mesh, so the look can change without
// rebuilding the triangles.

// Metres of real height per Godot unit of height. main.gd sets it.
uniform float metres_per_unit = 30.0;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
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
	vec2 ground = world_position.xz;
	float metres = world_position.y * metres_per_unit;

	// Wavy layer edges: nudge the height up and down by about 50 m before choosing a layer.
	float wavy = metres + (noise(ground * 0.04) - 0.5) * 100.0;

	// The rock layers, from the river up to the rim. The heights are rough guesses.
	vec3 rock = vec3(0.27, 0.22, 0.22);                           // dark rock at the river
	rock = layer(rock, vec3(0.50, 0.43, 0.33), 620.0, wavy);      // brown and olive shelf
	rock = layer(rock, vec3(0.62, 0.30, 0.22), 900.0, wavy);      // red cliffs
	rock = layer(rock, vec3(0.72, 0.42, 0.28), 1200.0, wavy);     // rust ledges
	rock = layer(rock, vec3(0.58, 0.27, 0.20), 1500.0, wavy);     // deep red slope
	rock = layer(rock, vec3(0.87, 0.79, 0.63), 1700.0, wavy);     // cream sandstone
	rock = layer(rock, vec3(0.76, 0.70, 0.58), 1850.0, wavy);     // grey-tan rim rock

	// Thin stripes inside each layer, about every 40 m of height.
	rock *= 0.93 + 0.07 * sin(wavy / 6.5);

	// Flat ground is covered in dust and, high up, in forest. Cliffs show bare rock.
	float flatness = smoothstep(0.80, 0.97, world_normal.y);
	vec3 dust = mix(rock, vec3(0.74, 0.63, 0.48), 0.6);
	float forest = smoothstep(1900.0, 2300.0, metres) * (0.5 + 0.5 * noise(ground * 0.15));
	vec3 flat_ground = mix(dust, vec3(0.30, 0.36, 0.24), forest * 0.8);
	vec3 colour = mix(rock * 0.85, flat_ground, flatness);

	// A little blotchiness so large areas are not one flat colour.
	colour *= 0.88 + 0.24 * noise(ground * 0.6);

	ALBEDO = colour;
	ROUGHNESS = 1.0;
}
