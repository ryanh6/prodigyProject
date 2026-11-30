class_name CoinTossOverlay
extends SlideOverlay
## The coin toss, shown whenever a game decides something by tossing a coin (Card Chess and Black and White: who
## goes first in round 1). It drops in like every overlay (SlideOverlay), throws a coin whose two faces are the two
## players' animals, lets it spin up and fall, lands it on the winner's face, says the result, and slides away.
##
##     await coin_toss.toss([icon_a, icon_b], landing_face, "Sam goes first!")
##
## A screen awaits it inside its event playback (EventPlayer), so input stays locked and later events wait until
## the coin has landed and the overlay has gone. A click once the coin has landed closes it early. It builds its
## own children, so `CoinTossOverlay.new()` added to a screen is all it takes (`attach`). Every timing goes through
## Motion, so `Motion.speed_scale` speeds it up like everything else.
##
## Headless runs (the automated tests) skip it: `enabled` is off there, and `toss` returns at once.

## The coin goes up and comes down in this long.
const FLIGHT_TIME := 1.5
## How many times the coin turns over in the air (half turns). Odd, so it starts on the loser's face.
const HALF_TURNS := 11
## How high the coin rises, in pixels.
const RISE := 170.0
const COIN_SIZE := 150.0
## The result stays up this long before the overlay leaves (a click shortens it).
const HOLD_TIME := 1.6
const GOLD := Color(0.95, 0.75, 0.3)
const GOLD_DARK := Color(0.62, 0.43, 0.12)

## Off: `toss` does nothing (headless test runs; a test of the overlay itself turns it back on).
static var enabled: bool = DisplayServer.get_name() != "headless"

var title_label: Label
var result_label: Label
var coin: Control
var face: TextureRect
var _shadow: Panel
var _stage: Control
var _faces: Array = []
var _shown_face: int = 0
var _landed: bool = false
var _skip_hold: bool = false


## Adds a coin toss overlay over `screen`, covering it, and returns it. Call it at the end of the screen's _ready, so
## the overlay is its last child and draws over everything else on the screen (the draft, the round intro).
static func attach(screen: Control) -> CoinTossOverlay:
	var overlay := CoinTossOverlay.new()
	overlay.name = "CoinToss"
	screen.add_child(overlay)
	return overlay


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()


## Tosses the coin: `faces` are the two sides (textures), `landing` is the side it ends on (0 or 1) and `result`
## is what it then says. Returns once the overlay has gone again.
func toss(faces: Array, landing: int, result: String) -> void:
	if not enabled or not is_inside_tree():
		return
	_faces = faces
	_landed = false
	_skip_hold = false
	result_label.text = result
	result_label.modulate.a = 0.0
	title_label.text = "Coin toss"
	_show_face(1 - landing if HALF_TURNS % 2 == 1 else landing)
	coin.position = _coin_rest()
	coin.scale = Vector2.ONE
	_shadow.scale = Vector2.ONE
	open()
	await opened
	await Motion.pause(self, 0.25)
	await _fly()
	_landed = true
	Motion.pop(coin, Callable(), 0.08, 0.16, 1.12)
	var reveal := Motion.tween(self)
	reveal.tween_property(result_label, "modulate:a", 1.0, 0.25)
	Motion.pop(result_label)
	var waited := 0.0
	while waited < HOLD_TIME and not _skip_hold and is_inside_tree():
		await Motion.pause(self, 0.1)
		waited += 0.1
	close()
	if visible:
		await closed


## Up and down while turning over: the turns speed the coin's face round, slowing towards the end.
func _fly() -> void:
	var rest := _coin_rest()
	var arc := Motion.tween(self)
	arc.tween_property(coin, "position:y", rest.y - RISE, FLIGHT_TIME / 2.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	arc.tween_property(coin, "position:y", rest.y, FLIGHT_TIME / 2.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var shadow := Motion.tween(self)
	shadow.tween_property(_shadow, "scale", Vector2(0.45, 0.45), FLIGHT_TIME / 2.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	shadow.tween_property(_shadow, "scale", Vector2.ONE, FLIGHT_TIME / 2.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var turns := Motion.tween(self)
	var half := FLIGHT_TIME / HALF_TURNS / 2.0
	for i in HALF_TURNS:
		turns.tween_property(coin, "scale:y", 0.0, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		turns.tween_callback(func() -> void: _show_face(1 - _shown_face))
		turns.tween_property(coin, "scale:y", 1.0, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await arc.finished
	if turns.is_valid() and turns.is_running():
		await turns.finished


func _show_face(index: int) -> void:
	_shown_face = index
	face.texture = _faces[index] if index >= 0 and index < _faces.size() else null


## Where the coin sits when it is on the ground: bottom-middle of the stage.
func _coin_rest() -> Vector2:
	return Vector2((_stage.custom_minimum_size.x - COIN_SIZE) / 2.0, _stage.custom_minimum_size.y - COIN_SIZE - 14.0)


func _gui_input(event: InputEvent) -> void:
	if _landed and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_skip_hold = true
		accept_event()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(middle)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 18)
	middle.add_child(column)

	title_label = Label.new()
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 46)
	title_label.add_theme_color_override("font_color", Color.WHITE)
	title_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	title_label.add_theme_constant_override("outline_size", 8)
	column.add_child(title_label)

	_stage = Control.new()
	_stage.custom_minimum_size = Vector2(COIN_SIZE + 120.0, COIN_SIZE + RISE + 30.0)
	# Kept at exactly its own width and centred in the column: the coin and its shadow are placed against that width,
	# so a stage stretched to a long result line ("Player 2 places first!") would put them off centre.
	_stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_stage)

	_shadow = Panel.new()
	var shadow_style := StyleBoxFlat.new()
	shadow_style.bg_color = Color(0, 0, 0, 0.35)
	shadow_style.set_corner_radius_all(int(COIN_SIZE))
	_shadow.add_theme_stylebox_override("panel", shadow_style)
	_shadow.size = Vector2(COIN_SIZE * 0.8, 18.0)
	_shadow.position = Vector2((_stage.custom_minimum_size.x - _shadow.size.x) / 2.0, _stage.custom_minimum_size.y - 22.0)
	_shadow.pivot_offset = _shadow.size / 2.0
	_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_shadow)

	coin = Panel.new()
	var rim := StyleBoxFlat.new()
	rim.bg_color = Color(0.98, 0.93, 0.8)
	rim.set_corner_radius_all(int(COIN_SIZE))
	rim.set_border_width_all(8)
	rim.border_color = GOLD
	rim.shadow_color = GOLD_DARK
	rim.shadow_size = 3
	rim.anti_aliasing = true
	coin.add_theme_stylebox_override("panel", rim)
	coin.size = Vector2(COIN_SIZE, COIN_SIZE)
	coin.pivot_offset = coin.size / 2.0
	coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(coin)

	face = TextureRect.new()
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var inset := COIN_SIZE * 0.14
	face.offset_left = inset
	face.offset_top = inset
	face.offset_right = -inset
	face.offset_bottom = -inset
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coin.add_child(face)

	result_label = Label.new()
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.add_theme_font_size_override("font_size", 34)
	result_label.add_theme_color_override("font_color", GOLD)
	result_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	result_label.add_theme_constant_override("outline_size", 8)
	result_label.custom_minimum_size.y = 48.0
	column.add_child(result_label)
