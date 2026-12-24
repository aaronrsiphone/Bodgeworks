extends Node3D
## A job in the world (#63): no timer, no score, no starting it. It's just there,
## with a bubble over it showing a picture of what it wants, and when it's
## solved something you can see happens: a flag goes up, confetti, the bubble
## pops. Do it in any order, in several trips, or ignore it.
##
## Two kinds, from data/tasks.json (world/tasks.gd makes them):
##   deliver  get `need` props of kind `prop` (data/props.json) into the zone.
##            Any way you like: push them, carry them, tow them, roll them.
##            decor "pen" puts a fence round the zone, "goal" a goal frame.
##   gates    drive through the gates in order (the next one glows, with an
##            arrow over it). Passing the first one starts it.
##
## Done tasks are remembered in Game.world_state while the game runs, so a
## trip to the garage doesn't undo them. No class_name (see CLAUDE.md).

const Baker := preload("res://kit/baker.gd")
const PropKit := preload("res://world/prop_kit.gd")
const BuildingKit := preload("res://world/building_kit.gd")
const LAYER_WORLD := 1
const CHECK_EVERY := 10 # physics frames between zone counts
const BUBBLE_HEIGHT := 7.0 # metres above the zone
const FLAG_HEIGHT := 6.0
const GATE_HEIGHT := 4.6
const NEXT_GLOW := Color("#ffd23f")
const LATER := Color("#8a929c")
const PASSED := Color("#5fd35f")

signal completed(id: String)

var spec := {}
var id := ""
var kind := "deliver"
var need := 1
var count := 0 # deliver: how many are in the zone; gates: how many passed
var done := false
var main: Node # world/main.gd, for the vehicle
var terrain: Node

var bubble: Node3D
var _picture: Node3D
var _pips: Array[MeshInstance3D] = []
var _flag: Node3D
var _flag_top := 0.0
var _confetti: CPUParticles3D
var _zone := Transform3D() # the zone's middle, on the ground, turned
var _zone_half := Vector3.ONE
var _gates: Array[Transform3D] = []
var _gate_half_width := 5.0
var _gate_lights: Array[MeshInstance3D] = []
var _arrow: Node3D
var _last_pos := Vector3.INF
var _frame := 0
var _body: StaticBody3D


func setup(task: Dictionary, terrain_node: Node, main_node: Node) -> void:
	spec = task
	id = task.id
	kind = task.get("kind", "deliver")
	need = int(task.get("need", 1))
	terrain = terrain_node
	main = main_node
	name = id


func _ready() -> void:
	_body = StaticBody3D.new()
	_body.collision_layer = LAYER_WORLD
	_body.collision_mask = 0
	add_child(_body)
	var b := Baker.new()
	b.auto_metal = false
	var bubble_at := Vector3.ZERO
	var flag_at := Vector2.ZERO
	if kind == "gates":
		need = spec.gates.size()
		_gate_half_width = float(spec.get("width", 10.0)) / 2.0
		_build_gates(b)
		bubble_at = _gates[0].origin + Vector3(0, GATE_HEIGHT + 7.0, 0)
		var f := _gates[0] * Vector3(_gate_half_width + 3.0, 0, 0)
		flag_at = Vector2(f.x, f.z)
	else:
		var c := Vector2(spec.zone.center[0], spec.zone.center[1])
		var yaw := deg_to_rad(float(spec.zone.get("yaw", 0.0)))
		if spec.has("face"): # the open side looks at this spot
			var d := Vector2(spec.face[0], spec.face[1]) - c
			yaw = atan2(-d.x, -d.y)
		var size: Array = spec.zone.size
		_zone_half = Vector3(float(size[0]) / 2.0, float(spec.zone.get("height", 4.0)) / 2.0, float(size[1]) / 2.0)
		_zone = Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, _ground(c), c.y))
		match String(spec.get("decor", "")):
			"pen": _pen(b)
			"goal": _goal(b)
		_outline(b)
		bubble_at = _zone.origin + Vector3(0, BUBBLE_HEIGHT + _zone_half.y, 0)
		var corner := _zone * Vector3(_zone_half.x + 1.5, 0, _zone_half.z)
		flag_at = Vector2(corner.x, corner.z)
		if spec.has("flag"):
			flag_at = Vector2(spec.flag[0], spec.flag[1])
	_flagpole(b, flag_at)
	b.build(self)
	_make_bubble(bubble_at)
	var game := get_node_or_null("/root/Game")
	if game and game.world_state.get("tasks", {}).get(id, false):
		count = need
		_finish(false)


func _ground(p: Vector2) -> float:
	return terrain.height_at(p.x, p.y)


# --- checking --------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if done:
		return
	_frame += 1
	if kind == "gates":
		_check_gates()
	elif _frame % CHECK_EVERY == 0:
		var n := in_zone().size()
		if n != count:
			count = n
			_show_progress()
		if count >= need:
			_finish(true)


## The props of the wanted kind that are in the zone now.
func in_zone() -> Array:
	var out := []
	var inv := _zone.affine_inverse()
	for p: Node3D in get_tree().get_nodes_in_group("prop"):
		if p.get("kind") != spec.get("prop", ""):
			continue
		var local := inv * p.global_position
		if absf(local.x) <= _zone_half.x and absf(local.z) <= _zone_half.z and local.y > -1.0 and local.y < _zone_half.y * 2.0:
			out.append(p)
	return out


## Gates: has the vehicle gone through the next gate since last tick?
func _check_gates() -> void:
	if main == null or main.vehicle == null:
		return
	var pos: Vector3 = main.vehicle.global_position
	if _last_pos != Vector3.INF and count < _gates.size():
		var g: Transform3D = _gates[count]
		var inv := g.affine_inverse()
		var a := inv * _last_pos
		var c := inv * pos
		if signf(a.z) != signf(c.z) and a.distance_to(c) < 20.0: # crossed its line (not respawned across it)
			var t := a.z / (a.z - c.z)
			var x := lerpf(a.x, c.x, t)
			if absf(x) < _gate_half_width and lerpf(a.y, c.y, t) < GATE_HEIGHT + 2.0:
				count += 1
				_show_progress()
				if count >= _gates.size():
					_finish(true)
	_last_pos = pos


## The gate the vehicle must go through next (tests drive at it).
func next_gate() -> Transform3D:
	return _gates[mini(count, _gates.size() - 1)]


func gates() -> Array[Transform3D]:
	return _gates


func _finish(celebrate: bool) -> void:
	done = true
	_show_progress()
	var game := get_node_or_null("/root/Game")
	if game:
		game.world_state["tasks"][id] = true
	if _arrow:
		_arrow.visible = false
	var top := Vector3(0, _flag_top, 0)
	if celebrate:
		var tw := create_tween()
		tw.tween_property(_flag, "position", top, 2.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_confetti.restart()
		_confetti.emitting = true
		var pop := create_tween()
		pop.tween_property(bubble, "scale", Vector3.ONE * 1.4, 0.25)
		pop.tween_property(bubble, "scale", Vector3.ONE * 0.01, 0.35)
		pop.tween_callback(func() -> void: bubble.visible = false)
	else:
		_flag.position = top
		bubble.visible = false
	completed.emit(id)
	# Things in the world that wait for a task (the lighthouse lamp) are in this group.
	get_tree().call_group("task_listeners", "task_done", id)


# --- the bubble ---------------------------------------------------------------------

## A white speech bubble with a picture of what the task wants, turning to
## face you, with a pip for each one it needs (filled as they arrive).
func _make_bubble(at: Vector3) -> void:
	bubble = Node3D.new()
	bubble.name = "Bubble"
	bubble.position = at
	add_child(bubble)
	var b := Baker.new()
	b.auto_metal = false
	var r := 2.0
	# It turns so +Z faces you: the white disc is behind the picture (-Z).
	b.cyl(r, 0.2, Color("#fbfaf5"), Vector3(0, 0, -0.9), Vector3.BACK, 0.08, 28)
	b.lathe(KitMesh.ring_profile(r, 0.18, 0.26, 0.06, 1), Color("#2c3038"), Vector3(0, 0, -0.9), Vector3.BACK, 28)
	b.tri(Vector3(-0.7, -r + 0.3, -0.84), Vector3(0.5, -r + 0.3, -0.84), Vector3(-0.5, -r - 1.1, -0.84), Vector3.BACK, Color("#fbfaf5"))
	b.tri(Vector3(-0.7, -r + 0.3, -0.96), Vector3(-0.5, -r - 1.1, -0.96), Vector3(0.5, -r + 0.3, -0.96), Vector3.FORWARD, Color("#fbfaf5"))
	b.build(bubble, false)
	_picture = Node3D.new()
	_picture.name = "Picture"
	bubble.add_child(_picture)
	var pb := Baker.new()
	pb.auto_metal = false
	var fit := 1.0
	if kind == "gates":
		_flag_picture(pb)
	else:
		var s := PropKit.size_of(PropKit.def(spec.prop))
		fit = 2.2 / maxf(s.x, maxf(s.y, s.z))
		PropKit.draw(pb, spec.prop)
	pb.build(_picture, false)
	_picture.scale = Vector3.ONE * fit
	# Pips: one per thing it needs (a race shows its gates).
	var pip_mesh := SphereMesh.new()
	pip_mesh.radius = 0.2
	pip_mesh.height = 0.4
	var n := need
	for i in n:
		var pip := MeshInstance3D.new()
		pip.mesh = pip_mesh
		pip.position = Vector3((i - (n - 1) / 2.0) * 0.55, -r - 0.7, 0.0)
		if n > 6: # lots of gates: a smaller arc under the bubble
			pip.scale = Vector3.ONE * 0.7
			pip.position.x = (i - (n - 1) / 2.0) * 0.4
		bubble.add_child(pip)
		_pips.append(pip)
	_show_progress()
	_confetti = _make_confetti()
	bubble.add_child(_confetti)


## The race's picture: a chequered flag on a pole.
func _flag_picture(b: Baker) -> void:
	b.cyl(0.07, 2.4, Kit.GREY, Vector3(-0.8, 0, 0), Vector3.UP, 0.02, 8)
	for i in 4:
		for j in 3:
			var white := (i + j) % 2 == 0
			b.box(Vector3(0.4, 0.4, 0.06), Color("#f4f1e8") if white else Color("#1d1f24"), Vector3(-0.55 + i * 0.4, 0.95 - j * 0.4, 0))


func _show_progress() -> void:
	for i in _pips.size():
		var m := StandardMaterial3D.new()
		var lit := i < count or done
		m.albedo_color = PASSED if done else (NEXT_GLOW if lit else Color("#c9ced6"))
		m.emission_enabled = lit
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 0.6
		_pips[i].material_override = m
	if kind == "gates":
		for i in _gate_lights.size():
			var col := PASSED if i < count else (NEXT_GLOW if i == count else LATER)
			var m := StandardMaterial3D.new()
			m.albedo_color = col
			m.emission_enabled = i == count
			m.emission = col
			m.emission_energy_multiplier = 1.6
			_gate_lights[i].material_override = m
		if _arrow and count < _gates.size():
			_arrow.position = _gates[count].origin + Vector3(0, GATE_HEIGHT + 2.0, 0)
		if _arrow: # before the start the bubble shows where to go
			_arrow.visible = count > 0 and not done


func _process(_delta: float) -> void:
	if bubble != null and bubble.visible:
		var cam := get_viewport().get_camera_3d()
		if cam and not done: # (done: the pop animation owns its size)
			var to := cam.global_position - bubble.global_position
			var d := to.length()
			to.y = 0.0
			# Big enough to spot from far away; it turns to face you.
			var s := clampf(remap(d, 15.0, 150.0, 1.3, 2.2), 1.3, 2.2)
			if to.length() > 0.1:
				bubble.global_basis = Basis(Vector3.UP, atan2(to.x, to.z)).scaled(Vector3.ONE * s)
		# Rock the picture from side to side (a flat picture spinning would go edge-on).
		_picture.rotation.y = sin(Time.get_ticks_msec() / 900.0) * 0.6
	if _arrow != null and _arrow.visible:
		_arrow.position.y = next_gate().origin.y + GATE_HEIGHT + 2.0 + sin(Time.get_ticks_msec() / 250.0) * 0.4


func _make_confetti() -> CPUParticles3D:
	var c := CPUParticles3D.new()
	c.name = "Confetti"
	c.emitting = false
	c.one_shot = true
	c.amount = 120
	c.lifetime = 3.0
	c.explosiveness = 1.0
	c.direction = Vector3.UP
	c.spread = 70.0
	c.initial_velocity_min = 6.0
	c.initial_velocity_max = 12.0
	c.gravity = Vector3(0, -6, 0)
	c.angular_velocity_min = -400.0
	c.angular_velocity_max = 400.0
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.3, 0.3, 0.04)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	c.mesh = mesh
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	g.colors = PackedColorArray([Kit.RED, Kit.YELLOW, Kit.BLUE, Color("#5fd35f"), Kit.ORANGE])
	c.color_initial_ramp = g
	return c


# --- what it looks like in the world ------------------------------------------------

## A flagpole; the flag starts at the bottom and goes up when the task is done.
func _flagpole(b: Baker, at: Vector2) -> void:
	var foot := Vector3(at.x, _ground(at), at.y)
	b.cyl(0.4, 0.3, Kit.GREY, foot + Vector3(0, 0.1, 0), Vector3.UP, 0.05, 12)
	b.cyl(0.08, FLAG_HEIGHT, Kit.STEEL, foot + Vector3(0, FLAG_HEIGHT / 2.0, 0), Vector3.UP, 0.02, 8)
	b.cyl(0.16, 0.16, Kit.YELLOW, foot + Vector3(0, FLAG_HEIGHT + 0.05, 0), Vector3.UP, 0.05, 10)
	_flag = Node3D.new()
	_flag.name = "Flag"
	var holder := Node3D.new()
	holder.position = foot
	add_child(holder)
	holder.add_child(_flag)
	var fb := Baker.new()
	fb.auto_metal = false
	fb.box(Vector3(1.8, 1.1, 0.05), Color("#5fd35f"), Vector3(0.95, 0, 0))
	fb.box(Vector3(0.6, 0.12, 0.07), Color("#fbfaf5"), Vector3(0.8, -0.05, 0), Basis(Vector3.BACK, -0.8))
	fb.box(Vector3(0.35, 0.12, 0.07), Color("#fbfaf5"), Vector3(0.45, -0.15, 0), Basis(Vector3.BACK, 0.8))
	fb.build(_flag)
	_flag_top = FLAG_HEIGHT - 0.6
	_flag.position = Vector3(0, 1.0, 0)


## Yellow lines painted on the ground round the zone, so you can see where it is.
func _outline(b: Baker) -> void:
	var h := _zone_half
	var corners := [Vector3(-h.x, 0, -h.z), Vector3(h.x, 0, -h.z), Vector3(h.x, 0, h.z), Vector3(-h.x, 0, h.z)]
	for k in 4:
		var a: Vector3 = _zone * corners[k]
		var c: Vector3 = _zone * corners[(k + 1) % 4]
		var steps := maxi(1, ceili(a.distance_to(c) / 2.0))
		var side := Vector3.UP.cross(c - a).normalized() * 0.2
		for s in steps:
			var p0 := a.lerp(c, float(s) / steps)
			var p1 := a.lerp(c, float(s + 1) / steps)
			var y0 := _ground(Vector2(p0.x, p0.z)) + 0.12
			var y1 := _ground(Vector2(p1.x, p1.z)) + 0.12
			p0.y = y0
			p1.y = y1
			b.quad(p0 - side, p1 - side, p1 + side, p0 + side, Vector3.UP, Kit.YELLOW)


## A pen: a wooden fence on three sides, open towards the front ("face").
func _pen(b: Baker) -> void:
	var h := _zone_half + Vector3(0.6, 0, 0.6)
	var wood := Color("#c99a5b")
	var lines := [[Vector3(-h.x, 0, h.z), Vector3(-h.x, 0, -h.z)], [Vector3(-h.x, 0, h.z), Vector3(h.x, 0, h.z)], [Vector3(h.x, 0, h.z), Vector3(h.x, 0, -h.z)]]
	for l: Array in lines:
		var a: Vector3 = _zone * (l[0] as Vector3)
		var c: Vector3 = _zone * (l[1] as Vector3)
		var steps := maxi(1, ceili(a.distance_to(c) / 2.5))
		var tops := []
		for s in steps + 1:
			var p := a.lerp(c, float(s) / steps)
			p.y = _ground(Vector2(p.x, p.z))
			b.rbox(Vector3(0.22, 1.5, 0.22), wood.darkened(0.2), p + Vector3(0, 0.55, 0), 0.05, Basis.IDENTITY, 1)
			tops.append(p)
		for s in steps:
			for y: float in [0.5, 1.05]:
				BuildingKit._bar(b, tops[s] + Vector3(0, y, 0), tops[s + 1] + Vector3(0, y, 0), 0.14, wood)
		_solid(Vector3(0.3, 1.3, a.distance_to(c)), (a + c) / 2.0 + Vector3(0, 0.65, 0), c - a)


## A goal: two posts and a crossbar on the open side, a frame and a net behind,
## all solid so a ball stays in. The zone is the inside of the goal.
func _goal(b: Baker) -> void:
	var h := _zone_half
	var hi := h.y * 2.0
	var white := Color("#f4f1e8")
	var net := Color("#d9dde2")
	var post := 0.18
	var front := -h.z # the open side (towards "face")
	for x: float in [-h.x, h.x]:
		b.rbox(Vector3(post, hi, post), white, _zone * Vector3(x, hi / 2.0, front), 0.06, _zone.basis, 1)
		b.rbox(Vector3(post * 0.7, hi, post * 0.7), net, _zone * Vector3(x, hi / 2.0, h.z), 0.04, _zone.basis, 1)
		BuildingKit._bar(b, _zone * Vector3(x, hi, front), _zone * Vector3(x, hi, h.z), post * 0.7, net)
	BuildingKit._bar(b, _zone * Vector3(-h.x, hi, front), _zone * Vector3(h.x, hi, front), post, white)
	BuildingKit._bar(b, _zone * Vector3(-h.x, hi, h.z), _zone * Vector3(h.x, hi, h.z), post * 0.7, net)
	# The net: a grid of thin cords on the back, the sides and the top.
	var step := 0.6
	var x := -h.x + step
	while x < h.x - 0.1:
		BuildingKit._bar(b, _zone * Vector3(x, 0.05, h.z), _zone * Vector3(x, hi, h.z), 0.04, net)
		BuildingKit._bar(b, _zone * Vector3(x, hi, front), _zone * Vector3(x, hi, h.z), 0.04, net)
		x += step
	var y := step
	while y < hi - 0.1:
		BuildingKit._bar(b, _zone * Vector3(-h.x, y, h.z), _zone * Vector3(h.x, y, h.z), 0.04, net)
		for side: float in [-h.x, h.x]:
			BuildingKit._bar(b, _zone * Vector3(side, y, front), _zone * Vector3(side, y, h.z), 0.04, net)
		y += step
	for side: float in [-h.x, h.x]:
		var z := front + step
		while z < h.z - 0.1:
			BuildingKit._bar(b, _zone * Vector3(side, 0.05, z), _zone * Vector3(side, hi, z), 0.04, net)
			z += step
	_solid(Vector3(h.x * 2.0, 0.3, h.z * 2.0), _zone * Vector3(0, hi + 0.15, 0), _zone.basis.z) # roof
	_solid(Vector3(h.x * 2.0, hi, 0.3), _zone * Vector3(0, hi / 2.0, h.z + 0.15), _zone.basis.x) # back
	for side: float in [-1.0, 1.0]:
		_solid(Vector3(0.3, hi, h.z * 2.0), _zone * Vector3(side * (h.x + 0.15), hi / 2.0, 0), _zone.basis.z)


## Race gates: for each spot in spec.gates [x, z], an arch facing along the
## track (from the gate before to the gate after): two striped posts, a blue
## banner, and a light under it that glows when it's the next one.
func _build_gates(b: Baker) -> void:
	var pts: Array = spec.gates
	var n := pts.size()
	for i in n:
		var p := Vector2(pts[i][0], pts[i][1])
		var prev := Vector2(pts[maxi(i - 1, 0)][0], pts[maxi(i - 1, 0)][1])
		var next := Vector2(pts[mini(i + 1, n - 1)][0], pts[mini(i + 1, n - 1)][1])
		if i == n - 1 and n > 2 and p.distance_to(Vector2(pts[0][0], pts[0][1])) < 1.0: # a lap: the finish is the start
			next = Vector2(pts[1][0], pts[1][1])
		var dir := (next - prev)
		if dir.length() < 0.01:
			dir = next - p
		var yaw := atan2(-dir.x, -dir.y)
		var g := Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, _ground(p), p.y))
		_gates.append(g)
		var w := _gate_half_width
		var start := i == 0 or i == n - 1
		for s: float in [-1.0, 1.0]:
			var foot := g * Vector3(s * w, 0, 0)
			foot.y = _ground(Vector2(foot.x, foot.z))
			var top := g.origin.y + GATE_HEIGHT
			var hgt := top - foot.y + 0.5
			var k := 0
			var y := foot.y - 0.5
			while y < top: # red and white stripes
				var seg := minf(0.8, top - y)
				b.cyl(0.25, seg, Kit.RED if k % 2 == 0 else Kit.CREAM, Vector3(foot.x, y + seg / 2.0, foot.z), Vector3.UP, 0.0, 10)
				y += 0.8
				k += 1
			b.cyl(0.32, 0.25, Kit.YELLOW, Vector3(foot.x, top + 0.1, foot.z), Vector3.UP, 0.06, 10)
			var col := CollisionShape3D.new()
			var shape := CylinderShape3D.new()
			shape.radius = 0.25
			shape.height = hgt
			col.shape = shape
			col.position = Vector3(foot.x, foot.y - 0.5 + hgt / 2.0, foot.z)
			_body.add_child(col)
		var banner_y := GATE_HEIGHT - 0.2
		if start: # chequered start and finish
			var cells := int(w * 2.0 / 0.8)
			for c in cells:
				for r in 2:
					var white := (c + r) % 2 == 0
					b.box(Vector3(w * 2.0 / cells, 0.4, 0.16), Color("#f4f1e8") if white else Color("#1d1f24"),
						g * Vector3(-w + (c + 0.5) * w * 2.0 / cells, banner_y + 0.2 - r * 0.4, 0), g.basis)
		else:
			b.rbox(Vector3(w * 2.0, 0.8, 0.16), Kit.BLUE, g * Vector3(0, banner_y, 0), 0.05, g.basis, 1)
			for s: float in [-1.0, 1.0]: # arrows on the banner, pointing the way
				var c := g * Vector3(s * w * 0.5, banner_y, -0.1)
				b.tri(c + g.basis * Vector3(-0.3, 0.25, 0), c + g.basis * Vector3(-0.3, -0.25, 0), c + g.basis * Vector3(0.3, 0, 0), -g.basis.z, Color("#f4f1e8"))
		# The light strip under the banner: its own mesh, so it can change colour.
		var light := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(w * 1.8, 0.25, 0.22)
		light.mesh = lm
		light.transform = Transform3D(g.basis, g * Vector3(0, banner_y - 0.6, 0))
		add_child(light)
		_gate_lights.append(light)
	# A bobbing arrow over the next gate.
	_arrow = Node3D.new()
	_arrow.name = "Arrow"
	var ab := Baker.new()
	ab.cone(Vector3(0, 1.2, 0), 0.9, -1.2, NEXT_GLOW, Color("#ffe98a"), 4)
	ab.cyl(0.35, 1.2, NEXT_GLOW, Vector3(0, 1.8, 0), Vector3.UP, 0.05, 8)
	ab.build(_arrow, false)
	add_child(_arrow)


## An invisible solid box on layer "world": `size` along (x, y, z) of a frame
## whose z points along `along`.
func _solid(size: Vector3, at: Vector3, along: Vector3) -> void:
	var z := along.normalized()
	var x := Vector3.UP.cross(z).normalized()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	col.transform = Transform3D(Basis(x, z.cross(x), z), at)
	_body.add_child(col)
