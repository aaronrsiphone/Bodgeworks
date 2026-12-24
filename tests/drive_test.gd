extends SceneTree
## Headless smoke test: loads the test map, holds the throttle, prints what happens,
## then checks the scenario's expectations. Exits 1 if any of them fail.
## Run:  godot --headless --path . --script res://tests/drive_test.gd
##   or: godot --headless --path . --script res://tests/drive_test.gd -- amphibian pond

const SCENARIOS := ["arrows", "reverse", "move", "straight", "turn", "pond", "ramp", "push", "pyramid", "swim", "power", "airprop", "battery", "jump", "fly", "hop", "kick", "hover", "drone", "hold", "tail", "lift", "tailbutton", "middle", "winch", "grapple", "launch", "dive", "tip", "detach", "bank", "climb", "steady", "flip", "grab", "step", "drag", "claw", "bike", "wheelie", "nudge", "side"]
# "power": swims the 2-propeller Amphibian, then a 6-propeller copy with the same ONE
# engine, down the pond. The power budget means 6 propellers mustn't be much faster.
const POWER_BLUEPRINTS := ["res://data/blueprints/amphibian.json", "res://tests/blueprints/six_propellers.json"]
const POWER_SWAP_FRAME := 300 # each one swims for 5 s
# "bike" (motorbike): tipped 10 degrees, catches itself and stands still for 2 s; then drives and turns left,
# leaning INTO the turn (the rider, ForceModel._balance) without falling; a second
# bike with the rider switched off, tipped the same, keeps tipping until its block hits the ground.
# "airprop": on dry land, a wheel-less sled with an air propeller must slide along,
# and the same sled with a water propeller must not move (it only pushes in water).
const AIRPROP_BLUEPRINTS := ["res://tests/blueprints/air_sled.json", "res://tests/blueprints/water_sled.json"]
const VEHICLES := ["buggy", "amphibian", "forklift", "buggy_battery", "winged_buggy", "plane", "hopper", "drone", "drone_wd", "button_sled", "plate_deck", "submarine", "helicopter", "tail_rotor_buggy", "tail_rotor_wired", "middle_prop_buggy", "crane", "grapple_buggy", "tipper", "tractor", "grabber_buggy", "farm_tractor", "dumper", "big_wheel_buggy", "mixed_wheel_buggy", "claw_truck", "motorbike", "monster_truck"]
const BLUEPRINTS := {
	"motorbike": "res://data/blueprints/motorbike.json",
	"farm_tractor": "res://data/blueprints/tractor.json",
	"monster_truck": "res://tests/blueprints/monster_truck.json", # the Dumper without its bed, with 7 motors: very strong and tippy
	"dumper": "res://data/blueprints/dumper.json",
	"big_wheel_buggy": "res://tests/blueprints/big_wheel_buggy.json",
	"mixed_wheel_buggy": "res://tests/blueprints/mixed_wheel_buggy.json",
	"grabber_buggy": "res://tests/blueprints/grabber_buggy.json",
	"amphibian": "res://data/blueprints/amphibian.json",
	"forklift": "res://tests/blueprints/forklift.json",
	"winged_buggy": "res://tests/blueprints/winged_buggy.json",
	"plane": "res://data/blueprints/plane.json",
	"buggy_battery": "res://tests/blueprints/buggy_battery.json",
	"hopper": "res://data/blueprints/hopper.json",
	"drone": "res://data/blueprints/drone.json", # rotors wired to button 1
	"drone_wd": "res://tests/blueprints/drone_wd.json", # rotors not wired: W lifts
	"button_sled": "res://tests/blueprints/button_sled.json",
	"plate_deck": "res://tests/blueprints/plate_deck.json", # seat, motor and a block sitting on plates
	"submarine": "res://data/blueprints/submarine.json", # one big hull part (seat inside) + a Ducted Screw on its tail mount
	"helicopter": "res://data/blueprints/helicopter.json", # cabin + one Main Rotor on its roof mount + a tail rotor
	"tail_rotor_buggy": "res://tests/blueprints/tail_rotor_buggy.json", # buggy + tail boom + sideways propeller
	"tail_rotor_wired": "res://tests/blueprints/tail_rotor_wired.json", # ...with that propeller on button 1
	"middle_prop_buggy": "res://tests/blueprints/middle_prop_buggy.json", # buggy + sideways propeller over its middle
	"crane": "res://data/blueprints/crane.json", # buggy with a winch on an arm, button 1
	"grapple_buggy": "res://data/blueprints/grapple_buggy.json", # buggy with a grappling hook, button 1
	"claw_truck": "res://data/blueprints/claw_truck.json", # truck with a Claw Winch on a long arm, button 1
	"tipper": "res://data/blueprints/tipper.json", # buggy with a hinged tray on two hinges, button 1
	"tractor": "res://tests/blueprints/tractor.json", # buggy towing a trailer on a detacher, button 1
}
const FRAMES := 600
# Scenarios that need longer than FRAMES (a plane has to take off first).
const LONG_FRAMES := {"bank": 1200, "climb": 1200, "steady": 900, "nudge": 720}
# "nudge": full throttle, then steer a little to the left (NUDGE_STEER) for a second
# from NUDGE_FROM, then straight on. It mustn't keep leaning and roll over.
const NUDGE_FROM := 420
const NUDGE_STEER := 0.3
# "bank" (plane): A held from BANK_PHASES[0] to [1], measured from [2]; let go and
# check the wings are level by the end.
const BANK_PHASES := [600, 840, 660]
# "climb" (plane): down arrow (nose up) [0]-[1], hold height [1]-[2], up arrow (nose down) [3]-[4].
const CLIMB_PHASES := [600, 720, 900, 960, 1080]
# "steady" (helicopter): climb, hold A in a hover [0]-[1] (tail push measured from
# [2]), fly forwards from [1], and also hold A from [3] (skid measured from [4]).
const STEADY_PHASES := [210, 450, 330, 630, 690]
const JUMP_FRAMES := 1500 # the jump scenario can do two jumps, then stops early
const RAMP_TOP_Z := -42.0 # past here on the jump ramp, losing the ground means we jumped

var main: Node
var frame := 0
var scenario := "straight"
var crate: RigidBody3D
var min_upright := 1.0
var vehicle_arg := "buggy"
var start_pos := Vector3.ZERO
var last_heading := 0.0
var turned := 0.0 # signed degrees turned since the start, + = left
var crate_worst_ahead := -INF # from 2 s on, how far ahead the crate got at most (m)
var crate_closest_ahead := INF # ...and how close (negative = behind the vehicle)
var crate_worst_side := 0.0 # ...and how far off to the side
var failures := 0
var speed_samples: Array[Vector2] = [] # (time s, forward distance m), for straight's cruise speed
var power_top_kmh := [0.0, 0.0] # top swim speed of each "power" blueprint
var sled_moved := [0.0, 0.0] # how far each "airprop" sled got (m)
const BATTERY_RESERVE := 2.0 # "battery" scenario: a tiny seat battery, so a buggy without Battery parts goes flat fast
var charge_start := 0.0
var flat_at := -1.0 # seconds when the battery went flat (-1 = never)
var top_speed_seen := 0.0
var max_height := -INF
# Jump scenario: a vehicle with wings first watches a plain buggy jump, to compare.
var jump_runs: Array[Dictionary] = [] # {name, distance, height} per finished jump
var jump_start := 0 # frame this jump's run-up started
var takeoff := Vector3.INF # where the wheels left the ramp
var airborne := 0 # frames in the air so far
var jump_top := -INF
var hop_start_y := 0.0 # hop: height just before the spring fires
var hop_peak := 0.0 # ...and how much higher it got
var hop_airborne := false # ...did all four wheels leave the ground at once?
var crate_start := Vector3.ZERO # kick: where the crate was before the kick
# tail: how far it turned (degrees, + = left) in each phase: steer left, steer right, throttle only
var tail_turn := [0.0, 0.0, 0.0]
const TAIL_PHASES := [[30, 180], [240, 390], [450, 600]] # a second's gap between, to stop spinning
# lift: W until frame 210, then hover; the hover is measured from 270 to 420; A from 420 on.
const LIFT_PHASES := [210, 270, 420, 510] # ...and D from 510 on
# "move": climb with W, then hold the up arrow (fly forwards), then the right arrow,
# then let go. Frames where each starts: forwards, right, let go.
const MOVE_PHASES := [210, 360, 480]
var lift_hover_from := Vector3.ZERO
var lift_hover_to := Vector3.ZERO
var lift_heading := 0.0
var lift_left := 0.0 # degrees turned while A was held
var middle_push := 0.0 # middle: the hardest the middle propeller pushed while steering (N)
var lowest := INF # swim: the lowest the vehicle got (did it sink?)
var swum := 0.0 # swim: how far it went along its path (m), circles and all
var _last_flat := Vector2.INF
# hover / drone / hold: heights and distances at key moments.
var marks := {}
var driving_frames := 0 # frames with the throttle down and a wheel on the ground (in the air burns nothing)
# tip: the tray's swing (degrees) and the vehicle's body count
var tip_max := -360.0
var tip_at_end := 0.0
# detach: what the trailer did after the detacher let go
var detached := {} # marks: bodies before/after, where the trailer and the vehicle were


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		vehicle_arg = args[0]
	if args.size() > 1:
		scenario = args[1]
	# A blueprint path works too (handy for trying out a new design): res://... or user://...
	var is_path := vehicle_arg.ends_with(".json")
	if (vehicle_arg not in VEHICLES and not is_path) or scenario not in SCENARIOS:
		printerr("FAIL unknown vehicle or scenario: %s %s (vehicles: %s, scenarios: %s)" % [vehicle_arg, scenario, VEHICLES, SCENARIOS])
		quit(1)
		return
	main = load("res://world/test_map.tscn").instantiate()
	if BLUEPRINTS.has(vehicle_arg) or is_path:
		# The test map spawns the first one. The buggy comes second, for comparing jumps.
		main.blueprints.assign([BLUEPRINTS.get(vehicle_arg, vehicle_arg), "res://data/blueprints/buggy.json"])
	root.add_child(main)
	print("physics engine: ", ProjectSettings.get_setting("physics/3d/physics_engine"))


func _physics_process(_delta: float) -> bool:
	if main == null:
		return true
	frame += 1
	var v: Vehicle = main.vehicle
	if v == null:
		check(false, "the test map spawned a vehicle")
		return _finish()
	if scenario == "power" and (frame == 2 or frame == POWER_SWAP_FRAME):
		v = _swap_vehicle(v, POWER_BLUEPRINTS[0 if frame == 2 else 1], Vector3(40, 0, 8))
	if scenario == "airprop" and (frame == 2 or frame == POWER_SWAP_FRAME):
		if frame == POWER_SWAP_FRAME:
			sled_moved[0] = _flat_distance(v)
		# Open flat grass east of the start, heading north.
		v = _swap_vehicle(v, AIRPROP_BLUEPRINTS[0 if frame == 2 else 1], Vector3(80, 1, 60))
	if frame == 2:
		print("vehicle: %s  mass %.0f kg  COM %s  inertia %s" % [v.blueprint_name, v.mass, v.center_of_mass, v.inertia])
		if scenario == "pond":
			# Drop it straight into the deep end of the pond.
			v.global_position = Vector3(45, 0, -10)
		if scenario == "push":
			# Open ground, heading west (-x), with a heavy crate right in front.
			v.global_transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(90, 1, 90))
			crate = load("res://world/crate.tscn").instantiate()
			crate.mass = 40.0
			crate.position = Vector3(84, 0.5, 90)
			main.add_child(crate)
		if scenario == "launch":
			# No teleport: the test map itself has to start a boat in the water.
			var at := v.global_position
			marks.start_wet = at.x > 26.0 and at.x < 54.0 and at.z > -29.0 and at.z < 9.0 # the pond is x 25..55, z -30..10
			marks.started_at_pond = v.global_position.distance_to(main.pond_spawn.global_position) < 0.5
		if scenario == "dive":
			v.global_position = Vector3(40, 0, 2) # open water, clear of the boat ramps
		if scenario == "swim" or scenario == "reverse":
			# Middle of the pond, facing north along its length.
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(40, 0, 5))
		if scenario == "kick":
			# Open ground, heading west (-x), a crate just in front of the front spring.
			v.global_transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(90, 1, 90))
			crate = load("res://world/crate.tscn").instantiate()
			crate.mass = 40.0
			crate.position = Vector3(86.8, 0.5, 90)
			main.add_child(crate)
		if scenario == "pyramid":
			v.global_position = Vector3(0, 1, -60)
		if scenario == "ramp":
			# Line up on the boat ramp facing into the pond (+x).
			v.global_transform = Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(15, 1, -10))
		if scenario == "battery" and not v.has_batteries:
			# Shrink the seat's reserve can, so it runs out after BATTERY_RESERVE s of full throttle.
			v.charge_capacity = BATTERY_RESERVE
			v.charge = BATTERY_RESERVE
		charge_start = v.charge
		if scenario == "straight" and vehicle_arg in ["farm_tractor", "dumper"]:
			# Place before entering the tree so a dumper's swinging tray comes
			# along too. Teleporting only the chassis would stretch its hinges.
			v = _swap_vehicle(v, BLUEPRINTS[vehicle_arg], Vector3(90, 3, 90))
		if scenario == "step":
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(90, 3, 90))
			# A square curb, not a ramp. Long enough that it must climb both axles.
			var step := StaticBody3D.new()
			step.collision_layer = 1
			var collision := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(14, 0.65, 24)
			collision.shape = box
			step.add_child(collision)
			step.position = Vector3(90, 0.325, 66)
			main.add_child(step)
		if scenario == "grab":
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(90, 1, 90))
			crate = preload("res://world/crate.tscn").instantiate()
			crate.mass = 40.0
			main.add_child(crate)
			crate.global_position = Vector3(90, 0.5, 87.9)
		if scenario == "winch":
			# Open flat grass, heading north, with a crate right under the winch's hook.
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(90, 1, 90))
			var anchor := v.to_global(v.winches[0].anchor)
			crate = load("res://world/crate.tscn").instantiate()
			crate.mass = 40.0
			crate.position = Vector3(anchor.x, 0.5, anchor.z)
			main.add_child(crate)
		if scenario == "claw":
			# Open flat grass, heading north, with a loose shipping container (400 kg,
			# like the island's) under the claw, crossways, with the claw over one end,
			# 1.8 m from its middle. A hook would catch it there and it would hang
			# tipped up; the claw holds it by its middle, so it hangs level.
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(90, 1, 90))
			var anchor := v.to_global(v.winches[0].anchor)
			crate = preload("res://world/loose_prop.gd").new()
			crate.setup(Vector3(6.0, 2.6, 2.4), 400.0, 1500.0, 0.6, MeshInstance3D.new())
			crate.start_asleep = false
			crate.position = Vector3(anchor.x - 1.8, 1.3, anchor.z)
			main.add_child(crate)
		if scenario == "grapple":
			# Open flat grass, heading north: the hook lands on the grass ahead.
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(90, 1, 90))
		if scenario == "drag":
			# Open flat grass, heading north, with a loose shipping container (400 kg, like
			# the island's) 7 m behind the tail. The Farm Tractor's hook shoots backwards.
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(90, 1, 90))
			var box := Vector3(2.4, 2.6, 6.0)
			crate = preload("res://world/loose_prop.gd").new()
			crate.setup(box, 400.0, 1500.0, 0.6, MeshInstance3D.new())
			crate.start_asleep = false
			crate.position = Vector3(90, 1.3, 100.0)
			main.add_child(crate)
		if scenario in ["wheelie", "nudge"]:
			# The long flat lane east of the pond, heading north.
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(90, 1.5, 112))
		if scenario == "side":
			# Lying on its left side on flat grass.
			v.global_transform = Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(90, 3.5, 90))
		if scenario in ["hover", "drone", "hold"]:
			# Open flat grass, heading north.
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(90, 1, 90))
		if scenario in ["fly", "bank", "climb"]:
			# The long open runway along the east side of the map, heading north.
			v.global_transform = Transform3D(Basis.IDENTITY, Vector3(100, 1, 110))
		if scenario == "jump" and vehicle_arg != "buggy":
			main.spawn_vehicle(1) # the plain buggy jumps first
			v = main.vehicle
		start_pos = v.global_position
		last_heading = _heading(v)
	match scenario:
		"step":
			# A short, slow approach avoids launching either vehicle over the curb.
			_hold("accelerate", frame > 90 and v.speed_kmh() < 10.0)
			_hold("brake", v.speed_kmh() > 12.0)
		"grab":
			var g: Dictionary = v.accessories.grabbers[0]
			_hold("accelerate", frame > 90 and frame < 210)
			_hold("reverse", frame > 300 and frame < 390)
			_hold("brake", (frame >= 210 and frame < 300) or frame >= 390)
			if frame == 60:
				marks.grab_from = crate.global_position
				v.press_button(1)
			if frame == 85:
				marks.grabbed = is_instance_valid(g.grip_joint) and g.grip_target == crate
				marks.grab_offset = v.to_local(crate.global_position)
			if frame > 90 and frame < 210:
				marks.grab_error = maxf(marks.get("grab_error", 0.0), v.to_local(crate.global_position).distance_to(marks.grab_offset))
			if frame == 270:
				marks.carried = crate.global_position.distance_to(marks.grab_from)
				v.press_button(1)
			if frame == 290:
				marks.released = not is_instance_valid(g.grip_joint)
				marks.drop_at = crate.global_position
			if frame == 420:
				marks.drop_drift = crate.global_position.distance_to(marks.drop_at)
				marks.left_behind = crate.global_position.distance_to(v.global_position)
				# Put a prop too wide for the jaws (2.6 m across, like a container's end)
				# between them. Weight doesn't matter, only whether it fits.
				var wide: RigidBody3D = _wide_bar()
				main.add_child(wide)
				wide.global_transform = Transform3D(g.body.global_basis * g.basis, g.body.to_global(g.pos + g.basis * Vector3(0, 0, -0.65)))
				marks.wide = wide
				crate.global_position += Vector3(0, 0, 8) # out of the way
			if frame == 422:
				v.press_button(1)
			if frame == 425:
				marks.heavy_free = not is_instance_valid(g.grip_joint)
				marks.slipped = g.slip_left > 0.0
			if frame == 465:
				marks.reopened = g.grip_close < 0.1
				marks.wide.free()
				# Grab a second load before testing the upright reset.
				crate.mass = 90.0
				crate.global_position = g.body.to_global(g.pos + g.basis * Vector3(0, 0, -0.65))
				crate.linear_velocity = Vector3.ZERO
			if frame == 467: v.press_button(1)
			if frame == 510:
				crate.global_position = g.body.to_global(g.pos + g.basis * Vector3(0, 0, -0.65))
				crate.linear_velocity = Vector3.ZERO
			if frame == 512: v.press_button(1)
			if frame == 525:
				marks.deleted_joint = g.grip_joint
				marks.delete_grabbed = is_instance_valid(g.grip_joint)
				crate.free()
				crate = null
			if frame == 530:
				marks.deleted_released = not is_instance_valid(marks.deleted_joint)
				crate = preload("res://world/prop_kit.gd").spawn("crate")
				main.add_child(crate)
				crate.global_position = g.body.to_global(g.pos + g.basis * Vector3(0, 0, -0.65))
			if frame == 532: v.press_button(1)
			if frame == 550:
				marks.exit_grabbed = is_instance_valid(g.grip_joint)
				marks.exit_joint = g.grip_joint
				# Removing the vehicle from the scene is shared by Tab, respawn,
				# and returning to the garage. Release must happen before removal ends.
				main.remove_child(v)
				marks.exit_released = not is_instance_valid(marks.exit_joint)
				main.add_child(v)
			if frame == 560:
				# A 120 kg hay bale (1.5 m across: it fits the jaws) on a 65 kg carrier:
				# both stay dynamic.
				var light := Vehicle.new()
				light.build({"name": "Light claw", "parts": [{"part": "seat", "pos": [0, 0, 0]}, {"part": "grabber", "pos": [0, 0, -1], "button": 1}]})
				main.add_child(light)
				light.global_position = Vector3(70, 2, 70)
				var load: RigidBody3D = preload("res://world/prop_kit.gd").spawn("hay_bale")
				main.add_child(load)
				load.global_position = light.to_global(light.accessories.grabbers[0].pos + Vector3(0, 0, -1.0))
				marks.light = light
				marks.load = load
				marks.light_offset = light.to_local(load.global_position)
				# A barrel stood up in another claw.
				var barrel_claw := Vehicle.new()
				barrel_claw.build({"name": "Barrel claw", "parts": [{"part": "seat", "pos": [0, 0, 0]}, {"part": "grabber", "pos": [0, 0, -1], "button": 1}]})
				main.add_child(barrel_claw)
				barrel_claw.global_position = Vector3(50, 2, 70)
				var barrel: RigidBody3D = preload("res://world/prop_kit.gd").spawn("barrel")
				main.add_child(barrel)
				barrel.global_position = barrel_claw.to_global(barrel_claw.accessories.grabbers[0].pos + Vector3(0, 0, -0.7))
				marks.barrel_claw = barrel_claw
				marks.barrel = barrel
				# A too-wide prop nearest the jaws and a crate just beside it: the claw
				# must skip the wide one and hold the crate.
				var mixed := Vehicle.new()
				mixed.build({"name": "Mixed claw", "parts": [{"part": "seat", "pos": [0, 0, 0]}, {"part": "grabber", "pos": [0, 0, -1], "button": 1}]})
				main.add_child(mixed)
				mixed.global_position = Vector3(90, 2, 90)
				var heavy: RigidBody3D = _wide_bar()
				main.add_child(heavy)
				heavy.global_position = mixed.to_global(mixed.accessories.grabbers[0].pos + Vector3(0, 0, -0.85))
				var small: RigidBody3D = preload("res://world/prop_kit.gd").spawn("crate")
				small.mass = 20.0
				main.add_child(small)
				small.global_position = heavy.global_position + mixed.global_basis.x * 0.93
				marks.mixed = mixed
				marks.small = small
			if frame == 562:
				marks.light.press_button(1)
				marks.mixed.press_button(1)
				marks.barrel_claw.press_button(1)
			if frame == 570:
				marks.mixed_grabbed = marks.mixed.accessories.grabbers[0].grip_target == marks.small
				marks.barrel_grabbed = marks.barrel_claw.accessories.grabbers[0].grip_target == marks.barrel
			if frame > 565:
				marks.light_error = maxf(marks.get("light_error", 0.0), marks.light.to_local(marks.load.global_position).distance_to(marks.light_offset))
			if frame == 480:
				marks.reset_grabbed = is_instance_valid(g.grip_joint)
				v.request_reset()
				marks.reset_released = not is_instance_valid(g.grip_joint)
		"straight":
			if frame > 60: Input.action_press("accelerate")
		"bike":
			if frame == 2: # the same bike with nobody balancing it, 8 m to the side
				var bare := Vehicle.new()
				bare.build(PartCatalog.load_blueprint(BLUEPRINTS.get(vehicle_arg, vehicle_arg)))
				main.add_child(bare)
				# Tipped 10 degrees, as a real bike always is a little: balanced exactly, it would stand.
				var tipped := Transform3D(v.global_basis * Basis(Vector3.BACK, deg_to_rad(10.0)), v.global_position + Vector3(8, 0, 0))
				bare.global_transform = tipped
				bare.forces.balances = false
				# The rider's bike gets the same nudge: it has to catch it.
				v.global_transform = Transform3D(v.global_basis * Basis(Vector3.BACK, deg_to_rad(10.0)), v.global_position)
				marks.bare = bare
			if frame == 30: # landed from the spawn
				marks.stand_from = v.global_position
			if frame == 120:
				marks.stand_moved = v.global_position.distance_to(marks.stand_from)
				marks.stand_upright = v.global_basis.y.y
			if frame > 120: Input.action_press("accelerate")
			if frame > 240: Input.action_press("steer_left")
			if frame > 360: # leaning: + = into the (left) turn
				var fwd := -v.global_basis.z
				fwd.y = 0.0
				var right := fwd.normalized().cross(Vector3.UP)
				var lean := -rad_to_deg(asin(clampf(v.global_basis.y.dot(right), -1.0, 1.0)))
				marks.lean_sum = marks.get("lean_sum", 0.0) + lean
				marks.lean_n = marks.get("lean_n", 0) + 1
		"turn":
			if frame > 60: Input.action_press("accelerate")
			if frame > 180: Input.action_press("steer_left")
		"pond":
			if frame > 180: Input.action_press("accelerate")
		"ramp":
			if frame > 30: Input.action_press("accelerate")
		"push":
			if frame > 30: Input.action_press("accelerate")
			# weave left and right while pushing
			var phase := (frame / 90) % 4
			if frame > 150 and phase == 1: Input.action_press("steer_left")
			else: Input.action_release("steer_left")
			if frame > 150 and phase == 3: Input.action_press("steer_right")
			else: Input.action_release("steer_right")
		"pyramid":
			if frame > 30: Input.action_press("accelerate")
		"swim":
			if frame > 30: Input.action_press("accelerate")
			if frame > 120: Input.action_press("steer_left")
		"launch":
			if frame > 30: Input.action_press("accelerate")
		"dive":
			# Float for 1 s, press 1 (flood), wait, press 1 again (blow) at frame 330.
			if frame == 60:
				marks.float_y = v.global_position.y
			if frame == 60 or frame == 330: Input.action_press("accessory_1")
			if frame == 64 or frame == 334: Input.action_release("accessory_1")
			if frame > 60 and frame < 330:
				marks.dive_y = minf(marks.get("dive_y", INF), v.global_position.y)
		"power":
			Input.action_press("accelerate")
			var which := 0 if frame < POWER_SWAP_FRAME else 1
			power_top_kmh[which] = maxf(power_top_kmh[which], v.speed_kmh())
		"airprop":
			if frame > 30: Input.action_press("accelerate")
		"battery":
			if frame > 60: Input.action_press("accelerate")
			if flat_at < 0.0 and v.charge <= 0.0:
				flat_at = frame / 60.0
			top_speed_seen = maxf(top_speed_seen, v.speed_kmh())
			if frame > 60 and v.wheels.any(func(w): return w.grounded):
				driving_frames += 1
		"fly":
			if frame > 30: Input.action_press("accelerate")
			if frame == FRAMES - 60:
				marks.fly_y = v.global_position.y
		"bank":
			# Plane: take off with W, then hold A for 4 s and let go.
			_hold("accelerate", frame > 30)
			_hold("steer_left", frame > BANK_PHASES[0] and frame <= BANK_PHASES[1])
			if frame == BANK_PHASES[0]:
				marks.bank_y = v.global_position.y
				marks.bank_heading = turned
				marks.bank_flying = v.flying
				marks.bank_slip = 0.0
				marks.bank_most = 0.0
				marks.bank_dy = 0.0
			if frame > BANK_PHASES[2] and frame <= BANK_PHASES[1]:
				var vel := v.linear_velocity
				var slip := rad_to_deg(atan2(vel.dot(v.global_basis.x), vel.dot(-v.global_basis.z)))
				marks.bank_slip = maxf(marks.bank_slip, absf(slip))
				marks.bank_most = maxf(marks.bank_most, rad_to_deg(asin(clampf(v.global_basis.x.y, -1.0, 1.0))))
				marks.bank_dy = maxf(marks.bank_dy, absf(v.global_position.y - marks.bank_y))
			if frame == BANK_PHASES[1]:
				marks.bank_turned = turned - marks.bank_heading
		"climb":
			# Plane: take off with W, then the down arrow (nose up), let go, the up arrow (nose down).
			_hold("accelerate", frame > 30)
			_hold("fly_back", frame > CLIMB_PHASES[0] and frame <= CLIMB_PHASES[1])
			_hold("fly_forward", frame > CLIMB_PHASES[3] and frame <= CLIMB_PHASES[4])
			for i in CLIMB_PHASES.size():
				if frame == CLIMB_PHASES[i]:
					marks["climb_y%d" % i] = v.global_position.y
			if frame == CLIMB_PHASES[0]:
				marks.climb_flying = v.flying
		"steady":
			# Helicopter: climb, turn on the spot, fly forwards, turn while flying forwards.
			_hold("accelerate", frame > 30 and frame <= 180)
			_hold("steer_left", (frame > STEADY_PHASES[0] and frame <= STEADY_PHASES[1]) or frame > STEADY_PHASES[3])
			_hold("fly_forward", frame > STEADY_PHASES[1])
			if frame == STEADY_PHASES[2]:
				marks.tail_least = INF
				marks.skid = 0.0
				marks.fast = 0.0
			if frame > STEADY_PHASES[2] and frame <= STEADY_PHASES[1]:
				for t in v.thrusters:
					if t.dir.y < 0.5: # the tail rotor
						marks.tail_least = minf(marks.tail_least, absf(t.push))
			if frame > STEADY_PHASES[4]:
				var vel := Vector3(v.linear_velocity.x, 0, v.linear_velocity.z)
				var ahead := -v.global_basis.z
				ahead.y = 0.0
				marks.fast = maxf(marks.fast, vel.length())
				if vel.length() > 1.0:
					marks.skid = maxf(marks.skid, rad_to_deg(vel.angle_to(ahead)))
		"tail":
			# Standing still: steer left for 2.5 s, then right for 2.5 s (no throttle), then
			# throttle only. A tail rotor turns it with A/D, and W alone mustn't spin it.
			_hold("steer_left", frame > TAIL_PHASES[0][0] and frame <= TAIL_PHASES[0][1])
			_hold("steer_right", frame > TAIL_PHASES[1][0] and frame <= TAIL_PHASES[1][1])
			_hold("accelerate", frame > TAIL_PHASES[2][0])
		"middle":
			# Standing still, steer left for 2.5 s: the sideways propeller over the middle
			# can't turn the buggy, so the allocator should leave it (nearly) idle.
			_hold("steer_left", frame > TAIL_PHASES[0][0] and frame <= TAIL_PHASES[0][1])
			if frame > TAIL_PHASES[0][0] and frame <= TAIL_PHASES[0][1]:
				tail_turn[0] = turned
				for t in v.thrusters:
					middle_push = maxf(middle_push, absf(t.push))
		"tailbutton":
			# Standing still, hold button 1 for 2.5 s: a wired sideways propeller pushes
			# flat out while it's held (the button is in charge, not A/D).
			_hold("accessory_1", frame > TAIL_PHASES[0][0] and frame <= TAIL_PHASES[0][1])
			if frame > TAIL_PHASES[0][0] and frame <= TAIL_PHASES[0][1]:
				tail_turn[0] = turned
		"lift":
			# Helicopter: hold W for 3 s to climb, let go to hover (the seat's flight
			# computer holds it level and steady), then hold A to turn left.
			_hold("accelerate", frame > 30 and frame <= LIFT_PHASES[0])
			_hold("steer_left", frame > LIFT_PHASES[2] and frame <= LIFT_PHASES[3])
			_hold("steer_right", frame > LIFT_PHASES[3])
			if frame == LIFT_PHASES[1]:
				lift_hover_from = v.global_position
			if frame == LIFT_PHASES[3]:
				lift_left = turned - lift_heading
			if frame == LIFT_PHASES[2]:
				lift_hover_to = v.global_position
				lift_heading = turned
		"arrows":
			# A car driven with the arrow keys only (on the ground they're driving keys).
			_hold("fly_forward", frame > 30)
			_hold("fly_left", frame > 300)
		"reverse":
			# In the pond: back up for 1.5 s, then keep backing up while holding A.
			_hold("reverse", frame > 30)
			_hold("steer_left", frame > 120)
			if frame == 120:
				marks.rev_from = v.global_position
				marks.rev_back = v.global_basis.z # backwards, when it starts steering
				marks.rev_heading = turned
				marks.rev_most_forward = -INF
			if frame > 120: # the screw's push: + is forwards (it mustn't flip round)
				for t in v.thrusters:
					marks.rev_most_forward = maxf(marks.rev_most_forward, t.push)
		"move":
			# Hovering helicopter: the arrows fly it about (it leans the way it goes).
			_hold("accelerate", frame > 30 and frame <= 180)
			_hold("fly_forward", frame > MOVE_PHASES[0] and frame <= MOVE_PHASES[1])
			_hold("fly_right", frame > MOVE_PHASES[1] and frame <= MOVE_PHASES[2])
			if frame == MOVE_PHASES[0]:
				marks.move_start = v.global_position
				var ahead := -v.global_basis.z
				marks.move_ahead = Vector3(ahead.x, 0, ahead.z).normalized()
			if frame == MOVE_PHASES[1]:
				marks.move_mid = v.global_position
				var ahead2 := -v.global_basis.z
				marks.move_right_dir = Vector3(ahead2.x, 0, ahead2.z).normalized().cross(Vector3.UP)
			if frame == MOVE_PHASES[2]:
				marks.move_turn = v.global_position
		"jump":
			if frame - jump_start > 30: Input.action_press("accelerate")
			if _track_jump(v):
				return _finish()
			v = main.vehicle # may have swapped from the buggy to the vehicle under test
		"hop":
			# Sit still for 2 s to settle, then tap button 1 (the downward spring).
			if frame == 120:
				hop_start_y = v.global_position.y
				Input.action_press("accessory_1")
			if frame == 124: Input.action_release("accessory_1")
			if frame > 120:
				hop_peak = maxf(hop_peak, v.global_position.y - hop_start_y)
				if v.wheels.all(func(w): return not w.grounded):
					hop_airborne = true
		"hover":
			# W-lift drone: climb with W for ~2.8 s, let go (it must hover), then turn left.
			if frame == 30: Input.action_press("accelerate")
			if frame == 200:
				Input.action_release("accelerate")
				marks.climb = v.global_position.y - start_pos.y
			if frame == 260: marks.hover_from = v.global_position.y
			if frame == 380:
				marks.hover_to = v.global_position.y
				marks.heading = turned
				Input.action_press("steer_left")
			if frame == 470:
				Input.action_release("steer_left")
				marks.turn = turned - marks.heading
		"drone":
			# Button drone: hold 1 to climb, then let go and fly forwards with W while it floats down.
			if frame == 30: Input.action_press("accessory_1")
			if frame == 150:
				Input.action_release("accessory_1")
				marks.climb = v.global_position.y - start_pos.y
				marks.from = v.global_position
				Input.action_press("accelerate")
			if frame == 330:
				Input.action_release("accelerate")
				marks.forward = (v.global_position - marks.from).dot(Vector3.FORWARD)
		"hold":
			# A propeller wired to button 1: W must do nothing, holding 1 must push.
			if frame == 30: Input.action_press("accelerate")
			if frame == 200:
				Input.action_release("accelerate")
				marks.with_w = _flat_distance(v)
				Input.action_press("accessory_1")
			if frame == 400:
				Input.action_release("accessory_1")
				marks.with_1 = _flat_distance(v) - marks.with_w
		"winch":
			# Tap 1: the hook goes down and catches the crate. Hold 1: lift it.
			# Tap 1: drop it. Tap 1 again: the hook comes home.
			var w: Dictionary = v.winches[0]
			_hold("accessory_1", (frame >= 60 and frame < 64) or (frame >= 170 and frame < 350) \
				or (frame >= 380 and frame < 384) or (frame >= 500 and frame < 504))
			if frame == 160:
				marks.latched = w.state == "latched" and w.target == crate
				marks.crate_low = crate.global_position.y
			if frame == 350:
				marks.lifted = crate.global_position.y - marks.crate_low
				marks.held = w.state == "latched"
			if frame == 490:
				marks.dropped = crate.global_position.y
				marks.let_go = w.state == "out"
			if frame == FRAMES - 1:
				marks.home = w.state == "home"
		"claw":
			# Tap 1: the claw goes down and grabs the container. Hold 1: lift it.
			# Tap 1: drop it. Tap 1 again: the claw comes home.
			var w: Dictionary = v.winches[0]
			_hold("accessory_1", (frame >= 60 and frame < 64) or (frame >= 170 and frame < 400) \
				or (frame >= 420 and frame < 424) or (frame >= 470 and frame < 474))
			if frame == 160:
				marks.latched = w.state == "latched" and w.target == crate
				marks.crate_low = crate.global_position.y
			if frame > 250 and frame < 400:
				# How far the container tips while it hangs (0 = level).
				marks.tilt = maxf(marks.get("tilt", 0.0), rad_to_deg(crate.global_basis.y.angle_to(Vector3.UP)))
			if frame == 400:
				marks.lifted = crate.global_position.y - marks.crate_low
				marks.held = w.state == "latched"
			if frame == 465:
				marks.dropped = crate.global_position.y
				marks.let_go = w.state == "out"
			if frame == FRAMES - 1:
				marks.home = w.state == "home"
		"grapple":
			# Tap 1: shoot the hook; it sticks to the grass. Hold 1: reel in and pull the
			# buggy along with no throttle. Tap: let go. Tap again: hook home.
			var w: Dictionary = v.winches[0]
			_hold("accessory_1", (frame >= 60 and frame < 64) or (frame >= 140 and frame < 330) \
				or (frame >= 360 and frame < 364) or (frame >= 420 and frame < 424))
			if frame == 130:
				marks.latched = w.state == "latched" and w.target == null
				marks.hook_at = w.world_point
				marks.from = v.global_position
				marks.gap = Vector2(v.global_position.x - w.world_point.x, v.global_position.z - w.world_point.z).length()
			if frame == 340:
				marks.pulled = marks.gap - Vector2(v.global_position.x - marks.hook_at.x, v.global_position.z - marks.hook_at.z).length()
			if frame == 400:
				marks.let_go = w.state == "out"
			if frame == FRAMES - 1:
				marks.home = w.state == "home"
		"drag":
			# Tap 2: the hook shoots backwards and catches the container. Then drive away:
			# the rope goes taut and the tractor has to haul 400 kg along the grass.
			var w: Dictionary = v.winches[0]
			_hold("accessory_2", frame >= 60 and frame < 64)
			_hold("accelerate", frame > 120)
			if frame == 110:
				marks.latched = w.state == "latched" and w.target == crate
				marks.crate_from = crate.global_position
				marks.tractor_from = v.global_position
			if frame == FRAMES - 1:
				marks.hauled = crate.global_position.distance_to(marks.crate_from)
				marks.driven = v.global_position.distance_to(marks.tractor_from)
		"wheelie", "nudge":
			# Full throttle from a standstill: a strong truck lifts its nose. It should
			# come back down (not go over onto its roof, not slam down), then drive off.
			_hold("accelerate", frame > 30)
			var nose_up := rad_to_deg(asin(clampf(-v.global_basis.z.y, -1.0, 1.0)))
			marks.peak = maxf(marks.get("peak", 0.0), nose_up)
			# How fast the nose swings down (rad/s): the old slam was 3 rad/s.
			marks.slam = maxf(marks.get("slam", 0.0), -v.angular_velocity.dot(v.global_basis.x))
			if scenario == "nudge":
				if frame == NUDGE_FROM:
					marks.nudge_speed = v.speed_kmh()
				if frame > NUDGE_FROM and frame < NUDGE_FROM + 60:
					Input.action_press("steer_left", NUDGE_STEER)
				else:
					Input.action_release("steer_left")
				if frame >= NUDGE_FROM:
					var lean := rad_to_deg(asin(clampf(absf(v.global_basis.x.y), 0.0, 1.0)))
					marks.lean = maxf(marks.get("lean", 0.0), lean)
				if frame == NUDGE_FROM + 60:
					marks.heading_let_go = turned
		"side":
			if frame == 200:
				# Where the tyres' looks are: the lowest point of each tyre's two rims.
				marks.tyre_low = INF
				for w in v.wheels:
					var vis: Node3D = w.visual
					var axle: Vector3 = vis.global_basis.x.normalized()
					var down := (Vector3.DOWN - axle * Vector3.DOWN.dot(axle))
					down = down.normalized() * w.radius if down.length() > 0.01 else Vector3.ZERO
					for side in [-1.0, 1.0]:
						var rim: Vector3 = vis.global_position + axle * float(w.def.wheel.get("width", 0.4)) * 0.5 * side
						marks.tyre_low = minf(marks.tyre_low, (rim + down).y)
				marks.side_up = v.global_basis.y
		"kick":
			# Settle, then tap button 2 (the forward spring) to kick the crate.
			if frame == 90:
				crate_start = crate.global_position
				Input.action_press("accessory_2")
			if frame == 94: Input.action_release("accessory_2")
		"flip":
			# Turn the whole vehicle upside down (every body, so the hinges stay put),
			# let it land on its roof, then press R at frame 120.
			if frame == 10:
				var roof := Transform3D(Basis(Vector3.FORWARD, PI), Vector3(0, 3, 0))
				var undo := v.global_transform.affine_inverse()
				for b in v.bodies:
					if b != v:
						b.global_transform = roof * undo * b.global_transform
				v.global_transform = roof
			if frame == 115:
				marks.flip_upside = v.global_basis.y.y
			# R: what main.gd calls on the reset_vehicle key (pressing an action from
			# code sends no input event, so _unhandled_input wouldn't see it).
			if frame == 120: v.request_reset()
			if frame > 125:
				for b in v.bodies:
					# Spin and how far each body moved against the chassis: R lifts it
					# 2 m so it falls back fast, but nothing should tumble or come adrift.
					marks.flip_spin = maxf(marks.get("flip_spin", 0.0), b.angular_velocity.length())
					var here: Vector3 = v.to_local(b.global_position)
					marks.flip_adrift = maxf(marks.get("flip_adrift", 0.0), here.distance_to(marks.flip_rel.get(b, here)))
			if frame == 115:
				marks.flip_rel = {}
				for b in v.bodies:
					marks.flip_rel[b] = v.to_local(b.global_position)
		"tip":
			# Sit still for 1 s, then hold button 1: the two hinge motors lift the tray.
			# Let go at frame 300 and it settles back down.
			_hold("accessory_1", frame > 60 and frame <= 300)
			if frame > 60:
				tip_max = maxf(tip_max, v.hinge_angle(0))
			tip_at_end = v.hinge_angle(0)
		"detach":
			# Drive forward, then tap button 1 at frame 150: the trailer lets go.
			if frame > 30: Input.action_press("accelerate")
			if frame == 150: Input.action_press("accessory_1")
			if frame == 154: Input.action_release("accessory_1")
			if frame == 149:
				detached.before = v.bodies.size()
				detached.drove = _flat_distance(v)
			if frame == 240:
				detached.after = v.bodies.size()
				# The trailer is the heaviest body that isn't the vehicle itself.
				var best: RigidBody3D = null
				for b in v.bodies:
					if b != v and (best == null or b.mass > best.mass):
						best = b
				detached.trailer = best
				detached.trailer_from = best.global_position
				detached.main_from = v.global_position
			if detached.has("trailer") and frame > 240:
				detached.trailer_speed = maxf(detached.get("trailer_speed", 0.0), (detached.trailer as RigidBody3D).linear_velocity.length())
			if frame == FRAMES - 1:
				detached.trailer_moved = (detached.trailer.global_position - detached.trailer_from).length()
				detached.main_moved = (v.global_position - detached.main_from).length()
				detached.trailer_end_speed = (detached.trailer as RigidBody3D).linear_velocity.length()
				detached.main_end_speed = v.linear_velocity.length()
	if scenario == "straight" and frame % 30 == 0:
		speed_samples.append(Vector2(frame / 60.0, -(v.global_position.z - start_pos.z)))
	if frame > 2:
		max_height = maxf(max_height, v.global_position.y)
	if (scenario != "flip" or frame > 180) and scenario != "side": # flip: upside down on purpose until R; side: on its side
		min_upright = minf(min_upright, v.global_basis.y.y)
	if frame > 2:
		var h := _heading(v)
		var dh := wrapf(h - last_heading, -180.0, 180.0)
		turned += dh
		last_heading = h
		for i in TAIL_PHASES.size():
			if frame > TAIL_PHASES[i][0] and frame <= TAIL_PHASES[i][1]:
				tail_turn[i] += dh
		lowest = minf(lowest, v.global_position.y)
		var flat := Vector2(v.global_position.x, v.global_position.z)
		if _last_flat != Vector2.INF:
			swum += flat.distance_to(_last_flat)
		_last_flat = flat
	if crate and frame >= 120 and scenario == "push":
		var to_crate := crate.global_position - v.global_position
		var ahead := to_crate.dot(-v.global_basis.z)
		crate_worst_ahead = maxf(crate_worst_ahead, ahead)
		crate_closest_ahead = minf(crate_closest_ahead, ahead)
		crate_worst_side = maxf(crate_worst_side, absf(to_crate.dot(v.global_basis.x)))
	if frame % (10 if scenario == "jump" and takeoff != Vector3.INF else 30) == 0:
		var up := v.global_basis.y
		var grounded := v.wheels.filter(func(w): return w.grounded).size()
		var heading := _heading(v)
		# pitch: + = nose up. roll: + = leaning right. (degrees)
		var pitch := rad_to_deg(asin(clampf(-v.global_basis.z.y, -1.0, 1.0)))
		var roll := rad_to_deg(asin(clampf(-v.global_basis.x.y, -1.0, 1.0)))
		print("t=%4.1fs pos=(%6.1f %5.2f %6.1f) speed=%5.1f km/h upright=%.2f pitch=%3.0f roll=%3.0f wheels_down=%d heading=%4.0f" % [
			frame / 60.0, v.global_position.x, v.global_position.y, v.global_position.z,
			v.speed_kmh(), up.y, pitch, roll, grounded, heading])
		if scenario == "battery":
			print("        charge=%.2f / %.0f  engine load %.2f" % [v.charge, v.charge_capacity, v.engine_load])
		if scenario == "tip":
			print("        tray angle %.0f°, %d bodies" % [v.hinge_angle(0), v.bodies.size()])
		if scenario == "detach":
			print("        bodies %d" % v.bodies.size())
		if crate:
			print("        crate=(%6.1f %5.2f %6.1f) %.1f m ahead" % [crate.position.x, crate.position.y, crate.position.z, (crate.position - v.global_position).dot(-v.global_basis.z)])
	if scenario == "jump" and frame >= JUMP_FRAMES:
		check(false, "finished both jumps within %d frames" % JUMP_FRAMES)
		return _finish()
	if frame == LONG_FRAMES.get(scenario, FRAMES) and scenario != "jump":
		print("min upright: %.2f  %s" % [min_upright, "FLIPPED" if min_upright < 0.3 else "stayed upright"])
		_check_expectations(v)
		return _finish()
	return false


## "power" and "airprop": replace the map's vehicle with another blueprint at `at`,
## facing north, and make it the one the controls drive.
func _hold(action: String, down: bool) -> void:
	if down:
		Input.action_press(action)
	else:
		Input.action_release(action)


func _swap_vehicle(old: Vehicle, path: String, at: Vector3) -> Vehicle:
	var v := Vehicle.new()
	v.build(PartCatalog.load_blueprint(path))
	v.transform = Transform3D(Basis.IDENTITY, at)
	old.queue_free()
	main.add_child(v)
	main.vehicle = v
	main.camera.target = v
	start_pos = v.global_position
	last_heading = _heading(v)
	return v


func _flat_distance(v: Vehicle) -> float:
	return Vector2(v.global_position.x - start_pos.x, v.global_position.z - start_pos.z).length()


## Jump scenario: watches for the wheels leaving the jump ramp and landing again.
## Returns true when every jump is done (and checks have run).
func _track_jump(v: Vehicle) -> bool:
	var grounded := v.wheels.filter(func(w): return w.grounded).size()
	if takeoff == Vector3.INF:
		if grounded == 0 and v.global_position.z < RAMP_TOP_Z:
			takeoff = v.global_position
			print("        %s took off at %.1f km/h" % [v.blueprint_name, v.speed_kmh()])
		return false
	jump_top = maxf(jump_top, v.global_position.y)
	airborne += 1
	if grounded == 0 or airborne < 10:
		return false
	var d := Vector2(v.global_position.x - takeoff.x, v.global_position.z - takeoff.z).length()
	jump_runs.append({"name": v.blueprint_name, "distance": d, "height": jump_top - takeoff.y})
	print("        %s landed: jumped %.1f m, %.1f m above the ramp top, %.1f s in the air" % [v.blueprint_name, d, jump_top - takeoff.y, airborne / 60.0])
	var want := 1 if vehicle_arg == "buggy" else 2
	if jump_runs.size() < want:
		# Now the vehicle under test, from the same start.
		Input.action_release("accelerate")
		main.spawn_vehicle(0)
		jump_start = frame
		takeoff = Vector3.INF
		airborne = 0
		jump_top = -INF
		return false
	print("min upright: %.2f" % min_upright)
	check(min_upright > 0.5, "didn't flip on the jump (min upright %.2f > 0.5)" % min_upright)
	if want == 2:
		var plain: float = jump_runs[0].distance
		var winged: float = jump_runs[1].distance
		check(winged >= plain * 1.3, "%s jumped at least 30%% further than the plain buggy (%.1f m vs %.1f m, %+.0f%%)" % [
			jump_runs[1].name, winged, plain, (winged / plain - 1.0) * 100.0])
	return true


## 0 = north, +90 = west (turned left).
func _heading(v: Vehicle) -> float:
	var fwd := -v.global_basis.z
	return rad_to_deg(atan2(-fwd.x, -fwd.z))


func _check_expectations(v: Vehicle) -> void:
	var moved := Vector2(v.global_position.x - start_pos.x, v.global_position.z - start_pos.z).length()
	print("travelled %.1f m, turned %.0f deg" % [moved, turned])
	# Every scenario: nothing should tip over. Planes may bank and pitch a bit more.
	# Planes bank more; a Farm Tractor is tall and heavy-wheeled and is allowed to lean hard in a turn.
	# A motorbike leans into turns on purpose (up to 35 degrees).
	var upright_min := 0.5 if scenario == "fly" else (0.6 if vehicle_arg in ["farm_tractor", "motorbike"] else 0.8)
	if scenario in ["wheelie", "nudge"]:
		upright_min = 0.3 # a wheelie tips it back a long way on purpose; 0.3 = 73°
	check(min_upright > upright_min, "stayed upright (min upright %.2f > %.1f)" % [min_upright, upright_min])
	match scenario:
		"step":
			if vehicle_arg == "buggy":
				check(v.global_position.z > 76.0, "small-wheel buggy stopped at the 65 cm curb (z %.2f)" % v.global_position.z)
			else:
				check(v.global_position.z < 72.0 and v.global_position.y > 0.9, "big tyres climbed onto the 65 cm curb (z %.2f, y %.2f)" % [v.global_position.z, v.global_position.y])
		"wheelie":
			print("peak wheelie %.0f°, fastest nose-down %.1f rad/s" % [marks.peak, marks.slam])
			check(marks.peak > 30.0, "full throttle still pulls a big wheelie (%.0f° > 30°)" % marks.peak)
			check(marks.peak < 70.0, "...that doesn't go over onto its roof (%.0f° < 70°)" % marks.peak)
			check(marks.slam < 2.5, "...and comes down without slamming its nose (%.1f rad/s < 2.5)" % marks.slam)
			check(moved > 100.0, "then it drives off (%.0f m in 10 s > 100)" % moved)
			check(v.global_basis.y.y > 0.9, "wheels down at the end (up %.2f)" % v.global_basis.y.y)
		"nudge":
			var after: float = turned - marks.heading_let_go
			print("nudged at %.0f km/h; worst lean %.0f°, turned %.0f° more after letting go" % [marks.nudge_speed, marks.lean, after])
			check(marks.nudge_speed > 50.0, "it was going fast when nudged (%.0f km/h > 50)" % marks.nudge_speed)
			check(marks.lean < 25.0, "a small nudge didn't roll it (worst lean %.0f° < 25°)" % marks.lean)
			check(absf(after) < 45.0, "...or keep turning it after letting go (%.0f° < 45°)" % after)
			check(v.global_basis.y.y > 0.9, "wheels down at the end (up %.2f)" % v.global_basis.y.y)
		"side":
			print("lying on its side (up %s): lowest tyre point %.2f m" % [marks.side_up, marks.tyre_low])
			check(absf(marks.side_up.y) < 0.3, "it lay on its side")
			check(marks.tyre_low > -0.15, "the tyres rest on the ground, not sunk into it (lowest %.2f m)" % marks.tyre_low)
		"grab":
			check(marks.grabbed, "button grabbed the prop between the jaws")
			check(marks.carried > 3.0, "drove off with the crate (%.2f m)" % marks.carried)
			check(marks.grab_error < 0.3, "load held its pose (error %.3f m)" % marks.grab_error)
			check(marks.released, "second press removed the joint")
			check(marks.drop_drift < 0.5, "released crate stayed put (%.3f m drift)" % marks.drop_drift)
			check(marks.left_behind > 3.0, "vehicle drove away from the crate")
			check(marks.heavy_free and marks.slipped, "a prop too wide for the jaws slipped without being constrained")
			check(marks.reopened, "jaws reopened after the failed grip")
			check(marks.reset_grabbed and marks.reset_released, "upright reset released a new load")
			check(marks.delete_grabbed and marks.deleted_released, "deleting the held prop removed its joint")
			check(marks.exit_grabbed and marks.exit_released, "leaving the scene released the load")
			check(marks.mixed_grabbed, "a too-wide prop nearest the jaws was skipped for a crate that fits")
			check(marks.light.accessories.grabbers[0].grip_target == marks.load and marks.light_error < 0.15, "a 120 kg hay bale on a 65 kg carrier was grabbed and stayed constrained (error %.3f m)" % marks.light_error)
			check(marks.barrel_grabbed, "a barrel was grabbed")
		"hover":
			print("climbed %.1f m, hover drift %.2f m, turned %.0f°" % [marks.climb, marks.hover_to - marks.hover_from, marks.turn])
			check(marks.climb >= 3.0, "W lifted the drone at least 3 m (%.1f m)" % marks.climb)
			check(absf(marks.hover_to - marks.hover_from) < 0.5, "let go of W and it hovered (moved %.2f m in 2 s)" % (marks.hover_to - marks.hover_from))
			check(marks.turn >= 45.0, "A spun it at least 45° to the left (%.0f°)" % marks.turn)
			check(min_upright > 0.95, "the flight computer kept it level (upright %.2f)" % min_upright)
		"drone":
			print("climbed %.1f m, flew %.1f m forwards, ended %.1f m up" % [marks.climb, marks.forward, v.global_position.y - start_pos.y])
			check(marks.climb >= 2.0, "holding 1 lifted the drone at least 2 m (%.1f m)" % marks.climb)
			check(marks.forward >= 5.0, "W flew it at least 5 m forwards (%.1f m)" % marks.forward)
			check(min_upright > 0.9, "the flight computer kept it level (upright %.2f)" % min_upright)
			check(v.global_position.y - start_pos.y < 1.0, "let go of 1 and it came back down (%.1f m up)" % (v.global_position.y - start_pos.y))
		"winch":
			print("crate lifted %.2f m, dropped to %.2f m" % [marks.lifted, marks.dropped])
			check(marks.latched, "a tap let the hook down and it caught the crate")
			check(marks.held and marks.lifted >= 1.0, "holding the button lifted the crate at least 1 m (%.2f m)" % marks.lifted)
			check(marks.let_go and marks.dropped < 0.8, "a tap let go and the crate fell back down (y %.2f)" % marks.dropped)
			check(marks.home, "another tap brought the hook home")
		"claw":
			print("container lifted %.2f m, tipped at most %.1f deg, dropped to %.2f m" % [marks.lifted, marks.tilt, marks.dropped])
			check(marks.latched, "a tap let the claw down and it grabbed the container")
			check(marks.held and marks.lifted >= 0.4, "holding the button lifted the 400 kg container off the ground (%.2f m)" % marks.lifted)
			check(marks.tilt < 10.0, "held by its middle, it hung level (tipped %.1f deg)" % marks.tilt)
			check(marks.let_go and marks.dropped < 1.6, "a tap let go and it fell back down (y %.2f)" % marks.dropped)
			check(marks.home, "another tap brought the claw home")
			check(min_upright > 0.8, "the truck didn't tip over (upright %.2f)" % min_upright)
		"drag":
			print("the tractor drove %.1f m and hauled the container %.1f m" % [marks.driven, marks.hauled])
			check(marks.latched, "a tap shot the hook backwards and it caught the container")
			check(marks.hauled >= 20.0, "driving away dragged the container at least 20 m (%.1f m)" % marks.hauled)
			check(marks.driven >= 30.0, "the tractor itself kept going (%.1f m)" % marks.driven)
		"grapple":
			print("hook stuck %.1f m away; reeling pulled the buggy %.1f m" % [marks.gap, marks.pulled])
			check(marks.latched, "a tap shot the hook and it stuck to the ground")
			check(marks.gap > 5.0, "the hook flew more than 5 m (%.1f m)" % marks.gap)
			check(marks.pulled >= 3.0, "holding the button pulled the buggy at least 3 m towards the hook (%.1f m)" % marks.pulled)
			check(marks.let_go, "a tap let go")
			check(marks.home, "another tap brought the hook home")
		"hold":
			print("moved %.2f m with W, %.1f m holding 1" % [marks.with_w, marks.with_1])
			check(marks.with_w < 0.5, "W didn't run the propeller wired to button 1 (%.2f m)" % marks.with_w)
			check(marks.with_1 >= 3.0, "holding 1 ran it (%.1f m)" % marks.with_1)
		"fly":
			var climb := v.global_position.y - start_pos.y
			print("height: start %.1f m, highest %.1f m, end %.1f m" % [start_pos.y, max_height, v.global_position.y])
			check(climb >= 5.0, "took off and climbed at least 5 m by itself (%.1f m)" % climb)
			# The flight computer levels off after take-off (it used to zoom up into a loop).
			check(max_height - start_pos.y < 20.0, "...then levelled off instead of zooming up (highest %.1f m above the start)" % (max_height - start_pos.y))
			check(v.flying, "the flight computer is flying it")
			var rate: float = (v.global_position.y - marks.fly_y) / 1.0
			check(absf(rate) < 1.5, "flying level at the end (climbing %.1f m/s)" % rate)
		"bank":
			var bank_end := rad_to_deg(asin(clampf(v.global_basis.x.y, -1.0, 1.0)))
			print("bank: flying %s, banked up to %.0f deg, sideslip at most %.1f deg, height off by up to %.1f m, turned %.0f deg; %.0f deg bank at the end" % [marks.bank_flying, marks.bank_most, marks.bank_slip, marks.bank_dy, marks.bank_turned, bank_end])
			check(marks.bank_flying, "it was flying when A was pressed")
			check(marks.bank_most > 20.0 and marks.bank_most < 45.0, "holding A banked it left (%.0f deg)" % marks.bank_most)
			check(marks.bank_turned > 30.0, "...and turned it left (%.0f deg)" % marks.bank_turned)
			check(marks.bank_slip < 10.0, "...in a smooth turn: sideslip under 10 deg (%.1f)" % marks.bank_slip)
			check(marks.bank_dy < 4.0, "...keeping its height within 4 m (%.1f m)" % marks.bank_dy)
			check(absf(bank_end) < 5.0, "letting go of A levelled the wings (%.1f deg)" % bank_end)
		"climb":
			var up: float = marks.climb_y1 - marks.climb_y0
			var held: float = marks.climb_y2 - marks.climb_y1
			var down: float = marks.climb_y4 - marks.climb_y3
			print("climb: flying %s; down arrow %+.1f m, let go %+.1f m, up arrow %+.1f m" % [marks.climb_flying, up, held, down])
			check(marks.climb_flying, "it was flying when the arrows were pressed")
			check(up > 3.0, "the down arrow (nose up) climbed (%+.1f m)" % up)
			check(absf(held) < 2.5, "letting go held its height with W still held (%+.1f m in 3 s)" % held)
			check(down < -3.0, "the up arrow (nose down) dived (%+.1f m)" % down)
		"steady":
			print("steady: tail rotor pushed at least %.0f N through the hover turn; flying forwards (up to %.1f m/s) while turning it skidded at most %.0f deg" % [marks.tail_least, marks.fast, marks.skid])
			check(marks.tail_least > 100.0, "the tail rotor kept pushing all through a steady turn (at least %.0f N)" % marks.tail_least)
			check(marks.fast > 2.0, "it was flying forwards (%.1f m/s)" % marks.fast)
			check(marks.skid < 30.0, "turning while flying forwards, it went where its nose pointed (skid at most %.0f deg < 30)" % marks.skid)
		"straight":
			check(moved >= 60.0, "travelled at least 60 m (%.1f m)" % moved)
			if vehicle_arg == "buggy":
				# Cruise speed over the last 2 s. Before the power budget (issue #6) it was
				# about 45 km/h; it should stay within 10% of that.
				var a: Vector2 = speed_samples[speed_samples.size() - 5]
				var b: Vector2 = speed_samples[speed_samples.size() - 1]
				var cruise := (b.y - a.y) / (b.x - a.x) * 3.6
				check(cruise > 40.5 and cruise < 50.0, "cruise speed within 10%% of 45 km/h (%.1f km/h)" % cruise)
		"power":
			var ratio: float = power_top_kmh[1] / maxf(power_top_kmh[0], 0.1)
			print("top swim speed: 2 propellers %.1f km/h, 6 propellers %.1f km/h (x%.2f)" % [power_top_kmh[0], power_top_kmh[1], ratio])
			check(power_top_kmh[0] > 22.0 and power_top_kmh[0] < 32.0, "Amphibian swims at 22-32 km/h (%.1f km/h)" % power_top_kmh[0])
			check(ratio < 1.5, "6 propellers on one engine are less than 1.5x faster than 2 (x%.2f)" % ratio)
		"airprop":
			sled_moved[1] = moved
			print("on land: air propeller sled moved %.1f m, water propeller sled %.1f m" % [sled_moved[0], sled_moved[1]])
			check(sled_moved[0] >= 5.0, "air propeller pushes on land (%.1f m >= 5 m)" % sled_moved[0])
			check(sled_moved[1] < 1.0, "water propeller does nothing on land (%.1f m < 1 m)" % sled_moved[1])
			# Charge follows power used: a propeller that can't push uses no power, so drains nothing.
			check(v.charge == v.charge_capacity, "water propeller on land uses no battery (%.2f of %.0f left)" % [v.charge, v.charge_capacity])
		"turn":
			check(turned > 90.0, "turned left more than 90 deg (%.0f deg)" % turned)
		"bike":
			check(v.forces.balances, "wheels in a line make it a bike (the rider balances it)")
			check(marks.stand_upright > 0.98 and marks.stand_moved < 0.3, "it caught a 10 deg tip and stood still on its own (upright %.2f, moved %.2f m)" % [marks.stand_upright, marks.stand_moved])
			var lean: float = marks.lean_sum / maxf(marks.lean_n, 1)
			print("leaning %.0f deg into the turn" % lean)
			check(lean > 8.0 and lean < 36.0, "leaned into the left turn, 8-36 deg (%.0f deg)" % lean)
			check(turned > 90.0, "turned left more than 90 deg (%.0f deg)" % turned)
			var bare: Vehicle = marks.bare
			# (It ends up resting on the corner of its 1 m wide engine block, about 20 degrees over.)
			var bare_lean := rad_to_deg(acos(clampf(bare.global_basis.y.y, -1.0, 1.0)))
			check(bare_lean > 15.0, "with nobody balancing it, the same bike tipped further over (%.0f deg, from 10)" % bare_lean)
		"ramp":
			check(moved >= 60.0, "drove up the boat ramp and on at least 60 m (%.1f m)" % moved)
		"dive":
			print("floating at y %.2f, flooded %.2f, blown %.2f" % [marks.float_y, marks.dive_y, v.global_position.y])
			# The top of the tower is 1.5 m above its origin, and the water's surface is at y = -0.6.
			var top: float = marks.dive_y + 1.5
			check(top < -0.8, "pressing 1 flooded it and it dived: the whole sub went under (top of the tower %.2f m < -0.8)" % top)
			check(v.global_position.y > marks.float_y - 0.3, "pressing 1 again blew the tanks and it floated back up (%.2f m, was %.2f m)" % [v.global_position.y, marks.float_y])
		"launch":
			check(marks.started_at_pond, "a boat with only water propellers started at the pond spawn")
			check(marks.start_wet, "...and that's inside the pond, not on its edge")
			check(moved >= 10.0, "it sailed off: moved at least 10 m (%.1f m)" % moved)
			# Tab: the buggy (second in the list) has wheels, so it starts at the normal spawn.
			main.spawn_vehicle(1)
			check(main.vehicle.global_position.distance_to(main.spawn.global_position) < 0.5, "the buggy still starts at the normal spawn")
		"swim":
			check(absf(turned) > 60.0, "heading changed by more than 60 deg in the water (%.0f deg)" % turned)
			if vehicle_arg == "submarine":
				# One big hull part: it has to float (buoyancy per cell) and move. It swims in
				# a circle (A is held), so measure along its path, not start to finish:
				# a tighter turn ends nearer the start without being any slower.
				check(swum >= 20.0, "the submarine swam at least 20 m along its path (%.1f m)" % swum)
				# Its origin is the middle of the hull's bottom row of cells, so the top of the hull is 1.5 m above it.
				check(lowest > -1.5, "it floated: the top of the hull stayed above the water (lowest %.2f m > -1.5)" % lowest)
		"tail":
			print("turned: steering left %.0f deg, steering right %.0f deg, throttle only %.0f deg" % tail_turn)
			check(tail_turn[0] > 20.0, "the tail rotor turned it left with A, standing still (%.0f deg > 20)" % tail_turn[0])
			check(tail_turn[1] < -20.0, "...and right with D (%.0f deg < -20)" % tail_turn[1])
			check(absf(tail_turn[2]) < 10.0, "throttle alone didn't spin it (%.0f deg)" % tail_turn[2])
		"middle":
			var slid := Vector2(v.global_position.x - start_pos.x, v.global_position.z - start_pos.z).length()
			print("steering: turned %.0f deg, slid %.2f m; the middle propeller pushed at most %.0f N (of 1800)" % [tail_turn[0], slid, middle_push])
			check(absf(tail_turn[0]) < 10.0, "steering standing still didn't spin it (%.0f deg)" % tail_turn[0])
			check(middle_push < 450.0, "the propeller over the middle stayed nearly idle (at most %.0f of 1800 N)" % middle_push)
			check(slid < 1.0, "...and didn't shove it sideways (%.2f m)" % slid)
		"tailbutton":
			print("turned %.0f deg while button 1 was held" % tail_turn[0])
			check(absf(tail_turn[0]) > 20.0, "holding button 1 made the wired sideways propeller spin it round (%.0f deg)" % tail_turn[0])
		"arrows":
			check(moved > 20.0, "the up arrow drove it (%.1f m)" % moved)
			check(turned > 30.0, "the left arrow steered it left (%.0f deg)" % turned)
		"reverse":
			var from: Vector3 = marks.rev_from
			var back: Vector3 = marks.rev_back # (it circles, so this is just for the print)
			var backing := v.linear_velocity.dot(v.global_basis.z) # + = going backwards
			var turn: float = turned - marks.rev_heading
			print("reverse: went %.1f m back while steering, still %.2f m/s backwards, turned %.0f deg" % [(v.global_position - from).dot(back), backing, turn])
			check(backing > 0.5, "steering while reversing, it keeps going backwards (%.2f m/s)" % backing)
			check(marks.rev_most_forward <= 0.0, "...and the screw never flipped round to push forwards (most forward push %.0f N)" % marks.rev_most_forward)
			check(turn < -30.0, "holding A while backing up swings the nose right, like a car (%.0f deg)" % turn)
		"move":
			var start: Vector3 = marks.move_start
			var mid: Vector3 = marks.move_mid
			var turn: Vector3 = marks.move_turn
			var ahead: Vector3 = marks.move_ahead
			var right_dir: Vector3 = marks.move_right_dir
			var went := (mid - start).dot(ahead)
			var slid := (mid - start).dot(ahead.cross(Vector3.UP))
			var right := (turn - mid).dot(right_dir)
			var speed := Vector2(v.linear_velocity.x, v.linear_velocity.z).length()
			print("move: %.1f m forwards (%.1f m sideways), %.1f m right, then %.2f m/s after letting go; height %.1f -> %.1f m" % [went, slid, right, speed, start.y, v.global_position.y])
			check(went > 2.5 and absf(slid) < 1.5, "the up arrow flew it forwards (%.1f m, %.1f m off to the side)" % [went, slid])
			check(right > 1.5, "the right arrow flew it to the right (%.1f m)" % right)
			check(speed < 1.5, "letting go of the arrows, it slowed to a stop (%.2f m/s)" % speed)
			check(absf(v.global_position.y - start.y) < 1.5, "it kept its height while flying about (%.1f -> %.1f m)" % [start.y, v.global_position.y])
		"lift":
			var climb := max_height - start_pos.y
			print("height: start %.1f m, highest %.1f m" % [start_pos.y, max_height])
			check(climb > 3.0, "the lift rotors took it up more than 3 m (%.1f m)" % climb)
			var drift := lift_hover_to - lift_hover_from
			var right := turned - lift_heading - lift_left
			print("hover: moved %.2f m up, %.2f m sideways in 2.5 s; turned %.0f deg holding A, then %.0f deg holding D" % [drift.y, Vector2(drift.x, drift.z).length(), lift_left, right])
			check(absf(drift.y) < 1.0 and lift_hover_to.y > start_pos.y + 3.0, "letting go of W hovers: height changed %.2f m in 2.5 s" % drift.y)
			# ...and stays put. (A helicopter on one tilting main rotor drifted away when it
			# kept its body flat: it has to hang a little tilted, rotor over its weight.)
			check(Vector2(drift.x, drift.z).length() < 1.5, "...without drifting away (%.2f m sideways in 2.5 s)" % Vector2(drift.x, drift.z).length())
			check(lift_left > 30.0, "holding A turned it left in the air (%.0f deg > 30)" % lift_left)
			check(right < -30.0, "holding D turned it right (%.0f deg < -30)" % right)
		"battery":
			var speed := v.speed_kmh()
			if v.has_batteries:
				check(v.charge > 0.0, "battery not flat after 9 s of full throttle (%.1f left)" % v.charge)
				var burned := charge_start - v.charge
				# Charge follows power used: full throttle on the ground = full drain, but
				# flying off the jump ramp (no wheels down) burns nothing.
				var expected_burn := driving_frames / 60.0 * v.battery_use
				check(absf(burned - expected_burn) < 0.3, "used about %.1f charge, only while wheels were down (%.1f)" % [expected_burn, burned])
				check(burned < 9.0 * v.battery_use - 0.5, "burned less than 9 s worth, thanks to the air time (%.1f)" % burned)
				check(speed > 30.0, "kept driving to the end (%.0f km/h > 30)" % speed)
			else:
				# Throttle goes down at t = 1 s, so the reserve should run dry at 1 + reserve / use.
				var expected := 1.0 + BATTERY_RESERVE / v.battery_use
				check(absf(flat_at - expected) < 0.2, "battery went flat at about %.1f s (%.2f s)" % [expected, flat_at])
				check(speed < 0.6 * top_speed_seen, "slowed down once the battery went flat (%.0f km/h, best %.0f)" % [speed, top_speed_seen])
		"pond":
			if vehicle_arg == "amphibian":
				check(moved >= 10.0, "swam at least 10 m across the pond (%.1f m)" % moved)
		"hop":
			check(hop_peak > 0.5, "the spring lifted it more than 0.5 m (%.2f m)" % hop_peak)
			check(hop_airborne, "all wheels left the ground")
		"kick":
			var kicked := Vector2(crate.global_position.x - crate_start.x, crate.global_position.z - crate_start.z)
			check(kicked.length() > 3.0, "the spring kicked the crate more than 3 m (%.1f m)" % kicked.length())
			check(kicked.x < 0.0, "the crate went forwards (west), not backwards")
		"flip":
			var ups: Array = v.bodies.map(func(b): return "%.2f" % b.global_basis.y.y)
			print("before R up %.2f; after, every body's up: %s; most spin after R %.1f rad/s, most adrift %.2f m" % [marks.flip_upside, ", ".join(ups), marks.flip_spin, marks.flip_adrift])
			check(marks.flip_upside < -0.9, "it was lying on its roof before R (up %.2f)" % marks.flip_upside)
			for b in v.bodies:
				check(b.global_basis.y.y > 0.9, "after R, %s is the right way up (up %.2f)" % ["the chassis" if b == v else "the tray", b.global_basis.y.y])
			check(marks.flip_spin < 3.0, "nothing got flung round (most spin %.1f rad/s < 3)" % marks.flip_spin)
			check(marks.flip_adrift < 0.3, "every piece stayed where it was on the chassis (most %.2f m < 0.3)" % marks.flip_adrift)
		"tip":
			print("tray swung up to %.0f°, ended at %.0f°, %d bodies, %.0f of %.0f charge" % [tip_max, tip_at_end, v.bodies.size(), v.charge, v.charge_capacity])
			check(v.bodies.size() == 2, "the tipper is two bodies: chassis and tray (%d)" % v.bodies.size())
			check(tip_max > 30.0, "holding the button lifted the tray past 30° (%.0f°)" % tip_max)
			check(tip_max < 90.0, "the hinge's limit stopped it before 90° (%.0f°)" % tip_max)
			check(tip_at_end < 20.0, "letting go brought the tray back down (%.0f°)" % tip_at_end)
			check(v.charge < v.charge_capacity, "the hinge motors used battery (%.0f of %.0f left)" % [v.charge, v.charge_capacity])
		"detach":
			print("bodies %d -> %d; the trailer rolled %.1f m and ended at %.1f m/s, the tractor went %.1f m and %.1f m/s" % [detached.before, detached.after, detached.trailer_moved, detached.trailer_end_speed, detached.main_moved, detached.main_end_speed])
			check(detached.before == 1, "before the press, the tractor and trailer were one body (%d)" % detached.before)
			check(detached.drove > 3.0, "...and it was driving along (%.1f m in 2 s)" % detached.drove)
			check(detached.after == 3, "pressing the button split it into tractor, trailer and the detacher itself (%d bodies)" % detached.after)
			check(detached.main_moved > 5.0, "the tractor drove away (%.1f m)" % detached.main_moved)
			check(detached.trailer_end_speed < 1.5, "the trailer stopped being driven (%.1f m/s at the end)" % detached.trailer_end_speed)
			check(detached.main_end_speed > 3.0, "...while the tractor kept going (%.1f m/s)" % detached.main_end_speed)
		"push":
			if vehicle_arg == "forklift":
				check(crate_closest_ahead > 0.0 and crate_worst_ahead <= 3.0,
					"crate stayed within 3 m ahead while weaving (%.1f to %.1f m)" % [crate_closest_ahead, crate_worst_ahead])
				check(crate_worst_side <= 2.0, "crate stayed in front, not off to the side (max %.1f m)" % crate_worst_side)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


func _finish() -> bool:
	print("RESULT drive %s %s: %s" % [vehicle_arg, scenario, "PASS" if failures == 0 else "FAIL (%d)" % failures])
	quit(1 if failures > 0 else 0)
	return true


## A light bar 2.6 m long: too wide for the Grabber's jaws (like a container's end).
func _wide_bar() -> RigidBody3D:
	var bar: RigidBody3D = preload("res://world/loose_prop.gd").new()
	bar.setup(Vector3(2.6, 0.3, 0.3), 20.0, 40.0, 0.6, MeshInstance3D.new())
	bar.start_asleep = false
	return bar
