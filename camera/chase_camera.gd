class_name ChaseCamera
extends Camera3D
## Follows behind the target, smoothly. The player can swing it round the
## vehicle (Q/E, right stick left/right) and raise or lower it (Shift+W/S,
## right stick up/down). C (or pressing the right stick in) puts it back behind.

@export var target: Node3D
@export var distance := 9.0 # metres behind the vehicle (at the starting tilt)
@export var height := 3.5 # metres above it (at the starting tilt)
@export var smoothing := 4.0 # bigger = the camera catches up faster
@export var orbit_speed := 120.0 # degrees per second when swinging round (Q/E)
@export var tilt_speed := 60.0 # degrees per second when raising/lowering (Shift+W/S)
@export var min_tilt := -5.0 # degrees: lowest the camera goes (a bit below the vehicle's middle)
@export var max_tilt := 80.0 # degrees: highest (nearly straight overhead; 90 breaks look_at)

## How far the player has swung the camera round from "behind", in degrees.
var orbit := 0.0
## How high the camera looks down from, in degrees (0 = level with the vehicle).
## Starts at the angle distance and height give, so the default view is unchanged.
var tilt := 0.0

var _last_back := Vector3.BACK


func _ready() -> void:
	tilt = _start_tilt()


func _process(delta: float) -> void:
	_read_input(delta)
	if target == null or not is_instance_valid(target):
		return
	var t := target.get_global_transform_interpolated()
	# "Behind" ignores tilt, and keeps the last good direction if we're flipped over.
	var back := t.basis.z
	back.y = 0.0
	if back.length() > 0.3:
		_last_back = back.normalized()
	var focus := t.origin + Vector3.UP * 1.0
	global_position = global_position.lerp(_spot(focus), 1.0 - exp(-smoothing * delta))
	look_at(focus)


## True while Shift is held: then W/S (and the up/down arrows) tilt the camera
## instead of driving. main.gd checks this too, so the vehicle doesn't move.
static func tilting() -> bool:
	return Input.is_physical_key_pressed(KEY_SHIFT)


func _read_input(delta: float) -> void:
	if not InputMap.has_action("camera_left"):
		return # actions not set up (e.g. a test scene without InputSetup)
	orbit += Input.get_axis("camera_left", "camera_right") * orbit_speed * delta
	orbit = wrapf(orbit, -180.0, 180.0)
	var up := Input.get_axis("camera_down", "camera_up")
	if tilting():
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_KP_8):
			up += 1.0
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_KP_2):
			up -= 1.0
	tilt = clampf(tilt + clampf(up, -1.0, 1.0) * tilt_speed * delta, min_tilt, max_tilt)
	if Input.is_action_just_pressed("camera_reset"):
		reset_view()


## Back to the normal spot behind the vehicle.
func reset_view() -> void:
	orbit = 0.0
	tilt = _start_tilt()


## Where the camera wants to be: on a ball round the focus point, swung round
## from "behind" by orbit and raised by tilt.
func _spot(focus: Vector3) -> Vector3:
	var reach := Vector2(distance, height).length()
	var dir := _last_back.rotated(Vector3.UP, deg_to_rad(orbit))
	var a := deg_to_rad(tilt)
	return focus + dir * reach * cos(a) + Vector3.UP * reach * sin(a)


func _start_tilt() -> float:
	return rad_to_deg(atan2(height, distance))


## Jump straight to the target (after spawning a new vehicle). Keeps the
## player's chosen angle, so Tab and respawn don't undo it.
func snap() -> void:
	if target:
		var back := target.global_basis.z
		back.y = 0.0
		if back.length() > 0.3:
			_last_back = back.normalized()
		var focus := target.global_position + Vector3.UP
		global_position = _spot(focus)
		look_at(focus)
