extends SceneTree
## Headless check of the key bindings in world/input_setup.gd: the arrow keys and
## the number pad's arrows (8, 2, 4, 6, with Num Lock on or off) reach the same
## actions. Under a second. godot --headless --path . --script res://tests/input_test.gd

var failures := 0


func _initialize() -> void:
	InputSetup.ensure_actions()
	# [physical key, what the keyboard reports as the key] -> the actions it must reach
	var arrows := {
		"fly_forward": [KEY_UP, KEY_KP_8], "fly_back": [KEY_DOWN, KEY_KP_2],
		"fly_left": [KEY_LEFT, KEY_KP_4], "fly_right": [KEY_RIGHT, KEY_KP_6],
	}
	var orbit := {"fly_forward": "garage_orbit_up", "fly_back": "garage_orbit_down", "fly_left": "garage_orbit_left", "fly_right": "garage_orbit_right"}
	for action in arrows:
		var arrow: Key = arrows[action][0]
		var pad: Key = arrows[action][1]
		# The arrow key; the number pad with Num Lock off (it says "arrow"); and on (it says "8").
		for k in [[arrow, arrow, "the arrow key"], [pad, arrow, "the number pad, Num Lock off"], [pad, pad, "the number pad, Num Lock on"]]:
			var e := InputEventKey.new()
			e.physical_keycode = k[0]
			e.keycode = k[1]
			e.pressed = true
			check(InputMap.event_is_action(e, action) and InputMap.event_is_action(e, orbit[action]), "%s: %s (and the garage camera)" % [action, k[2]])
	for pair in [["accelerate", KEY_W], ["reverse", KEY_S], ["steer_left", KEY_A], ["steer_right", KEY_D]]:
		var e := InputEventKey.new()
		e.physical_keycode = pair[1]
		e.pressed = true
		check(InputMap.event_is_action(e, pair[0]), "%s: %s" % [pair[0], OS.get_keycode_string(pair[1])])
	print("RESULT input: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1
