extends RefCounted
## Accessories: the parts wired to the accessory buttons (1/2/3), and what they do.
##   spring  -> kick the ground or a crate
##   winch   -> let a hook out on a rope, grab things, reel them in
##   grabber -> toggle a rigid grip on loose props; things too wide for the jaws slip out
##   ballast -> flood a tank to sink, blow it to come up
##   hinge   -> swing parts joined through it: hold the button to lift, let go to
##              come back down (an unwired hinge swings freely)
##   detacher-> let go of every joint through it, so the vehicle comes apart
## (Propellers and wheels can be wired to a button too: they run while it's held.
## The ForceModel does that, from Vehicle.held.)
##
## main.gd calls Vehicle.press_button(n) when you press 1/2/3. Every part wired to
## that button gets activated in the next physics tick. To add a new kind of
## button part: add its behaviour name to PartCatalog.BUTTON_BEHAVIOURS and write
## an _activate_<name>(part) function below. That's all.
##
## Every part knows the rigid body it sits on (p.body): a spring on a tipper tray
## kicks from the tray, a winch's hook hangs from wherever the winch ended up.
## A Detacher is special: splitting the vehicle rebuilds it, so the split waits
## until the end of the tick, after everything else has had its turn.
##
## No class_name on purpose (see the gotcha in CLAUDE.md): use
## const Accessories := preload("res://vehicle/accessories.gd").

const CELL := 1.0
const LAYER_WORLD := 1
const LAYER_PROPS := 2
const LAYER_VEHICLES := 4

## How hard a hinge motor chases its speed (per second). Bigger = snappier.
const HINGE_GAIN := 30.0

## Accessory buttons: button number (1-3) -> the parts wired to it.
var buttons := {}
var winches: Array[Dictionary] = [] # winch and grappling hook parts (see "winches" below)
var grabbers: Array[Dictionary] = []
var springs: Array[Dictionary] = []
var ballasts: Array[Dictionary] = []
var hinges: Array[Dictionary] = [] # motorized ones (wired to a button)
var _pressed: Array[int] = []
var _pending_detach: Array[int] = [] # detachers whose button was pressed this tick
var _v: Node # the Vehicle: held buttons, battery charge, bodies, splitting


## Sets up the button parts. Wheels wired to a button are listed as their wheel
## (p.wheel, from the ForceModel), like they always were. Returns every node made
## (hooks, ropes), so the Vehicle can free them when it recompiles.
func setup(v: Node, parts: Array[Dictionary]) -> Array:
	_v = v
	release_grabbers()
	grabbers = []
	buttons = {}
	winches = []
	springs = []
	ballasts = []
	hinges = []
	var made: Array = []
	for p in parts:
		if p.has("wheel"):
			if p.button > 0:
				buttons.get_or_add(p.button, []).append(p.wheel)
			continue
		var def: Dictionary = p.def
		if def.has("spring"):
			p["cooldown_left"] = 0.0 # seconds until it can kick again
			p["kick_time"] = 99.0 # seconds since it last kicked (drives the animation)
			springs.append(p)
		if def.has("grabber"):
			p["grip_joint"] = null
			p["grip_target"] = null
			p["grip_close"] = 0.0
			p["grip_span"] = 0.32
			p["slip_left"] = 0.0
			grabbers.append(p)
		if def.has("ballast"):
			ballasts.append(p)
		if def.has("winch"):
			_add_winch(p)
			made.append(p.hook)
			made.append(p.rope)
		if def.has("hinge") and p.button > 0:
			hinges.append(p)
		if p.button > 0 and PartCatalog.uses_button(def):
			if not buttons.has(p.button):
				buttons[p.button] = []
			buttons[p.button].append(p)
	return made


## Press accessory button n (1-3). Safe to call any time; the work happens in the physics tick.
func press_button(n: int) -> void:
	if buttons.has(n) and n not in _pressed:
		_pressed.append(n)


## What the buttons do, for the HUD: "1 Spring x2" and so on.
func button_summary() -> Array[String]:
	var out: Array[String] = []
	var keys := buttons.keys()
	keys.sort()
	for n in keys:
		var names := {}
		for p in buttons[n]:
			var part_name: String = p.def.get("name", p.id)
			names[part_name] = names.get(part_name, 0) + 1
		var bits: Array[String] = []
		for part_name in names:
			bits.append(part_name if names[part_name] == 1 else "%s x%d" % [part_name, names[part_name]])
		out.append("%d  %s" % [n, ", ".join(bits)])
	return out


## Every physics tick: fire pressed buttons, then run springs, winches, ballast and
## hinge motors. Detachers go last: letting go rebuilds the whole vehicle.
func step(delta: float) -> void:
	for n in _pressed:
		for p in buttons[n]:
			for behaviour in PartCatalog.BUTTON_BEHAVIOURS:
				if p.def.has(behaviour):
					call("_activate_" + behaviour, p)
	_pressed.clear()
	for p in springs:
		_animate_spring(p, delta)
	_run_grabbers(delta)
	_run_winches(delta)
	_run_ballast(delta)
	_run_hinges(delta)
	for gid in _pending_detach:
		_v.split_at(gid)
	_pending_detach.clear()


## Spring: shoot the foot out along the part's facing. If it hits the ground,
## the vehicle gets shoved the other way (point it down to jump). If it hits a
## crate, the crate gets kicked and the vehicle feels the kick back.
func _activate_spring(p: Dictionary) -> void:
	if p.cooldown_left > 0.0:
		return
	var s: Dictionary = p.def.spring
	p.cooldown_left = float(s.get("cooldown", 1.0))
	p.kick_time = 0.0
	var body: RigidBody3D = p.body
	var at := body.to_global(p.pos)
	var dir: Vector3 = body.global_basis * (p.basis * Vector3.FORWARD)
	# Look from the middle of the part to past its face, as far as the foot reaches.
	var query := PhysicsRayQueryParameters3D.create(at, at + dir * (CELL * 0.5 + float(s.get("reach", 1.0))))
	query.collision_mask = LAYER_WORLD | LAYER_PROPS | LAYER_VEHICLES
	query.exclude = _all_vehicle_rids(body) # don't kick ourselves
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return # kicked thin air: looks fun, does nothing
	var impulse := float(s.get("impulse", 4000))
	var other = hit.collider
	if other is RigidBody3D:
		# Equal and opposite, but a light crate can only fly so fast,
		# otherwise a 40 kg crate would leave at 100 m/s.
		impulse = minf(impulse, other.mass * float(s.get("kick_speed", 12)))
		other.apply_impulse(dir * impulse, hit.position - other.global_position)
	body.apply_impulse(-dir * impulse, at - body.global_position)


## The physics IDs of every body of this vehicle, for "don't hit ourselves" rays
## and hooks (the vehicle may be several bodies now: see Vehicle.bodies).
func _all_vehicle_rids(except: RigidBody3D) -> Array:
	var out: Array = []
	for b in _v.bodies:
		if is_instance_valid(b) and b != except:
			out.append(b.get_rid())
	out.append(except.get_rid())
	return out


func _animate_spring(p: Dictionary, delta: float) -> void:
	p.cooldown_left = maxf(p.cooldown_left - delta, 0.0)
	p.kick_time += delta
	# Shoot out fast (0.08 s), then slowly pull back in (0.3 s).
	var out := 0.0
	if p.kick_time < 0.08:
		out = p.kick_time / 0.08
	elif p.kick_time < 0.38:
		out = 1.0 - (p.kick_time - 0.08) / 0.3
	var stretch: float = out * float(p.def.spring.get("reach", 1.0)) * 0.6
	var foot: Node3D = p.root.get_node_or_null("Foot")
	var coil: Node3D = p.root.get_node_or_null("Coil")
	if foot:
		foot.position.z = -0.38 - stretch
	if coil:
		coil.scale.z = 1.0 + stretch / 0.55

# --- ballast tanks ---------------------------------------------------------------

## Ballast: each press swaps between "fill with water" and "blow the water out".
func _activate_ballast(p: Dictionary) -> void:
	p.flood_target = 0.0 if p.get("flood_target", 0.0) > 0.5 else 1.0


## Water flows in or out over fill_time seconds, so the vehicle sinks and rises
## smoothly. Buoyancy slides from the part's normal number to flooded_buoyancy.
func _run_ballast(delta: float) -> void:
	for p in ballasts:
		var b: Dictionary = p.def.ballast
		var dry := float(p.def.get("buoyancy", 0))
		var target: float = p.get("flood_target", 0.0)
		p.flood = move_toward(p.get("flood", 0.0), target, delta / maxf(float(b.get("fill_time", 3)), 0.1))
		p.buoyancy = lerpf(dry, float(b.get("flooded_buoyancy", 0)), p.flood)

# --- hinge motors ----------------------------------------------------------------
# A hinge wired to a button: hold the button and the motor swings it up at its
# "speed"; let go and it comes back down at "lower_speed" (0 = it holds where it
# is). Godot's hinge joint has no motor, so this pushes the two bodies round the
# pin with a torque, like the winch rope pulls with a force: a servo that chases
# the wanted turning speed, never pushing harder than the part's "torque".

func _run_hinges(delta: float) -> void:
	for p in hinges:
		var rec = p.get("joint_rec")
		if rec == null or not is_instance_valid(rec.a) or not is_instance_valid(rec.b):
			continue # glued into one island (nothing swings), or its body is gone
		var held_down: bool = p.button > 0 and _v.held[p.button] and _v.charge > 0.0
		var target := 0.0
		if held_down:
			target = rec.raise * rec.speed
			if rec.drain > 0.0:
				_v.charge = maxf(_v.charge - rec.drain * delta, 0.0)
		elif rec.lower_speed > 0.0:
			target = -rec.raise * rec.lower_speed
		_drive_joint(rec, target)


## Push the two bodies round the pin until they turn at omega_target (radians per
## second, + = the swinging body's right-hand turn round the axis).
func _drive_joint(rec: Dictionary, omega_target: float) -> void:
	var a: RigidBody3D = rec.a
	var b: RigidBody3D = rec.b
	var axis: Vector3 = a.global_basis * rec.axis
	var spin: float = (b.angular_velocity - a.angular_velocity).dot(axis)
	# How hard it is to turn the two bodies round the pin (their combined heft).
	var heft := _inertia_round(a, axis) * _inertia_round(b, axis) \
		/ maxf(_inertia_round(a, axis) + _inertia_round(b, axis), 1e-6)
	var torque := clampf((omega_target - spin) * heft * HINGE_GAIN, -rec.torque, rec.torque)
	b.apply_torque(axis * torque)
	a.apply_torque(-axis * torque)


## How hard one body resists turning round this axis (kg m²).
static func _inertia_round(body: RigidBody3D, axis: Vector3) -> float:
	var al: Vector3 = body.global_basis.inverse() * axis
	return maxf(al.dot(al * body.inertia), 1.0)

# --- detachers -------------------------------------------------------------------

## A Detacher: remember it, and let go at the end of the tick (splitting the
## vehicle rebuilds it, so it can't happen while buttons are still being handed out).
func _activate_detacher(p: Dictionary) -> void:
	_pending_detach.append(p.gid)

# --- winches and grappling hooks ------------------------------------------------
# A winch part has a rope with a hook on the end. Both kinds work the same way:
#   TAP its button: let the hook out (a winch lowers it, a grappling hook shoots it).
#                   If it's holding something, a tap lets go. If it's out, a tap brings it home.
#   HOLD its button: reel the rope in (lift the load, or pull yourself to the hook).
# The hook catches what it touches: loose things for both, and the ground or walls
# too for a grappling hook ("grab_world" in parts.json).
# The rope is a pull, not a joint: when it's stretched longer than its length, it
# pulls the vehicle and whatever is on the end towards each other, like a stiff
# bungee. It can never pull harder than the part's "force"; past that the winch
# slips and lets out rope, so a too-heavy load just won't come up.
#
# A Claw Winch ("head": "claw") has a claw instead of a hook. It works the same
# way, but it holds what it lands on by its MIDDLE (its centre of mass), not by
# the spot it touched: the rope pulls straight through the middle, so the load
# hangs level and doesn't swing round to hang from a corner. It holds anything
# loose, however big: a crate, a treasure chest, a container, another car.

const HOOK_MASS := 8.0 # kg: heavy enough to hang straight, light enough not to matter
const ROPE_HZ := 3.0 # how stiff the rope is: it springs back about this many times a second
const TAP_TIME := 0.25 # a press shorter than this (s) is a tap; longer is a hold
const ROPE_MIN := 0.6 # the rope can't reel in shorter than this (m)
const HOME_SPEED := 6.0 # how fast a tap brings a loose hook home (m/s)
const LATCH_IGNORE := 1.0 # after letting go, don't grab the same thing again for at least this long (s)


func _add_winch(p: Dictionary) -> void:
	var w: Dictionary = p.def.winch
	var body: RigidBody3D = p.body
	p["anchor"] = p.pos + p.basis * Vector3.FORWARD * (CELL * 0.5) # the rope comes out of the front face
	p["rope_max"] = float(w.get("rope", 8.0))
	p["force"] = float(w.get("force", 6000.0))
	p["reel_speed"] = float(w.get("reel_speed", 2.0))
	p["pay_speed"] = float(w.get("pay_speed", 3.0))
	p["shoot_speed"] = float(w.get("shoot_speed", 0.0))
	p["grab_world"] = bool(w.get("grab_world", false))
	p["state"] = "home" # home (on the part), out (hanging or flying on the rope), latched (holding something)
	p["length"] = 0.0 # how much rope is out (m)
	p["homing"] = false # a tap is bringing the hook home
	p["press_time"] = -1.0 # how long its button has been down (-1 = not pressed)
	p["target"] = null # the RigidBody3D it's holding (null = the ground, or nothing)
	p["target_local"] = Vector3.ZERO # where on the target (in the target's own frame)
	p["world_point"] = Vector3.ZERO # where on the ground or wall, for a grappling hook
	p["ignore"] = null # what it just let go of
	p["ignore_left"] = 0.0
	p["tension"] = 0.0 # how hard the rope pulls right now (N), for tests and the HUD
	p["claw"] = String(w.get("head", "hook")) == "claw"
	p["claw_gap"] = 0.0 # claw: from the middle of what it holds out to where the claw sits on it (m)
	p["claw_close"] = 0.0 # claw: 0 = fingers open, 1 = closed (for the look)

	# The hook is its own little body, so it swings, dangles and bumps into things.
	var hook := RigidBody3D.new()
	hook.name = "Hook"
	hook.top_level = true # moves by itself, not glued to the vehicle
	hook.mass = HOOK_MASS
	hook.continuous_cd = true # a shot hook is fast; don't let it skip through walls
	hook.contact_monitor = true # so it can tell what it touched
	hook.max_contacts_reported = 4
	hook.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var shape := CollisionShape3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.35 if p.claw else 0.25 # the claw is bigger, so it lands on things easily
	shape.shape = ball
	hook.add_child(shape)
	if p.claw:
		hook.lock_rotation = true # a claw hangs upright under its rope (the look follows the rope)
		hook.add_child(PartVisuals.claw_model())
	else:
		hook.add_child(PartVisuals.hook_model(p.grab_world))
	body.add_child(hook)
	for b in _v.bodies: # never catch any piece of our own vehicle
		if is_instance_valid(b):
			hook.add_collision_exception_with(b)
	p["hook"] = hook
	# The rope: a thin orange stick stretched from the part to the hook every frame.
	var rope := MeshInstance3D.new()
	rope.name = "Rope"
	var stick := CylinderMesh.new()
	stick.top_radius = 0.035
	stick.bottom_radius = 0.035
	stick.height = 1.0
	stick.radial_segments = 8
	stick.rings = 1
	rope.mesh = stick
	rope.material_override = Kit.paint(Kit.ORANGE)
	rope.top_level = true
	rope.visible = false
	body.add_child(rope)
	p["rope"] = rope
	p["drum"] = p.root.find_child("Drum", true, false)
	var parked: Node3D = p.root.find_child("Head", true, false)
	if parked:
		parked.visible = false # the garage's parked head; the real one is the Hook body
	_stow(p)
	winches.append(p)


## A button wired to a winch went down. Whether it's a tap or a hold is
## decided in _run_winches, by how long it stays down.
func _activate_winch(p: Dictionary) -> void:
	p.press_time = 0.0


func _run_winches(delta: float) -> void:
	for p in winches:
		var body: RigidBody3D = p.body
		var hook: RigidBody3D = p.hook
		var anchor := body.to_global(p.anchor)
		var reeling := false
		if p.press_time >= 0.0:
			if _v.held[p.button]:
				p.press_time += delta
				reeling = p.press_time >= TAP_TIME # held long enough: reel in
			else:
				if p.press_time < TAP_TIME:
					_tap_winch(p, anchor)
				p.press_time = -1.0
		p.ignore_left = maxf(p.ignore_left - delta, 0.0)
		var can_reel: bool = _v.charge > 0.0 # a flat battery can't turn the drum
		match p.state:
			"home":
				# Parked on the part: carry the hook along with the vehicle.
				hook.global_transform = Transform3D(body.global_basis * p.basis, anchor)
				p.tension = 0.0
				continue
			"out":
				if p.homing:
					p.length = maxf(p.length - HOME_SPEED * delta, ROPE_MIN)
				elif reeling and can_reel:
					p.length = maxf(p.length - p.reel_speed * delta, _shortest(p))
				else:
					p.length = minf(p.length + p.pay_speed * delta, p.rope_max) # a winch lowers the hook
				if (p.homing or reeling) and p.length <= ROPE_MIN and anchor.distance_to(hook.global_position) < ROPE_MIN + 0.5:
					_stow(p)
					continue
				if not p.homing:
					_try_latch(p, anchor)
			"latched":
				if p.target != null and not is_instance_valid(p.target):
					_let_go(p) # what it held is gone (fell off the world, got cleared away)
				elif reeling and can_reel:
					p.length = maxf(p.length - p.reel_speed * delta, _shortest(p))
				if p.state == "latched":
					hook.global_position = _hook_spot(p, anchor)
		_pull_rope(p, anchor)


## A quick tap: let the hook out, let go of what it's holding, or bring it home.
func _tap_winch(p: Dictionary, anchor: Vector3) -> void:
	var body: RigidBody3D = p.body
	var hook: RigidBody3D = p.hook
	match p.state:
		"home":
			var dir: Vector3 = body.global_basis * (p.basis * Vector3.FORWARD)
			_free_hook(p, anchor + dir * 0.3, body.linear_velocity + dir * p.shoot_speed)
			# A grappling hook flies with all its rope; a winch lets it down bit by bit.
			p.length = p.rope_max if p.shoot_speed > 0.0 else 0.3
			p.homing = false
			p.state = "out"
		"out":
			p.homing = true
		"latched":
			_let_go(p)
			hook.global_position += Vector3.DOWN * 0.05


## Stop holding: the hook hangs free on the rope again (and won't grab the same thing straight away).
func _let_go(p: Dictionary) -> void:
	var body: RigidBody3D = p.body
	var target = p.target if p.target != null and is_instance_valid(p.target) else null
	p.ignore = target if target != null else body # the vehicle's own body stands for "the ground"
	p.ignore_left = LATCH_IGNORE
	var vel: Vector3 = target.linear_velocity if target != null else Vector3.ZERO
	_free_hook(p, p.hook.global_position, vel)
	p.target = null
	p.state = "out"


## Did the hook touch something it can hold on to?
func _try_latch(p: Dictionary, anchor: Vector3) -> void:
	var body: RigidBody3D = p.body
	var hook: RigidBody3D = p.hook
	var touching := hook.get_colliding_bodies()
	# What it just let go of stays ignored until the hook has stopped touching it,
	# so a hook lying on the ground (or on the crate it dropped) doesn't grab it again.
	if p.ignore != null and p.ignore_left <= 0.0:
		var still := touching.any(func(b): return b == p.ignore or (p.ignore == body and not b is RigidBody3D))
		if not still:
			p.ignore = null
	for b in touching:
		if b == body:
			continue
		var is_ground := not b is RigidBody3D
		if is_ground and not p.grab_world:
			continue # a winch hook just rests on the ground
		if p.ignore != null and p.ignore == (body if is_ground else b):
			continue
		var at := hook.global_position
		p.claw_gap = 0.0
		if is_ground:
			p.target = null
			p.world_point = at
		elif p.claw:
			# Hold it by its middle: the rope will pull through its centre of mass.
			p.target = b
			p.target_local = PhysicsServer3D.body_get_direct_state(b.get_rid()).center_of_mass_local
			var middle: Vector3 = b.to_global(p.target_local)
			# The claw sits on top of it, this far above its middle (however far
			# off-centre it landed): that's how much shorter the rope can't go.
			p.claw_gap = clampf(at.y - middle.y, 0.3, middle.distance_to(at))
			at = middle
		else:
			p.target = b
			p.target_local = b.to_local(at)
		p.length = clampf(anchor.distance_to(at), ROPE_MIN, p.rope_max + p.claw_gap)
		p.state = "latched"
		hook.freeze = true # it now rides on what it caught
		hook.collision_layer = 0
		hook.collision_mask = 0
		return


## Park every hook on its part (pressing R: flipping upright would yank whatever
## the rope is holding).
func stow_all() -> void:
	release_grabbers()
	for p in winches:
		_stow(p)


## Park the hook on its part.
func _stow(p: Dictionary) -> void:
	var hook: RigidBody3D = p.hook
	p.state = "home"
	p.length = 0.0
	p.homing = false
	p.target = null
	p.tension = 0.0
	hook.freeze = true
	hook.collision_layer = 0
	hook.collision_mask = 0


func _free_hook(p: Dictionary, at: Vector3, vel: Vector3) -> void:
	var hook: RigidBody3D = p.hook
	hook.freeze = false
	hook.collision_layer = LAYER_PROPS
	hook.collision_mask = LAYER_WORLD | LAYER_PROPS | LAYER_VEHICLES
	hook.global_position = at
	hook.linear_velocity = vel
	hook.angular_velocity = Vector3.ZERO


## The shortest the rope can reel in to: a claw's load stops with its top just
## under the winch, not with its middle squashed into it.
func _shortest(p: Dictionary) -> float:
	return ROPE_MIN + p.claw_gap if p.state == "latched" else ROPE_MIN


## Where the hook (or claw) sits while it holds something: on the spot it
## caught; a claw sits on the rope's line, claw_gap out from the load's middle.
func _hook_spot(p: Dictionary, anchor: Vector3) -> Vector3:
	var end := _rope_end(p)
	if p.claw_gap <= 0.0:
		return end
	var up := anchor - end
	return end + (up.normalized() if up.length() > 0.01 else Vector3.UP) * p.claw_gap


## Where the far end of the rope is right now.
func _rope_end(p: Dictionary) -> Vector3:
	if p.state == "latched":
		return p.target.to_global(p.target_local) if p.target != null else p.world_point
	return p.hook.global_position


## The rope pulls only when it's stretched past its length: a spring that pulls
## harder the more it's stretched, plus damping so it doesn't boing up and down.
func _pull_rope(p: Dictionary, anchor: Vector3) -> void:
	var body: RigidBody3D = p.body
	p.tension = 0.0
	var end := _rope_end(p)
	var other: RigidBody3D = p.hook if p.state == "out" else p.target
	var d := anchor.distance_to(end)
	if d <= p.length or d < 0.001:
		return # slack
	var n := (end - anchor) / d # along the rope, from the part to the hook
	var v_here := body.linear_velocity + body.angular_velocity.cross(anchor - body.global_position)
	var v_there := Vector3.ZERO
	# Pulling two things together: the lighter one decides how stiff the rope needs to be.
	var m := body.mass
	if other != null:
		v_there = other.linear_velocity + other.angular_velocity.cross(end - other.global_position)
		m = body.mass * other.mass / (body.mass + other.mass)
	var w := TAU * ROPE_HZ
	var tension: float = m * w * w * (d - p.length) + 2.0 * m * w * (v_there - v_here).dot(n)
	tension = maxf(tension, 0.0) # ropes pull, they never push
	if tension > p.force:
		tension = p.force
		# The winch can't hold that much: it slips and lets out a bit of rope.
		p.length = maxf(p.length, d - p.force / (m * w * w))
	p.tension = tension
	body.apply_force(n * tension, anchor - body.global_position)
	if other != null:
		other.sleeping = false
		other.apply_force(-n * tension, end - other.global_position)


## Every frame: stretch the ropes from their parts to their hooks, turn the drums.
func update_looks() -> void:
	for p in winches:
		var body: RigidBody3D = p.body
		var rope: MeshInstance3D = p.rope
		rope.visible = p.state != "home"
		if p.drum:
			# Turn the drum as rope goes in or out (about 0.25 m of rope per radian).
			p.drum.rotation.x = -p.length * 4.0
		var from: Vector3 = body.get_global_transform_interpolated() * p.anchor
		var to: Vector3 = p.hook.get_global_transform_interpolated().origin
		if p.claw:
			_claw_look(p, from, to)
		if not rope.visible:
			continue
		var span := to - from
		if span.length() < 0.01:
			rope.visible = false
			continue
		rope.global_transform = Transform3D(Kit.align_y(span) * Basis.from_scale(Vector3(1, span.length(), 1)), (from + to) * 0.5)


## The claw hangs straight under its rope, with its fingers open while it's
## looking for something and closed round what it holds.
func _claw_look(p: Dictionary, from: Vector3, to: Vector3) -> void:
	var model: Node3D = p.hook.get_node("HookModel")
	var closed := 1.0 if p.state == "latched" else 0.0
	p.claw_close = move_toward(p.claw_close, closed, _v.get_process_delta_time() * 5.0)
	for i in 4:
		var finger: Node3D = model.get_node("Mount%d/Finger%d" % [i, i])
		finger.rotation.x = PartVisuals.CLAW_OPEN * (1.0 - p.claw_close)
	var size := Basis.from_scale(Vector3.ONE * 1.4)
	if p.state == "home":
		model.basis = size # parked on the winch: it turns with the vehicle
		return
	var up := from - to
	if up.length() > 0.05:
		model.global_basis = Kit.align_y(up.normalized()) * size


# --- grabbers -----------------------------------------------------------------

## A press grabs only a loose prop inside the jaws. The joint keeps the pose it
## already has: no snapping or teleporting, and the vehicle feels the load.
func _activate_grabber(p: Dictionary) -> void:
	if is_instance_valid(p.grip_joint) or p.slip_left > 0.0:
		_release_grabber(p)
		return
	var body: RigidBody3D = p.body
	var g: Dictionary = p.def.grabber
	var reach := float(g.get("reach", 0.75))
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.95, 0.7, reach)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = body.global_transform * Transform3D(p.basis, p.pos) \
		* Transform3D(Basis.IDENTITY, Vector3(0, 0, -reach / 2.0))
	query.collision_mask = LAYER_PROPS
	query.exclude = _all_vehicle_rids(body)
	var hits := body.get_world_3d().direct_space_state.intersect_shape(query, 32)
	# Prefer the nearest object if several touch the jaws.
	var at := query.transform.origin
	hits.sort_custom(func(a, b): return a.collider.global_position.distance_squared_to(at) < b.collider.global_position.distance_squared_to(at))
	var too_big := false
	for hit in hits:
		var target = hit.collider
		if not target is RigidBody3D or not target.is_in_group("prop") or target.freeze:
			continue
		# Slide the fingers out around the load, so closing doesn't hide them
		# inside a wide crate. Measure colliders in the claw's own directions.
		var frame := body.global_transform * Transform3D(p.basis, p.pos)
		var half_width := 0.0 # how far out from the claw's middle its sides are
		var across := AABB() # its size across the jaws (x), however off-centre it sits
		var first := true
		for child in target.get_children():
			if child is CollisionShape3D and child.shape != null:
				var box: AABB = (frame.affine_inverse() * child.global_transform) * child.shape.get_debug_mesh().get_aabb()
				half_width = maxf(half_width, maxf(absf(box.position.x), absf(box.end.x)))
				across = box if first else across.merge(box)
				first = false
		# The jaws close on anything that fits between them, however heavy (a hay
		# bale, a big battery). Too wide to fit (a container): skip it and try the
		# next prop in the jaws. Only if nothing else fits do we show the failed grip.
		var open_width := float(g.get("open_width", 1.8))
		if across.size.x > open_width:
			if not too_big:
				p.grip_span = open_width / 2.0 + 0.26
			too_big = true
			continue
		p.grip_span = clampf(half_width + 0.26, 0.32, open_width / 2.0 + 0.26)
		var joint := Generic6DOFJoint3D.new()
		joint.name = "GrabJoint"
		body.add_child(joint)
		joint.global_transform = query.transform
		# Lock all six axes. Both bodies remain dynamic; Jolt solves their weight.
		joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
		joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
		joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
		joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
		joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
		joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
		joint.node_a = joint.get_path_to(body)
		joint.node_b = joint.get_path_to(target)
		joint.exclude_nodes_from_collision = true
		p.grip_joint = joint
		p.grip_target = target
		body.sleeping = false
		target.sleeping = false
		return
	if too_big:
		# Close, shudder, then open: a visible failed grip, never a hidden no-op.
		p.slip_left = float(g.get("slip_time", 0.55))


func _release_grabber(p: Dictionary) -> void:
	if is_instance_valid(p.grip_joint):
		p.grip_joint.free() # remove the constraint before a reset moves either body
	if is_instance_valid(p.grip_target):
		p.grip_target.sleeping = false
	p.grip_joint = null
	p.grip_target = null
	p.slip_left = 0.0


## Remove external constraints before a reset, rebuild or leaving the world.
func release_grabbers() -> void:
	for p in grabbers:
		_release_grabber(p)


func _run_grabbers(delta: float) -> void:
	for p in grabbers:
		if is_instance_valid(p.grip_joint) and not is_instance_valid(p.grip_target):
			_release_grabber(p)
		p.slip_left = maxf(0.0, p.slip_left - delta)
		var closed: bool = is_instance_valid(p.grip_joint) or p.slip_left > 0.0
		p.grip_close = move_toward(p.grip_close, 1.0 if closed else 0.0, delta * 8.0)
		for side in [-1, 1]:
			var jaw: Node3D = p.root.get_node("JawLeft" if side < 0 else "JawRight")
			var shake := sin(p.slip_left * 65.0) * 0.12 if p.slip_left > 0.0 else 0.0
			var slide: Node3D = p.root.get_node("SlideLeft" if side < 0 else "SlideRight")
			slide.scale.x = maxf(0.01, (p.grip_span - 0.32) * p.grip_close)
			jaw.position.x = side * lerpf(0.32, p.grip_span, p.grip_close)
			jaw.rotation.y = side * (lerpf(-0.4, 0.0, p.grip_close) + shake)
