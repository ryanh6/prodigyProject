extends SceneTree
## A game's backdrop: the lobby is drawn on it, the picker's thumbnail is a close-up of it, and clicking the game
## zooms from that close-up into the full picture (GameBackdrop, ScreenManager.zoom_to_screen); Back shrinks it into
## the card again (zoom_out_to_screen). Also: the lobby's title artwork, and the animal it shows you is the one you play:
##   godot --headless --path . --script tests/test_game_backdrop.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func near(a: Rect2, b: Rect2, tolerance: float = 0.002) -> bool:
	return a.position.distance_to(b.position) <= tolerance and a.size.distance_to(b.size) <= tolerance

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func settle() -> void:
	for i in 3:
		await process_frame

func _init() -> void:
	run.call_deferred()

func run() -> void:
	print("# cropping")
	var cover := GameBackdrop.cover_region(Vector2(1920, 1080), Vector2(1280, 720))
	check(near(cover, Rect2(0, 0, 1, 1)), "a 16:9 picture on a 16:9 page shows whole")
	cover = GameBackdrop.cover_region(Vector2(1920, 1080), Vector2(720, 1280))
	check(is_equal_approx(cover.size.y, 1.0) and cover.size.x < 0.35 and is_equal_approx(cover.get_center().x, 0.5),
		"on a tall page it shows a full-height slice from the middle (%s)" % cover)
	check(near(GameBackdrop.sub_region(Rect2(0.5, 0.2, 0.4, 0.6), Rect2(0.25, 0.5, 0.5, 0.5)), Rect2(0.6, 0.5, 0.2, 0.3)),
		"a crop of a crop is placed inside the first crop")

	print("# the descriptor")
	var middle := GameRegistry.find(&"middle_race")
	check(middle.has_backdrop(), "Middle Race has a backdrop")
	check(middle.problems().is_empty(), "...and its descriptor is fine (%s)" % ", ".join(middle.problems()))
	var picture := middle.load_backdrop()
	check(picture != null and is_equal_approx(picture.get_size().aspect(), 16.0 / 9.0), "it is a 16:9 picture")
	var chess := GameRegistry.find(&"card_chess")
	check(not chess.has_backdrop() and chess.load_backdrop() == null, "Card Chess has none (yet)")
	var broken := GameDescriptor.new()
	broken.backdrop_path = "res://nowhere/backdrop.png"
	broken.thumbnail_region = Rect2(0.8, 0.0, 0.5, 0.5)
	var found := ", ".join(broken.problems(false))
	check(found.contains("backdrop_path") and found.contains("thumbnail_region"), "a missing picture and a region off its edge are reported")

	print("# the thumbnail is the close-up the descriptor names")
	var thumb_aspect := middle.thumbnail.get_size().aspect()
	var region_aspect := (middle.thumbnail_region.size * picture.get_size()).aspect()
	check(absf(thumb_aspect - region_aspect) < 0.02, "thumbnail.png has the region's shape (%.3f vs %.3f): run tools/make_thumbnail.py after changing it" % [thumb_aspect, region_aspect])

	root.get_window().size = Vector2i(1280, 720)
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await settle()
	var screens: ScreenManager = main.screens
	var title: TitleScreen = main.title_screen
	var lobby: LobbyScreen = main.lobby_screen
	var card := title.card_for(&"middle_race")
	var shown := card.backdrop_region()
	check(middle.thumbnail_region.grow(0.001).encloses(shown) and shown.size.x > middle.thumbnail_region.size.x * 0.95,
		"the card shows (nearly all of) the region (%s)" % shown)

	print("# the lobby is drawn on the backdrop")
	main._open_game(middle)
	await settle()
	check(lobby.backdrop.visible and lobby.backdrop_texture() == picture, "Middle Race's lobby shows its backdrop")
	check(near(lobby.backdrop.shown_region(), GameBackdrop.cover_region(picture.get_size(), lobby.size)), "...covering the page")
	check(lobby.title_image.visible and lobby.title_image.texture == middle.load_title_image() and not lobby.title_label.visible,
		"the title is the game's logo, not text")
	check(lobby.title_label.text == middle.title, "...the text title is still set, for anything that reads it")
	check(is_equal_approx(lobby.title_image.size.y, LobbyScreen.TITLE_IMAGE_HEIGHT), "the logo is the plain lobby's size (%.0f px)" % lobby.title_image.size.y)
	lobby.show_hosting()
	await settle()
	check(is_equal_approx(lobby.title_image.size.y, LobbyScreen.ROOM_TITLE_IMAGE_HEIGHT), "...and smaller while a room is shown")
	main._show_title()
	main._open_game(middle)
	await settle()
	var column := lobby.center.get_global_rect().get_center().x / lobby.size.x
	check(absf(column - middle.backdrop_content_x) < 0.08, "the title and buttons stand where the game says (%.2f of the page)" % column)
	lobby.request_back.emit()
	await settle()
	main._open_game(chess)
	await settle()
	check(not lobby.backdrop.visible and lobby.backdrop_texture() == null, "a game without one gets the plain lobby")
	check(lobby.title_label.visible and not lobby.title_image.visible, "...and its title in text")
	check(absf(lobby.center.get_global_rect().get_center().x - lobby.size.x / 2.0) < 2.0, "...with the buttons in the middle")
	lobby.show_joining("ABCD")
	check(not lobby.backdrop.visible, "joining a room whose game isn't known yet: plain")
	main._show_title()
	await settle()

	print("# every game with a backdrop gets the same treatment")
	var with_backdrop := 0
	for game: GameDescriptor in GameRegistry.all():
		if not game.has_backdrop():
			continue
		with_backdrop += 1
		var art := game.load_backdrop()
		check(game.problems().is_empty() and art != null and is_equal_approx(art.get_size().aspect(), 16.0 / 9.0),
			"%s: a fine descriptor and a 16:9 picture" % game.id)
		var t_aspect := game.thumbnail.get_size().aspect()
		var r_aspect := (game.thumbnail_region.size * art.get_size()).aspect()
		check(absf(t_aspect - r_aspect) < 0.02, "%s: thumbnail.png has the region's shape (%.3f vs %.3f)" % [game.id, t_aspect, r_aspect])
		main._open_game(game)
		await settle()
		check(lobby.backdrop.visible and lobby.backdrop_texture() == art, "%s: its lobby is drawn on it" % game.id)
		var logo := game.load_title_image()
		if logo != null:
			check(lobby.title_image.visible and lobby.title_image.texture == logo, "%s: its logo is the title" % game.id)
		var col := lobby.center.get_global_rect().get_center().x / lobby.size.x
		check(absf(col - game.backdrop_content_x) < 0.08, "%s: the title and buttons stand where the game says (%.2f)" % [game.id, col])
		var right := lobby.title_image.get_global_rect().end.x / lobby.size.x if lobby.title_image.visible else col
		check(right <= game.thumbnail_region.position.x + 0.02 or game.backdrop_content_x >= 0.5 or game.thumbnail_region.position.x < 0.3,
			"%s: the title ends before the close-up's art starts (%.2f of the page)" % [game.id, right])
		main._show_title()
		await settle()
	check(with_backdrop >= 3, "Middle Race, Gem Market Exchange and Black and White have one (%d games)" % with_backdrop)
	var black_white := GameRegistry.find(&"black_and_white")
	check(black_white.has_backdrop() and black_white.load_backdrop() != null, "Black and White zooms into its backdrop too")
	check(GameRegistry.find(&"gem_market_exchange").has_backdrop(), "Gem Market Exchange has a backdrop")

	print("# clicking the game zooms from its card into the lobby")
	screens.transitions_enabled = true
	var start := card.thumb_global_rect()
	card.pressed.emit()
	await process_frame
	var zoom := screens.get_node_or_null("Zoom") as GameBackdrop
	check(zoom != null and zoom.texture == picture, "the backdrop is on its way")
	check(zoom != null and near(zoom.get_global_rect(), start, 30.0), "it starts on the card's picture")
	check(zoom != null and near(zoom.region, shown, 0.05), "...showing what the card showed")
	check(title.visible and not lobby.visible and screens._blocker.visible, "the title stays underneath and clicks are blocked")
	check(zoom != null and zoom.get_index() > title.get_index() and zoom.get_index() < screens._blocker.get_index(), "it grows over the title, under the blocker")
	await wait(ScreenManager.ZOOM_TIME / 2.0)
	if zoom != null:
		var middle_size := zoom.size.x
		check(middle_size > start.size.x and middle_size < screens.size.x, "half way it is bigger than the card, smaller than the window (%.0f px)" % middle_size)
	await wait(ScreenManager.ZOOM_TIME / 2.0 + ScreenManager.ZOOM_REVEAL_TIME * 0.4)
	check(lobby.visible and not title.visible and lobby.modulate.a < 1.0, "then the lobby fades in over the picture (alpha %.2f)" % lobby.modulate.a)
	if is_instance_valid(zoom):
		check(zoom.get_index() < lobby.get_index(), "...with the picture right under it")
		check(near(zoom.get_global_rect(), Rect2(Vector2.ZERO, screens.size), 1.0) and near(zoom.region, lobby.backdrop.shown_region()),
			"the picture ends exactly where the lobby draws it")
	await wait(ScreenManager.ZOOM_REVEAL_TIME + 0.2)
	check(screens.current_screen() == &"lobby" and lobby.visible and is_equal_approx(lobby.modulate.a, 1.0), "the lobby rests, fully shown")
	check(screens.get_node_or_null("Zoom") == null and not screens._blocker.visible, "the picture is gone and clicks work again")

	print("# Back shrinks the lobby into the card again")
	var back_to := card.thumb_global_rect()
	lobby.request_back.emit()
	await process_frame
	zoom = screens.get_node_or_null("Zoom") as GameBackdrop
	check(zoom != null and zoom.texture == picture and near(zoom.get_global_rect(), Rect2(Vector2.ZERO, screens.size), 1.0),
		"the picture fills the window, under the lobby")
	check(zoom != null and zoom.get_index() < lobby.get_index() and lobby.visible and screens._blocker.visible,
		"...while the lobby's buttons fade off it (clicks blocked)")
	await wait(ScreenManager.ZOOM_REVEAL_TIME * 0.5)
	check(lobby.modulate.a < 1.0 and lobby.modulate.a > 0.0, "half way through the fade (alpha %.2f)" % lobby.modulate.a)
	await wait(ScreenManager.ZOOM_REVEAL_TIME * 0.5 + ScreenManager.ZOOM_TIME * 0.5)
	check(title.visible and not lobby.visible, "then the title is underneath and the lobby is gone")
	if is_instance_valid(zoom):
		check(zoom.get_index() > title.get_index() and zoom.size.x < screens.size.x and zoom.size.x > back_to.size.x,
			"...and the picture is shrinking over it (%.0f px)" % zoom.size.x)
	await wait(ScreenManager.ZOOM_TIME * 0.5 - 0.05)
	if is_instance_valid(zoom):
		check(near(zoom.get_global_rect(), back_to, 30.0) and near(zoom.region, card.backdrop_region(), 0.05),
			"it lands on the card, showing what the card shows")
	await wait(0.3)
	check(screens.current_screen() == &"title" and title.visible and not lobby.visible, "the title rests")
	check(screens.get_node_or_null("Zoom") == null and not screens._blocker.visible and is_equal_approx(lobby.modulate.a, 1.0),
		"the picture is gone, clicks work, the lobby is put back as it was")

	print("# a game without a backdrop still slides down, and back to the right")
	title.card_for(&"card_chess").pressed.emit()
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(screens.get_node_or_null("Zoom") == null and lobby.position.y < 0.0, "no zoom: the lobby drops in from the top")
	await wait(ScreenManager.SLIDE_TIME)
	lobby.request_back.emit()
	await wait(ScreenManager.SLIDE_TIME / 2.0)
	check(screens.get_node_or_null("Zoom") == null and lobby.position.x > 0.0, "Back: no zoom, the lobby leaves to the right")
	await wait(ScreenManager.SLIDE_TIME)

	print("# interrupted zooms settle cleanly")
	main._show_title()
	card.pressed.emit()
	await wait(ScreenManager.ZOOM_TIME / 3.0)
	lobby.request_back.emit()   # Back (or Escape, a lost connection...) mid-zoom
	await wait(ScreenManager.ZOOM_REVEAL_TIME + ScreenManager.ZOOM_TIME + 0.2)
	check(screens.current_screen() == &"title" and title.visible and not lobby.visible, "leaving mid-zoom lands on the title")
	check(screens.get_node_or_null("Zoom") == null and not screens._blocker.visible and is_equal_approx(lobby.modulate.a, 1.0),
		"nothing is left behind (no picture, no blocker, the lobby not half faded)")
	card.pressed.emit()
	await wait(ScreenManager.ZOOM_TIME + ScreenManager.ZOOM_REVEAL_TIME * 0.5)
	main._start_local_game()   # Play Local while the lobby is still fading in
	await wait(ScreenManager.SLIDE_TIME + 0.15)
	check(screens.current_screen() == &"game" and main.game_screen.visible and not lobby.visible, "starting a match mid-fade lands in the game")
	check(screens.get_node_or_null("Zoom") == null and is_equal_approx(lobby.modulate.a, 1.0), "...and the zoom is cleaned up")
	main._leave_match()
	await wait(ScreenManager.SLIDE_TIME + 0.15)

	print("# with transitions off (headless tests) it is an instant swap")
	screens.transitions_enabled = false
	card.pressed.emit()
	check(screens.current_screen() == &"lobby" and lobby.visible and not title.visible and screens.get_node_or_null("Zoom") == null,
		"the lobby appears at once")
	lobby.request_back.emit()
	check(screens.current_screen() == &"title" and title.visible and not lobby.visible and screens.get_node_or_null("Zoom") == null,
		"...and goes at once")

	print("# the lobby shows your animal, and you play as it")
	for game_descriptor: GameDescriptor in [middle, chess]:
		main._open_game(game_descriptor)
		var shown_icon := lobby._seat_icon(0)
		check(PlayerInfo.ICON_PATHS.has(shown_icon.resource_path), "%s: the lobby shows an animal, not a disc (%s)" % [game_descriptor.id, shown_icon.resource_path.get_file()])
		main._start_local_game()
		check(main.controller.look.icon(0) == shown_icon, "%s: Play Local deals you the same animal" % game_descriptor.id)
		main._leave_match()
		main._open_game(game_descriptor)
		shown_icon = lobby._seat_icon(0)
		main._start_bot_game()
		check(main.controller.look.icon(0) == shown_icon, "%s: so does Play vs Bot" % game_descriptor.id)
		main._leave_match()
	var seeds := {}
	for i in 6:
		main._open_game(middle)
		seeds[lobby._look.icon_order.duplicate()] = true
		main._show_title()
	check(seeds.size() > 1, "each visit to the lobby rolls afresh (%d different deals in 6 visits)" % seeds.size())
	main._open_game(middle)
	var kept := lobby._seat_icon(0)
	main._join_failed("No room with that code.", true)   # a code typed in the lobby didn't work: back to the same lobby
	check(lobby._seat_icon(0) == kept, "coming back to the lobby after a bad code keeps your animal")
	main._show_title()

	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
