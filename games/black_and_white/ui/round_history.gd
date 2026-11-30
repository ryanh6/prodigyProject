class_name RoundHistory
extends HBoxContainer
## A strip with one small column per round, for working out what the opponent
## holds. Each finished round shows the colour they placed, the colour you placed
## (with your own number on it, which only you can see), and a bar that is green if
## you won, red if you lost and grey for a tie. The round being played is marked in gold.
## A spectator sees both players' numbers (show_all_numbers).

const CHIP_SIZE := Vector2(26, 17)
const BAR_SIZE := Vector2(26, 6)
const WIN_COLOR := Color(0.22, 0.68, 0.32)
const LOSE_COLOR := Color(0.82, 0.26, 0.26)
const TIE_COLOR := Color(0.55, 0.55, 0.58)
const NOW_COLOR := Color(0.95, 0.75, 0.2)
const EMPTY_BORDER := Color(0.2, 0.12, 0.05, 0.3)

var _their_chips: Array[Panel] = []
var _my_chips: Array[Panel] = []
var _my_numbers: Array[Label] = []
var _their_numbers: Array[Label] = []
var _bars: Array[Panel] = []


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	alignment = BoxContainer.ALIGNMENT_CENTER
	for round_index in BlackWhiteGame.TILE_COUNT:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 2)
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(column)

		var theirs := _make_panel(CHIP_SIZE)
		var mine := _make_panel(CHIP_SIZE)
		var bar := _make_panel(BAR_SIZE)
		column.add_child(theirs)
		column.add_child(mine)
		column.add_child(bar)

		var number := _make_number_label()
		mine.add_child(number)
		var their_number := _make_number_label()
		theirs.add_child(their_number)

		_their_chips.append(theirs)
		_my_chips.append(mine)
		_my_numbers.append(number)
		_their_numbers.append(their_number)
		_bars.append(bar)


## `view_player` is whose side to show as "mine". `show_numbers` is false when
## nobody should see anyone's numbers (the screen between two players' turns).
## `show_all_numbers` also puts the other player's numbers on their chips (a spectator's screen).
func show_history(game: BlackWhiteGame, view_player: int, show_numbers: bool, show_all_numbers: bool = false) -> void:
	var other := 1 - view_player
	for index in BlackWhiteGame.TILE_COUNT:
		if index < game.history.size():
			var entry: Dictionary = game.history[index]
			var colors: Array = entry["colors"]
			var winner: int = entry["winner_id"]
			_style(_their_chips[index], _chip_fill(colors[other]), Color(0.25, 0.25, 0.28))
			_style(_my_chips[index], _chip_fill(colors[view_player]), Color(0.25, 0.25, 0.28))
			var my_tile: int = entry["tiles"][view_player]
			_my_numbers[index].text = str(my_tile) if (show_numbers and my_tile >= 0) else ""
			_my_numbers[index].add_theme_color_override("font_color",
				Color(0.95, 0.95, 0.95) if colors[view_player] == BlackWhiteGame.BLACK else Color(0.1, 0.1, 0.1))
			var their_tile: int = entry["tiles"][other]
			_their_numbers[index].text = str(their_tile) if (show_all_numbers and their_tile >= 0) else ""
			_their_numbers[index].add_theme_color_override("font_color",
				Color(0.95, 0.95, 0.95) if colors[other] == BlackWhiteGame.BLACK else Color(0.1, 0.1, 0.1))
			var result_color := TIE_COLOR
			if winner == view_player:
				result_color = WIN_COLOR
			elif winner != -1:
				result_color = LOSE_COLOR
			_style(_bars[index], result_color, result_color)
		else:
			var is_now := index == game.history.size() and game.phase == BlackWhiteGame.Phase.PLACING
			_style(_their_chips[index], Color.TRANSPARENT, EMPTY_BORDER)
			_style(_my_chips[index], Color.TRANSPARENT, EMPTY_BORDER)
			_my_numbers[index].text = ""
			_their_numbers[index].text = ""
			_style(_bars[index], NOW_COLOR if is_now else Color.TRANSPARENT, NOW_COLOR if is_now else EMPTY_BORDER)


func _make_number_label() -> Label:
	var number := Label.new()
	number.set_anchors_preset(Control.PRESET_FULL_RECT)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	number.add_theme_font_size_override("font_size", 13)
	number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return number


func _chip_fill(color: StringName) -> Color:
	return Color(0.1, 0.1, 0.12) if color == BlackWhiteGame.BLACK else Color(0.96, 0.96, 0.98)


func _make_panel(panel_size: Vector2) -> Panel:
	var panel := Panel.new()
	panel.custom_minimum_size = panel_size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


func _style(panel: Panel, fill: Color, border: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	panel.add_theme_stylebox_override("panel", style)
