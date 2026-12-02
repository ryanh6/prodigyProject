class_name GameScreenBase
extends Control
## What the shell expects from any game's screen. Main instances the screen
## scene named in the GameDescriptor, calls bind(), and listens to these signals.

signal request_pause
signal request_leave
## Ask Main to show the between-rounds summary: one Dictionary per player, IN SEAT ORDER:
## {"icon": Texture2D, "score": int, "previous_score": int (score before the round; optional)},
## plus the number of the round that just finished. The summary ranks the players itself and
## animates from the previous standings to the new ones. Main slides it in from the right; when
## the player clicks to continue (after the animation), Main calls round_summary_closed() and
## slides the game screen back in from the right.
signal request_round_summary(entries: Array, round_number: int)
## Ask Main to show the END-OF-MATCH results on the same summary screen: the same entries (in seat
## order), and a title for the top of the screen (for example who won). It animates from the previous
## standings to the final ones like a round summary does, but a click anywhere leaves the match
## (Main goes back to the title screen); the game screen is not asked to continue.
signal request_match_results(entries: Array, title: String)
## Ask Main to end the match on the winner screen with ONLY the winner, centred, in the gold wreath (no final
## summary first): entry {"icon": Texture2D, "name": String (optional), "detail": String (optional, the line under
## the name)}, the winner's seat, and the title over it. A click there leaves the match, like request_match_results.
## With summary_entries (the same as request_match_results'), the final summary ("Final scores") comes first and a
## click on it brings the winner; empty goes straight to the winner.
signal request_winner(entry: Dictionary, seat: int, title: String, summary_entries: Array)
## The screen's round visual appeared, disappeared or moved (a resize): a screen that keeps its own content clear of
## it (round_tracker_bottom) lays itself out again.
signal round_tracker_changed


func bind(_controller: GameController) -> void:
	pass


## The round visual (RoundTracker) for this match: x is the round being played (or just finished), y how many
## rounds the match lasts at most. Vector2i.ZERO (the default) means no round visual: a game whose match has no
## fixed number of rounds (it is played to a score, or round after round until someone finishes) leaves it so.
## Main reads it for the round summary and the end-of-match summary; the screen's own round visual
## (refresh_round_tracker) follows it too.
func round_track() -> Vector2i:
	return Vector2i.ZERO


## Brings the screen's own round visual up to date with round_track(): the shared round_tracker.tscn instanced
## in the screen's scene as a direct child of the screen, with the unique name RoundTracker. Screens call it
## wherever they refresh their round. Before the first round is dealt (round 0) the arrow already stands over R1.
##
## The screen never places or sizes it: this base class does (RoundTracker.place_on_screen), the same in every game,
## whenever the screen is resized or the tracker shows or hides. A screen whose content would run under it keeps
## that content below round_tracker_bottom() and lays itself out again on round_tracker_changed.
func refresh_round_tracker() -> void:
	var tracker := screen_round_tracker()
	if tracker == null:
		return
	var track := round_track()
	var was_visible := tracker.visible
	tracker.set_rounds(track.y, maxi(track.x, 1) if track.y > 0 else 0)
	_place_round_tracker(tracker.visible != was_visible)


## How far down (in the screen's own coordinates) the round visual reaches: content kept below this is clear of it.
## 0 when the screen shows no round visual.
func round_tracker_bottom() -> float:
	var tracker := screen_round_tracker()
	if tracker == null or not tracker.visible:
		return 0.0
	return tracker.position.y + tracker.size.y


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_place_round_tracker(false)


func _place_round_tracker(changed: bool) -> void:
	var tracker := screen_round_tracker()
	if tracker == null or size.x < 1.0:
		return
	var before := Rect2(tracker.position, tracker.size)
	tracker.place_on_screen(size)
	if changed or Rect2(tracker.position, tracker.size) != before:
		round_tracker_changed.emit()


## The player clicked through the round summary; the game screen is about to slide back in.
func round_summary_closed() -> void:
	pass


## The rank emblems from the round summary that just closed (RankBadge.Kind, in seat order): Main calls this as
## the game screen comes back, so the wreaths and the skull follow the leaders and last place into the next
## round. By default every PlayerPanel on the screen wears its seat's emblem (a seat with several panels wears
## it on each). A screen that draws its players some other way, or wants emblems of its own (a skull for each
## eliminated player), overrides this or calls PlayerPanel.set_rank_badge itself.
func show_rank_badges(kinds: Array) -> void:
	for panel in rank_badge_panels():
		var seat: int = panel.seat
		panel.set_rank_badge(int(kinds[seat]) if seat >= 0 and seat < kinds.size() else RankBadge.Kind.NONE)


## The panels `show_rank_badges` puts emblems on: every PlayerPanel in the screen.
func rank_badge_panels() -> Array:
	return find_children("*", "PlayerPanel", true, false)


## The screen's own round visual (the RoundTracker named RoundTracker in its scene), or null.
func screen_round_tracker() -> RoundTracker:
	return get_node_or_null("%RoundTracker") as RoundTracker
