class_name HeavyLoadPlayerPanel
extends PlayerPanel
## One seat on the roster: the shared PlayerPanel (name above the portrait, score on its bottom-right
## corner) with the player's cube and coin tucked under the portrait as their "hand", and the starting token on
## the portrait's top-left corner. The screen decides what may be shown (secrets) and passes it in: `cube` is a
## weight, NO_CUBE for none or HIDDEN_CUBE for a face-down locked pick; an empty `coin` hides the coin, and
## HIDDEN_COIN is the black chip that goes with a face-down cube.

const NO_CUBE := -1
const HIDDEN_CUBE := -2
const HIDDEN_COIN := HeavyLoadCoin.HIDDEN

## Same portrait size as the Middle Race roster.
const ICON_SIZE := 82.0
const SLOT_WIDTH := 150.0
const CUBE_HEIGHT := 38.0
const COIN_SIZE := 40.0   # the chip's height
const LOOT_HEIGHT := 40.0

@onready var loot: HBoxContainer = $Head/Content/Loot
@onready var cube_view: HeavyLoadCube = $Head/Content/Loot/Cube
@onready var coin_view: HeavyLoadCoin = $Head/Content/Loot/Coin
var token_mark: Label

## The score's holder (PlayerPanel.score_chip), where taken cubes fly to.
var score_box: PanelContainer:
	get:
		return score_chip


func _ready() -> void:
	token_mark = Label.new()
	token_mark.text = "TOKEN"
	token_mark.visible = false
	token_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	token_mark.add_theme_color_override("font_color", Color(0.42, 0.227, 0, 1))
	token_mark.add_theme_font_size_override("font_size", 10)
	token_mark.add_theme_stylebox_override("normal", HeavyLoadStyle.flat(HeavyLoadStyle.GOLD, Color("#b8620a"), 2, 6, 2))
	super()
	add_mark(token_mark)
	custom_minimum_size = Vector2(SLOT_WIDTH, 0)
	set_score(0)
	set_icon_size(ICON_SIZE)
	loot.custom_minimum_size = Vector2(0, LOOT_HEIGHT)
	cube_view.custom_minimum_size = HeavyLoadCube.size_for_height(CUBE_HEIGHT)
	cube_view.size = cube_view.custom_minimum_size
	coin_view.coin_size = COIN_SIZE
	coin_view.size = HeavyLoadCoin.size_for_height(COIN_SIZE)


func _layout_marks() -> void:
	if token_mark != null:
		token_mark.position = Vector2(-10, 0)


## True while this player's icon is up in the turn column: the portrait, name, score box and token
## all go with it, leaving only an empty place (so nothing shifts).
func set_icon_lifted(lifted: bool) -> void:
	set_portrait_hidden(lifted)


## True while this player's cube or coin (`part` is "cube" or "coin") is up in the turn column. Its
## place stays reserved, so nothing in the roster shifts.
func set_loot_lifted(part: String, lifted: bool) -> void:
	(cube_view if part == "cube" else coin_view).modulate.a = 0.0 if lifted else 1.0


func show_status(score: int, _status: String, cube: int, coin: String, has_token: bool, _active: bool, _dimmed: bool) -> void:
	set_score(score)
	cube_view.visible = cube != NO_CUBE
	if cube != NO_CUBE:
		var weight := HeavyLoadCube.HIDDEN if cube == HIDDEN_CUBE else cube
		cube_view.show_cube(weight, Color.TRANSPARENT)
	coin_view.visible = coin != ""
	if coin != "":
		coin_view.kind = coin
	token_mark.visible = has_token
