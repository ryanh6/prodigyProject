class_name WinnerScreen
extends Control
## The end of a match, after the last round summary: the top three players, left to right, the winner biggest and
## each one after a size smaller, each wearing their laurel wreath (gold, silver, bronze: RankBadge's art), with
## their name, place and score under them. The portraits stand on one line (their bottoms level, like a podium),
## and the names and scores, all at the winner's text size, line up in a row beneath, and the game's own title over it all ("You win!", "Tie: ..."). They
## appear one after another, third place first; a click once they are all in leaves (`continue_requested`).
##
##   winner_screen.show_winners(background, entries, title, you_seat)
##       entries: the same Dictionaries as a round summary's, in SEAT order ({"icon", "score", "recency", ...};
##       "name" is optional, PlayerInfo's name otherwise). Ranked like the summary (RoundSummaryScreen.ranks_for),
##       ties share a place, its size and its wreath ("1st, 1st, 3rd"), as RankBadge does.
##
##   winner_screen.show_winner(background, entry, title, seat, you_seat)
##       Only the winner, alone in the centre with the gold wreath (a two-player game, where a podium of two says
##       little). entry: {"icon", "name" (optional), "detail" (optional: the line under the name, "1st" otherwise)}.
##
## Main shows it after the end-of-match summary (GameScreenBase.request_match_results), or straight away for
## GameScreenBase.request_winner. It builds its own children.

signal continue_requested

const HINT := "Click anywhere to leave"
## Portrait sizes for 1st, 2nd and 3rd place (before the page shrinks them to fit).
const ICON_SIZES: Array[float] = [270.0, 232.0, 195.0]
const PLACE_NAMES: Array[String] = ["1st", "2nd", "3rd"]
const PLACE_COLORS: Array[Color] = [Color("#f2c94c"), Color("#d9dde3"), Color("#d39a63")]
const WREATHS: Array[int] = [RankBadge.Kind.GOLD, RankBadge.Kind.SILVER, RankBadge.Kind.BRONZE]
## The wreath here is bold, not the faint in-game emblem.
const WREATH_ALPHA := 0.95
const COLUMN_GAP := 54.0
const SIDE_MARGIN := 60.0
## Timing (seconds): a pause, then each player in (third first), then the wreaths.
const INTRO_PAUSE := 0.45
const ENTER_TIME := 0.45
const BETWEEN := 0.3

var background: TextureRect
var title_label: Label
var hint_label: Label
var podium: HBoxContainer
## The players shown, best first: {"seat", "place", "icon": TextureRect, "wreath": TextureRect, "column"}.
var shown: Array = []
var _animating: bool = false
var _anim: Tween
var _blink: Tween


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _ready() -> void:
	resized.connect(_fit)


## Fills the screen and starts its animation.
func show_winners(background_texture: Texture2D, entries: Array, title: String, you_seat: int = -1) -> void:
	_reset(background_texture, title)
	var scores: Array = []
	var recency: Array = []
	for entry in entries:
		scores.append(int(entry.get("score", 0)))
		recency.append(int(entry.get("recency", -1)))
	var order := RoundSummaryScreen.ranks_for(scores, recency)   # seat -> slot
	var by_slot: Array = []
	by_slot.resize(entries.size())
	for seat in entries.size():
		by_slot[order[seat]] = seat
	var places := places_for(scores, recency)
	for slot in mini(3, entries.size()):
		var seat: int = by_slot[slot]
		var place: int = mini(places[seat], 2)
		shown.append(_make_column(entries[seat], seat, place, you_seat))
	_fit()
	_start()


## Fills the screen with the winner alone, centred, wearing the gold wreath, and starts its animation.
func show_winner(background_texture: Texture2D, entry: Dictionary, title: String, seat: int, you_seat: int = -1) -> void:
	_reset(background_texture, title)
	shown.append(_make_column(entry, seat, 0, you_seat))
	_fit()
	_start()


func _reset(background_texture: Texture2D, title: String) -> void:
	background.texture = background_texture
	title_label.text = title
	hint_label.text = HINT
	hint_label.modulate.a = 0.0
	_stop()
	for child in podium.get_children():
		podium.remove_child(child)
		child.queue_free()
	shown.clear()


## Each seat's place, 0 = first: tied players share a place and the places after them are skipped (as RankBadge).
static func places_for(scores: Array, recency: Array = []) -> Array[int]:
	var places: Array[int] = []
	for seat in scores.size():
		var ahead := 0
		for other in scores.size():
			if int(scores[other]) > int(scores[seat]):
				ahead += 1
			elif int(scores[other]) == int(scores[seat]):
				var mine := int(recency[seat]) if seat < recency.size() else -1
				var theirs := int(recency[other]) if other < recency.size() else -1
				if theirs < mine:
					ahead += 1
		places.append(ahead)
	return places


func is_ready_to_continue() -> bool:
	return not _animating


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if not _animating:
			continue_requested.emit()


# --- Building ----------------------------------------------------------------------------------------------------

func _make_column(entry: Dictionary, seat: int, place: int, you_seat: int) -> Dictionary:
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_BEGIN
	column.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 6)
	podium.add_child(column)

	var lift := Control.new()   # room above a smaller portrait, so every portrait's bottom is on the same line (_fit)
	lift.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(lift)

	var holder := Control.new()   # the portrait with its wreath round it
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(holder)
	var icon := TextureRect.new()
	icon.texture = entry.get("icon") as Texture2D
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(icon)
	var wreath := TextureRect.new()
	wreath.texture = RankBadge.texture(WREATHS[place])
	wreath.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wreath.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	wreath.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wreath.modulate.a = 0.0
	holder.add_child(wreath)

	var player_name := str(entry.get("name", PlayerInfo.display_name(seat)))
	if seat == you_seat:
		player_name += " (you)"
	var name_label := _label(player_name, Color.WHITE)
	column.add_child(name_label)
	var line := PLACE_NAMES[place]
	if entry.has("detail"):
		line = str(entry["detail"])
	elif bool(entry.get("show_score", true)):
		line += "  ·  %d pts" % int(entry.get("score", 0))
	var place_label := _label(line, PLACE_COLORS[place])
	column.add_child(place_label)

	column.modulate.a = 0.0
	return {"seat": seat, "place": place, "icon": icon, "wreath": wreath, "holder": holder, "column": column, "lift": lift,
		"name_label": name_label, "place_label": place_label}


## Sizes everything from the page: the portraits as big as ICON_SIZES allow, shrunk together to fit the width.
func _fit() -> void:
	if shown.is_empty() or size.x <= 0.0:
		return
	var wanted := 0.0
	for item in shown:
		wanted += ICON_SIZES[item["place"]] * RankBadge.WREATH_SIZE
	wanted += COLUMN_GAP * (shown.size() - 1)
	var room := maxf(size.x - 2.0 * SIDE_MARGIN, 200.0)
	var tall_room := maxf(size.y - 260.0, 120.0)
	var scale_by := minf(1.0, minf(room / wanted, tall_room / (ICON_SIZES[0] * RankBadge.WREATH_SIZE)))
	podium.add_theme_constant_override("separation", roundi(COLUMN_GAP * scale_by))
	# In each holder the portrait is centred in its wreath's square, and the wreath hangs a little below it. The
	# tallest portrait sets the line they all stand on; the deepest wreath sets where the names begin.
	var stand := 0.0   # from a column's top down to the bottom of every portrait
	var below := 0.0   # from there down to the bottom of every holder
	for item in shown:
		var icon_size: float = ICON_SIZES[item["place"]] * scale_by
		stand = maxf(stand, _icon_bottom(icon_size))
		below = maxf(below, _wreath_bottom(icon_size) - _icon_bottom(icon_size))
	for item in shown:
		var icon_size: float = ICON_SIZES[item["place"]] * scale_by
		var ring := icon_size * RankBadge.WREATH_SIZE
		var raise := stand - _icon_bottom(icon_size)
		(item["lift"] as Control).custom_minimum_size = Vector2(0.0, raise)
		var holder: Control = item["holder"]
		holder.custom_minimum_size = Vector2(ring, _icon_bottom(icon_size) + below)
		var icon: TextureRect = item["icon"]
		icon.size = Vector2(icon_size, icon_size)
		icon.position = Vector2((ring - icon_size) / 2.0, (ring - icon_size) / 2.0)
		var wreath: TextureRect = item["wreath"]
		wreath.size = Vector2(ring, ring)
		wreath.position = Vector2(0.0, -icon_size * RankBadge.WREATH_LIFT)
		var column: Control = item["column"]
		column.pivot_offset = Vector2(ring / 2.0, stand)   # they grow in from where they stand
		# Every name and place line is the winner's size, so they read as one row.
		var winner_size: float = ICON_SIZES[0] * scale_by
		(item["name_label"] as Label).add_theme_font_size_override("font_size", int(clampf(winner_size * 0.13, 15.0, 34.0)))
		(item["place_label"] as Label).add_theme_font_size_override("font_size", int(clampf(winner_size * 0.1, 13.0, 26.0)))
	title_label.add_theme_font_size_override("font_size", int(clampf(size.x * 0.045, 30.0, 60.0)))



## Where a portrait's bottom is in its holder, and where its wreath's bottom is (the wreath sits WREATH_LIFT lower).
static func _icon_bottom(icon_size: float) -> float:
	return (icon_size * RankBadge.WREATH_SIZE + icon_size) / 2.0


static func _wreath_bottom(icon_size: float) -> float:
	return maxf(icon_size * RankBadge.WREATH_SIZE - icon_size * RankBadge.WREATH_LIFT, _icon_bottom(icon_size))


func _build() -> void:
	background = TextureRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var frame := PageFrame.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(frame)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_top = 36
	column.offset_bottom = -36
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 20)
	add_child(column)

	title_label = _label("", Color.WHITE)
	title_label.add_theme_constant_override("outline_size", 10)
	column.add_child(title_label)

	var middle := CenterContainer.new()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(middle)
	podium = HBoxContainer.new()
	podium.name = "Podium"
	podium.alignment = BoxContainer.ALIGNMENT_CENTER
	podium.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_child(podium)

	hint_label = _label(HINT, Color(1, 1, 1, 0.9))
	column.add_child(hint_label)


func _label(text: String, colour: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", colour)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 6)
	return label


# --- Animation ---------------------------------------------------------------------------------------------------

## Third place comes in first, the winner last; then every wreath fades in and the hint starts blinking.
func _start() -> void:
	_animating = true
	_anim = Motion.tween(self)
	_anim.tween_interval(INTRO_PAUSE)
	for index in range(shown.size() - 1, -1, -1):
		var column: Control = shown[index]["column"]
		column.scale = Vector2(0.7, 0.7)
		_anim.tween_property(column, "modulate:a", 1.0, ENTER_TIME * 0.6)
		_anim.parallel().tween_property(column, "scale", Vector2.ONE, ENTER_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_anim.tween_interval(BETWEEN)
	for index in shown.size():
		var wreath: TextureRect = shown[index]["wreath"]
		var step := _anim.parallel() if index > 0 else _anim
		step.tween_property(wreath, "modulate:a", WREATH_ALPHA, RankBadge.FADE_IN_TIME)
	_anim.tween_callback(_finish)


func _finish() -> void:
	_animating = false
	_anim = null
	hint_label.modulate.a = 1.0
	_blink = Motion.blink(hint_label)


## Jumps to the end (everything in place, clicks accepted).
func finish_now() -> void:
	_stop()
	for item in shown:
		(item["column"] as Control).modulate.a = 1.0
		(item["column"] as Control).scale = Vector2.ONE
		(item["wreath"] as TextureRect).modulate.a = WREATH_ALPHA
	_finish()


func _stop() -> void:
	if _anim != null:
		_anim.kill()
		_anim = null
	if _blink != null:
		_blink.kill()
		_blink = null
	_animating = false
