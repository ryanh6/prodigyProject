extends SceneTree
## Motion's shared tempo and preset animations, Fx, and the rule that keeps every tween on Motion:
##   godot --headless --path . --script tests/test_motion_presets.gd

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		print("  FAIL ", label)

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var host := Control.new()
	root.add_child(host)

	print("# speed_scale speeds up every Motion tween and pause")
	Motion.speed_scale = 4.0
	var t0 := Time.get_ticks_msec()
	await Motion.pause(host, 0.8)
	var took := (Time.get_ticks_msec() - t0) / 1000.0
	check(took < 0.5, "a 0.8s pause takes about 0.2s at 4x (%.2fs)" % took)
	Motion.speed_scale = 0.0
	check(Motion.speed_scale == 0.01, "the tempo can never reach zero (%s)" % str(Motion.speed_scale))
	Motion.speed_scale = 1.0
	t0 = Time.get_ticks_msec()
	await Motion.pause(host, 0.2)
	took = (Time.get_ticks_msec() - t0) / 1000.0
	check(took >= 0.18 and took < 0.45, "a 0.2s pause takes about 0.2s at normal speed (%.2fs)" % took)

	print("# a pause dies with its owner instead of resuming later")
	var doomed := Control.new()
	root.add_child(doomed)
	var resumed := [false]
	var sleeper := func() -> void:
		await Motion.pause(doomed, 0.1)
		resumed[0] = true
	sleeper.call()
	doomed.queue_free()
	await wait(0.3)
	check(not resumed[0], "nothing resumed after the owner was freed")

	print("# pop swells, runs the peak callback in the middle, and settles")
	var box := Control.new()
	box.size = Vector2(100, 50)
	host.add_child(box)
	var peak_scale := [0.0]
	var tween := Motion.pop(box, func() -> void: peak_scale[0] = box.scale.x)
	check(box.pivot_offset == Vector2(50, 25), "grows from its centre")
	await tween.finished
	check(peak_scale[0] > 1.3 and is_equal_approx(box.scale.x, 1.0), "peaked at %.2f and settled at 1" % peak_scale[0])

	print("# blink fades forever until stopped")
	var label := Label.new()
	host.add_child(label)
	var blinker := Motion.blink(label, 0.2, 0.1)
	await wait(0.1)
	check(label.modulate.a < 0.95, "fading (alpha %.2f)" % label.modulate.a)
	await wait(0.35)
	check(blinker.is_running(), "still going after several cycles")
	Motion.stop(blinker)
	check(not blinker.is_valid(), "Motion.stop ends it")
	Motion.stop(null)
	Motion.stop(blinker)
	check(true, "Motion.stop is safe on null and on a finished tween")

	print("# reduced motion: loops hold still, but still behave like tweens")
	Motion.reduced_motion = true
	label.modulate.a = 0.5
	var held := Motion.blink(label, 0.2, 0.1)
	await wait(0.1)
	check(is_equal_approx(label.modulate.a, 1.0), "the hint stays at full strength")
	check(held != null and not held.is_running(), "and the returned tween is already finished")
	var material := Fx.flash_material()
	var held_pulse := Motion.pulse(host, material, 0.6)
	await wait(0.1)
	check(is_equal_approx(float(material.get_shader_parameter("amount")), 0.3), "a pulse holds a steady half-strength highlight")
	check(held_pulse != null, "and still returns a tween")
	Motion.reduced_motion = false

	print("# pulse swings a shader material up and down")
	var pulsing := Fx.flash_material()
	var pulse_tween := Motion.pulse(host, pulsing, 0.5, 0.1)
	await wait(0.1)
	var mid := float(pulsing.get_shader_parameter("amount"))
	check(mid > 0.4, "reaches near its peak (%.2f)" % mid)
	await wait(0.1)
	check(float(pulsing.get_shader_parameter("amount")) < 0.1, "and comes back down")
	Motion.stop(pulse_tween)

	print("# flash materials share one Shader and keep their own settings")
	var a := Fx.flash_material(true)
	var b := Fx.flash_material()
	check(a.shader == b.shader and a.shader != null, "one shared Shader resource")
	check(float(a.get_shader_parameter("keep_black")) == 1.0 and float(b.get_shader_parameter("keep_black")) == 0.0, "keep_black is per material")
	a.set_shader_parameter("amount", 0.7)
	check(float(b.get_shader_parameter("amount")) == 0.0, "changing one does not change the other")

	print("# move_rects flies several ghosts to their rectangles together")
	var g1 := Control.new()
	var g2 := Control.new()
	host.add_child(g1)
	host.add_child(g2)
	g1.size = Vector2(10, 10)
	g2.size = Vector2(10, 10)
	var flight := Motion.move_rects(host, [[g1, Rect2(200, 100, 80, 120)], [g2, Rect2(50, 60, 40, 40)]], 0.1)
	await flight.finished
	check(g1.global_position.is_equal_approx(Vector2(200, 100)) and g1.size.is_equal_approx(Vector2(80, 120)), "first ghost landed on its rectangle")
	check(g2.global_position.is_equal_approx(Vector2(50, 60)) and g2.size.is_equal_approx(Vector2(40, 40)), "second ghost landed on its rectangle")

	print("# a game's screen can be loaded in the background, then collected")
	for descriptor in GameRegistry.all_including_unlisted():
		descriptor.warm_up()
		descriptor.warm_up()   # asking twice is harmless
		var screen := descriptor.instantiate_screen()
		check(screen != null, "%s: warmed-up screen instantiates" % descriptor.id)
		if screen != null:
			screen.free()
		var plain := descriptor.instantiate_screen()
		check(plain != null, "%s: a normal load still works afterwards" % descriptor.id)
		if plain != null:
			plain.free()
		descriptor.warm_up()
		descriptor.cool_down()
		check(true, "%s: cool_down after warm_up is safe" % descriptor.id)

	print("# every animation goes through Motion, so the tempo and reduced motion reach it")
	var offenders: Array[String] = []
	for dir in ["res://scripts", "res://games"]:
		_scan(dir, offenders)
	check(offenders.is_empty(), "no create_tween() or SceneTree timers outside Motion %s" % str(offenders))

	print("\nFAILURES: %d" % failures)
	quit(failures)


# Files that may use the raw calls: Motion itself, and LAN discovery (a real-time network poll).
const ALLOWED := ["res://scripts/core/motion.gd", "res://scripts/net/lan_discovery.gd"]

func _scan(dir: String, offenders: Array[String]) -> void:
	for sub in DirAccess.get_directories_at(dir):
		if sub == "tests":
			continue
		_scan(dir + "/" + sub, offenders)
	for file in DirAccess.get_files_at(dir):
		var path := dir + "/" + file
		if not file.ends_with(".gd") or path in ALLOWED:
			continue
		var text := FileAccess.get_file_as_string(path)
		for line in text.split("\n"):
			var code := line.strip_edges()
			if code.begins_with("#"):
				continue
			if code.contains("create_tween(") or code.contains("create_timer("):
				offenders.append(path)
				break
