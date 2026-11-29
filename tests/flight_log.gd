extends SceneTree
## Flight recorder: flies a vehicle through a fixed list of stick inputs in the test
## map and writes what happened, every physics tick, to a CSV file. For looking at
## how the flight computer behaves (tests/plot_flight.py draws it).
##
##   godot --headless --path . --script res://tests/flight_log.gd -- [blueprint] [out.csv]
##
## Default: the starter Helicopter, into user://flight_log.csv. Real time, ~22 s.
##
## The plan (seconds): climb with W, hover, hold A (turn left), let go, hold D,
## let go, fly forwards (up arrow), fly forwards while turning, let go.

const PLAN := [
	# [from, to, action]
	[0.5, 3.0, "accelerate"],
	[5.0, 9.0, "steer_left"],
	[11.0, 13.0, "steer_right"],
	[15.0, 20.0, "fly_forward"],
	[17.0, 20.0, "steer_left"],
]
const DURATION := 22.0

var main: Node
var frame := 0
var out_path := "user://flight_log.csv"
var file: FileAccess
var blueprint := "res://data/blueprints/helicopter.json"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		blueprint = args[0]
	if args.size() > 1:
		out_path = args[1]
	main = load("res://world/test_map.tscn").instantiate()
	main.blueprints.assign([blueprint])
	root.add_child(main)
	file = FileAccess.open(out_path, FileAccess.WRITE)
	file.store_line(",".join([
		"t", "throttle", "steer", "fly_x", "fly_y", "hovering",
		"yaw_rate", "yaw_rate_wanted", "heading", "pitch", "roll",
		"x", "y", "z", "vx", "vy", "vz", "v_fwd", "v_right",
		"main_push", "main_side_x", "main_side_z", "main_tilt_deg",
		"tail_push", "budget_used", "charge",
	]))


func _physics_process(delta: float) -> bool:
	frame += 1
	var t := frame * delta
	# Hold each action while any plan line for it says so.
	var down := {}
	for step in PLAN:
		if t >= step[0] and t < step[1]:
			down[step[2]] = true
	for action in ["accelerate", "steer_left", "steer_right", "fly_forward"]:
		if down.has(action):
			Input.action_press(action)
		else:
			Input.action_release(action)

	var v: Vehicle = main.vehicle
	if v != null and frame == 2:
		# The numbers a simple model needs (tests/plot_flight.py): how hard it is to
		# spin, and how hard the tail rotor can spin it.
		var meta := {"mass": v.mass, "inertia": [v.inertia.x, v.inertia.y, v.inertia.z], "tail_arm": 0.0, "tail_force": 0.0,
			"turn_rate_deg": rad_to_deg(1.5), "yaw_gain": 12.0, "fly_speed": 6.0, "max_lean_deg": 12.0}
		for p in v.thrusters:
			var d: Vector3 = p.basis * Vector3.FORWARD
			if absf(d.y) < 0.5: # pushes sideways: the tail rotor
				var arm: Vector3 = p.pos - v.center_of_mass
				meta.tail_arm = absf(arm.cross(d).y)
				meta.tail_force = float(p.thrust)
		var mf := FileAccess.open(out_path.get_basename() + ".json", FileAccess.WRITE)
		mf.store_string(JSON.stringify(meta))
		mf.close()
	if v != null and frame > 1:
		var b := v.global_basis
		var fwd := -b.z
		var heading := rad_to_deg(atan2(-fwd.x, -fwd.z))
		var pitch := rad_to_deg(asin(clampf(fwd.y, -1, 1)))
		var roll := rad_to_deg(asin(clampf(b.x.y, -1, 1)))
		var flat_fwd := Vector3(fwd.x, 0, fwd.z).normalized()
		var flat_right := flat_fwd.cross(Vector3.UP)
		var vel := v.linear_velocity
		var main_rotor := {}
		var tail := {}
		var used := 0.0
		for p in v.thrusters:
			used += absf(p.push)
			if p.id == "main_rotor":
				main_rotor = p
			elif p.dir.y < 0.5:
				tail = p
		var side: Vector3 = main_rotor.get("side", Vector3.ZERO)
		var mpush: float = main_rotor.get("push", 0.0)
		var tilt := rad_to_deg(atan2(side.length(), absf(mpush))) if mpush != 0.0 else 0.0
		var row := [
			t, v.throttle, v.steer, v.fly.x, v.fly.y, 1 if v.hovering else 0,
			rad_to_deg(v.angular_velocity.dot(b.y)), rad_to_deg(v.steer * 1.5), heading, pitch, roll,
			v.global_position.x, v.global_position.y, v.global_position.z, vel.x, vel.y, vel.z,
			vel.dot(flat_fwd), vel.dot(flat_right),
			mpush, side.x, side.z, tilt,
			tail.get("push", 0.0), used, v.charge,
		]
		file.store_line(",".join(row.map(func(x): return "%.4f" % x if x is float else str(x))))
	if t >= DURATION:
		file.close()
		print("RESULT flight_log: wrote %d ticks to %s" % [frame, ProjectSettings.globalize_path(out_path)])
		quit(0)
		return true
	return false
