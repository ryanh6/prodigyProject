class_name HeavyLoadScale
extends RefCounted
## One scale: the cubes on it and their total. Owns "what is on this scale"; the coordinator
## decides when a scale has collapsed and who takes the cubes.

var color: String = ""
## Each cube is {"id", "weight", "owner"}, oldest first.
var cubes: Array = []


func _init(scale_color: String = "") -> void:
	color = scale_color


func total() -> int:
	var sum := 0
	for cube in cubes:
		sum += int(cube["weight"])
	return sum


func size() -> int:
	return cubes.size()


func is_empty() -> bool:
	return cubes.is_empty()


func add(cube: Dictionary) -> void:
	cubes.append(cube)


## Keeps only the cube `kept_id` and returns the cubes that were removed.
func collapse(kept_id: int) -> Array:
	var kept: Array = []
	var taken: Array = []
	for cube in cubes:
		if int(cube["id"]) == kept_id:
			kept.append(cube)
		else:
			taken.append(cube)
	cubes = kept
	return taken


func clear() -> void:
	cubes = []


func to_dict() -> Dictionary:
	return {"color": color, "cubes": cubes.duplicate(true)}


static func from_dict(data: Dictionary) -> HeavyLoadScale:
	var scale := HeavyLoadScale.new(String(data["color"]))
	for cube in data["cubes"]:
		scale.cubes.append({"id": int(cube["id"]), "weight": int(cube["weight"]), "owner": int(cube["owner"])})
	return scale
