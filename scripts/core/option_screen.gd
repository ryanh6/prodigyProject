class_name OptionScreen
extends Control
## Edits one game's GameSettings in place. The rows are generated from the
## game's SettingsSchema, so a game never needs its own options scene. Main owns
## the settings object and saves it when `changed` fires.
##
## The look: the game's own art, dimmed, behind everything (its backdrop, or its thumbnail); "Options" and the game's
## name at the top, beside Back; the options on a rounded card that fills the page like a game screen does (the
## whole width and the height between the top bar and the footer, scrolling when the options are longer), grouped
## under small gold section headings. Each option is
## one row: its name, its explanation underneath (SettingDef.tooltip) and its control on the right (a switch, a
## list or a number). A whole toggle row can be clicked. Options that belong to a toggle (SettingDef.shown_when)
## sit indented under it and show only while it is on. Under the card: "Reset to defaults".

signal request_back
signal changed

## The card is never wider than this: the 1280-wide canvas less the page margins, so on the usual canvas it is as
## wide as a game screen's play area.
const CARD_WIDTH := 1232.0
const CARD_COLOR := Color(0.09, 0.09, 0.12, 0.92)
const CARD_BORDER := Color(0.95, 0.75, 0.3, 0.28)
const GOLD := Color(0.95, 0.75, 0.3)
const TEXT := Color(0.95, 0.95, 0.97)
const MUTED := Color(0.68, 0.68, 0.74)
const ROW_HOVER := Color(1, 1, 1, 0.06)
## How far a row that belongs to a toggle is pushed in.
const SUB_INDENT := 26
## The list / number controls keep at least this width, so the rows line up.
const CONTROL_WIDTH := 210.0

var _settings: GameSettings
var _descriptor: GameDescriptor
var _rows: Dictionary = {}       # key -> the row container
var _controls: Dictionary = {}   # key -> the CheckButton / OptionButton / SpinBox

@onready var game_label: Label = %GameLabel
@onready var rows: VBoxContainer = %Rows
@onready var back_button: Button = %BackButton
@onready var reset_button: Button = %ResetButton
@onready var backdrop: TextureRect = %Backdrop
@onready var card: PanelContainer = %Card
@onready var scroll: ScrollContainer = %Scroll


func _ready() -> void:
	back_button.pressed.connect(request_back.emit)
	reset_button.pressed.connect(reset_to_defaults)
	var style := StyleBoxFlat.new()
	style.bg_color = CARD_COLOR
	style.border_color = CARD_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(18)
	style.content_margin_left = 36
	style.content_margin_right = 30
	style.content_margin_top = 18
	style.content_margin_bottom = 22
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 12
	card.add_theme_stylebox_override("panel", style)
	resized.connect(_fit)
	_fit()


func bind(settings: GameSettings, descriptor: GameDescriptor) -> void:
	_settings = settings
	_descriptor = descriptor
	game_label.text = descriptor.title
	var art: Texture2D = descriptor.load_backdrop() if descriptor.has_backdrop() else descriptor.thumbnail
	backdrop.texture = art
	_build_rows()


func _build_rows() -> void:
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	_rows.clear()
	_controls.clear()

	var section := ""
	var first := true
	for def in _settings.schema.entries:
		if def.hidden:
			continue
		var heading := def.section if def.section != "" else ("General" if first else "")
		if heading != "" and heading != section:
			rows.add_child(_heading(heading, first))
			section = heading
		first = false
		_add_row(def)

	_refresh_shown()
	reset_button.visible = not _controls.is_empty()

	if _controls.is_empty():
		var none := _text_label("This game has no options.", 18, MUTED)
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rows.add_child(none)


## Every shown option back to its default value.
func reset_to_defaults() -> void:
	if _settings == null:
		return
	for def in _settings.schema.entries:
		if not def.hidden:
			_settings.set_value(def.key, def.default)
	_build_rows()
	changed.emit()


## The control that edits `key`, or null if it isn't shown (hidden or unknown).
func control_for(key: StringName) -> Control:
	return _controls.get(key)


## The whole row for `key` (label and control), for checking whether it is shown.
func row_for(key: StringName) -> Control:
	return _rows.get(key)


func shown_keys() -> Array:
	return _controls.keys()


# --- Building rows --------------------------------------------------------------------

## A section heading: small gold capitals with a thin line under them.
func _heading(text: String, first: bool) -> Control:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	if not first:
		var gap := Control.new()
		gap.custom_minimum_size.y = 10
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(gap)
	var label := _text_label(text.to_upper(), 15, GOLD)
	box.add_child(label)
	var line := ColorRect.new()
	line.color = Color(GOLD, 0.3)
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(line)
	return box


func _add_row(def: SettingDef) -> void:
	var value: Variant = _settings.get_value(def.key)
	var row := PanelContainer.new()
	row.name = "Row_" + String(def.key)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var plain := StyleBoxFlat.new()
	plain.bg_color = Color(0, 0, 0, 0)
	plain.set_corner_radius_all(10)
	plain.content_margin_left = 12 + (SUB_INDENT if def.shown_when != &"" else 0)
	plain.content_margin_right = 10
	plain.content_margin_top = 8
	plain.content_margin_bottom = 8
	var hover := plain.duplicate() as StyleBoxFlat
	hover.bg_color = ROW_HOVER
	row.add_theme_stylebox_override("panel", plain)
	row.mouse_entered.connect(func() -> void: row.add_theme_stylebox_override("panel", hover))
	row.mouse_exited.connect(func() -> void: row.add_theme_stylebox_override("panel", plain))

	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 16)
	row.add_child(line)

	if def.shown_when != &"":
		var bar := ColorRect.new()   # ties the row to the toggle above it
		bar.color = Color(GOLD, 0.45)
		bar.custom_minimum_size.x = 2
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(bar)

	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_theme_constant_override("separation", 2)
	line.add_child(words)
	var title := _text_label(def.label, 20, TEXT)
	words.add_child(title)
	if def.tooltip != "":
		var about := _text_label(def.tooltip, 15, MUTED)
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		about.custom_minimum_size.x = 200
		words.add_child(about)

	var control: Control
	match def.kind:
		SettingDef.Kind.BOOL:
			var check := CheckButton.new()
			check.focus_mode = Control.FOCUS_NONE
			check.set_pressed_no_signal(bool(value))
			check.tooltip_text = def.label
			check.toggled.connect(func(pressed: bool) -> void: _write(def.key, pressed))
			control = check
			# The whole row is the switch: a click anywhere on it flips it.
			row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			row.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
					check.button_pressed = not check.button_pressed
					row.accept_event())
		SettingDef.Kind.CHOICE:
			var options := OptionButton.new()
			options.focus_mode = Control.FOCUS_NONE
			options.custom_minimum_size.x = CONTROL_WIDTH
			for index in def.choices.size():
				options.add_item(def.choices[index]["label"], index)
				options.set_item_metadata(index, def.choices[index]["value"])
			options.select(maxi(def.choice_index(value), 0))
			options.item_selected.connect(func(index: int) -> void: _write(def.key, options.get_item_metadata(index)))
			control = options
		SettingDef.Kind.INT:
			var spin := SpinBox.new()
			spin.custom_minimum_size.x = CONTROL_WIDTH
			spin.min_value = def.min_value
			spin.max_value = def.max_value
			spin.step = def.step
			spin.set_value_no_signal(int(value))
			spin.value_changed.connect(func(number: float) -> void: _write(def.key, int(number)))
			control = spin

	control.name = String(def.key)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(control)
	rows.add_child(row)
	_rows[def.key] = row
	_controls[def.key] = control


func _text_label(text: String, font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	return label


func _write(key: StringName, value: Variant) -> void:
	_settings.set_value(key, value)
	_refresh_shown()
	changed.emit()


## Rows that belong to a toggle (SettingDef.shown_when) are shown only while it is on.
func _refresh_shown() -> void:
	for def in _settings.schema.entries:
		if def.shown_when != &"" and _rows.has(def.key):
			(_rows[def.key] as Control).visible = _settings.schema.has_key(def.shown_when) and bool(_settings.get_value(def.shown_when))


## The card fills the page (the scene's fill flags), up to CARD_WIDTH on a very wide window.
func _fit() -> void:
	if card == null:
		return
	var room := maxf(size.x - 48.0, 280.0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL if room <= CARD_WIDTH else Control.SIZE_SHRINK_CENTER
	card.custom_minimum_size.x = 0.0 if room <= CARD_WIDTH else CARD_WIDTH
