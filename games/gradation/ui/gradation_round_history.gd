class_name GradationRoundHistory
extends HBoxContainer
## A strip with one small column per round. Each finished round shows the other player's tile and yours, each in
## its colour with its number (Gradation reveals both numbers every round), and a bar: green if you won, red if you
## lost, grey for a tie. The round being played is marked in gold.

const CHIP_SIZE := Vector2(30, 20)
const BAR_SIZE := Vector2(30, 6)
const WIN_COLOR := Color(0.22, 0.68, 0.32)
const LOSE_COLOR := Color(0.82, 0.26, 0.26)
const TIE_COLOR := Color(0.55, 0.55, 0.58)
const NOW_COLOR := Color(0.95, 0.75, 0.2)
const EMPTY_BORDER := Color(0.2, 0.12, 0.05, 0.3)

var _their_chips: Array[Panel] = []
var _my_chips: Array[Panel] = []
var _their_numbers: Array[Label] = []
var _my_numbers: Array[Label] = []
var _bars: Array[Panel] = []


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	alignment = BoxContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for round_index in GradationGame.TILE_COUNT:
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
		var their_number := _make_number_label()
		theirs.add_child(their_number)
		var my_number := _make_number_label()
		mine.add_child(my_number)
		_their_chips.append(theirs)
		_my_chips.append(mine)
		_their_numbers.append(their_number)
		_my_numbers.append(my_number)
		_bars.append(bar)


## `view_player` is whose side is "mine" (the bottom chip).
func show_history(game: GradationGame, view_player: int) -> void:
	var other := 1 - view_player
	for index in GradationGame.TILE_COUNT:
		if index < game.history.size():
			var entry: Dictionary = game.history[index]
			for pair in [[_their_chips[index], _their_numbers[index], other], [_my_chips[index], _my_numbers[index], view_player]]:
				var color: StringName = entry["colors"][pair[2]]
				_style(pair[0], GradationTileArt.colour_of(color), Color(0.25, 0.25, 0.28))
				var label: Label = pair[1]
				label.text = str(entry["numbers"][pair[2]])
				label.add_theme_color_override("font_color", GradationTileArt.ink_of(color))
			var winner: int = entry["winner_id"]
			var result_color := TIE_COLOR
			if winner == view_player:
				result_color = WIN_COLOR
			elif winner != -1:
				result_color = LOSE_COLOR
			_style(_bars[index], result_color, result_color)
		else:
			var is_now := index == game.history.size() and game.phase == GradationGame.Phase.PLACING
			_style(_their_chips[index], Color.TRANSPARENT, EMPTY_BORDER)
			_style(_my_chips[index], Color.TRANSPARENT, EMPTY_BORDER)
			_their_numbers[index].text = ""
			_my_numbers[index].text = ""
			_style(_bars[index], NOW_COLOR if is_now else Color.TRANSPARENT, NOW_COLOR if is_now else EMPTY_BORDER)


func _make_number_label() -> Label:
	var number := Label.new()
	number.set_anchors_preset(Control.PRESET_FULL_RECT)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	number.add_theme_font_size_override("font_size", 14)
	number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return number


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
