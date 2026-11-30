class_name ScreenManager
extends Control
## Owns which full screen is showing, plus overlays (pause menu) that sit on
## top of it. Replaces the hand-written visible = true/false blocks.
##
## show_screen() can swap screens with a slide. The direction is the way the content moves:
## DOWN drops the new screen in from the top, LEFT brings it in from the right, RIGHT brings
## it in from the left. Old and new screens travel together, like turning a page.
##
## zoom_to_screen() opens a screen by zooming into a picture instead: a game's backdrop grows out of its thumbnail
## on the title screen until it fills the window, and the new screen (drawn on the same backdrop) fades in over it.
## zoom_out_to_screen() is the way back: the screen's buttons fade off the picture, which shrinks into the thumbnail.

enum Slide { NONE, DOWN, LEFT, RIGHT }

const SLIDE_TIME: float = 0.4
## The zoom: seconds for the picture to grow from its thumbnail to the whole window, then for the new screen's
## buttons and text to fade in over it.
const ZOOM_TIME: float = 0.55
const ZOOM_REVEAL_TIME: float = 0.22

## Turn off to swap every screen on the spot (headless tests, screenshot scripts).
var transitions_enabled: bool = true

var _screens: Dictionary = {}
var _overlays: Dictionary = {}
var _current: StringName = &""
var _discard_when_done: StringName = &""   # a screen to free once it has slid out of view
var _slide_tween: Tween
var _sliding_out: Control
var _sliding_in: Control
var _blocker: Control   # swallows clicks while screens are moving
var _zoom: GameBackdrop   # the growing picture while a zoom runs


func _ready() -> void:
	# Both screens are live while they slide; without this, a second click could land on the
	# screen that is on its way out.
	_blocker = Control.new()
	_blocker.name = "InputBlocker"
	_blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_blocker.z_index = RenderingServer.CANVAS_ITEM_Z_MAX - 1   # above game art with a z_index, below overlays
	_blocker.visible = false
	add_child(_blocker)
	_keep_overlays_on_top()


func register(screen_name: StringName, screen: Control, is_overlay: bool = false) -> void:
	if screen.get_parent() != self:
		add_child(screen)
	_screens[screen_name] = screen
	screen.visible = false
	if is_overlay:
		_overlays[screen_name] = screen
		# Screens can draw things with a z_index (the ability queue does). An overlay sits above
		# all of them, or those would show through and in front of the pause menu's dim layer.
		screen.z_index = RenderingServer.CANVAS_ITEM_Z_MAX
	_keep_overlays_on_top()


func has_screen(screen_name: StringName) -> bool:
	return _screens.has(screen_name)


## The full screen that is showing (or sliding in). Empty before the first show_screen().
func current_screen() -> StringName:
	return _current


## Shows one screen and hides every other full screen. Overlays are untouched.
## `slide` animates the swap; it is ignored (the swap is instant) when there is no screen
## to slide away from, or when transitions_enabled is off.
func show_screen(screen_name: StringName, slide: Slide = Slide.NONE) -> void:
	_finish_slide()   # a swap that is still moving jumps to its end first
	var incoming: Control = _screens.get(screen_name)
	var outgoing: Control = _screens.get(_current)
	_current = screen_name
	if slide == Slide.NONE or not transitions_enabled or not is_inside_tree() \
			or incoming == null or outgoing == null or outgoing == incoming or not outgoing.visible:
		for key in _screens:
			if not _overlays.has(key):
				_screens[key].visible = (key == screen_name)
		return
	_slide_between(outgoing, incoming, slide)


## Shows `screen_name` by zooming into `backdrop`: the picture starts on `from_rect` (a screen rectangle, such as a
## GameCard's picture) showing `from_region` of itself (fractions of the picture), and grows until it covers the
## window. Then the new screen fades in over it. The new screen should draw the same picture covering itself (a
## GameBackdrop with no region, as the lobby does), so the zoom ends exactly on it and only its buttons and text
## seem to fade in. Instant, like show_screen(), with transitions off or nothing to zoom from.
## `fallback` is the slide used instead when there is nothing to zoom from (no picture, or the frame is off screen).
func zoom_to_screen(screen_name: StringName, backdrop: Texture2D, from_rect: Rect2, from_region: Rect2,
		fallback: Slide = Slide.NONE) -> void:
	_finish_slide()
	var incoming: Control = _screens.get(screen_name)
	var outgoing: Control = _screens.get(_current)
	if not _can_zoom(incoming, outgoing, backdrop, from_rect):
		show_screen(screen_name, fallback)
		return
	_current = screen_name
	for key in _screens:
		if not _overlays.has(key) and _screens[key] != outgoing:
			_screens[key].visible = false
	_sliding_out = outgoing
	_sliding_in = incoming
	_blocker.visible = true
	_zoom = GameBackdrop.new()
	_zoom.name = "Zoom"
	_zoom.texture = backdrop
	add_child(_zoom)
	_keep_overlays_on_top()   # the picture goes over the screens, under the blocker and the overlays
	var page := Rect2(Vector2.ZERO, _area())
	_zoom.set_zoom_path(_to_local_rect(from_rect), from_region, page, _zoom.cover_for(page.size))
	_zoom.set_zoom_progress(0.0)
	_slide_tween = Motion.tween(self)
	_slide_tween.tween_method(_zoom.set_zoom_progress, 0.0, 1.0, ZOOM_TIME).set_trans(GameBackdrop.ZOOM_TRANS) \
		.set_ease(GameBackdrop.ZOOM_EASE)
	_slide_tween.tween_callback(_reveal_zoomed_screen)
	_slide_tween.tween_property(incoming, "modulate:a", 1.0, ZOOM_REVEAL_TIME)
	_slide_tween.tween_callback(_finish_slide)


## The way back from zoom_to_screen: the showing screen (drawn on `backdrop`) fades off the picture, the screen
## `screen_name` appears under it, and the picture shrinks onto `to_rect` (a screen rectangle, such as the GameCard
## it came from) showing `to_region` of itself, then is gone. `fallback` is the slide used when it can't zoom (no
## picture, or the frame isn't on screen any more).
func zoom_out_to_screen(screen_name: StringName, backdrop: Texture2D, to_rect: Rect2, to_region: Rect2,
		fallback: Slide = Slide.RIGHT) -> void:
	_finish_slide()
	var incoming: Control = _screens.get(screen_name)
	var outgoing: Control = _screens.get(_current)
	if not _can_zoom(incoming, outgoing, backdrop, to_rect):
		show_screen(screen_name, fallback)
		return
	_current = screen_name
	for key in _screens:
		if not _overlays.has(key) and _screens[key] != outgoing:
			_screens[key].visible = false
	_sliding_out = outgoing
	_sliding_in = incoming
	_blocker.visible = true
	var page := Rect2(Vector2.ZERO, _area())
	_zoom = GameBackdrop.new()
	_zoom.name = "Zoom"
	_zoom.texture = backdrop
	add_child(_zoom)
	move_child(_zoom, outgoing.get_index())   # under the screen that is leaving, showing what it shows
	_keep_overlays_on_top()
	_zoom.set_zoom_path(page, _zoom.cover_for(page.size), _to_local_rect(to_rect), to_region)
	_zoom.set_zoom_progress(0.0)
	_slide_tween = Motion.tween(self)
	_slide_tween.tween_property(outgoing, "modulate:a", 0.0, ZOOM_REVEAL_TIME)
	_slide_tween.tween_callback(_uncover_zoom_target)
	_slide_tween.tween_method(_zoom.set_zoom_progress, 0.0, 1.0, ZOOM_TIME).set_trans(GameBackdrop.ZOOM_TRANS) \
		.set_ease(GameBackdrop.ZOOM_EASE)
	_slide_tween.tween_callback(_finish_slide)


## Only the picture is left: the old screen goes, the screen being returned to appears under the picture.
func _uncover_zoom_target() -> void:
	if is_instance_valid(_sliding_out):
		_sliding_out.visible = false
		_sliding_out.modulate.a = 1.0
	if is_instance_valid(_sliding_in) and is_instance_valid(_zoom):
		_sliding_in.visible = true
		move_child(_zoom, -1)
		_keep_overlays_on_top()   # the picture over the screen, still under the blocker and the overlays


## True when a zoom between these two screens can run: transitions on, a picture, and a frame on screen to zoom from
## or to.
func _can_zoom(incoming: Control, outgoing: Control, backdrop: Texture2D, frame: Rect2) -> bool:
	if backdrop == null or not frame.has_area() or not transitions_enabled or not is_inside_tree():
		return false
	if incoming == null or outgoing == null or outgoing == incoming or not outgoing.visible:
		return false
	return Rect2(Vector2.ZERO, _area()).grow(1.0).encloses(_to_local_rect(frame))


func _area() -> Vector2:
	return size if size.x > 0.0 and size.y > 0.0 else get_viewport_rect().size


func _to_local_rect(global_rect: Rect2) -> Rect2:
	return get_global_transform().affine_inverse() * global_rect


## The picture fills the window: the old screen goes, and the new one starts fading in just over the picture.
func _reveal_zoomed_screen() -> void:
	if is_instance_valid(_sliding_out):
		_sliding_out.visible = false
	if is_instance_valid(_sliding_in) and is_instance_valid(_zoom):
		_sliding_in.modulate.a = 0.0
		_sliding_in.visible = true
		move_child(_zoom, _sliding_in.get_index())   # right under the new screen


## Overlays that extend SlideOverlay drop in from the top and slide back up; any other
## overlay just appears and disappears.
func set_overlay_visible(screen_name: StringName, value: bool, animated: bool = true) -> void:
	if not _overlays.has(screen_name):
		return
	var overlay: Control = _overlays[screen_name]
	if overlay is SlideOverlay:
		if value:
			overlay.open(animated)
		else:
			overlay.close(animated)
	else:
		overlay.visible = value


func is_overlay_visible(screen_name: StringName) -> bool:
	if not _overlays.has(screen_name):
		return false
	var overlay: Control = _overlays[screen_name]
	return overlay.is_open() if overlay is SlideOverlay else overlay.visible


## Hides every overlay on the spot (the screen underneath is being replaced anyway).
func hide_overlays() -> void:
	for key in _overlays:
		set_overlay_visible(key, false, false)


## Frees a screen that is no longer needed. If it is still sliding away it stays on show until
## the slide ends and is freed then, so a screen that is being left doesn't vanish mid-move.
func discard_screen(screen_name: StringName) -> void:
	if _screens.has(screen_name) and _screens[screen_name] == _sliding_out:
		_discard_when_done = screen_name
	else:
		remove_screen(screen_name)


func remove_screen(screen_name: StringName) -> void:
	if not _screens.has(screen_name):
		return
	if _discard_when_done == screen_name:
		_discard_when_done = &""
	var screen: Control = _screens[screen_name]
	if screen == _sliding_out or screen == _sliding_in:
		_finish_slide()   # don't leave a tween pointing at a node that is about to be freed
	if _current == screen_name:
		_current = &""
	_screens.erase(screen_name)
	_overlays.erase(screen_name)
	screen.queue_free()


func _keep_overlays_on_top() -> void:
	if _blocker != null:
		move_child(_blocker, -1)
	for key in _overlays:
		move_child(_overlays[key], -1)


func _slide_between(outgoing: Control, incoming: Control, slide: Slide) -> void:
	for key in _screens:
		if not _overlays.has(key) and _screens[key] != outgoing and _screens[key] != incoming:
			_screens[key].visible = false
	var area := size if size.x > 0.0 and size.y > 0.0 else get_viewport_rect().size
	var travel := Vector2.ZERO   # how far the old screen goes; the new one starts that far behind
	match slide:
		Slide.DOWN:
			travel = Vector2(0.0, area.y)
		Slide.LEFT:
			travel = Vector2(-area.x, 0.0)
		Slide.RIGHT:
			travel = Vector2(area.x, 0.0)
	outgoing.position = Vector2.ZERO
	incoming.position = -travel
	incoming.visible = true
	_sliding_out = outgoing
	_sliding_in = incoming
	_blocker.visible = true
	_keep_overlays_on_top()
	_slide_tween = Motion.tween(self).set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_slide_tween.tween_property(outgoing, "position", travel, SLIDE_TIME)
	_slide_tween.tween_property(incoming, "position", Vector2.ZERO, SLIDE_TIME)
	_slide_tween.chain().tween_callback(_finish_slide)


## Ends a slide: the old screen is hidden and put back at the origin, the new one rests there.
func _finish_slide() -> void:
	if _slide_tween != null:
		_slide_tween.kill()
		_slide_tween = null
	if is_instance_valid(_sliding_out):
		_sliding_out.visible = _screens.get(_current) == _sliding_out
		_sliding_out.position = Vector2.ZERO
		_sliding_out.modulate.a = 1.0
	if is_instance_valid(_sliding_in):
		_sliding_in.position = Vector2.ZERO
		_sliding_in.modulate.a = 1.0
		_sliding_in.visible = _screens.get(_current) == _sliding_in
	if is_instance_valid(_zoom):
		remove_child(_zoom)
		_zoom.queue_free()
	_zoom = null
	_sliding_out = null
	_sliding_in = null
	if _blocker != null:
		_blocker.visible = false
	var discard := _discard_when_done
	_discard_when_done = &""
	if discard != &"" and discard != _current:
		remove_screen(discard)
