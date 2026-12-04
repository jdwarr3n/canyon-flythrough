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
// It runs in two passes:
//
//   Pass 0 updates the flow in the four pipes leaving each sample.
//   Pass 1 adds up what flows in from the neighbours and updates the depth.
//
// Each sample only ever writes its own values, so the threads running at once never
// get in each other's way, and no water is lost or made up.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(r32f, set = 0, binding = 0) uniform restrict readonly image2D ground;  // height of the ground
layout(r32f, set = 0, binding = 1) uniform restrict image2D water;            // depth of the water
// The flow out of each sample, in cubic Godot units a second, through the pipes to
// its west (x), east (y), north (z) and south (w) neighbours.
layout(rgba32f, set = 0, binding = 2) uniform restrict image2D flow;

layout(push_constant, std430) uniform Params {
	ivec2 size;       // columns and rows
	int pass;         // 0 or 1
	float dt;         // seconds of simulated time per step
	float gravity;    // in Godot units a second squared
	float friction;   // the fraction of the flow lost each step, so waves die down
	float evaporation;  // the depth of water that evaporates each step, in Godot units
	float unused;     // pads the block to 32 bytes
} p;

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

void main() {
	ivec2 here = ivec2(gl_GlobalInvocationID.xy);
	if (!inside(here)) {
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
	} else {
		// The depth changes by what flows in minus what flows out. A sample's flow
		// in from its west neighbour is that neighbour's flow east, and so on.
		vec4 out_flow = imageLoad(flow, here);
		// The west neighbour's east pipe, the east neighbour's west pipe, and so on.
		float flowing_in = flowing_in_from(here + ivec2(-1, 0), 1)
			+ flowing_in_from(here + ivec2(1, 0), 0)
			+ flowing_in_from(here + ivec2(0, -1), 3)
			+ flowing_in_from(here + ivec2(0, 1), 2);
		float flowing_out = out_flow.x + out_flow.y + out_flow.z + out_flow.w;
		float depth = imageLoad(water, here).r + p.dt * (flowing_in - flowing_out);
		// A little evaporates everywhere, so thin films of water dry up.
		depth -= p.evaporation;
		// Water that reaches the edge of the map runs off it.
		bool edge = here.x == 0 || here.y == 0 || here.x == p.size.x - 1 || here.y == p.size.y - 1;
		imageStore(water, here, vec4(edge ? 0.0 : max(depth, 0.0)));
	}
}
