shader_type canvas_item;
// Whitens a picture by `amount` (0 = untouched, 1 = white). Used for the "you can pick this"
// pulse on portraits and scale pedestals. With keep_black = 1 pure-black pixels (a table
// shadow, say) are left alone and only the lit parts whiten.
//
// With `corner` above 0 the picture is also cut to a rounded rectangle: `corner` is the corner
// radius as a fraction of the picture's height. Every card's artwork is drawn through this
// (PlayingCard), so cards have the same rounded corners as their outlines at any size, whatever
// the corners in the artwork itself (which vanish when a card is drawn small).
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float keep_black : hint_range(0.0, 1.0) = 0.0;
uniform float corner : hint_range(0.0, 0.5) = 0.0;

void fragment() {
	float lit = mix(1.0, step(0.05, max(max(COLOR.r, COLOR.g), COLOR.b)), keep_black);
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0), amount * lit);
	if (corner > 0.0) {
		// Measured in picture heights: (0,0) top-left to (width / height, 1) bottom-right.
		vec2 extent = vec2(TEXTURE_PIXEL_SIZE.y / TEXTURE_PIXEL_SIZE.x, 1.0);
		vec2 half_extent = extent * 0.5;
		vec2 q = abs(UV * extent - half_extent) - (half_extent - vec2(corner));
		float distance_out = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - corner;
		float edge = max(fwidth(distance_out), 1e-4);
		COLOR.a *= 1.0 - smoothstep(-edge, edge, distance_out);
	}
}
