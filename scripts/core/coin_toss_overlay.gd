class_name CoinTossOverlay
extends SlideOverlay
## The coin toss, shown whenever a game decides something by tossing a coin (Card Chess and Black and White: who
## goes first in round 1). It drops in like every overlay (SlideOverlay), throws a thick gold coin (TossCoin) whose
## two faces are the two players' animals up from the front edge of the floor, turning over twice as it rises and
## falls, lands it lying flat with the winner's face up, stands it back up facing the viewer to show the winner, says the result, and
## slides away.
##
##     await coin_toss.toss([icon_a, icon_b], landing_face, "Sam goes first!")
##
## A screen awaits it inside its event playback (EventPlayer), so input stays locked and later events wait until
## the coin has landed and the overlay has gone. A click once the coin has landed closes it early. It builds its
## own children, so `CoinTossOverlay.new()` added to a screen is all it takes (`attach`). Every timing goes through
## Motion, so `Motion.speed_scale` speeds it up like everything else.
##
## Headless runs (the automated tests) skip it: `enabled` is off there, and `toss` returns at once.

## The throw, from leaving the bottom of the stage to landing (one second of airtime): the coin rises and falls on one parabola while
## turning over at an even rate.
const FLIGHT_TIME := 1.0
## Whole turns the coin makes in the air. Whole, so it leaves and lands with the same face up: the winner's.
const TURNS := 2
## How high above its resting place the coin rises, in pixels.
const RISE := 264.0
## When it is at the top, as a share of the flight. Past the middle: it is thrown from below the floor's front edge
## (the bottom of the stage, which hides it), so it has further to rise than to fall.
const PEAK_AT := 0.57
const COIN_SIZE := 200.0
## Space from the coin's resting middle to the bottom of the stage, where it comes up from.
const FRONT := COIN_SIZE * 0.447
## The bounce when it lands: how high (pixels), how far it rocks (degrees) and for how long.
const SETTLE_LIFT := 4.3
const SETTLE_ROCK := 3.0
const SETTLE_TIME := 0.14
## Then the coin stands back up to face the viewer, rising to the middle of the screen and growing, so the winner's
## face shows in full: how long it lies still first, how long it takes to come up and how much it grows.
const SHOW_DELAY := 0.15
const SHOW_TIME := 0.4
const SHOW_SCALE := 1.5
## The shadow under the resting coin, and how much of its size and darkness is left when the coin is at the top.
const SHADOW_SIZE := Vector2(1.093, 0.22) * COIN_SIZE
const SHADOW_HIGH_SCALE := 0.37
const SHADOW_HIGH_ALPHA := 0.18
## The result stays up this long before the overlay leaves (a click shortens it).
const HOLD_TIME := 1.3
const GOLD := Color(0.95, 0.75, 0.3)

## Off: `toss` does nothing (headless test runs; a test of the overlay itself turns it back on).
static var enabled: bool = DisplayServer.get_name() != "headless"

var title_label: Label
var result_label: Label
var coin: TossCoin
var _shadow: TextureRect
var _stage: Control
var _landing: int = 0
var _landed: bool = false
var _skip_hold: bool = false
## The landing: the bounce, then the coin standing up to show the winner. A click finishes it on the spot.
var _after_landing: Tween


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
	_landing = clampi(landing, 0, 1)
	_landed = false
	_skip_hold = false
	coin.faces = faces
	result_label.text = result
	result_label.modulate.a = 0.0
	title_label.text = "Coin toss"
	coin.scale = Vector2.ONE
	_place(0.0)
	open()
	await opened
	await Motion.pause(self, 0.15)
	var flight := Motion.tween(self)
	flight.tween_method(_place, 0.0, 1.0, FLIGHT_TIME)
	await flight.finished
	_place(1.0)
	_landed = true
	var settle := Motion.tween(self)
	_after_landing = settle
	settle.tween_method(_settle, 0.0, 1.0, SETTLE_TIME * 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	settle.tween_method(_settle, 1.0, 0.0, SETTLE_TIME * 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	settle.tween_interval(SHOW_DELAY)
	settle.tween_method(_show_winner, 0.0, 1.0, SHOW_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await Motion.pause(self, SETTLE_TIME + SHOW_DELAY)
	var reveal := Motion.tween(self)
	reveal.tween_property(result_label, "modulate:a", 1.0, 0.25)
	Motion.pop(result_label)
	if settle.is_valid() and settle.is_running():
		await settle.finished
	var waited := 0.0
	while waited < HOLD_TIME and not _skip_hold and is_inside_tree():
		await Motion.pause(self, 0.1)
		waited += 0.1
	close()
	if visible:
		await closed


## Puts the coin where it is `progress` (0..1) of the way through the throw: up from below the front edge of the
## floor and down onto its resting place on one parabola (as a thrown thing moves), turning over at an even rate and
## lying flat, winner up, when it lands. Its shadow on the floor shrinks and fades as it rises.
func _place(progress: float) -> void:
	var t := clampf(progress, 0.0, 1.0)
	var height := RISE * (1.0 - pow((t - PEAK_AT) / (1.0 - PEAK_AT), 2.0))   # 0 at rest, below 0 under the floor
	coin.position = _coin_rest() - Vector2(0.0, height)
	coin.turn = TossCoin.rest_turn(_landing) + 360.0 * TURNS * (1.0 - t)
	coin.edge_light = height / RISE
	var high := clampf(height / RISE, 0.0, 1.0)
	_shadow.scale = Vector2.ONE * lerpf(1.0, SHADOW_HIGH_SCALE, high)
	_shadow.modulate.a = lerpf(1.0, SHADOW_HIGH_ALPHA, high)


## The little bounce on landing: `amount` 0 is lying still, 1 the top of the bounce (lifted and rocked a bit
## further over).
func _settle(amount: float) -> void:
	coin.position = _coin_rest() - Vector2(0.0, SETTLE_LIFT * amount)
	coin.turn = TossCoin.rest_turn(_landing) - SETTLE_ROCK * amount


## The coin coming back up off the floor to show the winner's face: `amount` 0 is lying flat, 1 standing face-on to
## the viewer in the middle of the screen, enlarged (a little past 1 as it overshoots and settles). Its shadow stays
## on the floor.
func _show_winner(amount: float) -> void:
	var rest := _coin_rest()
	var spot := _show_spot()
	coin.position = rest.lerp(spot, amount)
	coin.turn = TossCoin.rest_turn(_landing) + TossCoin.REST_TILT * amount
	coin.scale = Vector2.ONE * lerpf(1.0, SHOW_SCALE, amount)
	coin.edge_light = clampf(amount, 0.0, 1.0) * clampf((rest.y - spot.y) / RISE, 0.0, 1.0)
	_shadow.scale = Vector2.ONE * lerpf(1.0, 0.8, clampf(amount, 0.0, 1.0))
	_shadow.modulate.a = lerpf(1.0, 0.6, clampf(amount, 0.0, 1.0))


## Where the coin's rect sits when the coin lies on the floor: in the middle of the stage, FRONT above its bottom.
func _coin_rest() -> Vector2:
	var stage := _stage.custom_minimum_size
	return Vector2((stage.x - COIN_SIZE) / 2.0, stage.y - FRONT - COIN_SIZE / 2.0)


## Where the coin's rect sits when it shows the winner: centred on the middle of the screen (the overlay), kept
## inside the stage so the stage's clipping never cuts it off.
func _show_spot() -> Vector2:
	var middle := _stage.get_global_transform().affine_inverse() * get_global_rect().get_center()
	var stage := _stage.custom_minimum_size
	var half := COIN_SIZE * SHOW_SCALE / 2.0
	var spot := Vector2(clampf(middle.x, half, stage.x - half), clampf(middle.y, half, stage.y - half))
	return spot - Vector2.ONE * COIN_SIZE / 2.0


func _gui_input(event: InputEvent) -> void:
	if _landed and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_skip_hold = true
		if _after_landing != null and _after_landing.is_valid() and _after_landing.is_running():
			_after_landing.custom_step(10.0)   # straight to the coin standing face-on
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
	# Tall enough for the coin at the top of its rise; the coin comes up from below the stage's bottom edge, which
	# hides it until then (the floor's front edge).
	_stage.custom_minimum_size = Vector2(COIN_SIZE * SHOW_SCALE + 40.0, FRONT + RISE + COIN_SIZE * (0.5 + TossCoin.THICKNESS) + 12.0)
	_stage.clip_contents = true
	# Kept at exactly its own width and centred in the column: the coin and its shadow are placed against that width,
	# so a stage stretched to a long result line ("Player 2 places first!") would put them off centre.
	_stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_stage)

	var shade := Gradient.new()
	shade.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	shade.colors = PackedColorArray([Color(0, 0, 0, 0.38), Color(0, 0, 0, 0.28), Color(0, 0, 0, 0.0)])
	var blot := GradientTexture2D.new()
	blot.gradient = shade
	blot.fill = GradientTexture2D.FILL_RADIAL
	blot.fill_from = Vector2(0.5, 0.5)
	blot.fill_to = Vector2(1.0, 0.5)
	blot.width = 128
	blot.height = 128
	_shadow = TextureRect.new()
	_shadow.texture = blot
	_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shadow.stretch_mode = TextureRect.STRETCH_SCALE
	_shadow.size = SHADOW_SIZE
	# Just behind the resting coin's middle, so it shows round the coin's sides and front.
	var rest_middle := _coin_rest() + Vector2.ONE * COIN_SIZE / 2.0
	_shadow.position = rest_middle + Vector2(0.0, 9.0) - SHADOW_SIZE / 2.0
	_shadow.pivot_offset = SHADOW_SIZE / 2.0
	_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_shadow)

	coin = TossCoin.new()
	coin.size = Vector2(COIN_SIZE, COIN_SIZE)
	coin.pivot_offset = coin.size / 2.0
	_stage.add_child(coin)

	result_label = Label.new()
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.add_theme_font_size_override("font_size", 34)
	result_label.add_theme_color_override("font_color", GOLD)
	result_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	result_label.add_theme_constant_override("outline_size", 8)
	result_label.custom_minimum_size.y = 48.0
	column.add_child(result_label)
