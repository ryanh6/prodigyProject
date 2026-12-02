class_name LobbyScreen
extends Control
## A game's waiting room, opened by clicking the game. The game's name sits large in the middle with the ways to
## play stacked under it: "Play Local" (a game on this device), "Play vs Bot" (a solo game against bots, at the
## difficulty picked beside it), "Host Online Game" and "Join Game via Code" (which opens a code box right here).
##
## Along the bottom runs the player strip: everyone in the lobby, evenly spaced across the page. On your own it
## is just you, in the middle; as players or bots join a room the strip spreads out to fit them.
##
## "Host Online Game" opens a room: the host then sees a room code to give to friends. In a room every player,
## the host too, presses Ready; when everyone has, the host's Start button lights up and begins the match. The
## host can also Add Bot / Remove Bot to fill seats. A guest who joined with a code sees the same room from the
## other side: the code, the players, and a Leave button.
##
## Under this player's own portrait is an Edit button: it opens a box to pick a name and an animal (PlayerProfile).
## Names and animals someone else in the lobby has can't be picked (taken animals are greyed out). The pick is
## asked for with `request_profile`; Main saves it and, in a room, the host checks it and sends it to everyone, and
## the match starts with it (GameController.set_player_profiles).
##
## A game with a backdrop (GameDescriptor.backdrop_path) has its lobby drawn on it, covering the page; the title
## screen zooms into it when the game is clicked (ScreenManager.zoom_to_screen). The title and buttons then stand
## where the game says the picture leaves room for them (GameDescriptor.backdrop_content_x).

enum Mode {
	HOST,         ## hosting a room others can join with its code
	GUEST,        ## joined someone else's room
	LOCAL_ONLY,   ## the game has no online play
}

signal request_back
signal request_options
signal request_play_local
signal request_host
signal request_join_room(code: String)
signal request_start_now
signal request_ready(is_ready: bool)
signal request_retry
signal request_play_bot
signal request_bot_level(level_name: String)
signal request_add_bot
signal request_remove_bot
## This player picked a name and animal (a PlayerProfile Dictionary: {"name": "" for the default, "icon": -1 for
## the rolled animal}). It has been checked against everyone this lobby shows.
signal request_profile(profile: Dictionary)

const PANEL_SCENE: PackedScene = preload("res://scenes/core/player_panel.tscn")
const READY_COLOR := Color(0.55, 0.9, 0.55)
const NOT_READY_COLOR := Color(0.7, 0.7, 0.72)
## Room kept between the gold margin border (PageFrame) and the page's buttons.
const FRAME_PADDING := 12.0
## The title's size on the plain lobby, and the smaller size it takes while a room (and its code) is shown.
const TITLE_SIZE := 84
const ROOM_TITLE_SIZE := 52
## A game with title artwork (GameDescriptor.title_image_path) shows it this tall instead, and this tall in a room.
const TITLE_IMAGE_HEIGHT := 120.0
const ROOM_TITLE_IMAGE_HEIGHT := 72.0
## Portrait sizes along the strip: as big as MAX_ICON when there is room, never smaller than MIN_ICON.
const MAX_ICON := 104.0
const ROOM_MAX_ICON := 84.0
const MIN_ICON := 52.0
## The animal picker: how many animals to a row, and each one's size.
const PICKER_COLUMNS := 6
const PICKER_ICON := 64.0
const PICKED_COLOR := Color(0.95, 0.75, 0.3)
const PROBLEM_COLOR := Color(0.95, 0.6, 0.5)

var mode: Mode = Mode.HOST
var _connected: int = 1
var _target: int = 2
var _my_slot: int = 0
## Rolls the seats' icons from the room's seed, the same way the match will. Null until the seed is known.
var _look: MatchLook = null
## Who has pressed Ready, by seat (0 = host). Empty until the room says.
var _ready_flags: Array = []
var _host_can_start: bool = false
var _room_failed: bool = false
var _bots_supported: bool = false
## A room is showing: the host pressed "Host Online Game", or this device is a guest.
var _room_shown: bool = false
## How many of the joined seats are bots (always the last ones).
var _bots: int = 0
## Where the title and buttons are centred, as a fraction of the page's width (0.5: the middle).
var _content_x: float = 0.5
## Every seat's name and animal pick (PlayerProfile Dictionaries in seat order; may be shorter than the roster).
var _profiles: Array = []
## The name and animal picker (built in code, over the whole page), and its parts.
var profile_editor: Control
var profile_name_edit: LineEdit
var profile_message: Label
var profile_save_button: Button
var _icon_buttons: Array[Button] = []
## The animal chosen in the open picker (-1: keep the rolled one).
var _picked_icon: int = -1

@onready var backdrop: GameBackdrop = %Backdrop
@onready var back_button: Button = %BackButton
@onready var options_button: Button = %OptionsButton
@onready var title_label: Label = %TitleLabel
@onready var title_image: TextureRect = %TitleImage
@onready var code_panel: PanelContainer = %CodePanel
@onready var code_caption: Label = %CodeCaption
@onready var code_label: Label = %CodeLabel
@onready var room_status_label: Label = %RoomStatusLabel
@onready var copy_button: Button = %CopyButton
@onready var retry_button: Button = %RetryButton
@onready var play_local_button: Button = %PlayLocalButton
@onready var bot_row: HBoxContainer = %BotRow
@onready var play_bot_button: Button = %PlayBotButton
@onready var bot_level_option: OptionButton = %BotLevelOption
@onready var host_button: Button = %HostButton
@onready var join_button: Button = %JoinButton
@onready var join_row: HBoxContainer = %JoinRow
@onready var join_edit: LineEdit = %JoinEdit
@onready var join_go_button: Button = %JoinGoButton
@onready var join_message: Label = %JoinMessage
@onready var bot_room_row: HBoxContainer = %BotRoomRow
@onready var add_bot_button: Button = %AddBotButton
@onready var remove_bot_button: Button = %RemoveBotButton
@onready var center: VBoxContainer = %Center
@onready var center_lead: Control = %CenterLead
@onready var ready_row: HBoxContainer = %ReadyRow
@onready var start_now_button: Button = %StartNowButton
@onready var ready_button: Button = %ReadyButton
@onready var players_box: VBoxContainer = %PlayersBox
@onready var players_caption: Label = %PlayersCaption
@onready var players_row: HBoxContainer = %PlayersRow
@onready var page_margin: MarginContainer = $Margin


func _ready() -> void:
	back_button.pressed.connect(request_back.emit)
	options_button.pressed.connect(request_options.emit)
	play_local_button.pressed.connect(request_play_local.emit)
	play_bot_button.pressed.connect(request_play_bot.emit)
	host_button.pressed.connect(request_host.emit)
	join_button.toggled.connect(_show_join_box)
	join_go_button.pressed.connect(_join)
	join_edit.text_submitted.connect(func(_text: String) -> void: _join())
	join_edit.text_changed.connect(_tidy_code)
	add_bot_button.pressed.connect(request_add_bot.emit)
	remove_bot_button.pressed.connect(request_remove_bot.emit)
	start_now_button.pressed.connect(request_start_now.emit)
	ready_button.toggled.connect(func(pressed: bool) -> void:
		_update_ready_button(pressed)
		request_ready.emit(pressed))
	retry_button.pressed.connect(request_retry.emit)
	copy_button.pressed.connect(func() -> void:
		if code_label.text.length() == RoomService.CODE_LENGTH and not code_label.text.contains("-"):
			DisplayServer.clipboard_set(code_label.text))
	for label in BotBrain.LEVEL_LABELS:
		bot_level_option.add_item(label)
	bot_level_option.select(BotBrain.Level.MEDIUM)
	bot_level_option.item_selected.connect(func(index: int) -> void:
		request_bot_level.emit(BotBrain.LEVEL_NAMES[index]))
	players_row.resized.connect(_fit_players)
	center.minimum_size_changed.connect(_place_center)
	%CenterRow.resized.connect(_place_center)
	resized.connect(_fit_to_frame)
	_fit_to_frame()
	_build_profile_editor()
	_refresh_actions()


## Selects the difficulty shown in the picker (without announcing it).
func set_bot_level(level_name: String) -> void:
	if bot_level_option != null:
		bot_level_option.select(BotBrain.LEVEL_NAMES.find(level_name) if BotBrain.LEVEL_NAMES.has(level_name) else BotBrain.Level.MEDIUM)


## Fills the page for `game` and resets everything about the room.
func setup(game: GameDescriptor, new_mode: Mode) -> void:
	mode = new_mode
	title_label.text = game.title
	set_backdrop(game.load_backdrop(), game.backdrop_content_x)
	set_title_image(game.load_title_image())
	var guest := new_mode == Mode.GUEST
	_bots_supported = game.supports_bots()
	_bots = 0
	# The room (code and Ready / Start) only appears once the player has chosen to host, or joined one.
	_room_shown = guest
	options_button.visible = not guest
	back_button.text = "Leave" if guest else "Back"
	code_caption.text = "Joining room" if guest else "Room code"
	set_room_code("")
	_connected = 1
	_target = maxi(game.effective_default_players(), 2)
	_my_slot = -1 if guest else 0
	_look = null
	_profiles = []
	_ready_flags = []
	_host_can_start = false
	_room_failed = false
	_close_join_box()
	close_profile_editor()
	room_status_label.text = ""
	_rebuild_players()
	_refresh_actions()


## The picture the page is drawn on (a game's backdrop, covering the page), or null for the plain page.
## `content_x`: where the title and buttons stand on it, as a fraction of the page's width (the plain page always
## has them in the middle).
func set_backdrop(texture: Texture2D, content_x: float = 0.5) -> void:
	backdrop.texture = texture
	backdrop.visible = texture != null
	_content_x = content_x if texture != null else 0.5
	_place_center()


func backdrop_texture() -> Texture2D:
	return backdrop.texture


## The game's title as artwork, shown in place of the title text (which stays set, for anything that reads it).
## Null: the title in text.
func set_title_image(texture: Texture2D) -> void:
	title_image.texture = texture
	title_image.visible = texture != null
	title_label.visible = texture == null
	_refresh_actions()


## The player pressed "Host Online Game": show the room (code, Ready and Start) in place of the ways to play.
func show_hosting() -> void:
	if mode != Mode.HOST:
		return
	_room_shown = true
	_room_failed = false
	_close_join_box()
	set_room_code("")
	room_status_label.text = ""
	_rebuild_players()
	_refresh_actions()


## The page while a room code is being looked up (the game isn't known yet).
func show_joining(code: String) -> void:
	mode = Mode.GUEST
	title_label.text = "Joining room..."
	set_backdrop(null)   # the room's game isn't known yet
	set_title_image(null)
	_room_shown = true
	_bots_supported = false
	_connected = 0   # nobody to show until the room answers
	_my_slot = -1
	_look = null
	_profiles = []
	_ready_flags = []
	close_profile_editor()
	options_button.visible = false
	back_button.text = "Leave"
	code_caption.text = "Joining room"
	_close_join_box()
	set_room_code(code)
	room_status_label.text = "Looking for the room..."
	_rebuild_players()
	_refresh_actions()


## An empty code shows dashes ("not open yet").
func set_room_code(code: String) -> void:
	code_label.text = code if code != "" else "-".repeat(RoomService.CODE_LENGTH)
	copy_button.visible = code != ""
	retry_button.visible = false
	if code != "":
		room_status_label.text = "Friends join with this code." if mode == Mode.HOST \
			else "Waiting for the host to start..."


## A line under the code ("Opening room...", or why it couldn't open). `can_retry` offers the button.
func set_room_status(text: String, can_retry: bool = false) -> void:
	room_status_label.text = text
	retry_button.visible = can_retry
	copy_button.visible = false if can_retry else copy_button.visible
	_room_failed = can_retry
	_refresh_actions()


## A line under the code box, when a code couldn't be used (the room wasn't found, ...).
func show_join_message(text: String) -> void:
	if text != "" and not join_button.button_pressed:
		join_button.button_pressed = true   # opens the box, so the code can be fixed
	join_message.text = text
	join_message.visible = text != ""


## The room's seed: it decides which animal each seat gets, and the match uses the same one.
func set_match_seed(match_seed: int) -> void:
	_look = MatchLook.new(match_seed)
	_look.apply_choices(PlayerProfile.icon_choices(_profiles))
	_rebuild_players()


## Every seat's name and animal pick, in seat order (PlayerProfile Dictionaries; {} for a seat without one).
func set_profiles(profiles: Array) -> void:
	_profiles = []
	for profile in profiles:
		_profiles.append(PlayerProfile.tidy(profile))
	if _look != null:
		_look.apply_choices(PlayerProfile.icon_choices(_profiles))
	_rebuild_players()


## The name seat `seat` shows in this lobby.
func seat_name(seat: int) -> String:
	return PlayerProfile.shown_name(_profiles, seat, _is_bot_seat(seat))


func _is_bot_seat(seat: int) -> bool:
	return seat >= _connected - _bots


## Who is in the room and who is ready. `my_slot` is this device's seat (0 = host, -1 = not known
## yet); `ready_flags` is one bool per joined seat; `host_can_start` lights up the host's Start.
func set_roster(connected: int, target: int, my_slot: int, host_can_start: bool, ready_flags: Array = [], bots: int = 0) -> void:
	_bots = bots
	_connected = connected
	_target = maxi(target, connected)
	_my_slot = my_slot
	_ready_flags = ready_flags
	_host_can_start = host_can_start
	_rebuild_players()
	_refresh_actions()


## Which buttons show. Before a room: the four ways to play, stacked. In a room: Ready (beside the host's Start)
## and the host's Add Bot / Remove Bot; Back leaves the room.
func _refresh_actions() -> void:
	if not is_node_ready():
		return
	var guest := mode == Mode.GUEST
	var online := RoomService.online_enabled()
	code_panel.visible = _room_shown
	play_local_button.visible = not guest and not _room_shown
	bot_row.visible = _bots_supported and not guest and not _room_shown
	host_button.visible = mode == Mode.HOST and not _room_shown
	join_button.visible = online and not _room_shown
	if not join_button.visible:
		_close_join_box()

	var in_room := _room_shown and _my_slot >= 0 and not _room_failed
	ready_row.visible = in_room
	start_now_button.visible = in_room and mode == Mode.HOST
	start_now_button.disabled = not _host_can_start
	var mine := _is_ready(_my_slot)
	ready_button.set_pressed_no_signal(mine)
	_update_ready_button(mine)

	bot_room_row.visible = in_room and _bots_supported and mode == Mode.HOST
	add_bot_button.disabled = _connected >= _target
	remove_bot_button.disabled = _bots <= 0

	title_label.add_theme_font_size_override("font_size", ROOM_TITLE_SIZE if _room_shown else TITLE_SIZE)
	title_image.custom_minimum_size.y = ROOM_TITLE_IMAGE_HEIGHT if _room_shown else TITLE_IMAGE_HEIGHT
	center.add_theme_constant_override("separation", 16 if _room_shown else 26)
	players_caption.visible = _room_shown and _connected > 0


func _update_ready_button(pressed: bool) -> void:
	ready_button.text = "Cancel Ready" if pressed else "Ready"


func _is_ready(seat: int) -> bool:
	return seat >= 0 and seat < _ready_flags.size() and bool(_ready_flags[seat])


## Centres the title and buttons on `_content_x` of the page, keeping them wholly on it.
## Keeps the page inside the gold margin border (PageFrame), which is fitted to the window.
func _fit_to_frame() -> void:
	var inner := FrameLayout.inner_rect(size, FRAME_PADDING)
	page_margin.add_theme_constant_override("margin_left", roundi(inner.position.x))
	page_margin.add_theme_constant_override("margin_top", roundi(inner.position.y))
	page_margin.add_theme_constant_override("margin_right", roundi(size.x - inner.end.x))
	page_margin.add_theme_constant_override("margin_bottom", roundi(size.y - inner.end.y))


func _place_center() -> void:
	if not is_node_ready():
		return
	var row: Control = %CenterRow
	var width := center.get_combined_minimum_size().x
	var page_x := row.get_global_rect().position.x - get_global_rect().position.x
	var lead := clampf(_content_x * size.x - page_x - width / 2.0, 0.0, maxf(row.size.x - width, 0.0))
	if not is_equal_approx(center_lead.custom_minimum_size.x, lead):
		center_lead.custom_minimum_size.x = lead


# --- Join Game via Code -----------------------------------------------------------------------------------------

func _show_join_box(open: bool) -> void:
	join_row.visible = open
	join_message.visible = false
	if open:
		join_edit.grab_focus.call_deferred()


func _close_join_box() -> void:
	if join_button.button_pressed:
		join_button.set_pressed_no_signal(false)
	join_row.visible = false
	join_message.visible = false


func _join() -> void:
	var code := RoomService.clean_code(join_edit.text)
	if code == "":
		show_join_message("Type the room code your friend gave you.")
		join_edit.grab_focus()
		return
	join_message.visible = false
	request_join_room.emit(code)


## Codes are shown in capitals however they are typed.
func _tidy_code(text: String) -> void:
	var upper := text.to_upper()
	if upper != text:
		var caret := join_edit.caret_column
		join_edit.text = upper
		join_edit.caret_column = caret


# --- The player strip -------------------------------------------------------------------------------------------

## The strip along the bottom: one panel per player in the lobby, each in an equally wide cell, so a lone player
## stands in the middle and more players spread evenly across the page.
func _rebuild_players() -> void:
	if not is_node_ready():
		return
	players_caption.text = "Players: %d / %d" % [_connected, _target]
	for child in players_row.get_children():
		players_row.remove_child(child)
		child.queue_free()
	var in_room := _room_shown
	for seat in _connected:
		var cell := CenterContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		players_row.add_child(cell)
		var stack := VBoxContainer.new()
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_theme_constant_override("separation", 4)
		cell.add_child(stack)
		var panel := PANEL_SCENE.instantiate() as PlayerPanel
		stack.add_child(panel)
		var label := seat_name(seat)
		if seat == _my_slot:
			var edit := Button.new()
			edit.name = "EditProfileButton"
			edit.text = "Edit"
			edit.tooltip_text = "Change your name and animal"
			edit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			edit.add_theme_font_size_override("font_size", 14)
			edit.pressed.connect(open_profile_editor)
			stack.add_child(edit)
		if seat == _my_slot:
			label += " (you)"
		elif seat == 0 and mode == Mode.GUEST:
			label += " (host)"
		panel.show_player(seat, label, _seat_icon(seat))
		panel.set_on_table(true)
		if in_room:
			var seat_ready := _is_ready(seat)
			panel.set_line(0, "Ready" if seat_ready else "Not ready", READY_COLOR if seat_ready else NOT_READY_COLOR)
			var line := panel.line(0)
			line.add_theme_font_size_override("font_size", 16)
			line.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0))
	_fit_players()
	_refresh_profile_editor()


## Portrait and name sizes follow the room each player's cell has.
func _fit_players() -> void:
	var count := players_row.get_child_count()
	if count == 0:
		return
	var width := players_row.size.x if players_row.size.x > 0.0 else size.x - 56.0
	var per_seat := maxf(width, 300.0) / count
	var biggest := ROOM_MAX_ICON if _room_shown else MAX_ICON
	var icon := clampf(per_seat - 40.0, MIN_ICON, biggest)
	for cell in players_row.get_children():
		var panel := _panel_in(cell)
		if panel == null:
			continue
		panel.set_icon_size(icon)
		panel.set_name_size(15 if per_seat < 130.0 else 19)


## A joined seat's animal once the room's seed is known; before that (and when playing alone) a disc in the
## seat's colour.
func _seat_icon(seat: int) -> Texture2D:
	if _look != null:
		return _look.icon(seat)
	return PlayerInfo.disc(PlayerInfo.color(seat))


## The player panel in one of the strip's cells (it sits in a stack with the Edit button under it).
func _panel_in(cell: Node) -> PlayerPanel:
	if cell.get_child_count() == 0:
		return null
	var stack := cell.get_child(0)
	if stack is PlayerPanel:
		return stack as PlayerPanel
	return stack.get_child(0) as PlayerPanel if stack.get_child_count() > 0 else null


# --- The name and animal picker ---------------------------------------------------------------------------------

## The Edit button under this player's portrait was pressed.
func open_profile_editor() -> void:
	if _my_slot < 0 or profile_editor == null:
		return
	var mine: Dictionary = _profiles[_my_slot] if _my_slot < _profiles.size() else {}
	profile_name_edit.text = str(mine.get("name", ""))
	profile_name_edit.placeholder_text = PlayerInfo.default_name(_my_slot)
	_picked_icon = int(mine.get("icon", -1))
	profile_message.visible = false
	profile_editor.visible = true
	_refresh_profile_editor()
	profile_name_edit.grab_focus.call_deferred()


func close_profile_editor() -> void:
	if profile_editor != null:
		profile_editor.visible = false


func is_profile_editor_open() -> bool:
	return profile_editor != null and profile_editor.visible


## The host turned a pick down (someone got there first): the picker opens again saying why.
func show_profile_problem(reason: String) -> void:
	if not is_profile_editor_open():
		open_profile_editor()
	_say_profile_problem(reason)


func _say_profile_problem(reason: String) -> void:
	profile_message.text = reason
	profile_message.visible = reason != ""


## Save: checked here against everyone the lobby shows, then asked for (the host checks again).
func _save_profile() -> void:
	if _my_slot < 0:
		close_profile_editor()
		return
	var wanted := PlayerProfile.normalized({"name": profile_name_edit.text, "icon": _picked_icon}, _my_slot)
	var reason := PlayerProfile.problem(wanted, _my_slot, _profiles, _connected, _bots, _look)
	if reason != "":
		_say_profile_problem(reason)
		return
	close_profile_editor()
	request_profile.emit(wanted)


## Which animals can be picked, and which one is: anyone else's animal is greyed out (the room changes while the
## picker is open, so this runs whenever the strip is redrawn).
func _refresh_profile_editor() -> void:
	if not is_profile_editor_open():
		return
	if _my_slot < 0 or _my_slot >= _connected:
		close_profile_editor()   # left the room, or the seat isn't known any more
		return
	var shown := _picked_icon if _picked_icon >= 0 else (_look.icon_index(_my_slot) if _look != null else -1)
	for index in _icon_buttons.size():
		var button := _icon_buttons[index]
		var holder := -1
		if _look != null:
			for seat in _connected:
				if seat != _my_slot and _look.icon_index(seat) == index:
					holder = seat
		button.disabled = holder >= 0
		button.modulate.a = 0.28 if holder >= 0 else 1.0
		button.tooltip_text = "%s has this one" % seat_name(holder) if holder >= 0 else ""
		button.set_pressed_no_signal(index == shown and holder < 0)
		button.mouse_default_cursor_shape = Control.CURSOR_ARROW if holder >= 0 else Control.CURSOR_POINTING_HAND


func _pick_icon(index: int) -> void:
	_picked_icon = index
	profile_message.visible = false
	_refresh_profile_editor()


## The picker: a dimmed page with a box in the middle holding the name, the animals and Save / Cancel.
func _build_profile_editor() -> void:
	profile_editor = Control.new()
	profile_editor.name = "ProfileEditor"
	profile_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	profile_editor.mouse_filter = Control.MOUSE_FILTER_STOP   # nothing behind it can be clicked while it is open
	profile_editor.visible = false
	add_child(profile_editor)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_editor.add_child(dim)

	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_editor.add_child(middle)

	var box := PanelContainer.new()
	var box_style := StyleBoxFlat.new()
	box_style.bg_color = Color(0.1, 0.1, 0.13, 0.97)
	box_style.set_corner_radius_all(14)
	box_style.set_border_width_all(2)
	box_style.border_color = Color(1, 1, 1, 0.15)
	box_style.set_content_margin_all(24)
	box.add_theme_stylebox_override("panel", box_style)
	middle.add_child(box)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	box.add_child(column)

	var heading := Label.new()
	heading.text = "Your name and animal"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 26)
	column.add_child(heading)

	column.add_child(_caption("Name"))
	profile_name_edit = LineEdit.new()
	profile_name_edit.name = "ProfileNameEdit"
	profile_name_edit.max_length = PlayerProfile.NAME_MAX
	profile_name_edit.text_submitted.connect(func(_text: String) -> void: _save_profile())
	profile_name_edit.text_changed.connect(func(_text: String) -> void: profile_message.visible = false)
	column.add_child(profile_name_edit)

	column.add_child(_caption("Animal"))
	var grid := GridContainer.new()
	grid.columns = PICKER_COLUMNS
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	column.add_child(grid)
	var group := ButtonGroup.new()
	_icon_buttons.clear()
	for index in PlayerInfo.ICON_PATHS.size():
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.icon = PlayerInfo.icon_at(index)
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size = Vector2(PICKER_ICON, PICKER_ICON)
		_style_icon_button(button)
		button.pressed.connect(_pick_icon.bind(index))
		grid.add_child(button)
		_icon_buttons.append(button)

	profile_message = Label.new()
	profile_message.name = "ProfileMessage"
	profile_message.add_theme_color_override("font_color", PROBLEM_COLOR)
	profile_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	profile_message.custom_minimum_size.x = PICKER_COLUMNS * (PICKER_ICON + 6)
	profile_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	profile_message.visible = false
	column.add_child(profile_message)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size.x = 120
	cancel.pressed.connect(close_profile_editor)
	buttons.add_child(cancel)
	profile_save_button = Button.new()
	profile_save_button.name = "ProfileSaveButton"
	profile_save_button.text = "Save"
	profile_save_button.custom_minimum_size.x = 120
	profile_save_button.pressed.connect(_save_profile)
	buttons.add_child(profile_save_button)


func _caption(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	return label


## An animal in the picker: a faint tile, a gold ring round the one picked.
func _style_icon_button(button: Button) -> void:
	var plain := StyleBoxFlat.new()
	plain.bg_color = Color(1, 1, 1, 0.06)
	plain.set_corner_radius_all(10)
	plain.set_content_margin_all(4)
	var hover := plain.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1, 1, 1, 0.16)
	var picked := plain.duplicate() as StyleBoxFlat
	picked.bg_color = Color(1, 1, 1, 0.14)
	picked.set_border_width_all(3)
	picked.border_color = PICKED_COLOR
	button.add_theme_stylebox_override("normal", plain)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", picked)
	button.add_theme_stylebox_override("hover_pressed", picked)
	button.add_theme_stylebox_override("disabled", plain)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
