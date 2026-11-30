class_name MiddleRacePieceView
extends TextureRect
## One race token, positioned by TrackView.
## The active piece is drawn at full strength; every other piece is faded,
## matching the player badges.
const ACTIVE_TINT := Color(1, 1, 1, 1)
const INACTIVE_TINT := Color(0.55, 0.55, 0.55, 0.8)
## Width / height of the token artwork. Every file in assets/tokens/ is drawn on the same
## portrait canvas (192x279, see assets/tokens/README.txt) with the pedestal standing on the
## bottom edge, so a piece box with this shape shows the art undistorted and every pedestal
## lands on the same baseline.
const ASPECT := 192.0 / 279.0
var highlighted: bool = false

## Shows `face` as large as will fit in `box` without changing its proportions, centred
## horizontally and standing on the box's bottom edge. A box that does not match the art
## (or art with another shape) is letterboxed instead of squashed.
func present(face: Texture2D, box: Rect2, active: bool) -> void:
	texture = face
	var fitted := box.size
	if face != null and face.get_width() > 0 and face.get_height() > 0:
		fitted = face.get_size() * minf(box.size.x / face.get_width(), box.size.y / face.get_height())
	size = fitted
	position = box.position + Vector2((box.size.x - fitted.x) / 2.0, box.size.y - fitted.y)
	highlighted = active
	modulate = ACTIVE_TINT if active else INACTIVE_TINT
