class_name GameBackdrop
extends Control
## A game's backdrop: one full-screen picture (GameDescriptor.backdrop_path) that the game's lobby is drawn on, that
## its picker thumbnail is a close-up of (GameDescriptor.thumbnail_region), and that opening the game zooms into
## (ScreenManager.zoom_to_screen), and that leaving the lobby shrinks back into (ScreenManager.zoom_out_to_screen).
## Every place that shows a backdrop uses this class, so the picture is cropped the
## same way everywhere and the zoom lands exactly on the lobby.
##
## The picture is never stretched. `region` says which part of it shows, in fractions of the picture (0..1); with
## no region (the default) it is whatever part covers this control, centred, the way a TextureRect set to
## KEEP_ASPECT_COVERED would show it.
##
## A new game gets all of this by setting two fields in its game.tres (see README, "Backdrop and thumbnail"):
##   backdrop_path      the picture (16:9, about 1920x1080)
##   thumbnail_region   the close-up the picker shows; `python tools/make_thumbnail.py games/<id>` cuts thumbnail.png

## The picture.
var texture: Texture2D:
	set(value):
		texture = value
		queue_redraw()
## The part of the picture that shows, in fractions of it. No area: whatever covers this control, centred.
var region: Rect2 = Rect2():
	set(value):
		region = value
		queue_redraw()

## The curve every backdrop zoom moves on.
const ZOOM_TRANS := Tween.TRANS_CUBIC
const ZOOM_EASE := Tween.EASE_IN_OUT

var _zoom_from: Rect2
var _zoom_to: Rect2
var _zoom_region_from: Rect2
var _zoom_region_to: Rect2


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


## The part of a `picture_size` picture that covers an `area` without stretching it, centred, in fractions of the
## picture.
static func cover_region(picture_size: Vector2, area: Vector2) -> Rect2:
	if picture_size.x <= 0.0 or picture_size.y <= 0.0 or area.x <= 0.0 or area.y <= 0.0:
		return Rect2(0.0, 0.0, 1.0, 1.0)
	var scale := maxf(area.x / picture_size.x, area.y / picture_size.y)
	var seen := (area / scale) / picture_size
	return Rect2((Vector2.ONE - seen) / 2.0, seen)


## `inner` (fractions of `outer`) as fractions of what `outer` is itself a part of: the part of a backdrop that a
## crop of a crop shows.
static func sub_region(outer: Rect2, inner: Rect2) -> Rect2:
	return Rect2(outer.position + inner.position * outer.size, inner.size * outer.size)


## The part of the picture showing right now, in fractions of it.
func shown_region() -> Rect2:
	if region.has_area():
		return region
	return cover_region(texture.get_size() if texture != null else Vector2.ZERO, size)


func _draw() -> void:
	if texture == null or size.x <= 0.0 or size.y <= 0.0:
		return
	var shown := shown_region()
	var pixels := texture.get_size()
	draw_texture_rect_region(texture, Rect2(Vector2.ZERO, size), Rect2(shown.position * pixels, shown.size * pixels))


# --- Zooming ----------------------------------------------------------------------------------------------------------

## Animates this backdrop from `from_rect` (in its parent's coordinates) showing `from_region` of the picture, to
## `to_rect` showing the part that covers it: a thumbnail growing into the full picture. Returns the tween (on
## Motion's tempo); the backdrop stays where it ends.
func zoom(from_rect: Rect2, from_region: Rect2, to_rect: Rect2, duration: float) -> Tween:
	return zoom_between(from_rect, from_region, to_rect, cover_for(to_rect.size), duration)


## The same between any two framings: from `from_rect` showing `from_region` to `to_rect` showing `to_region` (the
## full picture shrinking back into a thumbnail is `zoom_between(page, cover_for(page.size), card, card_region)`).
func zoom_between(from_rect: Rect2, from_region: Rect2, to_rect: Rect2, to_region: Rect2, duration: float) -> Tween:
	set_zoom_path(from_rect, from_region, to_rect, to_region)
	set_zoom_progress(0.0)
	var made := Motion.tween(self)
	made.tween_method(set_zoom_progress, 0.0, 1.0, duration).set_trans(ZOOM_TRANS).set_ease(ZOOM_EASE)
	return made


## The part of this picture that covers an area of `area_size` (see cover_region).
func cover_for(area_size: Vector2) -> Rect2:
	return cover_region(texture.get_size() if texture != null else Vector2.ZERO, area_size)


## Where a zoom goes, without moving yet: for a caller that runs set_zoom_progress on a tween of its own.
func set_zoom_path(from_rect: Rect2, from_region: Rect2, to_rect: Rect2, to_region: Rect2) -> void:
	_zoom_from = from_rect
	_zoom_to = to_rect
	_zoom_region_from = from_region
	_zoom_region_to = to_region


## Where a zoom is: 0 = the thumbnail, 1 = the full picture. The frame and the part of the picture in it move
## together, on the same curve.
func set_zoom_progress(progress: float) -> void:
	var frame := Rect2(_zoom_from.position.lerp(_zoom_to.position, progress), _zoom_from.size.lerp(_zoom_to.size, progress))
	position = frame.position
	size = frame.size
	region = Rect2(_zoom_region_from.position.lerp(_zoom_region_to.position, progress),
		_zoom_region_from.size.lerp(_zoom_region_to.size, progress))
