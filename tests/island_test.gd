extends SceneTree
## Island tests: loads world/island.tscn with one starter vehicle and checks it can get about.
## Run:  godot --headless --path . --script res://tests/island_test.gd -- <vehicle> <scenario>
##   vehicle: a starter in data/blueprints (buggy, amphibian, plane, ...), or a res://....json path
##   scenario:
##     reach  from Spawn (by the Garage), hold W: get to the beach (ground under it lower than
##            1 m) within REACH_TIME s, without flipping. For vehicles with wheels.
##     move   hold W (and button 1 if a propeller is wired to it) for MOVE_TIME s: move at least
##            5 m. For the rest: the Drone and Helicopter fly, the Submarine starts at the beach spawn.
##     swim   reach, then keep going: out to water at least 2 m deep, still floating.
##     dive   in the deep Basin: press 1 to flood, sink more than 5 m (deeper than the test map's
##            pond), press 1 again to blow the tanks, come back up.
##     climb  an autopilot drives up the switchback road in the Peaks (CLIMB_ROUTE, the same corners
##            as tools/make_island.py) and must reach the airstrip shelf within CLIMB_TIME s.
##     props  the Scrapyard's loose containers (world/loose_prop.gd): there are PROP_COUNT, they're
##            props (layer 2); the stacks stand still and fall asleep; a shove slides one; one
##            dropped into the Basin floats.
## Exits 1 if a check fails. The island takes a second or two to build before anything moves.

const SCENARIOS := ["reach", "move", "swim", "dive", "climb", "props"]
const PROP_COUNT := 13 # the two loose container stacks in data/town.json (8 + 5)
const PROP_SETTLE := 180 # frames the woken stacks get to stand still
const PROP_PUSH := 60 * 5 # frames the shoved one gets to slide
const PROP_FLOAT := 60 * 10 # frames the one in the sea gets to bob
# The road's corners (x, z), from the bottom to the airstrip shelf (56 m up).
const CLIMB_ROUTE := [Vector2(105, -160), Vector2(320, -190), Vector2(190, -230), Vector2(330, -268), Vector2(400, -285)]
const CLIMB_TIME := 90.0
const SHELF_HEIGHT := 54.0
const REACH_TIME := 30.0
const MOVE_TIME := 8.0
const SWIM_TIME := 25.0 # after reaching the beach
const DIVE_AT := Vector3(220, -0.3, 280) # the middle of the Basin, 28 m deep
const FLOOD_FRAME := 60
const BLOW_FRAME := 60 + 60 * 20 # 20 s of sinking
const DIVE_END_FRAME := BLOW_FRAME + 60 * 12

var main: Node
var terrain: Node
var vehicle_arg := "buggy"
var scenario := "reach"
var path := ""
var frame := 0
var failures := 0
var start := Vector3.ZERO
var min_upright := 1.0
var wired_propeller := false # hold button 1 too (the Drone's rotors are on it)
var reached_at := -1.0 # seconds when it got to the beach
var swim_frames := 0 # frames spent out in deep water, floating
var marks := {}
var waypoint := 1 # climb: the corner it's driving towards
var props: Array = [] # props: the loose containers
var prop_start: Array = [] # ...where each was before they were woken


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		vehicle_arg = args[0]
	if args.size() > 1:
		scenario = args[1]
	path = vehicle_arg if vehicle_arg.ends_with(".json") else "res://data/blueprints/%s.json" % vehicle_arg
	if not ResourceLoader.exists(path) and not FileAccess.file_exists(path) or scenario not in SCENARIOS:
		printerr("FAIL unknown vehicle or scenario: %s %s (scenarios: %s)" % [vehicle_arg, scenario, SCENARIOS])
		quit(1)
		return
	for p in PartCatalog.load_blueprint(path).get("parts", []):
		if p.has("button") and String(p.part).contains("propeller"):
			wired_propeller = true
	main = load("res://world/island.tscn").instantiate()
	main.blueprints.assign([path])
	root.add_child(main)
	terrain = main.get_node("Terrain")


func _physics_process(_delta: float) -> bool:
	if main == null:
		return true
	frame += 1
	var v: Vehicle = main.vehicle
	if v == null:
		check(false, "the island spawned a vehicle")
		return _finish()
	var t := frame / 60.0
	if frame == 2:
		if scenario == "dive":
			v.global_transform = Transform3D(Basis.IDENTITY, DIVE_AT)
		if scenario == "climb":
			# At the bottom of the road, pointing up its first stretch.
			var a: Vector2 = CLIMB_ROUTE[0]
			var b: Vector2 = CLIMB_ROUTE[1]
			var yaw := atan2(-(b.x - a.x), -(b.y - a.y)) # forward is -z
			v.global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(a.x, terrain.height_at(a.x, a.y) + 1.5, a.y))
		start = v.global_position
		print("vehicle: %s  %.0f kg  starts at %s (ground %.1f m)%s" % [v.blueprint_name, v.mass, start, _ground(v), "  water only: beach spawn" if v.water_only() else ""])
		if scenario == "props":
			_props_start()
		if scenario not in ["dive", "props"]:
			Input.action_press("accelerate")
		if wired_propeller and scenario == "move":
			Input.action_press("accessory_1")
	if frame < 2:
		return false
	# Upright only counts on the ground: the Plane takes off on the way and climbs steeply.
	if v.wheels.is_empty() or v.wheels.any(func(w): return w.grounded):
		min_upright = minf(min_upright, v.global_basis.y.y)
	if frame % 60 == 0:
		print("t=%4.1fs pos=(%6.1f %6.2f %6.1f) ground %5.1f m  %5.1f km/h  upright %.2f" % [
			t, v.global_position.x, v.global_position.y, v.global_position.z, _ground(v), v.speed_kmh(), v.global_basis.y.y])
	match scenario:
		"reach":
			if _ground(v) < 1.0:
				reached_at = t
				return _done(v)
			if t > REACH_TIME:
				return _done(v)
		"swim":
			if reached_at < 0.0 and _ground(v) < 1.0:
				reached_at = t
				print("        reached the beach at %.1f s" % t)
			if reached_at >= 0.0 and _ground(v) < -2.0 and v.global_position.y > -1.5:
				swim_frames += 1
			if swim_frames >= 120 or t > REACH_TIME + SWIM_TIME:
				return _done(v)
		"move":
			if t > MOVE_TIME:
				return _done(v)
		"climb":
			_autopilot(v)
			marks.highest = maxf(marks.get("highest", -INF), v.global_position.y)
			if v.global_position.y > SHELF_HEIGHT or t > CLIMB_TIME:
				marks.time = t
				return _done(v)
		"props":
			if _props_step():
				return _finish()
		"dive":
			if frame == FLOOD_FRAME: Input.action_press("accessory_1")
			if frame == FLOOD_FRAME + 4: Input.action_release("accessory_1")
			if frame == BLOW_FRAME:
				marks.deepest = v.global_position.y
				Input.action_press("accessory_1")
			if frame == BLOW_FRAME + 4: Input.action_release("accessory_1")
			if frame == DIVE_END_FRAME:
				return _done(v)
	if v.global_position.y < -40.0:
		check(false, "didn't fall out of the world (y %.1f)" % v.global_position.y)
		return _finish()
	return false


## Props: count them, check they're props, and note where they start.
func _props_start() -> void:
	props = main.get_tree().get_nodes_in_group("prop")
	check(props.size() == PROP_COUNT, "the Scrapyard has %d loose containers (got %d)" % [PROP_COUNT, props.size()])
	check(props.all(func(b): return b is RigidBody3D and b.collision_layer == 2), "they're rigid bodies on the props layer")
	for b: RigidBody3D in props:
		prop_start.append(b.global_position)


## Props: let the stacks stand, shove one, drop one in the sea. True when done.
func _props_step() -> bool:
	if props.is_empty():
		return true
	var f := frame - 2
	if f == PROP_SETTLE:
		var worst := 0.0
		for i in props.size():
			worst = maxf(worst, (props[i] as Node3D).global_position.distance_to(prop_start[i]))
		check(worst < 1.0, "the stacks stand still (most moved: %.2f m)" % worst)
		check(props.all(func(b): return b.sleeping), "...and go to sleep (%d of %d asleep)" % [props.filter(func(b): return b.sleeping).size(), props.size()])
		# Shove the lowest one sideways, and drop the top one into the Basin.
		props.sort_custom(func(a, b): return a.global_position.y < b.global_position.y)
		var low: RigidBody3D = props[0] # a bottom one with nothing on it (stacks are 1-3 high)
		for b: RigidBody3D in props:
			if b.global_position.y < props[0].global_position.y + 1.0 and not props.any(func(o): return o != b and o.global_position.y > b.global_position.y + 1.0 and Vector2(o.global_position.x - b.global_position.x, o.global_position.z - b.global_position.z).length() < 1.5):
				low = b
				break
		props.erase(low)
		props.push_front(low)
		marks.shoved_from = low.global_position
		low.apply_central_impulse(low.global_basis.x * low.mass * 4.0) # along its length: the next column is beside it
		var top: RigidBody3D = props[-1]
		top.global_transform = Transform3D(Basis.IDENTITY, DIVE_AT + Vector3(0, 3, 0))
		top.linear_velocity = Vector3.ZERO
		top.angular_velocity = Vector3.ZERO
	if f == PROP_SETTLE + PROP_PUSH:
		var moved: float = (props[0] as Node3D).global_position.distance_to(marks.shoved_from)
		check(moved > 0.5, "a shove slides a container (%.2f m)" % moved)
	if f == PROP_SETTLE + PROP_FLOAT:
		var top: RigidBody3D = props[-1]
		check(top.global_position.y > -1.5 and absf(top.linear_velocity.y) < 0.5,
			"a container in the sea floats (y %.2f, sinking %.2f m/s)" % [top.global_position.y, -top.linear_velocity.y])
		return true
	return false


## Climb: steer at the next corner of the road; ease off for the hairpins.
func _autopilot(v: Vehicle) -> void:
	var at := Vector2(v.global_position.x, v.global_position.z)
	var target: Vector2 = CLIMB_ROUTE[waypoint]
	if at.distance_to(target) < 9.0 and waypoint < CLIMB_ROUTE.size() - 1:
		waypoint += 1
		print("        corner %d at %.1f s, %.1f m up" % [waypoint - 1, frame / 60.0, v.global_position.y])
		target = CLIMB_ROUTE[waypoint]
	var fwd := -v.global_basis.z
	var want := (target - at).normalized()
	# + = the target is to the left.
	var err := rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(want)) * -1.0
	_hold("steer_left", err > 4.0)
	_hold("steer_right", err < -4.0)
	# Slow down before a hairpin and round it, like a careful driver.
	var corner_ahead := waypoint < CLIMB_ROUTE.size() - 1 and at.distance_to(target) < 35.0
	var too_fast := v.speed_kmh() > (20.0 if corner_ahead or absf(err) > 45.0 else 60.0)
	_hold("accelerate", not too_fast)
	_hold("brake", too_fast and v.speed_kmh() > 25.0)


func _hold(action: String, down: bool) -> void:
	if down:
		Input.action_press(action)
	else:
		Input.action_release(action)


## The ground's height under the vehicle.
func _ground(v: Vehicle) -> float:
	return terrain.height_at(v.global_position.x, v.global_position.z)


func _done(v: Vehicle) -> bool:
	var moved := v.global_position.distance_to(start)
	print("moved %.1f m, min upright %.2f" % [moved, min_upright])
	match scenario:
		"reach":
			check(reached_at >= 0.0, "got from Spawn to the beach within %.0f s (%s)" % [REACH_TIME, "%.1f s" % reached_at if reached_at >= 0.0 else "didn't"])
			check(min_upright > 0.5, "didn't flip on the way (min upright on the ground %.2f)" % min_upright)
		"swim":
			check(reached_at >= 0.0, "got from Spawn to the beach (%s)" % ("%.1f s" % reached_at if reached_at >= 0.0 else "didn't"))
			check(swim_frames >= 120, "swam out to water 2 m deep and stayed afloat there for 2 s (%.1f s)" % (swim_frames / 60.0))
		"move":
			check(moved >= 5.0, "moved at least 5 m in %.0f s (%.1f m)" % [MOVE_TIME, moved])
			if v.water_only():
				check(start.distance_to(main.pond_spawn.global_position) < 1.0, "a boat with only water propellers started at the beach spawn")
		"dive":
			var sank: float = start.y - marks.deepest
			var rose: float = v.global_position.y - marks.deepest
			print("floating at y %.2f, flooded down to %.2f, blown back up to %.2f" % [start.y, marks.deepest, v.global_position.y])
			check(sank > 5.0, "flooded, it sank more than 5 m in the deep Basin (%.1f m)" % sank)
			check(marks.deepest > terrain.height_at(DIVE_AT.x, DIVE_AT.z), "...without going through the sea floor")
			check(rose > 2.0, "blown, it came back up more than 2 m (%.1f m)" % rose)
		"climb":
			print("highest %.1f m, reached corner %d of %d" % [marks.highest, waypoint, CLIMB_ROUTE.size() - 1])
			check(v.global_position.y > SHELF_HEIGHT, "drove up the switchback road to the airstrip shelf (%.1f m up) in %.0f s" % [marks.highest, marks.time])
			check(min_upright > 0.5, "didn't flip on the way up (min upright %.2f)" % min_upright)
	return _finish()


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


func _finish() -> bool:
	print("RESULT island %s %s: %s" % [vehicle_arg, scenario, "PASS" if failures == 0 else "FAIL (%d)" % failures])
	quit(1 if failures > 0 else 0)
	return true
