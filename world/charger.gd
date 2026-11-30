extends Node3D
## A charging station's pad (#93): park on it and your battery fills up.
##
## world/town.gd makes one for every "charger" building in data/town.json and
## puts it in the station's frame (the middle of its floor, front -Z). The look
## that never changes (pad, post, cable, shelter) is the building kit's
## (world/building_kit.gd charger()); this node adds the bits that do:
##   - the glowing strip round the pad, brighter while it's charging
##   - sparks at the socket while it's charging
##   - a bubble over the station with a battery picture: while you're parked it
##     fills bar by bar with your charge, and blinks green when you're full
##
## The rule: the vehicle's main body is over the pad and moving slower than
## max_speed (so driving through doesn't count: park it). Then its charge goes up
## by `rate` every second until it's full. Numbers are in data/buildings.json
## (the charger template); a station in town.json can change them.
## No class_name (see CLAUDE.md): preload it.

const Baker := preload("res://kit/baker.gd")
const BuildingKit := preload("res://world/building_kit.gd")
const BARS := 5 # bars in the battery picture
const STRIP := Color("#6fe3ff") # the electric glow
const BAR_CHARGING := Color("#ffd23f")
const BAR_FULL := Color("#5fd35f")
const BAR_EMPTY := Color("#c9ced6")
const BUBBLE_LIFT := 5.0 # metres above the shelter roof (clear of its sign)

var rate := 30.0 # charge per second (the seat's reserve battery holds 120)
var max_speed := 1.0 # m/s: faster than this and you're driving through, not parked
var main: Node # world/main.gd, for main.vehicle

var parked := false # a vehicle is stopped on the pad (this tick)
var charging := false # ...and its battery isn't full yet, so it's filling
var fraction := 0.0 # the parked vehicle's charge, 0..1 (what the bubble shows)

var bubble: Node3D
var _pad := Transform3D() # the pad's middle (on top of it), in this node's frame
var _half := Vector2.ONE # half the pad's width and depth
var _roof := 5.0
var _strip_mat: StandardMaterial3D
var _glow := 0.3 # how bright the strip is now (eases towards what it should be)
var _sparks: CPUParticles3D
var _bars: Array[MeshInstance3D] = []
var _bar_mats := {}


## `p` = the building's full settings (BuildingKit.settings()).
func setup(p: Dictionary, main_node: Node) -> void:
	rate = float(p.get("rate", rate))
	max_speed = float(p.get("max_speed", max_speed))
	var pad := BuildingKit.charger_pad(p)
	_pad = Transform3D(Basis.IDENTITY, pad.center)
	_half = pad.half
	_roof = float(p.size[2]) if p.get("shelter", true) else 0.0
	main = main_node


func _ready() -> void:
	add_to_group("charger")
	_make_strip()
	_make_sparks()
	_make_bubble()


# --- charging --------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var v: Vehicle = main.get("vehicle") if main else null
	parked = v != null and is_instance_valid(v) and on_pad(v.global_position) and v.linear_velocity.length() < max_speed
	charging = parked and v.charge < v.charge_capacity
	if charging:
		v.charge = minf(v.charge + rate * delta, v.charge_capacity)
	fraction = v.charge / v.charge_capacity if parked and v.charge_capacity > 0.0 else 0.0


## Is this spot (in the world) over the pad? A little above it counts (the
## vehicle's middle is up off the ground); far above it (flying over) doesn't.
func on_pad(world_pos: Vector3) -> bool:
	var local := (global_transform * _pad).affine_inverse() * world_pos
	return absf(local.x) <= _half.x and absf(local.z) <= _half.y and local.y > -1.0 and local.y < 4.0


## The pad's middle in the world, and which way you drive in (towards the post).
func pad_transform() -> Transform3D:
	return global_transform * _pad


func pad_half() -> Vector2:
	return _half


# --- what it looks like ---------------------------------------------------------------

func _process(delta: float) -> void:
	var want := 1.6 if charging else (0.8 if parked else 0.3)
	_glow = move_toward(_glow, want, delta * 3.0)
	# While charging the strip flickers a little, like electricity.
	var flicker := 0.15 * sin(Time.get_ticks_msec() / 40.0) if charging else 0.0
	_strip_mat.emission_energy_multiplier = _glow + flicker
	_sparks.emitting = charging
	_show_bars()
	var cam := get_viewport().get_camera_3d()
	if cam:
		var to := cam.global_position - bubble.global_position
		var d := to.length()
		to.y = 0.0
		var s := clampf(remap(d, 15.0, 150.0, 1.0, 2.0), 1.0, 2.0)
		if to.length() > 0.1:
			bubble.global_basis = Basis(Vector3.UP, atan2(to.x, to.z)).scaled(Vector3.ONE * s)


func _show_bars() -> void:
	var lit := ceili(fraction * BARS - 0.01) if parked else 0
	var full := parked and not charging
	var blink_on := int(Time.get_ticks_msec() / 350) % 2 == 0
	for i in BARS:
		var key := "empty"
		if full:
			key = "full" if blink_on else "empty"
		elif i < lit:
			key = "charging"
		_bars[i].material_override = _bar_mats[key]


## A glowing strip just inside the hazard stripes, all the way round.
func _make_strip() -> void:
	_strip_mat = StandardMaterial3D.new()
	_strip_mat.albedo_color = STRIP
	_strip_mat.emission_enabled = true
	_strip_mat.emission = STRIP
	_strip_mat.emission_energy_multiplier = _glow
	var inset := 0.85 # metres in from the pad's edge (past the stripes)
	var hx := _half.x - inset
	var hz := _half.y - inset
	var w := 0.22
	for side in [[Vector3(0, 0, -hz), Vector3(hx * 2.0 + w, 0, w)], [Vector3(0, 0, hz), Vector3(hx * 2.0 + w, 0, w)],
			[Vector3(-hx, 0, 0), Vector3(w, 0, hz * 2.0 - w)], [Vector3(hx, 0, 0), Vector3(w, 0, hz * 2.0 - w)]]:
		var m := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = (side[1] as Vector3) + Vector3(0, 0.04, 0)
		m.mesh = box
		m.material_override = _strip_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.position = _pad.origin + (side[0] as Vector3) + Vector3(0, 0.02, 0)
		add_child(m)


## Sparks jumping out of the socket on the post (the post's front, past the pad).
func _make_sparks() -> void:
	var c := CPUParticles3D.new()
	c.name = "Sparks"
	c.emitting = false
	# A small trickle, not fireworks: a few sparks at a time that fall back quickly.
	c.amount = 8
	c.lifetime = 0.35
	c.direction = Vector3.FORWARD
	c.spread = 35.0
	c.initial_velocity_min = 1.0
	c.initial_velocity_max = 2.5
	c.gravity = Vector3(0, -9.8, 0)
	c.scale_amount_min = 0.5
	c.scale_amount_max = 1.0
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.05, 0.05, 0.05)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mesh.material = mat
	c.mesh = mesh
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([Color.WHITE, Color("#ffe98a"), STRIP])
	c.color_initial_ramp = g
	# The socket: on the post's front, 1.25 m up (see BuildingKit.charger()).
	c.position = Vector3(0, 1.25, _pad.origin.z + _half.y + 0.4)
	add_child(c)
	_sparks = c


## A white bubble over the station with a battery in it.
func _make_bubble() -> void:
	bubble = Node3D.new()
	bubble.name = "Bubble"
	bubble.position = Vector3(0, _roof + BUBBLE_LIFT, _pad.origin.z)
	add_child(bubble)
	var b := Baker.new()
	b.auto_metal = false
	var r := 1.8
	# It turns so +Z faces you: the white disc is behind the picture.
	b.cyl(r, 0.2, Color("#fbfaf5"), Vector3(0, 0, -0.3), Vector3.BACK, 0.08, 28)
	b.lathe(KitMesh.ring_profile(r, 0.18, 0.26, 0.06, 1), Color("#2c3038"), Vector3(0, 0, -0.3), Vector3.BACK, 28)
	b.tri(Vector3(-0.6, -r + 0.3, -0.24), Vector3(0.4, -r + 0.3, -0.24), Vector3(-0.4, -r - 1.0, -0.24), Vector3.BACK, Color("#fbfaf5"))
	b.tri(Vector3(-0.6, -r + 0.3, -0.36), Vector3(-0.4, -r - 1.0, -0.36), Vector3(0.4, -r + 0.3, -0.36), Vector3.FORWARD, Color("#fbfaf5"))
	# The battery: a dark case standing up, a nub on top, bars inside.
	b.rbox(Vector3(1.3, 2.3, 0.2), Kit.DARK, Vector3(0, -0.1, -0.1), 0.1, Basis.IDENTITY, 1)
	b.rbox(Vector3(0.5, 0.25, 0.2), Kit.DARK, Vector3(0, 1.15, -0.1), 0.05, Basis.IDENTITY, 1)
	BuildingKit.lightning(b, Vector3(1.05, 0.0, 0.0), 0.55, Kit.YELLOW, Vector3.BACK)
	b.build(bubble, false)
	var colors := {"charging": BAR_CHARGING, "full": BAR_FULL, "empty": BAR_EMPTY}
	for key: String in colors:
		var col: Color = colors[key]
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.emission_enabled = key != "empty"
		m.emission = col
		m.emission_energy_multiplier = 0.8
		_bar_mats[key] = m
	var bar := BoxMesh.new()
	bar.size = Vector3(0.95, 0.32, 0.08)
	for i in BARS: # from the bottom up
		var m := MeshInstance3D.new()
		m.mesh = bar
		m.position = Vector3(0, -1.0 + i * 0.42, 0.04)
		bubble.add_child(m)
		_bars.append(m)
