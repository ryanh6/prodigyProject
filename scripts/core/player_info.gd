class_name PlayerInfo
extends RefCounted
## Names, colours and icons for players, for games. Player ids start at 0; a game with 20 players just
## asks for color(0) ... color(19).

## Twenty colours that stay distinguishable from one another (and from the
## cream table background) when shown side by side.
const COLORS: Array[Color] = [
	Color("#d9453b"), Color("#2f78c4"), Color("#3b9e4b"), Color("#e8a317"), Color("#8a4fc2"),
	Color("#16a3a3"), Color("#e8703a"), Color("#c24f93"), Color("#6b7a2a"), Color("#4a4fb8"),
	Color("#a8472b"), Color("#2b8a6e"), Color("#b8860b"), Color("#7a5a3a"), Color("#d46a8f"),
	Color("#3a6a8a"), Color("#8f8f2a"), Color("#5a3a8a"), Color("#c26a1a"), Color("#2a2a2a"),
]
## The 18 animal icons, in the order the lobby's animal picker shows them. MatchLook deals them out so that nobody
## in a match shares one. Saved picks are kept by animal, not by place here (PlayerProfile), so reordering is safe.
const ICON_PATHS: Array[String] = [
	"res://assets/shared/players/lion.png",
	"res://assets/shared/players/ox.png",
	"res://assets/shared/players/wolf.png",
	"res://assets/shared/players/deer.png",
	"res://assets/shared/players/hare.png",
	"res://assets/shared/players/ram.png",
	"res://assets/shared/players/panther.png",
	"res://assets/shared/players/bear.png",
	"res://assets/shared/players/boar.png",
	"res://assets/shared/players/koala.png",
	"res://assets/shared/players/bat.png",
	"res://assets/shared/players/otter.png",
	"res://assets/shared/players/lynx.png",
	"res://assets/shared/players/fox.png",
	"res://assets/shared/players/raccoon.png",
	"res://assets/shared/players/rhino.png",
	"res://assets/shared/players/elephant.png",
	"res://assets/shared/players/hippo.png",
]

## Each animal's own colour (its suit), measured from the icon art, in the order of ICON_PATHS. The score's
## gradient ends in it (ScoreStyle), so a player's points carry the colour of their animal.
const ICON_COLORS: Array[Color] = [
	Color("#f03b17"),   # lion
	Color("#df151d"),   # ox
	Color("#052eae"),   # wolf
	Color("#147d3b"),   # deer
	Color("#860a7e"),   # hare
	Color("#dcb142"),   # ram
	Color("#5f2483"),   # panther
	Color("#994d33"),   # bear
	Color("#eb567d"),   # boar
	Color("#308e35"),   # koala
	Color("#243663"),   # bat
	Color("#0c9ca6"),   # otter
	Color("#ce9e70"),   # lynx
	Color("#e96817"),   # fox
	Color("#8c1128"),   # raccoon
	Color("#4aaaf1"),   # rhino
	Color("#cf74f4"),   # elephant
	Color("#6cd2a4"),   # hippo
]

static var _disc_cache: Dictionary = {}
## Seats the current match gives to bots (set by the controller): they are called "Bot 3", not "Player 3".
static var bot_seats: Array[int] = []
## Names the players of the current match picked in the lobby (set by the controller,
## GameController.set_player_profiles): seat -> name. A seat without one is "Player 3" / "Bot 3".
static var custom_names: Dictionary = {}


static func display_name(player_id: int) -> String:
	var chosen := str(custom_names.get(player_id, ""))
	if chosen != "":
		return chosen
	return default_name(player_id, bot_seats.has(player_id))


## The name a seat has when its player hasn't picked one: "Player 3", or "Bot 3" for a bot.
static func default_name(player_id: int, is_bot: bool = false) -> String:
	return ("Bot %d" if is_bot else "Player %d") % (player_id + 1)


static func color(player_id: int) -> Color:
	return COLORS[posmod(player_id, COLORS.size())]


## Animal icon number `index` (0 to ICON_PATHS.size() - 1).
static func icon_at(index: int) -> Texture2D:
	return load(ICON_PATHS[index]) as Texture2D


## The gold coin face made for the animal `icon` shows (assets/shared/coin_faces/<animal>-coin-face.png, a flat-topped
## sixteen-sided coin with its rim): the coin toss (TossCoin) shows these. Null for a texture that is not one of the
## animals (a coloured disc).
static func coin_face(icon: Texture2D) -> Texture2D:
	if icon == null:
		return null
	var index := ICON_PATHS.find(icon.resource_path)
	if index < 0:
		return null
	return load("res://assets/shared/coin_faces/%s-coin-face.png" % ICON_PATHS[index].get_file().get_basename()) as Texture2D


## Icon for a player when there is no match to roll one for (tests, previews):
## the animals in order, then coloured discs.
static func icon(player_id: int) -> Texture2D:
	if player_id >= 0 and player_id < ICON_PATHS.size():
		return icon_at(player_id)
	return disc(color(player_id))


## The colour of the player shown by `texture`: an animal's own colour, or a disc's fill. Transparent when the
## texture is neither.
static func icon_color(texture: Texture2D) -> Color:
	if texture == null:
		return Color(0, 0, 0, 0)
	var index := ICON_PATHS.find(texture.resource_path)
	if index >= 0:
		return ICON_COLORS[index]
	for fill: Color in _disc_cache:
		if _disc_cache[fill] == texture:
			return fill
	return Color(0, 0, 0, 0)


## A filled circle with soft edges, drawn by the GPU (no image file).
static func disc(fill: Color) -> Texture2D:
	if not _disc_cache.has(fill):
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.9, 1.0])
		gradient.colors = PackedColorArray([fill, fill, Color(fill, 0.0)])
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(1.0, 0.5)
		texture.width = 128
		texture.height = 128
		_disc_cache[fill] = texture
	return _disc_cache[fill]
