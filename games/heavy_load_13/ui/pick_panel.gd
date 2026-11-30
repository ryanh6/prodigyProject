class_name HeavyLoadPickPanel
extends VBoxContainer
## The picking controls: seven cubes, the chips and Lock in, stacked to fit the narrow turn column.
## The chips are laid out as a 2 x 3 block, one column per colour with its two chips one above the
## other, and the rainbow chip on its own at the end. Shows what the screen passes in and emits
## intent (`card_chosen`, `coin_chosen`, `lock_requested`); it never changes the game. Choosing
## the cube or chip that is already chosen puts it back (`card_chosen(-1)`, `coin_chosen("")`).

signal card_chosen(number: int)
signal coin_chosen(kind: String)
signal lock_requested

const CUBE_SCENE: PackedScene = preload("res://games/heavy_load_13/scenes/cube_button.tscn")
const COIN_SCENE: PackedScene = preload("res://games/heavy_load_13/scenes/coin_view.tscn")

## Chip height here, the space between chips, and the space between the colours and the rainbow chip.
const CHIP_HEIGHT := 46.0
const CHIP_GAP := 6
const RAINBOW_GAP := 18

@onready var cubes_box: HFlowContainer = %Cubes
@onready var coins_box: HBoxContainer = %Coins
@onready var lock_button: Button = %LockButton

var cube_buttons: Array[HeavyLoadCubeButton] = []
## kind -> the chips of that kind, in slot order: a chip is "in the purse" while its slot is below
## the number of chips the player has left, so spent chips are always the last slots.
var coin_views: Dictionary = {}
var chip_grid: GridContainer

var _clicked_slot: Dictionary = {}   # kind -> the slot the player last clicked (that chip wears the highlight)


func _ready() -> void:
	HeavyLoadStyle.paint_button(lock_button, Color("#2f8f4a"))
	lock_button.pressed.connect(lock_requested.emit)
	for number in HeavyLoad13Game.CARD_COUNT:
		var cube := CUBE_SCENE.instantiate() as HeavyLoadCubeButton
		cubes_box.add_child(cube)
		cube.show_number(number)
		cube.cube_pressed.connect(_on_cube_pressed)
		cube_buttons.append(cube)
	var colours: Array[String] = []
	for kind in HeavyLoad13Game.COIN_KINDS:
		if kind != HeavyLoad13Game.RAINBOW:
			colours.append(kind)
	# The colours: one column each, two chips tall (grid rows run across, so slot 0 is the top row).
	chip_grid = GridContainer.new()
	chip_grid.columns = colours.size()
	chip_grid.add_theme_constant_override("h_separation", CHIP_GAP)
	chip_grid.add_theme_constant_override("v_separation", CHIP_GAP)
	coins_box.add_child(chip_grid)
	for slot in HeavyLoad13Game.COINS_PER_KIND:
		for kind in colours:
			_add_chip(chip_grid, kind, slot)
	# The rainbow chip stands alone at the end, centred beside the block.
	var rainbow_holder := VBoxContainer.new()
	rainbow_holder.alignment = BoxContainer.ALIGNMENT_CENTER
	coins_box.add_child(rainbow_holder)
	for slot in HeavyLoad13Game.RAINBOW_COINS:
		_add_chip(rainbow_holder, HeavyLoad13Game.RAINBOW, slot)
	coins_box.add_theme_constant_override("separation", RAINBOW_GAP)


func _add_chip(parent: Control, kind: String, slot: int) -> void:
	var chip := COIN_SCENE.instantiate() as HeavyLoadCoin
	chip.coin_size = CHIP_HEIGHT
	chip.clickable = true
	chip.kind = kind
	parent.add_child(chip)
	chip.pressed.connect(_on_chip_pressed.bind(kind, slot))
	if not coin_views.has(kind):
		coin_views[kind] = []
	coin_views[kind].append(chip)


func _on_cube_pressed(number: int) -> void:
	card_chosen.emit(-1 if cube_buttons[number].selected else number)


func _on_chip_pressed(kind: String, slot: int) -> void:
	_clicked_slot[kind] = slot
	var chips: Array = coin_views[kind]
	coin_chosen.emit("" if chips[slot].selected else kind)


## `player` supplies the cubes and chips still held; `card` and `coin` are the current choice
## (-1 / "" for none).
func show_choices(player: HeavyLoadPlayer, card: int, coin: String) -> void:
	for number in cube_buttons.size():
		cube_buttons[number].set_spent(not player.has_card(number))
		cube_buttons[number].set_selected(card == number)
	for kind in HeavyLoad13Game.COIN_KINDS:
		var left := player.coin_count(kind)
		var chips: Array = coin_views[kind]
		var marked := mini(int(_clicked_slot.get(kind, 0)), maxi(left - 1, 0))
		for slot in chips.size():
			chips[slot].enabled = slot < left
			chips[slot].selected = coin == kind and slot == marked
	lock_button.disabled = card < 0 or coin == ""
