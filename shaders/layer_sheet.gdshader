shader_type spatial;
// layer-viz: draws a boundary surface, a grid of wide lines, in one flat colour.
// It is hidden wherever the ground lies over it, like any solid thing, so it shows
// only where the rock above it is gone: over the canyon, or where layers are peeled.
render_mode unshaded, cull_disabled;

uniform vec4 colour : source_color = vec4(1.0);

void fragment() {
	ALBEDO = colour.rgb;
	ALPHA = colour.a;
}
