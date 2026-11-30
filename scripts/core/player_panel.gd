class_name PlayerPanel
extends VBoxContainer
## THE player panel. Every game draws its players with this class (or a subclass of it), so a player looks and
## behaves the same in every game. It is modelled on Middle Race's roster:
##
##         Player 3          <- name, small, ABOVE the portrait
##       [ portrait ]27pts   <- the player's animal, centred in the panel; the score hangs off its bottom-right
##                              corner (ScoreStyle; `set_score_on_left` mirrors it), game marks sit on it
##       [1][2][3][4]        <- the hand (cards, tiles, cubes...), tucked up so it overlaps the portrait's bottom
##        bid is in          <- optional text lines
##
## No frame, no box, no wash behind it. Three states say everything about turns, the same way in every game:
##
##   * IDLE     nobody's turn (between rounds, game over): full colour, normal size
##   * ACTIVE   this player's turn: full colour, the portrait lifts a little (`set_active(true)`)
##   * WAITING  someone else's turn: portrait and name fade (`set_active(false)`); the hand stays readable
##
## a rank emblem (`set_rank_badge`: a faint laurel wreath for 1st to 3rd, a skull for last, RankBadge), which
## the shell keeps on the current leaders and last place from the first round summary on
## (GameScreenBase.show_rank_badges), and two marks for "do something with this player":
##
##   * pickable    the portrait pulses slowly white and the panel takes the click (`set_pickable`, `chosen`)
##   * attention   the same pulse, no click ("pick a card from this hand", `set_attention`)
##
## A pickable or flagged panel is never faded, even while it is waiting.
##
## The panel never holds game state and never decides what may be shown: the screen tells it. A game subclass
## adds its own marks (Middle Race's role token, Heavy 13's starting token) and its own hand, and everything
## else comes from here. Sizes go through `set_icon_size`; the name, the hand overlap, the score and the
## subclass's marks (`_layout_marks`) all follow it.

## The portrait (or the whole panel) was clicked while this player is pickable.
signal chosen(seat: int)

enum TurnState { IDLE, ACTIVE, WAITING }

## Text on the parchment (the default) and on a dark table (`set_on_table`).
const PARCHMENT_TEXT := Color(0.17, 0.1, 0.05, 1)
const PARCHMENT_OUTLINE := Color(1, 1, 1, 0.85)
const TABLE_TEXT := Color("#f4e8c9")
const TABLE_OUTLINE := Color(0.02, 0.1, 0.07, 0.9)
const INK := Color(0.17, 0.1, 0.05)
const MUTED := Color(0.42, 0.36, 0.3)
const GOOD := Color("#2e8b46")
const BAD := Color("#b8352b")
const GOLD := Color("#f2b705")

## Faded portrait and name while waiting (the same values PlayerBadge has always used).
const WAITING_TINT := PlayerBadge.INACTIVE_TINT
const FULL_TINT := PlayerBadge.ACTIVE_TINT
## Every way a panel moves takes its timing from Motion, so it moves the same in every game:
## the turn lift and fade, the pick pulse, the score pop and the glide (`glide_to`, `glide_from`).
const ACTIVE_LIFT := Motion.TURN_LIFT_SCALE
const LIFT_TIME := Motion.TURN_LIFT_TIME
## Pickable / attention pulse: seconds for each half of the pulse (slow) and how white the portrait gets.
const FLASH_HALF_PERIOD := Motion.PULSE_HALF_PERIOD
const FLASH_PEAK := 0.5

## The default portrait size.
const DEFAULT_ICON := 82.0
## How far the hand overlaps the bottom of the portrait, as a fraction of the portrait's size.
const HAND_OVERLAP := 0.1
## Gap between the name and the portrait.
const NAME_GAP := 2
## Name size follows the portrait: NAME_RATIO of it, between these bounds (82 px -> 13, 150 px -> 20).
const NAME_RATIO := 0.13
const NAME_MIN := 13
const NAME_MAX := 20
const LINE_SIZE := 12


## The player in this panel (`-1` until `show_player`).
var seat: int = -1
## Same as `seat`.
var player_id: int:
	get:
		return seat
## The portrait size in use.
var icon_size: float = DEFAULT_ICON
## The score's number (see ScoreStyle: no box, just the number). It stays hidden until the first `set_score`.
var score_label: Label

@onready var badge: PlayerBadge = %Badge
## The game's hand goes here (`add_hand`): directly under the portrait, drawn over its bottom edge.
@onready var content: VBoxContainer = %Content
@onready var lines_box: VBoxContainer = %Lines
@onready var _head: VBoxContainer = %Head

## The score's holder (an empty box around the number, nothing drawn), for a game that flies something into it.
var score_chip: PanelContainer:
	get:
		return _chip

## The portrait.
var icon: TextureRect:
	get:
		return badge.icon

var name_label: Label:
	get:
		return badge.name_label

var _turn: TurnState = TurnState.IDLE
var _pickable: bool = false
var _attention: bool = false
var _on_table: bool = false
var _score_on_left: bool = false
var _name_size: int = 0   # 0: follow the portrait
var _hand_headroom: float = 0.0
var _portrait_hidden: bool = false
var _hand_shown: bool = true
var _lines: Array[Label] = []
var _chip: PanelContainer
var _emblem: RankEmblem
var _turn_tween: Tween
var _flash_tween: Tween
var _flash_material: ShaderMaterial
var _glide: Tween


func _ready() -> void:
	badge.move_child(badge.name_label, 0)   # the name sits above the portrait
	badge.add_theme_constant_override("separation", NAME_GAP)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.icon.resized.connect(_on_icon_resized)
	badge.icon.gui_input.connect(_on_click)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_emblem = RankEmblem.attach(badge.icon)   # over the portrait, so it lifts and fades with it
	_build_score_chip()
	_head.sort_children.connect(_place_score)
	_style_name()
	_style_score()
	_refresh_content()
	lines_box.visible = not _lines.is_empty()
	_apply_turn(false)
	_apply_size()


## Puts a player in the panel.
func show_player(player_id: int, display_name: String, avatar: Texture2D) -> void:
	seat = player_id
	badge.set_player(player_id, display_name, avatar)


# --- Size and look ----------------------------------------------------------------------------------------------


## The portrait's size in pixels. The name, the hand overlap and every mark follow it.
func set_icon_size(pixels: float) -> void:
	icon_size = pixels
	_apply_size()


## A fixed name size instead of the one that follows the portrait (0 goes back to following it).
func set_name_size(pixels: int) -> void:
	_name_size = pixels
	_apply_size()


## Light name with a dark outline, for a panel standing on a dark table (Middle Race's stage).
func set_on_table(on: bool) -> void:
	_on_table = on
	_style_name()
	_style_score()


## Mirrors the score onto the portrait's bottom-LEFT corner (ScoreStyle's mirrored layout): for the right-hand
## player of a 1v1, so both scores face the middle. More digits then grow to the right, over the portrait.
func set_score_on_left(on: bool) -> void:
	_score_on_left = on
	_place_score()


# --- Rank emblem ----------------------------------------------------------------------------------------------


## Lays a rank emblem (RankBadge.Kind: GOLD, SILVER, BRONZE, SKULL; NONE removes it) faintly over the portrait.
## It fades in (`fade` false: it just appears) and then stays still. Any number of panels may show the same one
## (two players tied for first both wear gold; every eliminated player can wear the skull).
func set_rank_badge(kind: int, fade: bool = true) -> void:
	if _emblem != null:
		_emblem.show_kind(kind, fade)


## The rank emblem on show (RankBadge.Kind).
func rank_badge() -> int:
	return _emblem.kind if _emblem != null and _emblem.visible else RankBadge.Kind.NONE


# --- The hand ---------------------------------------------------------------------------------------------------


## Puts a game's hand (or whatever it shows of the player: cards, tiles, a cube and a coin) under the portrait,
## centred and overlapping the portrait's bottom edge.
func add_hand(control: Control) -> void:
	control.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(control)
	_refresh_content()


## Same as `add_hand` (several controls stack in order).
func add_content(control: Control) -> void:
	add_hand(control)


## Lifts the score `pixels` above its usual place on the portrait's corner. For a game whose hand covers the bottom
## of the portrait enough to hide the number (Cutline's two rows of cards); every other game leaves it at 0.
func set_score_raise(pixels: float) -> void:
	if _chip == null:
		return
	_chip.set_meta(&"score_raise", pixels)
	_place_score()


## The empty space a hand keeps above its cards so they can rise when hovered (LiftButton.headroom_for). The
## panel pulls the hand up by that much too, so the visible cards, not their head-room, meet the portrait.
func set_hand_headroom(pixels: float) -> void:
	_hand_headroom = pixels
	_apply_size()


func set_hand_visible(value: bool) -> void:
	_hand_shown = value
	_refresh_content()


## An empty hand slot is hidden, so its (negative) spacing doesn't pull the lines up over the portrait.
func _refresh_content() -> void:
	content.visible = _hand_shown and content.get_child_count() > 0


# --- Turn -------------------------------------------------------------------------------------------------------


## ACTIVE (lifted, full colour) or WAITING (faded). For "nobody's turn" use `set_idle()`.
func set_active(active: bool, animate: bool = true) -> void:
	set_turn_state(TurnState.ACTIVE if active else TurnState.WAITING, animate)


## Nobody's turn: full colour, normal size.
func set_idle(animate: bool = true) -> void:
	set_turn_state(TurnState.IDLE, animate)


func set_turn_state(state: TurnState, animate: bool = true) -> void:
	if state == _turn and is_node_ready():
		return
	_turn = state
	if is_node_ready():
		_apply_turn(animate)


func turn_state() -> TurnState:
	return _turn


func is_active() -> bool:
	return _turn == TurnState.ACTIVE


## True while the portrait and name are drawn faded.
func is_faded() -> bool:
	return _turn == TurnState.WAITING and not _pickable and not _attention


# --- Picking ----------------------------------------------------------------------------------------------------


## Marks this player as clickable: the portrait pulses slowly white, and a click on the portrait (or anywhere on the
## panel outside the hand) emits `chosen`.
func set_pickable(on: bool) -> void:
	if on == _pickable:
		return
	_pickable = on
	var filter := Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	var cursor := Control.CURSOR_POINTING_HAND if on else Control.CURSOR_ARROW
	for control: Control in [self, badge.icon]:
		control.mouse_filter = filter
		control.mouse_default_cursor_shape = cursor
	_refresh_flash()
	_apply_turn(true)


func is_pickable() -> bool:
	return _pickable


## The same slow pulse without the click: "pick a card from this player's hand".
func set_attention(on: bool) -> void:
	if on == _attention:
		return
	_attention = on
	_refresh_flash()
	_apply_turn(true)


func has_attention() -> bool:
	return _attention


func _gui_input(event: InputEvent) -> void:
	_on_click(event)


func _on_click(event: InputEvent) -> void:
	if _pickable and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		chosen.emit(seat)
		accept_event()


# --- Score ------------------------------------------------------------------------------------------------------


func set_score(value: int) -> void:
	score_label.text = str(value)
	_chip.visible = true
	_place_score()


## The score now on show (0 before the first `set_score`).
func shown_score() -> int:
	return int(score_label.text)


func hide_score() -> void:
	_chip.visible = false


## The score swells and settles (see Motion.pop).
func pop_score() -> void:
	Motion.pop(_chip)


# --- Lines ------------------------------------------------------------------------------------------------------


## Line `index` (0 is the first line under the hand) shows `text` in `color`. A line is made the first time it is
## set and then keeps its height even when empty, so a panel never changes size from one moment to the next.
func set_line(index: int, text: String, color: Color = MUTED) -> void:
	while _lines.size() <= index:
		_lines.append(_make_line())
	lines_box.visible = true
	var label := _lines[index]
	label.text = text
	label.add_theme_color_override("font_color", color)


func line(index: int) -> Label:
	return _lines[index] if index >= 0 and index < _lines.size() else null


func line_count() -> int:
	return _lines.size()


func pop_line(index: int) -> void:
	if line(index) != null:
		Motion.pop(line(index))


# --- Marks on the portrait --------------------------------------------------------------------------------------


## Puts a game's mark (a token, a padlock) on the portrait. It moves, lifts and fades with the portrait; place it in
## `_layout_marks`, which runs whenever the portrait changes size.
func add_mark(control: Control) -> void:
	badge.icon.add_child(control)


## Hides the portrait, name, score and marks but keeps their space (a flying copy is standing in for them).
func set_portrait_hidden(hidden: bool) -> void:
	_portrait_hidden = hidden
	var alpha := 0.0 if hidden else 1.0
	badge.icon.self_modulate.a = alpha
	badge.name_label.self_modulate.a = alpha
	for child in badge.icon.get_children():
		if child == _emblem:
			_emblem.self_modulate.a = alpha   # its own modulate is its faintness (and its fade in)
		else:
			(child as CanvasItem).modulate.a = alpha


func is_portrait_hidden() -> bool:
	return _portrait_hidden


## Subclasses place their own marks here (called whenever the portrait changes size).
func _layout_marks() -> void:
	pass


# --- Movement ---------------------------------------------------------------------------------------------------
# A panel owns its movement (see ARCHITECTURE.md, "Animation"): a screen or the strip says where, never how.


## Glides the whole panel (portrait, name, hand) from where it is now (position and scale) to `target` at normal
## scale, with the project's character glide (Motion.glide). A new glide replaces one in progress. `on_done` runs
## when it arrives.
func glide_to(target: Vector2, on_done: Callable = Callable()) -> void:
	stop_gliding()
	var start_position := position
	var start_scale := scale
	_glide = Motion.glide(self, func(progress: float) -> void:
		position = start_position.lerp(target, progress)
		scale = start_scale.lerp(Vector2.ONE, progress))
	_glide.finished.connect(func() -> void:
		_glide = null
		if on_done.is_valid():
			on_done.call())


## The panel has just been put somewhere new (its container moved it): it goes back to `old_position` and glides
## to where it is now, so a reorder is seen as movement rather than a jump.
func glide_from(old_position: Vector2, on_done: Callable = Callable()) -> void:
	var target := position
	if old_position.is_equal_approx(target):
		return
	position = old_position
	glide_to(target, on_done)


## Puts the panel at `target` at once, cancelling any glide.
func snap_to(target: Vector2) -> void:
	stop_gliding()
	position = target
	scale = Vector2.ONE


func stop_gliding() -> void:
	if _glide != null:
		_glide.kill()
		_glide = null


func is_gliding() -> bool:
	return _glide != null


# --- Drawing ----------------------------------------------------------------------------------------------------


func _apply_size() -> void:
	if not is_node_ready():
		return
	badge.set_icon_size(icon_size)
	var font := _name_size if _name_size > 0 else clampi(roundi(icon_size * NAME_RATIO), NAME_MIN, NAME_MAX)
	badge.name_label.add_theme_font_size_override("font_size", font)
	# Pull the hand up against the portrait: cancel its lift head-room, then tuck the cards' top edge over the
	# portrait's bottom (later children draw on top).
	_head.add_theme_constant_override("separation", -int(_hand_headroom + roundf(icon_size * HAND_OVERLAP)))
	_style_score()
	_layout_marks()


func _apply_turn(animate: bool) -> void:
	if not is_node_ready():
		return
	var target_scale := Vector2.ONE * (ACTIVE_LIFT if _turn == TurnState.ACTIVE else 1.0)
	var target_tint := WAITING_TINT if is_faded() else FULL_TINT
	_on_icon_resized()
	Motion.stop(_turn_tween)
	_turn_tween = null
	if not animate:
		badge.icon.scale = target_scale
		badge.modulate = target_tint
		return
	_turn_tween = Motion.tween(self).set_parallel(true)
	_turn_tween.tween_property(badge.icon, "scale", target_scale, LIFT_TIME)
	_turn_tween.tween_property(badge, "modulate", target_tint, LIFT_TIME)


func _refresh_flash() -> void:
	var on := _pickable or _attention
	if on == (_flash_tween != null):
		return
	if _flash_tween != null:
		_flash_tween.kill()
		_flash_tween = null
	if not on:
		badge.icon.material = null
		return
	if _flash_material == null:
		_flash_material = Fx.flash_material()
	badge.icon.material = _flash_material
	_flash_tween = Motion.pulse(self, _flash_material, FLASH_PEAK, FLASH_HALF_PERIOD)


func _style_name() -> void:
	if not is_node_ready():
		return
	badge.name_label.add_theme_color_override("font_color", TABLE_TEXT if _on_table else PARCHMENT_TEXT)
	badge.name_label.add_theme_color_override("font_outline_color", TABLE_OUTLINE if _on_table else PARCHMENT_OUTLINE)


func _on_icon_resized() -> void:
	badge.icon.pivot_offset = badge.icon.size / 2.0


func _make_line() -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", LINE_SIZE)
	label.add_theme_color_override("font_outline_color", PARCHMENT_OUTLINE)
	label.add_theme_constant_override("outline_size", 4)
	lines_box.add_child(label)
	return label


## The score sits on the portrait's bottom-right corner, a child of the portrait so it lifts and fades with it.
func _build_score_chip() -> void:
	_chip = ScoreStyle.make_holder(icon_size, _on_table)
	_chip.name = "ScoreChip"
	_chip.z_index = 1   # over the rank emblem
	_chip.visible = false
	score_label = ScoreStyle.number_label(_chip)
	badge.icon.add_child(_chip)


## The one score look (ScoreStyle), sized to the portrait.
func _style_score() -> void:
	if _chip == null:
		return
	ScoreStyle.style_label(score_label, icon_size, _on_table)
	_place_score()


## The number sits on the portrait's bottom edge, hand or no hand (a hand tucked over the portrait covers a little
## of it, which is fine). The portrait stays centred in the panel whatever the score; the score hangs off it.
func _place_score() -> void:
	if _chip == null:
		return
	ScoreStyle.place(_chip, icon_size, _score_on_left)
