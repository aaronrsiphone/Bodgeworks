class_name PartCatalog
## Loads the part catalog (data/parts.json) and blueprints (data/blueprints/*.json).
## New parts come from editing the JSON, not from writing code.

const PARTS_PATH := "res://data/parts.json"
const STARTER_DIR := "res://data/blueprints"
const SAVE_DIR := "user://blueprints"

## Behaviours that do something when you press an accessory button (1/2/3).
## A new one needs an entry here plus an _activate_<name>() function in vehicle.gd.
const BUTTON_BEHAVIOURS := ["spring"]
## Behaviours that can be wired to a button and then run only WHILE it's held
## (full power), instead of with W/S. E.g. wire a drone's lift propellers to
## button 1: hold 1 to fly up, and W/S/A/D tilt them to fly around.
const HOLD_BEHAVIOURS := ["thrust", "wheel"]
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
	return needs_button(def) or HOLD_BEHAVIOURS.any(func(b): return def.has(b))


## True if this part does nothing until it's wired to a button (like a spring).
static func needs_button(def: Dictionary) -> bool:
	return BUTTON_BEHAVIOURS.any(func(b): return def.has(b))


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
## can be one box ({"size": ..., "offset": ...}) or a list of them.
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
		out.append({"size": Vector3(s[0], s[1], s[2]), "offset": Vector3(o[0], o[1], o[2])})
	if out.is_empty():
		out.append({"size": Vector3.ONE, "offset": Vector3.ZERO})
	return out


## Parts that were renamed. Old saved vehicles still load: their old names are
## swapped for the new ones. (The Fuel Tank became the Battery.)
const RENAMED_PARTS := {"fuel_tank": "battery"}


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


static func save_blueprint(bp: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var file_name: String = str(bp.get("name", "vehicle")).strip_edges().validate_filename()
	if file_name.is_empty():
		file_name = "vehicle"
	var path := SAVE_DIR.path_join(file_name + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("Could not save %s" % path)
		return ""
	f.store_string(JSON.stringify(bp, "  "))
	return path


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
