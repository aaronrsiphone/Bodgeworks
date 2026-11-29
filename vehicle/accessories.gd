extends RefCounted
## Accessories: the parts wired to the accessory buttons (1/2/3), and what they do.
##   spring  -> kick the ground or a crate
##   winch   -> let a hook out on a rope, grab things, reel them in
##   ballast -> flood a tank to sink, blow it to come up
## (Propellers and wheels can be wired to a button too: they run while it's held.
## The ForceModel does that, from Vehicle.held.)
##
## main.gd calls Vehicle.press_button(n) when you press 1/2/3. Every part wired to
## that button gets activated in the next physics tick. To add a new kind of
## button part: add its behaviour name to PartCatalog.BUTTON_BEHAVIOURS and write
## an _activate_<name>(part) function below. That's all.
##
## No class_name on purpose (see the gotcha in CLAUDE.md): use
## const Accessories := preload("res://vehicle/accessories.gd").

const CELL := 1.0
const LAYER_WORLD := 1
const LAYER_PROPS := 2
const LAYER_VEHICLES := 4

## Accessory buttons: button number (1-3) -> the parts wired to it.
var buttons := {}
var winches: Array[Dictionary] = [] # winch and grappling hook parts (see "winches" below)
var springs: Array[Dictionary] = []
var ballasts: Array[Dictionary] = []

var _pressed: Array[int] = []
var _body: RigidBody3D # the body the accessory parts are on
var _v: Node # the Vehicle: held buttons, battery charge


## Sets up the button parts. Wheels wired to a button are listed as their wheel
## (p.wheel, from the ForceModel), like they always were.
func setup(v: Node, body: RigidBody3D, parts: Array[Dictionary]) -> void:
	_v = v
	_body = body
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
		if def.has("ballast"):
			ballasts.append(p)
		if def.has("winch"):
			_add_winch(p)
		if p.button > 0 and PartCatalog.uses_button(def):
			if not buttons.has(p.button):
				buttons[p.button] = []
			buttons[p.button].append(p)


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


## Every physics tick: fire pressed buttons, then run springs, winches and ballast.
func step(delta: float) -> void:
	for n in _pressed:
		for p in buttons[n]:
			for behaviour in PartCatalog.BUTTON_BEHAVIOURS:
				if p.def.has(behaviour):
					call("_activate_" + behaviour, p)
	_pressed.clear()
	for p in springs:
		_animate_spring(p, delta)
	_run_winches(delta)
	_run_ballast(delta)


## Spring: shoot the foot out along the part's facing. If it hits the ground,
## the vehicle gets shoved the other way (point it down to jump). If it hits a
## crate, the crate gets kicked and the vehicle feels the kick back.
func _activate_spring(p: Dictionary) -> void:
	if p.cooldown_left > 0.0:
		return
	var s: Dictionary = p.def.spring
	p.cooldown_left = float(s.get("cooldown", 1.0))
	p.kick_time = 0.0
	var at := _body.to_global(p.pos)
	var dir: Vector3 = _body.global_basis * (p.basis * Vector3.FORWARD)
	# Look from the middle of the part to past its face, as far as the foot reaches.
	var query := PhysicsRayQueryParameters3D.create(at, at + dir * (CELL * 0.5 + float(s.get("reach", 1.0))))
	query.collision_mask = LAYER_WORLD | LAYER_PROPS | LAYER_VEHICLES
	query.exclude = [_body.get_rid()] # don't kick ourselves
	var hit := _body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return # kicked thin air: looks fun, does nothing
	var impulse := float(s.get("impulse", 4000))
	var other = hit.collider
	if other is RigidBody3D:
		# Equal and opposite, but a light crate can only fly so fast,
		# otherwise a 40 kg crate would leave at 100 m/s.
		impulse = minf(impulse, other.mass * float(s.get("kick_speed", 12)))
		other.apply_impulse(dir * impulse, hit.position - other.global_position)
	_body.apply_impulse(-dir * impulse, at - _body.global_position)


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

const HOOK_MASS := 8.0 # kg: heavy enough to hang straight, light enough not to matter
const ROPE_HZ := 3.0 # how stiff the rope is: it springs back about this many times a second
const TAP_TIME := 0.25 # a press shorter than this (s) is a tap; longer is a hold
const ROPE_MIN := 0.6 # the rope can't reel in shorter than this (m)
const HOME_SPEED := 6.0 # how fast a tap brings a loose hook home (m/s)
const LATCH_IGNORE := 1.0 # after letting go, don't grab the same thing again for at least this long (s)


func _add_winch(p: Dictionary) -> void:
	var w: Dictionary = p.def.winch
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
	ball.radius = 0.25
	shape.shape = ball
	hook.add_child(shape)
	hook.add_child(PartVisuals.hook_model(p.grab_world))
	_body.add_child(hook)
	hook.add_collision_exception_with(_body) # never catch our own vehicle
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
	_body.add_child(rope)
	p["rope"] = rope
	p["drum"] = p.root.find_child("Drum", true, false)
	_stow(p)
	winches.append(p)


## A button wired to a winch went down. Whether it's a tap or a hold is
## decided in _run_winches, by how long it stays down.
func _activate_winch(p: Dictionary) -> void:
	p.press_time = 0.0


func _run_winches(delta: float) -> void:
	for p in winches:
		var hook: RigidBody3D = p.hook
		var anchor := _body.to_global(p.anchor)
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
				hook.global_transform = Transform3D(_body.global_basis * p.basis, anchor)
				p.tension = 0.0
				continue
			"out":
				if p.homing:
					p.length = maxf(p.length - HOME_SPEED * delta, ROPE_MIN)
				elif reeling and can_reel:
					p.length = maxf(p.length - p.reel_speed * delta, ROPE_MIN)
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
					p.length = maxf(p.length - p.reel_speed * delta, ROPE_MIN)
				if p.state == "latched":
					hook.global_position = _rope_end(p)
		_pull_rope(p, anchor)


## A quick tap: let the hook out, let go of what it's holding, or bring it home.
func _tap_winch(p: Dictionary, anchor: Vector3) -> void:
	var hook: RigidBody3D = p.hook
	match p.state:
		"home":
			var dir: Vector3 = _body.global_basis * (p.basis * Vector3.FORWARD)
			_free_hook(p, anchor + dir * 0.3, _body.linear_velocity + dir * p.shoot_speed)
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
	var target = p.target if p.target != null and is_instance_valid(p.target) else null
	p.ignore = target if target != null else _body # the vehicle's own body stands for "the ground"
	p.ignore_left = LATCH_IGNORE
	var vel: Vector3 = target.linear_velocity if target != null else Vector3.ZERO
	_free_hook(p, p.hook.global_position, vel)
	p.target = null
	p.state = "out"


## Did the hook touch something it can hold on to?
func _try_latch(p: Dictionary, anchor: Vector3) -> void:
	var hook: RigidBody3D = p.hook
	var touching := hook.get_colliding_bodies()
	# What it just let go of stays ignored until the hook has stopped touching it,
	# so a hook lying on the ground (or on the crate it dropped) doesn't grab it again.
	if p.ignore != null and p.ignore_left <= 0.0:
		var still := touching.any(func(b): return b == p.ignore or (p.ignore == _body and not b is RigidBody3D))
		if not still:
			p.ignore = null
	for body in touching:
		if body == _body:
			continue
		var is_ground := not body is RigidBody3D
		if is_ground and not p.grab_world:
			continue # a winch hook just rests on the ground
		if p.ignore != null and p.ignore == (_body if is_ground else body):
			continue
		var at := hook.global_position
		if is_ground:
			p.target = null
			p.world_point = at
		else:
			p.target = body
			p.target_local = body.to_local(at)
		p.length = clampf(anchor.distance_to(at), ROPE_MIN, p.rope_max)
		p.state = "latched"
		hook.freeze = true # it now rides on what it caught
		hook.collision_layer = 0
		hook.collision_mask = 0
		return


## Park every hook on its part (pressing R: flipping upright would yank whatever
## the rope is holding).
func stow_all() -> void:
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


## Where the far end of the rope is right now.
func _rope_end(p: Dictionary) -> Vector3:
	if p.state == "latched":
		return p.target.to_global(p.target_local) if p.target != null else p.world_point
	return p.hook.global_position


## The rope pulls only when it's stretched past its length: a spring that pulls
## harder the more it's stretched, plus damping so it doesn't boing up and down.
func _pull_rope(p: Dictionary, anchor: Vector3) -> void:
	p.tension = 0.0
	var end := _rope_end(p)
	var other: RigidBody3D = p.hook if p.state == "out" else p.target
	var d := anchor.distance_to(end)
	if d <= p.length or d < 0.001:
		return # slack
	var n := (end - anchor) / d # along the rope, from the part to the hook
	var v_here := _body.linear_velocity + _body.angular_velocity.cross(anchor - _body.global_position)
	var v_there := Vector3.ZERO
	# Pulling two things together: the lighter one decides how stiff the rope needs to be.
	var m := _body.mass
	if other != null:
		v_there = other.linear_velocity + other.angular_velocity.cross(end - other.global_position)
		m = _body.mass * other.mass / (_body.mass + other.mass)
	var w := TAU * ROPE_HZ
	var tension: float = m * w * w * (d - p.length) + 2.0 * m * w * (v_there - v_here).dot(n)
	tension = maxf(tension, 0.0) # ropes pull, they never push
	if tension > p.force:
		tension = p.force
		# The winch can't hold that much: it slips and lets out a bit of rope.
		p.length = maxf(p.length, d - p.force / (m * w * w))
	p.tension = tension
	_body.apply_force(n * tension, anchor - _body.global_position)
	if other != null:
		other.sleeping = false
		other.apply_force(-n * tension, end - other.global_position)


## Every frame: stretch the ropes from their parts to their hooks, turn the drums.
func update_looks() -> void:
	for p in winches:
		var rope: MeshInstance3D = p.rope
		rope.visible = p.state != "home"
		if p.drum:
			# Turn the drum as rope goes in or out (about 0.25 m of rope per radian).
			p.drum.rotation.x = -p.length * 4.0
		if not rope.visible:
			continue
		var from: Vector3 = _body.get_global_transform_interpolated() * p.anchor
		var to: Vector3 = p.hook.get_global_transform_interpolated().origin
		var span := to - from
		if span.length() < 0.01:
			rope.visible = false
			continue
		rope.global_transform = Transform3D(Kit.align_y(span) * Basis.from_scale(Vector3(1, span.length(), 1)), (from + to) * 0.5)
