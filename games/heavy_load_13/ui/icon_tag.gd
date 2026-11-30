class_name HeavyLoadIconTag
extends Control
## The things that belong to a portrait: the name above it, the score hanging off its
## bottom-right corner (ScoreStyle, the same as every roster seat), the starting token on its top-left corner and
## the player's rank emblem (RankEmblem, the same as on a roster seat). Add it as a child of a
## square portrait TextureRect (the turn column's icon, or a FlyingIcon in the air) and it keeps
## itself laid out against the picture and scaled with it, so the portrait and everything that
## belongs to it travel and resize as one piece.
##
## It is laid out at the roster's portrait size (BASE) and scaled up or down to whatever the
## portrait is drawn at, so it looks the same as a roster seat, only bigger or smaller.

const BASE := 82.0
const NAME_WIDTH := 150.0
const NAME_HEIGHT := 18.0

var _host: Control
var _name_label: Label
var _score_box: PanelContainer
var _score_label: Label
var _token_mark: Label
var _emblem: RankEmblem


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(BASE, BASE)

	_name_label = Label.new()
	_name_label.position = Vector2(-(NAME_WIDTH - BASE) / 2.0, -NAME_HEIGHT - 1.0)
	_name_label.size = Vector2(NAME_WIDTH, NAME_HEIGHT)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 13)
	_name_label.add_theme_color_override("font_color", HeavyLoadStyle.INK)
	_name_label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.85))
	_name_label.add_theme_constant_override("outline_size", 4)
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_name_label)

	_emblem = RankEmblem.attach(self)   # laid out on the tag's portrait-sized square, under the score
	_score_box = ScoreStyle.make_holder(BASE)
	_score_label = ScoreStyle.number_label(_score_box)
	_score_box.z_index = 1   # over the rank emblem
	add_child(_score_box)
	ScoreStyle.place(_score_box, BASE)

	_token_mark = Label.new()
	_token_mark.text = "TOKEN"
	_token_mark.position = Vector2(-10, 0)
	_token_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_token_mark.add_theme_font_size_override("font_size", 10)
	_token_mark.add_theme_color_override("font_color", Color(0.42, 0.227, 0, 1))
	_token_mark.add_theme_stylebox_override("normal", HeavyLoadStyle.flat(HeavyLoadStyle.GOLD, Color("#b8620a"), 2, 6, 2))
	add_child(_token_mark)


func _enter_tree() -> void:
	_host = get_parent() as Control
	if _host != null and not _host.resized.is_connected(_fit):
		_host.resized.connect(_fit)
	_fit()


func _exit_tree() -> void:
	if _host != null and is_instance_valid(_host) and _host.resized.is_connected(_fit):
		_host.resized.disconnect(_fit)
	_host = null


## The player's rank emblem (RankBadge.Kind). It just appears: the portrait carrying it is standing in for the
## roster seat, which already wore it.
func set_rank_badge(kind: int) -> void:
	_emblem.show_kind(kind, false)


## The rank emblem on show (RankBadge.Kind).
func rank_badge() -> int:
	return _emblem.kind if _emblem.visible else RankBadge.Kind.NONE


## The score swells and settles, to say a penalty point just landed.
func pop_score() -> void:
	Motion.pop(_score_box)


## What the tag shows.
func set_info(display_name: String, score: int, has_token: bool) -> void:
	_name_label.text = display_name
	_score_label.text = str(score)
	ScoreStyle.place(_score_box, BASE)
	_token_mark.visible = has_token


## Sits on the square the host's picture occupies, scaled to its size.
func _fit() -> void:
	if _host == null:
		return
	var side := minf(_host.size.x, _host.size.y)
	scale = Vector2.ONE * (side / BASE)
	position = (_host.size - Vector2(side, side)) / 2.0
