class_name Vehicle
extends RigidBody3D
## A vehicle built from a blueprint. This script just puts the pieces together:
##
##   VehicleGraph      (vehicle_graph.gd)     the parts, and which ones are stuck together
##   AssemblyCompiler  (assembly_compiler.gd) graph -> rigid bodies: colliders, looks, mass,
##                                            centre of mass, inertia. Parts joined through
##                                            a Hinge get their own body, joined back with a
##                                            HingeJoint3D; the Detacher splits them apart.
##   ForceModel        (force_model.gd)       every tick: wheels, propellers, wings,
##                                            water and air push on the bodies
##   Accessories       (accessories.gd)       the accessory buttons: springs, winches, ballast,
##                                            hinge motors, detachers
##
## The Vehicle is itself the rigid body of the main island (the one with the seat,
## which the player drives). Every other island -- a tipper's tray, a trailer after
## a Detacher lets go -- is its own RigidBody3D child that moves by itself. Wheels
## and water still work on those bodies, but only the main island is driven.
##
## Battery: the electric motors ("engine" parts) use charge for the power they
## actually deliver to wheels on the ground and propellers that can push. Full
## throttle on the road = full drain; wheels spinning in the air or a water propeller
## on dry land use nothing. When the battery is flat, wheels and propellers stop
## pushing. A new vehicle (respawn, mission restart, back to the garage) always
## starts fully charged.

const VehicleGraph := preload("res://vehicle/vehicle_graph.gd")
const AssemblyCompiler := preload("res://vehicle/assembly_compiler.gd")
const ForceModel := preload("res://vehicle/force_model.gd")
const Accessories := preload("res://vehicle/accessories.gd")

const CELL := 1.0 # metres per grid cell
# Physics layers (named in Project Settings > Layer Names > 3D Physics).
const LAYER_WORLD := 1 # ground, ramps, walls
const LAYER_PROPS := 2 # crates and cargo
const LAYER_VEHICLES := 4
const GRAVITY := 9.8

# Set these from outside (the player's controls).
var throttle := 0.0 # -1 reverse .. +1 forward
var steer := 0.0 # -1 right .. +1 left
var brake := false
## Fly a hovering vehicle: x = sideways (+1 right), y = forwards (+1 ahead), each -1..1.
## (The arrow keys; main.gd sets it.) The flight computer leans the vehicle to go
## that way, and holds it still when it's (0, 0).
var fly := Vector2.ZERO
## Accessory buttons held down right now ([unused, 1, 2, 3]). main.gd sets them.
## Propellers and wheels wired to a button run only while it is held.
var held := [false, false, false, false]

var blueprint_name := ""
## True while the world waits out of the tree for you to come back from the garage.
var parked_away := false
var graph: VehicleGraph # the parts and how they're joined
var parts: Array[Dictionary] = [] # the compiled parts on all the bodies (see AssemblyCompiler.compile)
var forces := ForceModel.new()
var accessories := Accessories.new()

## The rigid bodies this vehicle is right now: this one (the seat's island) first,
## then one per swinging or detached island. Read-only for everyone else.
var bodies: Array[RigidBody3D] = []
## The hinge joints between islands (see AssemblyCompiler.compile for what's in
## each record). j["node"] is the HingeJoint3D once it's in the world.
var joints: Array[Dictionary] = []

var charge := 0.0 # battery charge left
var charge_capacity := 0.0 # charge when full
var battery_use := 0.0 # charge used per second at full power (all motors together)
var engine_load := 0.0 # how much of the engine power is being used right now (0..1)
var has_batteries := false # false = only the reserve can under the seat

# Read-only views of the force model and accessories (tests and the HUD read these).
var wheels: Array[Dictionary]:
	get: return forces.wheels
var thrusters: Array[Dictionary]:
	get: return forces.thrusters
var wings: Array[Dictionary]:
	get: return forces.wings
var engine_force: float:
	get: return forces.engine_force
var engine_power: float:
	get: return forces.engine_power
var has_seat: bool:
	get: return forces.has_seat
var hovering: bool:
	get: return forces.hovering
## True while a plane is in the air on its wings and the flight computer flies it
## (A/D bank, arrows climb and dive, W/S throttle only).
var flying: bool:
	get: return forces.flying
## Accessory buttons: button number (1-3) -> the parts wired to it.
var buttons: Dictionary:
	get: return accessories.buttons
var winches: Array[Dictionary]:
	get: return accessories.winches

var _nodes: Array[Node] = [] # everything the last compile added, freed by the next one
var _joints_made := false # the HingeJoint3Ds exist (they need the vehicle in the world)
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
	# part holding them; this catches older saved vehicles.) The graph counts parts
	# in neighbouring cells as touching, the way older garages built them.
	graph = VehicleGraph.from_blueprint(blueprint)
	_compile(true)
	if parts.is_empty():
		push_error("Blueprint '%s' has no parts" % blueprint_name)
		return
	charge = charge_capacity

	if not has_seat:
		push_warning("'%s' has no seat, so nobody can drive it." % blueprint_name)
	if engine_power == 0.0:
		push_warning("'%s' has no engine, so wheels and propellers won't push." % blueprint_name)


## Builds the graph into bodies again. Called after the graph changes: a Detacher
## letting go (drop_loose = false, so the new islands become bodies of their own
## instead of being dropped), or a piece falling off the world.
##
## Nothing teleports: the main body keeps its transform, an island that stayed
## together keeps its body, and a split-off becomes a new body at the old one's
## pose, moving the same way (see AssemblyCompiler.compile).
func _compile(drop_loose: bool) -> void:
	accessories.stow_all()
	# What each part sat on before, so the compiler can tell "still one piece"
	# from "came apart".
	var old := {}
	for p in parts:
		old[p.gid] = p.body
	# Tear down what the last compile built: colliders, looks, hooks, ropes and
	# joints. (Bodies that nothing reuses are freed below, after the compile.)
	for n in _nodes:
		if is_instance_valid(n):
			n.free()
	_nodes.clear()
	joints.clear()
	_joints_made = false

	var was_there := {}
	for b in bodies:
		was_there[b] = true
	var compiled := AssemblyCompiler.compile(graph, self, drop_loose, old)
	for n in compiled.nodes:
		if n is RigidBody3D:
			continue # colliders, looks, hooks and ropes are freed above next time; bodies
			     # are managed by the keep/was_there logic just below
		_nodes.append(n)
	var keep := {}
	for b in compiled.bodies:
		keep[b] = true
	for b in was_there:
		if not keep.has(b) and b != self and is_instance_valid(b):
			b.free() # an island that went away or split: its parts moved to new bodies
	bodies.clear()
	for b in compiled.bodies:
		bodies.append(b)
	parts = compiled.parts
	if compiled.left_behind > 0:
		push_warning("'%s': %d part(s) aren't touching the vehicle, so they were left behind." % [blueprint_name, compiled.left_behind])

	forces.setup(self, parts, compiled.com)
	_nodes.append_array(accessories.setup(self, parts))

	# The battery: parts on the main body, or joined to it through hinges (a
	# battery bolted to a tipper tray still counts; a detached trailer's doesn't).
	# KNOWN BUG, LEFT IN ON PURPOSE (see CLAUDE.md, "Bugs left in on purpose"):
	# this counts BOTH ends of EVERY hinge, not just hinges that lead back to the
	# main body. Don't fix it unless Aaron asks.
	var wired := {self: true}
	for j in compiled.joints:
		wired[j.a] = true
		wired[j.b] = true
	var defs: Array = []
	for p in parts:
		if wired.has(p.body):
			defs.append(p.def)
	var f := battery_for(defs)
	charge_capacity = f.capacity
	battery_use = f.use
	has_batteries = f.batteries > 0
	charge = minf(charge, charge_capacity)

	joints.clear()
	for j in compiled.joints:
		joints.append(j)
	if is_inside_tree():
		_create_joints()


## Turns the hinge records into HingeJoint3D nodes. They need the bodies to be in
## the world, so a fresh build waits for _ready().
func _create_joints() -> void:
	for j in joints:
		if j.get("node") != null and is_instance_valid(j.node):
			continue
		var a: RigidBody3D = j.a
		var b: RigidBody3D = j.b
		var n := HingeJoint3D.new()
		n.name = "Hinge"
		# The two sides of a hinge can still bump into each other (a tipper tray
		# resting on its chassis); their shapes are built not to overlap.
		n.exclude_nodes_from_collision = false
		add_child(n)
		_nodes.append(n)
		# The hinge turns round the joint node's local Z axis, so point that
		# along the pin (measured with a probe under Jolt; see tests).
		var z: Vector3 = (a.global_basis * j.axis).normalized()
		var x := Vector3.UP.cross(z)
		if x.length_squared() < 1e-4: # the pin points straight up
			x = Vector3.FORWARD.cross(z)
		x = x.normalized()
		n.global_transform = Transform3D(Basis(x, z.cross(x), z), a.to_global(j.anchor_a))
		n.node_a = a.get_path()
		n.node_b = b.get_path()
		n.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
		# Jolt measures the joint's angle the opposite way round to the swinging
		# body's turn, so the limits flip sign.
		n.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -j.hi)
		n.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, -j.lo)
		j["node"] = n
		if j.part != null:
			j.part["joint_rec"] = j
	_joints_made = true


## Swinging bodies ride along as plain children until the vehicle is placed in the
## world; from here they move by themselves.
func _ready() -> void:
	for b in bodies:
		if b != self:
			b.top_level = true
	if not _joints_made:
		_create_joints()


## The Detacher: every joint through this part lets go, so the vehicle comes apart
## where it was. Called from Accessories at the end of its tick (splitting rebuilds
## the vehicle, so it can't happen while the buttons are still being handed out).
func split_at(gid: int) -> void:
	if not graph.parts.has(gid):
		return
	graph.remove_edges_of(gid)
	_compile(false)


## How far hinge number i has swung, in degrees (0 = where it was built). For the
## HUD and the tests.
func hinge_angle(i: int) -> float:
	if i < 0 or i >= joints.size():
		return 0.0
	var j: Dictionary = joints[i]
	var a: RigidBody3D = j.a
	var b: RigidBody3D = j.b
	# Any direction across the pin, measured in each body's own frame.
	var vl: Vector3 = Vector3.UP.cross(j.axis)
	if vl.length_squared() < 1e-4:
		vl = Vector3.FORWARD.cross(j.axis)
	vl = vl.normalized()
	var axis: Vector3 = a.global_basis * j.axis
	var va: Vector3 = a.global_basis * vl
	var vb: Vector3 = b.global_basis * vl
	return rad_to_deg(atan2(va.cross(vb).dot(axis), va.dot(vb)))


## True for a boat that can't move on land: no wheels, and every propeller is a water
## propeller (no push out of water). The test map starts these in the pond (see main.gd).
func water_only() -> bool:
	return forces.water_only()


## Press accessory button n (1-3). Safe to call any time; the work happens in the physics tick.
func press_button(n: int) -> void:
	accessories.press_button(n)


## What the buttons do, for the HUD: "1 Spring x2" and so on.
func button_summary() -> Array[String]:
	return accessories.button_summary()


## How much of a part this tall, centred at this point, is under water: 0 (dry) to 1 (fully under).
func submerged_at(point: Vector3, height := CELL, waters: Array = []) -> float:
	return ForceModel.submerged_at(self, point, height, waters)


func _process(_delta: float) -> void:
	accessories.update_looks()


func _physics_process(delta: float) -> void:
	if parts.is_empty():
		return
	# A piece that falls off the world (a dropped trailer driven off a cliff) is
	# gone for good: take its parts off the graph and rebuild without them.
	var lost := false
	for b in bodies:
		if b != self and b.global_position.y < -30.0:
			for p in parts:
				if p.body == b:
					graph.remove_part(p.gid)
					lost = true
	if lost:
		_compile(false)
	var speed := linear_velocity.dot(-global_basis.z)
	var throttle_now := throttle
	forces.drive(self, self, delta) # the power budget and the wheels
	accessories.step(delta) # springs, winches, ballast, hinges (may split the vehicle)
	var delivered := forces.fly(self, self, delta) # propellers and wings
	forces.drag(self, parts) # water and air
	_drain_battery(delta, delivered, speed, throttle_now)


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


## Flip the vehicle upright where it is (press R).
func request_reset() -> void:
	_reset_requested = true
	accessories.stow_all() # flipping upright would yank whatever the rope is holding


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not _reset_requested:
		return
	_reset_requested = false
	var flat_fwd := -state.transform.basis.z
	flat_fwd.y = 0.0
	if flat_fwd.length() < 0.1:
		flat_fwd = Vector3.FORWARD
	var t := Transform3D(Basis.looking_at(flat_fwd.normalized(), Vector3.UP), state.transform.origin + Vector3.UP * 2.0)
	# Everything swinging on our hinges (a tipper's tray) has to come along, turned
	# and lifted exactly the same way. Flip only this body and the hinge drags the
	# tray back from where it was, which tips the vehicle over again (it ended up on
	# its side). A piece a Detacher let go of isn't joined any more, so it stays put.
	var move := t * state.transform.affine_inverse()
	for b in _hinged_bodies():
		var rid := b.get_rid()
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, move * b.global_transform)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	state.transform = t
	state.linear_velocity = Vector3.ZERO
	state.angular_velocity = Vector3.ZERO


## The other bodies joined to this one through hinges, however many hinges away
## (a tray on an arm on the chassis), but not ones that have come off.
func _hinged_bodies() -> Array[RigidBody3D]:
	var found: Array[RigidBody3D] = []
	var reached := {self: true}
	var grew := true
	while grew:
		grew = false
		for j in joints:
			var a: RigidBody3D = j.a
			var b: RigidBody3D = j.b
			for pair in [[a, b], [b, a]]:
				if reached.has(pair[0]) and not reached.has(pair[1]) and is_instance_valid(pair[1]):
					reached[pair[1]] = true
					found.append(pair[1])
					grew = true
	return found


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


func _exit_tree() -> void:
	# Leaving for good lets go of whatever the Grabbers hold. Parked while you're in
	# the garage (the whole world waits out of the tree, see Game.go_to_garage) keeps hold.
	if not parked_away:
		accessories.release_grabbers()
