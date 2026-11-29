extends Node3D
## The town on the island: roads, houses, the Garage workshop, beach huts, harbour
## sheds, the lighthouse, the farm barn, street lamps and trees. Everything comes
## from data/town.json, so you can move a house or add a road without code.
##
## It's all simple shapes (boxes, roofs, cylinders, low-poly balls), coloured by
## vertex and baked into ONE mesh, so the whole town is a single draw call. The
## glowing bits (lamp bulbs, the lighthouse light) are a second mesh. Buildings and
## tree trunks get colliders on layer 1 "world"; lamps and roads don't (roads are
## painted on the ground, and you drive on the ground under them).
##
## Needs the Terrain node (world/terrain.gd) to be ready first, for ground heights:
## put Town AFTER Terrain in the scene. No class_name (see CLAUDE.md).

const LAYER_WORLD := 1
const ROAD_STEP := 2.5 # metres between road points (the ground's own spacing)
const ROAD_LIFT := 0.14 # roads float this far above the ground, so it doesn't poke through
const DARK := Color("#2c3038")
const WINDOW := Color("#bfe6ff")
const TRUNK := Color("#7a5534")
const LEAVES := [Color("#4f9a3c"), Color("#3f8a35"), Color("#6bb04a"), Color("#5aa843")]
const PINE := Color("#2f6e3a")
const PALM_TRUNK := Color("#a5845a")
const PALM_LEAF := Color("#43a046")

@export_file("*.json") var settings_path := "res://data/town.json"
@export var terrain_path: NodePath = ^"../Terrain"

var settings := {}
var terrain: Node
var _st: SurfaceTool # everything that doesn't glow
var _glow: SurfaceTool # lamp bulbs and the lighthouse light
var _body: StaticBody3D
var _road_lines: Array[PackedVector2Array] = [] # road centre lines, to keep trees off them
var _road_boxes: Array[Rect2] = [] # ...and a box round each, to skip far-away roads quickly
var _keep_clear: Array = [] # [centre Vector2, radius] round each building, to keep trees off them
var _counts := {"buildings": 0, "lamps": 0, "trees": 0, "palms": 0}


func _ready() -> void:
	settings = PartCatalog.load_json(settings_path)
	terrain = get_node_or_null(terrain_path)
	if settings.is_empty() or terrain == null or terrain.size == 0:
		push_error("Town needs data/town.json and a built Terrain node before it")
		return
	var started := Time.get_ticks_msec()
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_glow = SurfaceTool.new()
	_glow.begin(Mesh.PRIMITIVE_TRIANGLES)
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
	_trees()
	var triangles := _finish()
	print("town: %d buildings, %d roads, %d lamps, %d trees, %d palms, %dk triangles, built in %d ms" % [
		_counts.buildings, _road_lines.size(), _counts.lamps, _counts.trees, _counts.palms, triangles / 1000, Time.get_ticks_msec() - started])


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

	var half := float(settings.get("road_width", 8.0)) / 2.0
	var color := Color(settings.get("road_color", "#55585e"))
	var paint := Color(settings.get("line_color", "#f4ecd2"))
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
		_quad(_st, pts3[0], pts3[1], pts3[2], pts3[3], Vector3.UP, color)
		if k % 3 == 0: # a dashed line down the middle
			var d := 0.18
			var m := [a + sides[k] * d, b + sides[k + 1] * d, b - sides[k + 1] * d, a - sides[k] * d]
			var m3 := []
			for p: Vector2 in m:
				m3.append(Vector3(p.x, _ground(p.x, p.y) + lift + 0.03, p.y))
			_quad(_st, m3[0], m3[1], m3[2], m3[3], Vector3.UP, paint)
	if road.get("lamps", true):
		var spacing := float(settings.get("lamp_spacing", 30.0))
		var walked := spacing / 2.0
		var side := 1.0
		for k in line.size() - 1:
			walked += line[k].distance_to(line[k + 1])
			if walked >= spacing:
				walked = 0.0
				_lamp(line[k] + sides[k] * side * (half + 1.2), -sides[k] * side)
				side = -side


## A street lamp: a post, an arm reaching over the road, and a glowing bulb.
func _lamp(at: Vector2, towards: Vector2) -> void:
	var y := _ground(at.x, at.y)
	var grey := Color("#4a4f57")
	_box(_st, Transform3D(Basis.IDENTITY, Vector3(at.x, y + 2.5, at.y)), Vector3(0.25, 5.0, 0.25), grey)
	var tip := at + towards * 1.2
	var mid := (at + tip) / 2.0
	var arm := Basis(Vector3.UP, atan2(-towards.x, -towards.y))
	_box(_st, Transform3D(arm, Vector3(mid.x, y + 5.0, mid.y)), Vector3(0.18, 0.18, 1.4), grey)
	_box(_glow, Transform3D(arm, Vector3(tip.x, y + 4.8, tip.y)), Vector3(0.55, 0.25, 0.55), Color("#ffe7a3"))
	_counts.lamps += 1


# --- buildings -----------------------------------------------------------------

func _building(b: Dictionary) -> void:
	var c := Vector2(b.center[0], b.center[1])
	var kind: String = b.get("type", "house")
	_counts.buildings += 1
	if kind == "tower":
		_tower(b, c)
		return
	var w := float(b.size[0])
	var d := float(b.size[1])
	var h := float(b.size[2])
	var yaw := deg_to_rad(float(b.get("yaw", 0.0)))
	if b.has("face"): # turn so the front door looks at that spot
		var f := Vector2(b.face[0], b.face[1]) - c
		yaw = atan2(-f.x, -f.y)
	var basis := Basis(Vector3.UP, yaw)
	# On a slope the floor is level with the highest corner, and the walls reach
	# down below the lowest one, so nothing floats or gets buried.
	var lo := INF
	var hi := -INF
	for corner in [Vector3(-w, 0, -d), Vector3(w, 0, -d), Vector3(w, 0, d), Vector3(-w, 0, d), Vector3.ZERO]:
		var p: Vector3 = basis * (corner / 2.0)
		var g := _ground(c.x + p.x, c.y + p.z)
		lo = minf(lo, g)
		hi = maxf(hi, g)
	var bottom := lo - 1.0
	var top := hi + h
	var wall := Color(b.get("wall", "#efe6d2"))
	var roof := Color(b.get("roof", "#d9432f"))
	var centre := Vector3(c.x, (bottom + top) / 2.0, c.y)
	var walls := Vector3(w, top - bottom, d)
	_box(_st, Transform3D(basis, centre), walls, wall)
	_collider(BoxShape3D.new(), walls, Transform3D(basis, centre))
	_keep_clear.append([c, Vector2(w, d).length() / 2.0])

	var at_floor := func(x: float, y: float, z: float) -> Vector3:
		return Vector3(c.x, hi, c.y) + basis * Vector3(x, y, z)
	var front := -d / 2.0 - 0.06 # just in front of the front wall (local -z)
	match kind:
		"house":
			_roof(Transform3D(basis, Vector3(c.x, top, c.y)), w + 1.0, d + 1.0, d * 0.45, roof)
			_box(_st, Transform3D(basis, at_floor.call(0.0, 1.3, front)), Vector3(1.6, 2.6, 0.12), roof.darkened(0.3))
			for x in [-w * 0.3, w * 0.3]: # windows either side of the door, and on the back
				_window(basis, at_floor.call(x, h * 0.55, front), Vector2(1.6, 1.3))
				_window(basis, at_floor.call(x, h * 0.55, -front), Vector2(1.6, 1.3))
			for side in [-1.0, 1.0]:
				_window(basis * Basis(Vector3.UP, PI / 2), at_floor.call(side * (w / 2.0 + 0.06), h * 0.55, 0), Vector2(1.6, 1.3))
		"workshop":
			_roof(Transform3D(basis, Vector3(c.x, top, c.y)), w + 1.0, d + 1.0, d * 0.25, roof)
			# A huge front door with a yellow-and-dark frame: this is where vehicles come out.
			_box(_st, Transform3D(basis, at_floor.call(0.0, h * 0.36, front - 0.02)), Vector3(w * 0.55 + 1.2, h * 0.72 + 0.6, 0.14), Color("#f2b233"))
			_box(_st, Transform3D(basis, at_floor.call(0.0, h * 0.33, front - 0.08)), Vector3(w * 0.55, h * 0.66, 0.14), DARK)
			var n := int(d / 6.0)
			for side in [-1.0, 1.0]:
				for k in n:
					var z := lerpf(-d / 2.0 + 3.0, d / 2.0 - 3.0, (k + 0.5) / n)
					_window(basis * Basis(Vector3.UP, PI / 2), at_floor.call(side * (w / 2.0 + 0.06), h * 0.7, z), Vector2(2.4, 1.8))
		"shed":
			_roof(Transform3D(basis, Vector3(c.x, top, c.y)), w + 0.8, d + 0.8, d * 0.18, roof)
			_box(_st, Transform3D(basis, at_floor.call(0.0, h * 0.32, front)), Vector3(w * 0.45, h * 0.64, 0.14), DARK)
		"shop":
			# Flat roof with a low wall round it, a big shop window and a striped awning.
			_box(_st, Transform3D(basis, Vector3(c.x, top + 0.5, c.y)), Vector3(w + 0.4, 1.0, d + 0.4), wall.darkened(0.15))
			_window(basis, at_floor.call(0.0, h * 0.38, front), Vector2(w * 0.62, h * 0.38))
			_box(_st, Transform3D(basis, at_floor.call(w * 0.38, 1.2, front)), Vector3(1.4, 2.4, 0.12), DARK)
			var stripes := 6
			for k in stripes:
				var x := lerpf(-w / 2.0, w / 2.0, (k + 0.5) / stripes)
				var awning := basis * Basis(Vector3.RIGHT, 0.45)
				_box(_st, Transform3D(awning, at_floor.call(x, h * 0.66, front - 0.9)), Vector3(w / stripes, 0.1, 2.0), roof if k % 2 == 0 else Color.WHITE)
		"hut":
			_box(_st, Transform3D(basis, Vector3(c.x, top + 0.2, c.y)), Vector3(w + 0.8, 0.4, d + 0.8), roof)
			_box(_st, Transform3D(basis, at_floor.call(0.0, 1.2, front)), Vector3(1.4, 2.4, 0.12), roof)


func _window(basis: Basis, at: Vector3, window_size: Vector2) -> void:
	# A white frame, and the glass a little thicker so it shows on whichever side faces out.
	_box(_st, Transform3D(basis, at), Vector3(window_size.x + 0.3, window_size.y + 0.3, 0.1), Color.WHITE)
	_box(_st, Transform3D(basis, at), Vector3(window_size.x, window_size.y, 0.18), WINDOW)


## A round building in stripes: a chimney, a silo, or a lighthouse (with "light").
func _tower(b: Dictionary, c: Vector2) -> void:
	var r := float(b.radius)
	var h := float(b.height)
	var colors: Array = b.get("colors", ["#f4f1e8"])
	var band := float(b.get("band", h))
	var lo := INF
	for k in 6:
		var p := c + Vector2.from_angle(TAU * k / 6.0) * r
		lo = minf(lo, _ground(p.x, p.y))
	var y := lo - 1.0
	var top := lo + h
	var stripe := 0
	while y < top - 0.01:
		var y1 := minf(y + band, top)
		_cylinder(_st, Vector3(c.x, y, c.y), r, y1 - y, Color(colors[stripe % colors.size()]), y1 >= top - 0.01)
		y = y1
		stripe += 1
	var shape := CylinderShape3D.new()
	shape.radius = r
	shape.height = top - (lo - 1.0)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(c.x, (top + lo - 1.0) / 2.0, c.y)
	_body.add_child(col)
	_keep_clear.append([c, r])
	if b.get("light", false):
		_cylinder(_glow, Vector3(c.x, top, c.y), r * 0.7, 2.6, Color("#fff2b0"), true)
		_cone(_st, Vector3(c.x, top + 2.6, c.y), r * 1.05, r * 0.9, Color(colors[colors.size() - 1]))
	elif colors.size() == 1: # a silo: a pointed lid
		_cone(_st, Vector3(c.x, top, c.y), r * 1.05, r * 0.7, Color(colors[0]).lightened(0.15))
	else: # a chimney: dark inside
		_cylinder(_st, Vector3(c.x, top - 0.2, c.y), r * 0.75, 0.25, DARK, false)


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


func _tree(p: Vector2, h: float, rng: RandomNumberGenerator) -> void:
	var tall := rng.randf_range(2.2, 3.4)
	var base := Vector3(p.x, h - 0.5, p.y)
	_box(_st, Transform3D(Basis.IDENTITY, base + Vector3(0, tall / 2.0, 0)), Vector3(0.6, tall, 0.6), TRUNK)
	var r := rng.randf_range(2.0, 3.0)
	var leaf: Color = LEAVES[rng.randi() % LEAVES.size()]
	_ball(_st, base + Vector3(0, tall + r * 0.6, 0), r, leaf)
	_ball(_st, base + Vector3(rng.randf_range(-0.8, 0.8), tall + r * 1.3, rng.randf_range(-0.8, 0.8)), r * 0.7, leaf.lightened(0.08))
	_trunk_collider(base, 0.4, tall + r)


func _pine(p: Vector2, h: float, rng: RandomNumberGenerator) -> void:
	var s := rng.randf_range(0.8, 1.3)
	var base := Vector3(p.x, h - 0.5, p.y)
	_box(_st, Transform3D(Basis.IDENTITY, base + Vector3(0, 1.0 * s, 0)), Vector3(0.5, 2.0 * s, 0.5), TRUNK)
	for k in 3:
		_cone(_st, base + Vector3(0, (1.6 + k * 1.7) * s, 0), (2.4 - k * 0.6) * s, 2.6 * s, PINE.lightened(k * 0.05))
	_trunk_collider(base, 0.35, 6.0 * s)


## A palm: a leaning trunk in a few pieces, and fronds drooping all round.
func _palm(p: Vector2, h: float, rng: RandomNumberGenerator) -> void:
	var a := rng.randf() * TAU
	var lean := Vector3(cos(a), 0, sin(a)) * 0.18 # which way it leans
	var at := Vector3(p.x, h - 0.3, p.y)
	for k in 5:
		var up := (Vector3.UP + lean * (k + 1) * 0.5).normalized()
		var basis := Basis(Quaternion(Vector3.UP, up))
		_box(_st, Transform3D(basis, at + up * 0.8), Vector3(0.45 - k * 0.04, 1.6, 0.45 - k * 0.04), PALM_TRUNK.darkened(k * 0.04))
		at += up * 1.55
	for k in 7:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 7.0 + rng.randf() * 0.3)
		var basis := Basis.looking_at(dir, Vector3.UP).rotated(dir.cross(Vector3.UP).normalized(), 0.35)
		_box(_st, Transform3D(basis, at + dir * 1.4 + Vector3(0, -0.3, 0)), Vector3(0.9, 0.08, 3.0), PALM_LEAF)
	_trunk_collider(Vector3(p.x, h - 0.3, p.y), 0.3, 7.5)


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

## Bakes the two meshes and adds them. Returns how many triangles the town has.
func _finish() -> int:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.9
	var town := MeshInstance3D.new()
	town.name = "TownMesh"
	town.mesh = _st.commit()
	town.material_override = mat
	add_child(town)
	var glow_mat := StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED # glows: no shadow side
	glow_mat.vertex_color_use_as_albedo = true
	glow_mat.vertex_color_is_srgb = true
	var lights := MeshInstance3D.new()
	lights.name = "Lights"
	lights.mesh = _glow.commit()
	lights.material_override = glow_mat
	lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lights)
	return (town.mesh.surface_get_array_len(0) + lights.mesh.surface_get_array_len(0)) / 3


## One flat-shaded triangle. Godot draws a triangle's front when its corners go
## clockwise as you look at it, so this swaps two corners if needed to face `out`.
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3, color: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	if n.dot(out) > 0.0:
		var t := b
		b = c
		c = t
		n = -n
	var normal := -n.normalized()
	for v in [a, b, c]:
		st.set_color(color)
		st.set_normal(normal)
		st.add_vertex(v)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, color: Color) -> void:
	_tri(st, a, b, c, out, color)
	_tri(st, a, c, d, out, color)


## A box centred on xf.origin, turned by xf.basis.
func _box(st: SurfaceTool, xf: Transform3D, box_size: Vector3, color: Color) -> void:
	var h := box_size / 2.0
	var p := func(x: float, y: float, z: float) -> Vector3: return xf * Vector3(x * h.x, y * h.y, z * h.z)
	for axis in 3:
		for s in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = s
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = 1.0
			var c := n
			var corners := [c - u - v, c + u - v, c + u + v, c - u + v]
			var w := []
			for q: Vector3 in corners:
				w.append(p.call(q.x, q.y, q.z))
			# Shading: tops a bit lighter, undersides darker, like sunlight from above.
			var shade := color.lightened(0.06) if axis == 1 and s > 0 else (color.darkened(0.25) if axis == 1 else color)
			_quad(st, w[0], w[1], w[2], w[3], xf.basis * n, shade)


## A pitched roof: its bottom is w x d at xf.origin, its ridge runs along x, rise high.
func _roof(xf: Transform3D, w: float, d: float, rise: float, color: Color) -> void:
	var a := xf * Vector3(-w / 2, 0, -d / 2)
	var b := xf * Vector3(w / 2, 0, -d / 2)
	var c := xf * Vector3(w / 2, 0, d / 2)
	var e := xf * Vector3(-w / 2, 0, d / 2)
	var r1 := xf * Vector3(-w / 2, rise, 0)
	var r2 := xf * Vector3(w / 2, rise, 0)
	var up := xf.basis.y
	_quad(_st, a, b, r2, r1, up - xf.basis.z, color)
	_quad(_st, e, c, r2, r1, up + xf.basis.z, color.darkened(0.12))
	_tri(_st, a, e, r1, -xf.basis.x, color.darkened(0.2))
	_tri(_st, b, c, r2, xf.basis.x, color.darkened(0.2))
	_quad(_st, a, b, c, e, -up, color.darkened(0.4))


func _cylinder(st: SurfaceTool, bottom: Vector3, r: float, h: float, color: Color, caps: bool) -> void:
	var segs := 14
	for k in segs:
		var a0 := TAU * k / segs
		var a1 := TAU * (k + 1) / segs
		var p0 := Vector3(cos(a0), 0, sin(a0)) * r
		var p1 := Vector3(cos(a1), 0, sin(a1)) * r
		var out := (p0 + p1).normalized()
		_quad(st, bottom + p0, bottom + p1, bottom + p1 + Vector3(0, h, 0), bottom + p0 + Vector3(0, h, 0), out, color)
		if caps:
			_tri(st, bottom + Vector3(0, h, 0), bottom + p0 + Vector3(0, h, 0), bottom + p1 + Vector3(0, h, 0), Vector3.UP, color.lightened(0.05))


func _cone(st: SurfaceTool, bottom: Vector3, r: float, h: float, color: Color) -> void:
	var segs := 10
	var tip := bottom + Vector3(0, h, 0)
	for k in segs:
		var p0 := bottom + Vector3(cos(TAU * k / segs), 0, sin(TAU * k / segs)) * r
		var p1 := bottom + Vector3(cos(TAU * (k + 1) / segs), 0, sin(TAU * (k + 1) / segs)) * r
		var out := ((p0 + p1) / 2.0 - bottom).normalized() + Vector3.UP * (r / h)
		_tri(st, p0, p1, tip, out, color)
		_tri(st, p0, p1, bottom, Vector3.DOWN, color.darkened(0.3))


## A low-poly ball (flat faces, for the chunky toy look).
func _ball(st: SurfaceTool, centre: Vector3, r: float, color: Color) -> void:
	var rings := 4
	var segs := 7
	for i in rings:
		var t0 := PI * i / rings
		var t1 := PI * (i + 1) / rings
		for k in segs:
			var a0 := TAU * k / segs
			var a1 := TAU * (k + 1) / segs
			var q := [_on_ball(t0, a0), _on_ball(t0, a1), _on_ball(t1, a1), _on_ball(t1, a0)]
			var out: Vector3 = (q[0] + q[1] + q[2] + q[3]).normalized()
			var shade := color.lightened(0.08) if out.y > 0.3 else (color.darkened(0.15) if out.y < -0.3 else color)
			_quad(st, centre + q[0] * r, centre + q[1] * r, centre + q[2] * r, centre + q[3] * r, out, shade)


func _on_ball(theta: float, phi: float) -> Vector3:
	return Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
