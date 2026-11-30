class_name GameDescriptor
extends Resource
## Everything the shell (title screen, options, lobby) needs to know about a
## game, and nothing heavy. A descriptor holds the *paths* of the game's rules
## and screen, never the loaded scripts, scenes or textures, so having 50 games
## installed costs 50 tiny resources at startup. A game's code and art load when
## someone actually starts it. (Godot keeps a game's scripts, and anything they
## preload(), in memory after the match ends; art that a game load()s into its
## screen instead goes away with the screen. See README, "Memory".)
##
## One lives in each game's folder as `games/<id>/game.tres`; GameRegistry finds
## it there. See games/template_game for a complete example.

@export var id: StringName = &""
@export var title: String = ""
## Shown under the title when the game is selected on the title screen.
@export_multiline var description: String = ""
## Small picture for the game picker (about 320x240; bigger just wastes memory). A game with a backdrop has a
## close-up of it here, cut by tools/make_thumbnail.py from `thumbnail_region`.
@export var thumbnail: Texture2D
## The game's backdrop: a full-screen picture (16:9, about 1920x1080) that its lobby is drawn on. Opening the game
## zooms from the thumbnail into it (GameBackdrop). A path, so it loads only when the game is opened. Empty: the
## plain lobby, and the lobby slides in as usual.
@export_file("*.png", "*.jpg", "*.webp") var backdrop_path: String = ""
## The part of the backdrop the thumbnail is a close-up of, in fractions of the picture (position and size, 0..1).
## Make it about the shape of the picker's picture frame (178x108, so width / height in pixels about 1.65), then run
## `python tools/make_thumbnail.py games/<id>`. The zoom starts from exactly this part.
@export var thumbnail_region: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)
## Where the lobby's title and buttons stand on the backdrop, as a fraction of the page's width: 0.5 is the middle;
## less moves them left, into the open space of a picture whose art is on the right. Only used with a backdrop.
@export_range(0.0, 1.0) var backdrop_content_x: float = 0.5
## The game's title as artwork (a logo with a transparent background, about 4 times as wide as tall, about 1350 px
## wide). The lobby shows it in place of the title text. Empty: the title in text.
@export_file("*.png", "*.webp") var title_image_path: String = ""
## Free-form labels the picker's search box matches ("cards", "bluffing", ...).
@export var tags: PackedStringArray = PackedStringArray()
## Lower numbers come first in the picker; ties are sorted by title.
@export var sort_order: int = 100
## False hides the game from the picker (templates, work in progress). It can
## still be started from code and from tests.
@export var listed: bool = true

@export_file("*.gd") var logic_path: String = ""
@export_file("*.tscn") var screen_path: String = ""

@export_range(1, 64) var min_players: int = 2
@export_range(1, 64) var max_players: int = 2
## Players used the first time the game is played. 0 means min_players.
@export_range(0, 64) var default_players: int = 0
@export var supports_online: bool = true
## The script (a BotBrain subclass) that plays this game's bots. Empty: the game has no bots.
@export_file("*.gd") var bot_path: String = ""

var _schema: SettingsSchema
var _warming: bool = false   # a background load of the screen is in flight or finished but not collected


# --- Loading on demand ------------------------------------------------------------------

func logic_script() -> GDScript:
	return load(logic_path) as GDScript


func create_logic() -> GameLogic:
	return logic_script().new() as GameLogic


## Starts loading the screen scene (and the textures it references) on a background thread, so
## that starting the match doesn't stall on it. The lobby calls this: the players are about to
## start the game. It costs nothing if the match never starts (see cool_down).
func warm_up() -> void:
	if _warming or screen_path == "":
		return
	if ResourceLoader.load_threaded_request(screen_path) == OK:
		_warming = true


## The players went back without starting: let go of what warm_up loaded (when it has finished;
## a load still in progress is picked up by the next instantiate_screen or cool_down). Godot
## keeps a threaded load's result until somebody collects it, so this is what keeps the memory
## promise in the notes above.
func cool_down() -> void:
	if _warming and ResourceLoader.load_threaded_get_status(screen_path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		_warming = false
		ResourceLoader.load_threaded_get(screen_path)


## Loads the screen scene (and so its textures) now, or collects it if warm_up already started
## loading it. Nothing here keeps it.
func instantiate_screen() -> GameScreenBase:
	var scene: PackedScene
	if _warming:
		_warming = false
		scene = ResourceLoader.load_threaded_get(screen_path) as PackedScene   # waits if still loading
	if scene == null:
		scene = load(screen_path) as PackedScene
	return scene.instantiate() as GameScreenBase


## The game's options, plus the framework's own "players" option. Loads the
## rules script (small, no textures) the first time it is asked for.
func settings_schema() -> SettingsSchema:
	if _schema == null:
		_schema = SettingsSchema.new()
		_schema.add_players(min_players, max_players, effective_default_players())
		if supports_bots():
			_schema.add_bot_level()
		_schema.append(logic_script().call(&"settings_schema") as SettingsSchema)
	return _schema


# --- Backdrop -----------------------------------------------------------------------------

func has_backdrop() -> bool:
	return backdrop_path != "" and ResourceLoader.exists(backdrop_path)


## The backdrop picture, loaded now (Godot keeps one copy while anything holds it), or null if the game has none.
func load_backdrop() -> Texture2D:
	return load(backdrop_path) as Texture2D if has_backdrop() else null


## The title artwork, loaded now, or null if the game has none (its title is written out instead).
func load_title_image() -> Texture2D:
	return load(title_image_path) as Texture2D if title_image_path != "" and ResourceLoader.exists(title_image_path) else null


# --- Players ------------------------------------------------------------------------------

func effective_default_players() -> int:
	return clampi(default_players if default_players > 0 else min_players, min_players, max_players)


func supports_bots() -> bool:
	return bot_path != "" and ResourceLoader.exists(bot_path)


func supports_player_count(count: int) -> bool:
	return count >= min_players and count <= max_players


## "2 players", "3-6 players", "1 player".
func players_text() -> String:
	if min_players == max_players:
		return "%d player%s" % [min_players, "" if min_players == 1 else "s"]
	return "%d-%d players" % [min_players, max_players]


# --- Searching ----------------------------------------------------------------------------

## True if `query` (case-insensitive, any word) appears in the title or a tag.
func matches_search(query: String) -> bool:
	var words := query.strip_edges().to_lower().split(" ", false)
	if words.is_empty():
		return true
	var haystack := (title + " " + " ".join(tags)).to_lower()
	for word in words:
		if not haystack.contains(word):
			return false
	return true


# --- Checking ------------------------------------------------------------------------------

## Problems that would stop this game from running, as readable sentences.
## Empty means fine. `deep` also loads the rules script to check it is a GameLogic
## (the registry skips that at startup to stay light; the conformance test doesn't).
func problems(deep: bool = true) -> PackedStringArray:
	var found := PackedStringArray()
	if id == &"":
		found.append("has no id")
	if title == "":
		found.append("has no title")
	if min_players < 1 or max_players < min_players:
		found.append("has an impossible player range (%d-%d)" % [min_players, max_players])
	if logic_path == "" or not ResourceLoader.exists(logic_path):
		found.append("logic_path '%s' doesn't exist" % logic_path)
	if screen_path == "" or not ResourceLoader.exists(screen_path):
		found.append("screen_path '%s' doesn't exist" % screen_path)
	if bot_path != "" and not ResourceLoader.exists(bot_path):
		found.append("bot_path '%s' doesn't exist" % bot_path)
	if title_image_path != "" and not ResourceLoader.exists(title_image_path):
		found.append("title_image_path '%s' doesn't exist" % title_image_path)
	if backdrop_path != "" and not ResourceLoader.exists(backdrop_path):
		found.append("backdrop_path '%s' doesn't exist" % backdrop_path)
	if not Rect2(0.0, 0.0, 1.0, 1.0).grow(0.001).encloses(thumbnail_region) or not thumbnail_region.has_area():
		found.append("thumbnail_region %s isn't a part of the backdrop (fractions from 0 to 1)" % thumbnail_region)
	if found.is_empty() and deep:
		var script := logic_script()
		if script == null or not script.can_instantiate() or not (script.new() is GameLogic):
			found.append("logic_path doesn't point at a GameLogic subclass")
		elif not script.has_method(&"settings_schema"):
			found.append("its logic has no settings_schema()")
	return found
