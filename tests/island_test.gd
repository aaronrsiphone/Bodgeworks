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
##     farm   the Farm (#24): its three world tasks are there and not done, every prop in
##            data/town.json is there and settles on the ground (not under it, not rolling away).
##     fish   (Claw Truck) the Harbor's fishing task: park on the dock's edge over a sunken treasure
##            chest, fish it up with the Claw Winch, reverse off the back of the dock (over its
##            step), drive round the crane and back up onto the dock to the pen, and drop it in
##            (1 of 3); the other two are put in -> done.
##     hay    the hay task: three bales put in the pen by the barn -> done, the flag goes up,
##            Game.world_state remembers it; the island built again (a garage trip) starts
##            with it done.
##     ball   an autopilot pushes the giant ball into the goal (#19's chase-the-ball steering).
##     race   an autopilot drives the gates round the pond in order (#18) -> done.
##     haul   the Farm Tractor: its hook (button 2, shooting backwards) catches the BOTTOM
##            container of a 3-high Scrapyard stack and drags the stack HAUL_DISTANCE m
##            across the yard floor without stalling, tipping or veering off.
##     river  the Farm Tractor hooks a single Scrapyard container, hauls it up the west ramp
##            (13 m up), over the rim and down into the river, where it floats.
##     lighthouse  the lighthouse task (#103): its battery starts sunk in the shallows by the
##            rock, the lamp is out; a battery put in the zone at the top -> done, the flag
##            goes up and the lamp lights. (How you get it there is up to the player.)
##     fleet  (a vehicle with a Grabber on 1: tests/blueprints/grabber_buggy.json) vehicles stay in
##            the world: grab a hay bale, G to the garage (the island waits out of the tree),
##            Start with another build -> the same island, every prop where it was, the first
##            vehicle where you left it, still holding the bale, the new one parked beside the
##            start; Tab swaps between them and the parked one stays put with its brakes on.
##     charge the charging mats (#93): all five are there, on the ground. Parked on the
##            Garage pad with a nearly flat battery, it fills to 90% in time; reversing off
##            stops the charging; driving across the pad without stopping adds nothing.
## Exits 1 if a check fails. The island takes a second or two to build before anything moves.

const SCENARIOS := ["reach", "move", "swim", "dive", "climb", "props", "farm", "hay", "ball", "race", "charge", "haul", "river", "fish", "lighthouse", "fleet"]
const CHARGERS := ["garage", "farm", "harbor", "scrapyard", "airstrip"]
const FARM_SETTLE := 60 * 4 # frames the Farm's props get to settle
const BALL_TIME := 60.0
const RACE_TIME := 120.0
const PROP_COUNT := 13 # the two loose container stacks in data/town.json (8 + 5)
const PROP_SETTLE := 180 # frames the woken stacks get to stand still
const PROP_PUSH := 60 * 5 # frames the shoved one gets to slide
const PROP_FLOAT := 60 * 10 # frames the one in the sea gets to bob
# The road's corners (x, z), from the bottom to the airstrip shelf (56 m up).
const CLIMB_ROUTE := [Vector2(105, -160), Vector2(320, -190), Vector2(190, -230), Vector2(330, -268), Vector2(400, -285)]
const CLIMB_TIME := 90.0
const SHELF_HEIGHT := 54.0
const REACH_TIME := 30.0
# River: up the Scrapyard's west ramp, over the rim, down to the river (bed ~1 m, water 3 m).
const RIVER_ROUTE := [Vector2(195, -45), Vector2(105, -45), Vector2(86, -32), Vector2(62, -27), Vector2(24, -22)] # north of two trees at (74, -37) and (66, -43)
const RIVER_BOX := "Container8" # a single one at the end of the second stack
const RIVER_TIME := 80.0
const HAUL_STACK := "Container0" # the bottom of a 3-high stack (Container1 and 2 sit on it)
const HAUL_GAP := 7.0 # m from the container's end to the tractor's middle
const HAUL_TIME := 25.0 # s of pulling after the hook catches
const HAUL_DISTANCE := 60.0 # m the bottom container must come (about 100 m: 79 m without _share_traction)
const FISH_CHEST := Vector2(-404, 88.6) # the chest it fishes up: the one nearest here (data/town.json)
const FISH_ROUTE := [Vector2(-386, 63), Vector2(-374, 70)] # off the back of the dock, round the crane's tower, then up onto the dock again
const FISH_BACK_TO := 64.0 # z: reverse straight back this far, off the back of the dock (over its little step)
const FISH_TIME := 70.0
const DOCK_TOP := 1.6 # the Harbor dock's top (world/island.tscn, Dock/Quay)
const MOVE_TIME := 8.0
const LIGHTHOUSE_BATTERY := Vector2(-470, 212) # where data/town.json sinks it
const FLEET_SECOND := "res://data/blueprints/helicopter.json" # what comes out of the garage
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
var tasks: Node # the island's Tasks node (world/tasks.gd)
var task: Node # the task this scenario is about
var prop_start: Array = [] # ...where each was before they were woken
var charger: Node # charge: the Garage's charging mat (world/charger.gd)
var phase := "" # charge: park, off, through
var phase_at := 0 # ...the frame it started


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
	if scenario == "fleet": # the island leaves the tree for a while: its own step
		return _fleet_step()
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
		if scenario == "river":
			# In front of the container's west end, facing the ramp.
			var c := _container(RIVER_BOX)
			var along := (c.global_basis.x * Vector3(-1, 0, -1)).normalized()
			_place(v, c.global_position + along * (3.0 + HAUL_GAP), along)
		if scenario == "haul":
			# Behind the stack's end, facing away along the container's length (its x),
			# into the open yard floor.
			var c := _container(HAUL_STACK)
			var along := c.global_basis.x * Vector3(1, 0, 1)
			along = along.normalized()
			var at := c.global_position + along * (3.0 + HAUL_GAP)
			_place(v, at, along)
			marks.along = along
		tasks = main.get_node("Tasks")
		if scenario == "ball":
			task = tasks.task("farm_ball")
			var ball := _props_of("big_ball")[0] as Node3D
			var goal: Vector3 = task._zone.origin
			var away := (ball.global_position - goal) * Vector3(1, 0, 1)
			_place(v, ball.global_position + away.normalized() * 22.0, goal - ball.global_position)
		if scenario == "fish":
			# On the dock, facing out to sea, with the claw right over a sunken chest.
			task = tasks.task("harbor_fish")
			var chest := _fish_chest()
			var w: Dictionary = v.winches[0]
			var facing := Basis(Vector3.UP, PI) # forward (-z) turned to +z: out to sea
			var reach: Vector3 = facing * w.anchor
			v.global_transform = Transform3D(facing, Vector3(chest.global_position.x - reach.x, DOCK_TOP + 1.0, chest.global_position.z - reach.z))
			phase = "settle"
			phase_at = frame
		if scenario == "race":
			task = tasks.task("farm_race")
			var g0: Transform3D = task.gates()[0]
			_place(v, g0 * Vector3(0, 0, 18.0), -g0.basis.z)
		start = v.global_position
		print("vehicle: %s  %.0f kg  starts at %s (ground %.1f m)%s" % [v.blueprint_name, v.mass, start, _ground(v), "  water only: beach spawn" if v.water_only() else ""])
		if scenario == "props":
			_props_start()
		if scenario not in ["dive", "props", "farm", "hay", "ball", "race", "charge", "haul", "river", "fish", "lighthouse"]:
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
		"farm":
			if _farm_step():
				return _finish()
		"hay":
			if _hay_step():
				return _finish()
		"lighthouse":
			if _lighthouse_step():
				return _finish()
		"ball":
			var ball := _props_of("big_ball")[0] as Node3D
			_ball_autopilot(v, ball, task._zone.origin)
			if task.done or t > BALL_TIME:
				check(task.done, "pushed the giant ball into the goal within %.0f s (%s)" % [BALL_TIME, "%.1f s" % t if task.done else "ball at %s" % ball.global_position])
				return _finish()
		"race":
			_drive_at(v, _race_target(), 18.0 if vehicle_arg == "tractor" else 30.0)
			if task.done or t > RACE_TIME:
				check(task.done, "drove through all %d gates in order within %.0f s (%s)" % [task.need, RACE_TIME, "%.1f s" % t if task.done else "passed %d" % task.count])
				check(min_upright > 0.5, "didn't flip on the way round (min upright %.2f)" % min_upright)
				return _finish()
		"charge":
			if _charge_step(v):
				return _finish()
		"haul":
			if _haul_step(v):
				return _finish()
		"river":
			if _river_step(v):
				return _finish()
		"fish":
			if _fish_step(v):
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
	props = main.get_tree().get_nodes_in_group("container")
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


# --- the Farm ------------------------------------------------------------------------

func _props_of(kind: String) -> Array:
	return main.get_tree().get_nodes_in_group("prop").filter(func(p): return p.get("kind") == kind)


## Puts the vehicle at `at` (on the ground), facing `towards`.
func _place(v: Vehicle, at: Vector3, towards: Vector3) -> void:
	var yaw := atan2(-towards.x, -towards.z)
	v.global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(at.x, terrain.height_at(at.x, at.z) + 1.5, at.z))


## Farm: the tasks are there and todo; every prop from town.json is there and
## settles on the ground. True when done.
func _farm_step() -> bool:
	var f := frame - 2
	if f == 1:
		var farm_tasks := tasks.get_children().filter(func(tk): return String(tk.name).begins_with("farm_")).size()
		check(farm_tasks == 3, "the Farm has 3 world tasks (%d)" % farm_tasks)
		for id in ["farm_hay", "farm_ball", "farm_race"]:
			var tk: Node = tasks.task(id)
			check(tk != null and not tk.done and tk.bubble.visible, "%s is there, not done yet, with its bubble showing" % id)
		var want := {}
		for p in PartCatalog.load_json("res://data/town.json").get("props", []):
			want[p.type] = want.get(p.type, 0) + int(p.get("count", 1)) * int(p.get("stack", 1))
		for kind: String in want:
			check(_props_of(kind).size() == want[kind], "%d %s from town.json (%d)" % [want[kind], kind, _props_of(kind).size()])
		check(tasks.task("farm_hay").in_zone().is_empty(), "no hay in the pen to start with")
		return false
	if f < FARM_SETTLE:
		return false
	var bad := []
	for p: RigidBody3D in main.get_tree().get_nodes_in_group("prop"):
		if p.is_in_group("container"):
			continue
		var g: float = terrain.height_at(p.global_position.x, p.global_position.z)
		if p.global_position.y < g - 0.3 or not (p.sleeping or p.linear_velocity.length() < 0.2):
			bad.append("%s y %.2f ground %.2f speed %.2f" % [p.name, p.global_position.y, g, p.linear_velocity.length()])
	check(bad.is_empty(), "every Farm prop settled on the ground after %d s %s" % [FARM_SETTLE / 60, bad])
	return true


## Hay: put three bales in the pen; the task is done, its flag goes up and the
## game remembers it, even when the island is built again (a trip to the garage).
func _hay_step() -> bool:
	var f := frame - 2
	if f == 1:
		task = tasks.task("farm_hay")
		var bales := _props_of("hay_bale")
		var z: Transform3D = task._zone
		for i in 3:
			var b: RigidBody3D = bales[i]
			b.global_transform = Transform3D(z.basis, z * Vector3((i - 1) * 4.0, 1.2, 1.0))
			b.linear_velocity = Vector3.ZERO
			b.sleeping = false
	if f == 60 * 3:
		check(task.done, "three bales in the pen: the hay task is done (%d in the zone)" % task.in_zone().size())
		check(task._flag.position.y > task._flag_top - 0.2, "...its flag went up (%.1f of %.1f m)" % [task._flag.position.y, task._flag_top])
		check(not task.bubble.visible, "...and its bubble popped")
		check(tasks.task("farm_ball").done == false, "the other tasks aren't done")
		var game := root.get_node("Game")
		check(game.world_state.tasks.get("farm_hay", false), "Game.world_state remembers it")
		# A garage trip builds the island again from scratch.
		main.queue_free()
		main = load("res://world/island.tscn").instantiate()
		main.blueprints.assign([path])
		root.add_child(main)
		terrain = main.get_node("Terrain")
	if f == 60 * 3 + 10:
		var again: Node = main.get_node("Tasks").task("farm_hay")
		check(again.done and not again.bubble.visible, "back from the garage, the hay task is still done")
		check(not main.get_node("Tasks").task("farm_race").done, "...and the race still isn't")
		return true
	return false


## Lighthouse: the battery starts on the sea floor and the lamp is out; a battery
## in the zone at the top does the task, raises the flag and lights the lamp.
func _lighthouse_step() -> bool:
	var f := frame - 2
	var lamp: Node = main.get_node("Town/Lamp_lighthouse_lamp")
	if f == 1:
		task = tasks.task("lighthouse_lamp")
		check(task != null and not task.done and task.bubble.visible, "the lighthouse task is there, not done, its bubble showing")
		check(lamp != null and not lamp.lit, "the lighthouse lamp is out")
	if f == 60 * 4: # the battery has sunk and settled
		var battery := _lighthouse_battery()
		var g: float = terrain.height_at(battery.global_position.x, battery.global_position.z)
		check(battery.global_position.y < -2.0 and battery.global_position.y > g - 0.3,
			"the battery is on the sea floor by the rock (y %.1f, ground %.1f)" % [battery.global_position.y, g])
		check(not task.done and not lamp.lit, "...so the lamp is still out")
		var z: Transform3D = task._zone
		battery.global_transform = Transform3D(z.basis, z * Vector3(0, 1.0, 0))
		battery.linear_velocity = Vector3.ZERO
		battery.sleeping = false
	if f == 60 * 7:
		check(task.done, "the battery at the top of the rock: the lighthouse task is done")
		check(task._flag.position.y > task._flag_top - 0.2, "...its flag went up (%.1f of %.1f m)" % [task._flag.position.y, task._flag_top])
		check(lamp.lit and lamp.get_child(0).visible, "...and the lamp is lit")
		check(root.get_node("Game").world_state.tasks.get("lighthouse_lamp", false), "Game.world_state remembers it")
		return true
	return false


func _lighthouse_battery() -> RigidBody3D:
	var best: RigidBody3D = null
	for b: RigidBody3D in _props_of("big_battery"):
		var at := Vector2(b.global_position.x, b.global_position.z)
		if best == null or at.distance_to(LIGHTHOUSE_BATTERY) < Vector2(best.global_position.x, best.global_position.z).distance_to(LIGHTHOUSE_BATTERY):
			best = b
	return best


## Fleet: a real garage trip and back, then Tab between the two vehicles. True when done.
func _fleet_step() -> bool:
	var game := root.get_node("Game")
	const TRIP := 60 * 3 # frames before going to the garage
	const BACK := TRIP + 30 # ...and coming back
	if frame == 1:
		current_scene = main # (a real game's map is the current scene)
	if frame == 60: # a hay bale in the Grabber's jaws, and grab it
		var v: Vehicle = main.vehicle
		var bale: RigidBody3D = preload("res://world/prop_kit.gd").spawn("hay_bale")
		main.add_child(bale)
		bale.global_position = v.to_global(v.accessories.grabbers[0].pos + Vector3(0, 0, -1.0))
		marks.bale = bale
	if frame == 66: # (once the jaws can see it)
		main.vehicle.press_button(1)
	if frame == TRIP - 1:
		var g: Dictionary = main.vehicle.accessories.grabbers[0]
		check(is_instance_valid(g.grip_joint) and g.grip_target == marks.bale, "the first vehicle holds a hay bale")
		marks.bale_offset = main.vehicle.to_local(marks.bale.global_position)
	if frame == TRIP:
		marks.first = main.vehicle
		marks.first_at = main.vehicle.global_position
		marks.props = {}
		for p: Node3D in main.get_tree().get_nodes_in_group("prop"):
			marks.props[p] = p.global_position
		game.go_to_garage()
	if frame == TRIP + 20:
		check(not main.is_inside_tree(), "in the garage, the island is out of the tree")
		check(game.kept_world == main, "...kept, not freed")
		check(current_scene != null and current_scene.scene_file_path == game.GARAGE_SCENE, "...and the garage is up")
		game.test_drive(PartCatalog.load_blueprint(FLEET_SECOND), game.ISLAND_SCENE)
	if frame == TRIP + 21:
		check(main.is_inside_tree() and current_scene == main, "Start: back on the same island")
		check(game.kept_world == null, "...no longer kept aside")
		check(main.fleet.size() == 2, "two vehicles in the world (%d)" % main.fleet.size())
		var first: Vehicle = marks.first
		var second: Vehicle = main.vehicle
		check(second != first and second.blueprint_name == PartCatalog.load_blueprint(FLEET_SECOND).name, "driving the new build (%s)" % second.blueprint_name)
		check(first.global_position.distance_to(marks.first_at) < 0.5, "the first vehicle is where it was left")
		var gap := second.global_position.distance_to(first.global_position)
		var from_start := second.global_position.distance_to(main.spawn.global_position)
		check(gap > 4.0 and from_start < 20.0, "the new one is parked beside the start, clear of the first (%.1f m apart, %.1f m from the start)" % [gap, from_start])
		var moved := []
		for p: Node3D in marks.props:
			if p.global_position.distance_to(marks.props[p]) > 0.1:
				moved.append(p.name)
		check(moved.is_empty(), "every prop is where it was (%d props; moved: %s)" % [marks.props.size(), moved])
		check(first.brake and first.throttle == 0.0, "the parked one has its brakes on")
		var g: Dictionary = first.accessories.grabbers[0]
		check(is_instance_valid(g.grip_joint) and g.grip_target == marks.bale, "...and still holds the hay bale")
		main.switch_vehicle()
		check(main.vehicle == first and main.camera.target == first, "Tab: driving the first one again")
		main.switch_vehicle()
		check(main.vehicle == second, "Tab again: back to the new one")
		marks.first_at = first.global_position
	if frame == BACK + 60 * 3:
		var first: Vehicle = marks.first
		check(first.global_position.distance_to(marks.first_at) < 0.5, "the parked one stayed put (%.2f m)" % first.global_position.distance_to(marks.first_at))
		var held := first.to_local(marks.bale.global_position).distance_to(marks.bale_offset)
		check(held < 0.3, "...with the bale still in its jaws (%.2f m off)" % held)
		return _finish()
	return false


func _container(cname: String) -> RigidBody3D:
	for c in main.get_tree().get_nodes_in_group("container"):
		if c.name == cname:
			return c
	return null


## Haul: tap 2 to shoot the hook back into the bottom container, then drive away
## and drag the whole stack. True when done.
func _haul_step(v: Vehicle) -> bool:
	var f := frame - 2
	var c := _container(HAUL_STACK)
	var w: Dictionary = v.winches[0]
	_hold("accessory_2", f >= 60 and f < 64)
	if f == 110:
		check(w.state == "latched" and w.target == c, "a tap shot the hook back and it caught the bottom container (%s)" % (w.target.name if w.target else w.state))
		marks.from = c.global_position
		marks.v_from = v.global_position
		marks.on_top = c.global_position.y
	if f > 110:
		# Straight on, the way it started.
		var ahead: Vector3 = v.global_position + marks.along * 30.0
		_drive_at(v, Vector2(ahead.x, ahead.z), 20.0)
		marks.most_tension = maxf(marks.get("most_tension", 0.0), w.tension)
		if f > 110 + 120:
			marks.slowest = minf(marks.get("slowest", INF), v.speed_kmh())
	if f == 110 + int(HAUL_TIME * 60):
		_hold("accelerate", false)
		var came: float = c.global_position.distance_to(marks.from)
		var heading := rad_to_deg(Vector2(marks.along.x, marks.along.z).angle_to(Vector2(-v.global_basis.z.x, -v.global_basis.z.z)))
		var riders := 0
		for n in ["Container1", "Container2"]:
			var r := _container(n)
			if r.global_position.distance_to(c.global_position) < 4.0 and r.global_position.y > c.global_position.y + 1.5:
				riders += 1
		print("hauled the stack %.1f m in %.0f s (tractor %.0f kg, rope up to %.0f N, slowest %.1f km/h after the start, %d still riding on top, heading off by %.0f deg)" % [
			came, HAUL_TIME, v.mass, marks.most_tension, marks.slowest, riders, heading])
		check(came >= HAUL_DISTANCE, "dragged the bottom container at least %.0f m (%.1f m)" % [HAUL_DISTANCE, came])
		check(marks.slowest > 10.0, "never bogged down: kept above 10 km/h once moving (%.1f km/h)" % marks.slowest)
		check(min_upright > 0.9, "stayed level, no tipping back (min upright %.2f)" % min_upright)
		check(absf(heading) < 20.0, "pulled straight: heading within 20 deg (%.0f deg)" % heading)
		return true
	return false


## River: hook the container, then drive the route; done when it floats in the river.
func _river_step(v: Vehicle) -> bool:
	var f := frame - 2
	var c := _container(RIVER_BOX)
	var w: Dictionary = v.winches[0]
	_hold("accessory_2", f >= 60 and f < 64)
	if f == 110:
		check(w.state == "latched" and w.target == c, "a tap shot the hook back and it caught the container (%s)" % (w.target.name if w.target else w.state))
	if f <= 110:
		return false
	var at := Vector2(v.global_position.x, v.global_position.z)
	if at.distance_to(RIVER_ROUTE[waypoint - 1]) < 8.0 and waypoint < RIVER_ROUTE.size():
		print("        waypoint %d at %.1f s, %.1f m up" % [waypoint, frame / 60.0, v.global_position.y])
		waypoint += 1
	_drive_at(v, RIVER_ROUTE[waypoint - 1], 18.0)
	marks.highest = maxf(marks.get("highest", -INF), c.global_position.y)
	var depth := -INF
	for water in main.get_tree().get_nodes_in_group("water"):
		if water.name != "Sea":
			depth = maxf(depth, water.depth_at(c.global_position + Vector3(0, -1.3, 0)))
	if depth > 0.6 and absf(c.linear_velocity.y) < 0.5:
		marks.floated = marks.get("floated", 0) + 1
	var t := f / 60.0
	if marks.get("floated", 0) >= 60 or t > RIVER_TIME:
		_hold("accelerate", false)
		print("container at %s, its bottom %.1f m under the river; it went up to %.1f m; %.0f s" % [c.global_position, depth, marks.highest, t])
		check(marks.highest > 14.0, "hauled the container up the ramp over the rim (%.1f m up)" % marks.highest)
		check(marks.get("floated", 0) >= 60, "...and down into the river, where it floats (within %.0f s)" % RIVER_TIME)
		check(min_upright > 0.6, "the tractor stayed upright (min %.2f)" % min_upright)
		return true
	return false


## Charge: find the stations, park on the Garage one, reverse off, then drive
## across it without stopping. True when done.
func _charge_step(v: Vehicle) -> bool:
	var f := frame - phase_at
	var cap := v.charge_capacity
	match phase:
		"":
			var found := main.get_tree().get_nodes_in_group("charger")
			check(found.size() == CHARGERS.size(), "the island has %d charging mats (%d)" % [CHARGERS.size(), found.size()])
			for id: String in CHARGERS:
				var ch: Node = main.get_node_or_null("Town/Charger_" + id)
				if ch == null:
					check(false, "there's a charging mat at the %s" % id)
					continue
				var pad: Transform3D = ch.pad_transform()
				var g: float = terrain.height_at(pad.origin.x, pad.origin.z)
				check(absf(pad.origin.y - g) < 0.4, "the %s charger's pad sits on the ground (pad %.2f, ground %.2f)" % [id, pad.origin.y, g])
			charger = main.get_node("Town/Charger_garage")
			var pad: Transform3D = charger.pad_transform()
			_place(v, pad.origin, pad.basis.z)
			v.charge = cap * 0.03
			print("        parked on the Garage pad: %.0f of %.0f charge, filling at %.0f/s" % [v.charge, cap, charger.rate])
			phase = "park"
			phase_at = frame
		"park":
			# Time to fill it from empty, plus a second or two to settle after the drop.
			var allowed: float = cap * 0.9 / charger.rate + 2.5
			if f == 30:
				check(charger.parked and charger.charging, "standing on the pad, it's charging")
			if v.charge >= cap * 0.9 or f > allowed * 60:
				check(v.charge >= cap * 0.9, "parked, the battery filled to 90%% within %.1f s (%.0f of %.0f after %.1f s)" % [allowed, v.charge, cap, f / 60.0])
				phase = "full"
				phase_at = frame
		"full":
			if f == 90:
				check(is_equal_approx(v.charge, cap) and charger.parked and not charger.charging, "...then it's full and stops (%.1f of %.0f)" % [v.charge, cap])
				check(charger.fraction > 0.99, "...and the battery picture shows full (%.2f)" % charger.fraction)
				v.charge = cap * 0.3
				Input.action_press("reverse")
				phase = "off"
				phase_at = frame
		"off":
			if f == 60 * 3:
				Input.action_release("reverse")
			if f == 60 * 4:
				marks.off_charge = v.charge
				check(not charger.on_pad(v.global_position), "reversing took it off the pad (%.1f m from the middle)" % v.global_position.distance_to(charger.pad_transform().origin))
				check(not charger.charging, "...and it stopped charging")
			if f == 60 * 6:
				check(v.charge <= marks.off_charge + 0.01, "...and the battery doesn't fill up off the pad (%.1f -> %.1f)" % [marks.off_charge, v.charge])
				# Now a run-up from the side, straight across the pad without stopping.
				var pad: Transform3D = charger.pad_transform()
				var hw: float = charger.pad_half().x
				_place(v, pad * Vector3(-hw - 25.0, 0, 0), pad.basis.x)
				v.linear_velocity = Vector3.ZERO
				v.charge = cap * 0.3
				marks.through_start = v.charge
				marks.charged = false
				marks.crossed = false
				Input.action_press("accelerate")
				phase = "through"
				phase_at = frame
		"through":
			var local: Vector3 = charger.pad_transform().affine_inverse() * v.global_position
			if charger.on_pad(v.global_position):
				marks.crossed = true
				marks.speed = maxf(marks.get("speed", 0.0), v.linear_velocity.length())
			marks.charged = marks.charged or charger.charging
			if local.x > charger.pad_half().x + 5.0 or f > 60 * 12:
				Input.action_release("accelerate")
				check(marks.crossed, "drove across the pad (at up to %.1f m/s)" % marks.get("speed", 0.0))
				check(not marks.charged, "...without stopping, so it didn't charge")
				check(v.charge <= marks.through_start + cap * 0.01, "...and the battery didn't fill (%.1f -> %.1f)" % [marks.through_start, v.charge])
				return true
	return false


## Race: aim a little past the next gate, along the track, so the car goes
## through it rather than at a post.
func _race_target() -> Vector2:
	var g: Transform3D = task.next_gate()
	var p := g * Vector3(0, 0, -4.0)
	return Vector2(p.x, p.z)


## Ball: drive round to the far side of the ball from the goal, then push it in.
func _ball_autopilot(v: Vehicle, ball: Node3D, goal: Vector3) -> void:
	var b := Vector2(ball.global_position.x, ball.global_position.z)
	var gl := Vector2(goal.x, goal.z)
	var at := Vector2(v.global_position.x, v.global_position.z)
	var push := (gl - b).normalized()
	var behind := b - push * 4.0
	# Lined up behind the ball? Push through it towards the goal. Otherwise go round.
	var lined := (b - at).normalized().dot(push) > 0.9 and at.distance_to(b) < 12.0
	if lined:
		_drive_at(v, b + push * 3.0, 18.0)
	else:
		var side := Vector2(-push.y, push.x)
		var detour := behind if (at - b).dot(push) < -2.0 else b - push * 6.0 + side * signf((at - b).dot(side) + 0.01) * 6.0
		_drive_at(v, detour, 15.0)


## Fishing at the Harbor: the sunken chest nearest FISH_CHEST.
func _fish_chest() -> RigidBody3D:
	var chests := _props_of("chest")
	chests.sort_custom(func(a, b): return Vector2(a.global_position.x, a.global_position.z).distance_to(FISH_CHEST) < Vector2(b.global_position.x, b.global_position.z).distance_to(FISH_CHEST))
	return chests[0]


## Fishing: lower the claw onto the chest, reel it up out of the sea, back off
## the edge, drive round the crane's tower to the pen and drop it in.
func _fish_step(v: Vehicle) -> bool:
	var w: Dictionary = v.winches[0]
	var chest := _fish_chest() if phase in ["settle", "lower"] else marks.chest as RigidBody3D
	var since := frame - phase_at
	var t := frame / 60.0
	var at := Vector2(v.global_position.x, v.global_position.z)
	var hanging := Vector2(chest.global_position.x, chest.global_position.z)
	var pen := Vector2(task._zone.origin.x, task._zone.origin.z)
	match phase:
		"settle":
			if since == 60:
				check(_props_of("chest").size() == 3, "three treasure chests in the Harbor (got %d)" % _props_of("chest").size())
				check(chest.global_position.y < -2.0, "the chests sank to the bottom (y %.1f)" % chest.global_position.y)
				check(v.wheels.all(func(wh): return wh.grounded), "the Claw Truck parks on the dock's edge with every wheel down")
				check(task.count == 0 and not task.done, "the task starts with no chests in the pen")
				marks.chest = chest
				phase = "lower"
				phase_at = frame
		"lower":
			_hold("accessory_1", since < 4) # tap: the claw goes down
			if w.state == "latched":
				check(w.target == chest, "the claw went down %.1f m and grabbed the chest" % (v.to_global(w.anchor).y - chest.global_position.y))
				phase = "lift"
				phase_at = frame
			elif since > 60 * 10:
				check(false, "the claw grabbed the chest within 10 s (claw at %s, chest at %s)" % [w.hook.global_position, chest.global_position])
				return true
		"lift":
			_hold("accessory_1", since > 2) # hold: reel it up
			if w.length <= 0.6 + w.claw_gap + 0.05 or since > 60 * 12: # reeled all the way up (Accessories.ROPE_MIN)
				_hold("accessory_1", false)
				var bottom := chest.global_position.y - 0.45
				check(bottom > DOCK_TOP + 0.3, "holding 1 lifted it out of the sea, above the dock (bottom at %.1f m)" % bottom)
				phase = "back"
				phase_at = frame
		"back":
			# Reverse straight back off the edge and right off the back of the dock,
			# over its little step, so there's room to turn round the crane.
			_hold("reverse", true)
			if v.global_position.z < 66.0 and w.state == "latched":
				marks.off_dock = true # the dock's back edge (and its step) is at z 68
			if v.global_position.z < FISH_BACK_TO or since > 60 * 12:
				_hold("reverse", false)
				waypoint = 0
				phase = "drive"
				phase_at = frame
		"drive":
			var target: Vector2 = FISH_ROUTE[waypoint] if waypoint < FISH_ROUTE.size() else pen
			if waypoint < FISH_ROUTE.size() and at.distance_to(target) < 5.0:
				waypoint += 1
			_drive_at(v, target, 7.0)
			if hanging.distance_to(pen) < 1.5 or (waypoint >= FISH_ROUTE.size() and since > 60 * 5 and hanging.distance_to(pen) < 2.5 and (at - pen).dot(hanging - pen) < 0.0):
				for a in ["accelerate", "steer_left", "steer_right"]:
					_hold(a, false)
				phase = "stop"
				phase_at = frame
			elif t > FISH_TIME:
				check(false, "carried the chest to the pen within %.0f s (it's %.1f m away)" % [FISH_TIME, hanging.distance_to(pen)])
				return true
		"stop":
			_hold("brake", true)
			if since > 90: # let it stop swinging
				phase = "drop"
				phase_at = frame
		"drop":
			_hold("accessory_1", since < 4) # tap: open the claw
			if since == 150:
				_hold("brake", false)
				check(marks.get("off_dock", false), "backed off the back of the dock, over its step, with the chest on the claw")
				check(v.global_position.z > 68.5, "...and drove back up onto the dock with it, round the crane (z %.1f)" % v.global_position.z)
				check(w.state == "out", "a tap opened the claw and let the chest go")
				check(task.count == 1, "the chest landed in the pen: the bubble counts 1 of 3 (count %d, chest %.1f m from the middle)" % [task.count, Vector2(chest.global_position.x, chest.global_position.z).distance_to(pen)])
				check(min_upright > 0.8, "the truck stayed upright all the way (min upright %.2f)" % min_upright)
				print("fished, carried and dropped the chest in %.1f s" % t)
				# The other two, straight into the pen: three chests finish the task.
				var n := 0
				for c: RigidBody3D in _props_of("chest"):
					if c != chest:
						n += 1
						c.global_position = task._zone.origin + Vector3(n * 2.2 - 3.3, 1.0, 1.5)
						c.linear_velocity = Vector3.ZERO
			if since == 330:
				check(task.done, "three chests in the pen: the Harbor task is done")
				var game := root.get_node("Game")
				check(game.world_state.get("tasks", {}).get("harbor_fish", false), "Game.world_state remembers it")
				return true
	return false


## Steer towards `target`, at up to `top` km/h.
func _drive_at(v: Vehicle, target: Vector2, top: float) -> void:
	var at := Vector2(v.global_position.x, v.global_position.z)
	var fwd := -v.global_basis.z
	var want := (target - at).normalized()
	var err := rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(want)) * -1.0 # + = to the left
	_hold("steer_left", err > 4.0)
	_hold("steer_right", err < -4.0)
	var slow := absf(err) > 50.0
	var too_fast := v.speed_kmh() > (top * 0.5 if slow else top)
	_hold("accelerate", not too_fast)
	_hold("brake", too_fast and v.speed_kmh() > top * 0.5 + 8.0)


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
