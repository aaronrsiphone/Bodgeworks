extends RefCounted
## ForceModel: every physics tick, each part pushes on its body at its own position:
##   wheels     -> raycast suspension, drive, grip
##   propellers -> thrust, shared out by the control allocator (control_allocator.gd)
##   engines    -> a POWER budget that the wheels and propellers share
##   wings      -> lift and drag from the air flowing over them
##   everything -> buoyancy and drag when it is under water, and air drag
## Pushing at the part's position (not the middle) is what makes off-centre
## thrust turn you and heavy parts tip you.
##
## It holds the per-tick state of the wheels and propellers, and pushes on the body
## it's given. The player's controls (throttle, steer, brake, held buttons) and the
## battery charge come from the Vehicle.
##
## No class_name on purpose (see the gotcha in CLAUDE.md): use
## const ForceModel := preload("res://vehicle/force_model.gd").

const CELL := 1.0 # metres per grid cell
const LAYER_WORLD := 1 # ground, ramps, walls: what wheels ride on
const GRAVITY := 9.8
const PARK_SPEED := 0.5 # m/s: with no throttle, wheels hold still while the vehicle creeps slower than this
const AIR_DRAG := 0.4
const WATER_DRAG_UP := 300.0 # strong: stops bobbing and bouncing out
const WATER_DRAG_FORWARD := 40.0 # weak: so propellers can push you along
const WATER_DRAG_SIDE := 200.0 # like a keel: you carve turns instead of sliding sideways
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
# Flying about while hovering (the arrow keys): the flight computer picks a speed
# to go at, and leans the whole vehicle to get there, like a real helicopter or drone.
# With no arrows it aims for speed 0, so it holds still instead of drifting.
const FLY_SPEED := 6.0 # m/s, with an arrow held down
const MOVE_GAIN := 1.5 # how hard it works to reach that speed (per second)
const MAX_LEAN := 12.0 # degrees: the most it leans to speed up or slow down

const Allocator := preload("res://vehicle/control_allocator.gd")

var wheels: Array[Dictionary] = []
var thrusters: Array[Dictionary] = []
var wings: Array[Dictionary] = []
var engine_force := 0.0 # the most push all engines together give at a standstill (N)
var engine_power := 0.0 # how much push they can keep up as you go faster (W = N x m/s)
var has_seat := false
var hovering := false # true while the propellers are flying the vehicle (see _run_propellers)

## From the centre of mass to the cyclic rotors (vehicle frame), or ZERO if it has
## none. Hovering, it keeps THIS line upright instead of keeping the body flat: then
## the rotor is straight above the weight, as on a real helicopter, which hangs a
## little tilted when its rotor isn't exactly over the middle. (Keeping the body flat
## would need the rotor to tilt all the time to balance, and it would drift away.)
var _cyclic_arm := Vector3.ZERO
var _steer_angle := 0.0
var _lift_armed := false # hovering starts the first time you press W (or a wired propeller's button)
# Worked out in drive() and used again in push_rest() in the same tick.
var _powered := false
var _push_per_weight := 0.0
var _left_for_propellers := 0.0
var _delivered := 0.0


## Sorts the compiled parts into wheels, propellers and wings, and adds up the motors.
## main is the body the player drives (the seat's island); com is its centre of mass
## (wheels in front of it steer). Wheels keep working on whichever body they're on
## (a trailer still rolls and bounces), but only the main island's are driven,
## braked and steered, and only its propellers push: a piece that comes off stops
## being driven. Wings, buoyancy and drag work everywhere.
func setup(main: RigidBody3D, parts: Array[Dictionary], com: Vector3) -> void:
	# A recompile (a Detacher letting go) sets up again: start from scratch.
	wheels = []
	thrusters = []
	wings = []
	engine_force = 0.0
	engine_power = 0.0
	has_seat = false
	_cyclic_arm = Vector3.ZERO
	for p in parts:
		var def: Dictionary = p.def
		var mine: bool = p.body == main
		if def.has("wheel"):
			var w: Dictionary = def.wheel
			var wheel := {
				"id": p.id,
				"def": def,
				"button": p.button, # 0 = drives with W/S; 1-3 = drives only while that button is held
				"command": 0.0, # -1..1, what it's told to do this tick
				"drive": 0.0, # its share of the engine push this tick (N)
				"pos": p.pos,
					"body": p.body, # the rigid body this wheel hangs from
				"driven": mine, # on the main island: W/S, the brake and steering reach it
				"radius": float(w.radius),
				"travel": float(w.travel),
				"grip": float(w.get("grip", 1.0)),
				"steers": mine and p.pos.z < com.z - 0.1, # wheels in front of the middle steer
				"visual": p.visual,
				"spin": 0.0,
				"grounded": false,
				"hit": {},
				"ray_from": Vector3.ZERO,
				"spring": 0.0, "damper": 0.0, "peers": 1, # its suspension, tuned per body below
			}
			wheels.append(wheel)
			p["wheel"] = wheel
			continue
		if mine:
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
				# Cyclic: how far (degrees) it can tilt its push, like a helicopter's main rotor
				# tilting to keep level. Stored as the sine: the most sideways push per newton.
				p["cyclic"] = sin(deg_to_rad(float(def.thrust.get("cyclic", 0))))
				p["side"] = Vector3.ZERO # the tilted (sideways) part of its push this tick (N)
				thrusters.append(p)
		if def.has("wing"):
			p["area"] = float(def.wing.get("area", 1.0))
			p["lift"] = float(def.wing.get("lift", 1.0))
			p["stall"] = deg_to_rad(float(def.wing.get("stall", 15)))
			p["camber"] = float(def.wing.get("camber", 0.0))
			wings.append(p)

	for t in thrusters:
		if t.cyclic > 0.0:
			_cyclic_arm += (t.pos - com) * t.thrust
	if _cyclic_arm.length() < 0.1:
		_cyclic_arm = Vector3.ZERO # no tilting rotor, or one right at the middle: keep the body flat

	# Self-tuning suspension, one set per body: soft enough to soak up bumps, stiff
	# enough to carry that body's weight on its own wheels.
	var by_body := {}
	for w in wheels:
		if not by_body.has(w.body):
			by_body[w.body] = []
		by_body[w.body].append(w)
	for b in by_body:
		var group: Array = by_body[b]
		var load_per_wheel: float = b.mass * GRAVITY / group.size()
		var travel: float = group[0].travel
		var spring := load_per_wheel / (travel * 0.45)
		var damper := 2.0 * 0.5 * sqrt(spring * b.mass / group.size())
		for w in group:
			w.spring = spring
			w.damper = damper
			w.peers = group.size()


## True for a boat that can't move on land: no wheels, and every propeller is a water
## propeller (no push out of water).
func water_only() -> bool:
	if not wheels.is_empty() or thrusters.is_empty():
		return false
	for t in thrusters:
		if t.air > 0.0:
			return false
	return true


## First half of the tick: the power budget, and the wheels.
## v is the Vehicle (throttle, steer, brake, held, charge).
func drive(v: Node, body: RigidBody3D, delta: float) -> void:
	var forward := -body.global_basis.z
	var speed := body.linear_velocity.dot(forward)
	_powered = engine_power > 0.0 and has_seat and v.charge > 0.0 # flat battery = no push

	# Steering: less lock at high speed so you don't flip instantly.
	var max_steer := deg_to_rad(32.0) / (1.0 + absf(speed) * 0.06)
	_steer_angle = move_toward(_steer_angle, v.steer * max_steer, delta * 2.5)

	# --- The power budget ---
	# Power = push x speed. So the faster you go, the less push the engines can
	# give, and at some speed that push only just beats drag: that's your top speed.
	# At low speed the push is capped at engine_force so you don't launch off.
	var budget := 0.0
	if _powered:
		# Pushing against the way you're moving (braking with reverse) gets full push.
		var going_with := absf(speed) if signf(v.throttle) == signf(speed) else 0.0
		budget = minf(engine_force, engine_power / maxf(going_with, 0.1))

	# What each wheel is told to do (-1..1): W/S, or full power while its button is
	# held if it's wired. Wheels that aren't on the main island are told nothing: a
	# detached trailer isn't driven. Propellers are decided by _run_propellers.
	for w in wheels:
		w.command = _command(v, w) if w.driven else 0.0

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
		t.grip = lerpf(t.air, t.water, submerged_at(body, body.to_global(t.pos)))
	hovering = _can_hover(v, body)
	for t in thrusters:
		t.budget_weight = _budget_weight(v, t)
		weight_total += t.budget_weight
	_push_per_weight = budget / weight_total if weight_total > 0.0 else 0.0

	_delivered = 0.0 # push (N) that actually goes somewhere, added up below
	for w in wheels:
		w.drive = _push_per_weight * w.command if w.grounded else 0.0
		_delivered += absf(w.drive)
	_left_for_propellers = maxf(budget - _delivered, 0.0) if _powered else 0.0
	_apply_wheels(v, delta)


## Second half of the tick: propellers and wings. Returns the push (N) that went
## somewhere this tick (wheels and propellers), for the battery.
func fly(v: Node, body: RigidBody3D, delta: float) -> float:
	# Propellers: the control allocator shares the wanted push and turn between them.
	_delivered += _run_propellers(v, body, _push_per_weight if _powered else 0.0, _left_for_propellers, delta)
	_apply_wings()
	return _delivered


## Last of the tick: water (buoyancy and drag) and air drag, on every body.
func drag(_main: RigidBody3D, parts: Array[Dictionary]) -> void:
	var by_body := {}
	for p in parts:
		if not by_body.has(p.body):
			by_body[p.body] = []
		by_body[p.body].append(p)
	for b in by_body:
		_apply_water(b, by_body[b], b.to_global(b.center_of_mass))
		b.apply_central_force(-b.linear_velocity * b.linear_velocity.length() * AIR_DRAG)


## What a wheel is told to do this tick, -1..1: W/S, or, if it's wired to a button
## (1-3), flat out while that button is held and nothing otherwise.
func _command(v: Node, p: Dictionary) -> float:
	if p.button > 0:
		return 1.0 if v.held[p.button] else 0.0
	return v.throttle


## True while the propellers are flying the vehicle like a drone or a helicopter:
## they've been started (the first W, or a wired propeller's button), and together
## they can lift more than the vehicle weighs. Otherwise they're "driving" propellers
## that push it along (boats, planes, air sleds), and only help to steer.
func _can_hover(v: Node, body: RigidBody3D) -> bool:
	for t in thrusters:
		if t.button > 0 and v.held[t.button]:
			_lift_armed = true
	if v.throttle > 0.0:
		_lift_armed = true
	if not _lift_armed:
		return false
	var lift := 0.0
	for t in thrusters:
		var facing: Vector3 = t.basis * Vector3.FORWARD
		lift += t.thrust * t.grip * absf(facing.y)
	return lift >= body.mass * GRAVITY * HOVER_MARGIN


## A propeller's share of the motor power this tick (see the budget in drive()).
## Hovering: every propeller can be needed, so each counts as much as it can push.
## Driving: a wired one counts while its button is held. An unwired one counts while W/S
## are pressed, but only for the forwards part of its push: one pointing sideways or up
## doesn't push you along, so it doesn't take power away from the wheels.
func _budget_weight(v: Node, t: Dictionary) -> float:
	if hovering:
		return t.grip
	if t.button > 0:
		return t.grip if v.held[t.button] else 0.0
	if v.throttle == 0.0:
		return 0.0
	var facing: Vector3 = t.basis * Vector3.FORWARD
	return t.grip * absf(facing.z)


## Decides how hard every propeller pushes this tick and pushes. Returns the total
## push (N), for the battery. Nothing here asks "what kind of propeller is this?":
## the control allocator (control_allocator.gd) works it out from where each one is
## and which way it points. See "Propeller control allocation" in CLAUDE.md.
##   push_per_weight: each budget share's push (N), from the power budget
##   allowed: the most all the propellers together may push (what the wheels left)
func _run_propellers(v: Node, body: RigidBody3D, push_per_weight: float, allowed: float, delta: float) -> float:
	if thrusters.is_empty():
		return 0.0
	var up := body.global_basis.y
	var mass := body.mass
	var inertia := body.inertia
	var center_of_mass := body.center_of_mass
	var angular_velocity := body.angular_velocity
	var linear_velocity := body.linear_velocity
	var throttle: float = v.throttle
	var steer: float = v.steer
	var held: Array = v.held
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
	# Reversing (S held, not hovering) steers like a car or a boat backing up: hold A
	# and the nose swings right. That's what a swivelled propeller does when it pushes
	# backwards. So the wanted turn flips, and so does the tilt that makes it. (Asking
	# for a left turn while backing up made the solve flip the propeller to push
	# FORWARDS, because that turned it left: the sub drove forwards instead.)
	var backwards := -1.0 if not hovering and throttle < 0.0 else 1.0
	var spin_error := steer * backwards * TURN_RATE - spin_now if turning else 0.0
	var tilt_amount := clampf(spin_error * TURN_GAIN, -1.0, 1.0) * backwards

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
		# Upright means the body's up, or for a helicopter on a tilting rotor, the
		# line from its centre of mass to the rotor (see _cyclic_arm).
		var upright := up if _cyclic_arm == Vector3.ZERO else (body.global_basis * _cyclic_arm).normalized()
		# "Upright" leans a little the way it wants to speed up: towards where the
		# arrows say to fly, or against any drift. Its push then tips with it.
		var ahead := -body.global_basis.z
		ahead.y = 0.0
		ahead = ahead.normalized() if ahead.length() > 0.1 else Vector3.FORWARD
		var fly_y := clampf(v.fly.y + (throttle if any_wired else 0.0), -1.0, 1.0) # wired: W/S fly forwards/back too
		var speed_wanted: Vector3 = (ahead * fly_y + ahead.cross(Vector3.UP) * v.fly.x) * FLY_SPEED
		var speed_now := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		var speed_up: Vector3 = ((speed_wanted - speed_now) * MOVE_GAIN).limit_length(GRAVITY * tan(deg_to_rad(MAX_LEAN)))
		var target_up: Vector3 = (Vector3.UP * GRAVITY + speed_up).normalized()
		var lean := upright.cross(target_up) # the hinge it needs to turn round
		var wobble := angular_velocity - upright * angular_velocity.dot(upright)
		var heft := (inertia.x + inertia.z) * 0.5
		var level := body.global_basis.inverse() * ((lean * LEVEL_GAIN - wobble * LEVEL_DAMPING) * heft)
		want[Allocator.TX] = level.x
		want[Allocator.TZ] = level.z
		weight[Allocator.TX] = W_LEVEL
		weight[Allocator.TZ] = W_LEVEL

	# --- Each propeller: aim it, then its column, limits and preferred push ---
	# A propeller with "cyclic" (a main rotor) also gets two TILT columns: a push at
	# right angles to its own, up to cyclic x its strength. It sits above the centre of
	# mass, so tilting its push turns the vehicle: that's how ONE rotor keeps level,
	# where a drone pushes harder on one side instead. Propellers without cyclic get
	# no extra columns, so they work exactly as before.
	var free: Array[Dictionary] = [] # the ones the allocator decides
	var tilts := [] # [{"t", "e" (the tilt direction), "col"}]
	var cols := []
	var lo := PackedFloat64Array()
	var hi := PackedFloat64Array()
	var prefer := PackedFloat64Array()
	var scale := PackedFloat64Array()
	var forward_wanted := 0.0
	var side_wanted := 0.0
	for t in thrusters:
		var aim := _aim_propeller(t, center_of_mass, tilt_amount)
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
		t["col"] = cols.size()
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
		if t.cyclic > 0.0:
			var across: Vector3 = t.dir.cross(Vector3.FORWARD if absf(t.dir.z) < 0.9 else Vector3.RIGHT).normalized()
			for e: Vector3 in [across, t.dir.cross(across).normalized()]:
				tilts.append({"t": t, "e": e, "col": cols.size()})
				cols.append(Allocator.column(e, t.pos - center_of_mass))
				# As far as it can really tilt while holding the vehicle up (see the limit below).
				var most: float = tan(asin(t.cyclic)) * minf(cap, mass * GRAVITY)
				lo.append(-most)
				hi.append(most)
				scale.append(maxf(cap, 1.0))
				prefer.append(0.0)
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
	for t in free:
		total += absf(u[t.col])
	var cut := minf(1.0, allowed / total) if total > 0.0 else 0.0
	for t in free:
		t.push = u[t.col] * cut
		t.side = Vector3.ZERO
	for k in tilts:
		k.t.side += k.e * u[k.col] * cut
	for t in free:
		if t.cyclic > 0.0:
			# It can only tilt so far: the sideways part is at most tan(cyclic) x its push.
			t.side = t.side.limit_length(absf(t.push) * tan(asin(t.cyclic)))

	var delivered := 0.0
	for t in thrusters:
		if not t.in_solve:
			t.push *= cut
		if t.cyclic > 0.0 and t.side != Vector3.ZERO and t.push > 0.0:
			# Tilt the rotor's look the way it's pushing, so you can see it work.
			t.root.basis = Basis(Quaternion(t.dir, (t.dir * t.push + t.side).normalized())) * t.root.basis
			body.apply_force(body.global_basis * (t.dir * t.push + t.side), body.to_global(t.pos) - body.global_position)
		else:
			body.apply_force(body.global_basis * t.dir * t.push, body.to_global(t.pos) - body.global_position)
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
## The allocator then sees the tilted direction, so the tilt is part of the sum.
func _aim_propeller(t: Dictionary, center_of_mass: Vector3, turn: float) -> Basis:
	var facing: Vector3 = t.basis * Vector3.FORWARD
	# "around" is sideways round the middle (seen from above, anticlockwise), so
	# pushing that way turns the vehicle left.
	var from_middle: Vector3 = t.pos - center_of_mass
	from_middle.y = 0.0
	var around := Vector3.UP.cross(from_middle).normalized() if from_middle.length() > 0.1 else Vector3.ZERO
	var tilt := around * sin(t.swivel * turn)
	# (Flying forwards while hovering is done by leaning the whole vehicle: see the
	# level row in _run_propellers. Propellers only tilt to turn.)
	# Only the part of the tilt across its facing moves it. Its length is the sine
	# of the angle to tip by, so a 30° "steer" really tips it 30°.
	tilt -= facing * tilt.dot(facing)
	var amount := tilt.length()
	if amount < 1e-4:
		return t.basis
	var angle := asin(minf(amount, 1.0))
	var aimed := facing * cos(angle) + tilt / amount * sin(angle)
	return Basis(Quaternion(facing, aimed)) * t.basis


## Casts the wheel's suspension ray. Returns the hit (empty if the wheel is in the air).
func _wheel_ray(w: Dictionary) -> Dictionary:
	var body: RigidBody3D = w.body
	var up := body.global_basis.y
	var from := body.to_global(w.pos) + up * 0.5 # start a bit high so we still hit after a hard landing
	var reach: float = 0.5 + w.radius + w.travel
	var query := PhysicsRayQueryParameters3D.create(from, from - up * reach)
	query.collision_mask = LAYER_WORLD # wheels ride on the ground, never on crates
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	w.hit = hit
	w.ray_from = from
	return hit


## Each wheel's w.drive is its share of the engine push (N), set in drive(). Every
## wheel pushes on the body it hangs from: a trailer's wheels still carry it.
func _apply_wheels(v: Node, delta: float) -> void:
	if wheels.is_empty():
		return

	for w in wheels:
		var body: RigidBody3D = w.body
		var mass_per_wheel: float = body.mass / w.peers
		var up := body.global_basis.y
		var com_global := body.to_global(body.center_of_mass)
		var creep := body.linear_velocity.dot(-body.global_basis.z) # this body's speed forwards (m/s)
		var hit: Dictionary = w.hit # cast at the start of this tick
		var from: Vector3 = w.ray_from
		var dist_from_mount: float = w.radius + w.travel
		if w.grounded:
			dist_from_mount = from.distance_to(hit.position) - 0.5
			var contact: Vector3 = hit.position
			var normal: Vector3 = hit.normal
			var point_vel := body.linear_velocity + body.angular_velocity.cross(contact - com_global)

			# Suspension spring + damper.
			var compression: float = w.radius + w.travel - dist_from_mount
			var load := maxf(w.spring * compression - w.damper * point_vel.dot(up), 0.0)
			body.apply_force(up * load, contact - body.global_position)

			# Tyre: drive forwards, grip sideways, limited by how hard it's pressed down.
			var fwd := (-body.global_basis.z).rotated(up, _steer_angle if w.steers else 0.0)
			fwd = (fwd - normal * fwd.dot(normal)).normalized()
			var right := fwd.cross(normal)
			var v_long := point_vel.dot(fwd)
			var v_side := point_vel.dot(right)

			var long_force: float = w.drive - v_long * 15.0 # rolling resistance
			if v.brake and w.driven:
				long_force = -v_long * mass_per_wheel / delta * 0.5
			elif w.command == 0.0 and w.driven and absf(creep) < PARK_SPEED:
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
			body.apply_force(tyre, axle - body.global_position)

			w.spin -= v_long / w.radius * delta
		elif w.command != 0.0 and engine_power > 0.0 and has_seat:
			w.spin -= w.command * 20.0 * delta # spin in the air for fun

		# Wheel visuals follow the suspension, steering and rolling.
		var vis: Node3D = w.visual
		vis.position = w.pos - Vector3.UP * (dist_from_mount - w.radius)
		vis.basis = Basis(Vector3.UP, _steer_angle if w.steers else 0.0) * Basis(Vector3.RIGHT, w.spin)


## Wings: lift and drag from the air flowing over each wing, pushed at the wing's
## own position, on whichever body it's on. So wings in front of the middle lift
## the nose, wings at the back (a tail) keep the nose pointing where you're going,
## like the feathers on a dart.
func _apply_wings() -> void:
	for wg in wings:
		var body: RigidBody3D = wg.body
		var com_global := body.to_global(body.center_of_mass)
		var at := body.to_global(wg.pos)
		# Air only: under water the wing just acts like any other part (water drag).
		var dry := 1.0 - submerged_at(body, at)
		# How fast this wing moves through the air. Spinning counts too, so a
		# wing far from the middle feels more wind when you roll or pitch.
		var vel := body.linear_velocity + body.angular_velocity.cross(at - com_global)
		var speed := vel.length()
		if dry <= 0.0 or speed < 0.5:
			continue
		var flow_dir := vel / speed # the way the wing moves (the air comes the other way)
		var normal: Vector3 = body.global_basis * (wg.basis * Vector3.UP) # wings lie flat: up is out of the wing
		# Angle of attack: how steeply the air hits the wing from below (+) or above (-).
		var alpha := asin(clampf(-flow_dir.dot(normal), -1.0, 1.0))
		var cl: float = lift_coefficient(alpha, wg.stall, wg.camber) * wg.lift
		# A flat board pushed sideways through the air has lots of drag (sin^2 part).
		var cd: float = WING_DRAG + WING_INDUCED * cl * cl + sin(alpha) * sin(alpha)
		var q: float = 0.5 * AIR_DENSITY * speed * speed * wg.area * dry # "wind pressure" on this wing
		# Lift is at right angles to the airflow, on the wing's "up" side.
		var lift_dir := normal - flow_dir * normal.dot(flow_dir)
		var force: Vector3 = -flow_dir * q * cd
		if lift_dir.length_squared() > 1e-6:
			force += lift_dir.normalized() * q * cl
		body.apply_force(force, at - body.global_position)


## How much lift a wing makes at a given angle of attack (radians).
## Rises in a straight line, until the stall angle: there the air stops
## following the wing and most of the lift suddenly goes away.
## camber is the lift it makes when perfectly level (a curved wing lifts even when flat).
static func lift_coefficient(alpha: float, stall: float, camber: float) -> float:
	if absf(alpha) <= stall:
		return camber + WING_SLOPE * alpha
	return WING_STALLED * sin(2.0 * alpha)


## How much of a part this tall, centred at this point, is under water: 0 (dry) to 1 (fully under).
## `waters` is the list of water nodes, if you already have it (it saves looking them up).
static func submerged_at(node: Node, point: Vector3, height := CELL, waters: Array = []) -> float:
	var most := 0.0
	if waters.is_empty():
		waters = node.get_tree().get_nodes_in_group("water")
	for water in waters:
		var depth: float = water.depth_at(point) # how far below the surface the point is
		most = maxf(most, clampf(depth / height + 0.5, 0.0, 1.0))
	return most


func _apply_water(body: RigidBody3D, parts: Array, com_global: Vector3) -> void:
	var waters := body.get_tree().get_nodes_in_group("water")
	if waters.is_empty():
		return
	for p in parts:
		# One point for most parts, lots of little blocks for big ones (see AssemblyCompiler.add_boxes).
		for f in p.floats:
			var at := body.to_global(p.pos + f.at)
			var submerged := submerged_at(body, at, f.height, waters)
			if submerged <= 0.0:
				continue
			var lift: float = p.buoyancy * f.share * GRAVITY * submerged
			var point_vel := body.linear_velocity + body.angular_velocity.cross(at - com_global)
			var v := body.global_basis.inverse() * point_vel # velocity in the vehicle's own directions
			# Each cell of a big part drags like a whole small part, so a big hull
			# is as hard to shove through the water as that many blocks.
			var drag := body.global_basis * Vector3(v.x * WATER_DRAG_SIDE, v.y * WATER_DRAG_UP, v.z * WATER_DRAG_FORWARD)
			body.apply_force(Vector3.UP * lift - drag * submerged * f.share * p.cells, at - body.global_position)
