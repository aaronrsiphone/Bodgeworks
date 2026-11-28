class_name GarageCamera
extends Camera3D
## Orbits around a point. Right-drag to turn, scroll to zoom, middle-drag to slide.
## Arrow keys / Q E also turn, for when there's no mouse.
## On a gamepad: right stick turns, triggers zoom (actions in world/input_setup.gd).

## How fast the gamepad triggers zoom: 1.0 = twice as close in about 0.7 seconds.
@export var pad_zoom_speed := 1.0

@export var focus := Vector3(0.5, 0.5, 1.0)
@export var distance := 12.0
@export var yaw := deg_to_rad(-35.0)
@export var pitch := deg_to_rad(-30.0)

var dragging := false
var _pan := false


func _ready() -> void:
	_apply()


func _process(delta: float) -> void:
	# Not the built-in ui_* actions: those include the left stick and D-pad,
	# which move the build cursor in the garage.
	var turn := Input.get_axis("garage_orbit_left", "garage_orbit_right")
	var tilt := Input.get_axis("garage_orbit_down", "garage_orbit_up")
	if Input.is_key_pressed(KEY_Q): turn -= 1.0
	if Input.is_key_pressed(KEY_E): turn += 1.0
	var zoom := Input.get_axis("garage_zoom_in", "garage_zoom_out") # in = closer
	if turn != 0.0 or tilt != 0.0 or zoom != 0.0:
		yaw -= turn * delta * 2.0
		pitch = clampf(pitch + tilt * delta * 1.5, deg_to_rad(-85), deg_to_rad(-5))
		distance = clampf(distance * exp(zoom * pad_zoom_speed * delta), 3.0, 40.0)
		_apply()


## Returns true if it used the event.
func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				distance = maxf(distance * 0.9, 3.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				distance = minf(distance * 1.1, 40.0)
			MOUSE_BUTTON_MIDDLE:
				_pan = event.pressed
			_:
				return false
		_apply()
		return true
	if event is InputEventMouseMotion:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and event.relative.length() > 0.0:
			dragging = true
			yaw -= event.relative.x * 0.008
			pitch = clampf(pitch - event.relative.y * 0.008, deg_to_rad(-85), deg_to_rad(-5))
			_apply()
			return true
		if _pan:
			var right := global_basis.x
			var fwd := Vector3(global_basis.z.x, 0, global_basis.z.z).normalized()
			focus += (-right * event.relative.x + -fwd * event.relative.y) * distance * 0.002
			_apply()
			return true
	return false


func _apply() -> void:
	var dir := Vector3(0, 0, 1).rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw)
	global_position = focus + dir * distance
	look_at(focus)
