class_name TitleScreen
extends Control
## The game picker: a scrolling grid of games (with a picture each), a search box and a players
## filter. Clicking a game opens its lobby; a room code typed in the corner joins a friend's room.
## Built to stay usable with a hundred games.

## A game was clicked: open its lobby.
signal game_chosen(descriptor: GameDescriptor)
## A room code was entered (cleaned up, but not checked).
signal request_join_room(code: String)
## The same, to watch the room instead of playing in it.
signal request_watch_room(code: String)
## The History button: show the matches saved on this device.
signal request_open_history

const CARD_SCENE: PackedScene = preload("res://scenes/core/game_card.tscn")

## The game highlighted in the grid (the one played last), or null.
var selected: GameDescriptor
var _games: Array[GameDescriptor] = []
var _cards: Dictionary = {}   # game id -> GameCard
var _group := ButtonGroup.new()

@onready var search_edit: LineEdit = %SearchEdit
@onready var players_filter: OptionButton = %PlayersFilter
@onready var join_edit: LineEdit = %JoinEdit
@onready var join_button: Button = %JoinButton
@onready var watch_button: Button = %WatchButton
@onready var history_button: Button = %HistoryButton
@onready var quit_button: Button = %QuitButton
@onready var scroll: ScrollContainer = %Scroll
@onready var grid: HFlowContainer = %Grid
@onready var empty_label: Label = %EmptyLabel
@onready var message_label: Label = %MessageLabel


func _ready() -> void:
	quit_button.pressed.connect(get_tree().quit)
	quit_button.visible = not OS.has_feature("web")
	join_edit.get_parent().visible = RoomService.online_enabled()   # the room-code box (Join / Watch)
	join_button.pressed.connect(_join)
	watch_button.pressed.connect(_join.bind(true))
	history_button.pressed.connect(request_open_history.emit)
	join_edit.text_submitted.connect(func(_text: String) -> void: _join())
	join_edit.text_changed.connect(_tidy_code)
	search_edit.text_changed.connect(func(_text: String) -> void: _apply_filter())
	players_filter.item_selected.connect(func(_index: int) -> void: _apply_filter())
	message_label.visible = false


## Fills the picker. `selected_id` is highlighted (without opening it).
func setup(games: Array[GameDescriptor], selected_id: StringName = &"") -> void:
	_games = games
	selected = null
	for card in _cards.values():
		grid.remove_child(card)
		card.queue_free()
	_cards.clear()

	for descriptor in games:
		var card := CARD_SCENE.instantiate() as GameCard
		grid.add_child(card)
		card.setup(descriptor, _group)
		card.pressed.connect(_choose.bind(descriptor))
		_cards[descriptor.id] = card

	_build_players_filter()
	search_edit.text = ""
	_apply_filter()
	select_game(selected_id)


## Highlights a game in the picker (scrolling to it) without opening it.
func select_game(game_id: StringName) -> void:
	var descriptor := _find(game_id)
	if descriptor == null:
		return
	selected = descriptor
	var card: GameCard = _cards[descriptor.id]
	card.set_pressed_no_signal(true)
	if card.is_visible_in_tree():
		scroll.ensure_control_visible.call_deferred(card)


func card_for(game_id: StringName) -> GameCard:
	return _cards.get(game_id)


## The games the search and filter currently show, in order.
func visible_game_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for descriptor in _games:
		if _cards[descriptor.id].visible:
			ids.append(descriptor.id)
	return ids


func show_message(text: String) -> void:
	message_label.text = text
	message_label.visible = text != ""


# --- Internals --------------------------------------------------------------------------

func _find(game_id: StringName) -> GameDescriptor:
	for descriptor in _games:
		if descriptor.id == game_id:
			return descriptor
	return null


func _choose(descriptor: GameDescriptor) -> void:
	selected = descriptor
	show_message("")
	game_chosen.emit(descriptor)


func _join(as_spectator: bool = false) -> void:
	var code := RoomService.clean_code(join_edit.text)
	if code == "":
		show_message("Type the room code your friend gave you.")
		join_edit.grab_focus()
		return
	show_message("")
	if as_spectator:
		request_watch_room.emit(code)
	else:
		request_join_room.emit(code)


## Codes are shown in capitals however they are typed.
func _tidy_code(text: String) -> void:
	var upper := text.to_upper()
	if upper != text:
		var caret := join_edit.caret_column
		join_edit.text = upper
		join_edit.caret_column = caret


func _build_players_filter() -> void:
	players_filter.clear()
	players_filter.add_item("Any number of players", 0)
	var lowest := 99
	var highest := 0
	for descriptor in _games:
		lowest = mini(lowest, descriptor.min_players)
		highest = maxi(highest, descriptor.max_players)
	for count in range(lowest, highest + 1):
		var offered := false
		for descriptor in _games:
			offered = offered or descriptor.supports_player_count(count)
		if offered:
			players_filter.add_item("%d player%s" % [count, "" if count == 1 else "s"], count)
	players_filter.select(0)
	players_filter.visible = players_filter.item_count > 2   # nothing to filter by if every game has the same count


func _apply_filter() -> void:
	var query := search_edit.text
	var players := players_filter.get_selected_id()
	var shown := 0
	for descriptor in _games:
		var matches := descriptor.matches_search(query) and (players == 0 or descriptor.supports_player_count(players))
		_cards[descriptor.id].visible = matches
		shown += 1 if matches else 0
	empty_label.visible = shown == 0 and not _games.is_empty()
