class_name Platforms
## Starter vehicle platforms, snapped together from the design kit (kit/kit.gd).
## Each one is a base to build on: a land rover, a submarine, a plane, a
## helicopter and a boat. They face forward along -Z, wheels/keel on y = 0.
##
## The platforms are looks only. Their big body pieces (hull, fuselage, cabin,
## tail boom) are also real garage parts: see "Body parts" below.

const ALL := ["rover", "submarine", "plane", "helicopter", "boat"]


## Builds a platform by name (one of ALL).
static func create(id: String) -> Node3D:
	match id:
		"rover": return rover()
		"submarine": return submarine()
		"plane": return plane()
		"helicopter": return helicopter()
		"boat": return boat()
	push_error("no platform called " + id)
	return Node3D.new()


## Puts `part` on `parent` at `pos`, turned by `basis`. Returns the part.
static func place(parent: Node3D, part: Node3D, pos := Vector3.ZERO, basis := Basis.IDENTITY) -> Node3D:
	part.transform = Transform3D(basis, pos)
	parent.add_child(part)
	return part


## A yaw turn: degrees round the up axis.
static func yaw(degrees: float) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(degrees))


## Land rover: a plate floor on two beams, four big wheels, seat, engine, roll bar.
static func rover() -> Node3D:
	var v := Kit.group("Rover")
	var axle_y := 0.55
	place(v, Kit.plate(2, 4), Vector3(0, axle_y + 0.12, 0))
	for x: float in [-1.0, 1.0]:
		place(v, Kit.beam(4), Vector3(x * 1.2, axle_y, 0), yaw(90))
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.4, 1.4]:
			place(v, Kit.wheel(0.55, 0.44), Vector3(x * 1.72, axle_y, z))
			Kit.rbox(v, Vector3(0.22, 0.18, 0.18), Kit.GREY, Vector3(x * 1.47, axle_y, z), 0.04) # axle stub
	place(v, Kit.seat(), Vector3(0, axle_y + 0.68, 0.15))
	place(v, Kit.engine(), Vector3(0, axle_y + 0.68, 1.45))
	# Roll bar: grey square tubes behind the seat.
	for x: float in [-1.0, 1.0]:
		Kit.rbox(v, Vector3(0.12, 1.3, 0.12), Kit.GREY, Vector3(x * 0.8, axle_y + 0.85, 0.7), 0.03)
		Kit.rbox(v, Vector3(0.12, 0.12, 0.9), Kit.GREY, Vector3(x * 0.8, axle_y + 1.32, 0.3), 0.03, Basis(Vector3.RIGHT, -0.55))
	Kit.rbox(v, Vector3(1.72, 0.12, 0.12), Kit.GREY, Vector3(0, axle_y + 1.5, 0.7), 0.03)
	# Steering wheel.
	var wheel_ring := TorusMesh.new()
	wheel_ring.inner_radius = 0.17
	wheel_ring.outer_radius = 0.22
	Kit.add(v, wheel_ring, Kit.paint(Kit.DARK), Vector3(0, axle_y + 0.95, -0.42), Basis(Vector3.RIGHT, deg_to_rad(60)))
	Kit.rbox(v, Vector3(0.08, 0.08, 0.4), Kit.GREY, Vector3(0, axle_y + 0.78, -0.55), 0.02, Basis(Vector3.RIGHT, deg_to_rad(-30)))
	# Front bumper with hazard stripes, and two headlights.
	Kit.rbox(v, Vector3(2.2, 0.32, 0.22), Kit.DARK, Vector3(0, axle_y, -2.15), 0.06)
	for i in 7:
		Kit.rbox(v, Vector3(0.16, 0.3, 0.06), Kit.YELLOW, Vector3(-0.9 + i * 0.3, axle_y, -2.27), 0.02, Basis(Vector3.BACK, 0.5))
	for x: float in [-0.6, 0.6]:
		place(v, Kit.lamp(0.13), Vector3(x, axle_y + 0.35, -2.0))
	return v


# --- Body parts --------------------------------------------------------------
# The big pieces of the submarine, plane and helicopter, sized to fit the garage
# grid, so they can be real parts too (see "footprint" in data/parts.json).
# Each one is centred left-right and front-back, sits with its bottom on y = 0,
# and points its nose along -Z. It fits inside a box BODY_SIZES[id] metres big
# (width, height, length), which is the part's footprint in cells.

const BODY_SIZES := {
	"sub_hull": Vector3(2, 2, 5),
	"fuselage": Vector3(1, 1, 5),
	"heli_cabin": Vector3(2, 2, 3),
	"tail_boom": Vector3(1, 1, 3),
}


## Builds a body part by name (one of BODY_SIZES).
static func body(id: String) -> Node3D:
	match id:
		"sub_hull": return sub_hull()
		"fuselage": return fuselage()
		"heli_cabin": return heli_cabin()
		"tail_boom": return tail_boom()
	push_error("no body part called " + id)
	return Node3D.new()


## Submarine hull (2 x 2 x 5): a yellow hull with a glass nose dome, a low
## conning tower, portholes, orange bands and tail fins. No propeller: you add those.
static func sub_hull() -> Node3D:
	var v := Kit.group("SubHull")
	var y := 0.85 # hull centre height
	var r := 0.8
	# Hull outline, spun round its length: thin tail, fat middle, round nose.
	var hull := PackedVector2Array([Vector2(0, -2.45), Vector2(0.3, -2.45)])
	for k in 9:
		var t := float(k) / 8
		hull.append(Vector2(0.36 + (r - 0.36) * (0.5 - 0.5 * cos(PI * t)), lerpf(-2.35, -0.9, t)))
	for k in 13:
		var a := 0.5 * PI * k / 12
		hull.append(Vector2(r * cos(a), 1.3 + 1.15 * sin(a)))
	Kit.turned(v, hull, Kit.YELLOW, Vector3(0, y, 0), Vector3.FORWARD, 36)
	for z: float in [-0.07, 0.78]: # orange bands, between the portholes
		Kit.turned(v, KitMesh.ring_profile(r + 0.005, 0.05, 0.22, 0.02), Kit.ORANGE, Vector3(0, y, z), Vector3.FORWARD, 36)
	# Glass bubble over the cockpit, near the nose.
	place(v, Kit.dome(0.45), Vector3(0, y + 0.45, -1.25), Basis(Vector3.RIGHT, deg_to_rad(-25)))
	# A low conning tower (it has to fit under the 2 m roof of the part) with a lamp.
	Kit.rbox(v, Vector3(0.7, 0.55, 1.0), Kit.YELLOW, Vector3(0, 1.6, 0.55), 0.16)
	Kit.rbox(v, Vector3(0.76, 0.1, 1.06), Kit.GREY, Vector3(0, 1.9, 0.55), 0.04)
	place(v, Kit.lamp(0.11), Vector3(0, 1.6, 0.0))
	for s: float in [-1.0, 1.0]:
		Kit.hardpoint(v, Vector3(s * 0.35, 1.6, 0.55), Vector3(s, 0, 0), 0.26)
	# Portholes along both sides.
	for s: float in [-1.0, 1.0]:
		for z: float in [-0.5, 0.35, 1.2]:
			place(v, Kit.porthole(0.17, Vector3(s, 0, 0)), Vector3(s * (r - 0.02), y + 0.05, z))
	# Tail fins: up, down and both sides, all orange.
	for i in 4:
		var turn := Basis(Vector3.BACK, i * PI / 2)
		var f := Kit.fin(0.5, 0.8, 0.45, 0.35, [Kit.ORANGE, Kit.ORANGE.lightened(0.25), Kit.ORANGE])
		place(v, f, Vector3(0, y, 1.85) + turn * Vector3(0, 0.3, 0), turn)
	# One hardpoint in the middle of the tail, a little below the hull's centre line
	# so a propeller there stays under water when the sub is up at the surface. It's
	# the Submarine Hull's "screw" mount in parts.json: keep the two in the same place.
	Kit.hardpoint(v, Vector3(0, 0.6, 2.45), Vector3.BACK, 0.26)
	# Headlights on the nose, and a grey keel to sit on.
	for x: float in [-0.3, 0.3]:
		place(v, Kit.lamp(0.12), Vector3(x, y - 0.3, -2.05))
	Kit.rbox(v, Vector3(0.36, 0.16, 2.6), Kit.GREY, Vector3(0, 0.1, 0.0), 0.05)
	return v


## Plane fuselage (1 x 1 x 5): a yellow body swept front to back, thinner at the
## tail, with a glass canopy. Add a propeller on the nose and wings on the sides.
static func fuselage() -> Node3D:
	var v := Kit.group("Fuselage")
	var y := 0.45
	var body := KitMesh.rounded_rect(1.0, 1.0, 0.38, 4)
	var slices := [ # [z, width, height, lift]
		[-2.45, 0.8, 0.75, 0.0], [-1.6, 0.92, 0.85, 0.0], [0.4, 0.88, 0.8, 0.0],
		[1.9, 0.55, 0.55, 0.12], [2.45, 0.4, 0.42, 0.15],
	]
	var sections := []
	for s: Array in slices:
		sections.append(Transform3D(Basis(Vector3(s[1], 0, 0), Vector3(0, s[2], 0), Vector3.BACK), Vector3(0, y + s[3], s[0])))
	Kit.add(v, KitMesh.loft(body, sections), Kit.paint(Kit.YELLOW))
	# Cream stripe down each side.
	for s: float in [-1.0, 1.0]:
		Kit.rbox(v, Vector3(0.04, 0.12, 2.6), Kit.CREAM, Vector3(s * 0.45, y, -0.6), 0.02)
	# Cockpit canopy.
	var canopy := place(v, Kit.dome(0.32), Vector3(0, 0.78, -0.8))
	canopy.scale = Vector3(1.0, 0.65, 1.7)
	# Hardpoints: nose (for a propeller), and both sides at the wing root and the tail.
	Kit.hardpoint(v, Vector3(0, y, -2.45), Vector3.FORWARD, 0.3)
	for s: float in [-1.0, 1.0]:
		for z: float in [-1.0, 2.0]:
			Kit.hardpoint(v, Vector3(s * (0.45 if z < 0 else 0.3), y + (0.0 if z < 0 else 0.1), z), Vector3(s, 0, 0), 0.24)
	return v


## Helicopter cabin (2 x 2 x 3): an orange cabin with a glass bubble front,
## an engine housing on top and grey skids underneath. Add a rotor on top.
static func heli_cabin() -> Node3D:
	var v := Kit.group("HeliCabin")
	var y := 1.15
	var body := KitMesh.rounded_rect(1.0, 1.0, 0.4, 4)
	var slices := [ # [z, width, height, lift]
		[-0.6, 1.5, 1.3, -0.03], [0.9, 1.7, 1.45, 0.0], [1.45, 1.1, 0.95, 0.15],
	]
	var sections := []
	for s: Array in slices:
		sections.append(Transform3D(Basis(Vector3(s[1], 0, 0), Vector3(0, s[2], 0), Vector3.BACK), Vector3(0, y + s[3], s[0])))
	Kit.add(v, KitMesh.loft(body, sections), Kit.paint(Kit.ORANGE))
	# Cream stripe round the middle, and a bubble nose.
	Kit.rbox(v, Vector3(1.72, 0.2, 1.5), Kit.CREAM, Vector3(0, y - 0.1, 0.15), 0.05)
	var bubble := place(v, Kit.dome(0.62), Vector3(0, y - 0.02, -0.6), Kit.align_y(Vector3.FORWARD))
	bubble.scale = Vector3(1.0, 1.15, 0.95)
	for x: float in [-0.42, 0.42]:
		place(v, Kit.lamp(0.1), Vector3(x, y - 0.5, -0.95))
	# Engine housing on top, with a hardpoint for the rotor.
	Kit.rbox(v, Vector3(0.9, 0.22, 1.1), Kit.GREY, Vector3(0, 1.88, 0.5), 0.08)
	Kit.hardpoint(v, Vector3(0, 1.99, 0.5), Vector3.UP, 0.3)
	# Skids: two grey tubes with yellow legs.
	for s: float in [-1.0, 1.0]:
		Kit.rbox(v, Vector3(0.12, 0.12, 2.5), Kit.GREY, Vector3(s * 0.85, 0.07, 0.15), 0.05)
		Kit.rbox(v, Vector3(0.12, 0.12, 0.35), Kit.GREY, Vector3(s * 0.85, 0.17, -1.2), 0.05, Basis(Vector3.RIGHT, 0.6))
		for z: float in [-0.45, 0.85]:
			Kit.rbox(v, Vector3(0.12, 0.5, 0.14), Kit.YELLOW, Vector3(s * 0.78, 0.33, z), 0.04, Basis(Vector3.BACK, s * 0.3))
	return v


## Tail boom (1 x 1 x 3): a square orange truss girder, light but stiff.
static func tail_boom() -> Node3D:
	var v := Kit.group("TailBoom")
	for x: float in [-0.32, 0.32]:
		var side := place(v, Kit.truss(3, Kit.ORANGE), Vector3(x, 0.5, 0), yaw(90))
		side.scale = Vector3(0.99, 1.0, 1.0)
	# Cross bars joining the two sides, top and bottom.
	for k in 4:
		var z := -1.4 + k * (2.8 / 3.0)
		for yy: float in [0.19, 0.81]:
			Kit.rbox(v, Vector3(0.7, 0.08, 0.08), Kit.ORANGE.darkened(0.1), Vector3(0, yy, z), 0.02)
	return v


## Submarine: the hull with a ducted propeller behind the tail.
static func submarine() -> Node3D:
	var v := Kit.group("Submarine")
	place(v, sub_hull())
	place(v, _bare_fan(0.45), Vector3(0, 0.85, 2.85))
	# A periscope on the tower (the hull part leaves it off so it fits the grid).
	Kit.turned(v, KitMesh.cylinder_profile(0.06, 0.6, 0.02), Kit.GREY, Vector3(0.2, 2.2, 0.8))
	Kit.turned(v, KitMesh.cylinder_profile(0.06, 0.3, 0.02), Kit.GREY, Vector3(0.2, 2.48, 0.68), Vector3.FORWARD)
	place(v, Kit.porthole(0.06, Vector3.FORWARD), Vector3(0.2, 2.48, 0.52))
	return v


## A ducted fan without its top mount (for the submarine's tail).
static func _bare_fan(radius: float) -> Node3D:
	var n := Kit.group("DuctedFan")
	Kit.turned(n, KitMesh.ring_profile(radius + 0.06, 0.12, 0.45, 0.05), Kit.ORANGE, Vector3.ZERO, Vector3.BACK, 32)
	n.add_child(Kit.propeller(radius - 0.04, 5, Kit.GREY, Kit.ORANGE))
	for s: float in [-1.0, 1.0]:
		Kit.rbox(n, Vector3(0.05, radius * 2, 0.06), Kit.GREY, Vector3(0, 0, 0.1), 0.02, Basis(Vector3.BACK, s * PI / 4))
	return n


## Plane: the fuselage with a red engine and propeller at the nose, striped
## wings with red tips, a blue tailplane, a red fin and three wheels.
static func plane() -> Node3D:
	var v := Kit.group("Plane")
	var y := 0.75 # the fuselage's bottom
	var mid := y + 0.45 # ...and its middle
	place(v, fuselage(), Vector3(0, y, 0))
	# Red engine cowling and propeller.
	Kit.turned(v, KitMesh.cylinder_profile(0.42, 0.4, 0.12), Kit.RED, Vector3(0, mid, -2.6), Vector3.FORWARD, 28)
	for i in 6:
		var a := TAU * i / 6
		Kit.bolt(v, Vector3(cos(a) * 0.32, mid + sin(a) * 0.32, -2.81), Vector3.FORWARD, 0.03)
	place(v, Kit.propeller(0.9, 3, Kit.DARK, Kit.RED), Vector3(0, mid, -2.9))
	# Wings, low on the body, red tips.
	var wing_bands := [Kit.YELLOW, Kit.CREAM, Kit.YELLOW, Kit.CREAM, Kit.YELLOW, Kit.RED]
	for s: float in [-1.0, 1.0]:
		place(v, Kit.wing(3.2, 1.2, 0.8, 0.05, wing_bands, s), Vector3(s * 0.45, mid - 0.2, -1.0))
	# Tail: blue tailplane both sides, red fin on top.
	for s: float in [-1.0, 1.0]:
		place(v, Kit.wing(1.2, 0.7, 0.45, 0.25, [Kit.BLUE, Kit.CREAM, Kit.BLUE], s, 0.12, 0.0), Vector3(s * 0.2, mid + 0.15, 2.0))
	place(v, Kit.fin(1.0, 0.8, 0.45, 0.55), Vector3(0, mid + 0.3, 1.95))
	# Landing gear: two main wheels under the wings, one small at the tail.
	for s: float in [-1.0, 1.0]:
		Kit.rbox(v, Vector3(0.1, 0.55, 0.14), Kit.GREY, Vector3(s * 0.6, y - 0.1, -1.0), 0.03, Basis(Vector3.BACK, s * 0.35))
		place(v, Kit.wheel(0.32, 0.24), Vector3(s * 0.8, 0.32, -1.0))
	Kit.rbox(v, Vector3(0.08, 0.6, 0.1), Kit.GREY, Vector3(0, y - 0.15, 2.2), 0.02, Basis(Vector3.RIGHT, 0.15))
	place(v, Kit.wheel(0.14, 0.1), Vector3(0, 0.14, 2.25))
	return v


## Helicopter: the cabin with a main rotor on top, and the tail boom with a fin
## and a tail rotor.
static func helicopter() -> Node3D:
	var v := Kit.group("Helicopter")
	place(v, heli_cabin(), Vector3(0, 0, -1.0))
	# Rotor mast and main rotor on the engine housing.
	Kit.turned(v, KitMesh.cylinder_profile(0.12, 0.4, 0.03), Kit.DARK, Vector3(0, 2.2, -0.5))
	var rotor := Kit.group("Spinner", v, Vector3(0, 2.42, -0.5))
	rotor.set_meta("spin_axis", Vector3.UP) # a rotor spins flat, not like a propeller
	Kit.rbox(rotor, Vector3(0.5, 0.16, 0.5), Kit.GREY, Vector3.ZERO, 0.05)
	Kit.rbox(rotor, Vector3(0.22, 0.1, 0.22), Kit.YELLOW, Vector3(0, 0.12, 0), 0.03)
	for s: float in [-1.0, 1.0]:
		Kit.rbox(rotor, Vector3(2.3, 0.06, 0.3), Kit.GREY, Vector3(s * 1.35, 0, 0), 0.025)
		Kit.rbox(rotor, Vector3(0.45, 0.07, 0.31), Kit.YELLOW, Vector3(s * 2.3, 0, 0), 0.025)
	# Tail boom behind the cabin, a fin and a tail rotor at its end.
	place(v, tail_boom(), Vector3(0, 1.0, 2.0))
	place(v, Kit.fin(0.8, 0.6, 0.35, 0.45, [Kit.ORANGE, Kit.CREAM, Kit.ORANGE]), Vector3(0, 1.85, 3.2))
	place(v, Kit.propeller(0.5, 2, Kit.GREY, Kit.YELLOW), Vector3(0.6, 1.5, 3.2), yaw(-90))
	return v


## Boat: a catamaran with two floats, a deck, a seat, an engine, and a water
## propeller under the back.
static func boat() -> Node3D:
	var v := Kit.group("Boat")
	var y := 0.45
	for x: float in [-1.0, 1.0]:
		place(v, Kit.pontoon(3.4, 0.45), Vector3(x * 1.05, y, 0))
	place(v, Kit.plate(3, 3), Vector3(0, y + 0.62, 0))
	for x: float in [-1.0, 1.0]:
		place(v, Kit.beam(3), Vector3(x * 1.05, y + 0.47, 0), yaw(90)).scale = Vector3(1.0, 0.6, 0.8)
	place(v, Kit.seat(), Vector3(0, y + 1.2, 0.2))
	place(v, Kit.engine(), Vector3(0, y + 1.2, 1.1))
	# Outboard leg reaching down to a blue water propeller.
	Kit.rbox(v, Vector3(0.22, 1.0, 0.22), Kit.GREY, Vector3(0, y + 0.3, 1.75), 0.05)
	place(v, Kit.propeller(0.36, 3, Kit.BLUE), Vector3(0, y - 0.15, 1.95), yaw(180))
	# Front rail and a lamp.
	for x: float in [-0.9, 0.0, 0.9]:
		Kit.rbox(v, Vector3(0.08, 0.5, 0.08), Kit.GREY, Vector3(x, y + 0.92, -1.35), 0.02)
	Kit.rbox(v, Vector3(1.9, 0.08, 0.08), Kit.GREY, Vector3(0, y + 1.17, -1.35), 0.02)
	place(v, Kit.lamp(0.13), Vector3(0, y + 0.85, -1.5))
	return v
