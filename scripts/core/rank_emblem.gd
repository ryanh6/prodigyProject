class_name RankEmblem
extends TextureRect
## One rank emblem (RankBadge: a laurel wreath or a skull) laid faintly over a portrait. It is a child of the
## portrait, so it lifts, fades and scales with it, and it follows the portrait's size. It fades in when it
## appears or changes, then stays still. Never takes clicks.
##
##   var emblem := RankEmblem.attach(portrait)    # over `portrait` (a Control), nothing shown yet
##   emblem.show_kind(RankBadge.Kind.GOLD)        # fades in; `false` as the second argument snaps it in

var kind: int = RankBadge.Kind.NONE
var _fade: Tween


## A new emblem over `portrait`, drawn above the portrait's other children.
static func attach(portrait: Control) -> RankEmblem:
	var emblem := RankEmblem.new()
	emblem.name = "RankEmblem"
	portrait.add_child(emblem)
	return emblem


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	visible = false


func _enter_tree() -> void:
	var portrait := get_parent() as Control
	if portrait != null and not portrait.resized.is_connected(_fit):
		portrait.resized.connect(_fit)
	_fit()


## Shows `new_kind` (RankBadge.Kind; NONE hides it). It fades in unless `fade` is false or it is already shown.
func show_kind(new_kind: int, fade: bool = true) -> void:
	if new_kind == kind and (visible or new_kind == RankBadge.Kind.NONE):
		return
	kind = new_kind
	if _fade != null:
		_fade.kill()
		_fade = null
	texture = RankBadge.texture(kind)
	visible = texture != null
	_fit()
	if not visible:
		return
	var alpha := RankBadge.WREATH_ALPHA if RankBadge.is_wreath(kind) else RankBadge.SKULL_ALPHA
	if fade and is_inside_tree():
		modulate.a = 0.0
		_fade = Motion.tween(self)
		_fade.tween_property(self, "modulate:a", alpha, RankBadge.FADE_IN_TIME)
	else:
		modulate.a = alpha


## Puts it straight at its final faintness (an emblem still fading in finishes now).
func finish_fade() -> void:
	if _fade != null:
		_fade.kill()
		_fade = null
	if visible:
		modulate.a = RankBadge.WREATH_ALPHA if RankBadge.is_wreath(kind) else RankBadge.SKULL_ALPHA


func _fit() -> void:
	var portrait := get_parent() as Control
	if portrait == null:
		return
	var wreath := RankBadge.is_wreath(kind)
	size = portrait.size * (RankBadge.WREATH_SIZE if wreath else RankBadge.SKULL_SIZE)
	position = (portrait.size - size) / 2.0
	if wreath:
		position.y -= portrait.size.y * RankBadge.WREATH_LIFT
	else:
		position.y += portrait.size.y * RankBadge.SKULL_DROP
