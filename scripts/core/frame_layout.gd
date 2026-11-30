class_name FrameLayout
extends RefCounted
## Where the gold frame of the shared game background sits, so every game can
## keep its UI inside it at any window size.

## The frame as fractions of the background image: left, top, width, height.
const FRAME_FRACTION := Rect2(0.0293, 0.0377, 0.9414, 0.9246)


## The part of a screen of `screen_size` that is inside the frame (minus `padding`),
## when `background` is drawn "cover" style over the whole screen.
static func inner_rect(screen_size: Vector2, background: Texture2D, padding: float) -> Rect2:
	var texture_size := background.get_size()
	var scale_factor := maxf(screen_size.x / texture_size.x, screen_size.y / texture_size.y)
	var shown := texture_size * scale_factor
	var origin := (screen_size - shown) / 2.0
	var frame := Rect2(origin + FRAME_FRACTION.position * shown, FRAME_FRACTION.size * shown)
	frame = frame.intersection(Rect2(Vector2.ZERO, screen_size))   # narrow windows crop the frame away
	return frame.grow(-padding)
