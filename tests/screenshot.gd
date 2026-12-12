extends SceneTree
## Renders PNG screenshots of any scene, from camera presets in tests/screenshot_presets.json.
## Needs a display (not --headless). On a server, run it under xvfb-run:
##
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method gl_compatibility --resolution 1280x720 \
##       --script res://tests/screenshot.gd -- <scene|all> <out_dir> [preset...]
##
##   all                         every preset in the file
##   res://garage/garage.tscn    only the presets for that scene (or one default shot if it has none)
##   preset...                   only these presets, by name
##
## Each preset loads its scene fresh, optionally spawns a blueprint / starts a mission,
## places the vehicle, holds input actions, runs a scripted action, simulates some
## seconds, points the camera and saves <out_dir>/<name>.png. See the JSON file for the fields.

const PRESETS_PATH := "res://tests/screenshot_presets.json"
const SIZE := Vector2i(1280, 720)

var failures := 0
var saved := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		_fail("usage: -- <scene|all> <out_dir> [preset...]")
		quit(2)
		return
	var scene: String = args[0]
	var out_dir := _absolute(args[1])
	var names := args.slice(2)
	DirAccess.make_dir_recursive_absolute(out_dir)
	# Inside the project? Keep Godot from importing the PNGs on the next editor open.
	if out_dir.begins_with(ProjectSettings.globalize_path("res://")) and not FileAccess.file_exists(out_dir.path_join(".gdignore")):
		FileAccess.open(out_dir.path_join(".gdignore"), FileAccess.WRITE)

	var presets := _pick(PartCatalog.load_json(PRESETS_PATH).get("presets", []), scene, names)
	if presets.is_empty():
		quit(1)
		return

	await process_frame # the Game autoload is ready from here on
	var game: Node = root.get_node("Game")
	game.persist = false # never overwrite the player's real best times

	for preset in presets:
		await _shoot(game, preset, out_dir)
	print("RESULT: %s (%d shots in %s)" % ["PASS" if failures == 0 else "%d FAILED" % failures, saved, out_dir])
	quit(0 if failures == 0 else 1)


## The presets to run: by name if any are given, else by scene.
func _pick(all: Array, scene: String, names: Array) -> Array:
	var out := []
	if not names.is_empty():
		for n in names:
			var found := all.filter(func(p): return p.name == n)
			if found.is_empty():
				_fail("no preset called '%s'" % n)
			out.append_array(found)
		return out
	if scene == "all":
		return all
	out = all.filter(func(p): return p.scene == scene)
	if out.is_empty():
		if not ResourceLoader.exists(scene):
			_fail("'%s' is not 'all' or a scene" % scene)
			return []
		print("no presets for %s, taking one shot from its own camera" % scene)
		out.append({"name": scene.get_file().get_basename(), "scene": scene, "seconds": 1.0})
	return out


func _shoot(game: Node, p: Dictionary, out_dir: String) -> void:
	# Fresh state for every shot.
	for action in InputMap.get_actions():
		Input.action_release(action)
	game.save = {"missions": {}}
	game.blueprint = PartCatalog.load_blueprint(p.blueprint) if p.has("blueprint") else {}
	game.mission_scene = p.get("mission", "")

	change_scene_to_file(p.scene)
	while current_scene == null or current_scene.scene_file_path != p.scene:
		await process_frame
	var scene := current_scene
	await physics_frame

	if p.has("vehicle") and scene.get("vehicle") != null:
		var v: Node3D = scene.vehicle
		var pose: Dictionary = p.vehicle
		v.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(pose.get("yaw", 0.0))), _vec(pose.position))
		if scene.get("camera") is ChaseCamera:
			scene.camera.snap()
	for action in p.get("hold", []):
		Input.action_press(action)
	if p.has("action"):
		_action(scene, p.action, p)

	var camera := root.get_viewport().get_camera_3d()
	for i in roundi(p.get("seconds", 0.0) * Engine.physics_ticks_per_second):
		await physics_frame
		_place_camera(camera, p)
	_place_camera(camera, p)
	# Let the renderer catch up with the last physics step.
	for i in 3:
		await process_frame

	var img := root.get_viewport().get_texture().get_image()
	var path := out_dir.path_join(p.name + ".png")
	img.save_png(path)
	var problem := _check(img)
	if problem != "":
		_fail("%s: %s" % [p.name, problem])
	else:
		saved += 1
		print("saved ", path)


func _place_camera(camera: Camera3D, p: Dictionary) -> void:
	if camera == null or not p.has("camera"):
		return # keep the scene's own camera (e.g. the chase camera following the vehicle)
	if camera is ChaseCamera:
		camera.target = null
	camera.global_position = _vec(p.camera.position)
	camera.look_at(_vec(p.camera.look_at))
	if p.camera.has("fov"):
		camera.fov = p.camera.fov


## Scripted actions a preset can ask for, by name.
func _action(scene: Node, action: String, p: Dictionary) -> void:
	match action:
		"paint_mode":
			for part: Dictionary in scene.parts:
				if part.part == "block":
					scene.paint_part(part, "#39a9ff" if part.cell.x == 0 else "#f17bb2")
			scene.set_mode("paint")
		"playground_rewards":
			# Staged feedback for review, with persistence disabled by _run().
			var playground: Node = scene.playground
			playground.award(500, "ring", scene.vehicle.global_position)
			playground.award(250, "jump", scene.vehicle.global_position)
			playground.award(250, "star", scene.vehicle.global_position)
		"deliver_cargo":
			# Drop the mission's cargo into the goal so the result screen shows.
			var m = scene.get("mission")
			if m == null:
				_fail("%s: deliver_cargo needs a mission" % p.name)
				return
			m.time = p.get("mission_time", m.time)
			m.cargo.global_position = m.goal.global_position + Vector3.UP
			m.cargo.linear_velocity = Vector3.ZERO
		"wire_mode":
			# Garage: turn on wire mode so the button badges show.
			if not scene.has_method("set_wiring"):
				_fail("%s: wire_mode needs the garage" % p.name)
				return
			scene.set_wiring(true)
		"gamepad":
			# Garage: act as if the pad was used last (cursor ring + pad hints).
			# "wire": true also turns on wire mode, to show the pad wire hints.
			if not scene.has_method("set_using_pad"):
				_fail("%s: gamepad needs the garage" % p.name)
				return
			scene.set_using_pad(true)
			if p.get("wire", false):
				scene.set_wiring(true)
		"remove_mode":
			# Garage: remove mode, pointing at the part in cell "cell" (it turns red).
			if not scene.has_method("set_mode"):
				_fail("%s: remove_mode needs the garage" % p.name)
				return
			scene.set_mode("remove")
			var c: Array = p.get("cell", [0, 0, 0])
			scene._set_highlight([Vector3i(int(c[0]), int(c[1]), int(c[2]))])
		"pick_part":
			# Garage: pick part "part" (as if its button was clicked). For a part that
			# goes on a mount, the free sockets light up; "mouse" (in 3D) moves the
			# mouse over that point too, so the ghost snaps there.
			if not scene.has_method("_select"):
				_fail("%s: pick_part needs the garage" % p.name)
				return
			scene._select(String(p.get("part", "block")))
			if p.has("mouse"):
				var m: Array = p.mouse
				var at: Vector2 = scene.camera.unproject_position(Vector3(m[0], m[1], m[2]))
				root.warp_mouse(at)
				scene._update_ghost()
		"part_card":
			# Garage: the info card for part "part", as if the mouse were over its button.
			if not scene.has_method("show_part_card"):
				_fail("%s: part_card needs the garage" % p.name)
				return
			scene.show_part_card(String(p.get("part", "block")))
		"hover_part":
			# Garage, build mode: outline the part in cell "cell" (and its mirror twin),
			# the way pointing the mouse at it does: it's what a right click removes.
			if not scene.has_method("what_goes"):
				_fail("%s: hover_part needs the garage" % p.name)
				return
			var hc: Array = p.get("cell", [0, 0, 0])
			var part: Dictionary = scene.part_at(Vector3i(int(hc[0]), int(hc[1]), int(hc[2])))
			if part.is_empty():
				_fail("%s: no part in cell %s" % [p.name, hc])
				return
			scene.overlay.outline(scene.what_goes(part).removed.map(func(x): return x.node))
		"replace_question":
			# Garage: the "replace it?" box. A saved vehicle with this name, then the
			# build cleared and a different one saved over it. The temporary save is
			# deleted straight away (the box already has its photo), so no real saves change.
			if not scene.has_method("_ask_replace"):
				_fail("%s: replace_question needs the garage" % p.name)
				return
			var old := PartCatalog.load_blueprint("res://data/blueprints/crane.json")
			old.name = "zz screenshot slot"
			var path := PartCatalog.save_blueprint(old)
			var bp: Dictionary = scene.to_blueprint()
			bp.name = old.name
			scene._ask_replace(bp, path)
			DirAccess.remove_absolute(path)
		"load_gallery":
			# Garage: open the "load a vehicle" picture grid.
			if not scene.has_method("_open_gallery"):
				_fail("%s: load_gallery needs the garage" % p.name)
				return
			scene._open_gallery()
		"press_button":
			# Test map: press accessory button "button" after "after" seconds (to let the vehicle land first).
			if scene.get("vehicle") == null:
				_fail("%s: press_button needs a vehicle" % p.name)
				return
			_press_later(scene, int(p.get("button", 1)), float(p.get("after", 0.0)))
		"grabber":
			if p.get("closed", false):
				var g: Dictionary = scene.vehicle.accessories.grabbers[0]
				var prop: RigidBody3D = preload("res://world/prop_kit.gd").spawn("crate")
				scene.add_child(prop)
				prop.global_position = g.body.to_global(g.pos + g.basis * Vector3(0, 0, -0.85))
				_press_later(scene, int(g.button), 0.6)
		"winch_lift":
			# Test map: a crate under the first winch's hook; tap its button to let the
			# hook down, then hold it from "hold_after" seconds on to lift the crate.
			if scene.get("vehicle") == null or scene.vehicle.winches.is_empty():
				_fail("%s: winch_lift needs a vehicle with a winch" % p.name)
				return
			var w: Dictionary = scene.vehicle.winches[0]
			var anchor: Vector3 = scene.vehicle.to_global(w.anchor)
			var crate: RigidBody3D = load("res://world/crate.tscn").instantiate()
			crate.mass = 40.0
			crate.position = Vector3(anchor.x, 0.5, anchor.z)
			scene.add_child(crate)
			_winch_later(int(w.button), float(p.get("hold_after", 1.5)))
		"charging":
			# Island: park the vehicle on charging mat "charger" (default the
			# Garage's), with its battery at "charge" (0..1), so it's charging.
			var ch: Node = scene.get_node_or_null("Town/Charger_" + String(p.get("charger", "garage")))
			if ch == null or scene.get("vehicle") == null:
				_fail("%s: charging needs the island and a vehicle" % p.name)
				return
			var pad: Transform3D = ch.pad_transform()
			var yaw := atan2(-pad.basis.z.x, -pad.basis.z.z)
			scene.vehicle.global_transform = Transform3D(Basis(Vector3.UP, yaw), pad.origin + Vector3(0, 1.0, 0))
			scene.vehicle.charge = scene.vehicle.charge_capacity * float(p.get("charge", 0.1))
			if scene.get("camera") is ChaseCamera:
				scene.camera.snap()
		"finish_task":
			# Island: world task "task" is done, as if solved (its flag goes up and,
			# for the lighthouse, the lamp lights).
			var tk: Node = scene.get_node("Tasks").task(String(p.get("task", ""))) if scene.has_node("Tasks") else null
			if tk == null:
				_fail("%s: finish_task needs the island and a task id" % p.name)
				return
			tk._finish(true)
		"fleet":
			# Free driving: bring out each blueprint in "fleet" as if from the garage
			# (they park beside the start, see world/main.gd arrive).
			if not scene.has_method("arrive"):
				_fail("%s: fleet needs a map" % p.name)
				return
			for path: String in p.get("fleet", []):
				scene.arrive(PartCatalog.load_blueprint(path))
		_:
			_fail("%s: unknown action '%s'" % [p.name, action])


func _winch_later(button: int, hold_after: float) -> void:
	var action := "accessory_%d" % button
	for i in 20:
		await physics_frame
	Input.action_press(action) # a tap: the hook goes down
	for i in 3:
		await physics_frame
	Input.action_release(action)
	for i in roundi(hold_after * Engine.physics_ticks_per_second):
		await physics_frame
	Input.action_press(action) # hold: reel in (released by the next shot's reset)


func _press_later(scene: Node, button: int, after: float) -> void:
	for i in roundi(after * Engine.physics_ticks_per_second):
		await physics_frame
	if is_instance_valid(scene) and scene.vehicle:
		scene.vehicle.press_button(button)


## Catches the obvious failures: wrong size, or one flat colour (a blank frame).
func _check(img: Image) -> String:
	if img.get_size() != SIZE:
		return "image is %s, expected %s" % [img.get_size(), SIZE]
	var first := img.get_pixel(0, 0)
	for y in range(0, img.get_height(), 40):
		for x in range(0, img.get_width(), 40):
			if not img.get_pixel(x, y).is_equal_approx(first):
				return ""
	return "frame is blank (all one colour)"


func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _absolute(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	if path.is_absolute_path():
		return path
	return OS.get_environment("PWD").path_join(path)


func _fail(what: String) -> void:
	printerr("  FAIL  " + what)
	failures += 1
