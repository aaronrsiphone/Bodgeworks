extends SceneTree
## Clicks around the garage like a player would, then test drives the result.
## Needs a display (mouse picking): run with xvfb-run on a server. Exits 1 if any check fails.
## godot --path . --rendering-method gl_compatibility --script res://tests/garage_test.gd -- out_dir

var garage: Node
var frame := 0
var out_dir := ""
var failures := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else ""
	change_scene_to_file("res://garage/garage.tscn")


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		garage = current_scene
		check(garage.parts.size() == 12, "starts with the buggy (12 parts), got %d" % garage.parts.size())
		_shot("garage_01_start.png")
		# Point at the top of the seat at (0,1,1) and click: should stack a block on it at (0,2,1).
		_click_cell_top(Vector3(0, 1, 1), MOUSE_BUTTON_LEFT)
	if frame == 10:
		check(garage.parts.has(Vector3i(0, 2, 1)), "left click stacked a block on top of the seat")
		_select_key(KEY_6) # propeller
		_click_cell_top(Vector3(1, 1, 2), MOUSE_BUTTON_LEFT) # on top of the engine
	if frame == 15:
		check(garage.parts.get(Vector3i(1, 2, 2), {}).get("part") == "propeller", "picked propeller with key 6 and placed it")
		_click_cell_top(Vector3(1, 2, 2), MOUSE_BUTTON_RIGHT) # remove it again
	if frame == 20:
		check(not garage.parts.has(Vector3i(1, 2, 2)), "right click removed the propeller")
		_key(KEY_Z, true) # undo the removal
	if frame == 22:
		check(garage.parts.has(Vector3i(1, 2, 2)), "ctrl+z brought it back")
		# Remove mode: no right click needed. The tool button turns it on, then a left click removes.
		garage._mode_buttons["remove"].emit_signal("pressed")
		_click_cell_top(Vector3(1, 2, 2), MOUSE_BUTTON_LEFT)
	if frame == 24:
		check(garage.mode == "remove", "the bin button turned on remove mode")
		check(not garage.parts.has(Vector3i(1, 2, 2)), "left click in remove mode removed the propeller")
		check(garage.parts.size() == 13, "remove mode took away only that part (13), got %d" % garage.parts.size())
		_key(KEY_Z, true)
		_key(KEY_X) # X toggles remove mode back off
	if frame == 25:
		check(garage.parts.has(Vector3i(1, 2, 2)), "ctrl+z brought it back")
		check(garage.mode == "build", "X turned remove mode off again")
		check(garage.why_not(Vector3i(8, 0, 8)) != "", "floating parts far from the vehicle are not allowed")
		check(garage.why_not(Vector3i(0, 0, 1)) != "", "can't place inside an existing part")
		_shot("garage_02_built.png")
		# Thin parts: put a plate on the block we stacked on the seat.
		_select_part("plate")
		_click_cell_top(Vector3(0, 2, 1), MOUSE_BUTTON_LEFT)
	if frame == 30:
		check(garage.parts.get(Vector3i(0, 3, 1), {}).get("part") == "plate", "picked the plate and placed it")
		# The plate is thin: its top is 0.3 m below the middle of its cell. Clicking there stacks on it.
		_click_cell_top(Vector3(0, 3, 1), MOUSE_BUTTON_LEFT, -0.3)
	if frame == 35:
		check(garage.parts.get(Vector3i(0, 4, 1), {}).get("part") == "plate", "clicking the top of a thin plate stacks the next part in the cell above")
		_key(KEY_Z, true)
	if frame == 38:
		_key(KEY_Z, true) # undo both plates so the counts below stay the same
	if frame == 42:
		check(not garage.parts.has(Vector3i(0, 3, 1)), "ctrl+z removed the plates again")
		# Wiring: a spring on top of the propeller, wired to button 1.
	if frame == 46:
		_select_part("spring")
		_click_cell_top(Vector3(1, 2, 2), MOUSE_BUTTON_LEFT) # on top of the propeller
	if frame == 50:
		check(garage.parts.get(Vector3i(1, 3, 2), {}).get("part") == "spring", "picked the spring and placed it")
		_key(KEY_B) # wire mode
		_click_cell_top(Vector3(1, 3, 2), MOUSE_BUTTON_LEFT) # spring: unwired -> button 1
	if frame == 55:
		check(garage.wiring, "B turned on wire mode")
		var spring: Dictionary = garage.parts.get(Vector3i(1, 3, 2), {})
		check(spring.get("button") == 1, "clicking the spring in wire mode wired it to button 1")
		check(spring.node.get_node_or_null("Badge") != null, "the spring shows a button badge")
		_click_cell_top(Vector3(0, 2, 1), MOUSE_BUTTON_LEFT) # a block can't be wired
	if frame == 60:
		check(garage.parts[Vector3i(0, 2, 1)].button == 0, "blocks can't be wired to a button")
		check(garage.parts.size() == 15, "clicks in wire mode didn't add parts (15), got %d" % garage.parts.size())
		_shot("garage_03_wiring.png")
		# Save and load it back: the wiring must survive. Use a test-only name so
		# we never overwrite one of the player's own vehicles.
		var bp: Dictionary = garage.to_blueprint()
		bp.name = "zz garage test wiring"
		var path := PartCatalog.save_blueprint(bp)
		garage.clear()
		garage._load_blueprint(PartCatalog.load_blueprint(path))
		DirAccess.remove_absolute(path)
		check(garage.parts.get(Vector3i(1, 3, 2), {}).get("button") == 1, "the spring's button survived save and load")
		garage._name_edit.text = "My Vehicle"
		_key(KEY_B) # wire mode off again
	if frame == 65:
		check(not garage.wiring, "B turned wire mode off")
		_key(KEY_G)
	if frame == 125:
		var main := current_scene
		check(main.name == "TestMap", "G switched to the test map")
		check(main.vehicle.parts.size() == 15, "test map drives the garage build (15 parts), got %d" % main.vehicle.parts.size())
		check(main.vehicle.buttons.has(1), "the vehicle has a part on button 1")
		_shot("garage_04_test_drive.png")
		_key(KEY_G)
	if frame == 155:
		check(current_scene.name == "Garage" and current_scene.parts.size() == 15, "G went back to the garage with the build kept")
		check(current_scene.parts.get(Vector3i(1, 3, 2), {}).get("button") == 1, "...including the wiring")
		# Mirror mode. The build spans x = -1 .. 2, so the mirror line is at x = 0.5
		# (stored doubled as mirror_x2 = 1) and cell x mirrors to 1 - x.
		garage = current_scene
		_key(KEY_M)
		_select_key(KEY_1) # block
	if frame == 160:
		check(garage.mirror_on and garage.mirror_x2 == 1, "M turned mirror on with the line at x = 0.5 (x2 = %d)" % garage.mirror_x2)
		check(garage.mirror_rot(1) == 3 and garage.mirror_rot(3) == 1 and garage.mirror_rot(0) == 0 and garage.mirror_rot(2) == 2, "mirrored rotation swaps left and right")
		check(garage.mirror_rot(4) == 4 and garage.mirror_rot(5) == 5, "rotations without a left or right (4, 5) stay the same")
		# Fill the gap between the left wheels so (-2,0,1) has something to touch.
		garage.build_at(Vector3i(-1, 0, 1))
		check(garage.parts.has(Vector3i(-1, 0, 1)) and garage.parts.has(Vector3i(2, 0, 1)), "mirror placed a twin at (2,0,1)")
		garage.build_at(Vector3i(-2, 0, 1))
	if frame == 165:
		check(garage.parts.has(Vector3i(-2, 0, 1)) and garage.parts.has(Vector3i(3, 0, 1)), "placing at (-2,0,1) also filled the mirrored cell (3,0,1)")
		check(garage.parts.size() == 19, "four parts added as two pairs (19), got %d" % garage.parts.size())
		_shot("garage_04_mirror.png")
		_key(KEY_Z, true)
	if frame == 170:
		check(not garage.parts.has(Vector3i(-2, 0, 1)) and not garage.parts.has(Vector3i(3, 0, 1)), "one ctrl+z removed both mirrored parts")
		check(garage.parts.has(Vector3i(-1, 0, 1)) and garage.parts.has(Vector3i(2, 0, 1)), "...and kept the earlier pair")
		check(garage.why_not_pair(Vector3i(-2, 0, 3)) != "", "a pair is refused when it doesn't touch the vehicle")
		garage.remove_at(Vector3i(2, 0, 1))
		check(not garage.parts.has(Vector3i(-1, 0, 1)) and not garage.parts.has(Vector3i(2, 0, 1)), "removing a part also removed its twin")
		_key(KEY_M)
	if frame == 175:
		check(not garage.mirror_on, "M turned mirror off again")
		garage.build_at(Vector3i(-1, 0, 1))
		check(garage.parts.has(Vector3i(-1, 0, 1)) and not garage.parts.has(Vector3i(2, 0, 1)), "with mirror off only one part is placed")
		_check_rotations()
		# An old save with a Fuel Tank loads it as a Battery (the part was renamed).
		var old_path := "user://zz_garage_test_old_save.json"
		var f := FileAccess.open(old_path, FileAccess.WRITE)
		f.store_string('{"name": "old", "parts": [{"part": "fuel_tank", "pos": [0, 0, 0]}]}')
		f.close()
		var old := PartCatalog.load_blueprint(old_path)
		DirAccess.remove_absolute(old_path)
		check(old.parts[0].part == "battery", "an old save's fuel_tank loads as a battery")
		print("RESULT garage: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
		quit(1 if failures > 0 else 0)
		return true
	if frame > 600:
		check(false, "finished within 600 frames (stuck at frame %d)" % frame)
		quit(1)
		return true
	return false


## Every part (but wheels) can sit 24 ways: point down, point up, roll onto its side.
func _check_rotations() -> void:
	var seen := {}
	var all_ok := true
	for i in PartCatalog.ROT_COUNT:
		var b := PartCatalog.rot_basis(i)
		seen[str((b * Vector3.FORWARD).round(), (b * Vector3.UP).round())] = true
		all_ok = all_ok and PartCatalog.rot_index(b) == i and garage.mirror_rot(garage.mirror_rot(i)) == i
	check(seen.size() == 24, "the 24 rot values are 24 different ways to sit (got %d)" % seen.size())
	check(all_ok, "rot_index undoes rot_basis, and mirroring twice gets you back")
	check((PartCatalog.rot_basis(4) * Vector3.FORWARD).is_equal_approx(Vector3.DOWN), "old rot 4 still points down")
	check(absf((PartCatalog.rot_basis(6) * Vector3.UP).y) < 0.01, "rot 6 rolls a part onto its side (a wing becomes a rudder)")

	# The tool buttons: tip points a spring's front down or up, roll stands a wing on its edge.
	_select_part("spring")
	garage.rot = 0
	garage.rotate_part("tip")
	var front := PartCatalog.rot_basis(garage.rot) * Vector3.FORWARD
	check(absf(front.y) > 0.99, "tip points the spring's front up or down (front = %s)" % front)
	garage.rotate_part("tip")
	garage.rotate_part("tip")
	front = PartCatalog.rot_basis(garage.rot) * Vector3.FORWARD
	check(front.is_equal_approx(Vector3.DOWN) or front.is_equal_approx(Vector3.UP), "...whichever way you tip it")
	garage.rot = 0
	_select_part("flat_wing")
	garage.rotate_part("roll")
	var wing_up := PartCatalog.rot_basis(garage.rot) * Vector3.UP
	check(absf(wing_up.y) < 0.01, "roll stands a wing on its edge (its up = %s)" % wing_up)
	var cell := Vector3i(0, 2, 2) # on top of the engine
	garage.build_at(cell)
	check(garage.parts.get(cell, {}).get("rot") == garage.rot, "the rolled wing was placed as a rudder")
	var bp: Dictionary = garage.to_blueprint()
	garage._load_blueprint(bp)
	check(garage.parts.get(cell, {}).get("rot") == garage.rot, "the rudder's roll survived save and load")
	garage.rot = 0
	garage._select("wheel") # (a key press would only arrive next frame)
	garage.rotate_part("tip")
	check(garage.rot == 0, "wheels can't be tipped over")


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


## Clicks the top of the part in this cell. top is how high its top is above the
## cell's middle: 0.5 for a whole-cell part, less for a thin one.
func _click_cell_top(cell: Vector3, button: MouseButton, top := 0.5) -> void:
	var cam: Camera3D = garage.camera
	var pos := cam.unproject_position(cell + Vector3(0, top, 0))
	root.warp_mouse(pos)
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	Input.parse_input_event(motion)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.position = pos
		Input.parse_input_event(e)


func _select_key(code: Key) -> void:
	_key(code)


## Picks a part by id, like a player would: its number key if it has one (1-9),
## else a click on its button. So the test doesn't break when parts.json grows.
func _select_part(id: String) -> void:
	var i: int = garage.part_ids.find(id)
	if i >= 0 and i < 9:
		_key(KEY_1 + i)
	else:
		garage._part_buttons[id].emit_signal("pressed")


func _key(code: Key, ctrl := false) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.ctrl_pressed = ctrl
		e.pressed = pressed
		Input.parse_input_event(e)


func _shot(name: String) -> void:
	if out_dir != "":
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name))
