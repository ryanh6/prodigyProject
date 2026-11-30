#!/usr/bin/env python3
"""Creates a new game from the template game (games/template_game).

  python tools/new_game.py tic_tac_toe "Tic Tac Toe" --min 2 --max 2
  python tools/new_game.py party_dice  "Party Dice"  --min 3 --max 12

You get a folder games/<id>/ holding a game that already runs: rules
(logic/<id>_game.gd), a screen (ui/<id>_screen.gd + scenes/game_screen.tscn),
its descriptor (game.tres) and a starter test. It does not appear in the picker
until you set `listed = true` in game.tres, so half-finished games never reach
players. Then replace the template's rules with yours. The framework (title
screen, options, local and online play for any number of players) needs no changes.
"""
import argparse
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEMPLATE_ID = "template_game"


def pascal(game_id):
    return "".join(part.capitalize() for part in game_id.split("_"))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("id", help="folder name and game id: lowercase letters, digits and underscores")
    parser.add_argument("title", help="name shown to players")
    parser.add_argument("--min", type=int, default=2, dest="min_players", help="fewest players (default 2)")
    parser.add_argument("--max", type=int, default=0, dest="max_players", help="most players (default: same as --min)")
    args = parser.parse_args()

    game_id = args.id
    if not re.fullmatch(r"[a-z][a-z0-9_]*", game_id):
        sys.exit("id must be lowercase letters, digits and underscores, starting with a letter")
    min_players = args.min_players
    max_players = args.max_players or min_players
    if min_players < 1 or max_players < min_players:
        sys.exit("player counts don't make sense")

    source = os.path.join(ROOT, "games", TEMPLATE_ID)
    target = os.path.join(ROOT, "games", game_id)
    if os.path.exists(target):
        sys.exit(f"games/{game_id} already exists")

    name = pascal(game_id)
    # Class names are global in Godot, so make sure ours are free.
    taken = set()
    for dirpath, _dirs, files in os.walk(os.path.join(ROOT, "games")):
        for file in files:
            if file.endswith(".gd"):
                with open(os.path.join(dirpath, file), encoding="utf-8") as handle:
                    taken.update(re.findall(r"^class_name (\w+)", handle.read(), re.M))
    for clash in (f"{name}Game", f"{name}Screen"):
        if clash in taken:
            sys.exit(f"the class name {clash} is already used by another game; pick a different id")

    def convert(text):
        text = text.replace("res://games/%s/" % TEMPLATE_ID, "res://games/%s/" % game_id)
        text = text.replace("race_game", f"{game_id}_game").replace("race_screen", f"{game_id}_screen")
        text = text.replace("RaceGame", f"{name}Game").replace("RaceScreen", f"{name}Screen")
        text = text.replace('&"%s"' % TEMPLATE_ID, '&"%s"' % game_id)
        text = text.replace('"Race to 21"', '"%s"' % args.title)
        text = re.sub(r' uid="uid://[^"]*"', "", text)   # Godot makes new ids; copied ones would clash
        return text

    shutil.copytree(source, target, ignore=shutil.ignore_patterns("*.uid", "*.import", "tests"))
    for dirpath, _dirs, files in os.walk(target):
        for file in files:
            path = os.path.join(dirpath, file)
            with open(path, encoding="utf-8") as handle:
                text = convert(handle.read())
            with open(path, "w", encoding="utf-8", newline="\n") as handle:
                handle.write(text)
            new_name = file.replace("race_game", f"{game_id}_game").replace("race_screen", f"{game_id}_screen")
            if new_name != file:
                os.rename(path, os.path.join(dirpath, new_name))

    # The descriptor: your numbers, placeholder text, and hidden until you are ready.
    descriptor = os.path.join(target, "game.tres")
    with open(descriptor, encoding="utf-8") as handle:
        text = handle.read()
    text = re.sub(r"description = .*", 'description = "TODO: one or two sentences shown on the title screen."', text)
    text = re.sub(r"tags = .*", 'tags = PackedStringArray("todo")', text)
    text = re.sub(r"sort_order = .*", "sort_order = 100", text)
    text = re.sub(r"listed = .*", "listed = false", text)
    text = re.sub(r"min_players = .*", f"min_players = {min_players}", text)
    text = re.sub(r"max_players = .*", f"max_players = {max_players}", text)
    text = re.sub(r"default_players = .*", f"default_players = {min_players}", text)
    with open(descriptor, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)

    # A starter test (the template's own tests are about its own rules).
    os.makedirs(os.path.join(target, "tests"))
    with open(os.path.join(target, "tests", "test_logic.gd"), "w", encoding="utf-8", newline="\n") as handle:
        handle.write(f'''extends SceneTree
## Rules test for {args.title}:
##   godot --headless --path . --script games/{game_id}/tests/test_logic.gd
## Add a check for every rule as you write it.

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func _init() -> void:
	var settings := TestSettings.of(&"{game_id}")
	var game := {name}Game.new()
	var events := game.start_match(settings, 1)
	check(events is Array, "the match starts")
	var snapshot := game.to_dict()
	var copy := {name}Game.new()
	copy.from_dict(snapshot)
	check(copy.to_dict() == snapshot, "a snapshot round-trips")
	print()
	print("FAILURES: ", failures)
	quit(1 if failures > 0 else 0)
''')

    print(f"Created games/{game_id}/")
    print("Next:")
    print("  1. Open the project in Godot once (or run `godot --headless --import`) so it notices the new files.")
    print(f"  2. Edit games/{game_id}/game.tres: description, tags, thumbnail (about 320x240), then `listed = true`.")
    print("     With a backdrop picture: set backdrop_path and thumbnail_region, then run tools/make_thumbnail.py (README).")
    print(f"  3. Replace the rules in games/{game_id}/logic/{game_id}_game.gd and the screen in ui/.")
    print("  4. Put artwork under games/%s/assets/ and run tools/shrink_art.py on it." % game_id)
    print("  5. Run tests/run_all.sh")


if __name__ == "__main__":
    main()
