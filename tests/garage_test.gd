extends SceneTree
## Clicks around the garage like a player would, then test drives the result.
## Needs a display (mouse picking): run with xvfb-run on a server. Exits 1 if any check fails.
## godot --path . --rendering-method gl_compatibility --script res://tests/garage_test.gd -- out_dir

var garage: Node
var frame := 0
var out_dir := ""
var failures := 0
var step := 0 # the later checks run one step at a time, see _step()
var step_at_ms := 0
var step_at_frame := 0
var processed_seconds := 0.0
var axis_hold_until := 0.0
const LAST_STEP := 25
var _x0 := 0.0 # gamepad checks: where the cursor / camera was before
var _yaw0 := 0.0
var _dist0 := 0.0
var _saved_bp := {} # the pad-built vehicle, put back before Start


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else ""
	change_scene_to_file("res://garage/garage.tscn")


func _process(delta: float) -> bool:
	processed_seconds += delta
	frame += 1
	if frame == 5:
		garage = current_scene
		check(garage.parts.size() == 12, "starts with the buggy (12 parts), got %d" % garage.parts.size())
		_shot("garage_01_start.png")
		# Point at the top of the seat at (0,1,1) and click: should stack a block on it at (0,2,1).
		_click_cell_top(Vector3(0, 1, 1), MOUSE_BUTTON_LEFT)
	if frame == 10:
		check(_has(Vector3i(0, 2, 1)), "left click stacked a block on top of the seat")
		_select_key(KEY_6) # propeller
		_click_cell_top(Vector3(1, 1, 2), MOUSE_BUTTON_LEFT) # on top of the engine
	if frame == 15:
		check(garage.part_at(Vector3i(1, 2, 2)).get("part") == "propeller", "picked propeller with key 6 and placed it")
		_click_cell_top(Vector3(1, 2, 2), MOUSE_BUTTON_RIGHT) # remove it again
	if frame == 20:
		check(not _has(Vector3i(1, 2, 2)), "right click removed the propeller")
		_key(KEY_Z, true) # undo the removal
	if frame == 22:
		check(_has(Vector3i(1, 2, 2)), "ctrl+z brought it back")
		# Remove mode: no right click needed. The tool button turns it on, then a left click removes.
		garage._mode_buttons["remove"].emit_signal("pressed")
		_click_cell_top(Vector3(1, 2, 2), MOUSE_BUTTON_LEFT)
	if frame == 24:
		check(garage.mode == "remove", "the bin button turned on remove mode")
		check(not _has(Vector3i(1, 2, 2)), "left click in remove mode removed the propeller")
		check(garage.parts.size() == 13, "remove mode took away only that part (13), got %d" % garage.parts.size())
		_key(KEY_Z, true)
		_key(KEY_X) # X toggles remove mode back off
	if frame == 25:
		check(_has(Vector3i(1, 2, 2)), "ctrl+z brought it back")
		check(garage.mode == "build", "X turned remove mode off again")
		check(garage.why_not(Vector3i(8, 0, 8)) != "", "floating parts far from the vehicle are not allowed")
		check(garage.why_not(Vector3i(0, 0, 1)) != "", "can't place inside an existing part")
		_shot("garage_02_built.png")
		# Thin parts: put a plate on the block we stacked on the seat.
		_select_part("plate")
		_click_cell_top(Vector3(0, 2, 1), MOUSE_BUTTON_LEFT)
	if frame == 30:
		check(garage.part_at(Vector3i(0, 3, 1)).get("part") == "plate", "picked the plate and placed it")
		# The plate is thin: its top is 0.3 m below the middle of its cell. Clicking
		# there with a block puts the block in the plate's own cell, sitting on it.
		_select_key(KEY_1) # block
		_click_cell_top(Vector3(0, 3, 1), MOUSE_BUTTON_LEFT, -0.3)
	if frame == 35:
		var on_plate: Dictionary = garage.part_at(Vector3i(0, 3, 1))
		check(on_plate.get("part") == "block" and garage.parts_in(Vector3i(0, 3, 1)).size() == 2, "clicking the top of a thin plate puts the block in the plate's own cell")
		check(not _has(Vector3i(0, 4, 1)), "...not floating in the cell above")
		_key(KEY_Z, true)
	if frame == 38:
		_key(KEY_Z, true) # undo both plates so the counts below stay the same
	if frame == 42:
		check(not _has(Vector3i(0, 3, 1)), "ctrl+z removed the plate and the block again")
		# Wiring: a spring on top of the propeller, wired to button 1.
	if frame == 46:
		_select_part("spring")
		_click_cell_top(Vector3(1, 2, 2), MOUSE_BUTTON_LEFT) # on top of the propeller
	if frame == 50:
		check(garage.part_at(Vector3i(1, 3, 2)).get("part") == "spring", "picked the spring and placed it")
		_key(KEY_B) # wire mode
		_click_cell_top(Vector3(1, 3, 2), MOUSE_BUTTON_LEFT) # spring: unwired -> button 1
	if frame == 55:
		check(garage.wiring, "B turned on wire mode")
		var spring: Dictionary = garage.part_at(Vector3i(1, 3, 2))
		check(spring.get("button") == 1, "clicking the spring in wire mode wired it to button 1")
		check(spring.node.get_node_or_null("Badge") != null, "the spring shows a button badge")
		_click_cell_top(Vector3(0, 2, 1), MOUSE_BUTTON_LEFT) # a block can't be wired
	if frame == 60:
		check(garage.part_at(Vector3i(0, 2, 1)).button == 0, "blocks can't be wired to a button")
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
		check(garage.part_at(Vector3i(1, 3, 2)).get("button") == 1, "the spring's button survived save and load")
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
		check(current_scene.part_at(Vector3i(1, 3, 2)).get("button") == 1, "...including the wiring")
		var island_buttons := current_scene.find_children("*", "Button", true, false).filter(
			func(b): return b.tooltip_text.begins_with("Drive on the island"))
		check(island_buttons.size() == 1, "the top bar has a drive-on-the-island button")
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
		check(_has(Vector3i(-1, 0, 1)) and _has(Vector3i(2, 0, 1)), "mirror placed a twin at (2,0,1)")
		garage.build_at(Vector3i(-2, 0, 1))
	if frame == 165:
		check(_has(Vector3i(-2, 0, 1)) and _has(Vector3i(3, 0, 1)), "placing at (-2,0,1) also filled the mirrored cell (3,0,1)")
		check(garage.parts.size() == 19, "four parts added as two pairs (19), got %d" % garage.parts.size())
		_shot("garage_04_mirror.png")
		_key(KEY_Z, true)
	if frame == 170:
		check(not _has(Vector3i(-2, 0, 1)) and not _has(Vector3i(3, 0, 1)), "one ctrl+z removed both mirrored parts")
		check(_has(Vector3i(-1, 0, 1)) and _has(Vector3i(2, 0, 1)), "...and kept the earlier pair")
		check(garage.why_not_pair(Vector3i(-2, 0, 3)) != "", "a pair is refused when it doesn't touch the vehicle")
		garage.remove_at(Vector3i(2, 0, 1))
		check(not _has(Vector3i(-1, 0, 1)) and not _has(Vector3i(2, 0, 1)), "removing a part also removed its twin")
		_key(KEY_M)
	if frame == 175:
		check(not garage.mirror_on, "M turned mirror off again")
		garage.build_at(Vector3i(-1, 0, 1))
		check(_has(Vector3i(-1, 0, 1)) and not _has(Vector3i(2, 0, 1)), "with mirror off only one part is placed")
		_check_rotations()
		# An old save with a Fuel Tank loads it as a Battery (the part was renamed).
		var old_path := "user://zz_garage_test_old_save.json"
		var f := FileAccess.open(old_path, FileAccess.WRITE)
		f.store_string('{"name": "old", "parts": [{"part": "fuel_tank", "pos": [0, 0, 0]}]}')
		f.close()
		var old := PartCatalog.load_blueprint(old_path)
		DirAccess.remove_absolute(old_path)
		check(old.parts[0].part == "battery", "an old save's fuel_tank loads as a battery")
		# --- Thin parts sit on a cell face: a block on a plate shares its cell. ---
		# (Below, parts are picked with _select(): key presses only arrive next frame.)
		garage.clear()
		garage._select("plate")
		garage.build_at(Vector3i(0, 0, 0)) # the first part can go anywhere
		garage._select("block")
		check(garage.why_not(Vector3i(0, 1, 0)) != "", "a block in the cell above a plate isn't touching it (the plate's top half is empty)")
		check(garage.why_not(Vector3i(0, 0, 0)) == "", "a block can go in the plate's own cell, on top of it")
		_click_cell_top(Vector3(0, 0, 0), MOUSE_BUTTON_LEFT, -0.3) # click the plate's top
	if frame == 180:
		var block: Dictionary = garage.part_at(Vector3i(0, 0, 0))
		var plate: Dictionary = {}
		for p in garage.parts_in(Vector3i(0, 0, 0)):
			if p.part == "plate":
				plate = p
		check(block.get("part") == "block" and not plate.is_empty(), "clicking the plate's top put the block in the plate's cell")
		if block.get("part") == "block" and not plate.is_empty():
			# Real shapes: the block's bottom must not be above the plate's top (no gap).
			var block_box: AABB = PartCatalog.grid_boxes(block)[0]
			var plate_box: AABB = PartCatalog.grid_boxes(plate)[0]
			check(block_box.position.y <= plate_box.end.y + 0.001, "the block sits on the plate with no gap (block bottom %.2f, plate top %.2f)" % [block_box.position.y, plate_box.end.y])
			check(is_equal_approx(block.node.global_position.y, 0.0), "the block is at the plate's cell height (y = %.2f)" % block.node.global_position.y)
			check(plate.node.get_node("Look").scale.x < 1.0, "the plate tucks inside the block so they don't flicker")
		check(garage.why_not(Vector3i(0, 0, 0)) != "", "only one full part per cell")
		garage._select("plate")
		check(garage.why_not(Vector3i(0, 0, 0)) != "", "only one plate per cell face")
		garage._select("wall")
		check(garage.why_not(Vector3i(0, 0, 0)) == "", "a wall can share the cell too (it's on a different face)")
		_shot("garage_05_block_on_plate.png")
		# --- Removing a part drops whatever it was holding up. ---
		garage.clear()
		garage.place(Vector3i(0, 0, 0), "seat")
		garage.place(Vector3i(0, 1, 0), "block")
		garage.place(Vector3i(0, 2, 0), "block")
		garage.remove_at(Vector3i(0, 1, 0))
		check(garage.parts.size() == 1 and not _has(Vector3i(0, 2, 0)), "removing the middle of a stack drops the part above it too (%d left)" % garage.parts.size())
		_key(KEY_Z, true)
	if frame == 185:
		check(garage.parts.size() == 3 and _has(Vector3i(0, 1, 0)) and _has(Vector3i(0, 2, 0)), "one ctrl+z brings back both")
		# --- Big parts: a test-only 1 x 1 x 3 beam. ---
		PartCatalog.parts()["zz_test_beam"] = {"name": "Test Beam", "mass": 30, "buoyancy": 60, "color": "#888888", "footprint": [1, 1, 3]}
		garage.clear()
		garage.place(Vector3i(0, 0, -1), "seat")
		garage._select("zz_test_beam")
		check(garage.build_at(Vector3i(0, 0, 0)), "placed the 1 x 1 x 3 beam")
		var cells: Array = PartCatalog.cells(PartCatalog.get_part("zz_test_beam"), Vector3i(0, 0, 0), 0)
		check(cells == [Vector3i(0, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, 2)], "the beam fills three cells going back: %s" % [cells])
		garage._select("block")
		check(garage.why_not(Vector3i(0, 0, 1)) != "" and garage.why_not(Vector3i(0, 0, 2)) != "", "can't put a block in any of the beam's cells")
		check(garage.why_not(Vector3i(0, 0, 3)) == "", "a block can go right behind the beam's far end")
		# Mirror mode works out the twin's own cell so its cells mirror exactly.
		garage.mirror_x2 = 0
		var twin: Dictionary = garage.mirror_of("zz_test_beam", Vector3i(1, 0, 0), 1)
		var mine: Array = PartCatalog.cells(PartCatalog.get_part("zz_test_beam"), Vector3i(1, 0, 0), 1)
		var mirrored := []
		for c in mine:
			mirrored.append(garage.mirror_cell(c))
		var theirs: Array = PartCatalog.cells(PartCatalog.get_part("zz_test_beam"), twin.cell, twin.rot)
		mirrored.sort()
		theirs.sort()
		check(theirs == mirrored, "the mirror twin of a turned beam fills the mirrored cells (%s)" % [theirs])
		_click_cell_top(Vector3(0, 0, 2), MOUSE_BUTTON_RIGHT) # right click the beam's far end
	if frame == 190:
		check(garage.parts.size() == 1 and not _has(Vector3i(0, 0, 0)), "right clicking the beam's far end removed the whole beam")
		PartCatalog.parts().erase("zz_test_beam")
		for id in ["big_wheel", "huge_wheel"]:
			garage.clear()
			garage.place(Vector3i.ZERO, "seat")
			garage.mirror_x2 = 0
			garage.mirror_on = true
			garage._select(id)
			check(garage.build_at(Vector3i(1, 0, 0)), "%s places as a mirrored pair" % id)
			var twin: Dictionary = garage.mirror_of(id, Vector3i(1, 0, 0), 0)
			check(garage.parts.size() == 3 and garage.part_at(twin.cell).get("part") == id, "%s pair fills both sides of the seat" % id)
			var mine: Array = PartCatalog.cells(PartCatalog.get_part(id), Vector3i(1, 0, 0), 0)
			var theirs: Array = PartCatalog.cells(PartCatalog.get_part(id), twin.cell, 0)
			check(mine.all(func(c): return theirs.has(garage.mirror_cell(c))), "%s mirrors every footprint cell" % id)
			garage._select("block")
			check(garage.why_not(Vector3i(1, 1, 1)) != "", "%s blocks placement inside its upper footprint" % id)
			garage._select(id)
			check(PartCatalog.rot_count(PartCatalog.get_part(id)) == 1, "%s stays at rot 0" % id)
		garage.mirror_on = false
		# A starter must be editable using the same floor/slot rules as a new build.
		garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/dumper.json"))
		var wheels: Array = garage.parts.filter(func(p): return p.part == "huge_wheel").duplicate(true)
		var count: int = garage.parts.size()
		for wheel in wheels:
			garage.remove_at(wheel.cell)
			check(garage.parts.size() == count - 1, "removing Dumper wheel at %s keeps the rest attached" % wheel.cell)
			garage._select("huge_wheel")
			check(garage.why_not(wheel.cell) == "", "Dumper wheel at %s is legal above the garage floor" % wheel.cell)
			check(garage.build_at(wheel.cell) and garage.parts.size() == count, "Dumper wheel at %s can be refitted" % wheel.cell)

		step_at_ms = Time.get_ticks_msec()
	if step > LAST_STEP:
		# The last step pressed Start (test drive): wait for the test map to load.
		if current_scene != null and current_scene.name == "TestMap" and current_scene.get("vehicle") != null:
			check(current_scene.vehicle.parts.size() == 13, "Start test drove the pad-built vehicle (13 parts), got %d" % current_scene.vehicle.parts.size())
			print("RESULT garage: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
			quit(1 if failures > 0 else 0)
			return true
	elif frame > 190 and frame >= step_at_frame and processed_seconds >= axis_hold_until and Time.get_ticks_msec() >= step_at_ms:
		# From here on, steps wait for time rather than frames, because the
		# falling-off animation runs on the clock (and frames can be very fast).
		step_at_ms = Time.get_ticks_msec() + 150
		# Buffered analogue events must reach Input, then the garage/camera's
		# _process must read them before the following assertion. A slow software
		# renderer can spend all 150 ms on one frame; wall time alone wasn't enough.
		step_at_frame = frame + 3
		_step(step)
		step += 1
	if frame > 2000:
		check(false, "finished within 2000 frames (stuck at frame %d)" % frame)
		quit(1)
		return true
	return false


## The later checks, one step at a time (150 ms apart, so clicks have arrived).
## Parts are picked with _select(): key presses only arrive next frame.
func _step(n: int) -> void:
	match n:
		0:
			# Clicking right next to the corner of a block's top still stacks on
			# that block, not diagonally off the corner.
			garage.clear()
			garage.place(Vector3i(0, 0, 0), "seat")
			garage._select("block")
			_click_point(Vector3(0.47, 0.5, 0.47), MOUSE_BUTTON_LEFT)
		1:
			check(_has(Vector3i(0, 1, 0)) and garage.parts.size() == 2, "a click right by the corner of the top stacks on that part (%s)" % [_cells()])
			# A wall is thin too: clicking its open side puts the block in the wall's own cell.
			garage.clear()
			garage.place(Vector3i(0, 0, 0), "seat")
			garage.place(Vector3i(0, 0, 1), "wall", 2) # turned round: on the front face, against the seat
			garage._select("block")
			_click_point(Vector3(0, 0, 0.7), MOUSE_BUTTON_LEFT) # the wall's back side
		2:
			check(garage.part_at(Vector3i(0, 0, 1)).get("part") == "block" and garage.parts_in(Vector3i(0, 0, 1)).size() == 2, "clicking a wall's open side puts the block in the wall's cell (%s)" % [_cells()])
			# Mirror mode: removing a part and its twin drops what both were holding.
			garage.clear()
			garage.place(Vector3i(0, 0, 0), "seat")
			garage.set_mirror(true) # line through the seat: x = 0
			for c in [Vector3i(-1, 0, 0), Vector3i(1, 0, 0), Vector3i(-1, 1, 0), Vector3i(1, 1, 0)]:
				garage.place(c, "block")
			garage.remove_at(Vector3i(-1, 0, 0))
			check(garage.parts.size() == 1 and garage.part_at(Vector3i(0, 0, 0)).get("part") == "seat", "in mirror mode, removing a part and its twin dropped both blocks on top (%s)" % [_cells()])
			step_at_ms = Time.get_ticks_msec() + 1200 # let the fall animation finish
		3:
			var bodies := 0
			for child in garage.build_root.get_children():
				if not child.is_queued_for_deletion():
					bodies += 1
			check(bodies == garage.parts.size(), "fallen parts are cleaned up after their animation (%d bodies, %d parts)" % [bodies, garage.parts.size()])
			garage.undo()
			check(garage.parts.size() == 5, "one undo brought back all four blocks (%d parts)" % garage.parts.size())
			garage.set_mirror(false)
			# An old save: the seat one cell above two plates (the old garage built it like that).
			garage._load_blueprint({"name": "old", "parts": [
				{"part": "plate", "pos": [0, 0, 0]}, {"part": "plate", "pos": [1, 0, 0]},
				{"part": "seat", "pos": [0, 1, 0]}, {"part": "block", "pos": [0, 2, 0]}]})
			check(garage.parts.size() == 4, "an old save loads all its parts")
			check(not _status_says("aren't touching"), "...and isn't warned about (it drives in one piece)")
			garage.remove_at(Vector3i(1, 0, 0))
			check(garage.parts.size() == 3, "removing a plate from an old save drops nothing else (%s)" % [_cells()])
		4:
			# A save with a really loose part (from before parts fell off) gets a warning.
			garage._load_blueprint({"name": "loose", "parts": [{"part": "seat", "pos": [0, 0, 0]}, {"part": "block", "pos": [0, 3, 0]}]})
			check(garage.parts.size() == 2, "the garage keeps a loose part from an old save, so you can see it")
			check(_status_says("aren't touching"), "...and the panel warns that it will fall off")
			# The ghost of a big part is red when any of its cells is taken.
			PartCatalog.parts()["zz_test_beam"] = {"name": "Test Beam", "mass": 30, "buoyancy": 60, "color": "#888888", "footprint": [1, 1, 3]}
			garage.clear()
			garage.place(Vector3i(0, 0, 0), "seat")
			garage.place(Vector3i(1, 0, -2), "block")
			garage._select("zz_test_beam")
			garage.rot = 2 # going forward, away from the camera: (1,0,0), (1,0,-1), (1,0,-2)
			_hover(Vector3(1, -0.5, 0))
		5:
			check(garage._ghost_cell == Vector3i(1, 0, 0) and not garage._ghost_ok and garage._ghost_reason.contains("already"), "the beam's ghost is red when its far end hits a block (%s: %s)" % [garage._ghost_cell, garage._ghost_reason])
			_hover(Vector3(-1, -0.5, 0))
		6:
			check(garage._ghost_cell == Vector3i(-1, 0, 0) and garage._ghost_ok, "...and fine beside the seat where all three cells are free (%s: %s)" % [garage._ghost_cell, garage._ghost_reason])
			_click_point(Vector3(-1, -0.5, 0), MOUSE_BUTTON_LEFT)
		7:
			var beam: Dictionary = garage.part_at(Vector3i(-1, 0, -2))
			check(beam.get("part") == "zz_test_beam" and beam.cell == Vector3i(-1, 0, 0), "clicking placed the beam, and its far cell finds it")
			# Mirror twins of parts that are wide sideways, every way round: the twin's
			# cells must be exactly the mirror of the original's.
			PartCatalog.parts()["zz_test_wide"] = {"name": "Wide", "mass": 30, "buoyancy": 60, "color": "#888888", "footprint": [3, 1, 2]}
			var wide := PartCatalog.get_part("zz_test_wide")
			for x2 in [0, 1]: # mirror line through a cell middle, and on a cell edge
				garage.mirror_x2 = x2
				for r in 4:
					var twin: Dictionary = garage.mirror_of("zz_test_wide", Vector3i(2, 0, 1), r)
					var want := []
					for c in PartCatalog.cells(wide, Vector3i(2, 0, 1), r):
						want.append(garage.mirror_cell(c))
					var got: Array = PartCatalog.cells(wide, twin.cell, twin.rot)
					want.sort()
					got.sort()
					check(got == want, "mirror (line x = %.1f): a 3 x 2 part turned %d gets an exact mirror twin" % [x2 / 2.0, r])
			garage._select("block") # stop using the test-only parts before forgetting them
			garage.clear()
			PartCatalog.parts().erase("zz_test_wide")
			PartCatalog.parts().erase("zz_test_beam")
			# Remove mode: pointing at a part turns it red, and everything that would
			# fall off with it, before you click.
			garage.mirror_x2 = 0
			garage.clear()
			garage.place(Vector3i(0, 0, 0), "seat")
			garage.place(Vector3i(0, 1, 0), "block")
			garage.place(Vector3i(0, 2, 0), "block")
			garage.place(Vector3i(1, 0, 0), "block")
			garage.set_mode("remove")
			_hover(Vector3(0, 1, 0.5)) # the middle block's back face
		8:
			var middle: Dictionary = garage.part_at(Vector3i(0, 1, 0))
			var top: Dictionary = garage.part_at(Vector3i(0, 2, 0))
			var lit: Array = garage._highlighted
			check(lit.size() == 2 and middle.node in lit and top.node in lit, "remove mode lights up the middle block and the block it holds up (%d lit)" % lit.size())
			check(garage.what_goes(middle).fell.size() == 1, "what_goes says one part would fall")
			_click_point(Vector3(0, 1, 0.5), MOUSE_BUTTON_LEFT)
		9:
			check(garage.parts.size() == 2 and not _has(Vector3i(0, 2, 0)), "a left click in remove mode took both away (%s)" % [_cells()])
			check(garage._highlighted.is_empty() or garage._highlighted.all(func(n): return is_instance_valid(n) and not n.is_queued_for_deletion()), "nothing removed is still highlighted")
			garage.set_mode("build")
		10:
			# --- Real body parts (#46): the Submarine Hull, 2 x 2 x 5 with a seat and motor inside. ---
			garage.clear()
			garage._select("sub_hull")
			garage.rot = 0
			check(garage.build_at(Vector3i(0, 0, 0)), "placed a Submarine Hull on an empty floor")
			var hull_cells: Array = PartCatalog.cells(PartCatalog.get_part("sub_hull"), Vector3i(0, 0, 0), 0)
			check(hull_cells.size() == 20, "the hull fills 2 x 2 x 5 = 20 cells (%d)" % hull_cells.size())
			garage._select("propeller")
			check(garage.why_not(Vector3i(1, 1, 4)) != "", "can't put a propeller inside the hull")
			check(garage.why_not(Vector3i(0, 0, 5)) == "" and garage.why_not(Vector3i(1, 0, 5)) == "", "propellers can go right behind the hull's tail")
			check(garage.why_not(Vector3i(0, 0, 6)) != "", "...but not floating a cell further back")
			garage._update_info()
			check(not _status_says("No seat") and not _status_says("No electric motor"), "the hull counts as a seat and a motor")
			check(_status_says("Floats in water"), "the hull floats")
			_click_cell_top(Vector3(1, 1, 4), MOUSE_BUTTON_RIGHT) # right click the top of the hull's back end
		11:
			check(garage.parts.is_empty(), "right clicking the hull's back end removed the whole hull (%d left)" % garage.parts.size())
			# --- Gamepad: build with the pad only, from a fresh buggy. ---
			garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/buggy.json"))
			garage._select("block")
			garage.rot = 0
		12:
			check(not garage.using_pad and not garage._lb_badge.visible, "no pad badges until the pad is used")
			_joy_button(JOY_BUTTON_RIGHT_SHOULDER) # RB: next part (and switches to pad mode)
		13:
			check(garage.using_pad and garage._cursor.visible, "pressing a pad button shows the pad cursor")
			check(garage._pad_badges.all(func(b): return b.visible), "...and the pad-button badges (X, Y, LB, RB, Start...)")
			check(garage.selected == garage.part_ids[1], "RB picked the next part (%s)" % garage.selected)
			check(garage._rb_badge.get_parent() == garage._part_buttons[garage.part_ids[2]], "the RB badge sits on the part RB would pick next")
			_joy_button(JOY_BUTTON_LEFT_SHOULDER) # LB: back to the block
			_x0 = garage.pad_cursor.x
			_joy_axis(JOY_AXIS_LEFT_X, 1.0) # hold the left stick right
		14:
			check(garage.pad_cursor.x > _x0 + 20.0, "the left stick moved the cursor right (%.0f -> %.0f)" % [_x0, garage.pad_cursor.x])
			_joy_axis(JOY_AXIS_LEFT_X, 0.0)
			_x0 = garage.pad_cursor.x
			_joy_button(JOY_BUTTON_DPAD_RIGHT)
		15:
			check(garage.pad_cursor.x > _x0 + 8.0, "the D-pad stepped the cursor (%.0f -> %.0f)" % [_x0, garage.pad_cursor.x])
			check(garage.selected == "block", "LB went back to the block")
			# Aim at the top of the seat (0,1,1), like the mouse test at the start, then press A.
			_aim_pad(garage.camera.unproject_position(Vector3(0, 1.5, 1)))
			_joy_button(JOY_BUTTON_A)
		16:
			check(garage.part_at(Vector3i(0, 2, 1)).get("part") == "block", "A placed a block on the seat")
			check(garage.parts.size() == 13, "one part added (13), got %d" % garage.parts.size())
			_shot("garage_05_gamepad.png")
			_joy_button(JOY_BUTTON_Y)
		17:
			check(garage.rot != 0, "Y turned the part (rot %d)" % garage.rot)
			garage.rot = 0
			_joy_button(JOY_BUTTON_B) # remove the block the cursor is on
		18:
			check(not _has(Vector3i(0, 2, 1)) and garage.parts.size() == 12, "B removed the block (12 parts), got %d" % garage.parts.size())
			_joy_button(JOY_BUTTON_BACK) # undo
		19:
			check(_has(Vector3i(0, 2, 1)), "Back (undo) brought the block back")
			_joy_button(JOY_BUTTON_X)
		20:
			check(garage.mode == "remove", "X turned on remove mode")
			# A on an on-screen button presses it: point at the build tool.
			var build_tool: Button = garage._mode_buttons["build"]
			_aim_pad(build_tool.get_global_rect().get_center())
			check(garage.button_at(garage.pad_cursor) == build_tool, "button_at finds the button under the pad cursor")
			check(not garage._ghost.visible, "no ghost while the cursor is over a button")
			_joy_button(JOY_BUTTON_A)
		21:
			check(garage.mode == "build" and garage.parts.size() == 13, "A pressed the build button (back to build mode, nothing placed)")
			_yaw0 = garage.camera.yaw
			_dist0 = garage.camera.distance
			_joy_axis(JOY_AXIS_RIGHT_X, 1.0)
			_joy_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
		22:
			check(garage.camera.yaw != _yaw0, "the right stick turned the camera")
			check(garage.camera.distance < _dist0, "the right trigger zoomed in (%.1f -> %.1f)" % [_dist0, garage.camera.distance])
			_joy_axis(JOY_AXIS_RIGHT_X, 0.0)
			_joy_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
			_key(KEY_Q) # touch the keyboard: back to mouse/keyboard (Q just turns the camera)
		23:
			check(not garage.using_pad and not garage._cursor.visible, "using the keyboard hides the pad cursor")
			check(not garage._pad_badges.any(func(b): return b.visible), "...and the pad badges")
			_saved_bp = garage.to_blueprint()
			_check_helpers()
			_check_save_warning()
			_check_mounts()
			# Point the mouse at the engine: a right click there would remove it.
			garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/buggy.json"))
			_hover(Vector3(1, 1.5, 2))
			garage._part_buttons["spring"].mouse_entered.emit()
		24:
			var engine: Dictionary = garage.part_at(Vector3i(1, 1, 2))
			check(engine.get("part") == "engine" and garage.overlay.outlined() == [engine.node], "pointing at the engine outlines it (what a right click removes)")
			check(garage.card_part == "spring" and garage.card_rect().size.x > 0.0, "hovering the spring's button shows its info card")
			check(not garage.card_rect().intersects(garage.part_bar_rect()), "the info card doesn't cover the part bar (%s vs %s)" % [garage.card_rect(), garage.part_bar_rect()])
			check(PartCatalog.parts().values().all(func(d): return String(d.get("description", "")) != ""), "every part has a description for its card")
			garage._part_buttons["spring"].mouse_exited.emit()
			check(garage.card_part == "" and garage.card_rect().size.x == 0.0, "...and moving off it hides the card")
			garage.set_mode("remove")
			garage._update_ghost()
			check(garage.overlay.outlined().is_empty(), "no outline in remove mode (the part turns red instead)")
			garage.set_mode("build")
			garage._load_blueprint(_saved_bp)
			_open_full_gallery()
		25:
			_check_gallery()
			# Start test drives (it changes scene, so that's checked in _process once it lands).
			_joy_button(JOY_BUTTON_START)


## The build helpers (#12): the centre-of-mass ball, thrust arrows, and "tippy".
func _check_helpers() -> void:
	var o: Node3D = garage.overlay
	garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/buggy.json"))
	var com: Vector3 = o.info.com
	check(o.info.has_mass and o._com.visible, "the buggy has a centre-of-mass ball")
	# The same place the physics puts it: the vehicle only shifts sideways and front-to-back.
	var v := Vehicle.new()
	v.build(garage.to_blueprint())
	check(is_equal_approx(v.mass, o.info.mass) and absf(v.center_of_mass.y - com.y) < 1e-4, "the ball is where the vehicle's real centre of mass is (%.0f kg, y %.2f)" % [o.info.mass, com.y])
	v.free()
	check(o.info.arrows == 0, "a buggy has no thrust arrows")
	check(not o.info.tippy and not _status_says("Tippy"), "the buggy isn't tippy")
	# Two heavy motors on the left pull the ball that way.
	garage.place(Vector3i(-1, 1, 1), "engine")
	garage.place(Vector3i(-1, 1, 2), "engine")
	garage._changed()
	check(o.info.com.x < com.x - 0.2, "two motors on the left move the ball left (x %.2f -> %.2f)" % [com.x, o.info.com.x])
	# Propellers get arrows, pointing the way they push.
	garage.place(Vector3i(0, 2, 1), "air_propeller")
	garage._changed()
	var arrow: Node3D = o._arrows.get_child(o._arrows.get_child_count() - 1)
	check(o.info.arrows == 1, "an air propeller gets a thrust arrow")
	check((arrow.basis * Vector3.UP).is_equal_approx(Vector3.FORWARD), "...pointing forwards, the way it pushes (%s)" % (arrow.basis * Vector3.UP))
	var crane := PartCatalog.load_blueprint("res://data/blueprints/crane.json")
	garage._load_blueprint(crane)
	check(not o.info.tippy, "the Crane's bigger tyres give it a stable base")
	# Keep the original warning regression: go-kart tyres under the same boom.
	var small_crane: Dictionary = crane.duplicate(true)
	for p in small_crane.parts:
		if p.part == "big_wheel":
			p.part = "wheel"
			p.pos[2] += 1
	garage._load_blueprint(small_crane)
	check(o.info.tippy and _status_says("Tippy"), "the small-tyre Crane is tippy, and the status pictures say so")
	garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/tractor.json"))
	check(not o.info.tippy, "the tractor's heavy chassis keeps its weight low")
	garage._load_blueprint({"name": "empty", "parts": []})
	check(not o._com.visible, "no ball when there's nothing built")


## Saving over a different vehicle asks first (clear a saved one, build another
## with the same name, save). Saving the same vehicle again doesn't.
func _check_save_warning() -> void:
	var game := root.get_node("Game")
	var slot_name := "zz garage test slot"
	var path := PartCatalog.save_path(slot_name)
	var path2 := PartCatalog.save_path(slot_name + " 2")
	for p in [path, path2]:
		DirAccess.remove_absolute(p)
	var parts_in_file := func(p: String) -> int: return PartCatalog.load_blueprint(p).get("parts", []).size()
	var press := func(tip_start: String) -> bool:
		for b in garage._gallery.find_children("*", "Button", true, false):
			if b.tooltip_text.begins_with(tip_start):
				b.emit_signal("pressed")
				return true
		return false
	var clear_tool: Button = null
	for b in garage._ui.find_children("*", "Button", true, false):
		if b.tooltip_text.begins_with("Start again"):
			clear_tool = b

	garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/buggy.json"))
	game.save_slot = ""
	garage._name_edit.text = slot_name
	garage._save()
	check(garage._gallery == null and FileAccess.file_exists(path) and game.save_slot == path, "saving a new name just saves (no question)")
	garage.place(Vector3i(0, 2, 1), "block")
	garage._changed()
	garage._save()
	check(garage._gallery == null and parts_in_file.call(path) == 13, "saving the same vehicle again doesn't ask")
	clear_tool.emit_signal("pressed")
	garage.place(Vector3i(0, 0, 0), "seat")
	garage._changed()
	garage._save()
	check(garage._gallery != null and parts_in_file.call(path) == 13, "clear, build a new one, save with the same name: it asks first, and the old save is still there")
	check(press.call("Keep both"), "the question has a keep-both button")
	check(garage._gallery == null and parts_in_file.call(path) == 13 and parts_in_file.call(path2) == 1, "keep both saved the new one as \"%s 2\"" % slot_name)
	check(game.save_slot == path2 and garage._name_edit.text == slot_name + " 2", "...and the garage now saves to that one")
	garage._name_edit.text = slot_name
	garage._save()
	check(press.call("Replace"), "the question has a replace button")
	check(parts_in_file.call(path) == 1 and game.save_slot == path, "replace saved the new one over the old one")
	garage._save()
	check(garage._gallery == null, "...after which saving again doesn't ask")
	clear_tool.emit_signal("pressed")
	garage.undo()
	check(game.save_slot == path, "undoing the clear remembers where it was saved")
	clear_tool.emit_signal("pressed")
	garage._save()
	check(press.call("Don't save"), "the question has a don't-save button")
	check(garage._gallery == null and parts_in_file.call(path) == 1, "don't save leaves the file alone")
	for p in [path, path2]:
		DirAccess.remove_absolute(p)


const GALLERY_SAVES := 12

func _gallery_path(i: int) -> String:
	return PartCatalog.save_path("zz gallery %d" % i)


## Enough saves that the load pictures need to scroll; checked a frame later,
## once the grid has its size.
func _open_full_gallery() -> void:
	var bp := PartCatalog.load_blueprint("res://data/blueprints/buggy.json")
	for i in GALLERY_SAVES:
		bp.name = "zz gallery %d" % i
		PartCatalog.save_blueprint(bp)
	garage._open_gallery()


## The load pictures scroll, and your own saves have a bin that asks, then deletes.
func _check_gallery() -> void:
	var game := root.get_node("Game")
	var scroll: ScrollContainer = garage._gallery_scroll
	check(scroll != null, "the load pictures are in a scrolling box")
	if scroll == null:
		return
	var grid: Control = scroll.get_child(0)
	check(grid.size.y > scroll.size.y + 100.0, "with lots of saves the pictures are taller than the box (%.0f > %.0f), so it scrolls" % [grid.size.y, scroll.size.y])
	check(scroll.get_global_rect().end.y <= garage.get_viewport().get_visible_rect().size.y, "the box fits on the screen")
	var saves := PartCatalog.blueprint_paths().filter(func(p): return p.begins_with("user://"))
	var bins: Array = garage._gallery.find_children("*", "Button", true, false).filter(func(b): return b.tooltip_text.begins_with("Delete "))
	check(bins.size() == saves.size(), "every saved vehicle has a bin, starters don't (%d bins, %d saves)" % [bins.size(), saves.size()])
	# The last picture is below the bottom: the pad cursor can't press it until it scrolls.
	var photos: Array = (grid.get_children() as Array).filter(func(b): return b is Button)
	var last: Button = photos[-1]
	var below := last.get_global_rect().get_center()
	check(not scroll.get_global_rect().has_point(below) and garage.button_at(below) == null, "a picture scrolled out of the box can't be pressed")
	var before := scroll.scroll_vertical
	for i in 30:
		garage.scroll_gallery_at_edge(scroll.get_global_rect().end - Vector2(200, 5), 1.0 / 60.0)
	check(scroll.scroll_vertical > before, "the pad cursor at the bottom edge scrolls down (%d -> %d)" % [before, scroll.scroll_vertical])
	var press := func(tip_start: String) -> bool:
		for b in garage._gallery.find_children("*", "Button", true, false):
			if b.tooltip_text.begins_with(tip_start):
				b.emit_signal("pressed")
				return true
		return false
	var doomed := _gallery_path(3)
	check(press.call("Delete \"zz gallery 3\""), "the save's bin is there")
	check(garage._gallery_scroll == null and FileAccess.file_exists(doomed), "the bin asks first: nothing deleted yet")
	check(press.call("Don't delete"), "the question has a don't-delete button")
	check(garage._gallery_scroll != null and FileAccess.file_exists(doomed), "don't delete: back to the pictures, the save still there")
	game.save_slot = doomed
	press.call("Delete \"zz gallery 3\"")
	check(press.call("Delete it"), "the question has a delete button")
	check(not FileAccess.file_exists(doomed) and garage._gallery_scroll != null, "delete: the file is gone and the pictures come back")
	check(game.save_slot == "" and garage.parts.size() > 0, "deleting the vehicle you're building forgets where it was saved, but keeps the build")
	var bins_after: Array = garage._gallery.find_children("*", "Button", true, false).filter(func(b): return b.tooltip_text.begins_with("Delete "))
	check(bins_after.size() == bins.size() - 1, "one picture fewer")
	check(not PartCatalog.delete_blueprint("res://data/blueprints/buggy.json"), "starters can't be deleted")
	garage._close_gallery()
	for i in GALLERY_SAVES:
		DirAccess.remove_absolute(_gallery_path(i))


## Mounts (#77): fixed attach points on body parts, like the Ducted Screw socket
## in the middle of the Submarine Hull's tail.
func _check_mounts() -> void:
	var o: Node3D = garage.overlay
	garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/submarine.json"))
	var hull: Dictionary = garage.body_at(Vector3i(0, 0, -2))
	var screw: Dictionary = garage.part_on_mount(hull, "screw")
	check(garage.parts.size() == 2 and not screw.is_empty(), "the Submarine loads with its screw on the hull's mount")
	check(screw.node.transform.is_equal_approx(PartCatalog.mount_transform(hull, "screw")), "...sitting exactly on the mount")
	check(garage.part_at(Vector3i(0, 0, -2)) == hull, "the mount doesn't take a grid cell (the cell lookup finds the hull)")
	check(garage.to_blueprint().parts.any(func(e): return e.get("mount") == "screw"), "saving keeps the mount")
	garage.place(Vector3i(2, 0, -2), "seat") # a seat beside the hull, so it stays the vehicle
	var goes: Dictionary = garage.what_goes(hull)
	check(goes.fell.has(screw), "removing the hull would drop the screw (nothing else holds it)")
	# A bare hull: pick the screw and its socket glows; click near it and the screw goes on.
	garage._load_blueprint(PartCatalog.load_blueprint("res://tests/blueprints/bare_sub.json"))
	hull = garage.body_at(Vector3i(0, 0, -2))
	garage._select("ducted_screw")
	check(o.socket_count() == 1, "picking the Ducted Screw lights up the hull's free socket")
	var spot: Vector3 = PartCatalog.mount_transform(hull, "screw").origin
	_hover(spot + Vector3(0.2, 0.2, 0))
	garage._update_ghost()
	check(garage._ghost_mount.get("name") == "screw" and garage._ghost.visible, "the ghost snaps onto the socket near the mouse")
	garage._try_place()
	check(garage.parts.size() == 2 and not garage.part_on_mount(hull, "screw").is_empty(), "clicking puts the screw on the mount")
	check(o.socket_count() == 0 and not garage.build_on_mount(hull, "screw"), "the socket is taken now: no glow, and a second screw won't go on")
	var v := Vehicle.new()
	v.build(garage.to_blueprint())
	check(v.thrusters.size() == 1 and v.thrusters[0].id == "ducted_screw", "the built vehicle pushes with the screw")
	v.free()
	# The Helicopter: one Main Rotor on the cabin roof's mount, where four cells meet.
	garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/helicopter.json"))
	var cabin: Dictionary = garage.body_at(Vector3i(0, 0, -1))
	var rotor: Dictionary = garage.part_on_mount(cabin, "rotor")
	var hub: Vector3 = rotor.get("node").position if not rotor.is_empty() else Vector3.ZERO
	check(rotor.get("part") == "main_rotor" and absf(hub.x - 0.5) < 0.01 and absf(hub.z - 0.5) < 0.01, "the Helicopter's Main Rotor sits where four cells meet (%s)" % hub)
	check(o.info.arrows == 2, "...with a thrust arrow, and one on the tail rotor (%d)" % o.info.arrows)
	# A mount-only part can't go on the grid.
	garage._load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/buggy.json"))
	garage._select("ducted_screw")
	_hover(Vector3(0, 1.5, 1))
	garage._update_ghost()
	check(not garage._ghost.visible and garage._ghost_reason.contains("mount"), "the Ducted Screw won't go on the grid (it only fits a socket)")
	garage._select("block")


## Every cell with a part in it, for failure messages.
func _cells() -> Array:
	var out := []
	for p in garage.parts:
		out.append("%s %s" % [p.part, p.cell])
	return out


## True if one of the garage's status pictures (top left) says this when you hover it.
func _status_says(text: String) -> bool:
	for c in garage._status.get_children():
		if not c.is_queued_for_deletion() and c.tooltip_text.contains(text):
			return true
	return false


func _has(cell: Vector3i) -> bool:
	return not garage.part_at(cell).is_empty()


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
	garage._select("spring") # (a key press would only arrive next frame)
	garage.rot = 0
	garage.rotate_part("tip")
	var front := PartCatalog.rot_basis(garage.rot) * Vector3.FORWARD
	check(absf(front.y) > 0.99, "tip points the spring's front up or down (front = %s)" % front)
	garage.rotate_part("tip")
	garage.rotate_part("tip")
	front = PartCatalog.rot_basis(garage.rot) * Vector3.FORWARD
	check(front.is_equal_approx(Vector3.DOWN) or front.is_equal_approx(Vector3.UP), "...whichever way you tip it")
	garage.rot = 0
	garage._select("flat_wing")
	garage.rotate_part("roll")
	var wing_up := PartCatalog.rot_basis(garage.rot) * Vector3.UP
	check(absf(wing_up.y) < 0.01, "roll stands a wing on its edge (its up = %s)" % wing_up)
	var cell := Vector3i(0, 2, 2) # on top of the engine
	garage.build_at(cell)
	check(garage.part_at(cell).get("rot") == garage.rot, "the rolled wing was placed as a rudder")
	var bp: Dictionary = garage.to_blueprint()
	garage._load_blueprint(bp)
	check(garage.part_at(cell).get("rot") == garage.rot, "the rudder's roll survived save and load")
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
	_click_point(cell + Vector3(0, top, 0), button)


## Moves the mouse over this point in the garage, then clicks.
func _click_point(point: Vector3, button: MouseButton) -> void:
	var pos := _hover(point)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.position = pos
		Input.parse_input_event(e)


## Moves the mouse over this point in the garage (the ghost follows). Returns the screen position.
func _hover(point: Vector3) -> Vector2:
	var pos: Vector2 = garage.camera.unproject_position(point)
	root.warp_mouse(pos)
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	Input.parse_input_event(motion)
	return pos


## Moves the pad cursor to this screen point (the stick does this too, just slower).
func _aim_pad(point: Vector2) -> void:
	garage.move_pad_cursor(point - garage.pad_cursor)


func _joy_button(button: JoyButton) -> void:
	for pressed in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = pressed
		Input.parse_input_event(e)


func _joy_axis(axis: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)
	if value != 0.0:
		# Motion is measured in process delta, so hold it for simulated time as
		# well as wall time. Renderer stalls must not consume the entire hold.
		axis_hold_until = processed_seconds + 0.2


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
