extends RefCounted
## THE PROP KIT: loose things you can push about (data/props.json), each drawn
## with the Baker in the design language and turned into a LooseProp
## (world/loose_prop.gd) with the right collider, weight and floating.
##
##   var hay := PropKit.spawn("hay_bale")   # a RigidBody3D, ready to add_child()
##
## A look is baked once per kind and shared, so twenty hay bales are one mesh.
## A kind without its own look function is a rounded box in its colour.
## No class_name (see CLAUDE.md): preload it.

const Baker := preload("res://kit/baker.gd")
const LooseProp := preload("res://world/loose_prop.gd")
const PROPS_PATH := "res://data/props.json"

const WOOD := Color("#b9824a")
const WOOD_DARK := Color("#8a5a32")
const STRAP := Color("#4a4e57")

static var _defs := {}
static var _looks := {}


## Every kind in data/props.json: {kind: def}.
static func defs() -> Dictionary:
	if _defs.is_empty():
		for k: String in PartCatalog.load_json(PROPS_PATH):
			if not k.begins_with("_"):
				_defs[k] = PartCatalog.load_json(PROPS_PATH)[k]
	return _defs


static func def(kind: String) -> Dictionary:
	return defs().get(kind, {})


## The size of the box round it, as it lies when it's put down (metres).
static func size_of(d: Dictionary) -> Vector3:
	match String(d.get("shape", "box")):
		"cylinder":
			var r := float(d.radius)
			var l := float(d.length)
			return Vector3(l, 2 * r, 2 * r) if d.get("axis", "y") == "x" else Vector3(2 * r, l, 2 * r)
		"ball":
			return Vector3.ONE * 2.0 * float(d.radius)
	var s: Array = d.get("size", [1, 1, 1])
	return Vector3(s[0], s[1], s[2])


## A new loose prop of this kind (not in the tree yet). Its name is `kind`;
## give it a better one (an id the world save can use) before adding it.
static func spawn(kind: String) -> RigidBody3D:
	var d := def(kind)
	if d.is_empty():
		push_error("Unknown prop '%s' (see data/props.json)" % kind)
		d = {"shape": "box", "size": [1, 1, 1], "mass": 20, "color": "#ff00ff"}
	var prop := LooseProp.new()
	prop.name = kind
	prop.kind = kind
	prop.start_asleep = false # it settles onto the ground first, then falls asleep
	var shape: Shape3D
	var turn := Basis.IDENTITY
	match String(d.get("shape", "box")):
		"cylinder":
			var c := CylinderShape3D.new()
			c.radius = float(d.radius)
			c.height = float(d.length)
			shape = c
			if d.get("axis", "y") == "x":
				turn = Basis(Vector3.FORWARD, PI / 2.0) # lying on its side, rolling forwards
		"ball":
			var s := SphereShape3D.new()
			s.radius = float(d.radius)
			shape = s
		_:
			var b := BoxShape3D.new()
			b.size = size_of(d)
			shape = b
	prop.setup_shape(shape, turn, size_of(d), float(d.get("mass", 20)), float(d.get("buoyancy", 0)),
		float(d.get("friction", 0.7)), float(d.get("bounce", 0.0)), look(kind))
	prop.angular_damp = float(d.get("roll_damp", 0.3))
	return prop


## The look of one kind, centred on its middle: a Node3D called "Look".
static func look(kind: String) -> Node3D:
	if not _looks.has(kind):
		var b := Baker.new()
		b.auto_metal = false
		draw(b, kind)
		_looks[kind] = b.commit()
	var n := Node3D.new()
	n.name = "Look"
	Baker.instance(n, _looks[kind])
	return n


## Draws one kind into a Baker, centred on the current frame (the showcase and
## the task bubbles use this too).
static func draw(b: Baker, kind: String) -> void:
	var d := def(kind)
	var col := Color(d.get("color", "#b9824a"))
	var s := size_of(d)
	match kind:
		"crate": _crate(b, s, col)
		"barrel": _barrel(b, d, col)
		"plank": _plank(b, s, col)
		"beam": _beam(b, s, col)
		"big_battery": _battery(b, s, col)
		"pallet": _pallet(b, s, col)
		"tyre": _tyre(b, d, col)
		"hay_bale": _hay(b, d, col)
		"milk_churn": _churn(b, d, col)
		"big_ball": _ball(b, d, col)
		"chest": _chest(b, s, col)
		_: b.rbox(s, col, Vector3.ZERO, minf(0.08, s.y * 0.3))


# --- the looks ------------------------------------------------------------------------

## The strapped crate from the parts sheet: planks, a darker frame on every
## edge, two grey straps round it with bolts where they cross.
static func _crate(b: Baker, s: Vector3, col: Color) -> void:
	b.rbox(s * 0.96, col, Vector3.ZERO, 0.04)
	var e := 0.12 # frame thickness
	for a in 3: # the twelve edges: four along each axis
		for u: float in [-1.0, 1.0]:
			for v: float in [-1.0, 1.0]:
				var at := Vector3.ZERO
				var size := Vector3(e, e, e)
				size[a] = s[a]
				at[(a + 1) % 3] = u * (s[(a + 1) % 3] / 2.0 - e / 2.0)
				at[(a + 2) % 3] = v * (s[(a + 2) % 3] / 2.0 - e / 2.0)
				b.rbox(size, WOOD_DARK, at, 0.03, Basis.IDENTITY, 1)
	for k in 3: # plank lines on each face
		var y := -s.y / 2.0 + s.y * (k + 1) / 4.0
		b.box(Vector3(s.x * 0.97, 0.025, s.z * 0.97), col.darkened(0.25), Vector3(0, y, 0))
	for z: float in [-0.22, 0.22]: # straps round the middle
		b.box(Vector3(s.x + 0.04, s.y + 0.04, 0.1), STRAP, Vector3(0, 0, z * s.z), Basis.IDENTITY, "metal")
		b.bolt(Vector3(0, s.y / 2.0 + 0.02, z * s.z), Vector3.UP, 0.04)


## An oil drum: rounded rims, two raised rings, a cap on top.
static func _barrel(b: Baker, d: Dictionary, col: Color) -> void:
	var r := float(d.radius)
	var l := float(d.length)
	b.cyl(r, l, col, Vector3.ZERO, Vector3.UP, 0.05, 20)
	for y: float in [-l / 6.0, l / 6.0]:
		b.lathe(KitMesh.ring_profile(r + 0.005, 0.04, 0.06, 0.015, 1), col.darkened(0.2), Vector3(0, y, 0), Vector3.UP, 20)
	for y: float in [-l / 2.0 + 0.03, l / 2.0 - 0.03]:
		b.lathe(KitMesh.ring_profile(r - 0.01, 0.05, 0.06, 0.02, 1), Kit.STEEL, Vector3(0, y, 0), Vector3.UP, 20, "metal")
	b.cyl(0.07, 0.04, Kit.STEEL, Vector3(r * 0.5, l / 2.0, 0), Vector3.UP, 0.01, 8, "metal")
	b.box(Vector3(r * 1.2, l * 0.22, 0.02), Kit.CREAM, Vector3(0, 0, -r + 0.004), Basis.IDENTITY)


## A board with grain lines and a nail at each end.
static func _plank(b: Baker, s: Vector3, col: Color) -> void:
	b.rbox(s, col, Vector3.ZERO, 0.04)
	for z: float in [-0.12, 0.08]:
		b.box(Vector3(s.x * 0.94, 0.01, 0.02), col.darkened(0.18), Vector3(0, s.y / 2.0, z * s.z / 0.5))
	for x: float in [-1.0, 1.0]:
		b.bolt(Vector3(x * (s.x / 2.0 - 0.18), s.y / 2.0, 0), Vector3.UP, 0.035)


## A yellow steel I-beam with bolt plates at both ends.
static func _beam(b: Baker, s: Vector3, col: Color) -> void:
	var f := 0.07 # flange thickness
	for y: float in [-1.0, 1.0]:
		b.rbox(Vector3(s.x, f, s.z), col, Vector3(0, y * (s.y - f) / 2.0, 0), 0.02, Basis.IDENTITY, 1)
	b.box(Vector3(s.x * 0.995, s.y - 2 * f, 0.08), col.darkened(0.15), Vector3.ZERO)
	for x: float in [-1.0, 1.0]:
		var end := x * (s.x / 2.0 - 0.02)
		b.box(Vector3(0.04, s.y, s.z), Kit.GREY, Vector3(end, 0, 0))
		for c: Vector2 in [Vector2(0.12, 0.12), Vector2(-0.12, 0.12), Vector2(0.12, -0.12), Vector2(-0.12, -0.12)]:
			b.bolt(Vector3(end + x * 0.02, c.x, c.y), Vector3(x, 0, 0), 0.03)
	var k := -s.x / 2.0 + 0.8
	while k < s.x / 2.0 - 0.6: # stiffeners along the web
		for z: float in [-1.0, 1.0]:
			b.box(Vector3(0.05, s.y - 2 * f, s.z / 2.0 - 0.04), col.darkened(0.08), Vector3(k, 0, z * (s.z / 4.0 + 0.02)))
		k += 1.2


## The Battery part, workshop-sized: a dark case, yellow corner posts, two
## big terminals (red = plus) and a glowing charge window.
static func _battery(b: Baker, s: Vector3, col: Color) -> void:
	b.rbox(s - Vector3(0.06, 0.1, 0.06), Kit.DARK.lightened(0.08), Vector3(0, -0.05, 0), 0.08)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			b.rbox(Vector3(0.2, s.y - 0.04, 0.2), col, Vector3(x * (s.x / 2.0 - 0.1), -0.02, z * (s.z / 2.0 - 0.1)), 0.05, Basis.IDENTITY, 1)
	b.rbox(Vector3(s.x * 0.7, 0.07, s.z * 0.7), Kit.GREY, Vector3(0, s.y / 2.0 - 0.06, 0), 0.02, Basis.IDENTITY, 1)
	b.cyl(0.11, 0.16, Kit.RED, Vector3(-s.x * 0.24, s.y / 2.0 + 0.02, 0), Vector3.UP, 0.03, 12)
	b.cyl(0.11, 0.16, Color("#1d1f24"), Vector3(s.x * 0.24, s.y / 2.0 + 0.02, 0), Vector3.UP, 0.03, 12)
	b.rbox(Vector3(s.x * 0.5, s.y * 0.36, 0.04), Color("#1d1f24"), Vector3(0, -0.04, -s.z / 2.0 + 0.01), 0.02, Basis.IDENTITY, 1)
	for k in 4:
		b.box(Vector3(0.1, s.y * 0.26, 0.03), Color("#7be36a"), Vector3(-0.21 + k * 0.14, -0.04, -s.z / 2.0 - 0.01), Basis.IDENTITY, "glow")
	# A lightning bolt on each side, so it reads as "power" from far away.
	for x: float in [-1.0, 1.0]:
		var side := Vector3(x * (s.x / 2.0 + 0.005), 0, 0)
		b.tri(side + Vector3(0, 0.3, -0.04), side + Vector3(0, -0.02, 0.12), side + Vector3(0, 0.02, -0.06), Vector3(x, 0, 0), col)
		b.tri(side + Vector3(0, -0.3, 0.04), side + Vector3(0, 0.02, -0.12), side + Vector3(0, -0.02, 0.06), Vector3(x, 0, 0), col)


## A treasure chest: a wooden box with a rounded lid, gold bands over it and
## a big gold lock on the front, so it reads as "treasure" from the quay.
static func _chest(b: Baker, s: Vector3, col: Color) -> void:
	var gold := Color("#f2c230")
	var box_h := s.y * 0.62 # the box; the lid sits on top
	var lid_h := s.y - box_h
	b.rbox(Vector3(s.x, box_h, s.z) * 0.98, col, Vector3(0, -s.y / 2.0 + box_h / 2.0, 0), 0.05)
	# The lid: a curved roof along x, made of slabs fanned round a line a little
	# below the box's top, so the curve spans the whole depth and is lid_h high.
	var half := s.z / 2.0
	var sink := (half * half - lid_h * lid_h) / (2.0 * lid_h) # how far below the box top the curve's middle is
	var r := lid_h + sink
	var spread := asin(clampf(half / r, 0.0, 1.0)) # radians either side of straight up
	var lid_mid := Vector3(0, s.y / 2.0 - lid_h - sink, 0)
	var slabs := 6
	var slab_w := 2.0 * r * sin(spread / slabs) + 0.03
	for k in slabs:
		var basis := Basis(Vector3.RIGHT, lerpf(-spread, spread, (k + 0.5) / slabs))
		b.rbox(Vector3(s.x * 0.98, 0.1, slab_w), col.lightened(0.06), lid_mid + basis * Vector3(0, r - 0.05, 0), 0.03, basis)
	for x: float in [-0.36, 0.0, 0.36]: # gold bands over the lid and down the sides
		b.box(Vector3(0.1, box_h + 0.02, s.z + 0.03), gold, Vector3(x * s.x, -s.y / 2.0 + box_h / 2.0, 0), Basis.IDENTITY, "metal")
		for k in slabs:
			var basis := Basis(Vector3.RIGHT, lerpf(-spread, spread, (k + 0.5) / slabs))
			b.box(Vector3(0.1, 0.03, slab_w), gold, lid_mid + basis * Vector3(0, r + 0.01, 0), basis, "metal")
	# The lock on the front (-z), with a keyhole.
	b.rbox(Vector3(0.24, 0.28, 0.06), gold, Vector3(0, -s.y / 2.0 + box_h - 0.06, -s.z / 2.0 - 0.02), 0.03, Basis.IDENTITY, 1)
	b.box(Vector3(0.05, 0.1, 0.02), Kit.DARK, Vector3(0, -s.y / 2.0 + box_h - 0.09, -s.z / 2.0 - 0.055))
	for x: float in [-1.0, 1.0]: # a handle on each end
		b.rbox(Vector3(0.05, 0.08, 0.3), Kit.STEEL, Vector3(x * (s.x / 2.0 + 0.03), 0, 0), 0.02, Basis.IDENTITY, 1)


## Three runners under a deck of five boards.
static func _pallet(b: Baker, s: Vector3, col: Color) -> void:
	var board := s.y * 0.35
	for k in 5:
		var z := -s.z / 2.0 + s.z * (k + 0.5) / 5.0
		b.rbox(Vector3(s.x, board, s.z / 5.0 - 0.04), col, Vector3(0, s.y / 2.0 - board / 2.0, z), 0.015, Basis.IDENTITY, 1)
	for x: float in [-1.0, 0.0, 1.0]:
		b.rbox(Vector3(0.14, s.y - board, s.z), WOOD_DARK, Vector3(x * (s.x / 2.0 - 0.07), -board / 2.0, 0), 0.02, Basis.IDENTITY, 1)


## A big tyre: the wheel part's tread, no rim, lying ready to roll forwards.
static func _tyre(b: Baker, d: Dictionary, col: Color) -> void:
	var r := float(d.radius)
	var w := float(d.length)
	var ri := r * 0.55
	b.lathe(KitMesh.ring_profile((ri + r - 0.06) * 0.5, r - 0.06 - ri, w, 0.1, 2), col, Vector3.ZERO, Vector3.RIGHT, 24)
	var count := 22
	for i in count:
		var a := TAU * i / count
		var radial := Vector3(0, cos(a), sin(a))
		b.box(Vector3(w * 0.8, 0.1, 0.16), col.lightened(0.06), radial * (r - 0.05), Basis(Vector3.RIGHT, a))
	b.lathe(KitMesh.ring_profile(ri + 0.03, 0.05, w * 1.02, 0.02, 1), Kit.ORANGE, Vector3.ZERO, Vector3.RIGHT, 20)


## A round hay bale lying on its side: golden roll, a spiral on each end, two
## twine bands round it.
static func _hay(b: Baker, d: Dictionary, col: Color) -> void:
	var r := float(d.radius)
	var l := float(d.length)
	b.cyl(r, l, col, Vector3.ZERO, Vector3.RIGHT, 0.12, 20)
	for side: float in [-1.0, 1.0]: # rings on the ends, like a rolled-up spiral
		for k in 3:
			var rr := r * (0.28 + k * 0.22)
			b.lathe(KitMesh.ring_profile(rr, 0.05, 0.02, 0.0, 1), col.darkened(0.18 + k * 0.04), Vector3(side * (l / 2.0 + 0.005), 0, 0), Vector3.RIGHT, 18)
	for x: float in [-l * 0.22, l * 0.22]:
		b.lathe(KitMesh.ring_profile(r + 0.005, 0.03, 0.07, 0.01, 1), Color("#d8452f"), Vector3(x, 0, 0), Vector3.RIGHT, 20)
	for k in 10: # loose straw sticking out
		var a := TAU * k / 10.0 + 0.3
		b.box(Vector3(l * 0.7, 0.03, 0.05), col.lightened(0.15), Vector3(0, cos(a) * r, sin(a) * r), Basis(Vector3.RIGHT, a))


## A milk churn: a fat body, a neck, a lid and two handles.
static func _churn(b: Baker, d: Dictionary, col: Color) -> void:
	var r := float(d.radius)
	var l := float(d.length)
	var y0 := -l / 2.0
	b.lathe(PackedVector2Array([Vector2(0, y0), Vector2(r - 0.03, y0), Vector2(r, y0 + 0.04), Vector2(r, y0 + l * 0.55),
		Vector2(r * 0.62, y0 + l * 0.75), Vector2(r * 0.6, y0 + l * 0.92), Vector2(r * 0.72, y0 + l * 0.95),
		Vector2(r * 0.72, y0 + l), Vector2(0, y0 + l)]), col, Vector3.ZERO, Vector3.UP, 16, "metal")
	b.lathe(KitMesh.ring_profile(r + 0.005, 0.03, 0.05, 0.01, 1), Kit.RED, Vector3(0, y0 + l * 0.3, 0), Vector3.UP, 16)
	for x: float in [-1.0, 1.0]:
		_bar(b, Vector3(x * r * 0.6, y0 + l * 0.8, 0), Vector3(x * r * 0.95, y0 + l * 0.7, 0), 0.04, Kit.GREY)


## The giant ball: red and cream panels, like a beach ball, with a cap on top.
static func _ball(b: Baker, d: Dictionary, col: Color) -> void:
	var r := float(d.radius)
	var bands := 8
	var rows := 10
	for i in bands:
		var c := col if i % 2 == 0 else Kit.CREAM
		for j in rows:
			var t0 := PI * j / rows
			var t1 := PI * (j + 1) / rows
			var a0 := TAU * i / bands
			var a1 := TAU * (i + 1) / bands
			var p := func(t: float, a: float) -> Vector3: return Vector3(sin(t) * cos(a), cos(t), sin(t) * sin(a)) * r
			var mid: Vector3 = p.call((t0 + t1) / 2.0, (a0 + a1) / 2.0)
			if j == 0:
				b.tri(p.call(t0, a0), p.call(t1, a0), p.call(t1, a1), mid, c)
			elif j == rows - 1:
				b.tri(p.call(t0, a0), p.call(t1, a0), p.call(t0, a1), mid, c)
			else:
				b.quad(p.call(t0, a0), p.call(t1, a0), p.call(t1, a1), p.call(t0, a1), mid, c)
	for y: float in [-1.0, 1.0]:
		b.cyl(r * 0.22, 0.06, Kit.YELLOW, Vector3(0, y * (r - 0.01), 0), Vector3.UP, 0.02, 14)


## A short bar between two points (handles).
static func _bar(b: Baker, a: Vector3, c: Vector3, t: float, col: Color) -> void:
	var along := c - a
	var basis := Kit.align_y(along.normalized())
	b.rbox(Vector3(t, along.length() + t, t), col, (a + c) / 2.0, t * 0.3, basis, 1)
