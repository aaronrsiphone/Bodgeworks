extends Node3D
## The town on the island: roads and dirt tracks, houses, the Garage workshop,
## beach huts, harbour sheds, the lighthouse, the Farm (barn, fields, fences,
## bridge), street lamps, trees, and the loose props lying about. Everything
## comes from data/town.json, so you can move a house or add a road without code.
##
## This file decides WHERE things go. What they look like comes from the kits:
## buildings from world/building_kit.gd (templates in data/buildings.json), trees,
## bushes and rocks from world/nature_kit.gd (data/nature.json). Everything is
## baked by one Baker (kit/baker.gd) into a few meshes (paint, metal, glow), so
## the whole town is a handful of draw calls. Buildings and tree trunks get
## colliders on layer 1 "world"; lamps, bushes, rocks and roads don't (roads are
## painted on the ground, and you drive on the ground under them).
##
## Needs the Terrain node (world/terrain.gd) to be ready first, for ground heights:
## put Town AFTER Terrain in the scene. No class_name (see CLAUDE.md).

const LAYER_WORLD := 1
const ROAD_STEP := 2.5 # metres between road points (the ground's own spacing)
const ROAD_LIFT := 0.14 # roads float this far above the ground, so it doesn't poke through
const LAMP_POST := Color("#3d4a4f")
const LAMP_LIGHT := Color("#ffe7a3")
const Baker := preload("res://kit/baker.gd")
const BuildingKit := preload("res://world/building_kit.gd")
const NatureKit := preload("res://world/nature_kit.gd")
const LooseProp := preload("res://world/loose_prop.gd")
const PropKit := preload("res://world/prop_kit.gd")
const Charger := preload("res://world/charger.gd")
const LighthouseLamp := preload("res://world/lighthouse_lamp.gd")
const FENCE_POST_GAP := 3.0 # metres between fence posts
const FENCE_HEIGHT := 1.2

@export_file("*.json") var settings_path := "res://data/town.json"
@export var terrain_path: NodePath = ^"../Terrain"

var settings := {}
var terrain: Node
var _baker: Baker # every shape in the town goes in here...
var _detail: Baker # ...except little things (bushes, crops): no shadows, hidden far away
var _body: StaticBody3D
var _road_lines: Array[PackedVector2Array] = [] # road centre lines, to keep trees off them
var _road_boxes: Array[Rect2] = [] # ...and a box round each, to skip far-away roads quickly
var _keep_clear: Array = [] # [centre Vector2, radius] round each building, to keep trees off them
var _counts := {"buildings": 0, "lamps": 0, "trees": 0, "palms": 0, "bushes": 0, "rocks": 0, "props": 0, "fields": 0, "fence_posts": 0, "chargers": 0}
var _prop_ids := {} # kind -> how many of that kind so far (for their names)


func _ready() -> void:
	settings = PartCatalog.load_json(settings_path)
	terrain = get_node_or_null(terrain_path)
	if settings.is_empty() or terrain == null or terrain.size == 0:
		push_error("Town needs data/town.json and a built Terrain node before it")
		return
	var started := Time.get_ticks_msec()
	_baker = Baker.new()
	_baker.auto_metal = false # a grey roof is paint, not metal
	_baker.tile_size = float(settings.get("tile_size", 64.0))
	_detail = Baker.new()
	_detail.auto_metal = false
	_detail.tile_size = _baker.tile_size
	_body = StaticBody3D.new()
	_body.name = "Colliders"
	_body.collision_layer = LAYER_WORLD
	_body.collision_mask = 0
	add_child(_body)
	var i := 0
	for road in settings.get("roads", []):
		_road(road, i)
		i += 1
	for b in settings.get("buildings", []):
		_building(b)
	for f in settings.get("fields", []):
		_field(f)
	for f in settings.get("fences", []):
		var pts := PackedVector2Array()
		for q in f.points:
			pts.append(Vector2(q[0], q[1]))
		_fence(pts)
	for p in settings.get("props", []):
		_props(p)
	_trees()
	_undergrowth()
	var triangles := _finish()
	print("town: %d buildings, %d chargers, %d roads, %d fields, %d fence posts, %d lamps, %d trees, %d palms, %d bushes, %d rocks, %d loose props, %dk triangles, built in %d ms" % [
		_counts.buildings, _counts.chargers, _road_lines.size(), _counts.fields, _counts.fence_posts, _counts.lamps, _counts.trees, _counts.palms,
		_counts.bushes, _counts.rocks, _counts.props, triangles / 1000, Time.get_ticks_msec() - started])


func _ground(x: float, z: float) -> float:
	return terrain.height_at(x, z)


# --- roads and lamps ----------------------------------------------------------

func _road(road: Dictionary, index: int) -> void:
	var pts := PackedVector2Array()
	var closed := road.has("loop")
	if closed:
		var c := Vector2(road.loop.center[0], road.loop.center[1])
		var r := float(road.loop.radius)
		var n := maxi(12, int(TAU * r / ROAD_STEP))
		for k in n:
			pts.append(c + Vector2.from_angle(TAU * k / n) * r)
		pts.append(pts[0])
	else:
		for p in road.points:
			pts.append(Vector2(p[0], p[1]))
	# More points along each straight, so the road follows the bumps in the ground.
	var line := PackedVector2Array([pts[0]])
	for k in range(1, pts.size()):
		var steps := maxi(1, ceili(pts[k - 1].distance_to(pts[k]) / ROAD_STEP))
		for s in range(1, steps + 1):
			line.append(pts[k - 1].lerp(pts[k], float(s) / steps))
	_road_lines.append(line)
	var box := Rect2(line[0], Vector2.ZERO)
	for p in line:
		box = box.expand(p)
	_road_boxes.append(box)

	# A dirt track ("dirt": true) is narrower, brown, with wheel ruts instead of
	# painted lines, and no street lamps.
	var dirt: bool = road.get("dirt", false)
	var half := float(road.get("width", settings.get("dirt_width" if dirt else "road_width", 8.0))) / 2.0
	var color := Color(settings.get("dirt_color" if dirt else "road_color", "#55585e"))
	var paint := Color(settings.get("line_color", "#f4ecd2"))
	if dirt:
		paint = color.darkened(0.22) # the ruts
	var lift := ROAD_LIFT + 0.01 * index # each road a hair higher, so crossings don't flicker
	var sides := PackedVector2Array()
	for k in line.size():
		# The sideways direction here: the average of the stretches before and after.
		var before := line[k] - line[maxi(k - 1, 0)]
		var after := line[mini(k + 1, line.size() - 1)] - line[k]
		var along := (before.normalized() + after.normalized()).normalized()
		sides.append(Vector2(-along.y, along.x))
	for k in line.size() - 1:
		var a := line[k]
		var b := line[k + 1]
		var corners := [a + sides[k] * half, b + sides[k + 1] * half, b - sides[k + 1] * half, a - sides[k] * half]
		var pts3 := []
		for p: Vector2 in corners:
			pts3.append(Vector3(p.x, _ground(p.x, p.y) + lift, p.y))
		_baker.quad(pts3[0], pts3[1], pts3[2], pts3[3], Vector3.UP, color)
		var lines := [half - 0.45, -(half - 0.45)] # solid white lines along both edges
		if dirt:
			lines = [0.9, -0.9] # two ruts where the wheels go
		for edge: float in lines:
			var e := [a + sides[k] * (edge + 0.1), b + sides[k + 1] * (edge + 0.1), b + sides[k + 1] * (edge - 0.1), a + sides[k] * (edge - 0.1)]
			var e3 := []
			for p: Vector2 in e:
				e3.append(Vector3(p.x, _ground(p.x, p.y) + lift + 0.03, p.y))
			_baker.quad(e3[0], e3[1], e3[2], e3[3], Vector3.UP, paint)
		if k % 3 == 0 and not dirt: # a dashed line down the middle
			var d := 0.18
			var m := [a + sides[k] * d, b + sides[k + 1] * d, b - sides[k + 1] * d, a - sides[k] * d]
			var m3 := []
			for p: Vector2 in m:
				m3.append(Vector3(p.x, _ground(p.x, p.y) + lift + 0.03, p.y))
			_baker.quad(m3[0], m3[1], m3[2], m3[3], Vector3.UP, paint)
	if road.get("lamps", not dirt):
		var spacing := float(settings.get("lamp_spacing", 30.0))
		var walked := spacing / 2.0
		var side := 1.0
		for k in line.size() - 1:
			walked += line[k].distance_to(line[k + 1])
			if walked >= spacing:
				walked = 0.0
				_lamp(line[k] + sides[k] * side * (half + 1.2), -sides[k] * side)
				side = -side


## A street lamp: a tapering post on a base, an arm curving out over the road,
## and a lantern with a glowing light under it.
func _lamp(at: Vector2, towards: Vector2) -> void:
	var y := _ground(at.x, at.y)
	var foot := Vector3(at.x, y, at.y)
	var out := Vector3(towards.x, 0, towards.y)
	_baker.rbox(Vector3(0.55, 0.6, 0.55), LAMP_POST, foot + Vector3(0, 0.2, 0), 0.08, Basis.IDENTITY, 1)
	_baker.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.14, 0), Vector2(0.09, 5.0), Vector2(0, 5.0)]), LAMP_POST, foot, Vector3.UP, 8, "paint")
	var bend := [Vector3(0, 4.7, 0), Vector3(0, 5.1, 0) + out * 0.25, Vector3(0, 5.25, 0) + out * 0.7, Vector3(0, 5.25, 0) + out * 1.3]
	for k in 3:
		BuildingKit._bar(_baker, foot + bend[k], foot + bend[k + 1], 0.12, LAMP_POST)
	var head: Vector3 = foot + bend[3] + Vector3(0, -0.12, 0)
	_baker.rbox(Vector3(0.65, 0.28, 0.65), LAMP_POST.lightened(0.1), head, 0.08, Basis(Vector3.UP, atan2(-out.x, -out.z)), 1)
	_baker.box(Vector3(0.48, 0.12, 0.48), LAMP_LIGHT, head + Vector3(0, -0.18, 0), Basis(Vector3.UP, atan2(-out.x, -out.z)), "glow")
	_counts.lamps += 1


# --- buildings -----------------------------------------------------------------

## A building from the building kit (world/building_kit.gd): this only works out
## where it goes and how it sits on the ground; the kit snaps it together from
## its template in data/buildings.json and hands back its colliders.
func _building(spec: Dictionary) -> void:
	var p := BuildingKit.settings(spec)
	var c := Vector2(spec.center[0], spec.center[1])
	var fp := BuildingKit.footprint(p)
	var yaw := deg_to_rad(float(spec.get("yaw", 0.0)))
	if spec.has("face"): # turn so the front door looks at that spot
		var f := Vector2(spec.face[0], spec.face[1]) - c
		yaw = atan2(-f.x, -f.y)
	var basis := Basis(Vector3.UP, yaw)
	# On a slope the floor is level with the highest corner, and the walls reach
	# down below the lowest one, so nothing floats or gets buried.
	var lo := INF
	var hi := -INF
	for corner in [Vector3(-fp.x, 0, -fp.y), Vector3(fp.x, 0, -fp.y), Vector3(fp.x, 0, fp.y), Vector3(-fp.x, 0, fp.y), Vector3.ZERO]:
		var q: Vector3 = basis * (corner / 2.0)
		var g := _ground(c.x + q.x, c.y + q.z)
		lo = minf(lo, g)
		hi = maxf(hi, g)
	if spec.has("ground"): # standing on something that isn't the terrain (the quay)
		hi = float(spec.ground)
		lo = minf(lo, hi)
	var frame := Transform3D(basis, Vector3(c.x, hi, c.y))
	_baker.push(frame)
	var colliders := BuildingKit.build(_baker, p, hi - lo + 1.0)
	_baker.pop()
	for col: Dictionary in colliders:
		if col.get("loose", false): # a prop you can move, not part of the town
			_loose_prop(p, col, frame)
			continue
		var shape: Shape3D
		if col.has("cyl"):
			var cyl := CylinderShape3D.new()
			cyl.radius = col.cyl[0]
			cyl.height = col.cyl[1]
			shape = cyl
		else:
			var box := BoxShape3D.new()
			box.size = col.box
			shape = box
		var node := CollisionShape3D.new()
		node.shape = shape
		node.transform = frame * (col.xf as Transform3D)
		_body.add_child(node)
	if p.type == "charger": # a charging station: its pad charges whoever parks on it
		var ch := Charger.new()
		ch.setup(p, get_parent())
		ch.name = "Charger_%s" % spec.get("id", str(_counts.chargers))
		ch.transform = frame
		add_child(ch)
		_counts.chargers += 1
	if p.get("lit_by", "") != "": # a lighthouse whose lamp is out until a task is done
		var lamp := LighthouseLamp.new()
		lamp.task_id = p.lit_by
		lamp.radius = float(p.radius) * (1.0 - float(p.taper)) * 0.75
		lamp.position = frame * Vector3(0, float(p.height) + 1.65, 0)
		lamp.name = "Lamp_%s" % p.lit_by
		add_child(lamp)
	_keep_clear.append([c, fp.length() / 2.0])
	_counts.buildings += 1


## A loose container (or any prop the kit hands back as "loose"): its own body
## on the props layer, so vehicles, winches and springs can move it.
func _loose_prop(p: Dictionary, col: Dictionary, frame: Transform3D) -> void:
	var prop := LooseProp.new()
	prop.name = "Container%d" % _counts.props
	var size: Vector3 = col.box
	prop.setup(size, float(p.mass), float(p.buoyancy), float(p.friction), BuildingKit.container_look(size, col.color))
	prop.add_to_group("container")
	prop.transform = frame * (col.xf as Transform3D)
	add_child(prop)
	_counts.props += 1


# --- the Farm: fields, fences, props --------------------------------------------------

## A field of crops: soil, rows of wheat, cabbages or corn (nature.json "crops"),
## and a fence round it with a gate in the middle of one side. Rows run front to
## back; "gate" is the side the gap is on (front, back, left or right).
func _field(f: Dictionary) -> void:
	var c := Vector2(f.center[0], f.center[1])
	var size := Vector2(f.size[0], f.size[1])
	var yaw := deg_to_rad(float(f.get("yaw", 0.0)))
	var crops: Dictionary = NatureKit.data().crops
	var kind: String = f.get("crop", "wheat")
	var soil := Color(crops.get("soil", "#7a5a3a"))
	var at := func(local: Vector2) -> Vector2: return c + local.rotated(-yaw)
	# Soil: a draped grid of squares, a little above the grass.
	var step := 2.5
	var nx := ceili(size.x / step)
	var nz := ceili(size.y / step)
	for i in nx:
		for j in nz:
			var q := []
			for corner: Vector2 in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
				var p: Vector2 = at.call(Vector2(corner.x * size.x / nx - size.x / 2.0, corner.y * size.y / nz - size.y / 2.0))
				q.append(Vector3(p.x, _ground(p.x, p.y) + 0.08, p.y))
			_baker.quad(q[0], q[1], q[2], q[3], Vector3.UP, soil if (i + j) % 2 == 0 else soil.darkened(0.05))
	# Crops in rows.
	var cfg: Dictionary = crops.get(kind, crops.wheat)
	var row_gap := float(f.get("row_gap", 2.5))
	var gap := float(cfg.get("gap", 1.4))
	var x := -size.x / 2.0 + row_gap / 2.0
	while x < size.x / 2.0:
		var z := -size.y / 2.0 + gap / 2.0
		while z < size.y / 2.0:
			var p: Vector2 = at.call(Vector2(x, z))
			NatureKit.crop(_detail, Vector3(p.x, _ground(p.x, p.y) + 0.05, p.y), kind, hash(p))
			z += gap
		x += row_gap
	# The fence, a metre outside the soil, open at the gate.
	var m := size / 2.0 + Vector2.ONE
	var gate: String = f.get("gate", "front")
	var corners := [Vector2(-m.x, -m.y), Vector2(m.x, -m.y), Vector2(m.x, m.y), Vector2(-m.x, m.y)]
	var sides := {"front": 0, "right": 1, "back": 2, "left": 3}
	var open: int = sides.get(gate, 0)
	var half_gate := float(f.get("gate_width", 7.0)) / 2.0
	# From the gate's far post, round the other three sides, back to its near post.
	var g0: Vector2 = corners[open]
	var g1: Vector2 = corners[(open + 1) % 4]
	var dir := (g1 - g0).normalized()
	var line := PackedVector2Array([at.call((g0 + g1) / 2.0 + dir * half_gate)])
	for k in range(1, 5):
		line.append(at.call(corners[(open + k) % 4]))
	line.append(at.call((g0 + g1) / 2.0 - dir * half_gate))
	_fence(line)
	_keep_clear.append([c, m.length()])
	_counts.fields += 1


## A wooden fence along a line of points (x, z): posts every FENCE_POST_GAP
## metres, two rails, following the ground. Each stretch between posts gets a
## collider on layer "world", so it's solid.
func _fence(points: PackedVector2Array) -> void:
	var wood := Color(settings.get("fence_color", "#efe6d2"))
	var posts := PackedVector2Array([points[0]])
	for k in range(1, points.size()):
		var steps := maxi(1, ceili(points[k - 1].distance_to(points[k]) / FENCE_POST_GAP))
		for s in range(1, steps + 1):
			posts.append(points[k - 1].lerp(points[k], float(s) / steps))
	var tops := []
	for p in posts:
		var foot := Vector3(p.x, _ground(p.x, p.y), p.y)
		_baker.rbox(Vector3(0.18, FENCE_HEIGHT + 0.4, 0.18), wood.darkened(0.1), foot + Vector3(0, FENCE_HEIGHT / 2.0 - 0.1, 0), 0.04, Basis.IDENTITY, 1)
		tops.append(foot)
		_counts.fence_posts += 1
	for k in posts.size() - 1:
		var a: Vector3 = tops[k]
		var b: Vector3 = tops[k + 1]
		for y: float in [0.45, 0.95]:
			BuildingKit._bar(_baker, a + Vector3(0, y, 0), b + Vector3(0, y, 0), 0.12, wood)
		var mid := (a + b) / 2.0 + Vector3(0, FENCE_HEIGHT / 2.0, 0)
		var along := (b - a).normalized()
		var side := Vector3.UP.cross(along).normalized()
		var box := BoxShape3D.new()
		_collider(box, Vector3(0.25, FENCE_HEIGHT, a.distance_to(b)), Transform3D(Basis(side, along.cross(side), along), mid))
		_keep_clear.append([Vector2(mid.x, mid.z), FENCE_POST_GAP])


## Loose props from town.json "props": {type (a kind in data/props.json), at
## [x, z], yaw, count (in a row along their own x), gap (metres between)}. Each
## gets a name the world save can use: hay_bale_0, hay_bale_1, ...
func _props(spec: Dictionary) -> void:
	var kind: String = spec.type
	var d := PropKit.def(kind)
	if d.is_empty():
		push_error("town.json: unknown prop '%s'" % kind)
		return
	var size := PropKit.size_of(d)
	var basis := Basis(Vector3.UP, deg_to_rad(float(spec.get("yaw", 0.0))))
	var count := int(spec.get("count", 1))
	var gap := float(spec.get("gap", 0.6))
	var stack := int(spec.get("stack", 1)) # how many high
	for i in count:
		var off := basis.x * (i - (count - 1) / 2.0) * (size.x + gap)
		var x: float = spec.at[0] + off.x
		var z: float = spec.at[1] + off.z
		for j in stack:
			var prop := PropKit.spawn(kind)
			var n: int = _prop_ids.get(kind, 0)
			_prop_ids[kind] = n + 1
			prop.name = "%s_%d" % [kind, n]
			prop.transform = Transform3D(basis, Vector3(x, _ground(x, z) + size.y * (j + 0.5) + 0.05 + j * 0.02, z))
			add_child(prop)
			_counts.props += 1
		_keep_clear.append([Vector2(x, z), size.length()])


# --- trees ----------------------------------------------------------------------

func _trees() -> void:
	var cfg: Dictionary = settings.get("trees", {})
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cfg.get("seed", 1))
	var half: float = terrain.width() / 2.0 * 0.95
	var want := int(cfg.get("count", 300))
	var tries := 0
	while _counts.trees < want and tries < want * 30:
		tries += 1
		var p := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		var h := _ground(p.x, p.y)
		if h < 2.0 or h > 60.0 or _slope(p) > 0.45 or not _clear(p, h, 6.0):
			continue
		if h > 30.0 or rng.randf() < 0.15:
			_pine(p, h, rng)
		else:
			_tree(p, h, rng)
		_counts.trees += 1
	want = int(cfg.get("palms", 0))
	tries = 0
	while _counts.palms < want and tries < want * 200:
		tries += 1
		var p := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		var h := _ground(p.x, p.y)
		if h < 0.8 or h > 3.5 or _slope(p) > 0.25 or not _clear(p, h, 4.0):
			continue
		_palm(p, h, rng)
		_counts.palms += 1


## Rise over run of the ground here (0 = flat).
func _slope(p: Vector2) -> float:
	var dx := _ground(p.x + 2.0, p.y) - _ground(p.x - 2.0, p.y)
	var dz := _ground(p.x, p.y + 2.0) - _ground(p.x, p.y - 2.0)
	return Vector2(dx, dz).length() / 4.0


## Is this spot free for a tree: off the roads, away from buildings, out of the
## rivers and ponds, out of the places listed in "no_trees", and not in the
## way of the start (the drive south from Spawn to the beach)?
func _clear(p: Vector2, h: float, gap: float) -> bool:
	if p.x > -96.0 and p.x < -64.0 and p.y > 20.0 and p.y < 240.0:
		return false
	var reach := float(settings.get("road_width", 8.0)) / 2.0 + gap
	for i in _road_lines.size():
		if not _road_boxes[i].grow(reach).has_point(p):
			continue
		var line := _road_lines[i]
		for k in line.size() - 1:
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[k], line[k + 1])) < reach:
				return false
	for spot in _keep_clear:
		if p.distance_to(spot[0]) < spot[1] + gap:
			return false
	for zone in settings.get("no_trees", []):
		var d := p - Vector2(zone.center[0], zone.center[1])
		if Vector2(d.x / float(zone.radius[0]), d.y / float(zone.radius[1])).length_squared() < 1.0:
			return false
	for water in get_tree().get_nodes_in_group("water"):
		if water.depth_at(Vector3(p.x, h - 2.0, p.y)) > -INF and water.name != "Sea":
			return false
	return true


## The random numbers drawn here are the same as before the nature kit, so
## every tree stands where it always did (the island tests drive past them).
## The kit's own seed (from where the tree stands) picks its shape.
func _tree(p: Vector2, h: float, rng: RandomNumberGenerator) -> void:
	var tall := rng.randf_range(2.2, 3.4)
	var base := Vector3(p.x, h - 0.5, p.y)
	var r := rng.randf_range(2.0, 3.0)
	var shade := rng.randi()
	rng.randf_range(-0.8, 0.8)
	rng.randf_range(-0.8, 0.8)
	NatureKit.tree(_baker, base, tall, r, shade, hash(p))
	_trunk_collider(base, 0.4, tall + r)


func _pine(p: Vector2, h: float, rng: RandomNumberGenerator) -> void:
	var s := rng.randf_range(0.8, 1.3)
	var base := Vector3(p.x, h - 0.5, p.y)
	NatureKit.pine(_baker, base, s, hash(p))
	_trunk_collider(base, 0.35, 6.0 * s)


func _palm(p: Vector2, h: float, rng: RandomNumberGenerator) -> void:
	var a := rng.randf() * TAU
	for k in 7:
		rng.randf()
	var lean := Vector3(cos(a), 0, sin(a)) * 0.18 # which way it leans
	NatureKit.palm(_baker, Vector3(p.x, h - 0.3, p.y), lean, hash(p))
	_trunk_collider(Vector3(p.x, h - 0.3, p.y), 0.3, 7.5)


## Bushes on the grass and rocks on the cliffs: looks only, no colliders. They
## use their own random numbers, so they don't move the trees.
func _undergrowth() -> void:
	var cfg := NatureKit.data()
	var half: float = terrain.width() / 2.0 * 0.95
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cfg.bush.seed)
	var want := int(cfg.bush.count)
	var tries := 0
	while _counts.bushes < want and tries < want * 30:
		tries += 1
		var p := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		var h := _ground(p.x, p.y)
		if h < 1.5 or h > 55.0 or _slope(p) > 0.5 or not _clear(p, h, 2.5):
			continue
		NatureKit.bush(_detail, Vector3(p.x, h - 0.15, p.y), rng.randf_range(cfg.bush.size[0], cfg.bush.size[1]), hash(p))
		_counts.bushes += 1
	rng.seed = int(cfg.rock.seed)
	want = int(cfg.rock.count)
	tries = 0
	while _counts.rocks < want and tries < want * 60:
		tries += 1
		var p := Vector2(rng.randf_range(-half, half), rng.randf_range(-half, half))
		var h := _ground(p.x, p.y)
		if h < 1.0 or _slope(p) < 0.55 or not _clear(p, h, 3.0):
			continue
		var size := rng.randf_range(cfg.rock.size[0], cfg.rock.size[1])
		NatureKit.rock(_baker, Vector3(p.x, h - size * 0.4, p.y), size, hash(p))
		_counts.rocks += 1


func _trunk_collider(base: Vector3, r: float, h: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = r
	shape.height = h
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = base + Vector3(0, h / 2.0, 0)
	_body.add_child(col)


func _collider(shape: BoxShape3D, box_size: Vector3, xf: Transform3D) -> void:
	shape.size = box_size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.transform = xf
	_body.add_child(col)


# --- baking it into meshes ------------------------------------------------------

## Bakes the meshes and adds them. Returns how many triangles the town has.
## Both Bakers cut the town into tiles (see Baker.tile_size), so the graphics
## card only draws the tiles in view. The little things cast no shadow (a bush's
## shadow is tiny but costs as much to draw as the bush) and vanish past
## detail_distance, where you couldn't see them anyway.
func _finish() -> int:
	_baker.build(self)
	var details := Node3D.new()
	details.name = "Details"
	add_child(details)
	_detail.build(details, false, float(settings.get("detail_distance", 160.0)))
	return _baker.triangles + _detail.triangles
