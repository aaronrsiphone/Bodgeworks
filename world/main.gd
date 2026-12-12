extends Node3D
## A map you drive on (the test map and the island): spawns vehicles from
## blueprints and drives one of them with the player's controls.
##
## The test map: Tab swaps the vehicle for the next starter, fresh at the start,
## and G goes to the garage (the map starts fresh next time).
##
## Your fleet (fleet_mode, on the island): every vehicle you bring out stays in the world.
## G goes to the garage and the world waits, frozen, exactly as you left it
## (Game.go_to_garage calls park). Start brings you back (Game.test_drive calls
## arrive) with the new build parked at the start, next to whatever's already
## there. Tab swaps which vehicle you drive; the others stay put, brakes on (a
## hovering one keeps hovering). So a helicopter can hold a crate in the air while
## you fetch a flatbed from the garage, drive it underneath, swap back and let go.
## A mission is different: one vehicle, and G throws the run away.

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

## On: vehicles you bring out stay in the world, Tab swaps between them, and a
## garage trip keeps the world (the island turns this on). Off: Tab brings the next starter.
@export var fleet_mode := false
## The most vehicles out at once; bringing out one more takes away the oldest parked one.
@export var max_vehicles := 8
## Metres between vehicles parked at the start.
@export var park_spacing := 7.0
## Optional arcade activities; the island and missions keep their own objectives.
@export var playground_enabled := false
var playground: Node3D

var keys_label: Label
var vehicle: Vehicle # the one you're driving
var fleet: Array[Vehicle] = [] # every vehicle in the world, oldest first (includes `vehicle`)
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
	if playground_enabled:
		playground = preload("res://world/playground.gd").new()
		playground.name = "Playground"
		add_child(playground)


## Swap the vehicle you're driving for entry `index` (the garage build, then the
## starters and saves), fresh at the start. Used for missions, tests and falling off the world.
func spawn_vehicle(index: int) -> void:
	_index = wrapi(index, 0, _entries.size())
	if vehicle:
		fleet.erase(vehicle)
		vehicle.queue_free()
	var v := Vehicle.new()
	v.build(_entries[_index])
	v.transform = _start_for(v).transform
	_add(v)


## Back from the garage with a build: park it at the start beside the others and drive it.
func arrive(bp: Dictionary) -> void:
	camera.make_current()
	for v in fleet:
		v.parked_away = false
	var v := Vehicle.new()
	v.build(bp)
	v.transform = _free_spot(_start_for(v).transform)
	# Too many out: the oldest one you're not driving goes back.
	while fleet.size() >= max_vehicles:
		var old := fleet[0]
		fleet.remove_at(0)
		old.queue_free()
	_add(v)


## Leaving for the garage (Game.go_to_garage asks). True = keep this world for the trip back.
func park() -> bool:
	if mission != null or not fleet_mode:
		return false
	for v in fleet:
		_let_go_of_controls(v)
		v.parked_away = true
	return true


## Drive the next (step 1) or previous (-1) vehicle in the fleet.
func switch_vehicle(step := 1) -> void:
	if fleet.size() < 2:
		return
	var i := fleet.find(vehicle)
	_drive(fleet[wrapi(i + step, 0, fleet.size())])


func _add(v: Vehicle) -> void:
	add_child(v)
	fleet.append(v)
	_drive(v)


func _drive(v: Vehicle) -> void:
	if vehicle and is_instance_valid(vehicle) and vehicle != v:
		_let_go_of_controls(vehicle)
	vehicle = v
	_accessory_was_down = [false, false, false, false]
	camera.target = v
	camera.snap()


## A parked vehicle: no throttle, no steering, brakes on, buttons up. A hovering
## one holds its height (its flight computer does that with no input).
func _let_go_of_controls(v: Vehicle) -> void:
	v.throttle = 0.0
	v.steer = 0.0
	v.fly = Vector2.ZERO
	v.brake = true
	v.held = [false, false, false, false]


## In a mission you always start at the mission's start. Free driving, a boat starts in the pond.
func _start_for(v: Vehicle) -> Marker3D:
	return pond_spawn if mission == null and v.water_only() else spawn


## The start, or the first spot beside it (stepping out sideways, right then
## left) with no other vehicle in the way.
func _free_spot(start: Transform3D) -> Transform3D:
	for k in 12:
		var side := ceili(k / 2.0) * (1 if k % 2 == 1 else -1)
		var at := start
		at.origin += start.basis.x * side * park_spacing
		var clear := true
		for v in fleet:
			var d := v.global_position - at.origin
			d.y = 0.0
			if d.length() < park_spacing * 0.8:
				clear = false
				break
		if clear:
			return at
	return start.translated(Vector3.UP * 4.0) # everywhere's full: drop it in from above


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
	# Forget vehicles that are gone (tests and the Detacher free some), and a
	# parked one that fell off the world just goes.
	fleet.assign(fleet.filter(func(x: Object) -> bool: return is_instance_valid(x) and not x.is_queued_for_deletion()))
	for v in fleet.duplicate():
		if v != vehicle and v.global_position.y < -30.0:
			fleet.erase(v)
			v.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_vehicle"):
		vehicle.request_reset()
	elif event.is_action_pressed("next_vehicle") and mission == null:
		if fleet_mode:
			switch_vehicle(-1 if Input.is_key_pressed(KEY_SHIFT) else 1)
		else:
			spawn_vehicle(_index + 1)
	elif event.is_action_pressed("garage"):
		Game.go_to_garage()


func _process(_delta: float) -> void:
	if vehicle == null:
		return
	var keys := "R  flip upright     G  back to garage"
	if mission == null and not fleet_mode:
		keys = "R  flip upright     Tab  next vehicle     G  back to garage"
	elif mission == null:
		keys = "R  flip upright     G  garage (get another vehicle)"
		if fleet.size() > 1:
			keys = "R  flip upright     Tab  swap vehicle (%d of %d)     G  garage (get another vehicle)" % [fleet.find(vehicle) + 1, fleet.size()]
	hud.text = "%s   %d km/h   %d kg" % [vehicle.blueprint_name, roundi(vehicle.speed_kmh()), roundi(vehicle.mass)]
	# Battery gauge: only for vehicles with Battery parts, but everyone hears when it's flat.
	if vehicle.battery_use > 0.0 and vehicle.charge <= 0.0:
		hud.text += "   BATTERY FLAT! (T restart / G garage)" if mission else ("   BATTERY FLAT! (find a charger, or G for another vehicle)" if fleet_mode else "   BATTERY FLAT! (Tab / G to recharge)")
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
