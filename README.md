# Prodigy Project: Card Chess, Black and White, Gradation, Middle Race, Heavy 13, Cutline, Gem Market Exchange, Equation Tower (and room for 50+ more)

Godot 4.7 project: a shared shell (game picker, options, lobby, pause, local and online play) that
any number of games plug into. Run `scenes/main.tscn` (already the main scene).

## Layout

```
scripts/core/      The shell and framework (see ARCHITECTURE.md): Main's screens, controllers, GameDescriptor / GameRegistry,
                   settings/ (SettingsSchema, GameSettings, SettingsStore), PlayerInfo, shared widgets
                   (LiftButton; PlayingCard, GameTile, GameBlock / GameBlockButton, GameChip: the one card,
                   tile, block and chip every game's pieces are made from; GameTimer, TimerDial, Buzzer: the game
                   clock, its stopwatch face and the buzzer, for any game that races against time or each other)
scripts/net/       NetworkController: online play for any number of players (ENet)
scenes/core/       The shell's scenes (title screen, game card, options, lobby, pause, ...)
games/<id>/        ONE FOLDER PER GAME. Everything a game owns lives here:
    game.tres        its GameDescriptor (title, picture, players, paths): the only thing the shell reads
    thumbnail.png    picture for the picker (about 320x240)
    logic/ ui/ scenes/ assets/ data/    the rules, screens, art, game data
    tests/           test_*.gd files: found and run automatically
assets/shared/     Art used by every game: backgrounds/ (one is picked per match) and players/ (18 animal icons, dealt out so nobody shares one)
tests/             Framework tests, and tests/run_all.sh
tools/             new_game.py (scaffold a game), shrink_art.py (resize artwork)
```

Existing games: `games/card_chess`, `games/black_and_white`, `games/middle_race`, `games/heavy_load_13`, `games/cutline`, `games/gem_market_exchange`, `games/equation_tower`. `games/template_game` is a complete
working example for 2-20 players (hidden from the picker: `listed = false`).

## Adding a game

```
python tools/new_game.py tic_tac_toe "Tic Tac Toe" --min 2 --max 2
```

This copies the template into `games/tic_tac_toe/` as a game that already runs, with a starter
test. There is **no list to edit**: the registry finds every `games/*/game.tres`. Then:

1. Edit `game.tres`: description, tags, a thumbnail, and `listed = true` when it is ready.
2. Replace the rules in `logic/` (a `GameLogic` subclass: `start_match`, `validate`, `execute`,
   `to_dict`, `from_dict`) and the screen in `ui/` (extends `GameScreenBase`).
3. Declare options in `static func settings_schema()` on the rules class (below).
4. Put art in `assets/` and run `python tools/shrink_art.py games/<id>/assets --max-height N`
   (stored size about 2-3x the largest size shown on the 1280x720 canvas).
5. `tests/run_all.sh /path/to/godot`. The framework test already checks every game (descriptor valid,
   starts at its smallest and largest player count, snapshot round-trips, screen builds and binds).

The title screen, options, lobby, pause menu, and local and online play need no changes.
If players have secrets, override the hidden-information hooks in `GameLogic` (see Black and White).

### Descriptor fields (`game.tres`)

`id` (same as the folder), `title`, `description`, `thumbnail`, `tags` (searchable), `sort_order`
(lower first), `listed`, `logic_path`, `screen_path`, `min_players`, `max_players`, `default_players`,
`supports_online`, `bot_path` (a `BotBrain` script; empty means no bots, see "Bots"), and optionally
`backdrop_path`, `thumbnail_region`, `backdrop_content_x`, `title_image_path` (see below). A descriptor holds *paths*, so the shell never loads a game's code or art until
someone plays it.

### Backdrop and thumbnail

A game can have a full-screen **backdrop** picture (16:9). Its lobby is drawn on it, its picker thumbnail is a
close-up of it, clicking it in the picker zooms from the thumbnail into the full picture, and Back shrinks the
picture into the thumbnail again (Middle Race and Gem Market Exchange have one).
In `game.tres`:

```
backdrop_path = "res://games/<id>/assets/backdrop.png"
thumbnail_region = Rect2(0.545, 0.11, 0.455, 0.49)   # the close-up: x, y, width, height as fractions of the picture
backdrop_content_x = 0.3                             # where the lobby's buttons go (0.5 = middle), if the art is on one side
title_image_path = "res://games/<id>/assets/title.png"   # optional: the title as a logo (transparent, about 4:1)
```

then `python tools/make_thumbnail.py games/<id>` cuts `thumbnail.png` from the region. Details: ARCHITECTURE.md,
"The backdrop".

## Settings: every game owns its options

A game declares its options once, on its rules class:

```gdscript
static func settings_schema() -> SettingsSchema:
    return SettingsSchema.new() \
        .add_best_of() \
        .add_choice(&"board_size", "Board size", [5, 7, 9], 5, "How big the board is.", "%d x %d") \
        .add_turn_order() \
        .section("Display") \
        .add_bool(&"show_hints", "Show hints", true)
```

From that the framework generates the options screen, saves values per game (`user://settings.cfg`,
one section per game), validates them (a damaged file or a hostile network message becomes defaults),
and sends the host's choices to online guests. In the rules, read them with
`settings.get_bool(&"show_hints")`, `get_int(...)`, `get_value(...)`; an unknown key is a loud error,
not a silent `null`. Kinds: `add_bool`, `add_choice`, `add_int`. Presets shared by several games:
`add_best_of()`, `add_turn_order()`, `add_turn_timer()`. The framework adds `player_count` itself (a "Players" option
appears automatically when `min_players < max_players`).

### Turn timer (every turn-based game)

Card Chess, Black and White, Middle Race, Heavy 13, Cutline and Gem Market Exchange all have the same two options:
**Turn timer** (off by default) and, under it once it is on, **Time per turn** (10 seconds to 5 minutes). A gold line
along the bottom of the screen shows the time left (the whole width at the start, halfway at half the time, red in the
last 10 seconds). The clock starts once the last move has finished animating, so nobody loses time to an animation.
When it runs out, the host's clock decides (so online everyone agrees), a "Time's up" notice says who ran out and what
happened instead, and the game moves on:

| Game | Default time | Out of time |
| --- | --- | --- |
| Card Chess | 1 minute | Draft: the cards are dealt at random. Play: the turn is skipped (no move, no card used); a throne held through that turn still wins |
| Black and White | 30 seconds | A random tile from their hand is placed for them (its number stays secret, as usual) |
| Gradation | 1 minute | Numbering: whoever hasn't finished gets random legal numbers. Placing: a random tile from their hand is placed for them |
| Middle Race | 1 minute | Every decision is timed (drafting a role, a turn, each ability decision). The ability is skipped where skipping is allowed; otherwise a random available action is made for them |
| Heavy 13 | 30 seconds | Picking: everyone not locked in gets a random card and chip (the clock restarts whenever someone locks in; on a shared device only the player picking now). Placing: their cube is placed without passing, a rainbow chip on the lightest scale |
| Cutline | 30 seconds | Bidding: they bid 0 (on a shared device only the player bidding now). Setting the order: round the table from the bid winner. Placing: their card(s) for this turn go into random open groups |
| Gem Market Exchange | 1 minute | No swap: everyone keeps their card and the turn passes |

Random choices come from the match's own random numbers, so a replay makes exactly the same ones. Equation Tower is
real-time (its phases have clocks of their own), so it has no turn timer.

## Players: 1 to 64, not just two

* A match has `settings.player_count` players, ids `0 .. count-1`. Commands carry the acting player's
  id, and `validate(command, actor_id)` decides if it is allowed.
* **Online**: the host is player 0; guests become 1, 2, ... in join order. The lobby shows
  "Players: 3 / 6". Nothing starts by itself: every player, the host
  included, presses **Ready**, and then the host presses **Start** (once the game's `min_players` are
  there and everyone is ready). Between rounds only the host (Player 1) clicks the round summary to
  continue; the other players see "Waiting for Player 1..." and follow. Late joiners are refused after
  the start. Hidden information works per player: the host sends each player only `events_for_player`.
* `PlayerInfo` gives any number of players a name, a distinct colour (20 defined) and an icon (the four
  characters with artwork, then a coloured disc), and `PlayerBadge` shows them.
* `GameController.player_count` / `local_player_id` are available to screens (`-1` = shared device).

## Memory and startup

Startup loads one small descriptor (and a ~100 KB thumbnail) per game; no game code or art loads until
that game is played. Godot then keeps a played game's scripts, and anything they `preload()`, in memory
for the rest of the session. For big textures, prefer `load()` inside the screen (freed with it) over
`preload()` in a script. **Export with "Export all resources in the project"** (Godot's default): games
are found by folder and loaded by path string, which "selected scenes + dependencies" export mode would
not include.

The lobby calls `GameDescriptor.warm_up()` for the selected game, which loads that game's screen scene
(and the textures it references) on a background thread while the players gather; starting the match
collects it, and leaving the lobby without starting calls `cool_down()` so nothing stays in memory.

### Black and White

Both players hold tiles 0-8 (even = black, odd = white). Each round both place one tile
face down, taking turns; the second player to place sees the *colour* of the first tile.
The higher number wins the round, equal numbers tie, and tiles are never revealed. First
to a majority of the rounds (5 of 9) wins. The loser of a round places second in the next
round (a tie changes nothing), and round 1 can be a coin toss - both are options.

Two rules I chose where the brief didn't say: after all nine rounds, whoever won more
rounds wins the match (equal wins is a draw); and a tie leaves the turn order unchanged.
Both live in `BlackWhiteGame._match_result()` / `_begin_next_round()`.

**Secrets.** Which number a player placed is private. `BlackWhiteGame` can run as a
"full" copy (the host, local play, tests) or as a copy limited to one player
(`set_viewer`), which never learns the other player's numbers. Online, the host runs the
rules and sends each player only the events they may see (`events_for_player`); the
guest's copy applies them (`apply_events`). Card Chess has no secrets, so it keeps using
the simpler "everyone replays the same command" sync. `GameLogic` has the hooks, and
`NetworkController` uses whichever the game asks for.

**One shared device.** Black and White's hot-seat play has no "pass the device" screen: the
hand shown simply follows whose turn it is, and while the round summary is up no tile
numbers are shown at all.

**Layout.** Like Card Chess: each player is an icon with their tiles directly underneath, in two
rows (white tiles 1 3 5 7 on top, black tiles 0 2 4 6 8 below). The opponent's row uses the same
grouping, so it reads as "four white, five black" with gaps as tiles are played. The score, status,
history strip and the two slots sit between the players. In portrait both players are along the bottom.

**Round history.** The strip of earlier rounds can be turned off in Options ("Show round history")
for players who want to rely on memory. The host's choice applies to the whole online match.

**Code**, under `games/black_and_white/` (see `ARCHITECTURE.md`):

```
logic/black_white_game.gd   BlackWhiteGame: turns, round and match results, event filtering and sync
logic/player_state.gd       BlackWhitePlayer: one player's hand, score, colour counts and placement
ui/game_screen.gd           screen composition, responsive layout, hot-seat cover, event playback
ui/player_panel.gd          portrait + hand; the screen says whether numbers may be shown
ui/tile_hand_view.gd        tile arrangement and selection  (tile_view.gd: one tile)
ui/board_view.gd            the two placement slots         (slot_view.gd: one slot)
ui/round_history.gd         the strip of earlier rounds
scenes/                     one .tscn per component above; game_screen.tscn instances them
```

**Tiles.** See `games/black_and_white/assets/tiles/README.txt`. The hidden (colour-only) tiles for opponents
are derived from your artwork and can be replaced.


### Black and White and Gradation: shuffle tiles and three players

**Shuffle tiles** (option, off by default). Your tiles lie in a random order of colours instead of grouped, and your
opponent sees exactly which spot each of your tiles is played from. The colour at each spot is public (rolled per
match, `layout`), but which number sits where is decided by your own screen and never leaves your device
(`_arrangements` in each game's screen), so the spot tells nobody anything; a `place` command carries the
`position`. A bot, or the turn timer, picks any spot of the right colour, and your screen swaps its numbers so the
tile leaves from the spot everyone saw. Without the option the spot is always the last free tile of that colour.

**Three players** ("Players" option: 2 or 3). Winner stays on: two players play a full match while the third waits,
then the winner plays whoever waited, until somebody wins two matches in a row. A drawn match is played again by the
same two (streaks are kept). The waiting player watches with only public information (colours, scores, and in
Gradation the revealed numbers). Between matches an overlay says who won, the streak and who plays next; the host's
click starts it, and in Gradation everyone at the table numbers their tiles again. The rules work by **side** of the
table (0 and 1), and `table` says which seat sits at each side, so with two players nothing changed
(`table == [0, 1]`). Events: `duel_ended` (a match is over), `duel_started` (the next one), and `match_ended` only
for the champion. Tests: `games/<id>/tests/test_three_players.gd`.

### Gradation

Black and White's cousin (`games/gradation`, reusing its tile art). Each player has seven tiles in a gradient:
black, dark grey, light grey, white, light grey, dark grey, black. Before round 1 both players secretly choose
seven numbers from 0 to 9, each at most twice, adding up to at most 30 (the numbering overlay,
`GradationNumberingOverlay`: twenty number cards, two of each, played onto the tiles, each flying onto its tile and
fading away to leave its number; on a shared device one player after the other). The numbers are sorted and laid on the
tiles in that order, so one black tile holds the lowest number and the other the highest, and white the middle one.
Then it plays like Black and White: take turns placing a tile face down, the second sees the first one's colour,
the higher number wins and a tie is a tie. Unlike Black and White, **both numbers are revealed once the round is
decided** (the tiles flip over and the history strip shows them). First to 4 of the 7 rounds wins; after all seven,
more wins wins and equal is a draw. Same turn-order options and round history toggle as Black and White.

A tile is a slot (0-6, gradient order); `place` names the slot, and until the round is decided the other player is
told only its colour, not which of their two same-coloured tiles it was. Both hands are shown in the gradient order
(black, dark, light, white, light, dark, black). The opponent's tiles show only colours, and when one tile of a colour
has been played it is always the right-hand one of that colour that disappears, so the gap never says which was played. The art (`assets/tiles/`) is rebuilt from Black and White's by
`tools/make_gradation_tiles.py`; the 9 is its 6 upside down.

### Middle Race

A race for **10 or 11 players** (the "Players" option; 11 by default). Everyone picks a unique role from 13, and
each role has its own ability. Turns run in role order. On your turn you play one move card forward
(Quick can also play backward while its ability is active; Reset never can, its ability triggers when another racer moves it back). **First and last place lose;
everyone between them is safe.**

Locally the screen highlights whose move or reaction is next. Online, the host opens the chosen number
of seats (or starts early with **Start** once 10 have joined and are ready), and each player picks a role in seat
order by clicking its piece. The host resolves all moves and role effects. All hands are public, locally
and online, and sit beneath their owner's portrait. Select a card in the acting player's hand, then choose
its legal action. Delete picks the card to keep directly from the target player's hand.

The turn owner's enlarged panel stays centre-left through all reactions, and is absent from the roster
while it is there. Pending ability owners appear to its right in resolution order as full-size *copies* of
their panels (same portrait size as the turn owner), so the real panel stays in the roster and both show
the same hand; the turn owner's own ability gets a copy in the queue too. An ability's target is shown as a
queue copy while it is being chosen. Inactive portraits are faded, and a padlock-and-chains symbol marks the player
whose ability Silence has disabled. Track pieces keep their size in crowded spaces and overlap in
cascades of up to six.

Code, all under `games/middle_race/` (see `ARCHITECTURE.md` for how the pieces fit):

```
logic/middle_race_game.gd   match and turn coordination (the GameLogic): turns, drafting, abilities
logic/board.gd              MiddleRaceBoard: racers, positions, occupancy, movement, finish order
logic/racer.gd              one racer's state and hand operations
logic/reaction.gd           typed pending ability decisions
logic/roles.gd              role names, rules text
ui/middle_race_screen.gd    input, playback sequencing, wiring of the components below
ui/track_view.gd            drawing assets/gameBoard.png as the track, laying out and animating pieces over its cells
ui/piece_view.gd            one token: artwork (kept at its own proportions, see assets/tokens/README.txt) and highlight
ui/player_panel.gd          a racer's portrait, mute marker and hand
ui/hand_view.gd             a row of move cards (selection, sizing)
scenes/game_screen.tscn     the page layout; instances the scenes below
scenes/{track_view,piece_view,player_panel,hand_view}.tscn
scenes/move_card.tscn       one move card (a PlayingCard, scripts/core/playing_card.gd)
```

Commands and snapshots are dictionaries at the controller boundary; pending decisions serialize to a
plain snapshot format. Middle Race has no secrets, but it uses the host-authoritative event sync
(`uses_event_sync`), because one command can cause a chain of automatic effects that every player needs to
watch in the same order: each result carries ordered presentation `steps`.

Movements play in order, with the card's movement shown before automatic effects. The ability owner's
panel is promoted for each effect. Pieces slide for 0.55 seconds, then a 1.25-second reading pause, and
input stays locked until the queued presentation finishes (`movement_duration`, `reading_pause` and
`ability_intro` are exported on the screen). Online peers get the same ordered steps, and a replacement
snapshot cancels outdated playback.

The table uses space 0 as a shared staging area and space 30 as the goal; moves stop at those
boundaries. Push and Union apply on the numbered track. Union pulls once per card turn, and an ability
cannot trigger itself through a chain. Gravity can pull racers from either side. If Push sends several
racers to the goal in one move, role order breaks the tie. A finish is final, and the sole remaining
racer is placed last automatically.

Options: 8 to 13 racers; the order of play (standard role order Gravity, Reset, Push, Delete, Offer,
With, Union, One, Mirror, Copy, Jump, Silence, Quick; player order; or a random order rolled once from the
match seed and then fixed); and one "may skip their ability" switch per role except Jump and Quick (all on by
default). A skip is the `{"type": "react", "skip": true}` command (`{"type": "silence", "skip": true}` for
Silence, a normal move for Gravity). With a switch off, that ability is mandatory: Union then pulls
automatically and Gravity must pull whenever someone can be pulled. The chosen order and switches are part of
the snapshot so online guests offer the same actions as the host.

Its card art is stored at 181x256 (shown at most about 30x43), so it adds about 1.3 MB in total.

### Heavy 13

3 to 7 players (7 by default) share three scales: red, blue and green. Each player holds number cards 0-6 and
two coins each of red, blue, green and rainbow. Every round all players secretly pick one card and one coin,
then everything is revealed and cubes are placed in order: **rainbow coins first, then highest number first**,
ties broken clockwise from the starting token. The token goes to **the last player to receive penalty points** (until anyone has, it just moves one seat per round). A cube weighs its card's
number and goes on the scale matching its coin (a rainbow coin chooses any scale when its turn comes). If a
scale reaches **13 or more**, the player who just placed takes every *other* cube on it (their own stays) and
scores -1 per cube taken. A player may **pass** to place at the end of the round; passes are a stack, so the
last player to pass is the first of the passers to place. 14 rounds; everyone gets a fresh set of cards and
coins for the second half. Highest score (closest to zero) wins; equal top scores share the win. After round 14 the final results are shown on the same summary screen (titled with the winner, "Click anywhere to leave"). On the round summary, players are ranked by score; **among equal scores the player who most recently received penalty points ranks lower**, and the 7-player roster is drawn 3 on top, 4 below.

Rules I chose where the brief didn't say (all in `HeavyLoad13Game`):

* The second set of cards and coins is dealt at the **start of round 8**, because seven cards are used up
  by the end of round 7.
* Cubes **stay on the scales between rounds**. Option "Clear scales each round" empties them instead.
* A collapse leaves only the placing player's cube on that scale. Taken cubes are just counted (penalty), not kept.
* "Take other cubes" applies even if they weigh 0; every cube taken is -1.
* The remaining cards and coins of every player are public (they can be worked out from play anyway); only the
  current round's picks are secret until the last player locks in.
* The last passer left must place (passing again would change nothing). A coin that isn't rainbow only fits its
  own colour's scale.
* Options: "Random starting token" (otherwise Player 1 starts), "Clear scales each round".
* The token and the tie-break both come from `HeavyLoad13Game.penalty_stamps()` / `last_penalized()`, worked out from the round history, so they need no extra saved state.

**Secrets** use the same host-authoritative event sync as Black and White: a guest's copy only ever receives the
`pick_locked` events with other players' card and coin removed (`events_for_player`), then the public
`revealed` event. The host process must know everything to run the rules, and its screen never shows others' picks.
On one shared device a "pass the device" cover hides the table between players' picks.

```
logic/heavy_load_13_game.gd   HeavyLoad13Game: rounds, turn order, passing, collapses, events, hidden-info sync
logic/player_state.gd         HeavyLoadPlayer: cards, coins, score, locked flag, secret pick
logic/scale.gd                HeavyLoadScale: cubes, total, collapse
assets/cubes/                 number cube art (cube_0..6, cube_blank for a face-down locked pick)
scenes/ + ui/                 one scene + script per component: scale_view, cube_view, player_panel, pick_panel,
                              cube_button, coin_view, place_panel, action_bar; game_screen composes them
ui/heavy_load_13_screen.gd    wiring, input, hot-seat cover, secrecy decision, event log, round summary and final results
ui/heavy_load_style.gd        palette and StyleBox helpers
tests/test_components.gd      the two models and every scene component in isolation
tests/test_logic.gd           each rule, plus 100 randomized full matches (3-7 players): invariants, secrecy, snapshots
tests/test_ui.gd              a full 14-round hot-seat match through the real Main scene with real clicks
tests/test_flights.gd         a placed cube flying to its scale, a collapse's taken cubes flying to the player, resync
tests/test_online.gd          7 real ENet peers play a whole match; no guest ever holds another's pick
tests/screenshots.gd          renders frames (xvfb-run, see the other games)
```

### Cutline

Exactly **8 players**, four groups **A-D**. Each group has a **limit on the total value that counts** and a **limit on how many
cards it holds**; between them the groups hold exactly the **24 cards** of a round (for example group A: limit 25 and 8 cards).
Every player owns **two sets of cards 1-6** (twelve cards) and places **three a round**: **one card the first time round the
table, two cards the second time** (the second lap runs back the other way, 1..8 then 8..1). Cards go down **face down**: you can
see who put a card in which group (each card back is in its owner's colour), but not its number; you can see your own. When all 24
are down every card is **turned over** and each group is counted **from its highest card to its lowest**: a card that would push
the running total over the group's limit is **cut** and the count carries on with the next card. Equal values are counted in the
order they were placed. A surviving card scores by its value:

| value | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|
| points | 1 | 4 | 5 | 6 | 3 | 2 |

Example: limit 15 and cards 6, 6, 4, 1 -> the sixes count (12), the 4 is cut (it would make 16), the 1 counts (13).
Then the groups are emptied and a new round starts. **2, 3 or 4 rounds** (the "Rounds" option; with 4 every card is used). Highest
score wins; equal top scores share the win.

**Who places when** (the "Placement order" option):

* **Bid coins for the order (default).** Every player has **20 coins for the whole match**. Each round everybody bids in secret
  (a stepper, then "Place bid"); the **highest bid wins the right to decide the placement order** and pays what they bid. The winner
  then clicks the players in the order they should place. Ties are settled by a random draw. Coins left at the end are worth nothing.
* **New order every round**: a fresh random order each round.
* **Same order, new starting player**: Player 1..8 every round, but the player who starts moves along one seat.

Rules I chose where the brief didn't say (all in `CutlineGame`):

* **Group limits are re-rolled every round**: card capacities of 4-8 per group that always add up to exactly 24 (so the last
  placer always has room), and total limits of about 3 points a slot in round 1, tightening to about 2.3 in the last round. A always has the most
  cards and the highest limit, and both fall strictly down to D (the fixed board 23/8, 19/7, 14/5, 11/4 is what "Group
  limits: Same every round" uses).
* **The second lap runs backwards** (a snake), as in the first version. If you would rather it ran in the same order, change
  `CutlineGame.lap_order()`.
* **Winning bid is first-price**: only the winner pays, and pays their own bid.
* **Secrets.** A placed card's number is private to its owner until the round is counted, and a bid until all bids are in. Cutline
  now uses the framework's **event sync** (like Gem Market Exchange): the host runs the rules; every other peer is sent only the events
  it may see (`events_for_player`) and keeps a copy that knows only its own cards (`set_viewer`, `snapshot_for_player`, `_scrub`).
  A screen only ever draws a number on the back of the seat it may show (a shared device: whoever is up); spectators and replays see
  everything. Every counted card is public (`CutlinePlayer.played`), so an opponent's hand at the start of a round is always "twelve
  minus what they played". Bots play fair: they read only their own hand, own face-down cards, own coins and that public record,
  and guess the rest.
* Online, only the host (seat 0) may send `next_round`; guests follow it.

```
logic/cutline_game.gd   CutlineGame: setup, bidding, ordering, the 1+2 draft, limit rolling, counting, events and secrecy, snapshots
logic/group.gd          CutlineGroup: limit, capacity, cards; resolve_entries() is the counting rule (also used by bots)
logic/player_state.gd   CutlinePlayer: hand, this round's face-down cards, the played (public) cards, coins, bid and score
logic/cutline_bot.gd    CutlineBot: bids, orders and places (Monte Carlo look-ahead; Easy random, Medium, Hard with sensible opponents)
ui/cutline_screen.gd    wiring, input (bid / pick the order / card then group), event playback, the staged flip and count
ui/group_view.gd        a group as a row: letter, face-down chips, limit and cards     (chip.gd: one placed card, face down or up)
ui/bid_panel.gd         the secret-bid stepper     ui/order_panel.gd   Undo / Clear / Confirm while the winner picks the order
ui/seat_hand.gd         a player's hand under their roster portrait (own numbers, clickable on your turn; everyone else face-down)
                        the roster is the shared PlayerStrip: seats drawn in turn order, coins line; clickable while the order is chosen
scenes/                 one .tscn per component; game_screen.tscn lays the page out
tests/                  test_logic (rules, bidding, the 1+2 draft, secrecy), test_components, test_ui (a 4-round hot-seat match with
                        real clicks), test_hands (who sees which card), test_bots (incl. fair play), test_online (8 real ENet peers)
```

### Gem Market Exchange

Exactly **9 players** and a deck of **13 gem cards**: two amethysts (-4, -6), two diamonds (5, 6), two emeralds (5, 4), three sapphires (3, 3, 2) and four
rubies (2, 2, 1, 1). **Three rounds** (the **Rounds** option: 1 to 10). Each round the cards are dealt face down: one to each player, **three to the common zone**, one
to the discard. You may look **only at your own card**. In a **snake draft** (1..9, then 9..1) each player, on their turn,
**must swap their card with another player's** (no permission needed), **with one of the three common-zone cards, or with the
discard**: there is no passing. **A player holding an amethyst must swap it with another player.** Then everything is revealed:

* an **amethyst** or **diamond** scores the number printed on it;
* **emerald, sapphire and ruby** score their number **times the cards of the same gem in the common zone** (an emerald 4 with two emeralds
  in the common zone is 4 x 2 = 8; with none it is 0);
* **taking an amethyst from a player on your own turn is worth +3** (shown at the reveal).

Most points after the last round wins (equal top scores share the win).

**Adding cards.** The deck is every card in `GemMarketCards.CARDS`: add a card at the end of that list (never reorder it: saved
matches store card indices) and a picture `<kind>_<number>.png` in `assets/cards/` (until then it shows as a plain labelled card).
A round still deals one card per player, three to the common zone and one to the discard; any extra cards stay in the deck (its
count shows under it) until the next shuffle. Every round starts on screen with the shared deck animation: last round's cards fly
back in, the deck riffle-shuffles, and it deals in turn order (`CardDeck` and `CardDeckView`, see ARCHITECTURE.md).

**Turn timer** (option, off by default): every turn gets a time limit, one minute unless you pick another in "Time per turn"
(shown once the timer is on: 10 seconds to 5 minutes). A gold line along the bottom of the screen shows the time left (the whole
width at the start, halfway at half the time, red in the last 10 seconds). If the player up runs out of time they don't swap:
everyone keeps their card (an amethyst too) and the turn goes to the next player. The host's clock decides, so online every
player agrees.

**Cursed mode** (option, off by default): the discard becomes the **cursed zone**. At the reveal it is turned over right after the
common zone, and **a card of the same gem as the cursed card scores minus its number** instead (no multiplier): a cursed diamond 6
scores -6, a cursed emerald 5 scores -5, and a cursed amethyst's negative turns positive (-6 scores +6). Swapping with the cursed zone
works exactly like the discard, so the card you leave there decides the curse. The +3 for taking an amethyst is unchanged.

Rules I chose where the brief didn't say (all in `GemMarketExchangeGame`):

* **Swapping with the common zone or the discard** is a normal rule now (it used to be an option). You see the card you take; the
  card you leave goes there face down. An amethyst taken from the common zone or the discard earns no bonus (only taking one from a
  player does). Holding an amethyst, you can only swap with another player; the screen tells you why if you try anything else.
* **Who swapped with whom is public** (a log on screen); **which card moved is private.** A swapper sees the card they took; the
  player swapped with sees the card they were given; nobody else sees either. Everyone can always look at their own current card.
* **The +3 is for the act of taking** an amethyst from a player on your own turn (once per amethyst taken), so it stays yours even if you hand
  the amethyst on later. Being swapped onto never earns it.
* **Player 1 starts the snake in round 1; after that, whoever holds the -6 amethyst when a round ends starts the next one.** If the -6
  ended up in the common zone or the discard, nobody holds it and the same player starts again. (This replaced the old
  "Rotate the starting player" option.)
* **There is no passing**: every turn is a swap. On a shared device the player up sees their own card automatically once the table
  is still (never while the previous player's swap is crossing the table), and it turns face down the moment they swap. Online or
  against bots, your own current card is face up at all times, the reveal included.

**Hidden information, and how it is kept.** This is the framework's hidden-information path (event sync):

* The host runs the rules and knows everything. Every other peer is sent only the events it may see (`events_for_player`) and keeps
  a copy that knows **only its own player's card** (`set_viewer`, `snapshot_for_player`). A copy even scrubs anything it wasn't
  entitled to, so a stray event could not leak.
* The deal is secret, so it **cannot come from the match seed** (every peer has that and would deal the same cards, and guests
  re-run `start_match`). The deal happens in the host's `next_round` command, from a fresh random `deal_seed` that is recorded for
  replays but never leaves the host (event sync sends guests events, not commands). `start_match` itself deals nothing, so the screen
  of the host (or a local game) sends the first `next_round` when it opens; only the host seat (0) may.
* A spectator or a replay sees every card, like in the other hidden-information games.
* Bots run next to the host's full copy but play fair: they read only their own card, the public swap log and what they remember from
  their own swaps; they never read another player's card.

```
logic/gem_market_exchange_game.gd  GemMarketExchangeGame: turn order, validation, snake draft, events, per-player filtering, snapshots
logic/player_state.gd              GemMarketPlayer: a seat's card, bomb takes, score and what the last round gave it
logic/table.gd                     GemMarketTable: the common zone and the discard
logic/cards.gd                     GemMarketCards: the 13 cards, what a card is worth, the deal from a seed
logic/gem_market_exchange_bot.gd   GemMarketExchangeBot: samples where the unseen cards might be, plays the best option (Easy random, Medium and Hard with memory)
ui/gem_market_exchange_screen.gd   wiring, input (click a player or their card, a common card, the discard), what each viewer may see, the staged reveal, summary and results
ui/card_view.gd                    one card: back, face, empty, flip, optionally clickable   (gem_market_art.gd loads the card pictures and the back from assets/cards/)
ui/board.gd                        the game board (assets/board.png): common zone, discard, one card per player in turn order
(roster: the shared PlayerStrip)   the players at the bottom in turn order, each under their card on the board: icon, score, the reveal's result
ui/gem_market_style.gd  shared colours and styles
scenes/                            one .tscn per component; game_screen.tscn lays the page out
tests/                             test_logic (rules + secrecy through full matches), test_components (the models and every scene component),
                                   test_ui (a 3-round hot-seat match with real clicks), test_views (what each viewer may see), test_solo (a match
                                   against 8 bots), test_bots (incl. fair play), test_online (9 real ENet peers), screenshots
```

### Equation Tower

**2 to 6 players** (4 by default) and **16 blocks on four stands**. For each of four numbers (2, 3, 5 and 7) there is a plain
**purple** number, a **red** "+n", a **green** "−n" and a **yellow** "×n". The stands start out random. Each round shows a
**TARGET** number and a number of **FLOORS**: a finished tower is a stand holding exactly that many blocks, a purple number
on top and operators under it, that works out to the target **read from the top down with multiplication first** (BEDMAS:
7, +3, ×7, −3 is 7 + 3 × 7 − 3 = 25).

* **Buzz in.** Anyone who sees how to build it hits their **buzzer** (5 minutes, "Time to buzz in"). Nobody in time: a void round.
* **Declare.** Whoever buzzed says how many **moves** they need (20 seconds, or the buzz is withdrawn and the clock carries on).
* **Undercut.** Everyone else has **2 minutes** to buzz and declare **fewer**; each lower declaration restarts the clock, and anyone
  but the current lowest (the first declarer included) may undercut again.
* **Build.** The lowest declarer rearranges the stands in at most that many moves. A move is either **move** (pick up a block:
  it and everything on top of it go, in order, onto another stand) or **flip** (the picked block and everything above it, two or
  more, are turned over as one, reversing their order; a flip always starts from the top).
* **Score.** A finished tower on any stand ends the round at once: **+1**, or **+2 if the builder undercut someone** this round.
  Running out of moves or giving up: **−1** (**−2** for an undercut). **First to 7 points wins.**

Rules I chose where the brief didn't say (all in `EquationTowerGame`):

* **The stands carry over** from round to round ("New towers every round" deals fresh ones).
* A target is only chosen if it **can't be made in 0 or 1 moves** and the simple builder makes it in 2 to 7, from 1 to 99.
  Floors are 3 to 5 (random, or fixed by an option).
* Declarations are **0 to 15** moves. A 0 ends the bidding at once (nothing can be lower) and is judged straight away.
* The tower is **judged the moment it stands** (and when the moves run out), so there is no Done button, only **Give up**.
* **Building has no time limit** by default ("Time to build" adds one; when it runs out the tower is judged as it stands).
* Options: points to win (3, 5, 7, 10), floors, the three clocks, new towers every round, new numbers every round (four from
  2 to 9), and "Show stand totals" (what each stand works out to, on its "=" plate).

**Clocks are commands.** The rules can't see time pass, so each screen runs its own `GameTimer`s and the **host** (seat 0, or
the shared device) sends `{"type": "timeout", "serial": clock_serial}` when one runs out; a guest's timeout is refused, and a late
one is harmless because it must name the current `clock_serial`. So every peer and every replay agrees on when a phase ended.
No secrets: everyone runs the same commands (command sync) and the rounds are rolled from the match seed.

**Who may press what.** On one shared device every buzzer works (keys **1, 2, 3...** too) and the stepper or the build controls
appear for whoever must act. Against bots or online only your own buzzer works (also on **Space**). Building: click a block
(it and everything above it lift, outlined in gold), then click another stand to move them there, or **Flip**; click the same
block or its stand again (or Esc) to put it down.

**Bots** plan with `EquationTowerSolver`: every tower that makes the target is tried on every stand with a greedy builder, then
an exhaustive search of every line of up to 3 moves looks for something shorter. Easy: a rough plan, slow, sometimes clueless
or one move over-confident; Medium: buzzes in about half a minute; Hard: the full search, buzzes in 10 to 25 seconds and
undercuts quickly.

```
logic/equation_tower_game.gd   EquationTowerGame: phases, declarations, building, scoring, clocks as commands, rolling a round, snapshots
logic/stands.gd                EquationTowerStands: the four stands and the two moves (move, flip)
logic/solver.gd                EquationTowerSolver: block ids and labels, BEDMAS evaluation, every tower for a target, greedy plans, exhaustive search
logic/equation_tower_bot.gd    EquationTowerBot: per-round plan and reaction time; buzz, declare, undercut, build
ui/equation_tower_screen.gd    wiring, input, the clocks (and the host's timeouts), event playback (flying and flipping blocks), summary / results
ui/block_view.gd               EquationBlock: a long bevelled brick (a GameBlock), drawn in its kind's colour with its label
ui/stand_view.gd               EquationStandView: the "=" plate, the stacked blocks, hover / pick / target, the group flip, landings
ui/target_panel.gd             the TARGET / FLOORS plaques      ui/declare_panel.gd  the − n + Declare stepper
ui/solve_panel.gd              Moves n / m, Flip, Give up       ui/equation_tower_style.gd  palette
(roster: the shared PlayerStrip)  each seat with a Buzzer as its hand and its declaration as a line under it
tests/                         test_logic (arithmetic, moves, solver, every phase, scoring, timeouts, snapshots, random matches),
                               test_components, test_ui (a hot-seat match with real clicks), test_bots, test_online (4 ENet peers), screenshots
```

### The one idea that makes everything fit together

Everything a player does is a **command** (a plain Dictionary). The rules turn a
valid command into **events** (also Dictionaries): `piece_moved`,
`piece_captured`, `cards_swapped`, `round_ended`, ...

```
click -> command -> controller -> rules -> events -> screen plays animations
```

* **Animations** play the events one at a time; the screen ignores input while
  they run, then re-syncs from the model so it can never show a wrong state.
* **Online play**: the host validates a command, runs it, and broadcasts it.
  Every peer runs the same command on its own copy of the game (the rules are
  deterministic). A sequence number detects drift; a snapshot repairs it.
* **Hot-seat** is the same flow with `LocalController`, no network.

## Things you'll want to do

**Add a Card Chess card**: duplicate a file in `games/card_chess/data/cards/`, change `id`, `display_name`,
`icon` and `offsets`, and add the path to `CARD_PATHS` in `card_library.gd`. The draft screen picks it up
by itself. (The draft needs at least `2 * HAND_SIZE + 1` cards.) `mode = JUMP_OVER` gives Jumper-style
leaps; `relative_to_owner` makes offsets flip for Player 2.

**Add a new animation**: add an event in `CardChessGame`, then a `match` branch in
`CardChessScreen._play()` that `await`s your tween.

**The pop-up effect**: cards and tiles that are selected rise and grow slightly. It lives in
`scripts/core/lift_button.gd` (`LIFT` = how far it rises, `POP_SCALE` = how much it grows), and
every card, tile and block button build on it. The room it needs above it is reserved in the layout.

**Cards**: every card in every game is a `PlayingCard` (`scripts/core/playing_card.gd`): one shape, one
hover pop, one gold selected outline, one flip and one way to cross the table, timed by `Motion`
(`LIFT_TIME`, `CARD_FLIP_TIME`, `CARD_MOVE_TIME`). A new game's cards should be `PlayingCard`s or
subclasses of it (see "The card" in `ARCHITECTURE.md`).

**Tiles, blocks and chips** work the same way: every tile is a `GameTile` (`scripts/core/game_tile.gd`; Black
and White's `TileView`), every block a `GameBlock` (`scripts/core/game_block.gd`; Heavy 13's cubes), with
`GameBlockButton` for a block picked from a row, and every chip a `GameChip` (`scripts/core/game_chip.gd`; Heavy
13's coins). Each has one shape rule, one hover, one selected look, one flip and one way to travel, timed by
`Motion` (`TILE_*`, `BLOCK_*`, `CHIP_*`). A new game's tiles, blocks and chips should subclass them and add only
what is truly their own: where the art is, its aspect, the outline shape (see "Tiles, blocks and chips" in
`ARCHITECTURE.md`).

**Tune the look**: `BoardView` exports `piece_height_in_cells`, `piece_foot_ratio`,
`art_margins`, `move_time`, `capture_time`. The board's size, and how far the
characters sit from it, are worked out in `CardChessScreen._apply_sizes()` from the
space inside the background's gold frame (`FRAME_FRACTION`, `FRAME_PADDING`,
`WAITING_CARD_SIZE`).

**Who goes first**: the *second player* moves second and picks all the cards for the
round. Two options in the Options menu control who that is: a coin toss for round 1,
and "loser of a round goes second" for later rounds (`add_turn_order()` in `SettingsSchema`). The coin
toss uses a seed the host shares, so both machines get the same result.

## Playing online

**Click a game** on the title screen to open its lobby. An online-capable game offers **Host Online Game**
and **Play Local**. Pressing **Host Online Game** opens a room: the lobby shows a four-letter **room
code**, and the players who have joined appear along the bottom (empty seats are dimmed). Everyone
presses **Ready**, then the host presses **Start**. **Play
Local** starts a game on this device instead, and **Options** (the host's options are used by
everyone) are in the lobby too. A friend types the code into the **Room code** box on the title screen
and joins; they play whatever game the room is for.

Room codes need the room server, `tools/room_server.py` (Python, standard library only):

```
python3 tools/room_server.py --port 8787           # add --trust-proxy behind a proxy / load balancer
```

It only remembers "code -> where the host is" while the host keeps the room alive (rooms expire 45 s
after the host goes quiet); game traffic still goes directly between players over ENet (UDP). Point
the game at it with the project setting `card_chess/room_server` (add it under `[card_chess]` in
`project.godot`) or the environment variable `CARDCHESS_ROOM_SERVER`. Running from the editor (and the
tests) always uses `http://127.0.0.1:8787` unless the environment variable is set, so development never
touches the live server; an exported game uses the project setting. **Set it before releasing**
(`tools/export_web.sh` refuses to export until you have). Full walkthrough: `tools/DEPLOY.md`.

**No room server?** If the server can't be reached, hosting still works: the room gets a code that only
players on the same network (or the same machine) can use, found by a UDP broadcast on port 24566
(`LanDiscovery`). The lobby says when a room is LAN-only. Players on the internet still need the server.

Getting through the home router: the host asks the router to forward its UDP port (UPnP, tried in
the background; see `PortMapper`). Friends on the same network connect over the LAN automatically.
If the router refuses UPnP, or the host is behind carrier-grade NAT, players outside the house can't
reach them, and the only fix is a relay (or Steam's networking); that is not built.

Tests: `tests/run_rooms_test.sh /path/to/godot` starts the server and checks a host and a guest end to
end (also run by `tests/run_all.sh godot --net`).

**Through the relay (browsers).** A web page can't use ENet, so games go through a WebSocket relay that runs inside the room
server (`tools/relay_server.py`, `scripts/net/relay_peer.gd`). The host is still the one true game; the relay only forwards
bytes. Web builds always use it, desktop builds do too unless `card_chess/use_relay` is false. See `tools/DEPLOY.md`;
tests: `tests/run_relay_test.sh`.

## Spectating and match history

**Watching a live match.** Type a room code on the title screen and press **Watch** instead of **Join**. A
spectator takes no seat, is not counted in the roster, can arrive before the match starts or while it is
under way (it is sent the current position) and can leave without affecting anyone. The room code stays
valid for spectators after the match starts (the room server lists it as `watchable`; up to 16 per room).
A spectator is sent what a spectator may see: `events_for_player(events, SPECTATOR_ID)` and
`snapshot_for_player(SPECTATOR_ID)`. In Black and White that is everything: both hands, the number on every
placed tile and both players' numbers in the round history (a spectator isn't in the match, so there is
nothing to keep from it). So are Heavy 13 picks: a spectator sees every pick as it is locked in. Its
screen treats it as a player with no seat (`controller.local_player_id == GameController.SPECTATOR_ID`,
`-2`), which every game's screen already handles as "read-only". A host can refuse spectators with
`NetworkController.allow_spectators = false`; there is no option for it in the lobby yet.

**Match history and replays.** Every match the host (or a hot-seat device) runs is recorded as a
`MatchRecord`: match id, game, options, seed, and each accepted command. It is saved to
`user://matches/<match id>.match` when the match is decided, or when it is abandoned part way. The title
screen's **History** button lists them; choosing one plays it back on the game's own screen with a control
bar (restart, step back / forward, play / pause, a slider to jump anywhere, 0.5x to 4x, Exit). Replays show
what a spectator would have seen: in Black and White every number, in Heavy 13 every pick. The newest 200 matches are kept
(`MatchHistory.max_matches`). Recording is off in headless runs (tests turn it on where they need it).

Match ids look like `20261115-203015-4F2A`, are made by the host and are the same on every device in the
match (guests and spectators learn it when the match starts), but only the host saves a record: a guest of a
hidden-information game never holds the whole match.

```
scripts/core/match_record.gd       MatchRecord: the data of one match, and the id format
scripts/core/match_history.gd      MatchHistory: save / load / list / delete in user://matches
scripts/core/match_recorder.gd     MatchRecorder: builds a record as commands are accepted
scripts/core/replay_controller.gd  ReplayController: a GameController that plays a record back
scripts/core/replay_bar.gd         ReplayBar (scenes/core/replay_bar.tscn): the controls
scripts/core/history_screen.gd     HistoryScreen (scenes/core/history_screen.tscn): the list
tests/test_history.gd              records, the store, replay vs the original at every position
tests/test_spectator.gd            spectators over real ENet (event sync and command sync)
tests/test_replay_screens.gd       every game's real screen replaying a recorded match
tests/test_spectator_screens.gd    every game's real screen following a live match as a spectator
```

A game needs nothing of its own for either feature beyond `is_match_over()` on its rules class (so a record
can be marked finished); `new_game.py` copies it from the template.

## Bots

Every game can have bots. Players can start a solo game against bots from the lobby ("Play vs Bot", with an
Easy / Medium / Hard picker), and a host can fill empty seats of an online room with "Add Bot" / "Remove Bot".
A human who joins a full room takes a bot's seat. Bots show as "Bot N" (`PlayerInfo.bot_seats`).

How it fits together:

* **`BotBrain`** (`scripts/core/bots/bot_brain.gd`) is what a game writes: `next_actor(logic, bot_seats)` says
  which bot has to act (or -1), and `choose(logic, seat)` returns a command that `validate()` accepts. Name the
  script as `bot_path` in `game.tres`; the framework then adds a "Bot difficulty" option to that game.
* **Fair play.** A brain is given the host's full copy of the game, but it must only read what its seat may know
  (its own hand or pick plus public information). To look ahead it copies the game (`clone_game`, for games whose
  snapshot holds everything) or uses its own light simulation (Card Chess has `CardChessSim`).
* **`BotDriver`** makes bots wait a moment ("think") and act in turn; it re-checks the game after the wait, since a
  person may have moved. **`BotController`** is solo play (this device is seat 0, the rest are bots; the screen is
  told only what seat 0 may see). The host's `NetworkController` runs a driver for the bot seats of a room.
* Bots' commands are validated like anyone's and recorded in the match record, so replays include them.

What each game's bot does:

| Game | Easy | Medium | Hard |
|---|---|---|---|
| Black and White | random tile | guesses the opponent's tile from its colour and colour counts | works out which tiles the opponent can still hold from every round |
| Card Chess | random, takes pieces half the time | 2 moves of look-ahead | alpha-beta search (about 0.45 s a move), tries every way to deal the cards |
| Heavy 13 | random picks | tries each pick against guesses at the others' picks | more guesses, likes others' penalties, saves the rainbow coin |
| Gem Market Exchange | swaps with a random player, common card or the discard (a bomb holder must swap with a player) | samples where the unseen cards might be and plays the best average; remembers what it learned from its own swaps | many more samples, never plays its second-best idea |
| Cutline | random bids, order and placements | bids around its fair share of the coins (nearly all in the last round), picks the order that scores best for it, and places by trying each (card, group) against guesses at the cards it cannot see | many more guesses, and the others are guessed to play sensibly |
| Middle Race | random actions | tries each action on a copy of the game and scores where the racers stand: not first (you'd cross the line first), not last | scores by how many turns each racer can play before being forced across the line (hands are public), races for the line once somebody has finished, ranks roles for steering the race, Silence on the most dangerous ability |

Bots can't be paused (the pause screen says MENU), and a bot never leaves a game once seated.

## What isn't built yet

* **Recordings by guests and spectators.** Only the host saves a match, so a player who joined someone else's
  room has no history of it. A guest could record the events it receives (it can replay those, minus the
  secrets it never saw); that is not done.
* **Revealing secrets in a replay.** A replay shows what a live spectator would see, even though the record
  holds more. Black and White and Heavy 13 both show everything to spectators.
* **Spectators can tell the players.** A spectator sees hands and picks live, so someone with the room
  code could pass numbers to a player. There is no spectator delay or "ask the players first" setting yet.
* **Sharing a record.** Records are files in the player's folder; there is no export or upload.

* **Dropping out mid-match.** If any player disconnects after the match starts, it ends for everyone.
  Letting a 16-player game carry on without someone needs a per-game rule for what happens to their
  seat; the framework doesn't guess.
* **Real-time games.** Everything is turn/command based; there is no per-frame state sync.
* **Player names.** Players are "Player N"; the lobby doesn't ask for a name yet (`PlayerInfo` is where
  it would go).
* **Online testing beyond loopback.** The multi-player test runs real ENet over localhost, not a real
  network (latency, packet loss).
* Settings from before this version (`user://settings.tres`) are not migrated; options start at their
  defaults once.

## Tests

The UI tests use **real mouse clicks** (events pushed through the engine's GUI), not calls to the
screen's handlers, so a button that is disabled or covered by something fails the test just as it would
fail a player.

```
godot --headless --path . --import              # once, builds the class cache
tests/run_all.sh /path/to/godot                 # every framework test and every game's tests
tests/run_all.sh /path/to/godot --net           # ...plus the multi-process online tests

tests/test_bots.gd             every game's bots play whole matches at each level, solo play, a room with a bot, and a
                               strength check
tests/test_framework.gd        registry, lazy loading, settings, per-game persistence, and generic
                               checks run against EVERY game
tests/test_motion.gd           Motion, the portrait glide, FlyingIcon and chess piece hop / vanish
tests/test_motion_presets.gd   Motion's tempo (speed_scale, reduced motion), pop / blink / pulse / move_rects,
                               the shared flash shader, screen warm-up, and a guard that every tween and
                               pause in the project is made through Motion
tests/test_event_player.gd     EventPlayer: ordering, busy / idle, clear() and abandon()
tests/test_turn_timer_all.gd   the turn timer in all six turn-based games: the option, the timeout rule and its guards,
                               a whole match played by the clock alone, guests and replays agreeing, secrets kept,
                               and the line and "Time's up" notice on every game's screen
tests/test_title_screen.gd     the picker with 60 games: search, players filter, real clicks, portrait
games/<id>/tests/test_*.gd     each game's rules, UI and (every game with components) test_components.gd:
                               model ownership and scene composition. Found automatically; Middle Race,
                               Heavy 13, Cutline and Gem Market Exchange also have test_online.gd: real ENet
                               peers in one process (10 and 11, 8, 9)
tests/run_net_test.sh GODOT          host + guest over loopback (Card Chess, coin toss, Black and White,
                                     including that no tile numbers reach the guest)
tests/run_net_players_test.sh GODOT [N]   one process per player: 3 and 6 players, Ready + Start with 3 of 5,
                                     and optionally a full N-player match (it has been run with 20)

xvfb-run -a godot --path . --rendering-driver opengl3 --script tests/screenshots_shell.gd   # picker, options
xvfb-run -a godot --path . --rendering-driver opengl3 --script games/card_chess/tests/screenshots.gd
xvfb-run -a godot --path . --rendering-driver opengl3 --script games/black_and_white/tests/screenshots.gd
xvfb-run -a godot --path . --rendering-driver opengl3 --script games/middle_race/tests/screenshots.gd
# (all save PNGs to the user data folder)
```
