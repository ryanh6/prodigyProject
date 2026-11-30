class_name MiddleRaceReaction
extends RefCounted

const Roles = preload("res://games/middle_race/logic/roles.gd")
## A pending player decision. Dictionaries are used only at the snapshot boundary.

enum Kind { RESET, PUSH, DELETE, KEEP, WITH, ONE, MIRROR, OFFER, COPY, UNION }

const NAMES := ["reset", "push", "delete", "keep", "with", "one", "mirror", "offer", "copy", "union"]

var kind: Kind
var seat: int
var chain: Array[int] = []
var delta: int
var target: int = -1
## Push only: every racer still to be pushed, in order. `target` is always the first of them.
var victims: Array[int] = []


func _init(new_kind: Kind, owner: int, ancestry: Array, distance: int = 0) -> void:
	kind = new_kind
	seat = owner
	chain.assign(ancestry)
	delta = distance


func name() -> String:
	return NAMES[kind]


## The role whose ability this decision belongs to (-1: none, Delete's second step is not skippable).
## Whether it may be skipped is a match setting (see MiddleRaceGame.can_skip).
func ability_role() -> int:
	match kind:
		Kind.RESET: return Roles.RESET
		Kind.PUSH: return Roles.PUSH
		Kind.DELETE: return Roles.DELETE
		Kind.WITH: return Roles.WITH
		Kind.ONE: return Roles.ONE
		Kind.MIRROR: return Roles.MIRROR
		Kind.OFFER: return Roles.OFFER
		Kind.COPY: return Roles.COPY
		Kind.UNION: return Roles.UNION
	return -1


func snapshot() -> Dictionary:
	var data := {"kind": name(), "seat": seat, "chain": chain.duplicate(), "delta": delta}
	if target >= 0:
		data["target"] = target
	if not victims.is_empty():
		data["victims"] = victims.duplicate()
	return data


static func restore(data: Dictionary) -> MiddleRaceReaction:
	var result := MiddleRaceReaction.new(
		NAMES.find(data["kind"]), data["seat"], data["chain"], data["delta"])
	result.target = data.get("target", -1)
	result.victims.assign(data.get("victims", []))
	return result
