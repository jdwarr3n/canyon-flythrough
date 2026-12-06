shader_type canvas_item;
// The minimap: colours the ground heights, low ground blue and high ground red, and
// draws the water over them. Both come straight from the graphics card, so the map
// changes as the water flows and the ground is cut.

uniform float lowest = 0.0;     // the heights at the two ends of the colours, in Godot units
uniform float highest = 1.0;
uniform sampler2D water : filter_linear, repeat_disable;   // water depth, in Godot units
uniform float water_shows = 0.03;   // water deeper than this is drawn

void fragment() {
	float height = (texture(TEXTURE, UV).r - lowest) / (highest - lowest);
	// Five colours, a quarter of the way apart.
	vec3 colour = mix(vec3(0.02, 0.19, 0.38), vec3(0.40, 0.66, 0.81), clamp(height * 4.0, 0.0, 1.0));
	colour = mix(colour, vec3(0.97, 0.97, 0.97), clamp(height * 4.0 - 1.0, 0.0, 1.0));
	colour = mix(colour, vec3(0.84, 0.38, 0.30), clamp(height * 4.0 - 2.0, 0.0, 1.0));
	colour = mix(colour, vec3(0.40, 0.00, 0.12), clamp(height * 4.0 - 3.0, 0.0, 1.0));
	if (texture(water, UV).r > water_shows) {
		colour = vec3(0.35, 0.80, 0.95);
	}
	COLOR = vec4(colour, 1.0);
}
