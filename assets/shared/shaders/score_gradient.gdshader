shader_type canvas_item;
// The score's ink (ScoreStyle): a straight gradient from `dark` at the top-left of the score to `tint` (the
// player's colour) at its bottom-right, shared by the number and its "pts" so the two read as one piece,
// and a faint `halo` round the letters. Coordinates are the score holder's: each label passes where it sits
// in the holder (`offset`), and the gradient runs from `from` to `to`. The colour is set per vertex, so the
// font's own drawing is untouched and the label's modulate (a faded, waiting player) still applies on top.
//
// The label draws its letters white and its outline (the halo) magenta, ScoreStyle._HALO_MARK: the outline
// is the one with no green in it, and gets the halo's colour instead of the gradient.

uniform vec4 dark : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 halo : source_color = vec4(1.0, 1.0, 1.0, 0.6);
uniform vec2 offset = vec2(0.0);
uniform vec2 from = vec2(0.0);
uniform vec2 to = vec2(1.0);

void vertex() {
	if (COLOR.g < COLOR.r * 0.5) {
		// The outline: whatever modulate did to the letters (COLOR.r) it does to the halo too.
		COLOR.rgb = halo.rgb * COLOR.r;
	} else {
		vec2 p = VERTEX + offset;
		vec2 d = to - from;
		float t = clamp(dot(p - from, d) / max(dot(d, d), 1.0), 0.0, 1.0);
		COLOR.rgb *= mix(dark.rgb, tint.rgb, t);
	}
}
