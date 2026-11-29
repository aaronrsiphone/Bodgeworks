class_name Vehicle
extends RigidBody3D
## A vehicle built from a blueprint.
##
## "Compiling" a blueprint: every part becomes a collision box + mesh on this ONE
## rigid body. Mass, centre of mass and inertia are summed from the parts. Then
## every physics tick each part pushes on the body at its own position:
##   wheels     -> raycast suspension, drive, grip
##   propellers -> thrust, shared out by the control allocator (control_allocator.gd)
##   engines    -> a POWER budget that the wheels and propellers share
##   wings      -> lift and drag from the air flowing over them
##   everything -> buoyancy and drag when it is under water
## Parts wired to an accessory button (1/2/3) also do something when it's pressed:
##   springs    -> kick the ground or a crate
## Pushing at the part's position (not the middle) is what makes off-centre
## thrust turn you and heavy parts tip you.
##
## Battery: the electric motors ("engine" parts) use charge for the power they
## actually deliver to wheels on the ground and propellers that can push. Full
## throttle on the road = full drain; wheels spinning in the air or a water propeller
## on dry land use nothing. When the battery is flat, wheels and propellers stop
## pushing. A new vehicle (respawn, mission restart, back to the garage) always
## starts fully charged.

const CELL := 1.0 # metres per grid cell
# Physics layers (named in Project Settings > Layer Names > 3D Physics).
const LAYER_WORLD := 1 # ground, ramps, walls
const LAYER_PROPS := 2 # crates and cargo
const LAYER_VEHICLES := 4
const GRAVITY := 9.8
const PARK_SPEED := 0.5 # m/s: with no throttle, wheels hold still while the vehicle creeps slower than this
const AIR_DRAG := 0.4
const WATER_DRAG_UP := 300.0 # strong: stops bobbing and bouncing out
const WATER_DRAG_FORWARD := 40.0 # weak: so propellers can push you along
const WATER_DRAG_SIDE := 200.0 # like a keel: you carve turns instead of sliding sideways
## Big parts float in little blocks this big (metres), so they can right themselves.
const FLOAT_STEP := 0.5
# Wings (per-wing numbers like area and stall angle live in data/parts.json).
const AIR_DENSITY := 10.0 # kg per m3. Real air is 1.2; ours is much thicker so heavy wooden planes can fly.
const WING_SLOPE := 5.0 # how fast lift grows as the nose tips up (per radian, about 0.09 per degree)
const WING_DRAG := 0.02 # drag of the wing slicing edge-on through the air
const WING_INDUCED := 0.05 # extra drag that comes with making lift (lift is never free)
const WING_STALLED := 0.8 # lift after a stall, like a flat board held in the wind

# The flight computer for lift rotors (propellers pointing up or down, like a drone's).
const CLIMB_SPEED := 4.0 # m/s up while W is held, and down while S is held
const CLIMB_GAIN := 2.0 # how hard it works to reach that speed (higher = snappier)
const LEVEL_GAIN := 30.0 # how hard it pulls the vehicle back to level (per s²)
const LEVEL_DAMPING := 10.0 # stops it wobbling as it levels (per s)
const TURN_RATE := 1.5 # how fast A/D spin it round (radians per second, about 85°)
const TURN_GAIN := 2.0 # how far propellers tilt to reach that turning speed
const YAW_GAIN := 12.0 # how hard propellers push to reach that turning speed (per second)

# --- Sharing out the push between propellers (see control_allocator.gd) ---
# How much each wish matters when the propellers can't do everything at once.
# Bigger wins. Level matters most: better to climb slowly than to tip over.
const W_LEVEL := 100.0 # stay level (hover only)
const W_HEIGHT := 10.0 # hold the height, or climb as asked (hover only)
const W_TURN := 1.0 # turn as fast as A/D ask (and stop turning when let go, in hover)
const W_SIDE := 10.0 # don't shove the vehicle sideways while turning (worse than turning slowly)
const W_FORWARD := 1.0 # push forwards as W asks (driving)
const ALLOC_LAMBDA := 0.001 # a tiny nudge so a propeller that can't help stays still
## A vehicle counts as able to hover when its propellers can lift this many times its weight.
const HOVER_MARGIN := 1.0

const Allocator := preload("res://vehicle/control_allocator.gd")

# Set these from outside (the player's controls).
var throttle := 0.0 # -1 reverse .. +1 forward
var steer := 0.0 # -1 right .. +1 left
var brake := false
## Accessory buttons held down right now ([unused, 1, 2, 3]). main.gd sets them.
## Propellers and wheels wired to a button run only while it's held.
var held := [false, false, false, false]

var blueprint_name := ""
var parts: Array[Dictionary] = []
var wheels: Array[Dictionary] = []
var thrusters: Array[Dictionary] = []
var wings: Array[Dictionary] = []
var engine_force := 0.0 # the most push all engines together give at a standstill (N)
var engine_power := 0.0 # how much push they can keep up as you go faster (W = N x m/s)
var has_seat := false
var charge := 0.0 # battery charge left
var charge_capacity := 0.0 # charge when full
var battery_use := 0.0 # charge used per second at full power (all motors together)
var engine_load := 0.0 # how much of the engine power is being used right now (0..1)
var has_batteries := false # false = only the reserve can under the seat
## Accessory buttons: button number (1-3) -> the parts wired to it.
var buttons := {}
var winches: Array[Dictionary] = [] # winch and grappling hook parts (see "winches" below)

var _steer_angle := 0.0
var _lift_armed := false # hovering starts the first time you press W (or a wired propeller's button)
var hovering := false # true while the propellers are flying the vehicle (see _run_propellers)
var _spring := 0.0
var _damper := 0.0
var _reset_requested := false


## Builds the vehicle's parts from a blueprint dictionary (see data/blueprints).
func build(blueprint: Dictionary) -> void:
	blueprint_name = blueprint.get("name", "Vehicle")
	name = blueprint_name
	collision_layer = LAYER_VEHICLES
	collision_mask = LAYER_WORLD | LAYER_PROPS | LAYER_VEHICLES
	# Slippery body: things you push slide along it instead of dragging the nose up.
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.2

	# Parts that aren't touching the rest of the vehicle get left behind, so they
	# don't fly along glued to nothing. (The garage drops them when you remove the
	# part holding them; this catches older saved vehicles.) "loose" counts parts in
	# neighbouring cells as touching, the way older garages built them.
	var entries: Array = []
	var placed: Array = []
	for entry in blueprint.get("parts", []):
		if not PartCatalog.get_part(entry.get("part", "")).is_empty():
			entries.append(entry)
			placed.append(PartCatalog.placed_from_entry(entry))
	var attached := PartCatalog.main_group(placed, true)
	if attached.size() < entries.size():
		push_warning("'%s': %d part(s) aren't touching the vehicle, so they were left behind." % [blueprint_name, entries.size() - attached.size()])
	var tucked := PartCatalog.tucked_thin_parts(placed)

	var total_mass := 0.0
	var weighted := Vector3.ZERO
	for i in entries.size():
		if not attached.has(i):
			continue
		var entry: Dictionary = entries[i]
		var def := PartCatalog.get_part(entry.get("part", ""))
		var cell: Array = entry.get("pos", [0, 0, 0])
		var p := {
			"id": entry["part"],
			"def": def,
			"pos": Vector3(cell[0], cell[1], cell[2]) * CELL,
			"basis": PartCatalog.rot_basis(int(entry.get("rot", 0))),
			"rot": int(entry.get("rot", 0)),
			"button": int(entry.get("button", 0)), # 0 = not wired to a button
			"mass": float(def.get("mass", 10)),
			"buoyancy": float(def.get("buoyancy", 0)), # changes while a ballast tank floods (see _run_ballast)
			"tucked": tucked.has(i), # a thin part inside a full part's cell
		}
		_add_boxes(p)
		parts.append(p)
		total_mass += p.mass
		weighted += (p.pos + p.middle) * p.mass

	if parts.is_empty():
		push_error("Blueprint '%s' has no parts" % blueprint_name)
		return

	# Mass properties: summed from the parts.
	var com := weighted / total_mass
	# Shift everything so the vehicle's origin sits under its centre of mass,
	# wherever it was built on the garage grid.
	var shift := Vector3(com.x, 0.0, com.z)
	for p in parts:
		p.pos -= shift
	com -= shift
	mass = total_mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = com
	# Inertia (how hard it is to spin): every box adds its own spin resistance,
	# plus more the further it is from the centre of mass.
	var inertia_sum := Vector3.ZERO
	for p in parts:
		for b in p.boxes:
			var m: float = p.mass * b.share
			var s: Vector3 = b.size
			var d: Vector3 = p.pos + b.offset - com
			inertia_sum += Vector3(
				m * (s.y * s.y + s.z * s.z) / 12.0 + m * (d.y * d.y + d.z * d.z),
				m * (s.x * s.x + s.z * s.z) / 12.0 + m * (d.x * d.x + d.z * d.z),
				m * (s.x * s.x + s.y * s.y) / 12.0 + m * (d.x * d.x + d.y * d.y))
	inertia = inertia_sum

	for p in parts:
		_add_part(p, com)

	var f := battery_for(parts.map(func(p): return p.def))
	charge_capacity = f.capacity
	battery_use = f.use
	has_batteries = f.batteries > 0
	charge = charge_capacity

	# Self-tuning suspension: soft enough to soak up bumps, stiff enough to carry the weight.
	if not wheels.is_empty():
		var travel: float = wheels[0].travel
		var load_per_wheel := total_mass * GRAVITY / wheels.size()
		_spring = load_per_wheel / (travel * 0.45)
		_damper = 2.0 * 0.5 * sqrt(_spring * total_mass / wheels.size())

	if not has_seat:
		push_warning("'%s' has no seat, so nobody can drive it." % blueprint_name)
	if engine_power == 0.0:
		push_warning("'%s' has no engine, so wheels and propellers won't push." % blueprint_name)


## Works out the boxes a part is made of (from "shape" in parts.json), turned the
## way the part faces. Thin parts like plates are just smaller boxes. Stores:
##   p.boxes   [{size, offset, share}], share = the part of its mass in that box
##   p.middle  where its weight is, from the middle of its cell
##   p.height  how tall it is, for working out how much of it is under water
func _add_boxes(p: Dictionary) -> void:
	var boxes: Array[Dictionary] = []
	var volume := 0.0
	for b in PartCatalog.shape_boxes(p.def):
		var size: Vector3 = (p.basis * b.size).abs() * CELL # turned 90 degrees, x and z swap
		var vol := size.x * size.y * size.z
		# "density" (default 1) makes a box heavier for its size, like a keel.
		boxes.append({"size": size, "offset": p.basis * b.offset * CELL, "volume": vol, "heft": vol * float(b.density)})
		volume += vol
	var middle := Vector3.ZERO
	var low := INF
	var high := -INF
	var heft := 0.0
	for b in boxes:
		heft += b.heft
	for b in boxes:
		b.share = b.heft / heft # bigger (and denser) boxes get more of the weight
		b.float_share = b.volume / volume # ...but the water lifts by size only
		middle += b.offset * b.share
		low = minf(low, b.offset.y - b.size.y / 2.0)
		high = maxf(high, b.offset.y + b.size.y / 2.0)
	p.boxes = boxes
	p.middle = middle
	p.height = high - low
	# Where the water pushes on it. Most parts: one point at their middle. A big
	# part (a submarine hull) is cut into little blocks FLOAT_STEP metres big, each
	# with its share of the buoyancy and drag. That way a hull that tips over gets
	# pushed up harder on its low side and rights itself, like a real boat.
	var cells := PartCatalog.cells(p.def, Vector3i.ZERO, int(p.rot))
	var floats: Array[Dictionary] = []
	if cells.size() == 1:
		floats.append({"at": middle, "height": p.height, "share": 1.0})
	else:
		for b in boxes:
			var size: Vector3 = b.size
			var n := (size / FLOAT_STEP).ceil().max(Vector3.ONE)
			var piece: Vector3 = b.size / n
			var share: float = b.float_share / (n.x * n.y * n.z)
			for i in int(n.x):
				for j in int(n.y):
					for k in int(n.z):
						var at: Vector3 = b.offset - b.size / 2.0 + piece * (Vector3(i, j, k) + Vector3.ONE * 0.5)
						floats.append({"at": at, "height": piece.y, "share": share})
	p.floats = floats
	p.cells = cells.size()


func _add_part(p: Dictionary, com: Vector3) -> void:
	var def: Dictionary = p.def
	if def.has("wheel"):
		var w: Dictionary = def.wheel
		var visual := PartVisuals.create(p.id, def)
		visual.position = p.pos
		add_child(visual)
		var wheel := {
			"id": p.id,
			"def": def,
			"button": p.button, # 0 = drives with W/S; 1-3 = drives only while that button is held
			"command": 0.0, # -1..1, what it's told to do this tick
			"drive": 0.0, # its share of the engine push this tick (N)
			"pos": p.pos,
			"radius": float(w.radius),
			"travel": float(w.travel),
			"grip": float(w.get("grip", 1.0)),
			"steers": p.pos.z < com.z - 0.1, # wheels in front of the middle steer
			"visual": visual,
			"spin": 0.0,
			"grounded": false,
			"hit": {},
			"ray_from": Vector3.ZERO,
		}
		wheels.append(wheel)
		if p.button > 0:
			buttons.get_or_add(p.button, []).append(wheel)
		return # wheels touch the ground with rays, not collision boxes

	# One collision box per box in the part's shape (a whole cell if it has no shape).
	# A touch smaller than the real size so neighbouring parts don't overlap.
	for b in p.boxes:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = (b.size - Vector3.ONE * 0.02).max(Vector3.ONE * 0.02)
		shape.shape = box
		shape.position = p.pos + b.offset
		add_child(shape)

	var root := PartVisuals.create(p.id, def)
	root.position = p.pos
	root.basis = p.basis
	if p.tucked:
		root.scale = Vector3.ONE * PartVisuals.TUCKED_SCALE
	add_child(root)
	p["root"] = root
	var spinner := root.find_child("Spinner", true, false) # the kit propeller keeps it one level down
	if spinner:
		p["spinner"] = spinner

	if def.has("seat"):
		has_seat = true
	if def.has("engine"):
		engine_force += float(def.engine.force)
		engine_power += float(def.engine.get("power", 0))
	if def.has("thrust"):
		p["thrust"] = float(def.thrust.force)
		p["swivel"] = deg_to_rad(float(def.thrust.get("steer", 0)))
		p["air"] = float(def.thrust.get("air", 1.0))
		p["water"] = float(def.thrust.get("water", 1.0))
		p["grip"] = 0.0 # how well it can push right now, set every tick
		p["push"] = 0.0 # newtons this tick, decided by _run_propellers
		p["budget_weight"] = 0.0 # its share of the power budget this tick
		thrusters.append(p)
	if def.has("wing"):
		p["area"] = float(def.wing.get("area", 1.0))
		p["lift"] = float(def.wing.get("lift", 1.0))
		p["stall"] = deg_to_rad(float(def.wing.get("stall", 15)))
		p["camber"] = float(def.wing.get("camber", 0.0))
		wings.append(p)
	if def.has("spring"):
		p["cooldown_left"] = 0.0 # seconds until it can kick again
		p["kick_time"] = 99.0 # seconds since it last kicked (drives the animation)
	if def.has("winch"):
		_add_winch(p)
	if p.button > 0 and PartCatalog.uses_button(def):
		if not buttons.has(p.button):
			buttons[p.button] = []
		buttons[p.button].append(p)


# --- accessory buttons -------------------------------------------------------
# main.gd calls press_button(n) when you press 1/2/3. Every part wired to that
# button gets activated in the next physics tick. To add a new kind of
# button part: add its behaviour name to PartCatalog.BUTTON_BEHAVIOURS and
# write an _activate_<name>(part) function below. That's all.

var _pressed: Array[int] = []


## Press accessory button n (1-3). Safe to call any time; the work happens in the physics tick.
## True for a boat that can't move on land: no wheels, and every propeller is a water
## propeller (no push out of water). The test map starts these in the pond (see main.gd).
func water_only() -> bool:
	if not wheels.is_empty() or thrusters.is_empty():
		return false
	for t in thrusters:
		if t.air > 0.0:
			return false
	return true


func press_button(n: int) -> void:
	if buttons.has(n) and n not in _pressed:
		_pressed.append(n)


## What the buttons do, for the HUD: "1 Spring x2" and so on.
func button_summary() -> Array[String]:
	var out: Array[String] = []
	var keys := buttons.keys()
	keys.sort()
	for n in keys:
		var names := {}
		for p in buttons[n]:
			var part_name: String = p.def.get("name", p.id)
			names[part_name] = names.get(part_name, 0) + 1
		var bits: Array[String] = []
		for part_name in names:
			bits.append(part_name if names[part_name] == 1 else "%s x%d" % [part_name, names[part_name]])
		out.append("%d  %s" % [n, ", ".join(bits)])
	return out


func _run_buttons(delta: float) -> void:
	for n in _pressed:
		for p in buttons[n]:
			for behaviour in PartCatalog.BUTTON_BEHAVIOURS:
				if p.def.has(behaviour):
					call("_activate_" + behaviour, p)
	_pressed.clear()
	for p in parts:
		if p.def.has("spring"):
			_animate_spring(p, delta)


## Spring: shoot the foot out along the part's facing. If it hits the ground,
## the vehicle gets shoved the other way (point it down to jump). If it hits a
## crate, the crate gets kicked and the vehicle feels the kick back.
func _activate_spring(p: Dictionary) -> void:
	if p.cooldown_left > 0.0:
		return
	var s: Dictionary = p.def.spring
	p.cooldown_left = float(s.get("cooldown", 1.0))
	p.kick_time = 0.0
	var at := to_global(p.pos)
	var dir: Vector3 = global_basis * (p.basis * Vector3.FORWARD)
	# Look from the middle of the part to past its face, as far as the foot reaches.
	var query := PhysicsRayQueryParameters3D.create(at, at + dir * (CELL * 0.5 + float(s.get("reach", 1.0))))
	query.collision_mask = LAYER_WORLD | LAYER_PROPS | LAYER_VEHICLES
	query.exclude = [get_rid()] # don't kick ourselves
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return # kicked thin air: looks fun, does nothing
	var impulse := float(s.get("impulse", 4000))
	var other = hit.collider
	if other is RigidBody3D:
		# Equal and opposite, but a light crate can only fly so fast,
		# otherwise a 40 kg crate would leave at 100 m/s.
		impulse = minf(impulse, other.mass * float(s.get("kick_speed", 12)))
		other.apply_impulse(dir * impulse, hit.position - other.global_position)
	apply_impulse(-dir * impulse, at - global_position)


func _animate_spring(p: Dictionary, delta: float) -> void:
	p.cooldown_left = maxf(p.cooldown_left - delta, 0.0)
	p.kick_time += delta
	# Shoot out fast (0.08 s), then slowly pull back in (0.3 s).
	var out := 0.0
	if p.kick_time < 0.08:
		out = p.kick_time / 0.08
	elif p.kick_time < 0.38:
		out = 1.0 - (p.kick_time - 0.08) / 0.3
	var stretch: float = out * float(p.def.spring.get("reach", 1.0)) * 0.6
	var foot: Node3D = p.root.get_node_or_null("Foot")
	var coil: Node3D = p.root.get_node_or_null("Coil")
	if foot:
		foot.position.z = -0.38 - stretch
	if coil:
		coil.scale.z = 1.0 + stretch / 0.55


# --- winches and grappling hooks ------------------------------------------------
# A winch part has a rope with a hook on the end. Both kinds work the same way:
#   TAP its button: let the hook out (a winch lowers it, a grappling hook shoots it).
#                   If it's holding something, a tap lets go. If it's out, a tap brings it home.
#   HOLD its button: reel the rope in (lift the load, or pull yourself to the hook).
# The hook catches what it touches: loose things for both, and the ground or walls
# too for a grappling hook ("grab_world" in parts.json).
# The rope is a pull, not a joint: when it's stretched longer than its length, it
# pulls the vehicle and whatever is on the end towards each other, like a stiff
# bungee. It can never pull harder than the part's "force"; past that the winch
# slips and lets out rope, so a too-heavy load just won't come up.

const HOOK_MASS := 8.0 # kg: heavy enough to hang straight, light enough not to matter
const ROPE_HZ := 3.0 # how stiff the rope is: it springs back about this many times a second
const TAP_TIME := 0.25 # a press shorter than this (s) is a tap; longer is a hold
const ROPE_MIN := 0.6 # the rope can't reel in shorter than this (m)
const HOME_SPEED := 6.0 # how fast a tap brings a loose hook home (m/s)
const LATCH_IGNORE := 1.0 # after letting go, don't grab the same thing again for at least this long (s)


func _add_winch(p: Dictionary) -> void:
	var w: Dictionary = p.def.winch
	p["anchor"] = p.pos + p.basis * Vector3.FORWARD * (CELL * 0.5) # the rope comes out of the front face
	p["rope_max"] = float(w.get("rope", 8.0))
	p["force"] = float(w.get("force", 6000.0))
	p["reel_speed"] = float(w.get("reel_speed", 2.0))
	p["pay_speed"] = float(w.get("pay_speed", 3.0))
	p["shoot_speed"] = float(w.get("shoot_speed", 0.0))
	p["grab_world"] = bool(w.get("grab_world", false))
	p["state"] = "home" # home (on the part), out (hanging or flying on the rope), latched (holding something)
	p["length"] = 0.0 # how much rope is out (m)
	p["homing"] = false # a tap is bringing the hook home
	p["press_time"] = -1.0 # how long its button has been down (-1 = not pressed)
	p["target"] = null # the RigidBody3D it's holding (null = the ground, or nothing)
	p["target_local"] = Vector3.ZERO # where on the target (in the target's own frame)
	p["world_point"] = Vector3.ZERO # where on the ground or wall, for a grappling hook
	p["ignore"] = null # what it just let go of
	p["ignore_left"] = 0.0
	p["tension"] = 0.0 # how hard the rope pulls right now (N), for tests and the HUD

	# The hook is its own little body, so it swings, dangles and bumps into things.
	var hook := RigidBody3D.new()
	hook.name = "Hook"
	hook.top_level = true # moves by itself, not glued to the vehicle
	hook.mass = HOOK_MASS
	hook.continuous_cd = true # a shot hook is fast; don't let it skip through walls
	hook.contact_monitor = true # so it can tell what it touched
	hook.max_contacts_reported = 4
	hook.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var shape := CollisionShape3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.25
	shape.shape = ball
	hook.add_child(shape)
	hook.add_child(PartVisuals.hook_model(p.grab_world))
	add_child(hook)
	hook.add_collision_exception_with(self) # never catch our own vehicle
	p["hook"] = hook
	# The rope: a thin orange stick stretched from the part to the hook every frame.
	var rope := MeshInstance3D.new()
	rope.name = "Rope"
	var stick := CylinderMesh.new()
	stick.top_radius = 0.035
	stick.bottom_radius = 0.035
	stick.height = 1.0
	stick.radial_segments = 8
	stick.rings = 1
	rope.mesh = stick
	rope.material_override = Kit.paint(Kit.ORANGE)
	rope.top_level = true
	rope.visible = false
	add_child(rope)
	p["rope"] = rope
	p["drum"] = p.root.find_child("Drum", true, false)
	_stow(p)
	winches.append(p)


## A button wired to a winch went down. Whether it's a tap or a hold is
## decided in _run_winches, by how long it stays down.
## Ballast: each press swaps between "fill with water" and "blow the water out".
func _activate_ballast(p: Dictionary) -> void:
	p.flood_target = 0.0 if p.get("flood_target", 0.0) > 0.5 else 1.0


## Water flows in or out over fill_time seconds, so the vehicle sinks and rises
## smoothly. Buoyancy slides from the part's normal number to flooded_buoyancy.
func _run_ballast(delta: float) -> void:
	for p in parts:
		if not p.def.has("ballast"):
			continue
		var b: Dictionary = p.def.ballast
		var dry := float(p.def.get("buoyancy", 0))
		var target: float = p.get("flood_target", 0.0)
		p.flood = move_toward(p.get("flood", 0.0), target, delta / maxf(float(b.get("fill_time", 3)), 0.1))
		p.buoyancy = lerpf(dry, float(b.get("flooded_buoyancy", 0)), p.flood)


func _activate_winch(p: Dictionary) -> void:
	p.press_time = 0.0


func _run_winches(delta: float) -> void:
	for p in winches:
		var hook: RigidBody3D = p.hook
		var anchor := to_global(p.anchor)
		var reeling := false
		if p.press_time >= 0.0:
			if held[p.button]:
				p.press_time += delta
				reeling = p.press_time >= TAP_TIME # held long enough: reel in
			else:
				if p.press_time < TAP_TIME:
					_tap_winch(p, anchor)
				p.press_time = -1.0
		p.ignore_left = maxf(p.ignore_left - delta, 0.0)
		var can_reel := charge > 0.0 # a flat battery can't turn the drum
		match p.state:
			"home":
				# Parked on the part: carry the hook along with the vehicle.
				hook.global_transform = Transform3D(global_basis * p.basis, anchor)
				p.tension = 0.0
				continue
			"out":
				if p.homing:
					p.length = maxf(p.length - HOME_SPEED * delta, ROPE_MIN)
				elif reeling and can_reel:
					p.length = maxf(p.length - p.reel_speed * delta, ROPE_MIN)
				else:
					p.length = minf(p.length + p.pay_speed * delta, p.rope_max) # a winch lowers the hook
				if (p.homing or reeling) and p.length <= ROPE_MIN and anchor.distance_to(hook.global_position) < ROPE_MIN + 0.5:
					_stow(p)
					continue
				if not p.homing:
					_try_latch(p, anchor)
			"latched":
				if p.target != null and not is_instance_valid(p.target):
					_let_go(p) # what it held is gone (fell off the world, got cleared away)
				elif reeling and can_reel:
					p.length = maxf(p.length - p.reel_speed * delta, ROPE_MIN)
				if p.state == "latched":
					hook.global_position = _rope_end(p)
		_pull_rope(p, anchor)


## A quick tap: let the hook out, let go of what it's holding, or bring it home.
func _tap_winch(p: Dictionary, anchor: Vector3) -> void:
	var hook: RigidBody3D = p.hook
	match p.state:
		"home":
			var dir: Vector3 = global_basis * (p.basis * Vector3.FORWARD)
			_free_hook(p, anchor + dir * 0.3, linear_velocity + dir * p.shoot_speed)
			# A grappling hook flies with all its rope; a winch lets it down bit by bit.
			p.length = p.rope_max if p.shoot_speed > 0.0 else 0.3
			p.homing = false
			p.state = "out"
		"out":
			p.homing = true
		"latched":
			_let_go(p)
			hook.global_position += Vector3.DOWN * 0.05


## Stop holding: the hook hangs free on the rope again (and won't grab the same thing straight away).
func _let_go(p: Dictionary) -> void:
	var target = p.target if p.target != null and is_instance_valid(p.target) else null
	p.ignore = target if target != null else self # self stands for "the ground"
	p.ignore_left = LATCH_IGNORE
	var vel: Vector3 = target.linear_velocity if target != null else Vector3.ZERO
	_free_hook(p, p.hook.global_position, vel)
	p.target = null
	p.state = "out"


## Did the hook touch something it can hold on to?
func _try_latch(p: Dictionary, anchor: Vector3) -> void:
	var hook: RigidBody3D = p.hook
	var touching := hook.get_colliding_bodies()
	# What it just let go of stays ignored until the hook has stopped touching it,
	# so a hook lying on the ground (or on the crate it dropped) doesn't grab it again.
	if p.ignore != null and p.ignore_left <= 0.0:
		var still := touching.any(func(b): return b == p.ignore or (p.ignore == self and not b is RigidBody3D))
		if not still:
			p.ignore = null
	for body in touching:
		if body == self:
			continue
		var is_ground := not body is RigidBody3D
		if is_ground and not p.grab_world:
			continue # a winch hook just rests on the ground
		if p.ignore != null and p.ignore == (self if is_ground else body):
			continue
		var at := hook.global_position
		if is_ground:
			p.target = null
			p.world_point = at
		else:
			p.target = body
			p.target_local = body.to_local(at)
		p.length = clampf(anchor.distance_to(at), ROPE_MIN, p.rope_max)
		p.state = "latched"
		hook.freeze = true # it now rides on what it caught
		hook.collision_layer = 0
		hook.collision_mask = 0
		return


## Park the hook on its part.
func _stow(p: Dictionary) -> void:
	var hook: RigidBody3D = p.hook
	p.state = "home"
	p.length = 0.0
	p.homing = false
	p.target = null
	p.tension = 0.0
	hook.freeze = true
	hook.collision_layer = 0
	hook.collision_mask = 0


func _free_hook(p: Dictionary, at: Vector3, vel: Vector3) -> void:
	var hook: RigidBody3D = p.hook
	hook.freeze = false
	hook.collision_layer = LAYER_PROPS
	hook.collision_mask = LAYER_WORLD | LAYER_PROPS | LAYER_VEHICLES
	hook.global_position = at
	hook.linear_velocity = vel
	hook.angular_velocity = Vector3.ZERO


## Where the far end of the rope is right now.
func _rope_end(p: Dictionary) -> Vector3:
	if p.state == "latched":
		return p.target.to_global(p.target_local) if p.target != null else p.world_point
	return p.hook.global_position


## The rope pulls only when it's stretched past its length: a spring that pulls
## harder the more it's stretched, plus damping so it doesn't boing up and down.
func _pull_rope(p: Dictionary, anchor: Vector3) -> void:
	p.tension = 0.0
	var end := _rope_end(p)
	var other: RigidBody3D = p.hook if p.state == "out" else p.target
	var d := anchor.distance_to(end)
	if d <= p.length or d < 0.001:
		return # slack
	var n := (end - anchor) / d # along the rope, from the part to the hook
	var v_here := linear_velocity + angular_velocity.cross(anchor - global_position)
	var v_there := Vector3.ZERO
	# Pulling two things together: the lighter one decides how stiff the rope needs to be.
	var m := mass
	if other != null:
		v_there = other.linear_velocity + other.angular_velocity.cross(end - other.global_position)
		m = mass * other.mass / (mass + other.mass)
	var w := TAU * ROPE_HZ
	var tension: float = m * w * w * (d - p.length) + 2.0 * m * w * (v_there - v_here).dot(n)
	tension = maxf(tension, 0.0) # ropes pull, they never push
	if tension > p.force:
		tension = p.force
		# The winch can't hold that much: it slips and lets out a bit of rope.
		p.length = maxf(p.length, d - p.force / (m * w * w))
	p.tension = tension
	apply_force(n * tension, anchor - global_position)
	if other != null:
		other.sleeping = false
		other.apply_force(-n * tension, end - other.global_position)


func _process(_delta: float) -> void:
	for p in winches:
		var rope: MeshInstance3D = p.rope
		rope.visible = p.state != "home"
		if p.drum:
			# Turn the drum as rope goes in or out (about 0.25 m of rope per radian).
			p.drum.rotation.x = -p.length * 4.0
		if not rope.visible:
			continue
		var from: Vector3 = get_global_transform_interpolated() * p.anchor
		var to: Vector3 = p.hook.get_global_transform_interpolated().origin
		var span := to - from
		if span.length() < 0.01:
			rope.visible = false
			continue
		rope.global_transform = Transform3D(Kit.align_y(span) * Basis.from_scale(Vector3(1, span.length(), 1)), (from + to) * 0.5)


func _physics_process(delta: float) -> void:
	if parts.is_empty():
		return
	var up := global_basis.y
	var forward := -global_basis.z
	var com_global := to_global(center_of_mass)
	var speed := linear_velocity.dot(forward)
	var powered := engine_power > 0.0 and has_seat and charge > 0.0 # flat battery = no push

	# Steering: less lock at high speed so you don't flip instantly.
	var max_steer := deg_to_rad(32.0) / (1.0 + absf(speed) * 0.06)
	_steer_angle = move_toward(_steer_angle, steer * max_steer, delta * 2.5)

	# --- The power budget ---
	# Power = push x speed. So the faster you go, the less push the engines can
	# give, and at some speed that push only just beats drag: that's your top speed.
	# At low speed the push is capped at engine_force so you don't launch off.
	var budget := 0.0
	if powered:
		# Pushing against the way you're moving (braking with reverse) gets full push.
		var going_with := absf(speed) if signf(throttle) == signf(speed) else 0.0
		budget = minf(engine_force, engine_power / maxf(going_with, 0.1))

	# What each wheel is told to do (-1..1): W/S, or full power while its button is
	# held if it's wired. Propellers are decided by _run_propellers.
	for w in wheels:
		w.command = _command(w)

	# Every wheel on the ground and every working propeller shares that one budget,
	# so ten propellers on one engine don't give ten times the push.
	# A propeller's share ("weight") is how well it can push right now:
	# its "water" number under water, its "air" number out of the water.
	# A water propeller is (air 0, water 1); an air propeller is the other way round.
	var weight_total := 0.0
	for w in wheels:
		w.grounded = _wheel_ray(w).size() > 0
		if w.grounded and w.command != 0.0:
			weight_total += 1.0
	for t in thrusters:
		t.grip = lerpf(t.air, t.water, submerged_at(to_global(t.pos)))
	hovering = _can_hover()
	for t in thrusters:
		t.budget_weight = _budget_weight(t)
		weight_total += t.budget_weight
	var push_per_weight := budget / weight_total if weight_total > 0.0 else 0.0

	var delivered := 0.0 # push (N) that actually goes somewhere, added up below
	for w in wheels:
		w.drive = push_per_weight * w.command if w.grounded else 0.0
		delivered += absf(w.drive)
	var left_for_propellers := maxf(budget - delivered, 0.0) if powered else 0.0
	_apply_wheels(delta, up, com_global)
	_run_buttons(delta)
	_run_winches(delta)
	_run_ballast(delta)

	# Propellers: the control allocator shares the wanted push and turn between them.
	delivered += _run_propellers(push_per_weight if powered else 0.0, left_for_propellers, delta)

	_apply_wings(com_global)
	_drain_battery(delta, delivered, speed, throttle)

	_apply_water(com_global)
	apply_central_force(-linear_velocity * linear_velocity.length() * AIR_DRAG)


## What a wheel is told to do this tick, -1..1: W/S, or, if it's wired to a button
## (1-3), flat out while that button is held and nothing otherwise.
func _command(p: Dictionary) -> float:
	if p.button > 0:
		return 1.0 if held[p.button] else 0.0
	return throttle


## True while the propellers are flying the vehicle like a drone or a helicopter:
## they've been started (the first W, or a wired propeller's button), and together
## they can lift more than the vehicle weighs. Otherwise they're "driving" propellers
## that push it along (boats, planes, air sleds), and only help to steer.
func _can_hover() -> bool:
	for t in thrusters:
		if t.button > 0 and held[t.button]:
			_lift_armed = true
	if throttle > 0.0:
		_lift_armed = true
	if not _lift_armed:
		return false
	var lift := 0.0
	for t in thrusters:
		var facing: Vector3 = t.basis * Vector3.FORWARD
		lift += t.thrust * t.grip * absf(facing.y)
	return lift >= mass * GRAVITY * HOVER_MARGIN


## A propeller's share of the motor power this tick (see the budget in _physics_process).
## Hovering: every propeller can be needed, so each counts as much as it can push.
## Driving: a wired one counts while its button is held. An unwired one counts while W/S
## are pressed, but only for the forwards part of its push: one pointing sideways or up
## doesn't push you along, so it doesn't take power away from the wheels.
func _budget_weight(t: Dictionary) -> float:
	if hovering:
		return t.grip
	if t.button > 0:
		return t.grip if held[t.button] else 0.0
	if throttle == 0.0:
		return 0.0
	var facing: Vector3 = t.basis * Vector3.FORWARD
	return t.grip * absf(facing.z)


## Decides how hard every propeller pushes this tick and pushes. Returns the total
## push (N), for the battery. Nothing here asks "what kind of propeller is this?":
## the control allocator (control_allocator.gd) works it out from where each one is
## and which way it points. See "Propeller control allocation" in CLAUDE.md.
##   push_per_weight: each budget share's push (N), from the power budget
##   allowed: the most all the propellers together may push (what the wheels left)
func _run_propellers(push_per_weight: float, allowed: float, delta: float) -> float:
	if thrusters.is_empty():
		return 0.0
	var up := global_basis.y
	var size := mass * GRAVITY # "one vehicle-weight": rows are measured in these
	var any_wired := false
	var any_held := false
	for t in thrusters:
		if t.button > 0:
			any_wired = true
			any_held = any_held or held[t.button]

	# --- The one turn controller ---
	# Turn at TURN_RATE while A/D are held. Hovering, also stop turning when they're
	# let go. Driving, letting go leaves the turning to the wheels and the water.
	var spin_now := angular_velocity.dot(up)
	var turning := hovering or steer != 0.0
	var spin_error := steer * TURN_RATE - spin_now if turning else 0.0
	var tilt_amount := clampf(spin_error * TURN_GAIN, -1.0, 1.0)

	# --- What we want: forces and torques, in the vehicle's own directions ---
	var want := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	var weight := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	if turning:
		want[Allocator.TY] = inertia.y * YAW_GAIN * spin_error
		weight[Allocator.TY] = W_TURN
		weight[Allocator.FX] = W_SIDE # no shoving sideways while turning (see below for how much)
	if hovering:
		# Height: hold up the weight, plus speed up or slow down towards the target
		# climb speed. (More when it leans, since some push goes sideways.)
		var target := throttle * CLIMB_SPEED
		if any_wired:
			target = CLIMB_SPEED if any_held else -0.5 * CLIMB_SPEED
		want[Allocator.FY] = maxf(mass * (GRAVITY + (target - linear_velocity.y) * CLIMB_GAIN) / maxf(up.y, 0.5), 0.0)
		weight[Allocator.FY] = W_HEIGHT
		# Level: a turn back towards upright, minus any wobble already going on.
		var lean := up.cross(Vector3.UP) # the hinge it needs to turn round
		var wobble := angular_velocity - up * angular_velocity.dot(up)
		var heft := (inertia.x + inertia.z) * 0.5
		var level := global_basis.inverse() * ((lean * LEVEL_GAIN - wobble * LEVEL_DAMPING) * heft)
		want[Allocator.TX] = level.x
		want[Allocator.TZ] = level.z
		weight[Allocator.TX] = W_LEVEL
		weight[Allocator.TZ] = W_LEVEL

	# --- Each propeller: aim it, then its column, limits and preferred push ---
	var free: Array[Dictionary] = [] # the ones the allocator decides
	var cols := []
	var lo := PackedFloat64Array()
	var hi := PackedFloat64Array()
	var prefer := PackedFloat64Array()
	var scale := PackedFloat64Array()
	var forward_wanted := 0.0
	var side_wanted := 0.0
	for t in thrusters:
		var aim := _aim_propeller(t, tilt_amount, any_wired)
		t.root.basis = aim
		t["dir"] = aim * Vector3.FORWARD # which way it pushes now (vehicle's directions)
		t["in_solve"] = false
		var cap: float = t.thrust * t.grip # the most it can push right now
		if not hovering and t.button > 0:
			# Wired, driving: the pilot's. Its budget share while held, nothing otherwise.
			# It isn't in the solve; the others balance its turn and shove while steering.
			t.push = clampf(push_per_weight * t.budget_weight, -cap, cap) if held[t.button] else 0.0
			want[Allocator.TY] -= Allocator.column(t.dir, t.pos - center_of_mass)[Allocator.TY] * t.push
			continue
		t.in_solve = true
		free.append(t)
		cols.append(Allocator.column(t.dir, t.pos - center_of_mass))
		lo.append(-cap)
		hi.append(cap)
		scale.append(maxf(cap, 1.0))
		# Driving, W wants the forwards part of its share (none if it points sideways or up).
		var p := 0.0
		if not hovering:
			p = clampf(push_per_weight * t.budget_weight * throttle * signf(-t.dir.z), -cap, cap)
			forward_wanted += p * -t.dir.z
			side_wanted += p * t.dir.x
		prefer.append(p)
	if not hovering:
		# Driving: keep the forwards push W asks for, and the sideways push the
		# steering swivel makes anyway (that's how a boat's propellers steer). Only
		# EXTRA sideways shove counts against turning, so a propeller at the middle,
		# which could only turn the vehicle by shoving it sideways, stays still.
		want[Allocator.FZ] = -forward_wanted # forward is -z
		weight[Allocator.FZ] = W_FORWARD
		want[Allocator.FX] = side_wanted

	# Measure every row in vehicle-weights (force / m·g, torque / m·g·1 m), so the
	# weights mean the same for a 100 kg drone and a 1000 kg boat.
	for r in Allocator.ROWS:
		weight[r] /= size * size
	var u := Allocator.solve(cols, lo, hi, prefer, scale, want, weight, ALLOC_LAMBDA)

	# Not enough power for all that? Every free propeller gives the same fraction less.
	var total := 0.0
	for t in thrusters:
		if not t.in_solve:
			total += absf(t.push)
	for i in free.size():
		total += absf(u[i])
	var cut := minf(1.0, allowed / total) if total > 0.0 else 0.0
	for i in free.size():
		free[i].push = u[i] * cut

	var delivered := 0.0
	for t in thrusters:
		if not t.in_solve:
			t.push *= cut
		apply_force(global_basis * t.dir * t.push, to_global(t.pos) - global_position)
		delivered += absf(t.push)
		if t.has("spinner"):
			t.spinner.rotate_z(t.push / maxf(t.thrust, 1.0) * delta * 25.0)
	return delivered


## Which way a propeller points this tick (in the vehicle's frame).
## Every propeller can tilt by up to its "steer" angle (thrust.steer):
##   - Towards turning the vehicle: sideways round the middle (seen from above), by
##     `turn` (-1..1). For one pointing along the ground that's the old outboard-motor
##     swivel. For one pointing up it's a drone's sideways tilt. One that already
##     points that way (a tail rotor) or sits in the middle doesn't move.
##   - Hovering with wired propellers, W/S also tilt them forwards or back, so the
##     vehicle flies forwards or backwards.
## The allocator then sees the tilted direction, so the tilt is part of the sum.
func _aim_propeller(t: Dictionary, turn: float, any_wired: bool) -> Basis:
	var facing: Vector3 = t.basis * Vector3.FORWARD
	# "around" is sideways round the middle (seen from above, anticlockwise), so
	# pushing that way turns the vehicle left.
	var from_middle: Vector3 = t.pos - center_of_mass
	from_middle.y = 0.0
	var around := Vector3.UP.cross(from_middle).normalized() if from_middle.length() > 0.1 else Vector3.ZERO
	var tilt := around * sin(t.swivel * turn)
	if hovering and any_wired:
		tilt += Vector3.FORWARD * sin(t.swivel * throttle)
	# Only the part of the tilt across its facing moves it. Its length is the sine
	# of the angle to tip by, so a 30° "steer" really tips it 30°.
	tilt -= facing * tilt.dot(facing)
	var amount := tilt.length()
	if amount < 1e-4:
		return t.basis
	var angle := asin(minf(amount, 1.0))
	var aimed := facing * cos(angle) + tilt / amount * sin(angle)
	return Basis(Quaternion(facing, aimed)) * t.basis


## The battery drains in proportion to the power used: power = push x speed.
## Below the "knee" speed (engine_power / engine_force) the engines are capped by
## force, not power, but they're still working flat out, so we count them as full power.
func _drain_battery(delta: float, delivered: float, speed: float, throttle_now: float) -> void:
	engine_load = 0.0
	if engine_power <= 0.0 or charge <= 0.0 or delivered <= 0.0:
		return
	var knee := engine_power / maxf(engine_force, 1.0)
	var going_with := absf(speed) if signf(throttle_now) == signf(speed) else 0.0
	engine_load = clampf(delivered * maxf(going_with, knee) / engine_power, 0.0, 1.0)
	charge = maxf(charge - battery_use * engine_load * delta, 0.0)


## Casts the wheel's suspension ray. Returns the hit (empty if the wheel is in the air).
func _wheel_ray(w: Dictionary) -> Dictionary:
	var up := global_basis.y
	var from := to_global(w.pos) + up * 0.5 # start a bit high so we still hit after a hard landing
	var reach: float = 0.5 + w.radius + w.travel
	var query := PhysicsRayQueryParameters3D.create(from, from - up * reach)
	query.collision_mask = LAYER_WORLD # wheels ride on the ground, never on crates
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	w.hit = hit
	w.ray_from = from
	return hit


## Each wheel's w.drive is its share of the engine push (N), set in _physics_process.
func _apply_wheels(delta: float, up: Vector3, com_global: Vector3) -> void:
	if wheels.is_empty():
		return
	var mass_per_wheel := mass / wheels.size()
	var creep := linear_velocity.dot(-global_basis.z) # the whole vehicle's speed forwards (m/s)

	for w in wheels:
		var hit: Dictionary = w.hit # cast at the start of this tick
		var from: Vector3 = w.ray_from
		var dist_from_mount: float = w.radius + w.travel
		if w.grounded:
			dist_from_mount = from.distance_to(hit.position) - 0.5
			var contact: Vector3 = hit.position
			var normal: Vector3 = hit.normal
			var point_vel := linear_velocity + angular_velocity.cross(contact - com_global)

			# Suspension spring + damper.
			var compression: float = w.radius + w.travel - dist_from_mount
			var load := maxf(_spring * compression - _damper * point_vel.dot(up), 0.0)
			apply_force(up * load, contact - global_position)

			# Tyre: drive forwards, grip sideways, limited by how hard it's pressed down.
			var fwd := (-global_basis.z).rotated(up, _steer_angle if w.steers else 0.0)
			fwd = (fwd - normal * fwd.dot(normal)).normalized()
			var right := fwd.cross(normal)
			var v_long := point_vel.dot(fwd)
			var v_side := point_vel.dot(right)

			var long_force: float = w.drive - v_long * 15.0 # rolling resistance
			if brake:
				long_force = -v_long * mass_per_wheel / delta * 0.5
			elif w.command == 0.0 and absf(creep) < PARK_SPEED:
				# Parked: hold still like a light handbrake. Without this, a nose-heavy
				# vehicle (a crane) creeps forwards, because the springs push along the
				# tilted body. It only stops creeping forwards or backwards, not turning
				# on the spot (a tail rotor can still spin it), and a strong pull (a
				# grappling hook reeling in) still beats it.
				long_force = -creep * mass_per_wheel / delta * 0.5
			var side_force := -v_side * mass_per_wheel / delta * 0.6
			var tyre := fwd * long_force + right * side_force
			tyre = tyre.limit_length(load * w.grip)
			# Push at axle height, not the ground, so the car doesn't wheelie or tip so easily.
			var axle: Vector3 = contact + normal * w.radius
			apply_force(tyre, axle - global_position)

			w.spin -= v_long / w.radius * delta
		elif w.command != 0.0 and engine_power > 0.0 and has_seat:
			w.spin -= w.command * 20.0 * delta # spin in the air for fun

		# Wheel visuals follow the suspension, steering and rolling.
		var vis: Node3D = w.visual
		vis.position = w.pos - Vector3.UP * (dist_from_mount - w.radius)
		vis.basis = Basis(Vector3.UP, _steer_angle if w.steers else 0.0) * Basis(Vector3.RIGHT, w.spin)


## Wings: lift and drag from the air flowing over each wing, pushed at the wing's
## own position. So wings in front of the middle lift the nose, wings at the back
## (a tail) keep the nose pointing where you're going, like the feathers on a dart.
func _apply_wings(com_global: Vector3) -> void:
	for wg in wings:
		var at := to_global(wg.pos)
		# Air only: under water the wing just acts like any other part (water drag).
		var dry := 1.0 - submerged_at(at)
		# How fast this wing moves through the air. Spinning counts too, so a
		# wing far from the middle feels more wind when you roll or pitch.
		var vel := linear_velocity + angular_velocity.cross(at - com_global)
		var speed := vel.length()
		if dry <= 0.0 or speed < 0.5:
			continue
		var flow_dir := vel / speed # the way the wing moves (the air comes the other way)
		var normal: Vector3 = global_basis * (wg.basis * Vector3.UP) # wings lie flat: up is out of the wing
		# Angle of attack: how steeply the air hits the wing from below (+) or above (-).
		var alpha := asin(clampf(-flow_dir.dot(normal), -1.0, 1.0))
		var cl: float = _lift_coefficient(alpha, wg.stall, wg.camber) * wg.lift
		# A flat board pushed sideways through the air has lots of drag (sin^2 part).
		var cd: float = WING_DRAG + WING_INDUCED * cl * cl + sin(alpha) * sin(alpha)
		var q: float = 0.5 * AIR_DENSITY * speed * speed * wg.area * dry # "wind pressure" on this wing
		# Lift is at right angles to the airflow, on the wing's "up" side.
		var lift_dir := normal - flow_dir * normal.dot(flow_dir)
		var force: Vector3 = -flow_dir * q * cd
		if lift_dir.length_squared() > 1e-6:
			force += lift_dir.normalized() * q * cl
		apply_force(force, at - global_position)


## How much lift a wing makes at a given angle of attack (radians).
## Rises in a straight line, until the stall angle: there the air stops
## following the wing and most of the lift suddenly goes away.
## camber is the lift it makes when perfectly level (a curved wing lifts even when flat).
func _lift_coefficient(alpha: float, stall: float, camber: float) -> float:
	if absf(alpha) <= stall:
		return camber + WING_SLOPE * alpha
	return WING_STALLED * sin(2.0 * alpha)


## How much of a part this tall, centred at this point, is under water: 0 (dry) to 1 (fully under).
## `waters` is the list of water nodes, if you already have it (it saves looking them up).
func submerged_at(point: Vector3, height := CELL, waters: Array = []) -> float:
	var most := 0.0
	if waters.is_empty():
		waters = get_tree().get_nodes_in_group("water")
	for water in waters:
		var depth: float = water.depth_at(point) # how far below the surface the point is
		most = maxf(most, clampf(depth / height + 0.5, 0.0, 1.0))
	return most


func _apply_water(com_global: Vector3) -> void:
	var waters := get_tree().get_nodes_in_group("water")
	if waters.is_empty():
		return
	for p in parts:
		# One point for most parts, lots of little blocks for big ones (see _add_boxes).
		for f in p.floats:
			var at := to_global(p.pos + f.at)
			var submerged := submerged_at(at, f.height, waters)
			if submerged <= 0.0:
				continue
			var lift: float = p.buoyancy * f.share * GRAVITY * submerged
			var point_vel := linear_velocity + angular_velocity.cross(at - com_global)
			var v := global_basis.inverse() * point_vel # velocity in the vehicle's own directions
			# Each cell of a big part drags like a whole small part, so a big hull
			# is as hard to shove through the water as that many blocks.
			var drag := global_basis * Vector3(v.x * WATER_DRAG_SIDE, v.y * WATER_DRAG_UP, v.z * WATER_DRAG_FORWARD)
			apply_force(Vector3.UP * lift - drag * submerged * f.share * p.cells, at - global_position)


## Flip the vehicle upright where it is (press R).
func request_reset() -> void:
	_reset_requested = true
	for p in winches:
		_stow(p) # flipping upright would yank whatever the rope is holding


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not _reset_requested:
		return
	_reset_requested = false
	var flat_fwd := -state.transform.basis.z
	flat_fwd.y = 0.0
	if flat_fwd.length() < 0.1:
		flat_fwd = Vector3.FORWARD
	var t := Transform3D(Basis.looking_at(flat_fwd.normalized(), Vector3.UP), state.transform.origin + Vector3.UP * 2.0)
	state.transform = t
	state.linear_velocity = Vector3.ZERO
	state.angular_velocity = Vector3.ZERO


## Adds up the battery numbers for a list of part definitions (from parts.json).
## Shared with the garage, so its battery bar matches what really happens.
## Returns {capacity, use, batteries}.
static func battery_for(defs: Array) -> Dictionary:
	var capacity := 0.0
	var reserve := 0.0
	var use := 0.0
	var batteries := 0
	for def in defs:
		if def.has("battery"):
			capacity += float(def.battery.get("capacity", 0))
			batteries += 1
		if def.has("seat"):
			reserve = maxf(reserve, float(def.seat.get("reserve_battery", 0)))
		if def.has("engine"):
			use += float(def.engine.get("battery_use", 0))
	# The small battery under the seat always counts; every Battery part adds more on top.
	capacity += reserve
	return {"capacity": capacity, "use": use, "batteries": batteries}


## How many seconds of full power the battery lasts (INF if the motors use nothing).
static func battery_seconds(capacity: float, use: float) -> float:
	return INF if use <= 0.0 else capacity / use


func speed_kmh() -> float:
	return linear_velocity.length() * 3.6
