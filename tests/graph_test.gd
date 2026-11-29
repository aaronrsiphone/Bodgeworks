extends SceneTree
## Unit tests for the VehicleGraph (parts + the joints between them) and the
## AssemblyCompiler (graph -> rigid body). No display, no physics: under a second.
## godot --headless --path . --script res://tests/graph_test.gd

const VehicleGraph := preload("res://vehicle/vehicle_graph.gd")
const AssemblyCompiler := preload("res://vehicle/assembly_compiler.gd")

var failures := 0


func _initialize() -> void:
	_test_edges()
	_test_islands()
	_test_remove()
	_test_round_trip()
	_test_main_island_matches_garage()
	_test_compiler()
	_test_mounts()
	_test_hinges()
	_test_detacher()
	print("RESULT graph: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


func entry(part: String, pos: Array, rot := 0) -> Dictionary:
	return {"part": part, "pos": pos, "rot": rot}


## seat - block - block in a row along x, and a lone block far away.
func row_and_stray() -> VehicleGraph:
	return VehicleGraph.from_blueprint({"name": "row", "parts": [
		entry("seat", [0, 0, 0]),
		entry("block", [1, 0, 0]),
		entry("block", [2, 0, 0]),
		entry("block", [9, 0, 0]),
	]})


func _test_edges() -> void:
	print("edges")
	var g := row_and_stray()
	check(g.parts.size() == 4, "4 parts (%d)" % g.parts.size())
	check(g.edges.size() == 2, "2 joints: seat-block and block-block (%d)" % g.edges.size())
	check(g.has_edge(0, 1) and g.has_edge(1, 0), "seat and first block are joined, either way round")
	check(not g.has_edge(0, 2), "seat and second block aren't joined directly")
	check(Array(g.neighbours(1)) == [0, 2], "the middle block touches both ends (%s)" % [g.neighbours(1)])
	check(g.edges[Vector2i(0, 1)] == VehicleGraph.DEFAULT_STRENGTH, "a joint has the default strength")
	# Corners don't count: diagonal blocks aren't joined.
	var diag: VehicleGraph = VehicleGraph.from_blueprint({"parts": [entry("block", [0, 0, 0]), entry("block", [1, 1, 0])]})
	check(diag.edges.is_empty(), "blocks meeting only at an edge aren't joined")
	# A strength from parts.json wins, and a joint is as strong as its weaker part.
	PartCatalog.parts()["zz_weak"] = {"name": "Weak", "mass": 10, "strength": 50.0}
	var weak: VehicleGraph = VehicleGraph.from_blueprint({"parts": [entry("block", [0, 0, 0]), entry("zz_weak", [1, 0, 0])]})
	check(weak.edges.get(Vector2i(0, 1), 0.0) == 50.0, "a joint is as strong as its weaker part (50)")
	PartCatalog.parts().erase("zz_weak")


func _test_islands() -> void:
	print("islands")
	var g := row_and_stray()
	var islands := g.connected_islands()
	check(islands.size() == 2, "two islands (%d)" % islands.size())
	check(Array(islands[0]) == [0, 1, 2], "the first is the seat and both blocks (%s)" % [islands[0]])
	check(Array(islands[1]) == [3], "the second is the stray block")
	check(Array(g.main_island()) == [0, 1, 2], "the main island is the one with the seat")
	# No seat: the biggest island wins.
	var no_seat: VehicleGraph = VehicleGraph.from_blueprint({"parts": [entry("block", [0, 0, 0]), entry("block", [5, 0, 0]), entry("block", [6, 0, 0])]})
	check(Array(no_seat.main_island()) == [1, 2], "no seat: the biggest island (%s)" % [no_seat.main_island()])
	# A seat beats size.
	var small_seat: VehicleGraph = VehicleGraph.from_blueprint({"parts": [entry("block", [0, 0, 0]), entry("block", [1, 0, 0]), entry("block", [2, 0, 0]), entry("seat", [9, 0, 0])]})
	check(Array(small_seat.main_island()) == [3], "a lone seat beats three blocks")


func _test_remove() -> void:
	print("remove_edge / remove_part")
	var g := row_and_stray()
	g.remove_edge(1, 2)
	check(not g.has_edge(1, 2), "the joint is gone")
	check(g.connected_islands().size() == 3, "breaking the last joint splits off the end block (3 islands)")
	check(Array(g.main_island()) == [0, 1], "the vehicle is now seat + one block")
	g = row_and_stray()
	g.remove_part(1)
	check(not g.parts.has(1), "the middle block is gone")
	check(g.edges.is_empty(), "and so are both its joints")
	check(g.connected_islands().size() == 3, "seat, end block and stray are all apart")
	check(g.parts.has(2) and g.parts[2].cell == Vector3i(2, 0, 0), "the other parts keep their ids")
	var id := g.add_part(entry("block", [1, 0, 0]))
	check(id == 4, "a new part gets a fresh id (4, got %d)" % id)
	check(g.has_edge(0, 4) and g.has_edge(4, 2), "putting a block back joins it to both sides")
	check(g.connected_islands().size() == 2, "back to two islands")


func _test_round_trip() -> void:
	print("to_blueprint")
	var bp := {"name": "Round", "parts": [
		{"part": "seat", "pos": [0, 0, 0], "rot": 0},
		{"part": "spring", "pos": [0, -1, 0], "rot": 4, "button": 2},
		{"part": "wheel", "pos": [1, 0, 0], "rot": 0},
	]}
	var out: Dictionary = VehicleGraph.from_blueprint(bp).to_blueprint()
	check(out.name == "Round", "keeps the name")
	check(out.parts.size() == 3, "keeps every part")
	check(out.parts[1].get("button", 0) == 2 and out.parts[1].rot == 4, "keeps the spring's button and facing")
	check(not out.parts[0].has("button"), "no button key on unwired parts")
	check(out.parts[2].pos == [1, 0, 0], "keeps positions")


## The graph's main island must be exactly what the garage keeps
## (PartCatalog.main_group), for every starter and test blueprint.
func _test_main_island_matches_garage() -> void:
	print("main island = PartCatalog.main_group, every blueprint")
	var paths := PartCatalog.blueprint_paths()
	for f in DirAccess.get_files_at("res://tests/blueprints"):
		if f.ends_with(".json"):
			paths.append("res://tests/blueprints/" + f)
	var bad := []
	for path in paths:
		var bp := PartCatalog.load_blueprint(path)
		var placed := []
		for e in bp.get("parts", []):
			if not PartCatalog.get_part(e.get("part", "")).is_empty():
				placed.append(PartCatalog.placed_from_entry(e))
		var want := PartCatalog.main_group(placed, true).keys()
		want.sort()
		var g: VehicleGraph = VehicleGraph.from_blueprint(bp)
		var got: Array[int] = g.main_island()
		if Array(got) != want:
			bad.append(path.get_file())
	check(bad.is_empty(), "%d blueprints agree%s" % [paths.size(), "" if bad.is_empty() else " (not: %s)" % [bad]])


func _test_compiler() -> void:
	print("compiler")
	var g := row_and_stray()
	var body := RigidBody3D.new()
	var out := AssemblyCompiler.compile(g, body)
	check(out.parts.size() == 3, "compiles the main island only (3 parts)")
	check(out.left_behind == 1, "one part left behind")
	check(out.bodies == [body], "one body")
	check(out.part_body.size() == 3 and out.part_body[0] == body and not out.part_body.has(3), "every compiled part is on that body; the stray isn't")
	var want_mass := float(PartCatalog.get_part("seat").mass) + 2.0 * float(PartCatalog.get_part("block").mass)
	check(is_equal_approx(body.mass, want_mass), "mass is summed (%.0f kg)" % body.mass)
	check(absf(body.center_of_mass.x) < 1e-4 and absf(body.center_of_mass.z) < 1e-4, "the origin sits under the centre of mass")
	var shapes := body.get_children().filter(func(n): return n is CollisionShape3D)
	check(shapes.size() == 3, "one collider per box (3)")
	check(body.inertia.x > 0.0 and body.inertia.y > body.inertia.x, "a long row spins round y harder than round x")
	body.free()


## A hinge between two blocks: the graph splits into rigid islands, the compiler
## makes two bodies and one joint, and a part that comes off is kept (not dropped).
func _test_hinges() -> void:
	print("hinges")
	# seat - block - hinge - block, in a row along z. The hinge's box fills the
	# FRONT half of its cell, so the swing block has to be in front of it (-z).
	var g: VehicleGraph = VehicleGraph.from_blueprint({"name": "tip", "parts": [
		entry("seat", [0, 0, 3]),
		entry("block", [0, 0, 2]),
		entry("hinge", [0, 0, 1]),
		entry("block", [0, 0, 0]),
	]})
	check(g.has_edge(1, 2) and g.has_edge(2, 3), "the hinge is joined to both blocks")
	check(g.connected_islands().size() == 1, "all one piece in the garage's eyes (1 island)")
	var islands := g.rigid_islands()
	check(islands.size() == 2, "the hinge splits it into two rigid islands (%d)" % islands.size())
	check(Array(islands[0]) == [0, 1, 2], "the hinge sits on the seat's island (the chassis)")
	check(Array(islands[1]) == [3], "the swing block is its own island")

	var body := RigidBody3D.new()
	var out := AssemblyCompiler.compile(g, body)
	check(out.parts.size() == 4, "every part is compiled (nothing dropped: it's all joined, through the hinge)")
	check(out.bodies.size() == 2 and out.bodies[0] == body, "two bodies: the vehicle and the swing block")
	check(out.part_body[3] != body and out.part_body[0] == body, "the swing block is on the other body")
	for p in out.parts:
		check(p.body == out.part_body[p.gid], "every part knows its body")
	check(out.joints.size() == 1, "one hinge joint between the islands (%d)" % out.joints.size())
	var j: Dictionary = out.joints[0]
	check(j.a == body and j.b != body, "the joint runs from the chassis to the swing block")
	check(j.axis == Vector3.RIGHT, "the pin points along the part's left-right (its local x)")
	check(j.raise == 1.0, "raising lifts the swing block, which sits in front of the pin")
	check(is_equal_approx(j.lo, 0.0) and is_equal_approx(j.hi, deg_to_rad(80.0)), "it swings from 0 to 80 degrees (from parts.json)")
	# The pin is at the top of the hinge's cell, the same point in both bodies' frames
	# once you put the bodies' grid shifts back.
	var sa: Vector3 = j.a.get_meta(AssemblyCompiler.SHIFT_META)
	var sb: Vector3 = j.b.get_meta(AssemblyCompiler.SHIFT_META)
	var pin_a: Vector3 = j.anchor_a + sa
	check(pin_a.distance_to(j.anchor_b + sb) < 0.001 and absf(pin_a.y - 0.5) < 0.001 and absf(pin_a.z - 1.0) < 0.001,
		"the pin is at the top of the hinge's cell (0.5 up, z 1.0), the same spot in both frames")

	# Two hinges between the same islands: two joints, like a wide tipper tray.
	var wide: VehicleGraph = VehicleGraph.from_blueprint({"parts": [
		entry("seat", [0, 0, 3]),
		entry("block", [0, 0, 2]),
		entry("block", [1, 0, 2]),
		entry("hinge", [0, 0, 1]),
		entry("hinge", [1, 0, 1]),
		entry("block", [0, 0, 0]),
		entry("block", [1, 0, 0]),
	]})
	var wout := AssemblyCompiler.compile(wide, body)
	check(wout.joints.size() == 2, "two hinges make two joints (%d)" % wout.joints.size())

	# drop_loose = false keeps islands that aren't joined to the vehicle at all
	# (what a Detacher press needs: the pieces it makes aren't joined any more).
	var loose: VehicleGraph = VehicleGraph.from_blueprint({"parts": [
		entry("seat", [0, 0, 0]),
		entry("block", [9, 0, 0]),
	]})
	var dout := AssemblyCompiler.compile(loose, body, false)
	check(dout.parts.size() == 2 and dout.bodies.size() == 2 and dout.left_behind == 0,
		"drop_loose = false keeps the stray block as its own body")
	body.free() # frees the extra bodies hanging under it too


## A detacher: glue until its edges are removed, then the graph comes apart.
func _test_detacher() -> void:
	print("detacher")
	var g: VehicleGraph = VehicleGraph.from_blueprint({"name": "tractor", "parts": [
		entry("seat", [0, 0, 0]),
		entry("detacher", [0, 0, 1]),
		entry("block", [0, 0, 2]),
	]})
	check(g.connected_islands().size() == 1, "glued together before the press")
	g.remove_edges_of(1)
	check(not g.has_edge(0, 1) and not g.has_edge(1, 2), "pressing let go of both its joints")
	check(g.parts.has(1), "the detacher part itself is still there")
	var islands := g.connected_islands()
	check(islands.size() == 3, "seat, detacher and trailer are all apart (%d islands)" % islands.size())
	check(Array(g.main_island()) == [0], "the vehicle is the seat's piece")


## A part on a body's mount: joined by a mount edge (not by touching), placed at
## the mount, and left behind if its body isn't there.
func _test_mounts() -> void:
	print("mounts")
	var g: VehicleGraph = VehicleGraph.from_blueprint(PartCatalog.load_blueprint("res://data/blueprints/submarine.json"))
	check(g.parts.size() == 2 and g.parts[1].mount == "screw", "the Submarine has a hull and a screw on its \"screw\" mount")
	check(g.has_edge(0, 1) and g.mount_edges.has(Vector2i(0, 1)), "the screw is joined to the hull by a mount edge")
	var want := PartCatalog.mount_transform(g.parts[0], "screw")
	var got := g.transform_of(1)
	check(got.origin.is_equal_approx(want.origin) and absf(got.origin.x - 0.5) < 1e-4, "the screw sits on the mount, on the hull's middle line (x %.2f)" % got.origin.x)
	check(got.origin.z > 2.5, "...behind the hull's tail (z %.2f)" % got.origin.z)
	check(g.to_blueprint().parts[1].get("mount") == "screw", "to_blueprint keeps the mount")
	# The body listed after its screw still joins it.
	var flipped: VehicleGraph = VehicleGraph.from_blueprint({"parts": [{"part": "ducted_screw", "pos": [0, 0, -2], "mount": "screw"}, {"part": "sub_hull", "pos": [0, 0, -2]}]})
	check(flipped.mount_edges.has(Vector2i(0, 1)), "the order in the blueprint doesn't matter")
	# A screw with no hull under it isn't attached to anything.
	var stray: VehicleGraph = VehicleGraph.from_blueprint({"parts": [{"part": "seat", "pos": [0, 0, 0]}, {"part": "ducted_screw", "pos": [0, 0, 0], "mount": "screw"}]})
	check(stray.edges.is_empty() and Array(stray.main_island()) == [0], "a screw on a seat (no such mount) is left behind")
	# Compiled, the screw's push is where the mount is.
	var body := RigidBody3D.new()
	var out := AssemblyCompiler.compile(g, body)
	var screw: Dictionary = out.parts[1]
	check(out.parts.size() == 2 and screw.def.has("thrust"), "both parts compile onto the body")
	body.free()
