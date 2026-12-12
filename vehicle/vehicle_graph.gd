extends RefCounted
## VehicleGraph: a vehicle as plain data. Which parts it has, and which of them are
## stuck together. No nodes, no physics, so it can be tested on its own (tests/graph_test.gd).
##
##   parts  id -> {"id", "part", "cell", "rot", "button", "def", "mount"}
##          "mount" is "" for parts on the grid, or the name of the mount it sits on
##          (on the body part in the same cell; see PartCatalog "mounts").
##          id is a number that never changes, even when other parts are removed.
##          "part" is the part's name in parts.json ("block", "wheel", ...).
##   edges  Vector2i(a, b) with a < b -> how strong the joint between parts a and b is.
##          Two parts get an edge when they touch (PartCatalog.parts_touch), or when
##          one sits on the other's mount (that edge is in `mount_edges` too).
##
## The AssemblyCompiler turns a graph into rigid bodies. Later, damage (#14) will
## break edges with remove_edge() and moving joints (#15) will give edges a kind.
##
## No class_name on purpose (see the gotcha in CLAUDE.md): use
## const VehicleGraph := preload("res://vehicle/vehicle_graph.gd").

## How strong a joint is when neither part says ("strength" in parts.json).
## Nothing breaks yet; damage (#14) will compare hits against this.
const DEFAULT_STRENGTH := 20000.0

var name := "Vehicle"
var parts := {} # id -> part (see above). Keeps the order parts were added in.
var edges := {} # Vector2i(lo, hi) -> strength
var mount_edges := {} # Vector2i(lo, hi) -> true, for edges that are a mount (later: a joint)
## true: parts in neighbouring cells count as touching even if their real shapes
## don't meet (how older garages built things). See PartCatalog.main_group.
var loose := true
var _next_id := 0


## Builds a graph from a blueprint ({"name", "parts": [...]}, see data/blueprints).
## Parts that aren't in the catalog are skipped.
static func from_blueprint(bp: Dictionary, loose_touch := true) -> RefCounted:
	var g = new()
	g.name = bp.get("name", "Vehicle")
	g.loose = loose_touch
	for entry in bp.get("parts", []):
		if not PartCatalog.get_part(entry.get("part", "")).is_empty():
			g.add_part(entry)
	return g


## The graph as a blueprint again (what the garage saves).
func to_blueprint() -> Dictionary:
	var out: Array = []
	for id in parts:
		var p: Dictionary = parts[id]
		var entry := {"part": p.part, "pos": [p.cell.x, p.cell.y, p.cell.z], "rot": p.rot}
		if p.mount != "":
			entry["mount"] = p.mount
		if p.button > 0:
			entry["button"] = p.button
		if p.get("paint", "") != "":
			entry["paint"] = p.paint
		out.append(entry)
	return {"name": name, "parts": out}


## Adds a part from a blueprint entry and joins it to every part it touches.
## Returns its id.
func add_part(entry: Dictionary) -> int:
	var placed := PartCatalog.placed_from_entry(entry)
	var id := _next_id
	_next_id += 1
	var p := {
		"id": id,
		"part": placed.part,
		"cell": placed.cell,
		"rot": placed.rot,
		"button": int(entry.get("button", 0)), # 0 = not wired to a button
		"def": PartCatalog.get_part(placed.part),
		"mount": placed.get("mount", ""),
		"paint": str(entry.get("paint", "")),
	}
	for other in parts:
		var o: Dictionary = parts[other]
		if PartCatalog.parts_linked(o, p, loose):
			edges[_key(other, id)] = minf(strength_of(o.def), strength_of(p.def))
			if PartCatalog.mounted_on(o, p) or PartCatalog.mounted_on(p, o):
				mount_edges[_key(other, id)] = true
	parts[id] = p
	return id


## How strong a part's joints are.
static func strength_of(def: Dictionary) -> float:
	return float(def.get("strength", DEFAULT_STRENGTH))


func has_edge(a: int, b: int) -> bool:
	return edges.has(_key(a, b))


## Breaks the joint between two parts (they may still be joined through others).
func remove_edge(a: int, b: int) -> void:
	edges.erase(_key(a, b))
	mount_edges.erase(_key(a, b))


## Takes a part off, with all its joints.
func remove_part(id: int) -> void:
	if not parts.has(id):
		return
	for k in edges.keys():
		if k.x == id or k.y == id:
			edges.erase(k)
			mount_edges.erase(k)
	parts.erase(id)


## Lets go of every joint through this part, without taking the part off. This is
## the Detacher's press (and later, what damage does to a smashed part): the parts
## on either side are no longer glued, so they become separate islands.
func remove_edges_of(id: int) -> void:
	for k in edges.keys():
		if k.x == id or k.y == id:
			edges.erase(k)
			mount_edges.erase(k)


## True if this part's joints are joints that MOVE (a Hinge): things joined through
## it swing instead of being glued. See rigid_islands().
static func is_hinge(p: Dictionary) -> bool:
	return p.def.has("hinge")


## The parts joined straight to this one.
func neighbours(id: int) -> Array[int]:
	var out: Array[int] = []
	for k in edges:
		if k.x == id:
			out.append(k.y)
		elif k.y == id:
			out.append(k.x)
	out.sort()
	return out


## Groups of parts joined together (through other parts). Each island is a list of
## ids, smallest first; islands come in the order of their smallest id.
func connected_islands() -> Array:
	return _islands(true)


## Groups of parts that move as ONE PIECE. Joints through a Hinge part are joints,
## not glue, so they split the groups: a tipper's tray and chassis are two rigid
## islands joined by a hinge. Each hinge part itself belongs to the island it sits
## on: the seat's island if it touches it (the chassis), else the biggest island it
## touches. The AssemblyCompiler makes one body per island and a HingeJoint3D for
## each hinge between two of them.
func rigid_islands() -> Array:
	var islands := _islands(false)
	if islands.is_empty():
		return islands
	# Which island each part is in, so hinges can find the islands they touch.
	var where := {}
	for i in islands.size():
		for id in islands[i]:
			where[id] = i
	# The seat's island (the same rule as main_island): a hinge sits on that one if
	# it can, because that's the piece the driver is in. No seat anywhere: the biggest.
	var main := -1
	for i in islands.size():
		if _has_seat(islands[i]) and (main < 0 or islands[i].size() > islands[main].size()):
			main = i
	if main < 0:
		main = 0
		for i in islands.size():
			if islands[i].size() > islands[main].size():
				main = i
	# Every hinge part: glue it onto the island it sits on.
	for id in parts:
		if not is_hinge(parts[id]):
			continue
		var best: int = -1
		for other in neighbours(id):
			if is_hinge(parts[other]):
				continue # a hinge on a hinge is a joint, not something to sit on
			var o: int = where[other]
			if o == main:
				best = main # it touches the driver's island: it sits on that
				break
			if best < 0 or islands[o].size() > islands[best].size():
				best = o
		if best >= 0:
			islands[best].append(id)
			islands[best].sort()
	return islands


func _has_seat(island: Array) -> bool:
	for id in island:
		if parts[id].def.has("seat"):
			return true
	return false


## The flood fill behind both island functions. all_edges = true counts every
## joint as glue (connected_islands, what the garage shows); false leaves out the
## joints through hinge parts (rigid_islands, what the compiler builds).
func _islands(all_edges: bool) -> Array:
	var near := {}
	for id in parts:
		near[id] = []
	for k in edges:
		if not all_edges and (is_hinge(parts[k.x]) or is_hinge(parts[k.y])):
			continue
		near[k.x].append(k.y)
		near[k.y].append(k.x)
	var seen := {}
	var islands := []
	for start in parts:
		if seen.has(start):
			continue
		if not all_edges and is_hinge(parts[start]):
			continue # hinges get no island of their own: rigid_islands glues them onto one
		# Flood fill: the part, everything joined to it, everything joined to those...
		var island: Array[int] = [start]
		seen[start] = true
		var i := 0
		while i < island.size():
			for other in near[island[i]]:
				if not seen.has(other):
					seen[other] = true
					island.append(other)
			i += 1
		island.sort()
		islands.append(island)
	return islands


## The island that is "the vehicle": the one with a seat. If several have one, the
## biggest of those; with no seat at all, the biggest. On a tie, the first wins.
## The same rule as PartCatalog.main_group, which the garage uses.
func main_island() -> Array[int]:
	var best: Array[int] = []
	var best_has_seat := false
	for island in connected_islands():
		var has_seat := false
		for id in island:
			if parts[id].def.has("seat"):
				has_seat = true
		if (has_seat and not best_has_seat) or (has_seat == best_has_seat and island.size() > best.size()):
			best = island
			best_has_seat = has_seat
	return best


## Where a part is on the grid (cell middles at whole numbers) and how it's turned.
## A part on a mount gets its place from its body (PartCatalog.mount_transform).
func transform_of(id: int) -> Transform3D:
	var p: Dictionary = parts[id]
	if p.mount != "":
		for other in neighbours(id):
			if mount_edges.has(_key(id, other)) and PartCatalog.mounted_on(p, parts[other]):
				return PartCatalog.mount_transform(parts[other], p.mount)
	return Transform3D(PartCatalog.rot_basis(p.rot), Vector3(p.cell))


## Thin parts that share a cell with a full part (a plate under a block), so their
## look can be tucked inside it. Returns {id: true}.
func tucked() -> Dictionary:
	var ids := parts.keys()
	var placed := []
	for id in ids:
		placed.append(parts[id])
	var out := {}
	for i in PartCatalog.tucked_thin_parts(placed):
		out[ids[i]] = true
	return out


static func _key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))
