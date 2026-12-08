shader_type spatial;
// The water surface: a second copy of the terrain mesh, raised by the depth of the
// water at every sample. The depths come straight from the rain simulation on the
// graphics card.
//
// A square of four samples gets a water surface only if at least one of its corners
// has more water than surface_metres. Thinner water is not drawn at all.
//
// At the shore, a dry corner is not put on the ground, which may be high up a cliff.
// It is put at the water level of its wet neighbours, so the water stays a flat sheet.
// The part of the sheet that runs into the bank is hidden behind the terrain, and the
// shoreline is drawn where the sheet meets the ground.
render_mode cull_disabled;

uniform sampler2D depth : filter_nearest, repeat_disable;    // water depth, in Godot units
uniform sampler2D ground : filter_nearest, repeat_disable;   // ground height, in Godot units
// The held samples (see rain.glsl): four fixed flows out of each, or a first value
// below zero in a sample that is not held. A source is a held sample with a flow.
uniform sampler2D held : filter_nearest, repeat_disable;
uniform float metres_per_unit = 30.0;
uniform float surface_metres = 1.0;

varying vec2 sample_position;   // column and row, before the mesh is raised
varying float water_depth;

float surface_at(ivec2 at) {
	at = clamp(at, ivec2(0), textureSize(depth, 0) - 1);
	return texelFetch(ground, at, 0).r + texelFetch(depth, at, 0).r;
}

bool is_wet(ivec2 at) {
	at = clamp(at, ivec2(0), textureSize(depth, 0) - 1);
	return texelFetch(depth, at, 0).r * metres_per_unit >= surface_metres;
}

void vertex() {
	// The terrain mesh puts sample (column, row) at x = column, z = row.
	ivec2 at = ivec2(round(VERTEX.xz));
	sample_position = VERTEX.xz;
	water_depth = texelFetch(depth, at, 0).r;
	// The ground comes from its texture, not the mesh: the erosion may have cut it.
	VERTEX.y = texelFetch(ground, at, 0).r + water_depth;
	// The slope of the water surface, from its height at the four neighbours.
	NORMAL = normalize(vec3(
		surface_at(at + ivec2(-1, 0)) - surface_at(at + ivec2(1, 0)),
		2.0,
		surface_at(at + ivec2(0, -1)) - surface_at(at + ivec2(0, 1))));
	if (!is_wet(at)) {
		// A dry corner: use the average water level of its wet neighbours, if any.
		float level = 0.0;
		float count = 0.0;
		for (int dz = -1; dz <= 1; dz++) {
			for (int dx = -1; dx <= 1; dx++) {
				if (is_wet(at + ivec2(dx, dz))) {
					level += surface_at(at + ivec2(dx, dz));
					count += 1.0;
				}
			}
		}
		if (count > 0.0) {
			VERTEX.y = level / count;
			NORMAL = vec3(0.0, 1.0, 0.0);
		}
	}
}

void fragment() {
	// The four corners of the square this pixel is in.
	ivec2 corner = ivec2(floor(sample_position));
	float deepest = max(
		max(texelFetch(depth, corner, 0).r, texelFetch(depth, corner + ivec2(1, 0), 0).r),
		max(texelFetch(depth, corner + ivec2(0, 1), 0).r, texelFetch(depth, corner + ivec2(1, 1), 0).r));
	if (deepest * metres_per_unit < surface_metres) {
		discard;
	}
	float metres = max(water_depth * metres_per_unit, 0.0);
	float deep = smoothstep(1.0, 40.0, metres);
	ALBEDO = mix(vec3(0.20, 0.50, 0.65), vec3(0.03, 0.18, 0.30), deep);
	ALPHA = mix(0.55, 0.9, deep);
	ROUGHNESS = 0.1;
	SPECULAR = 0.6;
	// A source is marked: the water around it is bright yellow and glows, so it
	// shows where the water comes from.
	vec4 flows = texelFetch(held, ivec2(round(sample_position)), 0);
	if (flows.x >= 0.0 && flows.x + flows.y + flows.z + flows.w > 0.0) {
		ALBEDO = vec3(1.0, 0.85, 0.1);
		EMISSION = vec3(1.0, 0.85, 0.1);
		ALPHA = 1.0;
	}
}
