extends RefCounted
## AssemblyCompiler: turns a VehicleGraph into rigid bodies.
##
## Every part becomes collision boxes and a look on a body. The body's mass, centre
## of mass and inertia (how hard it is to spin) are summed from the parts' boxes.
##
## Parts joined through a Hinge aren't glued to each other: each group of parts
## that moves as one piece (a "rigid island", see VehicleGraph.rigid_islands) gets
## a body of its own, and each hinge between two islands becomes a joint record
## that the Vehicle turns into a HingeJoint3D. The island with the seat is compiled
## onto the body you pass in (the Vehicle itself); the others get new bodies that
## ride along with it. Islands that aren't joined to the vehicle at all are left
## behind (dropped with a warning), unless you pass drop_loose = false: that's what
## a Detacher press uses, after the graph comes apart.
##
## A recompile keeps every surviving piece exactly where it is: each body remembers
## the grid shift it was built with, and a split-off island becomes a new body at
## the old one's pose, moving the same way. Nothing teleports when a trailer drops.
##
## No class_name on purpose (see the gotcha in CLAUDE.md): use
## const AssemblyCompiler := preload("res://vehicle/assembly_compiler.gd").

const VehicleGraph := preload("res://vehicle/vehicle_graph.gd")

const CELL := 1.0 # metres per grid cell
## Big parts float in little blocks this big (metres), so they can right themselves.
const FLOAT_STEP := 0.5
# Physics layers (named in Project Settings > Layer Names > 3D Physics), the same
# numbers as Vehicle.
const LAYER_WORLD := 1
const LAYER_PROPS := 2
const LAYER_VEHICLES := 4
# Body metadata: where this body's grid frame sits (see the comment in compile),
# and which graph ids are on it (so a recompile can tell "unchanged" from "split").
const SHIFT_META := "grid_shift"
const GIDS_META := "grid_gids"


## Compiles the graph onto `body` (the seat's island) and, where hinges split the
## vehicle, onto one new body per other island. `old` maps graph id -> the body
## that part was on at the last compile ({} for a fresh build). Returns:
##   parts      the compiled parts of every island, in graph order: {"id" (part
##              name), "gid" (graph id), "def", "pos", "basis", "rot", "button",
##              "mass", "buoyancy", "tucked", "boxes", "middle", "height",
##              "floats", "cells", "body" (the RigidBody3D it's on), and "root" /
##              "spinner" / "visual" for their looks}
##   com        the main body's centre of mass, in its own frame
##   bodies     the bodies made ([body] if nothing swings)
##   part_body  graph id -> the body that part is on
##   left_behind  how many parts weren't attached to the vehicle (dropped; 0
##              unless drop_loose, which counts and drops them)
##   joints     the hinges between islands: {part (the compiled hinge), a (the
##              body the hinge sits on), b (the body that swings), anchor_a,
##              anchor_b (the pin, in each body's own frame), axis (the pin's
##              direction, the same in both frames), lo, hi (how far it swings,
##              radians, + = the swinging body's right-hand turn round the axis),
##              raise (+1 or -1: which way the swing lifts), speed, lower_speed,
##              torque, drain (its motor, from parts.json)}
##   nodes      every node created, so a recompile can free them
static func compile(graph: VehicleGraph, body: RigidBody3D, drop_loose := true, old := {}) -> Dictionary:
	var out := {"parts": [], "com": Vector3.ZERO, "bodies": [body], "part_body": {},
		"left_behind": 0, "joints": [], "nodes": []}
	var islands := graph.rigid_islands()
	if islands.is_empty():
		return out

	# Which islands stay: everything joined to the seat's island, through glue OR
	# through hinges. Anything else isn't part of the vehicle at all.
	var main := _seat_island(graph, islands)
	var kept: Array = [main]
	if drop_loose:
		var reach := _reachable(graph, islands[main])
		for i in islands.size():
			if i != main and islands[i].any(func(id): return reach.has(id)):
				kept.append(i)
		for i in islands.size():
			if i not in kept:
				out.left_behind += islands[i].size()
	else:
		for i in islands.size():
			if i != main:
				kept.append(i)

	# Compile each island, the seat's first (so the others can measure themselves
	# against its grid frame). `body` keeps the grid shift from the last compile (if
	# any), so a split never moves the piece the driver sits in.
	var coms := {} # island index -> its centre of mass on the grid (for the hinges)
	var fresh := [] # new bodies this compile, to start moving like the piece they split from
	var all_parts: Array[Dictionary] = []
	for i in kept:
		var ids: Array = islands[i]
		var c := _collect(graph, ids)
		coms[i] = c.weighted / c.mass if c.mass > 0.0 else Vector3.ZERO
		if c.parts.is_empty():
			continue
		var target := body
		var shift := Vector3.ZERO
		if i == main:
			shift = body.get_meta(SHIFT_META) if body.has_meta(SHIFT_META) \
				else Vector3(coms[i].x, 0.0, coms[i].z) # fresh build: origin under the weight
		else:
			# Did this island exist as this same body last time? Then keep that body
			# (it might have swung or drifted: its pose stays). Otherwise it's a
			# split-off: a new body at the old body's pose, or in the main body's grid
			# frame on a fresh build.
			var ref := _old_body(old, ids, body)
			var ref_shift: Vector3 = ref.get_meta(SHIFT_META) if ref.has_meta(SHIFT_META) else body.get_meta(SHIFT_META, Vector3.ZERO)
			shift = ref_shift
			if ref != body and _same_gids(ref, ids):
				target = ref # unchanged island: keep its body, and the pose it has drifted to
			else:
				target = _new_body(body, ref, ref_shift, shift)
				fresh.append({"body": target, "ref": ref})
				out.nodes.append(target)
			out.bodies.append(target)
		_place_island(c, shift, target, out, all_parts)
		target.set_meta(SHIFT_META, shift)
		target.set_meta(GIDS_META, ids.duplicate())
	for n in fresh:
		_start_moving(n.body, n.ref)
	out.com = body.center_of_mass
	out["parts"] = all_parts

	# The hinges: one joint per hinge part per other island it touches.
	for i in kept:
		for id in islands[i]:
			if not VehicleGraph.is_hinge(graph.parts[id]):
				continue
			var seen := {}
			for other in graph.neighbours(id):
				var j: int = _island_of(islands, other)
				if j == i or seen.has(j) or j < 0 or j not in kept:
					continue # its own island, the same island twice, or a dropped one
				seen[j] = true
				out.joints.append(_joint(graph, islands, i, j, id, coms[j], out))
	return out


## Puts one island's collected parts onto its body: colliders, looks, mass, centre
## of mass and inertia. `shift` is where the body's origin sits on the grid (see
## the comment in compile); every part's pos is measured from it.
static func _place_island(c: Dictionary, shift: Vector3, target: RigidBody3D, out: Dictionary, all_parts: Array[Dictionary]) -> void:
	var parts: Array[Dictionary] = c.parts
	for p in parts:
		p.pos -= shift
		p["body"] = target
		all_parts.append(p)
		out.part_body[p.gid] = target
	if parts.is_empty():
		return
	var com: Vector3 = c.weighted / c.mass - shift
	target.mass = c.mass
	target.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	target.center_of_mass = com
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
	target.inertia = inertia_sum
	for p in parts:
		_add_to_body(p, target, out.nodes)


## A fresh body for an island that split off `ref` (or, on a fresh build, `ref` is
## the main body). It starts as a child of the main body, placed exactly where its
## parts are right now. (It stays a plain child until the vehicle is in the world,
## so a vehicle built before it's placed carries its swinging parts along.)
static func _new_body(main: RigidBody3D, ref: RigidBody3D, ref_shift: Vector3, shift: Vector3) -> RigidBody3D:
	var nb := RigidBody3D.new()
	nb.name = "Swing"
	nb.collision_layer = LAYER_VEHICLES
	nb.collision_mask = LAYER_WORLD | LAYER_PROPS | LAYER_VEHICLES
	# Slippery, like the vehicle body: things you push slide along it.
	var mat := PhysicsMaterial.new()
	mat.friction = 0.2
	nb.physics_material_override = mat
	main.add_child(nb)
	# Where its parts are: the grid frame `ref` carries (a split-off keeps the old
	# body's frame, a fresh build uses the main body's).
	nb.transform = _global_of(main).affine_inverse() * _global_of(ref) * Transform3D(Basis.IDENTITY, ref_shift - shift)
	return nb


## A body's transform in the world, whether or not it's in a scene tree yet (the
## Node3D global getters only work inside one).
static func _global_of(n: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


## A body that has just been split off another one (or freshly built): it takes
## over moving by itself, and keeps moving exactly the way the piece it came from
## was moving, so the split doesn't jolt.
static func _start_moving(nb: RigidBody3D, ref: RigidBody3D) -> void:
	if not nb.is_inside_tree():
		return # the Vehicle flips its swinging bodies to top_level when it enters the world
	nb.top_level = true
	var com_w := nb.to_global(nb.center_of_mass)
	var ref_com := ref.to_global(ref.center_of_mass)
	nb.linear_velocity = ref.linear_velocity + ref.angular_velocity.cross(com_w - ref_com)
	nb.angular_velocity = ref.angular_velocity


## The body an island's parts were on at the last compile: the first one we find.
## (Islands only ever come apart, never join back up, so all of an island's parts
## were on the same body -- except a hinge that changed sides, which is why we
## don't insist on it here.)
static func _old_body(old: Dictionary, ids: Array, main: RigidBody3D) -> RigidBody3D:
	for id in ids:
		if old.has(id) and is_instance_valid(old[id]):
			return old[id]
	return main


## True if this body was exactly these parts last time (so it can be kept as is).
static func _same_gids(body: RigidBody3D, ids: Array) -> bool:
	if not body.has_meta(GIDS_META):
		return false
	var gids: Array = body.get_meta(GIDS_META)
	if gids.size() != ids.size():
		return false
	for id in ids:
		if id not in gids:
			return false
	return true


## Which of these islands each part is in (-1 if none, for a part that isn't kept).
static func _island_of(islands: Array, id: int) -> int:
	for i in islands.size():
		if islands[i].has(id):
			return i
	return -1


## The island with a seat (the biggest of those); with no seat at all, the biggest.
static func _seat_island(graph: VehicleGraph, islands: Array) -> int:
	var best := -1
	for i in islands.size():
		var has_seat: bool = islands[i].any(func(id): return graph.parts[id].def.has("seat"))
		if has_seat and (best < 0 or islands[i].size() > islands[best].size()):
			best = i
	if best >= 0:
		return best
	best = 0
	for i in islands.size():
		if islands[i].size() > islands[best].size():
			best = i
	return best


## Every part reachable from these ids through ANY joint, glue or hinge.
static func _reachable(graph: VehicleGraph, from: Array) -> Dictionary:
	var near := {}
	for id in graph.parts:
		near[id] = []
	for k in graph.edges:
		near[k.x].append(k.y)
		near[k.y].append(k.x)
	var reach := {}
	var stack: Array = from.duplicate()
	for id in stack:
		reach[id] = true
	var i := 0
	while i < stack.size():
		for other in near[stack[i]]:
			if not reach.has(other):
				reach[other] = true
				stack.append(other)
		i += 1
	return reach


## One hinge's joint record (see compile for what's in it).
static func _joint(graph: VehicleGraph, islands: Array, base_i: int, swing_i: int, id: int, com_swing: Vector3, out: Dictionary) -> Dictionary:
	var p: Dictionary # the compiled hinge part
	for q in out.parts:
		if q.gid == id:
			p = q
	var h: Dictionary = graph.parts[id].def.hinge
	var tf := graph.transform_of(id) # where the hinge is on the grid
	var anchor: Array = h.get("anchor", [0, 0.5, 0])
	var axis: Array = h.get("axis", [1, 0, 0])
	var pin := tf * Vector3(anchor[0], anchor[1], anchor[2])
	var dir := (tf.basis * Vector3(axis[0], axis[1], axis[2])).normalized()
	# Which way is "up" for this hinge: the way that lifts the swinging island's
	# weight. (Pushing that way round the pin raises a tipper tray whatever side
	# of the hinge it was built on.) Can't tell (weight on the pin line): +1.
	var raise := signf(dir.cross(com_swing - pin).y)
	if raise == 0.0:
		raise = 1.0
	# How far it can swing, from where it was built. raise says which end is "up".
	var lo := raise * deg_to_rad(float(h.get("lower", 0.0)))
	var hi := raise * deg_to_rad(float(h.get("upper", 80.0)))
	var a: RigidBody3D = out.part_body[islands[base_i][0]]
	var b: RigidBody3D = out.part_body[islands[swing_i][0]]
	var sa: Vector3 = a.get_meta(SHIFT_META)
	var sb: Vector3 = b.get_meta(SHIFT_META)
	return {
		"part": p,
		"a": a, "b": b,
		"anchor_a": pin - sa, "anchor_b": pin - sb,
		"axis": dir,
		"lo": minf(lo, hi), "hi": maxf(lo, hi),
		"raise": raise,
		"speed": float(h.get("speed", 0.9)),
		"lower_speed": float(h.get("lower_speed", 0.0)),
		"torque": float(h.get("torque", 9000.0)),
		"drain": float(h.get("drain", 0.0)),
	}


## Where the main island's weight is, without building anything (the garage's
## centre-of-mass marker). In grid coordinates: cell middles at whole numbers,
## before the vehicle gets shifted to sit over it. Returns {"mass", "com", "parts"}
## (mass 0 and com ZERO for an empty graph).
static func centre_of_mass(graph: VehicleGraph) -> Dictionary:
	var c := _collect(graph, graph.main_island())
	var com: Vector3 = c.weighted / c.mass if c.mass > 0.0 else Vector3.ZERO
	return {"mass": c.mass, "com": com, "parts": c.parts}


## An island's parts as compiled-part dictionaries (with their boxes), in graph
## order, plus their total mass and mass x position (to find the middle).
static func _collect(graph: VehicleGraph, ids: Array) -> Dictionary:
	var attached := {}
	for id in ids:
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


## Gives a part its collision boxes and its look on the body. Every node it makes
## goes into `nodes`, so the vehicle can free them when it recompiles.
static func _add_to_body(p: Dictionary, body: RigidBody3D, nodes: Array) -> void:
	var def: Dictionary = p.def
	if def.has("wheel"):
		# Wheels touch the ground with rays (ForceModel), not collision boxes.
		var anchor := PartVisuals.create(p.id, def)
		var tyre: Node3D = anchor.get_node("Tyre")
		anchor.remove_child(tyre)
		anchor.free()
		body.add_child(tyre)
		tyre.position = p.pos + PartCatalog.wheel_origin(def)
		p["visual"] = tyre # animates in body coordinates, around its axle
		nodes.append(tyre)
		# ...but the tyre is solid too: a drum the tyre's size where the tyre sits with
		# its spring squashed all the way in. Driving along it never touches the ground
		# (the spring holds it up), but on a hard landing it's the bump stop, and with
		# the vehicle on its side the tyres rest on the ground instead of sinking in.
		# It adds no weight: the body's mass and inertia are set from the parts' boxes.
		var drum := CollisionShape3D.new()
		var cylinder := CylinderShape3D.new()
		cylinder.radius = float(def.wheel.radius)
		cylinder.height = float(def.wheel.get("width", PartVisuals.WHEEL_WIDTH))
		drum.shape = cylinder
		drum.position = tyre.position
		drum.basis = Basis(Vector3.BACK, PI / 2) # a cylinder stands on Y; the axle runs along X
		body.add_child(drum)
		nodes.append(drum)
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
		nodes.append(shape)

	var root := PartVisuals.create(p.id, def)
	root.position = p.pos
	root.basis = p.basis
	if p.tucked:
		root.scale = Vector3.ONE * PartVisuals.TUCKED_SCALE
	body.add_child(root)
	nodes.append(root)
	p["root"] = root
	var spinner := root.find_child("Spinner", true, false) # the kit propeller keeps it one level down
	if spinner:
		p["spinner"] = spinner
