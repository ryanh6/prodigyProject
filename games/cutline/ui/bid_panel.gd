class_name CutlineBidPanel
extends PanelContainer
## The secret bid for the right to set the placement order. A title, how many coins the bidder has, and a
## small stepper (-5, -, +, +5) with a "Place bid" button. It emits `bid_submitted(amount)` and nothing else;
## once a bid is in the screen calls show_waiting() and the stepper goes away. It only shows what it is told.

signal bid_submitted(amount: int)

@onready var title_label: Label = %Title
@onready var info_label: Label = %Info
@onready var controls: HBoxContainer = %Controls
@onready var amount_label: Label = %Amount
@onready var minus5_button: Button = %Minus5
@onready var minus1_button: Button = %Minus1
@onready var plus1_button: Button = %Plus1
@onready var plus5_button: Button = %Plus5
@onready var place_button: Button = %Place

var amount: int = 0
var _max: int = 0


func _ready() -> void:
	add_theme_stylebox_override("panel", CutlineStyle.flat(Color(1, 0.98, 0.94, 0.88), Color(CutlineStyle.INK, 0.45), 2, 12, 8))
	title_label.add_theme_color_override("font_color", CutlineStyle.INK)
	info_label.add_theme_color_override("font_color", CutlineStyle.MUTED)
	amount_label.add_theme_color_override("font_color", CutlineStyle.INK)
	minus5_button.pressed.connect(func() -> void: _step(-5))
	minus1_button.pressed.connect(func() -> void: _step(-1))
	plus1_button.pressed.connect(func() -> void: _step(1))
	plus5_button.pressed.connect(func() -> void: _step(5))
	place_button.pressed.connect(func() -> void: bid_submitted.emit(amount))


## Open the stepper for a bidder with `coins` to spend. `who` names them ("Your bid", "Player 3's bid").
func show_bidding(who: String, coins: int) -> void:
	_max = coins
	amount = clampi(amount, 0, _max)
	title_label.text = "%s for the placement order" % who
	info_label.text = "%d coins to spend. The highest bid decides the order and pays what it bid." % coins
	controls.visible = true
	_refresh()


## A bid is in: wait for the others.
func show_waiting(text: String) -> void:
	title_label.text = text
	info_label.text = "Everyone's bid is revealed together."
	controls.visible = false


## Back to zero for the next bidder (the shared device passes from one player to the next).
func reset() -> void:
	amount = 0
	_refresh()


func _step(change: int) -> void:
	amount = clampi(amount + change, 0, _max)
	_refresh()


func _refresh() -> void:
	amount_label.text = "%d coin%s" % [amount, "" if amount == 1 else "s"]
	minus5_button.disabled = amount <= 0
	minus1_button.disabled = amount <= 0
	plus1_button.disabled = amount >= _max
	plus5_button.disabled = amount >= _max
