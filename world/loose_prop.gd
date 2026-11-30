extends RigidBody3D
## A loose thing in the world you can push, stack, tow, lift with a winch or
## knock into the sea: the Scrapyard's shipping containers, for now (#60 will
## add more). It's on physics layer 2 "props", like the crates, so wheels roll
## over the ground under it but bodies, hooks and springs all push it about.
##
## It floats like the mission cargo: the deeper it sits in water, the harder
## the water pushes it up (up to `buoyancy` kg) and the more it slows it down.
## It starts asleep, so a stack stays stacked until something bumps it.
## No class_name (see CLAUDE.md): preload it.

const LAYER_WORLD := 1
const LAYER_PROPS := 2
const LAYER_VEHICLES := 4

## Its size in metres (the collider is a box this big).
var size := Vector3.ONE
## Kg it can hold up under water. More than its mass = it floats.
var buoyancy := 0.0


## Sets it up: a box `box_size` big weighing `kg`, holding up `float_kg` under
## water, with `look` (a Node3D, centred) as its picture.
func setup(box_size: Vector3, kg: float, float_kg: float, friction: float, look: Node3D) -> void:
	size = box_size
	buoyancy = float_kg
	mass = kg
	collision_layer = LAYER_PROPS
	collision_mask = LAYER_WORLD | LAYER_PROPS | LAYER_VEHICLES
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = friction
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = box_size
	shape.shape = box
	add_child(shape)
	add_child(look)
	add_to_group("prop")
	can_sleep = true


func _ready() -> void:
	# Asleep once it's in the world (bodies wake up as they go in), so a stack
	# stays stacked until something bumps it.
	sleeping = true


func _physics_process(_delta: float) -> void:
	if sleeping or buoyancy <= 0.0:
		return
	for water in get_tree().get_nodes_in_group("water"):
		var depth: float = water.depth_at(global_position)
		var submerged := clampf(depth / size.y + 0.5, 0.0, 1.0)
		if submerged <= 0.0:
			continue
		# Lift: up to `buoyancy` kg when it's all under.
		apply_central_force(Vector3.UP * buoyancy * 9.8 * submerged)
		# Water drag. Up and down it's "critical" for how springy the floating
		# is, so it settles at the waterline instead of bobbing for ever.
		var springy := buoyancy * 9.8 / size.y # newtons per metre deeper
		var settle := 2.0 * sqrt(springy * mass)
		var v := linear_velocity
		apply_central_force(-Vector3(v.x * mass * 0.8, v.y * settle, v.z * mass * 0.8))
		apply_torque(-angular_velocity * mass * size.length_squared() * 0.3 * submerged)
