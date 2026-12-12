class_name PartVisuals
## Builds the 3D look of each part. Shared by the garage and the driving game,
## so a part looks the same in both. Parts with no special look are a rounded
## box in their colour, so a new part in parts.json shows up without any code.
##
## The looks follow the design language (docs/design-language.md): rounded
## edges, grey metal and bolts where parts join, and each part's own colour
## from parts.json for its main body. They're baked with kit/baker.gd, once per
## kind of part, and shared, so a big vehicle stays cheap to draw.

const Baker := preload("res://kit/baker.gd")


## Returns a Node3D centred on the part's grid cell. Turn it with its basis
## (the garage and vehicle do), and any thin "shape" boxes turn with it.
## Propellers have a child called "Spinner" that the vehicle spins. A wheel has
## an axle-centred "Tyre" child; its wrapper preserves the grid anchor in the garage.
static func create(id: String, def: Dictionary, paint := "") -> Node3D:
	var painted := paint != "" and Color.html_is_valid(paint)
	if painted:
		# Never edit the shared catalog: two copies of a part can wear different paint.
		def = def.duplicate()
		def["color"] = paint
	var root := _create(id, def)
	if painted:
		_paint_kit(root, Color(paint))
	return root


## Kit bodies use uniform materials instead of the Baker's vertex colours.
## Recolour their painted panels, keeping rubber, glass and metal readable.
static func _paint_kit(root: Node, color: Color) -> void:
	if root is MeshInstance3D and root.material_override is StandardMaterial3D:
		var material: StandardMaterial3D = root.material_override
		if material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and material.albedo_color.s > 0.2 and material.albedo_color.v > 0.3:
			var key := "%s/%s" % [material.get_instance_id(), color.to_html()]
			if not _paint_materials.has(key):
				var copy: StandardMaterial3D = material.duplicate()
				copy.albedo_color = color
				_paint_materials[key] = copy
			root.material_override = _paint_materials[key]
	for child in root.get_children():
		_paint_kit(child, color)


static var _paint_materials := {}


static func _create(id: String, def: Dictionary) -> Node3D:
	var color := Color(def.get("color", "#cccccc"))
	var root := Node3D.new()
	root.name = id.capitalize()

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

	# Every other part is baked (kit/baker.gd) into a few meshes, once per kind of
	# part: build a vehicle of 60 blocks and they all share one block mesh.
	var key := "%s %d" % [id, def.hash()]
	_bake(root, key, func(b: Baker) -> void: _static_look(b, id, def, color))
	# The bits that move get their own nodes: the propeller's Spinner, the
	# spring's Coil and Foot, the winch's Drum (the vehicle turns and stretches them).
	if def.has("thrust"):
		var blades := Kit.group("Spinner", root, Vector3(0, 0, 0.34))
		var blade := float(def.thrust.get("blade", 0.9))
		_bake(blades, key + " spinner", func(b: Baker) -> void: _blades(b, blade / 2.0, 3, color))
	elif id == "spring":
		var coil := Kit.group("Coil", root, Vector3(0, 0, 0.28)) # the coil grows forwards from the base
		_bake(coil, key + " coil", func(b: Baker) -> void: _coil(b, color))
		var foot := Kit.group("Foot", root, Vector3(0, 0, -0.38))
		_bake(foot, key + " foot", func(b: Baker) -> void: _foot(b))
	elif def.has("grabber"):
		for side in [-1, 1]:
			var slide := Kit.group("SlideLeft" if side < 0 else "SlideRight", root, Vector3(side * 0.32, 0, 0.18))
			slide.scale.x = 0.01
			_bake(slide, key + " slide %d" % side, func(b: Baker) -> void:
				b.rbox(Vector3(1, 0.16, 0.16), Kit.STEEL, Vector3(side * 0.5, 0, 0), 0.025, Basis.IDENTITY, 1))
			var jaw := Kit.group("JawLeft" if side < 0 else "JawRight", root, Vector3(side * 0.32, 0, 0.18))
			jaw.rotation.y = side * -0.4
			_bake(jaw, key + " jaw %d" % side, func(b: Baker) -> void:
				b.rbox(Vector3(0.18, 0.35, 0.62), color, Vector3(0, 0, -0.28), 0.05)
				b.rbox(Vector3(0.3, 0.35, 0.18), color, Vector3(-side * 0.08, 0, -0.59), 0.05)
				b.rbox(Vector3(0.08, 0.25, 0.16), Kit.DARK, Vector3(-side * 0.22, 0, -0.59), 0.02))
	elif def.has("winch"):
		var grapple := float(def.winch.get("shoot_speed", 0)) > 0.0
		var drum := Kit.group("Drum", root, Vector3(0, -0.05, 0.2 if grapple else 0.08))
		_bake(drum, key + " drum", func(b: Baker) -> void: _drum(b))
		# Its head (hook, grappling prongs or claw) parked on the front face, so the
		# three winches look different in the garage too. On a vehicle the real
		# head is its own body, so Accessories hides this one.
		var head := Kit.group("Head", root, Vector3(0, 0.15, -0.62))
		head.add_child(claw_model() if def.winch.get("head", "") == "claw" else hook_model(grapple))
	if def.has("wheel"):
		var anchor := Node3D.new()
		anchor.name = root.name
		root.name = "Tyre"
		root.position = PartCatalog.wheel_origin(def)
		anchor.add_child(root)
		return anchor
	return root


static var _baked := {}


## Adds the meshes `make` draws to `parent`, baking them the first time this `key` is seen.
static func _bake(parent: Node3D, key: String, make: Callable) -> void:
	if not _baked.has(key):
		var b := Baker.new()
		make.call(b)
		_baked[key] = b.commit()
	Baker.instance(parent, _baked[key])


## The part's look, in the design language: rounded edges, grey metal where
## parts join, bolts, and the part's own colour (from parts.json) for its main body.
static func _static_look(b: Baker, id: String, def: Dictionary, color: Color) -> void:
	if def.has("wheel"):
		_wheel(b, def.wheel, color)
		return
	if def.has("grabber"):
		b.rbox(Vector3(0.95, 0.55, 0.3), color, Vector3(0, 0, 0.35), 0.08)
		b.hardpoint(Vector3(0, 0, 0.51), Vector3.BACK, 0.42)
		for side in [-1, 1]:
			b.cyl(0.16, 0.62, Kit.YELLOW, Vector3(side * 0.32, 0, 0.18), Vector3.UP, 0.03, 10)
			b.bolt(Vector3(side * 0.32, 0.32, 0.18), Vector3.UP, 0.07)
		return
	if def.has("winch"):
		_winch(b, color, float(def.winch.get("shoot_speed", 0)) > 0.0)
		return
	if def.has("thrust"):
		# A water propeller: a grey pod with a fin, bolted on at the front. The
		# blades at the back are the Spinner (made in create()).
		b.cyl(0.17, 0.62, Kit.GREY, Vector3.ZERO, Vector3.BACK, 0.06, 14)
		b.cyl(0.12, 0.12, Kit.DARK, Vector3(0, 0, 0.3), Vector3.BACK, 0.02, 12)
		b.rbox(Vector3(0.06, 0.42, 0.3), color.darkened(0.2), Vector3(0, -0.2, -0.05), 0.02, Basis.IDENTITY, 1)
		b.hardpoint(Vector3(0, 0, -0.44), Vector3.FORWARD, 0.32)
		return
	if id == "tractor_cab":
		_tractor_cab(b, color)
		return
	if id == "tow_hitch":
		b.rbox(Vector3(0.26, 0.24, 0.98), color, Vector3.ZERO, 0.05)
		b.hardpoint(Vector3(0, 0, -0.48), Vector3.FORWARD, 0.28)
		b.rbox(Vector3(0.45, 0.15, 0.3), Kit.YELLOW, Vector3(0, 0, 0.35), 0.04)
		b.cyl(0.09, 0.4, Kit.STEEL, Vector3(0, 0.1, 0.35), Vector3.UP, 0.02, 10)
		return
	match id:
		"block":
			_block(b, color)
		"seat":
			_seat(b, color)
		"engine":
			_motor(b, color)
		"battery":
			_battery(b, color)
		"float":
			_tank(b, color, Kit.GREY, false)
		"ballast_tank":
			_tank(b, color, Kit.YELLOW, true)
		"wing", "flat_wing":
			_wing(b, color, float(def.wing.get("camber", 0.0)))
		"spring":
			# A base plate at the back; the coil and foot are their own nodes.
			b.rbox(Vector3(0.94, 0.94, 0.18), Kit.GREY, Vector3(0, 0, 0.39), 0.05, Basis.IDENTITY, 1)
			for c in _corners(0.34):
				b.bolt(Vector3(c.x, c.y, 0.3), Vector3.FORWARD, 0.04)
			b.socket(Vector3(0, 0, 0.3), Vector3.FORWARD, 0.1)
		"hinge":
			_hinge(b, def, color)
		"detacher":
			_detacher(b, color)
		_:
			if def.has("shape"):
				_thin(b, def, color)
			else:
				_plain(b, def, color)


## The four corners of a square `half` from its middle, for bolts.
static func _corners(half: float) -> Array:
	return [Vector2(half, half), Vector2(-half, half), Vector2(-half, -half), Vector2(half, -half)]


## The Wooden Block: a wooden crate with planks and grey metal corner caps.
## The caps line up with the next block's, so a frame looks bolted together.
static func _block(b: Baker, wood: Color) -> void:
	b.rbox(Vector3.ONE * 0.96, wood, Vector3.ZERO, 0.05, Basis.IDENTITY, 2, "paint")
	for y: float in [-0.16, 0.16]: # the gaps between planks, round all four sides
		b.box(Vector3(0.965, 0.025, 0.965), wood.darkened(0.3), Vector3(0, y, 0), Basis.IDENTITY, "paint")
	b.box(Vector3(0.025, 0.965, 0.965), wood.darkened(0.3), Vector3.ZERO, Basis.IDENTITY, "paint") # and across the top
	for x: float in [-0.39, 0.39]:
		for y: float in [-0.39, 0.39]:
			for z: float in [-0.39, 0.39]:
				b.rbox(Vector3.ONE * 0.22, Kit.GREY, Vector3(x, y, z), 0.04, Basis.IDENTITY, 1, "metal")


## The seat: red cushions on a dark frame, with a headrest.
static func _seat(b: Baker, color: Color) -> void:
	b.rbox(Vector3(0.9, 0.14, 0.9), Kit.DARK, Vector3(0, -0.42, 0), 0.04, Basis.IDENTITY, 1)
	for c in _corners(0.36):
		b.bolt(Vector3(c.x, -0.35, c.y), Vector3.UP, 0.03)
	b.rbox(Vector3(0.74, 0.22, 0.7), color, Vector3(0, -0.24, -0.04), 0.09)
	b.rbox(Vector3(0.74, 0.72, 0.2), color, Vector3(0, 0.12, 0.32), 0.09, Basis(Vector3.RIGHT, -0.12))
	b.rbox(Vector3(0.44, 0.22, 0.16), color, Vector3(0, 0.6, 0.37), 0.07)
	b.rbox(Vector3(0.5, 0.04, 0.5), color.lightened(0.15), Vector3(0, -0.12, -0.04), 0.02, Basis.IDENTITY, 1) # a stitched seam
	for s: float in [-1.0, 1.0]:
		b.rbox(Vector3(0.12, 0.34, 0.74), Kit.DARK, Vector3(s * 0.4, -0.18, 0.0), 0.04, Basis.IDENTITY, 1)


## The Electric Motor: a round body with cooling fins lying front-to-back on a
## bolted plate, grey end caps, a copper shaft out of the front and a wire box on top.
static func _motor(b: Baker, color: Color) -> void:
	b.rbox(Vector3(0.92, 0.12, 0.92), Kit.GREY, Vector3(0, -0.44, 0), 0.04, Basis.IDENTITY, 1)
	for c in _corners(0.38):
		b.bolt(Vector3(c.x, -0.38, c.y), Vector3.UP, 0.035)
	for z: float in [-0.25, 0.25]: # the feet it sits on
		b.rbox(Vector3(0.5, 0.18, 0.12), Kit.GREY, Vector3(0, -0.3, z), 0.03, Basis.IDENTITY, 1)
	b.cyl(0.33, 0.7, color, Vector3(0, -0.02, 0.02), Vector3.BACK, 0.05, 16)
	for k in 5:
		b.lathe(KitMesh.ring_profile(0.34, 0.05, 0.05, 0.015, 1), color.darkened(0.25), Vector3(0, -0.02, -0.2 + k * 0.1), Vector3.BACK, 16, "paint")
	for z: float in [-0.36, 0.38]:
		b.cyl(0.3, 0.08, Kit.GREY, Vector3(0, -0.02, z), Vector3.BACK, 0.03, 16)
	b.lathe(KitMesh.ring_profile(0.335, 0.02, 0.08, 0.01, 1), Kit.CREAM, Vector3(0, -0.02, 0.28), Vector3.BACK, 16, "paint")
	b.cyl(0.07, 0.2, Color("#d08a4a"), Vector3(0, -0.02, -0.46), Vector3.BACK, 0.02, 10, "metal")
	b.rbox(Vector3(0.28, 0.16, 0.3), Kit.DARK, Vector3(0, 0.36, 0.08), 0.04, Basis.IDENTITY, 1)
	b.cyl(0.04, 0.08, Kit.RED, Vector3(-0.07, 0.47, 0.08), Vector3.UP, 0.01, 8)
	b.cyl(0.04, 0.08, Color("#1d1f24"), Vector3(0.07, 0.47, 0.08), Vector3.UP, 0.01, 8)


## The Battery: a dark case with corners in the part's colour, red (+) and
## black (-) terminals on top and glowing charge bars on the front.
static func _battery(b: Baker, color: Color) -> void:
	b.rbox(Vector3(0.9, 0.82, 0.9), Kit.DARK.lightened(0.08), Vector3(0, -0.08, 0), 0.08)
	for x: float in [-0.39, 0.39]:
		for z: float in [-0.39, 0.39]:
			b.rbox(Vector3(0.16, 0.86, 0.16), color, Vector3(x, -0.08, z), 0.05, Basis.IDENTITY, 1)
	b.rbox(Vector3(0.6, 0.06, 0.6), Kit.GREY, Vector3(0, 0.34, 0), 0.02, Basis.IDENTITY, 1)
	b.cyl(0.08, 0.14, Kit.RED, Vector3(-0.2, 0.42, 0), Vector3.UP, 0.02, 10)
	b.cyl(0.08, 0.14, Color("#1d1f24"), Vector3(0.2, 0.42, 0), Vector3.UP, 0.02, 10)
	b.rbox(Vector3(0.42, 0.3, 0.04), Color("#1d1f24"), Vector3(0, -0.06, -0.455), 0.02, Basis.IDENTITY, 1)
	for k in 3:
		b.box(Vector3(0.08, 0.2, 0.03), color.lightened(0.35), Vector3(-0.12 + k * 0.12, -0.06, -0.47), Basis.IDENTITY, "glow")


## A tank lying front-to-back: the Float (grey straps) or the Ballast Tank
## (yellow bands and a valve on top, so you can see it fills and empties).
static func _tank(b: Baker, color: Color, band: Color, valve: bool) -> void:
	b.lathe(KitMesh.cylinder_profile(0.44, 0.96, 0.3, 4), color, Vector3.ZERO, Vector3.BACK, 24, "paint")
	for z: float in [-0.24, 0.24]:
		b.lathe(KitMesh.ring_profile(0.445, 0.05, 0.12, 0.02, 1), band, Vector3(0, 0, z), Vector3.BACK, 24, "metal" if band == Kit.GREY else "paint")
	b.rbox(Vector3(0.4, 0.1, 0.62), Kit.GREY, Vector3(0, 0.44, 0), 0.03, Basis.IDENTITY, 1)
	for c in _corners(0.14):
		b.bolt(Vector3(c.x, 0.49, c.y * 1.8), Vector3.UP, 0.025)
	if valve:
		b.cyl(0.05, 0.14, Kit.STEEL, Vector3(0, 0.55, 0), Vector3.UP, 0.01, 8, "metal")
		b.lathe(KitMesh.ring_profile(0.09, 0.04, 0.04, 0.01, 1), Kit.RED, Vector3(0, 0.63, 0), Vector3.UP, 12, "paint")


## A wing board: an airfoil the width of the cell. Cambered (lifting) wings are
## curved on top; flat ones (tails, fins) are the same both sides.
static func _wing(b: Baker, color: Color, camber: float) -> void:
	var foil := KitMesh.airfoil(0.98, 0.12 if camber > 0.0 else 0.09, 0.04 if camber > 0.0 else 0.0, 10)
	var sections := []
	for x: float in [-0.49, 0.49]:
		sections.append(Transform3D(Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3(x, -0.2, 0)))
	b.add_mesh(KitMesh.loft(foil, sections), color, Transform3D.IDENTITY, "paint")
	b.box(Vector3(0.98, 0.02, 0.1), color.darkened(0.2), Vector3(0, -0.2 + (0.05 if camber > 0.0 else 0.045), 0.3)) # the flap line


## A propeller's blades (the Spinner): twisted blades round a pointed hub, pushing along -Z.
static func _blades(b: Baker, radius: float, blades: int, color: Color) -> void:
	var hr := maxf(0.1, radius * 0.22)
	var hub := PackedVector2Array([Vector2(0, -hr * 0.6)])
	for k in 9:
		var a := 0.5 * PI * k / 8
		hub.append(Vector2(hr * cos(a), -hr * 0.6 + hr * 1.5 * sin(a)))
	b.lathe(hub, Kit.GREY, Vector3.ZERO, Vector3.BACK, 16, "metal")
	var foil := KitMesh.airfoil(1.0, 0.2, 0.04, 8)
	var sections := []
	for k in 5:
		var t := k / 4.0
		var r := lerpf(hr * 0.6, radius, t)
		var chord := lerpf(radius * 0.5, radius * 0.3, t) * (0.6 if k == 4 else 1.0)
		var pitch := deg_to_rad(lerpf(55, 20, t))
		var cd := Vector3(0, cos(pitch), sin(pitch)) * chord
		var td := Vector3(0, -sin(pitch), cos(pitch)) * chord
		sections.append(Transform3D(Basis(cd, td, Vector3.RIGHT), Vector3(r, 0, 0)))
	var blade := KitMesh.loft(foil, sections)
	for i in blades:
		b.add_mesh(blade, color, Transform3D(Basis(Vector3.BACK, TAU * i / blades), Vector3.ZERO), "paint")


## The spring's coil: rings and a rod, grown forwards (-Z) from its base.
static func _coil(b: Baker, color: Color) -> void:
	for i in 4:
		b.lathe(KitMesh.ring_profile(0.28, 0.07, 0.07, 0.03, 2), color, Vector3(0, 0, -(i + 0.5) * 0.55 / 4.0), Vector3.BACK, 16, "metal")
	b.cyl(0.07, 0.55, Kit.STEEL, Vector3(0, 0, -0.275), Vector3.BACK, 0.02, 10, "metal")


## The spring's foot: an orange pad that kicks out.
static func _foot(b: Baker) -> void:
	b.rbox(Vector3(0.8, 0.8, 0.12), Kit.ORANGE, Vector3.ZERO, 0.05, Basis.IDENTITY, 1)
	b.rbox(Vector3(0.6, 0.6, 0.04), Kit.ORANGE.darkened(0.25), Vector3(0, 0, -0.06), 0.02, Basis.IDENTITY, 1)


## The winch's drum: rope wound on a dark drum, with a stripe so you see it turn.
static func _drum(b: Baker) -> void:
	b.cyl(0.19, 0.64, Kit.DARK, Vector3.ZERO, Vector3.RIGHT, 0.03, 20)
	b.cyl(0.25, 0.48, Kit.ORANGE, Vector3.ZERO, Vector3.RIGHT, 0.08, 20)
	b.rbox(Vector3(0.5, 0.05, 0.06), Kit.ORANGE.darkened(0.3), Vector3(0, 0.25, 0), 0.02, Basis.IDENTITY, 1)


## The Hinge: a grey box in the front half of the cell, with the orange pin it
## swings round on top and two knuckles holding it. The pin runs left-right (x),
## at the "anchor" from parts.json.
static func _hinge(b: Baker, def: Dictionary, color: Color) -> void:
	var a: Array = def.hinge.get("anchor", [0, 0.5, 0])
	var at := Vector3(a[0], a[1], a[2])
	b.rbox(Vector3(0.96, 0.96, 0.46), color, Vector3(0, 0, -0.25), 0.05)
	for c in _corners(0.36):
		b.bolt(Vector3(c.x, c.y, -0.48), Vector3.FORWARD, 0.03)
	b.cyl(0.07, 1.02, Color("#e8a33d"), at, Vector3.RIGHT, 0.02, 12, "metal")
	for x: float in [-0.34, 0.34]:
		b.rbox(Vector3(0.2, 0.24, 0.22), Kit.DARK.lightened(0.2), Vector3(x, at.y - 0.1, at.z), 0.04, Basis.IDENTITY, 1)
		b.cyl(0.12, 0.2, Kit.DARK.lightened(0.2), at + Vector3(x, 0, 0), Vector3.RIGHT, 0.03, 12)


## The Detacher: two halves of a coupling with an orange seam where it splits,
## and a red button on the front you press to let go.
static func _detacher(b: Baker, color: Color) -> void:
	for z: float in [-0.26, 0.26]:
		b.rbox(Vector3(0.96, 0.96, 0.44), color, Vector3(0, 0, z), 0.07)
	b.rbox(Vector3(1.0, 1.0, 0.12), Kit.DARK.lightened(0.2), Vector3.ZERO, 0.03, Basis.IDENTITY, 1)
	for c in _corners(0.4):
		b.bolt(Vector3(c.x, c.y, 0.065), Vector3.BACK, 0.03)
		b.bolt(Vector3(c.x, c.y, -0.065), Vector3.FORWARD, 0.03)
	b.cyl(0.14, 0.08, Kit.GREY, Vector3(0, 0, -0.49), Vector3.BACK, 0.02, 14)
	b.cyl(0.1, 0.08, Kit.RED, Vector3(0, 0, -0.53), Vector3.BACK, 0.03, 14)


## Thin parts (plates, walls, trays) look like their collision boxes, rounded a
## little, with a bolt near each corner of the big faces. The first box is the
## main piece; the rest (like a tray's rim) are a bit darker.
static func _thin(b: Baker, def: Dictionary, color: Color) -> void:
	var first := true
	for bx in PartCatalog.shape_boxes(def):
		var size: Vector3 = (bx.size as Vector3 - Vector3.ONE * 0.02).max(Vector3.ONE * 0.02)
		var c := color if first else color.darkened(0.25)
		b.rbox(size, c, bx.offset, minf(0.03, size[size.min_axis_index()] * 0.4), Basis.IDENTITY, 1, "paint")
		if first:
			var axis := size.min_axis_index() # the thin direction: bolts go on those faces
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			for s: float in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[axis] = s
				for corner in _corners(1.0):
					var p: Vector3 = bx.offset + n * size[axis] / 2.0
					p[u] += corner.x * (size[u] / 2.0 - 0.1)
					p[v] += corner.y * (size[v] / 2.0 - 0.1)
					b.bolt(p, n, 0.03)
		first = false


## Any other part: a rounded box in its colour, with bolts on top (bigger for
## parts with a "footprint").
static func _plain(b: Baker, def: Dictionary, color: Color) -> void:
	var bx: Dictionary = PartCatalog.shape_boxes(def)[0]
	var size: Vector3 = bx.size - Vector3.ONE * 0.02
	b.rbox(size, color, bx.offset, 0.07)
	for c in _corners(0.36):
		b.bolt(bx.offset + Vector3(c.x * size.x, size.y, c.y * size.z) / 2.0 * 0.9 + Vector3(0, 0.02, 0), Vector3.UP, 0.035)


## The Farm Tractor's body, drawn in the cab part's own frame (x middle 0.5, the
## front is -Z). A friendly farm tractor, not a hot rod: a solid yellow body with
## a sloping bonnet, a round-eyed face and a glazed cab with a cream roof, sitting high
## over the big rear tyres. Nothing bare: the frame is covered, and the
## axles are short grey hubs hidden behind the tyres. Looks only: the colliders come
## from "shape" in parts.json and are unchanged.
static func _tractor_cab(b: Baker, color: Color) -> void:
	var lamp := Color(1.0, 0.95, 0.7)
	var mid := 0.5 # the part's middle, in x
	var dark := color.darkened(0.35) # the same yellow, in shade, for trim
	# No frame slab: just a small dark axle block between the front tyres, and a short
	# stub from the body to each tyre's inner face (front 1.3 m, rear 1.14 m out).
	b.rbox(Vector3(1.5, 0.38, 0.6), Kit.DARK, Vector3(mid, -0.12, 0.0), 0.08)
	for side in [-1.0, 1.0]:
		# In the game the springs let each tyre hang a little below its anchor, so the
		# stubs sit a bit lower than the anchor to line up with the hubs there.
		b.cyl(0.17, 0.55, Kit.GREY, Vector3(mid + side * 1.025, -0.12, 0.0), Vector3.RIGHT, 0.03, 12)
		b.cyl(0.22, 0.4, Kit.GREY, Vector3(mid + side * 0.945, 0.36, 1.5), Vector3.RIGHT, 0.03, 12)
	# Everything above sits half a metre up (the heavy chassis, in "shape", stays low).
	b.push_at(Vector3(0, 0.5, 0))
	# Body tub: one deep, rounded block from nose to tail, so no frame shows.
	b.rbox(Vector3(1.5, 0.55, 2.9), color, Vector3(mid, -0.2, 1.0), 0.16)
	# Bonnet: sloping, with a narrower top and a rounded nose.
	b.rbox(Vector3(1.2, 0.7, 1.4), color, Vector3(mid, 0.4, 0.15), 0.2)
	b.rbox(Vector3(0.95, 0.22, 1.25), color.lightened(0.1), Vector3(mid, 0.78, 0.2), 0.1)
	# Face: a cream grille with horizontal slats, and two round lamps either side.
	b.rbox(Vector3(0.6, 0.4, 0.06), Kit.CREAM, Vector3(mid, 0.38, -0.56), 0.03)
	for i in 3:
		b.rbox(Vector3(0.5, 0.04, 0.05), dark, Vector3(mid, 0.27 + i * 0.11, -0.6), 0.012)
	for x in [mid - 0.47, mid + 0.47]:
		b.cyl(0.13, 0.09, Kit.STEEL, Vector3(x, 0.45, -0.55), Vector3.FORWARD, 0.03, 14)
		b.cyl(0.095, 0.06, lamp, Vector3(x, 0.45, -0.6), Vector3.FORWARD, 0.02, 14, "glow")
	# A chunky front weight, same colour as the body.
	b.rbox(Vector3(0.9, 0.3, 0.22), dark, Vector3(mid, -0.12, -0.6), 0.07)
	# Exhaust: a slim chimney with a flap cap.
	b.cyl(0.055, 0.7, Kit.GREY, Vector3(mid + 0.32, 1.1, 0.05), Vector3.UP, 0.02, 10)
	b.cyl(0.09, 0.05, Kit.DARK, Vector3(mid + 0.32, 1.47, 0.05), Vector3.UP, 0.02, 10)
	# Cab: seat and wheel inside, glass all round, four yellow posts, cream roof.
	b.rbox(Vector3(1.6, 0.12, 1.5), dark, Vector3(mid, 0.1, 1.75), 0.04) # floor
	b.rbox(Vector3(0.62, 0.14, 0.55), Kit.RED, Vector3(mid, 0.3, 1.95), 0.05)
	b.rbox(Vector3(0.62, 0.6, 0.12), Kit.RED, Vector3(mid, 0.65, 2.2), 0.05)
	var tilt := Vector3(0, 0.6, -0.8).normalized()
	b.cyl(0.2, 0.05, Kit.DARK, Vector3(mid, 0.66, 1.38), tilt, 0.015, 14) # steering wheel
	b.cyl(0.03, 0.4, Kit.GREY, Vector3(mid, 0.48, 1.3), tilt, 0.01, 8)
	b.box(Vector3(1.5, 1.4, 1.4), Color(0.7, 0.85, 1.0), Vector3(mid, 0.8, 1.75), Basis.IDENTITY, "glass")
	for x in [mid - 0.75, mid + 0.75]:
		for z in [1.05, 2.45]:
			b.rbox(Vector3(0.13, 1.5, 0.13), color, Vector3(x, 0.85, z), 0.04)
	b.rbox(Vector3(1.7, 0.12, 1.7), Kit.CREAM, Vector3(mid, 1.62, 1.75), 0.06)
	for x in [mid - 0.5, mid + 0.5]:
		b.cyl(0.06, 0.07, lamp, Vector3(x, 1.71, 1.1), Vector3.UP, 0.015, 10, "glow") # work lamps
	# Rear: a drawbar block where the Tow Hitch fits.
	b.rbox(Vector3(0.5, 0.22, 0.3), Kit.GREY, Vector3(mid, -0.35, 2.45), 0.05)
	# The hook mount (parts.json "mounts": hook) in the middle of the back, so a
	# Grappling Hook pulls straight and doesn't twist the tractor round.
	b.rbox(Vector3(0.9, 0.9, 0.1), Kit.GREY, Vector3(mid, 0.35, 2.5), 0.04)
	b.hardpoint(Vector3(mid, 0.35, 2.55), Vector3.BACK, 0.36)
	b.pop()


## A wheel: a tyre with chunky tread, a yellow hub and bolts. Its axle runs along X.
## tread "spokes" is a bike wheel instead: a thin tyre, a yellow rim and wire spokes.
static func _wheel(b: Baker, w: Dictionary, tyre: Color) -> void:
	var radius := float(w.get("radius", 0.45))
	var width := float(w.get("width", 0.4))
	if w.get("tread", "") == "spokes":
		_bike_wheel(b, radius, width, tyre)
		return
	var tread := radius * 0.14
	var ro := radius - tread
	var ri := radius * 0.55
	b.lathe(KitMesh.ring_profile((ri + ro) * 0.5, ro - ri, width, 0.08, 2), tyre, Vector3.ZERO, Vector3.RIGHT, 24, "paint")
	var count := 14 if w.get("tread", "") == "chevron" else 18 if radius > 1.0 else 12
	for i in count:
		var a := TAU * i / count
		var radial := Vector3(0, cos(a), sin(a))
		var frame := Basis(Vector3.RIGHT, a)
		if w.get("tread", "") == "chevron":
			for side in [-1.0, 1.0]:
				# Two slanted lugs meet in a V across the tyre's rolling surface.
				b.rbox(Vector3(width * 0.55, tread * 1.5, radius * 0.13), tyre, Vector3(side * width * 0.24, 0, 0) + radial * (ro + tread * 0.3), 0.025, frame * Basis(Vector3.UP, side * 0.5), 1, "paint")
		else:
			for side in ([0.0] if radius < 0.5 else [-1.0, 1.0]):
				b.rbox(Vector3(width * (0.88 if radius < 0.5 else 0.44), tread * 1.5, radius * 0.2), tyre, Vector3(side * width * 0.25, 0, 0) + radial * (ro + tread * 0.3), 0.025, frame, 1, "paint")

	b.cyl(ri * 1.02, width * 0.8, Kit.YELLOW, Vector3.ZERO, Vector3.RIGHT, 0.04, 20, "paint")
	b.cyl(ri * 0.38, width * 0.95, Kit.GREY, Vector3.ZERO, Vector3.RIGHT, 0.03, 14)
	for s: float in [-1.0, 1.0]:
		for i in 5:
			var a := TAU * i / 5
			b.bolt(Vector3(s * width * 0.4, cos(a) * ri * 0.66, sin(a) * ri * 0.66), Vector3(s, 0, 0), 0.03)


## A bike wheel: a round thin tyre, a yellow rim inside it, a grey hub, and spokes
## from the hub to the rim (crossing, like a real one). Axle along X.
static func _bike_wheel(b: Baker, radius: float, width: float, tyre: Color) -> void:
	var tube := radius * 0.16 # how fat the tyre is
	b.lathe(KitMesh.ring_profile(radius - tube, tube * 2.0, width, 0.06, 2), tyre, Vector3.ZERO, Vector3.RIGHT, 28, "paint")
	var rim := radius - tube * 2.0
	b.lathe(KitMesh.ring_profile(rim - 0.025, 0.05, width * 0.7, 0.02, 1), Kit.YELLOW, Vector3.ZERO, Vector3.RIGHT, 28, "metal")
	b.cyl(0.07, width * 1.3, Kit.GREY, Vector3.ZERO, Vector3.RIGHT, 0.02, 12, "metal") # the hub
	var spokes := 16
	for i in spokes:
		var a := TAU * i / spokes
		var side := -1.0 if i % 2 == 0 else 1.0 # every other spoke leaves the other end of the hub
		var from := Vector3(side * width * 0.5, cos(a + 0.35) * 0.06, sin(a + 0.35) * 0.06)
		var to := Vector3(0, cos(a) * rim, sin(a) * rim)
		var mid := (from + to) / 2.0
		var along := (to - from).normalized()
		var x := along.cross(Vector3.RIGHT).normalized()
		b.box(Vector3(0.018, from.distance_to(to), 0.018), Kit.GREY.lightened(0.2), mid, Basis(x, along, x.cross(along)), "metal")


## The winch body. The base plate and the cheeks are the part's own colour
## (Winch grey, Grappling Hook red, Claw Winch yellow), so you can tell them
## apart; the head parked on the front says the rest. The rope leaves through
## the front face (-Z), where the head parks. The drum is its own node (create()).
static func _winch(b: Baker, color: Color, grapple: bool) -> void:
	b.rbox(Vector3(0.9, 0.12, 0.9), color, Vector3(0, -0.43, 0), 0.04, Basis.IDENTITY, 1) # base plate
	b.hardpoint(Vector3(0, -0.37, 0.12), Vector3.UP, 0.22)
	b.hardpoint(Vector3(0, 0, 0.45), Vector3.BACK, 0.36) # where it bolts on at the back
	var drum_z := 0.2 if grapple else 0.08
	for x: float in [-0.37, 0.37]: # the two cheeks that hold the drum
		b.rbox(Vector3(0.1, 0.62, 0.56), color, Vector3(x, -0.1, drum_z), 0.04, Basis.IDENTITY, 1)
		b.bolt(Vector3(x * 1.15, -0.05, drum_z), Vector3(signf(x), 0, 0), 0.04)
	if grapple:
		# A launcher tube pointing forwards, with a red ring round its mouth.
		b.cyl(0.15, 0.5, Kit.GREY, Vector3(0, 0, -0.22), Vector3.FORWARD, 0.04, 18)
		b.lathe(KitMesh.ring_profile(0.16, 0.06, 0.1, 0.02, 1), Kit.RED, Vector3(0, 0, -0.44), Vector3.FORWARD, 18, "paint")
	else:
		# The fairlead: a grey guide the rope runs out through.
		b.rbox(Vector3(0.32, 0.18, 0.12), Kit.GREY, Vector3(0, -0.05, -0.4), 0.04, Basis.IDENTITY, 1)
		b.socket(Vector3(0, -0.05, -0.465), Vector3.FORWARD, 0.05)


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


## The claw on the end of a Claw Winch's rope: a grey hub with four orange
## fingers. Each finger hangs from a pivot node "Finger0".."Finger3" that turns
## round its own X: open = swung out (the vehicle sets it every frame, see
## Accessories.update_looks), closed = curled under what it holds.
const CLAW_OPEN := 0.75 # radians a finger swings out when the claw is open

static func claw_model() -> Node3D:
	var n := Kit.group("HookModel")
	n.scale = Vector3.ONE * 1.4 # chunky, so you can see it from the driver's seat
	Kit.turned(n, KitMesh.cylinder_profile(0.24, 0.22, 0.05), Kit.GREY, Vector3(0, 0.02, 0), Vector3.UP, 16) # the hub
	Kit.turned(n, KitMesh.cylinder_profile(0.08, 0.14, 0.02), Kit.STEEL, Vector3(0, 0.18, 0), Vector3.UP, 10) # where the rope ties on
	for i in 4:
		var out := Vector3(cos(TAU * i / 4.0 + PI / 4.0), 0, sin(TAU * i / 4.0 + PI / 4.0))
		Kit.bolt(n, Vector3(0, 0.08, 0) + out * 0.2, out, 0.03)
		# The pivot: its X is along the hub's edge, so turning it swings the finger out.
		var mount := Kit.group("Mount%d" % i, n, Vector3(0, -0.08, 0) + out * 0.2, Basis(out.cross(Vector3.UP).normalized(), Vector3.UP, -out).orthonormalized())
		var pivot := Kit.group("Finger%d" % i, mount)
		# Built pointing down and a little out (-Z of the pivot is "out"): an upper
		# bar, then a tip curling back in under the load.
		Kit.rbox(pivot, Vector3(0.09, 0.42, 0.09), Kit.ORANGE, Vector3(0, -0.19, -0.06), 0.04, Basis(Vector3.RIGHT, -0.3))
		Kit.rbox(pivot, Vector3(0.08, 0.08, 0.2), Kit.ORANGE, Vector3(0, -0.38, 0.0), 0.035)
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
