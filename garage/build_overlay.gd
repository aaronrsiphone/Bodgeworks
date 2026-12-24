extends Node3D
## Garage helpers drawn over the build, so you can SEE why the vehicle will
## behave the way it does before you drive it:
##   - a red ball at the centre of mass (where its weight is), with a line down to
##     the floor and a red ring where it lands
##   - an orange arrow on every propeller: the way it pushes, longer = stronger
##   - an outline round the part the mouse is over: the part a right click removes
##   - glowing sockets on free mounts, while a part that goes on a mount is picked
## Also works out whether the vehicle is tippy: weight up high, or wheels too
## close together for how high it is.
##
## The centre of mass comes from the same AssemblyCompiler the vehicle uses, so the
## ball sits exactly where the physics will put it.
## Used by garage.gd; no class_name (see the gotcha in CLAUDE.md).

const VehicleGraph := preload("res://vehicle/vehicle_graph.gd")
const AssemblyCompiler := preload("res://vehicle/assembly_compiler.gd")

const COM_COLOR := Color("#ff3b30")
const ARROW_COLOR := Color("#ff9a3c")
const OUTLINE_COLOR := Color("#ff5a4f")
const OUTLINE_EDGE := Color("#2c3038")
const SOCKET_COLOR := Color("#5fd3ff") # a free mount you can put the picked part on
## The arrow for the strongest propeller is this long (m); weaker ones are shorter.
const ARROW_LONGEST := 1.6
## A propeller this strong (N) gets the longest arrow.
const ARROW_FULL_FORCE := 1800.0
## Tippy when the wheels stick out to the side less than this many times how high
## the weight is above the ground (it rolls over in turns). The Buggy is about 2.
const TIPPY_SIDE := 0.8
## ...or stick out in front or behind less than this many times its height (it tips
## onto its nose or its back). The Crane, nose-heavy, is about 0.44: it can tip
## forwards when lifting. The Forklift is about 0.64.
const TIPPY_ENDS := 0.5

var floor_y := -0.5 # where the floor is (garage.gd's FLOOR_Y)

## What update_build() found, for the status pictures and tests:
##   has_mass  false for an empty build
##   com       the centre of mass, in the build's own coordinates (cell middles at whole numbers)
##   mass      kg
##   tippy     true if it would tip over easily
##   arrows    how many thrust arrows are showing
var info := {"has_mass": false, "com": Vector3.ZERO, "mass": 0.0, "tippy": false, "arrows": 0}

var _com: Node3D # the ball, the line and the ring
var _drop_line: MeshInstance3D
var _ring: MeshInstance3D
var _arrows: Node3D
var _outline: Node3D
var _outlined: Array = []
var _sockets: Node3D
var _socket_spots: Array = [] # the Transform3Ds showing now


func _ready() -> void:
	_com = Node3D.new()
	_com.name = "CentreOfMass"
	add_child(_com)
	# Drawn on top of everything (no depth test): the centre of mass is usually
	# inside a part, and the whole point is to see it.
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	ball.mesh = sphere
	var ball_mat := _paint(COM_COLOR, true, 1.0)
	ball_mat.render_priority = 12 # over its own dark rim
	ball.material_override = ball_mat
	_com.add_child(ball)
	var edge := MeshInstance3D.new() # a dark rim so it shows on red parts too
	var big := SphereMesh.new()
	big.radius = 0.21
	big.height = 0.42
	edge.mesh = big
	var edge_mat := _paint(OUTLINE_EDGE, true, 0.9)
	edge_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	edge.material_override = edge_mat
	_com.add_child(edge)
	_drop_line = MeshInstance3D.new()
	var stick := CylinderMesh.new()
	stick.top_radius = 0.04
	stick.bottom_radius = 0.04
	stick.height = 1.0
	_drop_line.mesh = stick
	_drop_line.material_override = _paint(COM_COLOR, true, 0.75)
	_com.add_child(_drop_line)
	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.18
	torus.outer_radius = 0.26
	_ring.mesh = torus
	_ring.material_override = _paint(COM_COLOR, true, 0.8)
	_com.add_child(_ring)
	_com.visible = false

	_arrows = Node3D.new()
	_arrows.name = "ThrustArrows"
	add_child(_arrows)
	_outline = Node3D.new()
	_outline.name = "HoverOutline"
	add_child(_outline)
	_sockets = Node3D.new()
	_sockets.name = "Sockets"
	add_child(_sockets)


## Work everything out again for this build. `parts` are the garage's placed parts
## ({"part", "cell", "rot", ...}).
func update_build(parts: Array) -> void:
	var entries := []
	for part in parts:
		var c: Vector3i = part.cell
		var entry := {"part": part.part, "pos": [c.x, c.y, c.z], "rot": part.rot}
		if PartCatalog.is_mounted(part):
			entry["mount"] = part.mount
		entries.append(entry)
	var graph: VehicleGraph = VehicleGraph.from_blueprint({"parts": entries})
	var m := AssemblyCompiler.centre_of_mass(graph)
	var compiled: Array = m.parts
	info.has_mass = m.mass > 0.0
	info.mass = m.mass
	info.com = m.com
	info.tippy = info.has_mass and _is_tippy(compiled, m.com)

	_com.visible = info.has_mass
	if info.has_mass:
		var com: Vector3 = m.com
		_com.position = com
		var drop := maxf(com.y - floor_y, 0.01)
		_drop_line.position = Vector3(0, -drop / 2.0, 0)
		_drop_line.scale = Vector3(1, drop, 1)
		_ring.position = Vector3(0, -drop + 0.02, 0)

	# Thrust arrows: one per propeller on the vehicle (loose parts left behind don't push).
	for a in _arrows.get_children():
		a.queue_free()
	var count := 0
	for p in compiled:
		if not p.def.has("thrust"):
			continue
		var t: Dictionary = p.def.thrust
		var strength := float(t.force) * maxf(float(t.get("air", 1.0)), float(t.get("water", 1.0)))
		var length := ARROW_LONGEST * clampf(strength / ARROW_FULL_FORCE, 0.25, 1.0)
		var facing: Vector3 = p.basis * Vector3.FORWARD # the way it pushes the vehicle
		_arrows.add_child(_arrow(p.pos + facing * 0.55, facing, length))
		count += 1
	info.arrows = count


## Outline these part nodes (the garage's StaticBody3D per part); [] for none.
func outline(nodes: Array) -> void:
	if nodes == _outlined:
		return
	_outlined = nodes
	for o in _outline.get_children():
		o.queue_free()
	for node in nodes:
		if not is_instance_valid(node):
			continue
		for shape in node.get_children():
			if not shape is CollisionShape3D:
				continue
			var size: Vector3 = shape.shape.size + Vector3.ONE * 0.04
			# The 12 edges of the box, as red sticks with a dark rim (the rim shows
			# on red parts, the red on dark ones). Edges, not a filled shell, because
			# many parts' looks are smaller than their box.
			var frame := Node3D.new()
			_outline.add_child(frame)
			frame.global_transform = shape.global_transform
			for axis in 3:
				var a1 := (axis + 1) % 3
				var a2 := (axis + 2) % 3
				for s1 in [-0.5, 0.5]:
					for s2 in [-0.5, 0.5]:
						var at := Vector3.ZERO
						at[a1] = size[a1] * s1
						at[a2] = size[a2] * s2
						for layer in [[0.05, OUTLINE_COLOR, false], [0.09, OUTLINE_EDGE, true]]:
							var stick := MeshInstance3D.new()
							var box := BoxMesh.new()
							var dims: Vector3 = Vector3.ONE * layer[0]
							dims[axis] = size[axis] + layer[0]
							box.size = dims
							stick.mesh = box
							var mat := _paint(layer[1], false, 1.0)
							if layer[2]:
								mat.cull_mode = BaseMaterial3D.CULL_FRONT # inside out: just a rim round the red
							stick.material_override = mat
							stick.position = at
							frame.add_child(stick)


## Glowing rings where a picked part could go on a mount: one per Transform3D
## (where the part would sit, and which way it would face). [] hides them.
func show_sockets(spots: Array) -> void:
	if spots == _socket_spots:
		return
	_socket_spots = spots
	for c in _sockets.get_children():
		c.queue_free()
	for spot: Transform3D in spots:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.32
		torus.outer_radius = 0.42
		ring.mesh = torus
		ring.material_override = _paint(SOCKET_COLOR, true, 0.85)
		# Facing the way the part would push: the ring lies across its forward (-Z).
		ring.transform = Transform3D(spot.basis * Basis(Vector3.RIGHT, PI / 2), spot.origin)
		_sockets.add_child(ring)
		var dot := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = 0.09
		ball.height = 0.18
		dot.mesh = ball
		dot.material_override = _paint(SOCKET_COLOR, true, 1.0)
		dot.position = spot.origin
		_sockets.add_child(dot)


## How many sockets are glowing (for tests).
func socket_count() -> int:
	return _socket_spots.size()


## The outlined part nodes (for tests).
func outlined() -> Array:
	return _outlined


## Tippy: the weight is outside the wheels, or high up for how far apart they are.
## Only for vehicles with 3 or more wheels (boats and planes don't tip like cars),
## and not bikes (wheels all in one line).
func _is_tippy(compiled: Array, com: Vector3) -> bool:
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var ground := INF
	var n := 0
	for p in compiled:
		if p.def.has("wheel"):
			var pos: Vector3 = p.pos + PartCatalog.wheel_origin(p.def)
			lo = lo.min(pos)
			hi = hi.max(pos)
			ground = minf(ground, pos.y - float(p.def.wheel.radius))
			n += 1
	if n < 3:
		return false
	if hi.x - lo.x < 0.3: # all in one line: a bike, and the rider balances it (ForceModel._balance)
		return false
	var height := maxf(com.y - ground, 0.01)
	var side := minf(com.x - lo.x, hi.x - com.x) # how far the wheels stick out to the nearer side
	var ends := minf(com.z - lo.z, hi.z - com.z) # ...and to the nearer end
	return side < TIPPY_SIDE * height or ends < TIPPY_ENDS * height


## An arrow from `from` pointing along `dir`, `length` metres long.
func _arrow(from: Vector3, dir: Vector3, length: float) -> Node3D:
	var arrow := Node3D.new()
	arrow.position = from
	# Turn it so its +Y points along dir.
	arrow.basis = Kit.align_y(dir)
	var head_len := minf(0.35, length * 0.45)
	var shaft := MeshInstance3D.new()
	var stick := CylinderMesh.new()
	stick.top_radius = 0.08
	stick.bottom_radius = 0.08
	stick.height = length - head_len
	shaft.mesh = stick
	shaft.position.y = stick.height / 2.0
	shaft.material_override = _paint(ARROW_COLOR, false, 1.0)
	arrow.add_child(shaft)
	var head := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.22
	cone.height = head_len
	head.mesh = cone
	head.position.y = length - head_len / 2.0
	head.material_override = _paint(ARROW_COLOR, false, 1.0)
	arrow.add_child(head)
	return arrow


## A flat, bright colour that ignores the lights. on_top = drawn over everything.
func _paint(color: Color, on_top: bool, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if on_top:
		m.no_depth_test = true
		m.render_priority = 10
	return m
