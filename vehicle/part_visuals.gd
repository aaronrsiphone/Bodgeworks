class_name PartVisuals
## Builds the 3D look of each part. Shared by the garage and the driving game,
## so a part looks the same in both. Parts with no special look are a plain
## coloured cube, so a new part in parts.json shows up without any code.


## Returns a Node3D centred on the part's grid cell. Turn it with its basis
## (the garage and vehicle do), and any thin "shape" boxes turn with it.
## Propellers have a child called "Spinner" that the vehicle spins.
static func create(id: String, def: Dictionary) -> Node3D:
	var color := Color(def.get("color", "#cccccc"))
	var root := Node3D.new()
	root.name = id.capitalize()

	if def.has("wheel"):
		var r := float(def.wheel.get("radius", 0.45))
		root.add_child(cylinder(r, 0.4, color, Vector3(0, 0, PI / 2)))
		root.add_child(cylinder(r * 0.45, 0.42, Color("#9a9a9a"), Vector3(0, 0, PI / 2)))
		return root

	# Big body parts (submarine hull, plane body...) use the design kit's models
	# (kit/platforms.gd). The model is centred on the part's footprint, but this
	# node sits on the part's own (front-left-bottom) cell, so shift it over.
	if Platforms.BODY_SIZES.has(id):
		var model := Platforms.body(id)
		model.position = PartCatalog.model_origin(def)
		root.add_child(model)
		return root

	# The air propeller gets the design kit's propeller on a little motor pod.
	# Its blades are in a "Spinner" node inside, which the vehicle spins.
	if id == "air_propeller":
		var radius := float(def.thrust.get("blade", 1.6)) / 2.0
		Kit.rbox(root, Vector3(0.34, 0.34, 0.5), Kit.GREY, Vector3(0, 0, 0.12), 0.08)
		Kit.hardpoint(root, Vector3(0, 0, 0.37), Vector3.BACK, 0.3)
		Platforms.place(root, Kit.propeller(radius, 3, Kit.BLUE), Vector3(0, 0, -0.2))
		return root

	# The Ducted Screw: a water propeller inside a blue ring, on a grey shaft that
	# reaches forwards to the hardpoint it bolts onto (a mount on a hull's tail).
	if id == "ducted_screw":
		var r := float(def.thrust.get("blade", 1.0)) / 2.0
		Kit.turned(root, KitMesh.ring_profile(r + 0.06, 0.12, 0.5, 0.05), Kit.BLUE, Vector3.ZERO, Vector3.BACK, 32)
		Platforms.place(root, Kit.propeller(r - 0.04, 5, Kit.BLUE.lightened(0.15), Kit.GREY), Vector3(0, 0, 0.05))
		for s: float in [-1.0, 1.0]: # stator arms holding the hub
			Kit.rbox(root, Vector3(0.05, r * 2, 0.06), Kit.GREY, Vector3(0, 0, 0.17), 0.02, Basis(Vector3.BACK, s * PI / 4))
		Kit.turned(root, KitMesh.cylinder_profile(0.09, 0.4, 0.02), Kit.GREY, Vector3(0, 0, -0.42), Vector3.BACK)
		Kit.hardpoint(root, Vector3(0, 0, -0.42), Vector3.FORWARD, 0.3)
		return root

	# The Main Rotor: two long blue blades on a hub, and a grey mast reaching back
	# (+Z) down to the hardpoint it bolts onto: a mount on a helicopter cabin's roof,
	# which turns it to point up. Its middle is the hub, so it pushes where the
	# blades are, well above the helicopter's weight.
	if id == "main_rotor":
		var r := float(def.thrust.get("blade", 4.4)) / 2.0
		Platforms.place(root, Kit.propeller(r, 2, Kit.BLUE, Kit.GREY, 0.32, 0.2), Vector3.ZERO)
		Kit.turned(root, KitMesh.cylinder_profile(0.2, 0.14, 0.04), Kit.GREY, Vector3(0, 0, 0.02), Vector3.BACK)
		Kit.turned(root, KitMesh.cylinder_profile(0.1, 0.62, 0.03), Kit.GREY, Vector3(0, 0, 0.04), Vector3.BACK)
		Kit.hardpoint(root, Vector3(0, 0, 0.66), Vector3.BACK, 0.34)
		return root

	# The Hinge: its box (front half of the cell) comes from "shape"; on top of it the
	# orange pin the tray swings round, with two knuckles holding it. The pin runs
	# left-right (the part's local x), at the "anchor" from parts.json.
	if id == "hinge":
		var h: Dictionary = def.hinge
		var a: Array = h.get("anchor", [0, 0.5, 0])
		var at := Vector3(a[0], a[1], a[2])
		root.add_child(box(Vector3(0.98, 0.98, 0.48), Vector3(0, 0, -0.25), color))
		root.add_child(cylinder(0.07, 1.02, Color("#e8a33d"), Vector3(0, 0, PI / 2), at))
		for x: float in [-0.34, 0.34]:
			root.add_child(box(Vector3(0.2, 0.24, 0.2), Vector3(x, at.y - 0.12, at.z), Color("#5a6270")))
		return root

	# The Detacher: a coupling with an orange seam where it splits, and a button on
	# the front face you press to let go.
	if id == "detacher":
		root.add_child(box(Vector3(0.98, 0.98, 0.98), Vector3(0, 0, 0), color))
		root.add_child(box(Vector3(1.0, 1.0, 0.16), Vector3(0, 0, 0), Color("#5a6270")))
		root.add_child(cylinder(0.12, 0.1, Color("#d94f3d"), Vector3(PI / 2, 0, 0), Vector3(0, 0, -0.5)))
		return root

	# Thin parts (plates, walls, trays) look exactly like their collision boxes.
	# The first box is the main piece; the rest (like a tray's rim) are a bit darker.
	if def.has("shape"):
		var first := true
		for b in PartCatalog.shape_boxes(def):
			var size: Vector3 = b.size
			root.add_child(box((size - Vector3.ONE * 0.02).max(Vector3.ONE * 0.02), b.offset, color if first else color.darkened(0.25)))
			first = false
		return root

	# Winch and grappling hook: a rope drum between two grey cheeks (the grappling
	# hook adds a launcher tube). The drum is called "Drum" so the vehicle can turn
	# it as rope goes in and out. The hook on the rope is its own body (hook_model).
	if def.has("winch"):
		_winch(root, float(def.winch.get("shoot_speed", 0)) > 0.0)
		return root

	if def.has("thrust"):
		# Any propeller: a hub and two blades. "blade" in parts.json sets their length.
		var blade := float(def.thrust.get("blade", 0.9))
		root.add_child(cylinder(0.15, 0.6, Color("#5a6270"), Vector3(PI / 2, 0, 0)))
		var blades := Node3D.new()
		blades.name = "Spinner"
		blades.position = Vector3(0, 0, 0.3)
		blades.add_child(box(Vector3(blade, 0.12, 0.05), Vector3.ZERO, color))
		blades.add_child(box(Vector3(0.12, blade, 0.05), Vector3.ZERO, color))
		root.add_child(blades)
		return root

	match id:
		"seat":
			root.add_child(box(Vector3(0.9, 0.3, 0.9), Vector3(0, -0.35, 0), color))
			root.add_child(box(Vector3(0.9, 0.8, 0.2), Vector3(0, 0.05, 0.35), color))
		"float":
			root.add_child(cylinder(0.45, 0.95, color, Vector3(PI / 2, 0, 0)))
		"ballast_tank":
			# A blue tank lying front-to-back, with grey bands and a valve on top.
			root.add_child(cylinder(0.45, 0.95, color, Vector3(PI / 2, 0, 0)))
			for z in [-0.3, 0.3]:
				root.add_child(cylinder(0.47, 0.08, Color("#5a6270"), Vector3(PI / 2, 0, 0), Vector3(0, 0, z)))
			root.add_child(cylinder(0.08, 0.2, Color("#5a6270"), Vector3.ZERO, Vector3(0, 0.5, 0)))
		"wing", "flat_wing":
			# A thin board with a rounder front edge. (It still collides like a full cube.)
			root.add_child(box(Vector3(0.98, 0.08, 0.98), Vector3(0, -0.2, 0), color))
			root.add_child(cylinder(0.06, 0.98, color, Vector3(0, 0, PI / 2), Vector3(0, -0.2, -0.46)))
		"spring":
			# A base plate at the back, a coil, and a foot that kicks out forwards
			# (the part's facing). The vehicle moves "Foot" and stretches "Coil" when it fires.
			root.add_child(box(Vector3(0.95, 0.95, 0.2), Vector3(0, 0, 0.38), Color("#5a6270")))
			var coil := Node3D.new()
			coil.name = "Coil"
			coil.position = Vector3(0, 0, 0.28) # the coil grows forwards from the base
			var rings := 4
			for i in rings:
				var ring := cylinder(0.3, 0.08, color, Vector3(PI / 2, 0, 0), Vector3(0, 0, -(i + 0.5) * 0.55 / rings))
				coil.add_child(ring)
			coil.add_child(cylinder(0.08, 0.55, Color("#9a9a9a"), Vector3(PI / 2, 0, 0), Vector3(0, 0, -0.275)))
			root.add_child(coil)
			var foot := box(Vector3(0.8, 0.8, 0.12), Vector3(0, 0, -0.38), Color("#e8a33d"))
			foot.name = "Foot"
			root.add_child(foot)
		"engine":
			# An electric motor: a round body lying front-to-back on a mounting plate,
			# with cooling rings, a copper shaft sticking out the front and a wire box on top.
			var copper := Color("#d08a4a")
			root.add_child(box(Vector3(0.9, 0.12, 0.9), Vector3(0, -0.44, 0), Color("#4a4f58")))
			root.add_child(cylinder(0.34, 0.8, color, Vector3(PI / 2, 0, 0), Vector3(0, -0.04, 0.02)))
			for z in [-0.22, 0.02, 0.26]:
				root.add_child(cylinder(0.37, 0.06, color.darkened(0.3), Vector3(PI / 2, 0, 0), Vector3(0, -0.04, z)))
			root.add_child(cylinder(0.08, 0.2, copper, Vector3(PI / 2, 0, 0), Vector3(0, -0.04, -0.46)))
			root.add_child(box(Vector3(0.26, 0.16, 0.3), Vector3(0, 0.36, 0.1), Color("#4a4f58")))
			root.add_child(box(Vector3(0.06, 0.06, 0.06), Vector3(-0.07, 0.47, 0.1), Color("#d94f3d")))
			root.add_child(box(Vector3(0.06, 0.06, 0.06), Vector3(0.07, 0.47, 0.1), Color("#222222")))
		"battery":
			# A battery: a box with a red (+) and a black (-) knob on top, and a stripe
			# that shows how much charge, like on a phone.
			root.add_child(box(Vector3(0.9, 0.8, 0.9), Vector3(0, -0.1, 0), Color("#34383f")))
			root.add_child(box(Vector3(0.92, 0.3, 0.92), Vector3(0, -0.05, 0), color))
			root.add_child(cylinder(0.09, 0.16, Color("#d94f3d"), Vector3.ZERO, Vector3(-0.22, 0.36, 0)))
			root.add_child(cylinder(0.09, 0.16, Color("#222222"), Vector3.ZERO, Vector3(0.22, 0.36, 0)))
		_:
			# A plain box (bigger than one cell for parts with a "footprint").
			var b: Dictionary = PartCatalog.shape_boxes(def)[0]
			root.add_child(box(b.size - Vector3.ONE * 0.02, b.offset, color))
	return root


## The winch body, in design-kit style (grey = mechanism, orange = rope).
## The rope leaves through the front face (-Z), where the hook parks.
static func _winch(root: Node3D, grapple: bool) -> void:
	Kit.rbox(root, Vector3(0.9, 0.12, 0.9), Kit.GREY, Vector3(0, -0.43, 0), 0.04) # base plate
	Kit.hardpoint(root, Vector3(0, -0.37, 0.12), Vector3.UP, 0.22)
	Kit.hardpoint(root, Vector3(0, 0, 0.45), Vector3.BACK, 0.36) # where it bolts on at the back
	var drum_z := 0.2 if grapple else 0.08
	for x: float in [-0.37, 0.37]: # the two cheeks that hold the drum
		Kit.rbox(root, Vector3(0.1, 0.62, 0.56), Kit.GREY, Vector3(x, -0.1, drum_z), 0.04)
		Kit.bolt(root, Vector3(x * 1.15, -0.05, drum_z), Vector3(signf(x), 0, 0), 0.04)
	var drum := Kit.group("Drum", root, Vector3(0, -0.05, drum_z))
	Kit.turned(drum, KitMesh.cylinder_profile(0.19, 0.64, 0.03), Kit.DARK, Vector3.ZERO, Vector3.RIGHT, 20)
	Kit.turned(drum, KitMesh.cylinder_profile(0.25, 0.48, 0.08), Kit.ORANGE, Vector3.ZERO, Vector3.RIGHT, 20) # the rope, wound on
	Kit.rbox(drum, Vector3(0.5, 0.05, 0.06), Kit.ORANGE.darkened(0.3), Vector3(0, 0.25, 0), 0.02) # a stripe, so you see it turn
	if grapple:
		# A launcher tube pointing forwards, with a red ring round its mouth.
		Kit.turned(root, KitMesh.cylinder_profile(0.15, 0.5, 0.04), Kit.GREY, Vector3(0, 0, -0.22), Vector3.FORWARD, 18)
		Kit.turned(root, KitMesh.ring_profile(0.16, 0.06, 0.1, 0.02), Kit.RED, Vector3(0, 0, -0.44), Vector3.FORWARD, 18)
	else:
		# The fairlead: a grey guide the rope runs out through.
		Kit.rbox(root, Vector3(0.32, 0.18, 0.12), Kit.GREY, Vector3(0, -0.05, -0.4), 0.04)
		Kit.socket(root, Vector3(0, -0.05, -0.465), Vector3.FORWARD, 0.05)


## The hook on the end of a winch rope. The rope ties on at the node's middle.
## A winch gets a crane hook; a grappling hook gets three claws.
static func hook_model(grapple: bool) -> Node3D:
	var n := Kit.group("HookModel")
	n.scale = Vector3.ONE * 1.5 # chunky, so you can see it from the driver's seat
	Kit.rbox(n, Vector3(0.2, 0.16, 0.14), Kit.GREY, Vector3(0, 0.04, 0), 0.04) # the block the rope ties to
	Kit.bolt(n, Vector3(0, 0.04, -0.075), Vector3.FORWARD, 0.03)
	Kit.turned(n, KitMesh.cylinder_profile(0.045, 0.22, 0.015), Kit.STEEL, Vector3(0, -0.12, 0), Vector3.UP, 10) # shank
	if grapple:
		for i in 3: # three claws, curling up and out
			var out := Vector3(cos(TAU * i / 3.0), 0, sin(TAU * i / 3.0))
			Kit.rbox(n, Vector3(0.07, 0.24, 0.07), Kit.ORANGE, Vector3(0, -0.26, 0) + out * 0.1, 0.03, Kit.align_y(out + Vector3.UP * 0.5))
			Kit.rbox(n, Vector3(0.06, 0.12, 0.06), Kit.ORANGE, Vector3(0, -0.17, 0) + out * 0.22, 0.025, Kit.align_y(Vector3.UP - out * 0.4))
	else:
		# A J-shaped crane hook: down, round the bottom, and up to a point.
		Kit.rbox(n, Vector3(0.28, 0.08, 0.08), Kit.ORANGE, Vector3(0.06, -0.28, 0), 0.035) # the bottom of the J
		Kit.rbox(n, Vector3(0.08, 0.2, 0.08), Kit.ORANGE, Vector3(0.17, -0.2, 0), 0.035) # the tip, pointing up
		Kit.rbox(n, Vector3(0.08, 0.12, 0.08), Kit.ORANGE, Vector3(-0.04, -0.24, 0), 0.035)
	return n


## Thin parts that share a cell with a full part (a plate under a block) get
## shrunk a hair, so they hide inside it instead of flickering where their sides
## line up exactly with the block's.
const TUCKED_SCALE := 0.98


static func material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	return m


static func box(size: Vector3, offset: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material(color)
	mi.mesh = mesh
	mi.position = offset
	return mi


static func cylinder(radius: float, height: float, color: Color, rot: Vector3, offset := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.material = material(color)
	mi.mesh = mesh
	mi.rotation = rot
	mi.position = offset
	return mi


## A small square icon in the part's colour, for buttons.
static func icon(def: Dictionary, size := 20) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(def.get("color", "#cccccc")))
	return ImageTexture.create_from_image(img)
