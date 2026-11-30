extends Node3D
## The building catalogue: one of every building template (data/buildings.json)
## in a row, and every tree and plant (data/nature.json) in front of them, each
## with its name. Use it to see what the kits can make before putting things on
## the island, and to check a new template.
##
## Open showcase/buildings.tscn in Godot and press F6. Right-drag or the arrow
## keys turn the camera, scroll zooms, middle-drag slides, Space jumps to the next one.

const Baker := preload("res://kit/baker.gd")
const BuildingKit := preload("res://world/building_kit.gd")
const NatureKit := preload("res://world/nature_kit.gd")

## Each building, as it would be written in data/town.json (without "center").
const BUILDINGS := [
	{"type": "house", "size": [12, 10, 7], "wall": "#f2b233", "roof": "#2f78d0", "chimney": true, "shutters": true, "attic": true},
	{"type": "house", "size": [12, 10, 6], "wall": "#9fd6e8", "roof": "#d9432f", "roof_type": "hip", "solar": true, "chimney": false},
	{"type": "cottage", "size": [10, 10, 6], "wall": "#f4b6c2", "roof": "#7a828e", "chimney": true},
	{"type": "shop", "size": [12, 10, 7], "wall": "#efe6d2", "roof": "#d9432f", "vent": true},
	{"type": "hut", "size": [5, 4, 3.5], "wall": "#2f78d0", "roof": "#f4f1e8"},
	{"type": "barn", "size": [22, 14, 11], "wall": "#c0392b", "roof": "#4f5660"},
	{"type": "shed", "size": [24, 16, 9], "wall": "#2f78d0", "roof": "#c9ced6", "roof_type": "vault", "ridge": "z", "emblem": "anchor"},
	{"type": "workshop", "size": [36, 22, 12], "wall": "#e9e2d0", "roof": "#d9432f"},
	{"type": "tower", "radius": 2.0, "height": 20, "colors": ["#d9432f", "#f4f1e8"], "band": 3.0},
	{"type": "tower", "radius": 3.0, "height": 14, "colors": ["#c9ced6"], "band": 14.0},
	{"type": "lighthouse", "radius": 3.0, "height": 18, "colors": ["#f4f1e8", "#d9432f"], "band": 4.0, "light": true},
	{"type": "crane", "height": 18.0, "jib": 14.0},
	{"type": "containers", "count": 7, "seed": 2},
]
const GAP := 6.0 # metres between buildings

var camera: GarageCamera
var stops := [] # [name, centre, camera distance]
var stop := 0


func _ready() -> void:
	_world()
	var b := Baker.new()
	b.auto_metal = false
	var x := 0.0
	for spec: Dictionary in BUILDINGS:
		var s := spec.duplicate()
		var fp := BuildingKit.footprint(BuildingKit.settings(s))
		x += fp.x / 2.0
		s["center"] = [x, 0]
		var p := BuildingKit.settings(s)
		b.push_at(Vector3(x, 0, 0))
		BuildingKit.build(b, p, 1.0)
		b.pop()
		var label: String = s.type if not s.has("roof_type") else "%s (%s)" % [s.type, s.roof_type]
		_label(label, Vector3(x, 0.05, fp.y / 2.0 + 3.0), 3.0)
		stops.append([label, Vector3(x, 4, 0), maxf(fp.x, 10.0) * 2.2])
		x += fp.x / 2.0 + GAP
	var mid := x / 2.0
	# Trees and plants in a row in front.
	var nx := mid - 24.0
	var z := 22.0
	NatureKit.tree(b, Vector3(nx, 0, z), 2.8, 2.5, 0, 1)
	_label("tree", Vector3(nx, 0.05, z + 4.0), 2.0)
	NatureKit.tree(b, Vector3(nx + 8, 0, z), 3.0, 2.4, 2, 7)
	_label("tree", Vector3(nx + 8, 0.05, z + 4.0), 2.0)
	NatureKit.pine(b, Vector3(nx + 16, 0, z), 1.1, 3)
	_label("pine", Vector3(nx + 16, 0.05, z + 4.0), 2.0)
	NatureKit.palm(b, Vector3(nx + 24, 0, z), Vector3(0.18, 0, 0), 4)
	_label("palm", Vector3(nx + 24, 0.05, z + 4.0), 2.0)
	for k in 3:
		NatureKit.bush(b, Vector3(nx + 31 + k * 2.6, 0, z), 1.1, 20 + k)
	_label("bush", Vector3(nx + 33.6, 0.05, z + 4.0), 2.0)
	for k in 2:
		NatureKit.rock(b, Vector3(nx + 42 + k * 4.0, -0.5, z), 2.0 - k * 0.6, 30 + k)
	_label("rock", Vector3(nx + 44, 0.05, z + 4.0), 2.0)
	stops.append(["nature", Vector3(mid, 3, z), 40.0])
	b.build(self)
	print("building showcase: %d buildings, %dk triangles" % [BUILDINGS.size(), b.triangles / 1000])

	camera = GarageCamera.new()
	camera.focus = Vector3(mid, 4, 0)
	camera.distance = x * 0.8
	camera.yaw = deg_to_rad(-15)
	camera.pitch = deg_to_rad(-20)
	add_child(camera)
	camera.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if camera.handle_input(event):
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_SPACE:
		stop = (stop + 1) % stops.size()
		camera.focus = stops[stop][1]
		camera.distance = stops[stop][2]
		camera._apply()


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
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250.0
	add_child(sun)
	var ground := PlaneMesh.new()
	ground.size = Vector2(600, 300)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#7dbf5a")
	mat.roughness = 0.95
	Kit.add(self, ground, mat, Vector3(150, 0, 0))


func _label(text: String, pos: Vector3, size := 1.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = 0.01 * size
	l.outline_size = 12
	l.rotation_degrees = Vector3(-90, 0, 0)
	l.position = pos
	add_child(l)
