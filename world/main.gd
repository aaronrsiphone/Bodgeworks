extends Node3D
## The test map: spawns a vehicle from a blueprint and drives it with the player's controls.

## Blueprints you can cycle through with Tab (saved vehicles are added too).
@export var blueprints: Array[String] = [
	"res://data/blueprints/buggy.json",
	"res://data/blueprints/amphibian.json",
]

@onready var spawn: Marker3D = $Spawn
# Boats that can't move on land (no wheels, only water propellers) start here instead:
# in the corner of the pond nearest the start, facing the middle of the pond.
@onready var pond_spawn: Marker3D = $PondSpawn
@onready var camera: ChaseCamera = $ChaseCamera
@onready var hud: Label = $HUD/Info

var keys_label: Label
var vehicle: Vehicle
var mission: Node # set when playing a mission (see missions/)
var _entries: Array[Dictionary] = []
var _index := 0
var _accessory_was_down := [false, false, false, false] # [unused, 1, 2, 3]


func _ready() -> void:
	InputSetup.ensure_actions()
	# Controls hint lives bottom-left so it never collides with mission text at the top.
	keys_label = hud.duplicate()
	keys_label.anchor_top = 1.0
	keys_label.anchor_bottom = 1.0
	keys_label.offset_top = -92 # room for three lines: accessories, driving, other keys
	keys_label.offset_bottom = -12
	keys_label.add_theme_font_size_override("font_size", 15)
	keys_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	hud.get_parent().add_child(keys_label)
	if Game.mission_scene != "" and not Game.blueprint.is_empty():
		# Mission: only your garage build, starting where the mission says.
		mission = load(Game.mission_scene).instantiate()
		mission.main = self
		add_child(mission)
		spawn.global_transform = mission.start.global_transform
		_entries.append(Game.blueprint)
		spawn_vehicle(0)
		return
	# Free driving: whatever is in the garage comes first, then the starters, then saved vehicles.
	if not Game.blueprint.is_empty():
		_entries.append(Game.blueprint)
	var paths := blueprints.duplicate()
	for path in PartCatalog.blueprint_paths():
		if not paths.has(path):
			paths.append(path)
	for path in paths:
		_entries.append(PartCatalog.load_blueprint(path))
	spawn_vehicle(0)


func spawn_vehicle(index: int) -> void:
	_index = wrapi(index, 0, _entries.size())
	if vehicle:
		vehicle.queue_free()
	vehicle = Vehicle.new()
	vehicle.build(_entries[_index])
	# In a mission you always start at the mission's start. Free driving, a boat starts in the pond.
	var start := pond_spawn if mission == null and vehicle.water_only() else spawn
	vehicle.transform = start.transform
	add_child(vehicle)
	camera.target = vehicle
	camera.snap()


func _physics_process(_delta: float) -> void:
	if vehicle == null:
		return
	# Shift+W/S tilts the camera instead of driving (see ChaseCamera.tilting()).
	var tilting := ChaseCamera.tilting()
	vehicle.throttle = 0.0 if tilting else Input.get_axis("reverse", "accelerate")
	vehicle.steer = Input.get_axis("steer_right", "steer_left")
	# Arrows (left stick, D-pad): fly a hovering vehicle forwards, back and sideways.
	# On the ground they're just more driving keys.
	var fly := Vector2(Input.get_axis("fly_left", "fly_right"), 0.0 if tilting else Input.get_axis("fly_back", "fly_forward"))
	vehicle.fly = fly
	# Flying a plane, up/down point the nose (the flight computer reads vehicle.fly)
	# and left/right bank it like A/D.
	if not vehicle.hovering:
		if not vehicle.flying:
			vehicle.throttle = clampf(vehicle.throttle + fly.y, -1.0, 1.0)
		vehicle.steer = clampf(vehicle.steer - fly.x, -1.0, 1.0)
	vehicle.brake = Input.is_action_pressed("brake")
	# Accessory buttons fire once per press (holding the key doesn't repeat).
	for n in range(1, 4):
		var down := Input.is_action_pressed("accessory_%d" % n)
		vehicle.held[n] = down # propellers and wheels wired to it run while it's held
		if down and not _accessory_was_down[n]:
			vehicle.press_button(n)
		_accessory_was_down[n] = down
	if vehicle.global_position.y < -30.0: # fell off the world somehow
		spawn_vehicle(_index)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_vehicle"):
		vehicle.request_reset()
	elif event.is_action_pressed("next_vehicle") and mission == null:
		spawn_vehicle(_index + 1)
	elif event.is_action_pressed("garage"):
		Game.go_to_garage()


func _process(_delta: float) -> void:
	if vehicle == null:
		return
	var keys := "R  flip upright     G  back to garage" if mission else "R  flip upright     Tab  next vehicle     G  back to garage"
	hud.text = "%s   %d km/h   %d kg" % [vehicle.blueprint_name, roundi(vehicle.speed_kmh()), roundi(vehicle.mass)]
	# Battery gauge: only for vehicles with Battery parts, but everyone hears when it's flat.
	if vehicle.battery_use > 0.0 and vehicle.charge <= 0.0:
		hud.text += "   BATTERY FLAT! (T restart / G garage)" if mission else "   BATTERY FLAT! (Tab / G to recharge)"
	elif vehicle.has_batteries and vehicle.charge_capacity > 0.0:
		var full := vehicle.charge / vehicle.charge_capacity
		var bars := ceili(full * 10.0)
		hud.text += "   Battery [%s%s] %d%%" % ["|".repeat(bars), ".".repeat(10 - bars), roundi(full * 100.0)]
	var t := ""
	var accessories := vehicle.button_summary() # e.g. ["1  Spring x2"]
	if not accessories.is_empty():
		t += "     ".join(accessories) + "\n"
	var fly_keys := "W/S  drive / reverse     A/D  steer"
	if vehicle.hovering:
		fly_keys = "W/S  up / down     A/D  turn     Arrows  fly about"
	elif vehicle.flying:
		fly_keys = "W/S  throttle     A/D  bank and turn     Up/Down  nose down / up"
	keys_label.text = t + fly_keys + "     Space  brake     Q/E  turn camera     Shift+W/S  tilt camera     C  camera back\n" + keys
