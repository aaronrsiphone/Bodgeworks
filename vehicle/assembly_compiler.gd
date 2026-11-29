extends RefCounted
## AssemblyCompiler: turns a VehicleGraph into rigid bodies.
##
## Every part becomes collision boxes and a look on a body. The body's mass, centre
## of mass and inertia (how hard it is to spin) are summed from the parts' boxes.
## Today a vehicle is one island (everything stuck together), so it compiles to ONE
## body: the Vehicle itself. Parts in other islands aren't touching the vehicle and
## get left behind. When moving joints arrive (#15), each rigid island will get a
## body of its own, and "part_body" says which body every part ended up on.
##
## No class_name on purpose (see the gotcha in CLAUDE.md): use
## const AssemblyCompiler := preload("res://vehicle/assembly_compiler.gd").

const VehicleGraph := preload("res://vehicle/vehicle_graph.gd")

const CELL := 1.0 # metres per grid cell
## Big parts float in little blocks this big (metres), so they can right themselves.
const FLOAT_STEP := 0.5


## Compiles the graph's main island (the one with the seat) onto `body`.
## Returns:
##   parts      the compiled parts, in graph order: {"id" (part name), "gid" (graph id),
##              "def", "pos", "basis", "rot", "button", "mass", "buoyancy", "tucked",
##              "boxes", "middle", "height", "floats", "cells", and "root" / "spinner" /
##              "visual" for their looks}
##   com        the centre of mass, in the body's frame
##   bodies     the bodies made ([body] for now)
##   part_body  graph id -> the body that part is on
##   left_behind  how many parts weren't attached
static func compile(graph: VehicleGraph, body: RigidBody3D) -> Dictionary:
	var c := _collect(graph)
	var parts: Array[Dictionary] = c.parts
	var out := {"parts": parts, "com": Vector3.ZERO, "bodies": [body], "part_body": {},
		"left_behind": graph.parts.size() - parts.size()}
	for p in parts:
		out.part_body[p.gid] = body
	var total_mass: float = c.mass
	var weighted: Vector3 = c.weighted

	if parts.is_empty():
		return out

	# Mass properties: summed from the parts.
	var com := weighted / total_mass
	# Shift everything so the vehicle's origin sits under its centre of mass,
	# wherever it was built on the garage grid.
	var shift := Vector3(com.x, 0.0, com.z)
	for p in parts:
		p.pos -= shift
	com -= shift
	body.mass = total_mass
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = com
	# Inertia (how hard it is to spin): every box adds its own spin resistance,
	# plus more the further it is from the centre of mass.
	var inertia_sum := Vector3.ZERO
	for p in parts:
		for b in p.boxes:
			var m: float = p.mass * b.share
			var s: Vector3 = b.size
			var d: Vector3 = p.pos + b.offset - com
			inertia_sum += Vector3(
				m * (s.y * s.y + s.z * s.z) / 12.0 + m * (d.y * d.y + d.z * d.z),
				m * (s.x * s.x + s.z * s.z) / 12.0 + m * (d.x * d.x + d.z * d.z),
				m * (s.x * s.x + s.y * s.y) / 12.0 + m * (d.x * d.x + d.y * d.y))
	body.inertia = inertia_sum
	out.com = com

	for p in parts:
		_add_to_body(p, body)
	return out


## Where the main island's weight is, without building anything (the garage's
## centre-of-mass marker). In grid coordinates: cell middles at whole numbers,
## before the vehicle gets shifted to sit over it. Returns {"mass", "com", "parts"}
## (mass 0 and com ZERO for an empty graph).
static func centre_of_mass(graph: VehicleGraph) -> Dictionary:
	var c := _collect(graph)
	var com: Vector3 = c.weighted / c.mass if c.mass > 0.0 else Vector3.ZERO
	return {"mass": c.mass, "com": com, "parts": c.parts}


## The main island's parts as compiled-part dictionaries (with their boxes), in
## graph order, plus their total mass and mass x position (to find the middle).
static func _collect(graph: VehicleGraph) -> Dictionary:
	var attached := {}
	for id in graph.main_island():
		attached[id] = true
	var tucked: Dictionary = graph.tucked()
	var parts: Array[Dictionary] = []
	var total_mass := 0.0
	var weighted := Vector3.ZERO
	for id in graph.parts:
		if not attached.has(id):
			continue
		var g: Dictionary = graph.parts[id]
		var def: Dictionary = g.def
		var place := graph.transform_of(id) # the grid, or its body's mount
		var p := {
			"id": g.part,
			"gid": id,
			"def": def,
			"pos": place.origin * CELL,
			"basis": place.basis,
			"rot": g.rot,
			"button": g.button, # 0 = not wired to a button
			"mass": float(def.get("mass", 10)),
			"buoyancy": float(def.get("buoyancy", 0)), # changes while a ballast tank floods (see Accessories)
			"tucked": tucked.has(id), # a thin part inside a full part's cell
		}
		add_boxes(p)
		parts.append(p)
		total_mass += p.mass
		weighted += (p.pos + p.middle) * p.mass
	return {"parts": parts, "mass": total_mass, "weighted": weighted}


## Works out the boxes a part is made of (from "shape" in parts.json), turned the
## way the part faces. Thin parts like plates are just smaller boxes. Stores:
##   p.boxes   [{size, offset, share}], share = the part of its mass in that box
##   p.middle  where its weight is, from the middle of its cell
##   p.height  how tall it is, for working out how much of it is under water
##   p.floats  where the water pushes on it (see below)
static func add_boxes(p: Dictionary) -> void:
	var boxes: Array[Dictionary] = []
	var volume := 0.0
	for b in PartCatalog.shape_boxes(p.def):
		var size: Vector3 = (p.basis * b.size).abs() * CELL # turned 90 degrees, x and z swap
		var vol := size.x * size.y * size.z
		# "density" (default 1) makes a box heavier for its size, like a keel.
		boxes.append({"size": size, "offset": p.basis * b.offset * CELL, "volume": vol, "heft": vol * float(b.density)})
		volume += vol
	var middle := Vector3.ZERO
	var low := INF
	var high := -INF
	var heft := 0.0
	for b in boxes:
		heft += b.heft
	for b in boxes:
		b.share = b.heft / heft # bigger (and denser) boxes get more of the weight
		b.float_share = b.volume / volume # ...but the water lifts by size only
		middle += b.offset * b.share
		low = minf(low, b.offset.y - b.size.y / 2.0)
		high = maxf(high, b.offset.y + b.size.y / 2.0)
	p.boxes = boxes
	p.middle = middle
	p.height = high - low
	# Where the water pushes on it. Most parts: one point at their middle. A big
	# part (a submarine hull) is cut into little blocks FLOAT_STEP metres big, each
	# with its share of the buoyancy and drag. That way a hull that tips over gets
	# pushed up harder on its low side and rights itself, like a real boat.
	var cells := PartCatalog.cells(p.def, Vector3i.ZERO, int(p.rot))
	var floats: Array[Dictionary] = []
	if cells.size() == 1:
		floats.append({"at": middle, "height": p.height, "share": 1.0})
	else:
		for b in boxes:
			var size: Vector3 = b.size
			var n := (size / FLOAT_STEP).ceil().max(Vector3.ONE)
			var piece: Vector3 = b.size / n
			var share: float = b.float_share / (n.x * n.y * n.z)
			for i in int(n.x):
				for j in int(n.y):
					for k in int(n.z):
						var at: Vector3 = b.offset - b.size / 2.0 + piece * (Vector3(i, j, k) + Vector3.ONE * 0.5)
						floats.append({"at": at, "height": piece.y, "share": share})
	p.floats = floats
	p.cells = cells.size()


## Gives a part its collision boxes and its look on the body.
static func _add_to_body(p: Dictionary, body: RigidBody3D) -> void:
	var def: Dictionary = p.def
	if def.has("wheel"):
		# Wheels touch the ground with rays (ForceModel), not collision boxes.
		var visual := PartVisuals.create(p.id, def)
		visual.position = p.pos
		body.add_child(visual)
		p["visual"] = visual
		return

	# One collision box per box in the part's shape (a whole cell if it has no shape).
	# A touch smaller than the real size so neighbouring parts don't overlap.
	for b in p.boxes:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = (b.size - Vector3.ONE * 0.02).max(Vector3.ONE * 0.02)
		shape.shape = box
		shape.position = p.pos + b.offset
		body.add_child(shape)

	var root := PartVisuals.create(p.id, def)
	root.position = p.pos
	root.basis = p.basis
	if p.tucked:
		root.scale = Vector3.ONE * PartVisuals.TUCKED_SCALE
	body.add_child(root)
	p["root"] = root
	var spinner := root.find_child("Spinner", true, false) # the kit propeller keeps it one level down
	if spinner:
		p["spinner"] = spinner
