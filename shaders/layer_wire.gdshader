shader_type spatial;
// layer-viz: draws a mesh of lines in one flat colour. Used for the outline of the
// ground that peeling took away, and for the boundary surfaces.
render_mode unshaded, cull_disabled;

uniform vec4 colour : source_color = vec4(1.0);
// With hide_below on, the lines are drawn only where they are above surface number
// `peeled`: the part of the outline that peeling did not remove is left out.
uniform bool hide_below = false;
uniform sampler2D upper : filter_linear, repeat_disable;
uniform sampler2D lower : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(3000.0, 2000.0);
uniform int peeled = 0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (hide_below) {
		vec2 uv = world_position.xz / map_size;
		vec4 high = texture(upper, uv);
		vec4 low = texture(lower, uv);
		float top = high.r;
		if (peeled == 1) top = high.g;
		if (peeled == 2) top = high.b;
		if (peeled == 3) top = high.a;
		if (peeled == 4) top = low.r;
		if (peeled == 5) top = low.g;
		if (world_position.y < top + 0.1) {
			discard;
		}
	}
	ALBEDO = colour.rgb;
	ALPHA = colour.a;
}
