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
		var f := Vector3(PartCatalog.footprint(def))
		model.position = Vector3((f.x - 1.0) / 2.0, -0.5, (f.z - 1.0) / 2.0)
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

	# Thin parts (plates, walls, trays) look exactly like their collision boxes.
	# The first box is the main piece; the rest (like a tray's rim) are a bit darker.
	if def.has("shape"):
		var first := true
		for b in PartCatalog.shape_boxes(def):
			var size: Vector3 = b.size
			root.add_child(box((size - Vector3.ONE * 0.02).max(Vector3.ONE * 0.02), b.offset, color if first else color.darkened(0.25)))
			first = false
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
