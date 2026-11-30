class_name HeavyLoadActionBar
extends PanelContainer
## The right-hand turn column (no box, no text): the icon of the player on turn, then what they can
## do. While picking that is their number cards, coins and Lock in; while placing it is Pass;
## between rounds it is the Next round button. It forwards its children's intent signals; the
## screen decides what is shown and what each intent does.

const LOOT_HEIGHT := 56.0

signal card_chosen(number: int)
signal coin_chosen(kind: String)
signal lock_requested
signal pass_requested
signal next_round_requested

@onready var turn_icon: TextureRect = %TurnIcon
@onready var turn_loot: HBoxContainer = %TurnLoot
@onready var turn_cube: HeavyLoadCube = %TurnCube
@onready var turn_coin: HeavyLoadCoin = %TurnCoin
@onready var pick_panel: HeavyLoadPickPanel = %PickPanel
@onready var place_panel: HeavyLoadPlacePanel = %PlacePanel
@onready var continue_button: Button = %ContinueButton

## Name, score box and token that stay with the turn icon.
var turn_tag: HeavyLoadIconTag


func _ready() -> void:
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())   # no box behind the turn column
	turn_tag = HeavyLoadIconTag.new()
	turn_icon.add_child(turn_tag)
	turn_loot.custom_minimum_size = Vector2(0, LOOT_HEIGHT)
	turn_cube.custom_minimum_size = HeavyLoadCube.size_for_height(LOOT_HEIGHT - 4.0)
	turn_cube.size = turn_cube.custom_minimum_size
	turn_coin.coin_size = LOOT_HEIGHT
	turn_coin.size = HeavyLoadCoin.size_for_height(LOOT_HEIGHT)
	turn_cube.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide_turn_loot("cube")
	hide_turn_loot("coin")
	HeavyLoadStyle.paint_button(continue_button, Color("#2f8f4a"))
	pick_panel.card_chosen.connect(card_chosen.emit)
	pick_panel.coin_chosen.connect(coin_chosen.emit)
	pick_panel.lock_requested.connect(lock_requested.emit)
	place_panel.pass_requested.connect(pass_requested.emit)
	continue_button.pressed.connect(next_round_requested.emit)


## The player on turn; null shows nothing. The icon's slot is always kept (only its opacity changes) so
## the controls under it never jump around while an icon flies in or out. The name, score and
## token ride along with the icon.
func show_turn(icon: Texture2D, display_name: String = "", score: int = 0, has_token: bool = false) -> void:
	turn_icon.texture = icon
	turn_icon.modulate.a = 1.0 if icon != null else 0.0
	turn_tag.set_info(display_name, score, has_token)


## Refreshes the name, score and token under the icon without touching the icon.
func update_turn_info(display_name: String, score: int, has_token: bool) -> void:
	turn_tag.set_info(display_name, score, has_token)


## Empties the slot (icon, name, score and token) while a flying copy is standing in for it.
func hide_turn() -> void:
	turn_icon.modulate.a = 0.0


## Which controls are up. At most one is true.
func show_rows(picking: bool, placing: bool, round_over: bool) -> void:
	pick_panel.visible = picking
	place_panel.visible = placing
	continue_button.visible = round_over


## Reserves the row under the icon for the placing player's cube and coin (the row keeps its place
## for the whole placing phase so nothing jumps between turns).
func show_loot_slot(on: bool) -> void:
	turn_loot.visible = on


## Puts the player's cube (`weight`) or coin (`kind`) in the turn column.
func show_turn_cube(weight: int) -> void:
	turn_cube.show_cube(weight, Color.TRANSPARENT)
	turn_cube.modulate.a = 1.0


func show_turn_coin(kind: String) -> void:
	turn_coin.kind = kind
	turn_coin.modulate.a = 1.0


## Empties one spot (`part` is "cube" or "coin") while a flying copy stands in for it.
func hide_turn_loot(part: String) -> void:
	(turn_cube if part == "cube" else turn_coin).modulate.a = 0.0
