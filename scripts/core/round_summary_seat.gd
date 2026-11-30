class_name RoundSummarySeat
extends HBoxContainer
## One player on the round summary: their icon, with their score hanging off its bottom corner exactly the
## way the roster draws it in-game (ScoreStyle: just the number, overlapping the icon a little, sitting on
## its bottom edge). Shows only what it is given. It can also lay a faint rank emblem (a laurel wreath or a
## skull, see RankBadge / RankEmblem, the same one PlayerPanel uses) over the icon.

const ICON_SIZE := 150.0

@onready var icon: TextureRect = %Icon
## Empty room beside the icon that the number hangs into (so the seat's rect covers it).
@onready var score_room: Control = %ScoreRoom
## The number's holder (nothing drawn behind it), a child of the icon.
var score_box: PanelContainer
var score_label: Label

var _pop: Tween
## The rank emblem over the icon (RankEmblem).
var emblem: RankEmblem
var _icon_size: float = ICON_SIZE
var _on_left: bool = false


func _ready() -> void:
	emblem = RankEmblem.attach(icon)   # over the icon, so it moves, scales and fades with it
	score_box = ScoreStyle.make_holder(ICON_SIZE)
	score_box.name = "ScoreBox"
	score_box.z_index = 1   # over the rank emblem
	score_label = ScoreStyle.number_label(score_box)
	icon.add_child(score_box)
	icon.move_child(score_box, 0)   # the emblem stays the icon's last child; the number still draws over it (z_index)
	configure(ICON_SIZE, false, true)


## Size the seat: the icon, which side of the icon the number hangs off, and whether it is drawn at
## all (a seat without one is just its icon).
func configure(icon_size: float, score_on_left: bool, show_score: bool) -> void:
	_icon_size = icon_size
	_on_left = score_on_left
	icon.custom_minimum_size = Vector2(icon_size, icon_size)
	score_room.custom_minimum_size = Vector2(room_for(icon_size, score_on_left), 0)
	score_room.visible = show_score
	score_box.visible = show_score
	move_child(score_room, 0 if score_on_left else get_child_count() - 1)
	ScoreStyle.style_label(score_label, icon_size)
	_place_score()


## The room a seat keeps beside an icon `icon_size` wide for its number.
static func room_for(icon_size: float, score_on_left: bool = false) -> float:
	return ScoreStyle.hang_room(icon_size, score_on_left)


func _place_score() -> void:
	ScoreStyle.place(score_box, _icon_size, _on_left)


## Lays the emblem for `kind` (RankBadge.Kind) faintly over the icon; NONE removes it. With `fade` it fades in.
func set_badge(kind: int, fade: bool = false) -> void:
	emblem.show_kind(kind, fade)


## The emblem on show (RankBadge.Kind).
func badge_kind() -> int:
	return emblem.kind if emblem != null and emblem.visible else RankBadge.Kind.NONE


## The emblem's art on show, or null.
func badge_texture() -> Texture2D:
	return emblem.texture if emblem != null and emblem.visible else null


func show_seat(texture: Texture2D, score: int) -> void:
	icon.texture = texture
	score_label.text = str(score)
	_place_score()


## Change the number with a little pop (it swells, the text changes, it settles).
func change_score(score: int, duration: float) -> void:
	stop_tweens()
	_pop = Motion.pop(score_box, func() -> void:
		score_label.text = str(score)
		_place_score(), duration * 0.4, duration * 0.6)


func stop_tweens() -> void:
	if _pop != null:
		_pop.kill()
		_pop = null
	if score_box != null:
		score_box.scale = Vector2.ONE
