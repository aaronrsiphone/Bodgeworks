extends SceneTree
## Unit tests for the build grid (PartCatalog) and how a Vehicle uses it.
## No display, no physics: it finishes in about a second.
## godot --headless --path . --script res://tests/grid_test.gd
##
## The garage test clicks things like a player; this one checks the rules
## underneath directly, including odd cases that are hard to click.

var failures := 0


func _initialize() -> void:
	_test_thin_faces()
	_test_cells_and_footprints()
	_test_boxes_touch()
	_test_parts_touch()
	_test_slots()
	_test_main_group()
	_test_tucked()
	_test_placed_from_entry()
	_test_vehicle()
	_test_blueprints()
	_test_body_builtins()
	_test_big_wheels()
	PartCatalog.parts().erase("zz_beam")
	PartCatalog.parts().erase("zz_slab")
	print("RESULT grid: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


func def(id: String) -> Dictionary:
	return PartCatalog.get_part(id)


## A placed part, like the garage keeps them.
func at(id: String, x: int, y: int, z: int, rot := 0) -> Dictionary:
	return {"part": id, "cell": Vector3i(x, y, z), "rot": rot}


func _test_thin_faces() -> void:
	print("thin faces")
	for r in 4:
		check(PartCatalog.thin_face(def("plate"), r) == Vector3i.DOWN, "plate turned %d sits on the bottom face" % r)
		check(PartCatalog.thin_face(def("tray"), r) == Vector3i.DOWN, "tray turned %d sits on the bottom face (its rims don't change that)" % r)
	# rot 1 turns forward (-z) to the left (-x), so the back (+z) goes to the right (+x).
	var wall_faces := [Vector3i.BACK, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.LEFT]
	for r in 4:
		var face := PartCatalog.thin_face(def("wall"), r)
		check(face == wall_faces[r], "wall turned %d is on face %s (got %s)" % [r, wall_faces[r], face])
	# Any of the 24 ways a part can sit (turned, tipped, rolled): the face follows
	# the part. A plate tipped onto its side sits on a side face, and so on.
	var all_ok := true
	for r in PartCatalog.ROT_COUNT:
		var b := PartCatalog.rot_basis(r)
		for pair in [["plate", Vector3.DOWN], ["tray", Vector3.DOWN], ["wall", Vector3.BACK]]:
			var want := Vector3i((b * pair[1]).round())
			if PartCatalog.thin_face(def(pair[0]), r) != want:
				all_ok = false
				print("    %s rot %d: face %s, expected %s" % [pair[0], r, PartCatalog.thin_face(def(pair[0]), r), want])
	check(all_ok, "plate, tray and wall faces follow all 24 ways round")
	check(PartCatalog.thin_face(def("plate"), 6) != Vector3i.DOWN, "a plate rolled onto its edge (rot 6) is on a side face, not the bottom")
	for id in ["block", "seat", "engine", "wheel", "wing", "spring"]:
		check(PartCatalog.thin_face(def(id), 0) == Vector3i.ZERO, "%s fills its cell (not thin)" % id)
	check(PartCatalog.is_thin(def("plate")) and PartCatalog.is_thin(def("wall")) and PartCatalog.is_thin(def("tray")), "plate, wall and tray are marked thin")


func _test_cells_and_footprints() -> void:
	print("cells and footprints")
	PartCatalog.parts()["zz_beam"] = {"name": "Beam", "mass": 30, "buoyancy": 60, "color": "#888888", "footprint": [1, 1, 3]}
	PartCatalog.parts()["zz_slab"] = {"name": "Slab", "mass": 80, "buoyancy": 100, "color": "#888888", "footprint": [2, 2, 5]}
	check(PartCatalog.cells(def("block"), Vector3i(3, 1, -2), 0) == [Vector3i(3, 1, -2)], "a block fills just its own cell")
	check(PartCatalog.footprint(def("block")) == Vector3i.ONE, "no footprint means 1 x 1 x 1")
	var beam := def("zz_beam")
	var expect := {
		0: [Vector3i(0, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, 2)], # back
		1: [Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(2, 0, 0)], # turned left: back points right
		2: [Vector3i(0, 0, 0), Vector3i(0, 0, -1), Vector3i(0, 0, -2)],
		3: [Vector3i(0, 0, 0), Vector3i(-1, 0, 0), Vector3i(-2, 0, 0)],
	}
	for r in expect:
		var got := PartCatalog.cells(beam, Vector3i.ZERO, r)
		check(got == expect[r], "beam turned %d fills %s (got %s)" % [r, expect[r], got])
	# Pointing up or down (rot 4/5) stands the beam up or down: still 3 cells in a line.
	for r in [4, 5]:
		var got := PartCatalog.cells(beam, Vector3i.ZERO, r)
		var xs := {}
		var zs := {}
		for c in got:
			xs[c.x] = true
			zs[c.z] = true
		check(got.size() == 3 and xs.size() == 1 and zs.size() == 1 and got[0] == Vector3i.ZERO, "beam turned %d is an upright line of 3 from its own cell (got %s)" % [r, got])
	var slab := PartCatalog.cells(def("zz_slab"), Vector3i(5, 0, 5), 1)
	var distinct := {}
	for c in slab:
		distinct[c] = true
	check(slab.size() == 20 and distinct.size() == 20, "a 2 x 2 x 5 part fills 20 different cells (got %d)" % distinct.size())
	var boxes := PartCatalog.shape_boxes(beam)
	check(boxes.size() == 1 and boxes[0].size == Vector3(1, 1, 3) and boxes[0].offset == Vector3(0, 0, 1), "a beam with no shape is one 1 x 1 x 3 box centred on its footprint")
	var grid := PartCatalog.grid_boxes(at("zz_beam", 2, 0, 0, 1))[0]
	check(grid.position.is_equal_approx(Vector3(1.5, -0.5, -0.5)) and grid.size.is_equal_approx(Vector3(3, 1, 1)), "the turned beam's box covers x 1.5 .. 4.5 (got %s)" % grid)


func _test_boxes_touch() -> void:
	print("boxes touching")
	var a := AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
	check(PartCatalog.boxes_touch(a, AABB(Vector3(0.5, -0.5, -0.5), Vector3.ONE)), "cubes side by side touch")
	check(PartCatalog.boxes_touch(a, AABB(Vector3(-0.5, 0.5, -0.5), Vector3.ONE)), "a cube on top touches")
	check(PartCatalog.boxes_touch(a, AABB(Vector3(-0.2, -0.2, -0.2), Vector3.ONE)), "overlapping cubes touch")
	check(not PartCatalog.boxes_touch(a, AABB(Vector3(0.5, -0.5, 0.5), Vector3.ONE)), "cubes meeting only at an edge don't touch")
	check(not PartCatalog.boxes_touch(a, AABB(Vector3(0.5, 0.5, 0.5), Vector3.ONE)), "cubes meeting only at a corner don't touch")
	check(not PartCatalog.boxes_touch(a, AABB(Vector3(0.55, -0.5, -0.5), Vector3.ONE)), "a 5 cm gap doesn't touch")
	check(PartCatalog.boxes_touch(a, AABB(Vector3(0.505, -0.5, -0.5), Vector3.ONE)), "a 5 mm gap still counts (rounding)")
	check(not PartCatalog.boxes_touch(a, AABB(Vector3(5, 5, 5), Vector3.ONE)), "far apart doesn't touch")


func _test_parts_touch() -> void:
	print("parts touching (real shapes, and loose)")
	var plate := at("plate", 0, 0, 0)
	check(PartCatalog.parts_touch(plate, at("block", 0, 0, 0)), "a block in the plate's cell touches it (rests on it)")
	check(PartCatalog.parts_touch(plate, at("block", 1, 0, 0)), "a block beside the plate touches its edge")
	check(not PartCatalog.parts_touch(plate, at("block", 0, 1, 0)), "a block in the cell above a plate floats (0.8 m gap)")
	check(PartCatalog.parts_touch(plate, at("block", 0, 1, 0), true), "...but loose (whole cells) says it touches")
	check(PartCatalog.parts_touch(plate, at("block", 0, -1, 0)), "a block under the plate touches its bottom")
	check(not PartCatalog.parts_touch(plate, at("block", 1, 1, 0)), "a block up and to the side of the plate doesn't touch")
	check(PartCatalog.parts_touch(at("plate", 0, 0, 0), at("plate", 0, 0, 1)), "plates side by side touch")
	var wall := at("wall", 0, 0, 0) # on the back face (+z)
	check(PartCatalog.parts_touch(wall, at("block", 0, 0, 1)), "a block behind a wall touches it")
	check(not PartCatalog.parts_touch(wall, at("block", 0, 0, -1)), "a block in front of a wall doesn't (the wall is at the back of its cell)")
	check(PartCatalog.parts_touch(wall, at("block", 0, 0, 0)), "a block in the wall's cell touches it")
	check(PartCatalog.parts_touch(at("wall", 0, 0, 0, 2), at("block", 0, 0, -1)), "turned round, the wall touches the block in front")
	check(PartCatalog.parts_touch(at("plate", 0, 0, 0), wall), "a plate and a wall in one cell touch")
	check(PartCatalog.parts_touch(at("zz_beam", 0, 0, 0), at("block", 0, 0, 3)), "a block behind a beam's far end touches it")
	check(PartCatalog.parts_touch(at("zz_beam", 0, 0, 0), at("block", 1, 0, 2)), "a block beside the beam's far end touches it")
	check(not PartCatalog.parts_touch(at("zz_beam", 0, 0, 0), at("block", 0, 0, 4)), "a block one past the far end doesn't")


func _test_slots() -> void:
	print("slots (what can share a cell)")
	var shares := func(a: Dictionary, b: Dictionary) -> bool:
		for s in PartCatalog.slots(a):
			if PartCatalog.slots(b).has(s):
				return true
		return false
	check(not shares.call(at("plate", 0, 0, 0), at("block", 0, 0, 0)), "a plate and a block can share a cell")
	check(shares.call(at("plate", 0, 0, 0), at("plate", 0, 0, 0, 2)), "two plates can't (both on the bottom, however they're turned)")
	check(shares.call(at("plate", 0, 0, 0), at("tray", 0, 0, 0)), "a plate and a tray can't (both on the bottom)")
	check(not shares.call(at("plate", 0, 0, 0), at("wall", 0, 0, 0)), "a plate and a wall can")
	check(not shares.call(at("wall", 0, 0, 0, 0), at("wall", 0, 0, 0, 2)), "walls on the back and the front can")
	check(shares.call(at("wall", 0, 0, 0, 1), at("wall", 0, 0, 0, 1)), "two walls on the same face can't")
	check(shares.call(at("block", 0, 0, 0), at("seat", 0, 0, 0)), "two full parts can't")
	check(shares.call(at("zz_beam", 0, 0, 0), at("block", 0, 0, 2)), "a block can't go in a beam's far cell")
	check(not shares.call(at("zz_beam", 0, 0, 0), at("plate", 0, 0, 2)), "a plate can go under a beam (it's a full part)")
	check(PartCatalog.slots(at("zz_beam", 0, 0, 0)).size() == 3, "a beam takes 3 slots")


func _test_main_group() -> void:
	print("main group (what stays attached)")
	check(PartCatalog.main_group([]).is_empty(), "nothing in, nothing attached")
	var tower := [at("seat", 0, 0, 0), at("block", 0, 1, 0), at("block", 0, 2, 0)]
	check(PartCatalog.main_group(tower).size() == 3, "a stack is all one piece")
	# A seat on its own beats a bigger group with no seat.
	var parts := [at("block", 5, 0, 0), at("block", 6, 0, 0), at("block", 7, 0, 0), at("seat", 0, 0, 0)]
	var g := PartCatalog.main_group(parts)
	check(g.size() == 1 and g.has(3), "the seat's group wins over a bigger one with no seat (%s)" % [g.keys()])
	# No seat: the biggest group wins.
	parts = [at("block", 0, 0, 0), at("block", 5, 0, 0), at("block", 6, 0, 0)]
	g = PartCatalog.main_group(parts)
	check(g.size() == 2 and g.has(1) and g.has(2), "no seat: the biggest group wins (%s)" % [g.keys()])
	# A tie with no seat: the first group (the oldest part) wins, so it's always the same answer.
	parts = [at("block", 0, 0, 0), at("block", 5, 0, 0)]
	check(PartCatalog.main_group(parts).has(0), "a tie goes to the group with the first part")
	# Two seats in separate groups: the bigger group.
	parts = [at("seat", 0, 0, 0), at("seat", 5, 0, 0), at("block", 6, 0, 0)]
	g = PartCatalog.main_group(parts)
	check(g.size() == 2 and g.has(1), "two seat groups: the bigger one wins (%s)" % [g.keys()])
	# Joined only through thin parts: a deck of plates carries the seat to the wheels.
	parts = [at("seat", 0, 0, 0), at("plate", 0, 0, 0), at("plate", 1, 0, 0), at("plate", 2, 0, 0), at("wheel", 3, 0, 0)]
	check(PartCatalog.main_group(parts).size() == 5, "a seat on a plate deck holds on to a wheel at the far end")
	# Corners don't glue.
	parts = [at("seat", 0, 0, 0), at("block", 1, 1, 0)]
	check(PartCatalog.main_group(parts).size() == 1, "a block touching only a corner isn't attached")
	# Old-style build: the seat one cell above the plates.
	parts = [at("plate", 0, 0, 0), at("plate", 1, 0, 0), at("seat", 0, 1, 0)]
	check(PartCatalog.main_group(parts).size() == 1, "strict: a seat floating above plates is on its own")
	check(PartCatalog.main_group(parts, true).size() == 3, "loose: the old build is one piece")
	# Order doesn't matter.
	var shuffled := [at("block", 0, 2, 0), at("block", 0, 1, 0), at("seat", 0, 0, 0)]
	check(PartCatalog.main_group(shuffled).size() == 3, "it doesn't matter which order the parts were added")


func _test_tucked() -> void:
	print("tucked thin parts")
	var parts := [at("plate", 0, 0, 0), at("block", 0, 0, 0), at("plate", 1, 0, 0), at("wall", 1, 0, 0), at("zz_beam", 2, 0, 0), at("plate", 2, 0, 2)]
	var t := PartCatalog.tucked_thin_parts(parts)
	check(t.has(0), "a plate under a block is tucked")
	check(not t.has(1), "the block itself isn't")
	check(not t.has(2) and not t.has(3), "a plate and a wall sharing a cell with no full part aren't")
	check(t.has(5), "a plate under a beam's far end is tucked")


func _test_placed_from_entry() -> void:
	print("blueprint entries")
	var p := PartCatalog.placed_from_entry({"part": "wall", "pos": [1.0, 2.0, -3.0]})
	check(p.cell == Vector3i(1, 2, -3) and p.rot == 0 and p.part == "wall", "JSON floats become a cell, and a missing rot is 0 (%s)" % p)
	p = PartCatalog.placed_from_entry({"part": "spring", "pos": [0, 0, 1], "rot": 4.0})
	check(p.rot == 4, "rot comes through as a whole number")


func _test_vehicle() -> void:
	print("vehicle")
	var deck := PartCatalog.load_blueprint("res://tests/blueprints/plate_deck.json")
	var v := Vehicle.new()
	v.build(deck)
	check(v.parts.size() == deck.parts.size(), "plate_deck: every part made it into the vehicle (%d)" % v.parts.size())
	var tucked := 0
	for p in v.parts:
		if p.tucked:
			tucked += 1
			check(p.id == "plate" and p.root.scale.x < 1.0, "only plates get tucked, and their look is shrunk")
	check(tucked == 3, "the 3 plates under the seat, engine and block are tucked (%d)" % tucked)
	v.free()

	# Left-behind parts don't count towards the weight.
	v = Vehicle.new()
	v.build({"name": "floater", "parts": [{"part": "seat", "pos": [0, 0, 0]}, {"part": "block", "pos": [0, 1, 0]}, {"part": "engine", "pos": [4, 0, 0]}]})
	var expected := float(def("seat").mass) + float(def("block").mass)
	check(v.parts.size() == 2 and is_equal_approx(v.mass, expected), "the floating engine was left behind and isn't in the weight (%.0f kg)" % v.mass)
	check(v.engine_power == 0.0, "...and its power doesn't count either")
	v.free()

	# An old save with the seat one cell above a plate keeps everything.
	v = Vehicle.new()
	v.build({"name": "old", "parts": [{"part": "plate", "pos": [0, 0, 0]}, {"part": "seat", "pos": [0, 1, 0]}]})
	check(v.parts.size() == 2, "an old-style build (seat above a plate) keeps both parts")
	v.free()

	# A big part becomes one long collision box with all its weight.
	v = Vehicle.new()
	v.build({"name": "beam", "parts": [{"part": "seat", "pos": [0, 0, -1]}, {"part": "zz_beam", "pos": [0, 0, 0]}]})
	var longest := 0.0
	for child in v.get_children():
		if child is CollisionShape3D:
			longest = maxf(longest, child.shape.size.z)
	check(longest > 2.9, "the 1 x 1 x 3 beam is one 3 m collision box (%.2f m)" % longest)
	check(is_equal_approx(v.mass, float(def("seat").mass) + 30.0), "the vehicle weighs seat + beam (%.0f kg)" % v.mass)
	v.free()


## Every starter and test vehicle must be one piece under the strict "real
## contact" rule, or the garage would start dropping parts from them.
func _test_blueprints() -> void:
	print("blueprints")
	for dir in ["res://data/blueprints", "res://tests/blueprints"]:
		for file in DirAccess.get_files_at(dir):
			if not file.ends_with(".json"):
				continue
			var bp := PartCatalog.load_blueprint(dir.path_join(file))
			var placed := []
			for entry in bp.parts:
				placed.append(PartCatalog.placed_from_entry(entry))
			var attached := PartCatalog.main_group(placed).size()
			check(attached == placed.size(), "%s: all %d parts are attached (%d)" % [file, placed.size(), attached])
			if dir == "res://data/blueprints":
				check(placed.all(func(p): return PartCatalog.cells(PartCatalog.get_part(p.part), p.cell, p.rot).all(func(c): return c.y >= 0)), "%s: every starter cell is above the garage floor" % file)
			# No two parts in the same slot (e.g. two blocks in one cell).
			var taken := {}
			var clash := ""
			for p in placed:
				for slot in PartCatalog.slots(p):
					if taken.has(slot):
						clash = "%s at %s" % [p.part, p.cell]
					taken[slot] = true
			check(clash == "", "%s: no two parts in the same place %s" % [file, clash])


## Big body parts come complete (issue #57): a seat, a motor and a battery are
## built in, so a body plus propellers or wheels drives with nothing stuck on.
func _test_body_builtins() -> void:
	print("body parts with built-ins")
	for id in ["sub_hull", "fuselage", "heli_cabin"]:
		var d := def(id)
		check(d.has("seat") and d.has("engine") and d.has("battery"), "%s has a seat, a motor and a battery built in" % id)
	check(not def("tail_boom").has("seat"), "the tail boom is just a beam")
	# The starter plane and helicopter have no motor stuck on the outside any more.
	for path in ["res://data/blueprints/plane.json", "res://data/blueprints/helicopter.json", "res://data/blueprints/submarine.json"]:
		var bp := PartCatalog.load_blueprint(path)
		var extra: Array = bp.parts.filter(func(e): return e.part in ["engine", "seat", "battery"])
		check(extra.is_empty(), "%s has no add-on seat, motor or battery" % path.get_file())
	# Adding more still adds more: a second motor and a Battery part on a plane body.
	var v := Vehicle.new()
	v.build({"name": "body", "parts": [{"part": "fuselage", "pos": [0, 0, 0]}]})
	var power := v.engine_power
	var capacity := v.charge_capacity
	check(power > 0.0 and capacity > float(def("fuselage").seat.reserve_battery), "a lone Plane Body has motor power (%.0f W) and more than the seat's reserve charge (%.0f)" % [power, capacity])
	v.free()
	v = Vehicle.new()
	v.build({"name": "body+", "parts": [{"part": "fuselage", "pos": [0, 0, 0]}, {"part": "engine", "pos": [0, 1, 0]}, {"part": "battery", "pos": [0, 1, 1]}]})
	check(v.engine_power > power, "an extra Electric Motor adds power (%.0f > %.0f W)" % [v.engine_power, power])
	check(v.charge_capacity > capacity, "an extra Battery adds charge (%.0f > %.0f)" % [v.charge_capacity, capacity])
	v.free()


func _test_big_wheels() -> void:
	for id in ["big_wheel", "huge_wheel"]:
		var d := def(id)
		var f := PartCatalog.footprint(d)
		var axle := Vector3(0, 0.5, 0.5) if id == "big_wheel" else Vector3(0.5, 1, 1)
		check(PartCatalog.wheel_origin(d) == axle, "%s axle is at the centre of its reserved cells" % id)
		check(PartCatalog.cells(d, Vector3i.ZERO, 0).size() == f.x * f.y * f.z, "%s reserves its whole footprint" % id)
		check(PartCatalog.slots(at(id, 0, 0, 0)).size() == f.x * f.y * f.z, "%s blocks every occupied grid slot" % id)
		check(PartCatalog.rot_count(d) == 1, "%s stays facing forward" % id)
		var look := PartVisuals.create(id, d)
		check(look.get_node("Tyre").position == PartCatalog.wheel_origin(d), "%s garage tyre sits at the footprint centre" % id)
		look.free()
	var v := Vehicle.new()
	v.build(PartCatalog.load_blueprint("res://data/blueprints/tractor.json"))
	check(v.parts.size() == 7 and v.wheels.size() == 4, "tractor compiles with all four wheels attached")
	for w in v.wheels:
		var part: Dictionary = v.parts.filter(func(p): return p.has("wheel") and p.wheel == w)[0]
		check(w.pos.is_equal_approx(part.pos + PartCatalog.wheel_origin(part.def)), "%s ray starts at its axle, not its anchor" % w.id)
		check(w.visual.position.is_equal_approx(w.pos), "%s driving mesh shares the ray's axle" % w.id)
		# Every wheel must sag the same 45% of ITS travel under the weight it carries.
		check(w.spring > 0.0 and w.damper > 0.0, "%s has a working spring and damper" % w.id)
	var carried := 0.0
	for w in v.wheels:
		carried += w.spring * w.travel * 0.45
	check(is_equal_approx(carried, v.mass * 9.8), "tractor suspension carries the whole weight (%.0f of %.0f N)" % [carried, v.mass * 9.8])
	v.free()
