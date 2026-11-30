class_name MiddleRaceRoles
extends RefCounted
## The thirteen roles: their names and rules text. The enum order is only an identity (it indexes
## NAMES, RULES and the art); turn order is STANDARD_ORDER, or a setting's alternative.

enum { GRAVITY, RESET, PUSH, DELETE, WITH, UNION, ONE, MIRROR, JUMP, SILENCE, QUICK, OFFER, COPY }

## The standard turn order, by role. Only roles somebody drafted take part.
const STANDARD_ORDER := [GRAVITY, RESET, PUSH, DELETE, OFFER, WITH, UNION, ONE, MIRROR, COPY, JUMP, SILENCE, QUICK]
## Roles whose ability can be skipped (Jump and Quick change how cards move; there is nothing to skip).
const SKIPPABLE := [GRAVITY, RESET, PUSH, DELETE, OFFER, WITH, UNION, ONE, MIRROR, COPY, SILENCE]

const NAMES := ["Gravity", "Reset", "Push", "Delete", "With", "Union", "One", "Mirror", "Jump", "Silence", "Quick", "Offer", "Copy"]
const RULES := [
	"Discard a move card instead of moving. Pull a racer to the nearest space on their side of you.",
	"When another racer moves you backward, you may refill another racer's hand.",
	"When sharing a track space, move the other racers one space forward or back.",
	"When an ability moves you, inspect another racer's hand and choose the only card they keep.",
	"Move another racer by the same distance and direction when you play your last card.",
	"Once per turn, pull all racers one space ahead of you onto your space.",
	"When someone else plays a 1, you may move one space forward or back.",
	"When an ability moves you, you may move another racer the same distance in the opposite direction.",
	"Start with 0–4. Skip occupied spaces with your own cards and refill when two cards remain.",
	"Before playing a card, disable one other racer's ability until your next turn.",
	"Double your cards. You may use only two forward cards per hand.",
	"When your cards are reset, give one of your move cards to another racer.",
	"When your cards are reset, choose another racer and copy their ability until your next reset."
]
