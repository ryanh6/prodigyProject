class_name RaceScreen
extends GameScreenBase
## TEMPLATE SCREEN. The pattern every game screen follows:
##   click -> controller.submit(command)
##   controller.events_received -> redraw from the game's state
## The screen never changes the rules' state itself. It is built in code here to
## keep the template short; a real game would normally use a .tscn.

## Every game draws its players with the shared PlayerPanel (name above the portrait, hand tucked under it,
## fading while waiting, pulsing when pickable), so they look the same in every game. A game with a hand
## subclasses it (see games/middle_race/ui/player_panel.gd); a row of players can use PlayerStrip instead
## (`strip.setup(icons, game)`, see games/cutline), which always draws them in the rules' play_order().
const PANEL_SCENE: PackedScene = preload("res://scenes/core/player_panel.tscn")
const OVERLAY_SCENE: PackedScene = preload("res://scenes/core/round_overlay.tscn")

var controller: GameController
var game: RaceGame

var total_label: Label
var status_label: Label
var roster: HFlowContainer
var step_row: HBoxContainer
var pause_button: Button
var round_overlay: RoundOverlay
var badges: Array[PlayerPanel] = []
var step_buttons: Array[Button] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.93, 0.89, 0.8)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	pause_button = Button.new()
	pause_button.text = "Menu"
	pause_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	pause_button.pressed.connect(request_pause.emit)
	column.add_child(pause_button)

	total_label = _label(110, Color(0.17, 0.1, 0.05))
	column.add_child(total_label)
	status_label = _label(30, Color(0.17, 0.1, 0.05))
	column.add_child(status_label)

	step_row = HBoxContainer.new()
	step_row.alignment = BoxContainer.ALIGNMENT_CENTER
	step_row.add_theme_constant_override("separation", 12)
	column.add_child(step_row)

	roster = HFlowContainer.new()
	roster.alignment = FlowContainer.ALIGNMENT_CENTER
	roster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(roster)

	round_overlay = OVERLAY_SCENE.instantiate() as RoundOverlay
	round_overlay.visible = false
	add_child(round_overlay)
	round_overlay.continue_requested.connect(func() -> void:
		round_overlay.dismiss()
		request_leave.emit())


func bind(new_controller: GameController) -> void:
	controller = new_controller
	game = controller.logic as RaceGame
	controller.events_received.connect(func(_events: Array) -> void: _refresh())
	controller.state_replaced.connect(_refresh)

	for step in game.settings.get_int(&"max_step"):
		var button := Button.new()
		button.text = "+%d" % (step + 1)
		button.custom_minimum_size = Vector2(90, 70)
		button.add_theme_font_size_override("font_size", 28)
		button.pressed.connect(_on_step_pressed.bind(step + 1))
		step_row.add_child(button)
		step_buttons.append(button)

	for player_id in game.player_count:   # works for 2 players or 20
		var badge := PANEL_SCENE.instantiate() as PlayerPanel
		roster.add_child(badge)
		badge.set_icon_size(54.0)
		badge.show_player(player_id, PlayerInfo.display_name(player_id), controller.look.icon(player_id))
		badges.append(badge)
	_refresh()


func _on_step_pressed(amount: int) -> void:
	controller.submit({"type": "add", "amount": amount})


func _my_turn() -> bool:
	return game.phase == RaceGame.Phase.PLAYING and (controller.local_player_id == -1 or controller.local_player_id == game.current_player_id)


func _refresh() -> void:
	total_label.text = "%d / %d" % [game.total, game.settings.get_int(&"target")]
	for badge in badges:
		if game.phase == RaceGame.Phase.PLAYING:
			badge.set_active(badge.seat == game.current_player_id, false)
		else:
			badge.set_idle(false)
	for index in step_buttons.size():
		step_buttons[index].disabled = not _my_turn() \
			or game.total + index + 1 > game.settings.get_int(&"target")

	if game.phase == RaceGame.Phase.MATCH_OVER:
		status_label.text = "%s wins!" % PlayerInfo.display_name(game.winner_id)
		var mine := controller.local_player_id == game.winner_id
		round_overlay.show_message("You win!" if mine else status_label.text, "Reached %d" % game.total, "Click to leave")
	elif controller.local_player_id == -1:
		status_label.text = "%s's turn" % PlayerInfo.display_name(game.current_player_id)
	elif _my_turn():
		status_label.text = "Your turn"
	else:
		status_label.text = "Waiting for %s" % PlayerInfo.display_name(game.current_player_id)


func _label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
