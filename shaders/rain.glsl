#[compute]
#version 450
// One time step of the rain, run on the graphics card with one thread per sample.
//
// The water is a second height map: the depth of water on every sample. Its surface
// is the ground plus the water.
//
// This is the "virtual pipes" model. Imagine a pipe from every sample to each of its
// four neighbours. Each pipe remembers how fast water is flowing through it. Every
// step, a difference in water surface height pushes on the water in the pipe: the
// flow speeds up toward the lower side and slows down against it. Because the flow
// carries on from one step to the next, water builds up speed down a gentle river
// instead of seeping, the way real water does.
//
// It runs in three passes:
//
//   Pass 0 updates the flow in the four pipes leaving each sample.
//   Pass 1 adds up what flows in from the neighbours and updates the depth. It also
//          adds the rain and the river, and takes away what evaporates.
//   Pass 2 wears the ground away under flowing water, and lets steep rock fall.
//
// Each sample only ever writes its own values, so the threads running at once never
// get in each other's way, and no water is lost or made up.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(r32f, set = 0, binding = 0) uniform restrict image2D ground;           // height of the ground
layout(r32f, set = 0, binding = 1) uniform restrict image2D water;            // depth of the water
// The flow out of each sample, in cubic Godot units a second, through the pipes to
// its west (x), east (y), north (z) and south (w) neighbours.
layout(rgba32f, set = 0, binding = 2) uniform restrict image2D flow;
// The rock layers estimated from the real canyon (see layer-notes.md): six surfaces,
// as heights in Godot units, on a coarse grid. The top of the rock and the first three
// boundaries are in one texture; the last two boundaries are in the other.
// The held samples. A held sample keeps the depth of water it starts with, and the
// flow out of it through each pipe is fixed at the value here, in cubic Godot units a
// second, in the same order as the flow image. Water that flows into it is gone. So
// it is a source, if its flows are above zero, and a sink for whatever its
// neighbours send it. In a sample that is not held, the first value is below zero.
layout(rgba16f, set = 0, binding = 5) uniform restrict readonly image2D held;
layout(set = 0, binding = 3) uniform sampler2D layers_upper;
layout(set = 0, binding = 4) uniform sampler2D layers_lower;

layout(push_constant, std430) uniform Params {
	ivec2 size;       // columns and rows
	int pass;         // 0, 1 or 2
	float dt;         // seconds of simulated time per step
	float gravity;    // in Godot units a second squared
	float friction;   // the fraction of the flow lost each step, so waves die down
	float evaporation;  // the depth of still water that dries up each step, in Godot units
	float rain;       // the depth of rain that falls each step, in Godot units
	ivec2 source;     // the sample where the river comes in
	float source_depth;  // the depth of water the river adds there each step
	float erodibility;   // how fast flowing water cuts ordinary rock; 0 turns erosion off
	float threshold;     // flow weaker than this cuts nothing
	float most_cut;      // the most the ground can be cut in one step, in Godot units
	float base_level;    // the ground is never cut below this height, in Godot units
	float metres_per_unit;  // metres of real height in one Godot unit of height
	float sample_metres;    // metres on the ground from one sample to the next
	float one_rock_slope;   // above 0: all the rock is one kind, and this is the steepest slope it stands at
	int ocean_cols;         // the samples in this many columns from the west edge are ocean, held at sea level
	int open_edges;         // the edges water runs off: 0 none, 1 the west edge, 2 all four. The others are walls
} p;

// Sea level, in Godot units: the height the ocean columns are held at.
const float SEA_LEVEL = 0.0;

// The river comes in over a small disc of samples around the source.
const float SOURCE_RADIUS = 2.5;
// Water slower than STILL_SPEED, in metres a second, dries up at the full rate.
// Water faster than MOVING_SPEED does not dry up at all. In between it is part way.
const float STILL_SPEED = 0.1;
const float MOVING_SPEED = 0.3;

bool inside(ivec2 at) {
	return at.x >= 0 && at.y >= 0 && at.x < p.size.x && at.y < p.size.y;
}

float surface(ivec2 at) {
	return imageLoad(ground, at).r + imageLoad(water, at).r;
}

// The new flow through one pipe: the old flow, less friction, plus the push from the
// difference in height. Zero if the neighbour is off the map.
float pipe(float old_flow, float height, ivec2 there) {
	if (!inside(there)) {
		return 0.0;
	}
	float push = p.dt * p.gravity * (height - surface(there));
	return max(0.0, old_flow * (1.0 - p.friction) + push);
}

// What flows in from a neighbour: its flow through the pipe pointing back here.
// Zero if the neighbour is off the map. (Each part is written out by name: picking
// a part of a vector with a loop counter is not supported everywhere.)
float flowing_in_from(ivec2 there, int pipe_back) {
	if (!inside(there)) {
		return 0.0;
	}
	vec4 theirs = imageLoad(flow, there);
	if (pipe_back == 0) return theirs.x;
	if (pipe_back == 1) return theirs.y;
	if (pipe_back == 2) return theirs.z;
	return theirs.w;
}

bool is_held(ivec2 at) {
	return imageLoad(held, at).x >= 0.0;
}

bool on_edge(ivec2 at) {
	return at.x == 0 || at.y == 0 || at.x == p.size.x - 1 || at.y == p.size.y - 1;
}

// The rock is in six layers, A at the top to F at the bottom, whose boundaries are
// the surfaces in the two layer textures. Each layer has a hardness (how easily water
// cuts it: higher is softer) and the steepest slope it can stand at. Hard layers make
// cliffs; soft layers make gentle slopes. The slopes are the steep slopes measured in
// the real canyon at each layer's depth; the hardnesses are guesses.
// x is the hardness, y is the steepest slope as rise over run.
vec2 rock_at(float height, ivec2 at) {
	if (p.one_rock_slope > 0.0) {
		return vec2(1.0, p.one_rock_slope);
	}
	// Which layer: count the boundaries above this height, here. A metre of slack
	// puts ground lying exactly on a boundary into the layer below it.
	vec2 place = (vec2(at) + 0.5) / vec2(p.size);
	vec4 high = textureLod(layers_upper, place, 0.0);
	vec4 low = textureLod(layers_lower, place, 0.0);
	float level = height - 1.0 / p.metres_per_unit;
	if (low.g > level) return vec2(0.3, 2.2);     // F, inner gorge: very hard, stands at 65 degrees
	if (low.r > level) return vec2(1.0, 1.0);     // E, ledge: in between, 45 degrees
	if (high.a > level) return vec2(0.5, 1.6);    // D, main cliff: hard, 58 degrees
	if (high.b > level) return vec2(1.6, 0.7);    // C, the bench: soft, 35 degrees
	if (high.g > level) return vec2(0.5, 1.5);    // B, upper cliff: hard, 56 degrees
	return vec2(0.8, 0.7);                        // A, rim cap: fairly hard, 35 degrees
}

// How far this sample stands above a neighbour, beyond what its rock can hold up.
float overhang(float height, float steepest, ivec2 there, float distance_there) {
	if (!inside(there)) {
		return 0.0;
	}
	// The slope is rise over run in metres; a unit of height may be fewer metres
	// than a unit along the ground.
	return height - imageLoad(ground, there).r - steepest * distance_there * p.sample_metres / p.metres_per_unit;
}

// Water deeper than this, in metres, cuts no faster for being deeper.
const float DEEP_METRES = 10.0;
// How steeply the land is taken to fall away beyond the west edge of the map, as rise
// over run. It sets how fast the notch where the river leaves is cut down.
const float EDGE_SLOPE = 0.5;
// The gentlest slope a river bed can be cut to, as rise over run: 1.5 m in a
// kilometre, about the slope of the real Colorado through the canyon.
const float LEAST_SLOPE = 0.0015;

// Pass 2: the ground under this sample is worn away by the water flowing over it.
void erode(ivec2 here) {
	// The samples on the north, south and east edges of the map never change. Those
	// on the west edge do. Pass 1 cuts them by the water leaving over them, which
	// makes the notch where the river leaves; here their walls fall back like any
	// others, so the notch widens. Nothing is cut below the base level.
	bool west_edge = p.open_edges != 0 && here.x == 0 && here.y > 0 && here.y < p.size.y - 1;
	if ((on_edge(here) && !west_edge) || is_held(here)) {
		return;
	}
	float height = imageLoad(ground, here).r;
	float depth = imageLoad(water, here).r;
	// A sample on the west edge has no neighbour to the west: it stands in for it.
	ivec2 west = west_edge ? here : here + ivec2(-1, 0);
	ivec2 east = here + ivec2(1, 0);
	ivec2 north = here + ivec2(0, -1);
	ivec2 south = here + ivec2(0, 1);

	if (depth > 0.0 && p.erodibility > 0.0) {
		// How much water passes through this sample each second, from the pipes in
		// and out of it; and how steeply the water surface slopes here.
		vec4 out_flow = imageLoad(flow, here);
		vec2 passing = 0.5 * vec2(
			flowing_in_from(here + ivec2(-1, 0), 1) - out_flow.x + out_flow.y - flowing_in_from(east, 0),
			flowing_in_from(north, 3) - out_flow.z + out_flow.w - flowing_in_from(south, 2));
		vec2 slope = 0.5 * vec2(surface(east) - surface(west), surface(south) - surface(north));
		// The power of the stream: fast water on a steep slope cuts fast. Depth adds
		// to the power only up to DEEP_METRES, so a deep lake, where the water hardly
		// moves, cuts nothing. Nor does a thin sheet of water on flat ground: both
		// are under the threshold.
		float deep = DEEP_METRES / p.metres_per_unit;
		float power = length(passing) * min(1.0, deep / depth) * min(length(slope) * p.metres_per_unit / p.sample_metres, 2.0);
		float cut = p.erodibility * rock_at(height, here).x * max(0.0, power - p.threshold);
		// Water never digs a hole, nor a flat floor: the ground is not cut lower than
		// a small step above its lowest neighbour. So a river bed always slopes down
		// toward the way out, at least as steeply as LEAST_SLOPE, and the water on it
		// keeps running instead of spreading into a lake. Cutting spreads upstream
		// from the way out. Nor is the ground cut below the base level.
		float lowest_near = min(
			min(imageLoad(ground, west).r, imageLoad(ground, east).r),
			min(imageLoad(ground, north).r, imageLoad(ground, south).r));
		// The step up from a neighbour is the slope times the distance between samples.
		float step_up = LEAST_SLOPE * p.sample_metres / p.metres_per_unit;
		float no_lower = min(height, max(lowest_near + step_up, p.base_level));
		height = max(height - min(cut, p.most_cut), no_lower);
	}

	// Rock that stands steeper than its layer can hold falls away, a part each step.
	// This is what widens the canyon: the river cuts down and the walls follow.
	float steepest = rock_at(height, here).y;
	float too_high = 0.0;
	too_high = max(too_high, overhang(height, steepest, west, 1.0));
	too_high = max(too_high, overhang(height, steepest, east, 1.0));
	too_high = max(too_high, overhang(height, steepest, north, 1.0));
	too_high = max(too_high, overhang(height, steepest, south, 1.0));
	too_high = max(too_high, overhang(height, steepest, here + ivec2(-1, -1), 1.414));
	too_high = max(too_high, overhang(height, steepest, here + ivec2(1, -1), 1.414));
	too_high = max(too_high, overhang(height, steepest, here + ivec2(-1, 1), 1.414));
	too_high = max(too_high, overhang(height, steepest, here + ivec2(1, 1), 1.414));
	height -= 0.25 * too_high;

	imageStore(ground, here, vec4(height));
}

void main() {
	ivec2 here = ivec2(gl_GlobalInvocationID.xy);
	if (!inside(here)) {
		return;
	}

	if (p.pass < 2 && is_held(here)) {
		// A held sample: its flows are the fixed ones, and its depth is left alone.
		if (p.pass == 0) {
			imageStore(flow, here, imageLoad(held, here));
		}
		return;
	}

	if (p.pass == 0) {
		// Speed up or slow down the flow in each pipe, pushed by the difference in
		// water surface height. A pipe never flows backwards: the neighbour's own
		// pipe carries water the other way.
		float depth = imageLoad(water, here).r;
		float height = imageLoad(ground, here).r + depth;
		vec4 old_flow = imageLoad(flow, here);
		vec4 new_flow = vec4(
			pipe(old_flow.x, height, here + ivec2(-1, 0)),   // west
			pipe(old_flow.y, height, here + ivec2(1, 0)),    // east
			pipe(old_flow.z, height, here + ivec2(0, -1)),   // north
			pipe(old_flow.w, height, here + ivec2(0, 1)));   // south
		// Never send out more water than there is: scale all four pipes down together.
		float leaving = (new_flow.x + new_flow.y + new_flow.z + new_flow.w) * p.dt;
		if (leaving > depth) {
			new_flow *= depth / leaving;
		}
		imageStore(flow, here, new_flow);
	} else if (p.pass == 1) {
		// The depth changes by what flows in minus what flows out. A sample's flow
		// in from its west neighbour is that neighbour's flow east, and so on.
		vec4 out_flow = imageLoad(flow, here);
		// The west neighbour's east pipe, the east neighbour's west pipe, and so on.
		float from_west = flowing_in_from(here + ivec2(-1, 0), 1);
		float from_east = flowing_in_from(here + ivec2(1, 0), 0);
		float from_north = flowing_in_from(here + ivec2(0, -1), 3);
		float from_south = flowing_in_from(here + ivec2(0, 1), 2);
		float flowing_in = from_west + from_east + from_north + from_south;
		float flowing_out = out_flow.x + out_flow.y + out_flow.z + out_flow.w;
		float depth = imageLoad(water, here).r + p.dt * (flowing_in - flowing_out);
		// Rain falls everywhere, and the river comes in at its source.
		depth += p.rain;
		if (distance(vec2(here), vec2(p.source)) <= SOURCE_RADIUS) {
			depth += p.source_depth;
		}
		// Still water dries up, at the same rate whatever its depth. Moving water is
		// spared, or the river would dry up where it runs shallow. How fast the water
		// moves is what passes through the sample divided by the depth.
		vec2 passing = 0.5 * vec2(
			from_west - out_flow.x + out_flow.y - from_east,
			from_north - out_flow.z + out_flow.w - from_south);
		float speed = length(passing) / max(depth, 1e-6) * p.metres_per_unit;   // metres a second
		depth -= p.evaporation * (1.0 - smoothstep(STILL_SPEED, MOVING_SPEED, speed));
		// Water that reaches an open edge of the map runs off, as if the land carried
		// on downhill beyond. The other edges are walls, unless their ground is down
		// at the base level.
		float height = imageLoad(ground, here).r;
		bool way_out = (p.open_edges != 0 && here.x == 0) || (p.open_edges == 2 && on_edge(here))
			|| (on_edge(here) && height <= p.base_level);
		// The ocean: its samples always hold water up to sea level, however much
		// runs out of them. It is an endless supply.
		if (here.x < p.ocean_cols && height < SEA_LEVEL) {
			depth = SEA_LEVEL - height;
		}
		if (way_out && p.erodibility > 0.0 && depth > 0.0) {
			// The water leaving cuts the edge it leaves over. The shader knows how
			// much water leaves, but not how steeply the land falls beyond the map,
			// so that slope is assumed: EDGE_SLOPE. Where the river leaves, nearly all
			// the water goes over a few samples, and they are cut into a notch.
			float leaving = depth / p.dt;   // through this sample, a second
			float cut = p.erodibility * rock_at(height, here).x
				* max(0.0, leaving * EDGE_SLOPE - p.threshold);
			imageStore(ground, here, vec4(max(height - min(cut, p.most_cut), min(height, p.base_level))));
		}
		imageStore(water, here, vec4(way_out ? 0.0 : max(depth, 0.0)));
	} else {
		erode(here);
	}
}
