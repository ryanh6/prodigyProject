class_name MiddleRacePlayerPanel
extends PlayerPanel
## A racer: the shared PlayerPanel (name, portrait, hand tucked under it, fading, pulsing) plus Middle Race's own
## marks: the role token on the portrait's bottom-right corner, the mute padlock across its bottom and, for Copy,
## the copied ability's token in its top-left corner. The screen shows one panel per seat (in the roster, or
## promoted to the turn area) and extra copies of it in the ability queue. Gliding between the roster and the turn
## area is PlayerPanel's `glide_to` / `snap_to`, the same movement every player panel has.

signal card_chosen(seat: int, number: int)
## Emitted when the portrait is clicked while this player is a pickable target (PlayerPanel.chosen).
signal player_chosen(seat: int)

## Roster portrait: shoulders span the width of four small cards (4 x 19 + 3 x 2).
const ROSTER_ICON := 82.0
## Width of a roster panel (a little wider than the portrait).
const ROSTER_WIDTH := 90.0
## Portrait size on stage. The turn owner and every ability-queue entry share it.
const STAGE_ICON := 150.0
## A chosen ability target is shown beside the player choosing it as a scaled-down copy of
## the whole panel: portrait, name and hand.
const COMPACT_SCALE := 0.7
const TARGET_ICON := STAGE_ICON * COMPACT_SCALE
## Role token beside the portrait: its height as a fraction of the portrait's. The token's
## pedestal (not its canvas) is lined up with the portrait's bottom-right corner, so the bust
## stands on the portrait's bottom edge and the token's empty right margin hangs off the side.
const TOKEN_SCALE := 0.6
## Where the pedestal's bottom-right corner is on the token canvas (192 x 279, see
## assets/tokens/README.txt), as a fraction of the canvas. Measured from the art: every token
## shares the same pedestal, whose right edge is at x = 147 and whose foot sits on the bottom row.
const TOKEN_PEDESTAL_RIGHT := 147.0 / 192.0
const TOKEN_PEDESTAL_BOTTOM := 1.0
## The copied-ability token's height as a fraction of the portrait's.
const COPY_MARK_SCALE := 0.45
const MUTE_TEXTURE: Texture2D = preload("res://games/middle_race/assets/silenced.png")

@onready var hand: MiddleRaceHandView = $Head/Content/Hand
var cards: Dictionary[int, PlayingCard]:
	get:
		return hand.cards
## True while the panel is shown at stage size (turn area or ability queue).
var promoted: bool = false
## True for a chosen-target copy: the whole panel is smaller than the other stage panels.
var compact: bool = false
## True while this player is a pickable target (see PlayerPanel.set_pickable).
var pickable: bool:
	get:
		return is_pickable()
var mute_mark: TextureRect
var role_token: TextureRect
## Copy only: the token of the ability they are using, small in the portrait's top-left corner.
var copy_mark: TextureRect


func _ready() -> void:
	mute_mark = _make_mark(MUTE_TEXTURE)
	role_token = _make_mark(null)
	copy_mark = _make_mark(null)
	super()
	custom_minimum_size.x = ROSTER_WIDTH
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hand.card_chosen.connect(func(number: int) -> void: card_chosen.emit(seat, number))
	chosen.connect(func(chosen_seat: int) -> void: player_chosen.emit(chosen_seat))
	_apply_sizes()


func _make_mark(texture: Texture2D) -> TextureRect:
	var mark := TextureRect.new()
	mark.texture = texture
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.visible = false
	$Head/Badge/Icon.add_child(mark)
	return mark


func show_racer(name: String, avatar: Texture2D, numbers: Array[int],
		faces: Dictionary[int, Texture2D], enabled: bool, selected: int,
		token: Texture2D = null, copied_token: Texture2D = null, copied_name: String = "") -> void:
	show_player(seat, name, avatar)
	role_token.texture = token
	role_token.visible = token != null
	copy_mark.texture = copied_token
	copy_mark.visible = copied_token != null
	hand.show_cards(numbers, faces, enabled, selected)
	_apply_sizes()


func set_presentation(large: bool, active: bool, silenced: bool, small: bool = false) -> void:
	promoted = large
	compact = large and small
	set_active(active, false)
	mute_mark.visible = silenced
	_apply_sizes()


func _apply_sizes() -> void:
	if not is_node_ready():
		return
	var size_now := ROSTER_ICON
	if promoted:
		size_now = TARGET_ICON if compact else STAGE_ICON
	# Panels on stage sit on the green table; roster panels on the parchment.
	set_on_table(promoted)
	hand.set_large(promoted, compact)
	_hand_headroom = PlayingCard.headroom_for_height(MiddleRaceHandView.card_height_for(promoted, compact))
	set_icon_size(size_now)
	custom_minimum_size.x = ROSTER_WIDTH
	if promoted:
		custom_minimum_size.x = 0 if compact else 230


func _layout_marks() -> void:
	if mute_mark == null:
		return
	_place_mute_mark()
	_place_role_token()
	_place_copy_mark()


## Spans the portrait's full width, sitting on its bottom edge. Height follows the padlock
## art's aspect ratio so it is never stretched.
func _place_mute_mark() -> void:
	var texture := mute_mark.texture
	var aspect := 1.5
	if texture != null:
		aspect = float(texture.get_width()) / float(texture.get_height())
	var height := icon_size / aspect
	mute_mark.size = Vector2(icon_size, height)
	mute_mark.position = Vector2(0, icon_size - height)


## Sizes the role token and puts its pedestal's bottom-right corner on the portrait's
## bottom-right corner.
func _place_role_token() -> void:
	var height := icon_size * TOKEN_SCALE
	var width := height * MiddleRacePieceView.ASPECT
	role_token.size = Vector2(width, height)
	role_token.position = Vector2(icon_size - width * TOKEN_PEDESTAL_RIGHT,
		icon_size - height * TOKEN_PEDESTAL_BOTTOM)


## Sizes the copied-ability token and puts it in the portrait's top-left corner (the mute
## marker spans the bottom).
func _place_copy_mark() -> void:
	var height := icon_size * COPY_MARK_SCALE
	copy_mark.size = Vector2(height * MiddleRacePieceView.ASPECT, height)
	copy_mark.position = Vector2.ZERO


## Distance from the top of the panel to the bottom of the portrait at stage size (full or
## compact). Lets queue entries of different sizes line their portrait bottoms up.
func icon_bottom_offset(small: bool) -> float:
	var saved := compact
	compact = small
	_apply_sizes()
	var offset := badge.name_label.get_combined_minimum_size().y \
		+ badge.get_theme_constant("separation") + icon_size
	compact = saved
	_apply_sizes()
	return offset
