extends Node3D
## The props showcase: every kind in data/props.json twice, once in a row on
## land and once dropped into a pool, so you can see what floats and what
## sinks. Open showcase/props.tscn in Godot and press F6 (right-drag or the
## arrow keys turn the camera, scroll zooms, Space jumps along the row).
## tests/props_test.gd loads this scene too.

const PropKit := preload("res://world/prop_kit.gd")

const LAYER_WORLD := 1
const GAP := 2.0 # metres between props
const LAND_Z := -5.0 # the row on land
const POOL_Z := 7.0 # the row in the pool
const POOL_DEPTH := 4.0

var camera: GarageCamera
var land := {} # kind -> its prop on land
var pool := {} # kind -> its prop in the pool
var stops := []
var stop := 0


func _ready() -> void:
	_world()
	var kinds := PropKit.defs().keys()
	var widths := []
	var total := 0.0
	for k: String in kinds:
		var w: float = PropKit.size_of(PropKit.def(k)).x
		widths.append(w)
		total += w + GAP
	var x := -total / 2.0
	for i in kinds.size():
		var k: String = kinds[i]
		var s := PropKit.size_of(PropKit.def(k))
		x += widths[i] / 2.0
		land[k] = _drop(k, Vector3(x, s.y / 2.0 + 0.02, LAND_Z))
		pool[k] = _drop(k, Vector3(x, s.y / 2.0 + 0.3, POOL_Z))
		_label(k, Vector3(x, 0.03, LAND_Z + 2.4))
		stops.append(Vector3(x, 0.5, LAND_Z + 2.0))
		x += widths[i] / 2.0 + GAP
	camera = GarageCamera.new()
	camera.focus = Vector3(0, 0, 1)
	camera.distance = total * 0.75
	camera.yaw = deg_to_rad(-10)
	camera.pitch = deg_to_rad(-28)
	add_child(camera)
	camera.make_current()


func _drop(kind: String, at: Vector3) -> RigidBody3D:
	var p := PropKit.spawn(kind)
	p.name = "%s_%d" % [kind, get_child_count()]
	p.position = at
	add_child(p)
	return p


func _unhandled_input(event: InputEvent) -> void:
	if camera.handle_input(event):
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_SPACE:
		stop = (stop + 1) % stops.size()
		camera.focus = stops[stop]
		camera.distance = 8.0
		camera._apply()


## Land in front (top at y = 0), a pool behind it (floor POOL_DEPTH down, water
## at y = 0), with walls round the pool.
func _world() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#4f86d6")
	sky_mat.sky_horizon_color = Color("#cfe0f0")
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)
	var grass := Color("#7dbf5a")
	var stone := Color("#9a958a")
	_slab(Vector3(60, 2, 12), Vector3(0, -1, -5), grass) # land
	_slab(Vector3(60, 1, 12), Vector3(0, -POOL_DEPTH - 0.5, 7), Color("#c9b07a")) # pool floor
	_slab(Vector3(60, POOL_DEPTH + 2, 1), Vector3(0, -POOL_DEPTH / 2.0 - 1.0, 13.5), stone) # back wall
	for s: float in [-1.0, 1.0]:
		_slab(Vector3(1, POOL_DEPTH + 2, 14), Vector3(s * 30.5, -POOL_DEPTH / 2.0 - 1.0, 7), stone)
	var water := Node3D.new()
	water.set_script(preload("res://world/water.gd"))
	water.name = "Pool"
	water.size = Vector2(60, 12)
	water.position = Vector3(0, 0, 7)
	add_child(water)


func _slab(size: Vector3, at: Vector3, col: Color) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.position = at
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.95
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)


func _label(text: String, pos: Vector3) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = 0.006
	l.outline_size = 12
	l.rotation_degrees = Vector3(-90, 180, 0) # read from the land side
	l.position = pos
	add_child(l)
