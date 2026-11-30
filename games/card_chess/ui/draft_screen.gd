class_name DraftScreen
extends SlideOverlay
## The start-of-round card pick. Cards come from CardLibrary, so a new card
## shows up here automatically. The chooser picks cards for themselves, then
## for their opponent. Everyone else just sees a "waiting" message.

signal draft_completed(own_cards: Array, opponent_cards: Array)

const CARD_SCENE: PackedScene = preload("res://games/card_chess/scenes/card_view.tscn")

var _card_views: Dictionary = {}   # card id -> CardView
var _prompts: Array[String] = []
var _step: int = 0                 # 0 = picking own cards, 1 = picking opponent's
var _own: Array[StringName] = []
var _other: Array[StringName] = []
var _interactive: bool = true

@onready var instruction_label: Label = %Instructions
@onready var info_label: Label = %InfoLabel
@onready var selection_label: Label = %Selected
@onready var cards_box: HBoxContainer = %Cards
@onready var confirm_button: Button = %ConfirmButton
@onready var waiting_label: Label = %WaitingLabel


func _ready() -> void:
	for card_id in CardLibrary.all_ids():
		var view: CardView = CARD_SCENE.instantiate()
		view.set_card_height(170.0)
		cards_box.add_child(view)
		view.set_card(card_id)
		view.card_pressed.connect(_on_card_pressed)
		_card_views[card_id] = view
	confirm_button.pressed.connect(_on_confirm_pressed)


## prompts: [text for picking your own cards, text for picking the opponent's].
## interactive: false shows `waiting_text` instead of the picker.
## info_text explains the turn order (coin toss, who lost, ...) and shows for everyone.
func begin(prompts: Array[String], interactive: bool, waiting_text: String, info_text: String = "") -> void:
	info_label.text = info_text
	info_label.visible = info_text != ""
	_prompts = prompts
	_interactive = interactive
	_step = 0
	_own.clear()
	_other.clear()
	waiting_label.text = waiting_text
	_refresh()
	open()


func _current_selection() -> Array[StringName]:
	return _own if _step == 0 else _other


func _on_card_pressed(card_id: StringName) -> void:
	var selection := _current_selection()
	if selection.has(card_id):
		selection.erase(card_id)
	elif selection.size() < CardChessGame.HAND_SIZE:
		selection.append(card_id)
	_refresh()


func _on_confirm_pressed() -> void:
	if _step == 0:
		_step = 1
		_refresh()
	else:
		draft_completed.emit(_own.duplicate(), _other.duplicate())


func _refresh() -> void:
	instruction_label.visible = _interactive
	selection_label.visible = _interactive
	cards_box.visible = _interactive
	confirm_button.visible = _interactive
	waiting_label.visible = not _interactive
	if not _interactive:
		return

	var selection := _current_selection()
	instruction_label.text = _prompts[_step]
	confirm_button.text = "Continue" if _step == 0 else "Start Game"
	selection_label.text = "Selected: %d / %d" % [selection.size(), CardChessGame.HAND_SIZE]
	confirm_button.disabled = selection.size() != CardChessGame.HAND_SIZE

	for card_id in _card_views:
		var view: CardView = _card_views[card_id]
		# Cards already taken for the first hand aren't offered for the second.
		view.visible = _step == 0 or not _own.has(card_id)
		view.set_selected(selection.has(card_id))
