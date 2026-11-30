class_name CutlineStyle
extends RefCounted
## Colours and StyleBox helpers shared by Cutline's components, so none of them carries its own palette.

const INK := Color(0.17, 0.1, 0.05)
const CREAM := Color("#fffaf0")
const GOLD := Color("#f2b705")
const GOOD := Color("#2e8b46")
const BAD := Color("#b8352b")
const MUTED := Color(0.42, 0.36, 0.3)
## One colour per group: A, B, C, D.
const GROUP_COLORS: Array[Color] = [Color("#d9453b"), Color("#2f78c4"), Color("#3b9e4b"), Color("#8a4fc2")]


static func group_color(index: int) -> Color:
	return GROUP_COLORS[posmod(index, GROUP_COLORS.size())]


static func flat(fill: Color, border: Color, border_width: int, radius: int, pad: int = 6) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(pad)
	return style


## "6 pts" / "1 pt".
static func points_text(points: int) -> String:
	return "%d pt" % points if points == 1 else "%d pts" % points
