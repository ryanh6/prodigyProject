class_name PlayerSeat
extends PlayerPanel
## One player in a PlayerStrip: a PlayerPanel (name, portrait, hand tucked under it, lines) that the strip sizes so
## every seat in the row is the same width. Everything about how a player looks and behaves comes from
## PlayerPanel; this only adds the strip's vocabulary:
##
##   set_targetable(on) / is_targetable()   = set_pickable / is_pickable ("click a player")
##   set_width(px)                          the strip makes every seat equally wide

## The seat's minimum width. The strip sets this so that every seat is the same width.
func set_width(pixels: float) -> void:
	custom_minimum_size.x = pixels


## Marks this seat as clickable (see PlayerPanel.set_pickable).
func set_targetable(on: bool) -> void:
	set_pickable(on)


func is_targetable() -> bool:
	return is_pickable()
