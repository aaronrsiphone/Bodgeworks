extends SceneTree
## Paint must survive editing, undo, disk saves, graph round-trips and physics
## compilation without changing the shared catalog, vehicle mass or attachments.

const Graph := preload("res://vehicle/vehicle_graph.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var game := root.get_node("Game")
	game.persist = false
	game.blueprint = {}
	var garage: Node = load("res://garage/garage.tscn").instantiate()
	root.add_child(garage)
	await process_frame
	var original: Dictionary = garage.to_blueprint()
	var part: Dictionary = garage.part_at(Vector3i(0, 0, 0))
	var catalog: Dictionary = PartCatalog.get_part("block").duplicate(true)
	garage.set_mode("paint")
	check(garage.mode == "paint" and garage._paint_palette.visible, "paint tool opens its palette")
	check(garage.paint_part(part, "#9474f5"), "a panel can be painted")
	var painted: Dictionary = garage.to_blueprint()
	check(painted.parts[0].paint == "#9474f5", "blueprint carries the chosen paint")
	check(PartCatalog.get_part("block") == catalog, "catalog remains unchanged")
	var history: int = garage._undo.size()
	check(not garage.paint_part(part, "#9474f5") and garage._undo.size() == history, "repainting the same colour is a no-op")
	check(not garage.paint_part(part, "invalid colour"), "invalid colours are ignored")
	garage.undo()
	check(garage.to_blueprint() == original, "undo restores the original colours and build")
	garage._load_blueprint(painted)
	check(garage.to_blueprint() == painted, "editor load preserves paint")
	var graph: RefCounted = Graph.from_blueprint(painted)
	check(graph.to_blueprint() == painted, "graph round-trip preserves paint")
	var plain_vehicle := Vehicle.new()
	plain_vehicle.build(original)
	var painted_vehicle := Vehicle.new()
	painted_vehicle.build(painted)
	check(is_equal_approx(plain_vehicle.mass, painted_vehicle.mass), "paint does not change vehicle mass")
	check(plain_vehicle.parts.size() == painted_vehicle.parts.size(), "paint does not change attachments")
	check(painted_vehicle.parts[0].paint == "#9474f5", "physics compiler passes paint to driving visuals")
	plain_vehicle.free()
	painted_vehicle.free()
	# Save and remove a test-only file; don't touch any player's builds.
	var saved := painted.duplicate(true)
	saved.name = "zz creative paint test"
	var path := PartCatalog.save_blueprint(saved)
	var reloaded: Dictionary = PartCatalog.load_blueprint(path)
	check(path != "" and reloaded.get("parts", [{}])[0].get("paint") == "#9474f5", "paint survives a disk save and reload")
	garage._load_blueprint(reloaded)
	check(garage.to_blueprint() == saved, "loading a disk save restores the complete painted build")
	if path != "": DirAccess.remove_absolute(path)
	garage.set_mirror(true)
	garage._load_blueprint(original)
	garage.mirror_x2 = 1
	part = garage.part_at(Vector3i(0, 0, 0))
	garage.paint_part(part, "#47d6aa")
	check(garage.part_at(Vector3i(1, 0, 0)).get("paint") == "#47d6aa", "mirror paints the matching panel too")
	garage.undo()
	check(garage.to_blueprint() == original, "one undo restores both mirrored panels")
	garage.paint_part(garage.parts[0], "#39a9ff")
	garage.paint_part(garage.parts[0], "")
	check(not garage.to_blueprint().parts[0].has("paint"), "original-colour swatch removes the override")
	garage.queue_free()
	await process_frame
	print("RESULT creative: %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok" if ok else "FAIL", what])
	if not ok: failures += 1
