extends SceneTree
## Real map integration: drive through rings, cross launch pads, knock pins,
## push a ball into the goal, land a jump, spawn/clear toys and retain records.
## Also checks swept sensors, reset/teleport protection and mission isolation.

var failures := 0
var main: Node
var p: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var Playground: GDScript = load("res://world/playground.gd")
	var game := root.get_node("Game")
	game.persist = false
	game.save = {"missions": {"old": {"time": 12, "tier": "gold"}}}
	game.blueprint = PartCatalog.load_blueprint("res://data/blueprints/buggy.json")
	main = load("res://world/test_map.tscn").instantiate()
	root.add_child(main)
	await frames(30)
	p = main.playground
	check(p != null and p.rings.size() == 7 and p.pins.size() == 10, "playground loads the course and ten physical pins")
	check(p.dashboard != null and not main.hud.visible, "picture dashboard replaces the driving text")
	check(Playground.crossed_ring(Vector3(0, 0, 3), Vector3(0, 0, -3), Vector3.ZERO, Vector3.BACK, 2), "fast swept crossing is detected")
	check(not Playground.crossed_ring(Vector3(4, 0, 3), Vector3(4, 0, -3), Vector3.ZERO, Vector3.BACK, 2), "passing outside the hoop does not count")
	check(not Playground.crossed_ring(Vector3(0, 0, 1), Vector3(0, 0, 2), Vector3.ZERO, Vector3.BACK, 2), "staying on the same side does not count")
	check(not Playground.crossed_ring(Vector3.ZERO, Vector3.RIGHT, Vector3.ZERO, Vector3.BACK, 2), "travelling in the hoop's plane does not count")
	Input.action_press("accelerate")
	await frames(255)
	Input.action_release("accelerate")
	check(p.ring_index >= 1 and p.score >= 100, "driving the buggy through the first hoop earns points")
	# Moving a body across the whole map must not count as driving the next gate.
	var next: int = p.ring_index
	main.vehicle.global_position = Vector3(-70, 2, 30)
	await frames(3)
	check(p.ring_index == next, "teleporting cannot collect a ring")
	# Knock exactly one pin and wait: it must only score once.
	var pin: RigidBody3D = p.pins[0]
	pin.sleeping = false
	pin.apply_impulse(Vector3(240, 0, 0), Vector3.UP)
	await frames(65)
	check(p._fallen.size() >= 1, "a real impulse knocks a bowling pin down")
	var after_pins: int = p.score
	await frames(35)
	check(p.score == after_pins, "settled pins do not keep awarding points")
	# Put the ball just inside the goal, then use its real physics for settlement.
	p.ball.global_position = Vector3(-70, 2, 48)
	p.ball.linear_velocity = Vector3.ZERO
	await frames(5)
	check(p.score > after_pins, "a ball in the goal scores")
	var after_goal: int = p.score
	await frames(25)
	check(p.score == after_goal, "a ball resting in the goal scores once")
	# Approach a boost strip from outside, once; remaining on it cannot retrigger it.
	main.vehicle.global_position = Vector3(70, 1.2, 58)
	main.vehicle.linear_velocity = Vector3(0, 0, -8)
	await frames(2)
	p._sync_vehicle()
	await frames(55)
	check(main.vehicle.linear_velocity.z < -12, "crossing the boost pad accelerates the physical vehicle")
	# A controlled low jump on an empty patch must land before its distance is banked.
	main.vehicle.global_position = Vector3(20, 1, 75)
	main.vehicle.linear_velocity = Vector3.ZERO
	await frames(80)
	main.vehicle.apply_central_impulse(main.vehicle.mass * Vector3(8, 6, 0))
	await frames(12)
	var before_landing: float = p.best_jump
	check(before_landing == 0, "an airborne jump has not been banked yet")
	await frames(100)
	check(p.best_jump > 3, "a wheeled vehicle landing upright banks its jump distance")
	# Deliberate reset must not manufacture a new jump record.
	var recorded_jump: float = p.best_jump
	main.vehicle.request_reset()
	await frames(90)
	check(p.best_jump == recorded_jump, "flipping upright cannot score a jump")
	for kind in ["crate", "barrel", "plank", "ramp", "big_ball"]:
		p._toy_cooldown = 0
		p.spawn_toy(kind)
	check(p.toys.size() == 5, "all five toy buttons create physical toys")
	p.data.max_toys = 5
	p._toy_cooldown = 0
	p.spawn_toy("crate")
	await frames(2)
	check(p.toys.size() == 5, "oldest toys are replaced at the cap")
	var high: int = p.best_score
	p.restart()
	await frames(3)
	check(p.score == 0 and p.ring_index == 0 and p.toys.is_empty() and p._fallen.is_empty(), "fresh run resets the activities and clears spawned toys")
	check(p.best_score == high and high > 0 and p.best_jump == recorded_jump, "fresh runs retain personal records")
	check(game.save.missions.old.time == 12, "arcade records preserve existing mission times")
	check(not game.record_playground("score", high - 1), "a lower score cannot replace the record")
	# The dashboard uses the same held-input path as the keyboard/controller.
	main._entries.append(PartCatalog.load_blueprint("res://data/blueprints/hopper.json"))
	main.spawn_vehicle(main._entries.size() - 1)
	await frames(3)
	check(p.dashboard._accessory_panel.visible and p.dashboard._accessory_buttons[0].visible, "wired machines show their accessory buttons")
	p.dashboard._accessory_buttons[0].button_down.emit()
	await frames(3)
	check(main.vehicle.held[1], "holding an accessory picture holds its real control")
	p.dashboard._accessory_buttons[0].button_up.emit()
	await frames(3)
	check(not main.vehicle.held[1], "releasing the picture releases the control")
	# Missions share the test map, but must never get arcade toys or HUD.
	main.queue_free()
	await process_frame
	game.mission_scene = "res://missions/special_delivery.tscn"
	main = load("res://world/test_map.tscn").instantiate()
	root.add_child(main)
	await frames(2)
	check(main.mission != null and main.playground == null, "missions keep their own scene and scoring")
	main.queue_free()
	await process_frame
	print("RESULT playground: %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(1 if failures else 0)


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok" if ok else "FAIL", what])
	if not ok: failures += 1
