class_name GemMarketStyle
extends RefCounted
## Colours and StyleBox helpers shared by Gem Market Exchange's components, so none carries its own palette.

const INK := Color(0.17, 0.1, 0.05)
const CREAM := Color("#fffaf0")
const GOLD_ACCENT := Color("#f2b705")
const GOOD := Color("#2e8b46")
const BAD := Color("#b8352b")
const MUTED := Color(0.42, 0.36, 0.3)
const BACK_FILL := Color("#27355c")
const BACK_LINE := Color("#7f93c9")

## The colour of each kind of card (its gem colour; face-up cards now carry their own frame in the artwork).
static func kind_color(kind: String) -> Color:
	match kind:
		GemMarketCards.AMETHYST:
			return Color("#5b2a86")
		GemMarketCards.DIAMOND:
			return Color("#1fa8c9")
		GemMarketCards.EMERALD:
			return Color("#1f9d55")
		GemMarketCards.SAPPHIRE:
			return Color("#2f6fd6")
		GemMarketCards.RUBY:
			return Color("#c2185b")
	return INK


static func kind_title(kind: String) -> String:
	return kind.capitalize()


static func flat(fill: Color, border: Color, border_width: int, radius: int, pad: int = 6) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(pad)
	return style


## "+3" / "-4" / "0".
static func signed(value: int) -> String:
	return "+%d" % value if value > 0 else str(value)
