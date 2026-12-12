extends Node3D
## A reusable physics playground layered over the test map, outside missions.
## data/playground.json places the course, boost/launch pads, bowling and goal.
## Rings use swept crossings, so fast vehicles cannot skip through the sensor.
## Jumps only score after a wheeled vehicle takes off AND lands upright. Reset,
## teleport and vehicle changes cancel the measurement. Toys are capped and
## disposable; personal records are saved by Game, independently of missions.

const Baker := preload("res://kit/baker.gd")
const PropKit := preload("res://world/prop_kit.gd")
const LooseProp := preload("res://world/loose_prop.gd")
const Dashboard := preload("res://world/playground_hud.gd")
const Sound := preload("res://world/playground_sound.gd")
const INK := Color("#25394c")
const CREAM := Color("#f1f5da")
const GOLD := Color("#ffc847")
const AQUA := Color("#44dcb8")
const TOY_KINDS := ["big_ball", "crate", "barrel", "plank", "ramp"]

@export_file("*.json") var data_path := "res://data/playground.json"

var main: Node
var data := {}
var rings: Array[Dictionary] = []
var ring_index := 0
var score := 0
var best_score := 0
var combo := 0
var combo_left := 0.0
var best_jump := 0.0
var pins: Array[RigidBody3D] = []
var toys: Array[Node3D] = []
var ball: RigidBody3D
var sound: Node
var dashboard: Control
var _vehicle: Vehicle
var _previous := Vector3.ZERO
var _pad_inside := {}
var _fallen := {}
var _was_grounded := false
var _air_time := 0.0
var _takeoff := Vector3.ZERO
var _jump_live := false
var _goal_scored := false
var _toy_cooldown := 0.0
var _suppress_jump := 0.0
var selected_toy := 0


func _ready() -> void:
	main = get_parent()
	data = PartCatalog.load_json(data_path)
	if data.is_empty():
		push_error("Playground needs data/playground.json")
		return
	best_score = roundi(Game.playground_best("score"))
	best_jump = Game.playground_best("jump")
	sound = Sound.new()
	add_child(sound)
	_build_arena()
	_build_rings()
	reset_pins()
	_spawn_ball()
	dashboard = Dashboard.new()
	dashboard.playground = self
	main.get_node("HUD").add_child(dashboard)
	main.hud.hide()
	main.keys_label.hide()
	_sync_vehicle()


func _exit_tree() -> void:
	# The HUD lives in the map's CanvasLayer rather than under this Node3D.
	if is_instance_valid(dashboard):
		dashboard.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart_mission"):
		restart()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("playground_toy"):
		spawn_toy(TOY_KINDS[selected_toy])
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("playground_next_toy"):
		selected_toy = (selected_toy + 1) % TOY_KINDS.size()
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if data.is_empty() or not is_instance_valid(main.vehicle):
		return
	_toy_cooldown = maxf(0, _toy_cooldown - delta)
	combo_left = maxf(0, combo_left - delta)
	if combo_left == 0:
		combo = 0
	_suppress_jump = maxf(0, _suppress_jump - delta)
	if _vehicle != main.vehicle:
		_sync_vehicle()
	var at := _vehicle.global_position
	if _previous.distance_to(at) > float(data.get("max_scoring_step", 15)):
		# Spawning, recovery and test tools move vehicles without driving a course.
		_sync_vehicle()
		return
	if ring_index < rings.size():
		var ring: Dictionary = rings[ring_index]
		if crossed_ring(_previous, at, ring.at, ring.normal, ring.radius):
			collect_ring()
	_check_pads(at)
	_check_jump(delta, at)
	_check_pins()
	_check_goal()
	_previous = at


func _sync_vehicle() -> void:
	_vehicle = main.vehicle
	_previous = _vehicle.global_position
	_pad_inside.clear()
	_jump_live = false
	_was_grounded = false
	_air_time = 0
	_suppress_jump = 0.6


## Crossing either way counts, but driving near a ring or along its plane doesn't.
static func crossed_ring(from: Vector3, to: Vector3, center: Vector3, normal: Vector3, radius: float) -> bool:
	var a := (from - center).dot(normal)
	var b := (to - center).dot(normal)
	if a * b > 0 or absf(a - b) < 0.0001:
		return false
	var hit := from.lerp(to, a / (a - b)) - center
	return hit.length_squared() <= radius * radius


func collect_ring() -> void:
	if ring_index >= rings.size():
		return
	var at: Vector3 = rings[ring_index].at
	ring_index += 1
	_update_rings()
	award(int(data.get("ring_points", 100)), "ring", at)
	if ring_index == rings.size():
		award(int(data.get("course_points", 500)), "star", at)


func award(points: int, kind: String, at: Vector3) -> void:
	combo = mini(combo + 1, 4) if combo_left > 0 else 1
	combo_left = float(data.get("combo_seconds", 6))
	var before := score
	var earned := points * combo
	score += earned
	if Game.record_playground("score", score):
		best_score = score
	dashboard.celebrate(kind, "+%d" % earned)
	for threshold in data.get("stars", []):
		if before < threshold and score >= threshold:
			kind = "star"
			dashboard.celebrate("star", str(score))
	sound.play(kind, combo)
	_burst(at, GOLD if kind == "star" or kind == "ring" else AQUA)


func _check_pads(at: Vector3) -> void:
	for i in data.get("pads", []).size():
		var pad: Dictionary = data.pads[i]
		var center := _vec(pad.at)
		var local := (at - center).rotated(Vector3.UP, -deg_to_rad(pad.get("yaw", 0)))
		var inside := absf(local.x) < float(pad.size[0]) / 2 and absf(local.z) < float(pad.size[1]) / 2 and local.y > -0.5 and local.y < 2.8
		if inside and not _pad_inside.get(i, false) and _vehicle.linear_velocity.length() < float(data.get("max_boost_speed", 32)):
			var forward := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(pad.get("yaw", 0)))
			_vehicle.apply_central_impulse(_vehicle.mass * (forward * float(pad.get("boost", 0)) + Vector3.UP * float(pad.get("lift", 0))))
			sound.play("power")
			_burst(at, AQUA)
		_pad_inside[i] = inside


func _check_jump(delta: float, at: Vector3) -> void:
	if _vehicle.wheels.is_empty():
		return
	var grounded := _vehicle.wheels.any(func(w): return w.grounded)
	if Input.is_action_just_pressed("reset_vehicle") or _vehicle._reset_requested:
		_suppress_jump = 1.0
		_jump_live = false
	if _suppress_jump > 0:
		_was_grounded = grounded
		return
	if _was_grounded and not grounded and _vehicle.linear_velocity.y > 0.5:
		_takeoff = at
		_air_time = 0
		_jump_live = true
	if _jump_live:
		_air_time += delta
		var rules: Dictionary = data.get("jump", {})
		if _air_time > float(rules.get("max_airtime", 8)):
			_jump_live = false # long flights have their own ring course
		elif grounded:
			var distance := Vector2(at.x - _takeoff.x, at.z - _takeoff.z).length()
			if _air_time > float(rules.get("min_airtime", 0.35)) and distance > float(rules.get("min_distance", 3)) and _vehicle.global_basis.y.dot(Vector3.UP) > float(rules.get("upright", 0.55)):
				award(roundi(distance * float(rules.get("points_per_metre", 12))), "jump", at)
				dashboard.celebrate("jump", "%.1f m" % distance)
				if Game.record_playground("jump", distance):
					best_jump = distance
			_jump_live = false
	_was_grounded = grounded


func _check_pins() -> void:
	for i in pins.size():
		if _fallen.has(i) or not is_instance_valid(pins[i]):
			continue
		var pin := pins[i]
		if pin.global_basis.y.dot(Vector3.UP) < 0.55 or pin.global_position.distance_to(pin.get_meta("start")) > 2.5:
			_fallen[i] = true
			award(int(data.bowling.get("pin_points", 40)), "pin", pin.global_position)
			if _fallen.size() == pins.size():
				award(int(data.bowling.get("strike_points", 400)), "star", pin.global_position)


func _check_goal() -> void:
	if not is_instance_valid(ball):
		return
	var goal: Dictionary = data.goal
	var local := ball.global_position - _vec(goal.at)
	var inside := absf(local.x) < float(goal.width) / 2 - 0.7 and local.z > -2 and local.z < 3 and local.y < 4
	if inside and not _goal_scored:
		award(int(goal.get("points", 250)), "ball", ball.global_position)
	_goal_scored = inside
	if ball.global_position.y < -15:
		_spawn_ball.call_deferred()


## Start over without replacing the player's vehicle or affecting mission records.
func restart() -> void:
	score = 0
	combo = 0
	combo_left = 0
	ring_index = 0
	_update_rings()
	clear_toys()
	reset_pins()
	_spawn_ball()
	_sync_vehicle()
	dashboard.celebrate("ring", "0 / %d" % rings.size())


func reset_pins() -> void:
	for pin in pins:
		if is_instance_valid(pin):
			pin.queue_free()
	pins.clear()
	_fallen.clear()
	var center := _vec(data.bowling.at)
	var gap := float(data.bowling.get("spacing", 1.8))
	for row in 4:
		for col in row + 1:
			var pin := LooseProp.new()
			pin.kind = "bowling_pin"
			pin.start_asleep = true
			var shape := CapsuleShape3D.new()
			shape.radius = 0.55
			shape.height = 2.8
			var look := Node3D.new()
			var b := Baker.new()
			b.lathe(PackedVector2Array([Vector2(0, -1.4), Vector2(0.42, -1.4), Vector2(0.58, -1.1), Vector2(0.5, -0.5), Vector2(0.23, 0.4), Vector2(0.2, 0.7), Vector2(0.37, 0.95), Vector2(0.28, 1.3), Vector2(0, 1.4)]), CREAM)
			b.cyl(0.245, 0.18, Color("#f06359"), Vector3(0, 0.4, 0))
			b.build(look)
			pin.setup_shape(shape, Basis.IDENTITY, Vector3(1.1, 2.8, 1.1), 22, 0, 0.65, 0.12, look)
			pin.position = center + Vector3((col - row / 2.0) * gap, 1.42, -row * gap)
			add_child(pin)
			pin.set_meta("start", pin.global_position)
			pins.append(pin)


func _spawn_ball() -> void:
	if is_instance_valid(ball):
		ball.queue_free()
	ball = PropKit.spawn("big_ball")
	ball.position = _vec(data.goal.ball)
	add_child(ball)
	_goal_scored = false


## Put a physical toy seven metres in front of the build, on the surface below.
## A cap and oldest-first removal keep unlimited button presses cheap.
func spawn_toy(kind: String) -> void:
	if _toy_cooldown > 0 or not is_instance_valid(main.vehicle):
		return
	if kind != "ramp" and not PropKit.defs().has(kind):
		return
	_toy_cooldown = float(data.get("toy_cooldown", 0.25))
	selected_toy = TOY_KINDS.find(kind)
	toys.assign(toys.filter(func(n): return is_instance_valid(n) and not n.is_queued_for_deletion()))
	while toys.size() >= int(data.get("max_toys", 24)):
		var old := toys.pop_front() as Node3D
		old.queue_free()
	var v: Vehicle = main.vehicle
	var forward := -v.global_basis.z
	forward.y = 0
	if forward.length() < 0.1:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	var reach := float(data.get("ramp_distance", 10)) if kind == "ramp" else float(data.get("toy_distance", 7))
	var at := v.global_position + forward * reach
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 30, at + Vector3.DOWN * 60, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	at.y = hit.position.y if not hit.is_empty() else 0
	var toy: Node3D
	if kind == "ramp":
		toy = _ramp(at, rad_to_deg(atan2(-forward.x, -forward.z)))
	else:
		var prop := PropKit.spawn(kind)
		prop.position = at + Vector3.UP * (PropKit.size_of(PropKit.def(kind)).y / 2 + 0.4)
		add_child(prop)
		toy = prop
	toys.append(toy)
	sound.play("power")


func clear_toys() -> void:
	for toy in toys:
		if is_instance_valid(toy):
			toy.queue_free()
	toys.clear()


func _build_rings() -> void:
	for spec: Dictionary in data.get("rings", []):
		var at := _vec(spec.at)
		var radius := float(spec.get("radius", 4.6))
		var yaw := deg_to_rad(spec.get("yaw", 0))
		var root := Node3D.new()
		root.position = at
		root.rotation.y = yaw
		add_child(root)
		var mesh := TorusMesh.new()
		mesh.inner_radius = radius
		mesh.outer_radius = radius + 0.38
		mesh.rings = 32
		mesh.ring_segments = 8
		var hoop := MeshInstance3D.new()
		hoop.mesh = mesh
		hoop.rotation.x = PI / 2
		var material := StandardMaterial3D.new()
		material.roughness = 0.35
		material.emission_enabled = true
		hoop.material_override = material
		root.add_child(hoop)
		# Two chunky feet make even the floating hoops read as playground equipment.
		var b := Baker.new()
		for side: float in [-1, 1]:
			b.rbox(Vector3(1.2, 0.45, 1.6), INK, Vector3(side * radius * 0.82, -at.y + 0.2, 0), 0.14)
			b.cyl(0.17, maxf(0.4, at.y - radius * 0.5), AQUA, Vector3(side * radius * 0.82, -(at.y + radius * 0.5) / 2, 0))
		b.build(root)
		rings.append({"at": at, "normal": Vector3.BACK.rotated(Vector3.UP, yaw), "radius": radius, "material": material})
	_update_rings()


func _update_rings() -> void:
	for i in rings.size():
		var material: StandardMaterial3D = rings[i].material
		material.albedo_color = AQUA if i < ring_index else (GOLD if i == ring_index else Color("#608ba1"))
		material.emission = material.albedo_color
		material.emission_energy_multiplier = 0.65 if i == ring_index else 0.05


func _build_arena() -> void:
	var b := Baker.new()
	b.auto_metal = false
	# Broad inlaid lanes and repeating kerbs give distance and scale without textures.
	b.box(Vector3(15, 0.025, 114), INK, Vector3(0, 0.018, -42))
	b.box(Vector3(15, 0.025, 72), INK, Vector3(-78, 0.018, -6))
	b.box(Vector3(17, 0.025, 116), INK, Vector3(70, 0.018, 12))
	for z in range(-96, 16, 4):
		for x: float in [-8, 8]:
			b.box(Vector3(0.65, 0.04, 2), CREAM if z % 8 == 0 else Color("#ed7564"), Vector3(x, 0.04, z))
	for z in range(-19, 20, 4):
		b.box(Vector3(0.2, 0.04, 1.7), CREAM, Vector3(-78, 0.04, z))
	for pad: Dictionary in data.get("pads", []):
		var at := _vec(pad.at)
		b.push_at(at, Basis(Vector3.UP, deg_to_rad(pad.get("yaw", 0))))
		b.rbox(Vector3(pad.size[0], 0.06, pad.size[1]), Color(pad.color).darkened(0.3), Vector3.ZERO, 0.03)
		for z: float in [-2.5, 0, 2.5]:
			for side: float in [-1, 1]:
				b.box(Vector3(3.8, 0.08, 0.6), Color(pad.color), Vector3(side * 1.35, 0.08, z), Basis(Vector3.UP, side * -0.55))
		b.pop()
	# Finish gate and its net. The giant ball can be pushed, carried or winched here.
	var goal: Dictionary = data.goal
	var at := _vec(goal.at)
	var half := float(goal.width) / 2
	for side: float in [-1, 1]:
		b.cyl(0.28, 6, Color("#f66d69"), at + Vector3(side * half, 3, 0))
	b.cyl(0.28, half * 2, Color("#f66d69"), at + Vector3(0, 6, 0), Vector3.RIGHT)
	for x in range(-int(half), int(half) + 1):
		b.box(Vector3(0.05, 5.8, 0.06), CREAM, at + Vector3(x, 3, 2.7))
	for y in 6:
		b.box(Vector3(half * 2, 0.05, 0.06), CREAM, at + Vector3(0, y, 2.7))
	b.box(Vector3(half * 2, 0.03, 5), AQUA.darkened(0.35), at + Vector3(0, 0.02, 0))
	# Giant striped pennants at the corners frame the play space. All are baked.
	for x: float in [-105, 105]:
		for z: float in [-105, 95]:
			b.cyl(0.35, 15, INK, Vector3(x, 7.5, z))
			b.rbox(Vector3(2, 1, 2), GOLD, Vector3(x, 0.5, z), 0.2)
			b.tri(Vector3(x, 15, z), Vector3(x + 6, 13, z), Vector3(x, 11, z), Vector3.FORWARD, AQUA if x > 0 else Color("#f37066"))
			for y in 5:
				b.cyl(0.37, 0.55, CREAM, Vector3(x, 9 + y, z))
	b.build(self)
	# Solid backstop for ball play. Nothing is placed in the old drivetrain test lanes.
	_box(Vector3(half * 2, 4, 0.35), at + Vector3(0, 2, 3), INK)
	for spec: Dictionary in data.get("ramps", []):
		_ramp(_vec(spec.at), float(spec.get("yaw", 0)))


func _box(size: Vector3, at: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var b := Baker.new()
	b.rbox(size, color, Vector3.ZERO, 0.06)
	b.build(body)
	add_child(body)
	return body


func _ramp(at: Vector3, yaw: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.rotation.y = deg_to_rad(yaw)
	var points := PackedVector3Array([Vector3(-4, 0, 5), Vector3(4, 0, 5), Vector3(-4, 0, -5), Vector3(4, 0, -5), Vector3(-4, 3, -5), Vector3(4, 3, -5)])
	var shape := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	shape.shape = hull
	body.add_child(shape)
	var b := Baker.new()
	b.quad(points[0], points[1], points[5], points[4], Vector3.UP, Color("#48acd5"))
	b.tri(points[0], points[4], points[2], Vector3.LEFT, INK)
	b.tri(points[1], points[3], points[5], Vector3.RIGHT, INK)
	b.quad(points[2], points[4], points[5], points[3], Vector3.FORWARD, INK)
	for x: float in [-3.8, 3.8]:
		b.box(Vector3(0.25, 0.1, 10.44), GOLD, Vector3(x, 1.55, 0), Basis(Vector3.RIGHT, atan(0.3)))
	b.build(body)
	add_child(body)
	return body


func _burst(at: Vector3, color: Color) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var particles := CPUParticles3D.new()
	particles.position = at + Vector3.UP
	particles.amount = 24
	particles.lifetime = 0.8
	particles.one_shot = true
	particles.explosiveness = 1
	particles.direction = Vector3.UP
	particles.spread = 75
	particles.initial_velocity_min = 3
	particles.initial_velocity_max = 7
	particles.gravity = Vector3(0, -9, 0)
	particles.color = color
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.12, 0.12, 0.22)
	particles.mesh = mesh
	add_child(particles)
	particles.emitting = true
	get_tree().create_timer(1.1).timeout.connect(particles.queue_free)


static func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
