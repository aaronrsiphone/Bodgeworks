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
# Tipped further over than this, wheels can't stand on the ground any more (a cosine:
# 0.34 is about 70 degrees). Up to it, the wheel's line gets longer as the vehicle tips,
# so the rear tyres keep holding a wheelie up (see _wheel_ray).
const TILT_MOST := 0.34
# The most motor push one wheel may get, in "fair shares" (the push shared by every
# driven wheel). Wheels in the air give their push to the ones on the ground, so a
# wheelie throws the front wheels' push onto the back ones (2 shares each: the fun
# wheelie). But with only one tyre left on the ground it got 4 shares, pushed one side
# of the truck far harder than the other and steered it over onto its side.
const WHEEL_SHARE_MOST := 2.0
# The wheelie limiter, like a rider easing off the throttle (see _wheelie_fade). With
# the wheels holding on all the way up a wheelie, a strong truck went right over onto
# its roof, so: when the nose is about to lift more than WHEELIE_MOST degrees above
# the ground under the tyres, the push cuts out, and it comes back once the nose has
# dropped below WHEELIE_DOWN. Bigger WHEELIE_MOST = bigger wheelies (and more flips).
const WHEELIE_MOST := 45.0
const WHEELIE_DOWN := 35.0
const WHEELIE_LOOKAHEAD := 0.4 # seconds: how far ahead it looks at the nose coming up
const WHEELIE_EASE := 8.0 # how fast the push fades out and back in (per second: 8 = in 1/8 s)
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
# The bike rider (_balance): how hard it pulls the bike to the lean it wants, how
# much it stops it wobbling, the most it leans into a corner, and past what lean
# (lying down) it gives up. BIKE_HEIGHT is roughly how high the weight is.
const BIKE_GAIN := 120.0
const BIKE_DAMPING := 22.0
const BIKE_LEAN := 35.0 # degrees
const BIKE_GIVE_UP := 70.0 # degrees
const BIKE_HEIGHT := 0.8 # metres
const W_LEVEL := 100.0 # stay level (hover only)
const W_HEIGHT := 10.0 # hold the height, or climb as asked (hover only)
const W_TURN := 1.0 # turn as fast as A/D ask (and stop turning when let go, in hover)
const W_SIDE := 10.0 # don't shove the vehicle sideways while turning (worse than turning slowly)
const HOVER_TURN_WEIGHT := 4.0 # hovering, turning matters this many times more (a tail rotor has nothing else to do)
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
## Hovering, the air pushes back against spinning round: a steady turn needs a steady
## push from the tail rotor, as on a real helicopter (per second: bigger = more drag).
const YAW_DRAG := 1.0
## Flying forwards, A/D turn only as fast as leaning can swing the flight path round
## (like a car's steering lock): this share of the lean goes on turning, the rest on
## speeding up. Turning faster than that just skids sideways.
const TURN_LEAN_SHARE := 0.7
const SHOVE_TIME := 0.5 # seconds: how slowly it follows the tail rotor's sideways push (see _shove)
const ROTOR_SPIN := 15.0 # how fast rotors spin round (looks only, radians per second) while hovering

# The flight computer for planes ("flying": in the air, held up by curved wings).
# It moves the wings a little, like ailerons, elevator and rudder (see _fly_surfaces).
## It counts as flying when its curved wings, flat, could hold up this share of its
## weight at the speed it's going (and no wheel is on the ground). Below LAND_SHARE it stops.
const FLY_SHARE := 0.6
const LAND_SHARE := 0.4
const SURFACE_LIFT := 0.5 # the most each wing can change its lift by (in lift coefficient)
const BANK_ANGLE := 30.0 # degrees: how far A/D bank it over to turn
const ROLL_GAIN := 40.0 # how hard it rolls towards that bank (per s²; big, because long wings resist rolling)
const ROLL_DAMPING := 5.0 # stops it wobbling as it rolls (per s)
const PLANE_CLIMB := 4.0 # m/s: how fast the arrows climb or dive (up arrow = nose down, like a stick)
const TAKEOFF_CLIMB := 12.0 # m: after take-off it climbs this high, then holds its height
const HEIGHT_GAIN := 0.5 # how hard it gets back to the height it's holding (per s)
const PITCH_GAIN := 40.0 # how hard it points the climb where it should be (per s²; big, because the tail fights it)
const PITCH_DAMPING := 8.0 # stops the nose bobbing (per s)
const PITCH_TRIM := 20.0 # how fast it learns how much "up elevator" level flight needs (per s²)
const TRIM_MOST := 40.0 # the most trim it learns (per s²)
const SLIP_GAIN := 8.0 # how hard the rudder keeps the nose pointing into the airflow (per s²)
const YAW_DAMPING := 4.0 # stops the nose swinging (per s)
const SAFE_SPEED := 14.0 # m/s: slower than this it won't climb; it lowers the nose to speed up

const Allocator := preload("res://vehicle/control_allocator.gd")

var wheels: Array[Dictionary] = []
var thrusters: Array[Dictionary] = []
var wings: Array[Dictionary] = []
var engine_force := 0.0 # the most push all engines together give at a standstill (N)
var engine_power := 0.0 # how much push they can keep up as you go faster (W = N x m/s)
var diff_lock := false # a motor with "diff_lock" (the Tractor Cab's): see _share_traction
var has_seat := false
## A bike: the driven wheels are all in one line, front to back, so nothing holds
## it up sideways. The seat's rider balances it instead (see _balance).
var balances := false
var hovering := false # true while the propellers are flying the vehicle (see _run_propellers)
var flying := false # true while curved wings hold it up and the flight computer flies it (see _fly_surfaces)
var turn_wanted := 0.0 # the turning speed the turn controller is aiming for (radians per second, + = left)
var hold_height := 0.0 # flying: the height it holds when the arrows are let go
var _pitch_trim := 0.0 # flying: the steady "up elevator" level flight needs, learned as it goes

## From the centre of mass to the cyclic rotors (vehicle frame), or ZERO if it has
## none. Hovering, it keeps THIS line upright instead of keeping the body flat: then
## the rotor is straight above the weight, as on a real helicopter, which hangs a
## little tilted when its rotor isn't exactly over the middle. (Keeping the body flat
## would need the rotor to tilt all the time to balance, and it would drift away.)
var _cyclic_arm := Vector3.ZERO
## Last tick's sideways shove from the propellers that don't tilt (a tail rotor), in
## the world's directions (N). A helicopter leans a little against it, the way a real
## one hangs slightly tilted in a hover; without that it drifted off sideways.
var _shove := Vector3.ZERO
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
	diff_lock = false
	has_seat = false
	balances = false
	_cyclic_arm = Vector3.ZERO
	for p in parts:
		var def: Dictionary = p.def
		var mine: bool = p.body == main
		if def.has("wheel"):
			var w: Dictionary = def.wheel
			var axle: Vector3 = p.pos + PartCatalog.wheel_origin(def)
			var wheel := {
				"id": p.id,
				"def": def,
				"button": p.button, # 0 = drives with W/S; 1-3 = drives only while that button is held
				"command": 0.0, # -1..1, what it's told to do this tick
				"drive": 0.0, # its share of the engine push this tick (N)
				"pos": axle,
				"body": p.body, # the rigid body this wheel hangs from
				"driven": mine, # on the main island: W/S, the brake and steering reach it
				"radius": float(w.radius),
				"travel": float(w.travel),
				"grip": float(w.get("grip", 1.0)),
				"curb_probes": w.get("curb_probes", []),
				"steers": mine and axle.z < com.z - 0.1, # wheels in front of the middle steer
				"visual": p.visual,
				"spin": 0.0,
				"grounded": false,
				"hit": {},
				"ray_from": Vector3.ZERO,
				"ground_normal": Vector3.UP,
				"wheelie": 1.0, "wheelie_cut": false, # the wheelie limiter (see _wheelie_fade)
				"spring": 0.0, "damper": 0.0, "peers": 1, # its suspension, tuned per body below
				"can_push": 0.0, # the most forwards push its tyre could grip last tick (N): see _share_traction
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
				diff_lock = diff_lock or bool(def.engine.get("diff_lock", false))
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
				# Torque: a spinning rotor twists the body the other way, this many N·m per N
				# of push (metres). A helicopter's tail rotor is there to cancel it. Drones
				# don't need it: their rotors come in pairs spinning opposite ways.
				p["torque"] = float(def.thrust.get("torque", 0.0))
				p["spin_dir"] = 1.0 # which way its look spins (the way it last pushed)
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

	# A bike: two or more driven wheels, all in one line front to back.
	var driven := wheels.filter(func(w: Dictionary) -> bool: return w.driven)
	if has_seat and driven.size() >= 2:
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for w: Dictionary in driven:
			lo = Vector2(minf(lo.x, w.pos.x), minf(lo.y, w.pos.z))
			hi = Vector2(maxf(hi.x, w.pos.x), maxf(hi.y, w.pos.z))
		balances = hi.x - lo.x < 0.3 and hi.y - lo.y > 0.5

	# Self-tuning suspension, one set per body: soft enough to soak up bumps, stiff
	# enough to carry that body's weight on its own wheels.
	var by_body := {}
	for w in wheels:
		if not by_body.has(w.body):
			by_body[w.body] = []
		by_body[w.body].append(w)
	for b in by_body:
		var group: Array = by_body[b]
		# Only vehicles that mix tyre sizes (a tractor) get load-based springs; a set of
		# matching wheels keeps its equal springs, so every older vehicle drives as before.
		var mixed := false
		for w in group:
			if not is_equal_approx(w.travel, group[0].travel):
				mixed = true
		var shares: Array = _wheel_loads(group, b.center_of_mass) if mixed else _equal_loads(group.size())
		for i in group.size():
			var w: Dictionary = group[i]
			# Each wheel's spring is sized for the weight IT carries (mixed tyres: from
			# where the centre of mass sits between them), so every wheel sags by 45% of
			# its own travel and the body sits level. Equal springs let the wheels
			# nearest the weight squat: a tractor with its weight over the back leaned back.
			var load: float = shares[i] * b.mass * GRAVITY
			w.spring = load / (w.travel * 0.45)
			w.damper = sqrt(w.spring * b.mass * shares[i])
			w.peers = group.size()


static func _equal_loads(n: int) -> Array:
	var shares: Array = []
	shares.resize(n)
	shares.fill(1.0 / n)
	return shares


## How much of the weight each wheel carries (fractions that add up to 1), from where
## the centre of mass is between them. Starts from an equal share and moves weight
## towards the wheels nearest the centre of mass, the smallest change that balances
## the vehicle. With the centre of mass in the middle of the wheels everything is an
## equal share, so ordinary vehicles don't change.
static func _wheel_loads(group: Array, com: Vector3) -> Array:
	var n := group.size()
	var shares: Array = []
	shares.resize(n)
	shares.fill(1.0 / n)
	if n < 2:
		return shares
	var mx := 0.0
	var mz := 0.0
	for w in group:
		mx += w.pos.x
		mz += w.pos.z
	mx /= n
	mz /= n
	var sxx := 0.0
	var sxz := 0.0
	var szz := 0.0
	for w in group:
		sxx += (w.pos.x - mx) * (w.pos.x - mx)
		sxz += (w.pos.x - mx) * (w.pos.z - mz)
		szz += (w.pos.z - mz) * (w.pos.z - mz)
	var det := sxx * szz - sxz * sxz
	var ex := com.x - mx
	var ez := com.z - mz
	var a := 0.0
	var c := 0.0
	if det > 0.01 * maxf(sxx * szz, 0.0001):
		a = (ex * szz - ez * sxz) / det
		c = (ez * sxx - ex * sxz) / det
	elif sxx > 0.01:
		a = ex / sxx # wheels all in one line across: only side to side
	elif szz > 0.01:
		c = ez / szz # wheels all in one line along: only front to back
	var total := 0.0
	for i in n:
		var w: Dictionary = group[i]
		# Never let a wheel carry (almost) nothing, or its spring would be silly soft.
		shares[i] = maxf(1.0 / n + a * (w.pos.x - mx) + c * (w.pos.z - mz), 0.25 / n)
		total += shares[i]
	for i in n:
		shares[i] /= total
	return shares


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

	# No wheel gets more than WHEEL_SHARE_MOST fair shares, however few are on the
	# ground. What it can't take is left for the propellers (or not used).
	var driven := 0
	for w in wheels:
		if w.command != 0.0:
			driven += 1
	var wheel_most := budget / driven * WHEEL_SHARE_MOST if driven > 0 else 0.0

	_delivered = 0.0 # push (N) that actually goes somewhere, added up below
	for w in wheels:
		w.drive = _push_per_weight * w.command if w.grounded else 0.0
		w.drive = clampf(w.drive, -wheel_most, wheel_most) * _wheelie_fade(w, delta)
		_delivered += absf(w.drive)
	if diff_lock:
		_share_traction()
	_left_for_propellers = maxf(budget - _delivered, 0.0) if _powered else 0.0
	_apply_wheels(v, delta)
	if balances and not hovering and not flying:
		_balance(body)


## The rider on a bike (`balances`): a turn round the bike's own front-to-back line
## that keeps it upright, or leant into a turn just enough for the corner (the
## lean where gravity and the turn balance: tan(lean) = speed x turn rate / g),
## the way a real rider does it. Stopped, it stands up straight, as if the rider
## put a foot down. Numbers: BIKE_* at the top.
func _balance(body: RigidBody3D) -> void:
	var forward := -body.global_basis.z
	forward.y = 0.0
	if forward.length() < 0.3: # pointing straight up or down: nothing to balance
		return
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	var up := body.global_basis.y
	var lean := atan2(up.dot(right), up.dot(Vector3.UP)) # + = leaning right
	if absf(lean) > deg_to_rad(BIKE_GIVE_UP): # lying on its side: R stands it up
		return
	var speed := body.linear_velocity.dot(forward)
	var turning := body.angular_velocity.dot(Vector3.UP) # + = turning left
	var wanted := clampf(-atan(speed * turning / GRAVITY), -deg_to_rad(BIKE_LEAN), deg_to_rad(BIKE_LEAN))
	var roll_rate := body.angular_velocity.dot(forward)
	var heft := body.inertia.z + body.mass * BIKE_HEIGHT * BIKE_HEIGHT # roll inertia round the tyres
	body.apply_torque(forward * heft * (BIKE_GAIN * (wanted - lean) - BIKE_DAMPING * roll_rate))


## A tractor's diff lock (a motor with "diff_lock": true, like the Tractor Cab's):
## push an AXLE can't grip (the light front tyres while a tractor hauls) goes to the
## axles that can (the big rear tyres, pressed down hard), instead of being lost in
## wheelspin. An axle is the wheels on one body level with each other front to back;
## its grip is from last tick: how hard each tyre was pressed down x its "grip", added
## up. Only push over an axle's grip moves, and only to axles pushing the same way with
## grip to spare, so the total never changes. Left and right on an axle always share
## equally: moving push sideways (from a lifted inside tyre to the outside one) changes
## how things corner. Only motors with a diff lock do this: on a light car with tiny
## front tyres the extra usable push made it take corners faster and roll over, so
## ordinary cars keep sharing equally, as they always have.
func _share_traction() -> void:
	for way in [-1.0, 1.0]:
		var axles := {} # [body, z in cm] -> {"wheels", "drive" (N), "grip" (N)}
		for w in wheels:
			if signf(w.drive) != way:
				continue
			var key := [w.body, roundi(w.pos.z * 100.0)]
			if not axles.has(key):
				axles[key] = {"wheels": [], "drive": 0.0, "grip": 0.0}
			axles[key].wheels.append(w)
			axles[key].drive += absf(w.drive)
			axles[key].grip += w.can_push
		var extra := 0.0 # push over the grip of the axles that are slipping
		var spare := 0.0 # grip left over on the others
		for a in axles.values():
			extra += maxf(a.drive - a.grip, 0.0)
			spare += maxf(a.grip - a.drive, 0.0)
		var moved := minf(extra, spare)
		if moved <= 0.0:
			continue
		for a in axles.values():
			var d: float = a.drive
			if d > a.grip:
				d -= (d - a.grip) * moved / extra
			else:
				d += (a.grip - d) * moved / spare
			for w in a.wheels:
				w.drive = d / a.wheels.size() * way


## The wheelie limiter, like a rider easing off the throttle: when the nose is about
## to lift past WHEELIE_MOST degrees, this wheel's push cuts out, and it comes back once
## the nose is down below WHEELIE_DOWN again. 1 = full push, 0 = none. Pushing forwards
## lifts the nose; reversing lifts the tail, so that's the angle then.
func _wheelie_fade(w: Dictionary, delta: float) -> float:
	if w.grounded and w.drive != 0.0:
		var body: RigidBody3D = w.body
		var nose := (-body.global_basis.z).dot(w.ground_normal) * signf(w.drive)
		var lift := rad_to_deg(asin(clampf(nose, -1.0, 1.0)))
		# How fast the nose is coming up (degrees per second): look a moment ahead,
		# or a truck spinning up fast goes over before the push has died away.
		var rate := rad_to_deg(body.angular_velocity.dot(body.global_basis.x)) * signf(w.drive)
		if lift + maxf(rate, 0.0) * WHEELIE_LOOKAHEAD > WHEELIE_MOST:
			w.wheelie_cut = true
		elif lift < WHEELIE_DOWN:
			w.wheelie_cut = false
	# Ease the push off and back on over a moment, not all at once.
	w.wheelie = move_toward(w.wheelie, 0.0 if w.wheelie_cut else 1.0, delta * WHEELIE_EASE)
	return w.wheelie


## Second half of the tick: propellers and wings. Returns the push (N) that went
## somewhere this tick (wheels and propellers), for the battery.
func fly(v: Node, body: RigidBody3D, delta: float) -> float:
	flying = _can_fly(body)
	# Propellers: the control allocator shares the wanted push and turn between them.
	_delivered += _run_propellers(v, body, _push_per_weight if _powered else 0.0, _left_for_propellers, delta)
	_apply_wings(v, body, delta)
	return _delivered


## True while a plane is flying: off the ground, and going fast enough that its curved
## wings could hold up most of its weight (FLY_SHARE; it stops below LAND_SHARE, so it
## doesn't flick on and off). Then the flight computer flies it with its wings, and
## the propellers just push. Flat wings don't count: a car with fins jumping off a
## ramp isn't flying.
func _can_fly(body: RigidBody3D) -> bool:
	if hovering or not has_seat or wings.is_empty():
		return false
	for w in wheels:
		if w.driven and w.grounded:
			return false
	var speed2 := body.linear_velocity.length_squared()
	var held_up := 0.0
	for wg in wings:
		if wg.body == body:
			held_up += 0.5 * AIR_DENSITY * speed2 * wg.area * wg.lift * wg.camber
	var share := held_up / (body.mass * GRAVITY)
	if not flying and share >= FLY_SHARE:
		# Just took off: climb a bit, then hold that height.
		hold_height = body.global_position.y + TAKEOFF_CLIMB
		_pitch_trim = 0.0
	return share >= (LAND_SHARE if flying else FLY_SHARE)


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
	# Flying a plane, propellers don't steer: the wings do (see _fly_surfaces).
	var turning := hovering or (steer != 0.0 and not flying)
	var turn_rate := TURN_RATE
	if hovering:
		# Flying forwards, turn no faster than leaning can swing the flight path round
		# (sideways push needed = speed x turn rate). Otherwise it skids sideways.
		var flat_speed := Vector2(linear_velocity.x, linear_velocity.z).length()
		var lean_push := GRAVITY * tan(deg_to_rad(MAX_LEAN)) * TURN_LEAN_SHARE
		turn_rate = minf(TURN_RATE, lean_push / maxf(flat_speed, 0.1))
	# Reversing (S held, not hovering) steers like a car or a boat backing up: hold A
	# and the nose swings right. That's what a swivelled propeller does when it pushes
	# backwards. So the wanted turn flips, and so does the tilt that makes it. (Asking
	# for a left turn while backing up made the solve flip the propeller to push
	# FORWARDS, because that turned it left: the sub drove forwards instead.)
	var backwards := -1.0 if not hovering and throttle < 0.0 else 1.0
	turn_wanted = steer * backwards * turn_rate if turning else 0.0
	var spin_error := turn_wanted - spin_now if turning else 0.0
	var tilt_amount := clampf(spin_error * TURN_GAIN, -1.0, 1.0) * backwards

	# --- What we want: forces and torques, in the vehicle's own directions ---
	var want := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	var weight := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	if hovering:
		# The air drags against spinning round (pushed on the body at the end). The
		# turn row asks for that much extra, so turns stay as fast as before.
		body.apply_torque(-up * spin_now * inertia.y * YAW_DRAG)
	if turning:
		want[Allocator.TY] = inertia.y * YAW_GAIN * spin_error
		if hovering:
			want[Allocator.TY] += inertia.y * YAW_DRAG * spin_now
		# Hovering, the tail rotor's sideways shove is leant against (see _shove), so
		# turning can count for more without it drifting off.
		weight[Allocator.TY] = W_TURN * (HOVER_TURN_WEIGHT if hovering else 1.0)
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
		var target_up: Vector3 = (Vector3.UP * GRAVITY + speed_up - _shove / mass).normalized()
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
		var col := Allocator.column(t.dir, t.pos - center_of_mass)
		if t.torque != 0.0:
			# Its spin twists the body the other way: the solve sees that, so the
			# others (the tail rotor) cancel it.
			col[Allocator.TX] -= t.torque * t.dir.x
			col[Allocator.TY] -= t.torque * t.dir.y
			col[Allocator.TZ] -= t.torque * t.dir.z
		cols.append(col)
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
		if t.torque != 0.0:
			body.apply_torque(body.global_basis * (-t.torque * t.dir * t.push))
		delivered += absf(t.push)
		if t.has("spinner"):
			if absf(t.push) > 1.0:
				t.spin_dir = signf(t.push)
			if hovering and _powered:
				# Real rotors run at one speed and change their blades' angle, so a
				# tail rotor that's only just pushing still spins.
				t.spinner.rotate_z(t.spin_dir * ROTOR_SPIN * delta)
			else:
				t.spinner.rotate_z(t.push / maxf(t.thrust, 1.0) * delta * 25.0)
	# The tail rotor's sideways shove, for the lean next tick (helicopters only: see _shove).
	# Smoothed over about half a second: it's the steady push that needs leaning
	# against, and following it tick by tick made the tail rotor shudder.
	var shove := Vector3.ZERO
	if hovering and _cyclic_arm != Vector3.ZERO:
		for t in thrusters:
			if t.cyclic == 0.0:
				shove += body.global_basis * t.dir * t.push
		shove.y = 0.0
	_shove = _shove.lerp(shove, minf(delta / SHOVE_TIME, 1.0))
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


## A wheel has no solid tyre touching the ground: it shoots an invisible line out of
## the bottom of the vehicle, from just above where it's bolted on (the "mount"), to
## find the ground. Returns the hit (empty = in the air), with
## "suspension_distance": how far the axle sits below the mount (radius + travel =
## the spring all the way out, radius = squashed all the way in).
##
## The line points out of the VEHICLE's bottom, so it tips when the vehicle tips. In
## a wheelie the rear tyres still sit on the ground, but the slanted line has further
## to go to reach it: so the line gets longer as the vehicle tips (up to TILT_MOST),
## and the distance is worked out from where the round tyre really touches. With a
## fixed-length line the rear wheels "let go" at about 32° of wheelie, the truck
## fell back on its springs, and they kicked its nose back down.
func _wheel_ray(w: Dictionary) -> Dictionary:
	var body: RigidBody3D = w.body
	var up := body.global_basis.y
	var mount := body.to_global(w.pos)
	var from := mount + up * 0.5 # start a bit high so we still hit after a hard landing
	w.ray_from = from
	w.hit = {}
	# 1 standing level, less as it tips over. Lying on its side, wheels can't touch.
	var level := up.dot(Vector3.UP)
	if level < TILT_MOST:
		return w.hit
	var reach: float = 0.5 + w.travel + w.radius / level
	var query := PhysicsRayQueryParameters3D.create(from, from - up * reach)
	query.collision_mask = LAYER_WORLD # wheels ride on the ground, never on crates
	var space := body.get_world_3d().direct_space_state
	var fwd := (-body.global_basis.z).rotated(up, _steer_angle if w.steers else 0.0)
	var best := INF
	w.ground_normal = Vector3.UP # the ground's slope under the tyre, for the wheelie limiter
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		best = _ground_distance(w, mount, up, fwd, hit.position, hit.normal)
		if best == INF:
			hit = {}
		else:
			w.ground_normal = hit.normal
	# Sample the circular tyre's leading and trailing edge as well as its
	# centre. A vertical axle ray alone cannot see a curb until too late.
	for share in w.curb_probes:
		var offset: float = clampf(float(share), -0.99, 0.99) * w.radius
		var below: float = sqrt(w.radius * w.radius - offset * offset)
		query.from = from + fwd * offset
		query.to = query.from - up * (0.5 + (below + w.travel) / level)
		var edge := space.intersect_ray(query)
		if edge.is_empty():
			continue
		var distance := _edge_distance(w, mount, up, fwd, edge.position)
		if distance < best:
			best = distance
			hit = edge
	# The ground is there, but further than the spring stretches: the tyre hangs
	# above it. (The longer line can see ground a lifted tyre doesn't touch.)
	if best > w.radius + w.travel:
		hit = {}
	if not hit.is_empty():
		hit["suspension_distance"] = best
	w.hit = hit
	return hit


## How far below the mount the axle sits when the round tyre rests on flat ground
## through `point` (the middle line's hit). Standing level on level ground it's just
## how far the line went; tipped, the tyre's edge touches before the line's spot does.
## INF = it can't stand on this (a wall, or the vehicle on its side).
func _ground_distance(w: Dictionary, mount: Vector3, up: Vector3, fwd: Vector3, point: Vector3, normal: Vector3) -> float:
	var facing := up.dot(normal) # 1 = the spring points straight away from the ground
	if facing < TILT_MOST:
		return INF
	# The tyre is a circle in the plane of `up` and `fwd`. Leaned over sideways, its
	# lowest point is less than a radius below the axle.
	var axle_dir := up.cross(fwd).normalized()
	var reach: float = w.radius * sqrt(maxf(1.0 - pow(normal.dot(axle_dir), 2), 0.0))
	# Slide the axle down from the mount until the circle touches the ground.
	var slide: float = ((mount - point).dot(normal) - reach) / facing
	return slide + w.radius


## The same for a curb probe's hit, which may be a curb's edge, not flat ground:
## the axle sits where that point is exactly on the tyre's circle.
func _edge_distance(w: Dictionary, mount: Vector3, up: Vector3, fwd: Vector3, point: Vector3) -> float:
	var d := point - mount
	var along := d.dot(fwd) # how far ahead of the axle the point is
	if absf(along) >= w.radius:
		return INF
	var slide: float = -d.dot(up) - sqrt(w.radius * w.radius - along * along)
	return slide + w.radius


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
			dist_from_mount = hit.get("suspension_distance", (from - hit.position).dot(up) - 0.5)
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
			# How hard this tyre could push, for next tick's _share_traction. Cornering
			# isn't taken off: then a hard turn (fronts busy steering) would move push to
			# the rear tyres and spin cars out. It's for light tyres, not busy ones.
			w.can_push = load * w.grip
			# Push at axle height, not the ground, so the car doesn't wheelie or tip so easily.
			var axle: Vector3 = contact + normal * w.radius
			if not w.curb_probes.is_empty():
				axle = body.to_global(w.pos) - up * (dist_from_mount - w.radius)
			body.apply_force(tyre, axle - body.global_position)

			w.spin -= v_long / w.radius * delta
		else:
			w.can_push = 0.0
		if not w.grounded and w.command != 0.0 and engine_power > 0.0 and has_seat:
			w.spin -= w.command * 20.0 * delta # spin in the air for fun

		# Wheel visuals follow the suspension, steering and rolling.
		var vis: Node3D = w.visual
		vis.position = w.pos - Vector3.UP * (dist_from_mount - w.radius)
		vis.basis = Basis(Vector3.UP, _steer_angle if w.steers else 0.0) * Basis(Vector3.RIGHT, w.spin)


## Wings: lift and drag from the air flowing over each wing, pushed at the wing's
## own position, on whichever body it's on. So wings in front of the middle lift
## the nose, wings at the back (a tail) keep the nose pointing where you're going,
## like the feathers on a dart. While flying, the flight computer also moves them a
## little (see _fly_surfaces).
func _apply_wings(v: Node, main: RigidBody3D, delta: float) -> void:
	var surfaces := [] # flying: the wings it can move, {wg, dir (vehicle frame), most}
	for wg in wings:
		wg["flap"] = 0.0 # how far the flight computer moved it this tick (-1..1)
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
			if flying and body == main:
				# One newton more or less lift, along this wing's lift direction.
				var most: float = q * SURFACE_LIFT * wg.lift
				surfaces.append({"wg": wg, "dir": body.global_basis.inverse() * lift_dir.normalized(), "most": most})
		body.apply_force(force, at - body.global_position)
	if flying and not surfaces.is_empty():
		_fly_surfaces(v, main, surfaces, delta)


## The plane's flight computer. Like the propellers' (see _run_propellers), nothing
## is labelled: each wing that can move becomes a column of the control allocator
## (one newton more lift on it gives this force and turn), and the solve shares out
## the turns it wants. Wings far out to the sides end up as ailerons (roll), flat
## wings at the back as the elevator (pitch), and a wing on its edge as the rudder (yaw).
##   A/D:     bank (BANK_ANGLE) to turn; let go and it levels its wings.
##   Rudder:  keeps the nose pointing into the airflow (no sideslip): a smooth turn.
##   Arrows:  up = nose down, down = nose up (like a pilot's stick), PLANE_CLIMB m/s.
##            Let go and it holds the height it's at. W/S are only the throttle.
##   Slower than SAFE_SPEED it won't climb: it lowers the nose to speed up instead.
func _fly_surfaces(v: Node, body: RigidBody3D, surfaces: Array, delta: float) -> void:
	var b := body.global_basis
	var vel := body.linear_velocity
	var speed := maxf(vel.length(), 1.0)
	var fwd := -b.z
	var spin := b.inverse() * body.angular_velocity # x = nose up, y = nose left, z = left wing down
	var inertia := body.inertia

	# Roll towards the bank A/D ask for (+ = left wing down, to turn left).
	var bank := asin(clampf(b.x.y, -1.0, 1.0))
	var bank_wanted: float = v.steer * deg_to_rad(BANK_ANGLE)
	var roll := inertia.z * (ROLL_GAIN * (bank_wanted - bank) - ROLL_DAMPING * spin.z)

	# Pitch: point the flight path up or down as fast as the arrows ask, or back to
	# the height it's holding.
	var climb_wanted := 0.0
	if v.fly.y != 0.0:
		climb_wanted = -v.fly.y * PLANE_CLIMB
		hold_height = body.global_position.y
	else:
		climb_wanted = clampf((hold_height - body.global_position.y) * HEIGHT_GAIN, -PLANE_CLIMB, PLANE_CLIMB)
	if speed < SAFE_SPEED:
		climb_wanted = minf(climb_wanted, speed - SAFE_SPEED) # too slow: nose down, speed up
	var path := asin(clampf(vel.y / speed, -1.0, 1.0)) # the climb angle it's flying at
	var path_wanted := asin(clampf(climb_wanted / speed, -0.5, 0.5))
	var path_error := path_wanted - path
	# The tail holds the nose at whatever angle it's balanced at; level flight might need
	# a bit more or less. That steady amount is learned (the "trim").
	_pitch_trim = clampf(_pitch_trim + path_error * PITCH_TRIM * delta, -TRIM_MOST, TRIM_MOST)
	var pitch := inertia.x * (PITCH_GAIN * path_error + _pitch_trim - PITCH_DAMPING * spin.x)

	# Yaw: nose into the airflow (sideslip 0), turning as fast as the bank makes it turn.
	var slip := atan2(vel.dot(b.x), vel.dot(fwd)) # + = the air comes from the right
	var yaw_rate_wanted := GRAVITY * sin(bank) / speed
	var yaw := inertia.y * (-SLIP_GAIN * slip + YAW_DAMPING * (yaw_rate_wanted - spin.y))

	var cols := []
	var lo := PackedFloat64Array()
	var hi := PackedFloat64Array()
	var prefer := PackedFloat64Array()
	var scale := PackedFloat64Array()
	for s in surfaces:
		cols.append(Allocator.column(s.dir, s.wg.pos - body.center_of_mass))
		lo.append(-s.most)
		hi.append(s.most)
		prefer.append(0.0)
		scale.append(maxf(s.most, 1.0))
	var want := PackedFloat64Array([0, 0, 0, pitch, yaw, roll])
	# Turning is the job; a little weight on "no extra push" stops it using every wing
	# at once (moving the whole wing up and down instead of twisting the plane).
	var size := body.mass * GRAVITY
	var weight := PackedFloat64Array([0.01, 0.01, 0.01, 1, 1, 1])
	for r in Allocator.ROWS:
		weight[r] /= size * size
	var u := Allocator.solve(cols, lo, hi, prefer, scale, want, weight, ALLOC_LAMBDA)
	for i in surfaces.size():
		var s: Dictionary = surfaces[i]
		s.wg.flap = u[i] / maxf(s.most, 1.0)
		body.apply_force(b * s.dir * u[i], body.to_global(s.wg.pos) - body.global_position)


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
