class_name OtrioStyle
extends RefCounted
## Otrio's palette and ring proportions, shared by its components so none carries its own copy. The ring colours are
## the box's (red, green, blue, orange); the board is the white plastic board with a blue base and grey grooves.

const RING_COLORS: Array[Color] = [Color("#e8344e"), Color("#7fc226"), Color("#2fa6df"), Color("#f39a1f")]
const RING_NAMES: Array[String] = ["Red", "Green", "Blue", "Orange"]
const INK := Color(0.17, 0.1, 0.05)
const MUTED := Color(0.42, 0.36, 0.3)
const GOLD := Color("#f2b705")
const BOARD_TOP := Color("#fbfbfd")
const BOARD_EDGE := Color("#dfe3ea")
const BOARD_BASE := Color("#2b8fd0")
const BOARD_SHADOW := Color(0, 0, 0, 0.22)
const GROOVE := Color("#d5dae2")
const GROOVE_SHADE := Color("#c3c9d3")

## A ring's outer diameter, and the width of its band, as fractions of its cell (small, medium, large).
const OUTER: Array[float] = [0.4, 0.66, 0.92]
const BAND: Array[float] = [0.062, 0.076, 0.085]


static func ring_color(colour: int) -> Color:
	return RING_COLORS[colour] if colour >= 0 and colour < RING_COLORS.size() else Color.GRAY


static func ring_name(colour: int) -> String:
	return RING_NAMES[colour] if colour >= 0 and colour < RING_NAMES.size() else "?"


## "Red" for one colour, "Red and Blue" for a two-player's pair.
static func names_of(colours: Array) -> String:
	return " and ".join(colours.map(func(colour: int) -> String: return ring_name(colour)))


## The diameter of a ring of `size` in a cell `cell_side` wide.
static func diameter(size: int, cell_side: float) -> float:
	return OUTER[size] * cell_side


## "small", "medium", "large".
static func size_name(size: int) -> String:
	return ["small", "medium", "large"][size]
