class_name PartCatalog
## Loads the part catalog (data/parts.json) and blueprints (data/blueprints/*.json).
## New parts come from editing the JSON, not from writing code.

const PARTS_PATH := "res://data/parts.json"
const STARTER_DIR := "res://data/blueprints"
const SAVE_DIR := "user://blueprints"

## Behaviours that do something when you press an accessory button (1/2/3).
## A new one needs an entry here plus an _activate_<name>() function in accessories.gd.
const BUTTON_BEHAVIOURS := ["spring", "winch", "ballast", "detacher", "grabber"]
## Behaviours that can be wired to a button and then run only WHILE it's held
## (full power), instead of with W/S. E.g. wire a drone's lift propellers to
## button 1: hold 1 to fly up, and W/S/A/D tilt them to fly around. A hinge is a
## hold part too: hold its button to swing up, let go to come back down.
const HOLD_BEHAVIOURS := ["thrust", "wheel", "hinge"]
## Jobs a part does without any button (see needs_button).
const OTHER_JOBS := ["seat", "engine", "battery", "wheel", "thrust", "wing"]
const BUTTON_COUNT := 3 # accessory buttons 1, 2 and 3

static var _parts: Dictionary = {}


## Which way a part faces for a blueprint "rot" value (0-23). Like a dice, a part
## can sit 24 ways: 6 directions its front can point, times 4 ways to roll it round
## that direction. rot = facing + 6 * roll:
##   facing 0-3: turned round in 90 degree steps (0 = forward, 1 = left, 2 = back, 3 = right)
##   facing 4:   pointing down      facing 5: pointing up
##   roll 0-3:   then rolled round its own front-to-back line, a quarter turn each
##               (a Wing rolled once stands on its edge, like a plane's rudder)
## Older blueprints only used 0-5 (no roll), and those still mean the same thing.
const ROT_COUNT := 24


static func rot_basis(rot: int) -> Basis:
	if rot < 0 or rot >= ROT_COUNT:
		rot = 0
	var facing := rot % 6
	var roll := rot / 6
	var f: Basis
	match facing:
		4: f = Basis(Vector3.RIGHT, -PI / 2.0) # forward (-z) tipped to point at the floor
		5: f = Basis(Vector3.RIGHT, PI / 2.0)
		_: f = Basis(Vector3.UP, facing * PI / 2.0)
	return f * Basis(Vector3.BACK, roll * PI / 2.0)


## The rot value (0-23) closest to this Basis.
static func rot_index(b: Basis) -> int:
	var best := 0
	var best_score := -INF
	for i in ROT_COUNT:
		var r := rot_basis(i)
		var score := r.x.dot(b.x) + r.y.dot(b.y) + r.z.dot(b.z)
		if score > best_score:
			best = i
			best_score = score
	return best


## Turn a rot value a quarter turn round `axis` (in the vehicle's directions).
static func turned(rot: int, axis: Vector3) -> int:
	return rot_index(Basis(axis.normalized(), PI / 2.0) * rot_basis(rot))


## How many ways a part can sit: wheels 1 (they always roll forwards), everything else 24.
static func rot_count(def: Dictionary) -> int:
	if def.has("wheel"):
		return 1
	return ROT_COUNT


## True if this part can be wired to a button (a press part or a hold part).
static func uses_button(def: Dictionary) -> bool:
	return (BUTTON_BEHAVIOURS + HOLD_BEHAVIOURS).any(func(b): return def.has(b))


## True if this part does nothing until it's wired to a button (like a spring).
## A part with another job too (the Submarine Hull is a seat and a motor, with
## ballast tanks as an extra) works fine unwired, so the garage doesn't nag about it.
static func needs_button(def: Dictionary) -> bool:
	return BUTTON_BEHAVIOURS.any(func(b): return def.has(b)) \
		and not OTHER_JOBS.any(func(b): return def.has(b))


static func parts() -> Dictionary:
	if _parts.is_empty():
		_parts = load_json(PARTS_PATH)
		# Keys starting with "_" are notes for people, not parts.
		for key in _parts.keys():
			if str(key).begins_with("_"):
				_parts.erase(key)
	return _parts


static func get_part(id: String) -> Dictionary:
	var all := parts()
	if not all.has(id):
		push_error("Unknown part '%s'. Is it in %s?" % [id, PARTS_PATH])
		return {}
	return all[id]


## The boxes a part is made of, in the part's own directions (before it's turned).
## Each is {"size": Vector3, "offset": Vector3} in metres, offset from the middle
## of the cell. A part without "shape" in parts.json is one whole cell. "shape"
## can be one box ({"size": ..., "offset": ...}) or a list of them. A box can also
## have "density" (default 1): 10 makes it 10 times as heavy for its size as the
## part's other boxes, like a submarine's keel. Mass only; water lifts by size.
static func shape_boxes(def: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var shape = def.get("shape", null)
	var list: Array = []
	if shape is Dictionary:
		list = [shape]
	elif shape is Array:
		list = shape
	for b in list:
		var s: Array = b.get("size", [1, 1, 1])
		var o: Array = b.get("offset", [0, 0, 0])
		out.append({"size": Vector3(s[0], s[1], s[2]), "offset": Vector3(o[0], o[1], o[2]), "density": float(b.get("density", 1.0))})
	if out.is_empty():
		# No shape: one box that fills the part's footprint (one cell for most parts).
		var f := Vector3(footprint(def))
		out.append({"size": f, "offset": (f - Vector3.ONE) / 2.0, "density": 1.0})
	return out


## Parts that were renamed. Old saved vehicles still load: their old names are
## swapped for the new ones. (The Fuel Tank became the Battery.)
const RENAMED_PARTS := {"fuel_tank": "battery"}


# --- the build grid ----------------------------------------------------------
# Most parts fill one cell. Thin parts (plates, walls, trays: "thin": true) stick
# onto ONE FACE of a cell instead, so a cell can hold one full part plus thin
# parts on its faces. That's how a block sits right on a plate: they share a cell.
# Big parts ("footprint") fill several cells.
#
# A "placed part" below is a Dictionary with "part" (id), "cell" (Vector3i) and
# "rot", like a blueprint entry with its pos turned into a Vector3i.

## How far apart two boxes can be and still count as touching (metres).
const TOUCH_GAP := 0.01


static func is_thin(def: Dictionary) -> bool:
	return def.get("thin", false)


## How many cells a part fills, before turning: [x, y, z] from "footprint", or 1 x 1 x 1.
static func footprint(def: Dictionary) -> Vector3i:
	var f: Array = def.get("footprint", [1, 1, 1])
	return Vector3i(maxi(int(f[0]), 1), maxi(int(f[1]), 1), maxi(int(f[2]), 1))


## Every cell a part fills. A big part starts at its own cell and goes right (+x),
## up (+y) and back (+z), then gets turned with its rot like everything else.
static func cells(def: Dictionary, cell: Vector3i, rot: int) -> Array[Vector3i]:
	var f := footprint(def)
	var b := rot_basis(rot)
	var out: Array[Vector3i] = []
	for x in f.x:
		for y in f.y:
			for z in f.z:
				out.append(cell + Vector3i((b * Vector3(x, y, z)).round()))
	return out


## Which face of its cell a thin part sits on (a plate: DOWN, a wall: BACK when
## not turned). Vector3i.ZERO for parts that fill their cell. Worked out from the
## shape: the side the boxes lean towards.
static func thin_face(def: Dictionary, rot: int) -> Vector3i:
	if not is_thin(def):
		return Vector3i.ZERO
	var b := rot_basis(rot)
	var box := AABB()
	var first := true
	for s in shape_boxes(def):
		var turned := AABB(b * s.offset - (b * s.size).abs() / 2.0, (b * s.size).abs())
		box = turned if first else box.merge(turned)
		first = false
	var lean := box.get_center() - b * ((Vector3(footprint(def)) - Vector3.ONE) / 2.0)
	var a := lean.abs()
	if a.x >= a.y and a.x >= a.z:
		return Vector3i(signi(roundi(lean.x * 10)), 0, 0)
	if a.y >= a.z:
		return Vector3i(0, signi(roundi(lean.y * 10)), 0)
	return Vector3i(0, 0, signi(roundi(lean.z * 10)))


## The "slots" a placed part takes: one per cell, plus which face for thin parts.
## Two parts can't share a slot. A slot is Vector4i(x, y, z, side), side 0 = the
## whole cell, 1-6 = one of its faces.
static func slots(placed: Dictionary) -> Array[Vector4i]:
	if is_mounted(placed):
		# A mounted part takes its mount: in the body's own cell, a side numbered
		# from the mount's name (past the 0-6 used by cells and faces). So two parts
		# can't share one mount.
		return [Vector4i(placed.cell.x, placed.cell.y, placed.cell.z, MOUNT_SIDE + (str(placed.mount).hash() & 0xFFFF))]
	var def := get_part(placed.part)
	var face := thin_face(def, placed.rot)
	var side := [Vector3i.ZERO, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.DOWN, Vector3i.UP, Vector3i.FORWARD, Vector3i.BACK].find(face)
	var out: Array[Vector4i] = []
	for c in cells(def, placed.cell, placed.rot):
		out.append(Vector4i(c.x, c.y, c.z, side))
	return out


## A placed part's boxes on the grid (1 cell = 1 m, cell middles at whole numbers).
## loose = true: whole cells instead of the real shape (see main_group).
static func grid_boxes(placed: Dictionary, loose := false) -> Array[AABB]:
	var def := get_part(placed.part)
	var out: Array[AABB] = []
	if is_mounted(placed):
		return out # it's joined to its body by its mount, not by touching (see parts_linked)
	if loose:
		for c in cells(def, placed.cell, placed.rot):
			out.append(AABB(Vector3(c) - Vector3.ONE / 2.0, Vector3.ONE))
		return out
	var b := rot_basis(placed.rot)
	for s in shape_boxes(def):
		var size: Vector3 = (b * s.size).abs()
		out.append(AABB(Vector3(placed.cell) + b * s.offset - size / 2.0, size))
	return out


## True if two boxes touch across a face, or overlap. Only meeting at an edge or a
## corner doesn't count: you can't glue two blocks together by their corners.
static func boxes_touch(a: AABB, b: AABB) -> bool:
	var flat := 0 # on how many axes they overlap (not just meet)
	for i in 3:
		var overlap := minf(a.end[i], b.end[i]) - maxf(a.position[i], b.position[i])
		if overlap < -TOUCH_GAP:
			return false # a gap between them on this axis
		if overlap > TOUCH_GAP:
			flat += 1
	return flat >= 2


## Joined: touching, or one is mounted on the other.
static func parts_linked(a: Dictionary, b: Dictionary, loose := false) -> bool:
	return mounted_on(a, b) or mounted_on(b, a) or parts_touch(a, b, loose)


static func parts_touch(a: Dictionary, b: Dictionary, loose := false) -> bool:
	for box_a in grid_boxes(a, loose):
		for box_b in grid_boxes(b, loose):
			if boxes_touch(box_a, box_b):
				return true
	return false


## Which of these placed parts make up the vehicle: the group joined (touching,
## through other parts) to a seat. If more than one group has a seat, the biggest
## of those; with no seat at all, the biggest group. Everything else isn't
## attached and falls off. Returns a set: {index: true}.
## loose = true counts parts in neighbouring cells as touching even if their real
## shapes don't meet. Older blueprints were built that way (a block one cell above
## a plate), so the test map uses it to keep them in one piece.
static func main_group(placed: Array, loose := false) -> Dictionary:
	var boxes := []
	for p in placed:
		boxes.append(grid_boxes(p, loose))
	var group_of := [] # index -> group number
	group_of.resize(placed.size())
	group_of.fill(-1)
	var groups := [] # each is an Array of indexes
	for start in placed.size():
		if group_of[start] != -1:
			continue
		# Flood fill: everything touching the part, then everything touching those...
		var group := [start]
		group_of[start] = groups.size()
		var i := 0
		while i < group.size():
			var a: int = group[i]
			i += 1
			for b in placed.size():
				if group_of[b] == -1 and (_boxes_meet(boxes[a], boxes[b]) or mounted_on(placed[a], placed[b]) or mounted_on(placed[b], placed[a])):
					group_of[b] = groups.size()
					group.append(b)
		groups.append(group)
	var best := []
	var best_has_seat := false
	for group in groups:
		var has_seat := false
		for i in group:
			if get_part(placed[i].part).has("seat"):
				has_seat = true
		# A seat beats no seat; then bigger beats smaller. On a tie, the first group wins.
		if (has_seat and not best_has_seat) or (has_seat == best_has_seat and group.size() > best.size()):
			best = group
			best_has_seat = has_seat
	var out := {}
	for i in best:
		out[i] = true
	return out


static func _boxes_meet(a: Array, b: Array) -> bool:
	for box_a in a:
		for box_b in b:
			if boxes_touch(box_a, box_b):
				return true
	return false


## Which thin parts share a cell with a full part (a plate under a block), so
## their look can be tucked inside it (PartVisuals.TUCKED_SCALE). Returns {index: true}.
static func tucked_thin_parts(placed: Array) -> Dictionary:
	var full := {}
	for p in placed:
		var def := get_part(p.part)
		if not is_thin(def) and not is_mounted(p):
			for c in cells(def, p.cell, p.rot):
				full[c] = true
	var out := {}
	for i in placed.size():
		var def := get_part(placed[i].part)
		if is_thin(def):
			for c in cells(def, placed[i].cell, placed[i].rot):
				if full.has(c):
					out[i] = true
	return out


## A blueprint entry ({"part", "pos": [x, y, z], "rot"}) as a placed part.
static func placed_from_entry(entry: Dictionary) -> Dictionary:
	var p: Array = entry.get("pos", [0, 0, 0])
	var placed := {"part": entry.get("part", "block"), "cell": Vector3i(int(p[0]), int(p[1]), int(p[2])), "rot": int(entry.get("rot", 0))}
	if str(entry.get("mount", "")) != "":
		placed["mount"] = str(entry.mount) # on that body's mount (pos = the body's cell)
	return placed


# --- mounts ------------------------------------------------------------------
# Some places a part belongs aren't on the grid: the middle of a helicopter's
# roof is where four cells meet, and a submarine's tail is between two. A body
# part lists "mounts" in parts.json: fixed attach points, each with a name, where
# it is ("at", in metres, in the body's model: centred on its footprint, bottom
# at 0), which way the part on it is turned ("rot", like any part) and which
# parts fit ("accepts"). A part on a mount is saved as
#   {"part": "ducted_screw", "pos": <the body's own cell>, "mount": "screw"}
# It takes no grid cell, it's joined to its body by the mount (not by touching),
# and its position comes from the body. Later, a mount can become a joint (a
# hinge or a spring), which is how suspension could work.

## Slot side numbers from here up are mounts (0-6 are the cell and its faces).
const MOUNT_SIDE := 10


static func is_mounted(placed: Dictionary) -> bool:
	return str(placed.get("mount", "")) != ""


## A part that only goes on a mount ("mount_only": true), like the Ducted Screw.
static func mount_only(def: Dictionary) -> bool:
	return def.get("mount_only", false)


## A body part's mounts: [{name, at (Vector3, metres in the model), rot, accepts}].
static func mounts(def: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m in def.get("mounts", []):
		var at: Array = m.get("at", [0, 0, 0])
		out.append({"name": str(m.get("name", "")), "at": Vector3(at[0], at[1], at[2]), "rot": int(m.get("rot", 0)), "accepts": m.get("accepts", [])})
	return out


## The mount called `name` on this part, with its number ("index"), or {}.
static func get_mount(def: Dictionary, name: String) -> Dictionary:
	var list := mounts(def)
	for i in list.size():
		if list[i].name == name:
			list[i]["index"] = i
			return list[i]
	return {}


## True if this part can go on this mount.
static func mount_fits(mount: Dictionary, part_id: String) -> bool:
	return part_id in mount.get("accepts", [])


## Wheels sit in the middle of every reserved cell, with their axle along X.
## Unlike body models (built from a floor at y=0), wheel models use axle y=0.
static func wheel_origin(def: Dictionary) -> Vector3:
	return (Vector3(footprint(def)) - Vector3.ONE) / 2.0


## Where a body part's model sits, from the middle of the part's own cell: the
## model is centred on the footprint with its bottom at 0 (see PartVisuals).
static func model_origin(def: Dictionary) -> Vector3:
	var f := Vector3(footprint(def))
	return Vector3((f.x - 1.0) / 2.0, -0.5, (f.z - 1.0) / 2.0)


## Where a part on this body's mount goes, on the grid (cell middles at whole
## numbers): its position and its turn.
static func mount_transform(body: Dictionary, mount_name: String) -> Transform3D:
	var def := get_part(body.part)
	var m := get_mount(def, mount_name)
	var b := rot_basis(body.rot)
	if m.is_empty():
		return Transform3D(b, Vector3(body.cell))
	return Transform3D(b * rot_basis(m.rot), Vector3(body.cell) + b * (model_origin(def) + m.at))


## True if `part` sits on one of `body`'s mounts (same cell, and the body has it).
static func mounted_on(part: Dictionary, body: Dictionary) -> bool:
	if not is_mounted(part) or is_mounted(body) or part.cell != body.cell:
		return false
	return not get_mount(get_part(body.part), part.mount).is_empty()


static func load_blueprint(path: String) -> Dictionary:
	var bp := load_json(path)
	for entry in bp.get("parts", []):
		if entry is Dictionary and RENAMED_PARTS.has(entry.get("part", "")):
			entry.part = RENAMED_PARTS[entry.part]
	return bp


static func load_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Could not read %s" % path)
		return {}
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("%s is not valid JSON (check for a missing comma or bracket)" % path)
		return {}
	return data


## Starter blueprints that ship with the game, then the player's saved ones.
static func blueprint_paths() -> Array[String]:
	var out := _json_files(STARTER_DIR)
	out.append_array(_json_files(SAVE_DIR))
	return out


## Where a vehicle with this name is saved (one file per name, so the name is the slot).
static func save_path(vehicle_name: String) -> String:
	var file_name: String = vehicle_name.strip_edges().validate_filename()
	if file_name.is_empty():
		file_name = "vehicle"
	return SAVE_DIR.path_join(file_name + ".json")


static func save_blueprint(bp: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var path := save_path(str(bp.get("name", "vehicle")))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("Could not save %s" % path)
		return ""
	f.store_string(JSON.stringify(bp, "  "))
	return path


## Delete a saved vehicle. Only the player's own saves: starters can't be deleted.
## True if the file is gone.
static func delete_blueprint(path: String) -> bool:
	if not path.begins_with(SAVE_DIR + "/") or not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(path) == OK


static func _json_files(dir: String) -> Array[String]:
	var out: Array[String] = []
	if not DirAccess.dir_exists_absolute(dir):
		return out
	var names := Array(DirAccess.get_files_at(dir))
	names.sort()
	for n in names:
		if n.ends_with(".json"):
			out.append(dir.path_join(n))
	return out
