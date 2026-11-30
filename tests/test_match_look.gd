extends SceneTree
## Random backgrounds and player icons:
##   godot --headless --path . --script tests/test_match_look.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	print("# every file is there")
	check(PlayerInfo.ICON_PATHS.size() == 18, "18 animal icons")
	for path in PlayerInfo.ICON_PATHS:
		check(ResourceLoader.exists(path), "icon exists: " + path)
	for name in MatchLook.BACKGROUNDS:
		var path := "%s%s.png" % [MatchLook.BACKGROUND_DIR, name]
		check(ResourceLoader.exists(path), "background exists: " + path)

	print("# no icon is shared inside a match")
	for match_seed in 200:
		var look := MatchLook.new(match_seed)
		var seen := {}
		for index in look.icon_order:
			seen[index] = true
		if seen.size() != 18:
			check(false, "seed %d dealt a repeated icon" % match_seed)
			break
	check(true, "200 seeds: all 18 icons are handed out exactly once")

	print("# the same seed gives the same look (so online peers agree)")
	var a := MatchLook.new(12345)
	var b := MatchLook.new(12345)
	check(a.background_index == b.background_index and a.icon_order == b.icon_order, "same seed, same look")

	print("# different seeds vary")
	var backgrounds := {}
	var orders := {}
	for match_seed in 100:
		var look := MatchLook.new(match_seed)
		backgrounds[look.background_index] = true
		orders[look.icon_order] = true
	check(backgrounds.size() == MatchLook.BACKGROUNDS.size(), "every background gets picked sometimes")
	check(orders.size() > 50, "icon order changes from match to match")

	print("# textures load; past 18 players it falls back to discs")
	var look := MatchLook.new(7)
	check(look.background() != null, "background texture loads")
	check(look.icon(0) != null and look.icon(17) != null and look.icon(19) != null, "icons for players 0, 17 and 19")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
