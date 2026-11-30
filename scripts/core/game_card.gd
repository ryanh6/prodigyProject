class_name GameCard
extends Button
## One game in the title screen's picker: its picture, name and player count.
## A game without a thumbnail gets a coloured tile with its initial instead, so
## a new game shows up properly before anyone has drawn its picture.

const NORMAL_FILL := Color(0.13, 0.13, 0.16)
const HOVER_FILL := Color(0.19, 0.19, 0.24)
const SELECTED_BORDER := Color(0.95, 0.75, 0.3)

var descriptor: GameDescriptor

@onready var thumb: TextureRect = %Thumb
@onready var fallback: ColorRect = %Fallback
@onready var initial: Label = %Initial
@onready var name_label: Label = %NameLabel
@onready var players_label: Label = %PlayersLabel


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	add_theme_stylebox_override("normal", _style(NORMAL_FILL, Color(0.3, 0.3, 0.36), 1))
	add_theme_stylebox_override("hover", _style(HOVER_FILL, Color(0.5, 0.5, 0.58), 1))
	add_theme_stylebox_override("pressed", _style(HOVER_FILL, SELECTED_BORDER, 3))
	add_theme_stylebox_override("hover_pressed", _style(HOVER_FILL, SELECTED_BORDER, 3))
	add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), Color(1, 1, 1, 0.7), 2))


## Call after adding the card to the tree.
func setup(game: GameDescriptor, group: ButtonGroup) -> void:
	descriptor = game
	button_group = group
	name_label.text = game.title
	players_label.text = game.players_text() + ("" if game.supports_online else "  |  local")
	thumb.texture = game.thumbnail
	thumb.visible = game.thumbnail != null
	fallback.visible = game.thumbnail == null
	if game.thumbnail == null:
		initial.text = game.title.left(1).to_upper()
		fallback.color = Color.from_hsv(float(hash(String(game.id)) % 360) / 360.0, 0.45, 0.45)


## Where the card's picture is on screen (the frame the zoom into the game's backdrop starts from).
func thumb_global_rect() -> Rect2:
	return thumb.get_global_rect()


## The part of the game's backdrop this card's picture shows, in fractions of the backdrop. The thumbnail is a crop
## of the backdrop (`thumbnail_region`), and the frame crops it once more to fit (covered, centred), so this is
## exactly what the player is looking at when the zoom starts.
func backdrop_region() -> Rect2:
	var in_thumbnail := Rect2(0.0, 0.0, 1.0, 1.0)
	if descriptor.thumbnail != null:
		in_thumbnail = GameBackdrop.cover_region(descriptor.thumbnail.get_size(), thumb.size)
	return GameBackdrop.sub_region(descriptor.thumbnail_region, in_thumbnail)


func _style(fill: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(6)
	return style
