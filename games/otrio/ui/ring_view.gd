class_name OtrioRing
extends GameChip
## One Otrio ring (a GameChip, so it sizes, swells, outlines, flies and pops like every chip): a thick translucent
## band in its colour, glossy on top. It is drawn, not art, so it is sharp at any size. The chip's height is the ring's
## outer diameter; the band is as wide as
## its groove on the board (OtrioStyle.BAND), whatever size it is drawn.
##
## `kind` is "<colour>:<size>" ("2:0" a small blue ring), so a flying copy (make_ghost) draws the same ring.
## Passive on the board and in a seat's supply, clickable in the turn column's picker.

const ASPECT := 1.0


func _init() -> void:
	super()
	aspect = ASPECT
	kind = "0:2"


static func kind_for(colour: int, size: int) -> String:
	return "%d:%d" % [colour, size]


func colour() -> int:
	return int(kind.get_slice(":", 0))


func ring_size() -> int:
	return clampi(int(kind.get_slice(":", 1)), 0, OtrioBoard.SIZES - 1)


func show_ring(ring_colour: int, size: int) -> void:
	kind = kind_for(ring_colour, size)


func _new_ghost() -> GameChip:
	return OtrioRing.new()


## The band's width for a ring drawn `outer` pixels across.
func band_width(outer: float) -> float:
	return outer * OtrioStyle.BAND[ring_size()] / OtrioStyle.OUTER[ring_size()]


func _draw_fallback(rect: Rect2, shade: Color) -> void:
	var outer := minf(rect.size.x, rect.size.y)
	var band := band_width(outer)
	var centre := rect.get_center()
	var radius := outer / 2.0 - band / 2.0
	var fill := OtrioStyle.ring_color(colour())
	draw_arc(centre + Vector2(0, band * 0.18), radius, 0.0, TAU, 64, Color(0, 0, 0, 0.16 * shade.a), band, true)   # its shadow
	draw_arc(centre, radius, 0.0, TAU, 64, Color(fill, 0.92) * shade, band, true)
	draw_arc(centre, outer / 2.0 - 0.75, 0.0, TAU, 64, fill.darkened(0.3) * shade, 1.5, true)
	draw_arc(centre, outer / 2.0 - band + 0.75, 0.0, TAU, 64, fill.darkened(0.3) * shade, 1.5, true)
	draw_arc(centre, radius, deg_to_rad(200), deg_to_rad(290), 24, Color(1, 1, 1, 0.45 * shade.a), maxf(band * 0.28, 1.5), true)
