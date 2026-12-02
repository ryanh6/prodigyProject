class_name FrameLayout
extends RefCounted
## Where the gold margin border (PageFrame) sits, so every game can keep its UI inside it at any window size.
##
## The border is its own picture, fitted to the whole screen (see PageFrame), so where it runs depends only on the
## screen's size: not on the background, which is drawn "cover" style underneath and may be cropped.


## The part of a screen of `screen_size` that is inside the border's lines (minus `padding`).
static func inner_rect(screen_size: Vector2, padding: float) -> Rect2:
	return PageFrame.line_rect(screen_size).grow(-padding)
