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


func bind(_controller: GameController) -> void:
	pass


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
