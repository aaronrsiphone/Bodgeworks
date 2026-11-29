class_name Vehicle
extends RigidBody3D
## A vehicle built from a blueprint. This script just puts the pieces together:
##
##   VehicleGraph      (vehicle_graph.gd)     the parts, and which ones are stuck together
##   AssemblyCompiler  (assembly_compiler.gd) graph -> rigid body: colliders, looks, mass,
##                                            centre of mass, inertia
##   ForceModel        (force_model.gd)       every tick: wheels, propellers, wings,
##                                            water and air push on the body
##   Accessories       (accessories.gd)       the accessory buttons: springs, winches, ballast
##
## The Vehicle is the rigid body itself (one body, because nothing moves yet; see
## #15). It also holds the player's controls and the battery.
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
## Propellers and wheels wired to a button run only while it's held.
var held := [false, false, false, false]

var blueprint_name := ""
var graph: VehicleGraph # the parts and how they're joined
var parts: Array[Dictionary] = [] # the compiled parts on this body (see AssemblyCompiler.compile)
var forces := ForceModel.new()
var accessories := Accessories.new()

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
## Accessory buttons: button number (1-3) -> the parts wired to it.
var buttons: Dictionary:
	get: return accessories.buttons
var winches: Array[Dictionary]:
	get: return accessories.winches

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
	var compiled := AssemblyCompiler.compile(graph, self)
	if compiled.left_behind > 0:
		push_warning("'%s': %d part(s) aren't touching the vehicle, so they were left behind." % [blueprint_name, compiled.left_behind])
	parts = compiled.parts
	if parts.is_empty():
		push_error("Blueprint '%s' has no parts" % blueprint_name)
		return

	forces.setup(parts, compiled.com, mass)
	accessories.setup(self, self, parts)

	var f := battery_for(parts.map(func(p): return p.def))
	charge_capacity = f.capacity
	battery_use = f.use
	has_batteries = f.batteries > 0
	charge = charge_capacity

	if not has_seat:
		push_warning("'%s' has no seat, so nobody can drive it." % blueprint_name)
	if engine_power == 0.0:
		push_warning("'%s' has no engine, so wheels and propellers won't push." % blueprint_name)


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
	var speed := linear_velocity.dot(-global_basis.z)
	var throttle_now := throttle
	forces.drive(self, self, delta) # the power budget and the wheels
	accessories.step(delta) # springs, winches, ballast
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
