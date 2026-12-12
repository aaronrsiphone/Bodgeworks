class_name InputSetup
## Sets up the controls in code so they're easy to read and change.
## Keyboard and an Xbox-style gamepad both work.


static func ensure_actions() -> void:
	_action("accelerate", [_key(KEY_W), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_action("reverse", [_key(KEY_S), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	_action("steer_left", [_key(KEY_A), _axis(JOY_AXIS_LEFT_X, -1.0)])
	_action("steer_right", [_key(KEY_D), _axis(JOY_AXIS_LEFT_X, 1.0)])
	# Fly: move a hovering helicopter or drone forwards, back, left and right (W/S
	# are up and down, A/D turn it). On the ground they drive like W/S/A/D, so the
	# arrow keys still work for cars. See main.gd.
	# The number pad's arrows (8, 2, 4, 6) do the same, with Num Lock on or off.
	_action("fly_forward", [_key(KEY_UP), _key(KEY_KP_8), _axis(JOY_AXIS_LEFT_Y, -1.0)])
	_action("fly_back", [_key(KEY_DOWN), _key(KEY_KP_2), _axis(JOY_AXIS_LEFT_Y, 1.0)])
	_action("fly_left", [_key(KEY_LEFT), _key(KEY_KP_4), _button(JOY_BUTTON_DPAD_LEFT)])
	_action("fly_right", [_key(KEY_RIGHT), _key(KEY_KP_6), _button(JOY_BUTTON_DPAD_RIGHT)])
	# Brake and restart moved off B and X so the face buttons are free for accessories.
	_action("brake", [_key(KEY_SPACE), _button(JOY_BUTTON_LEFT_SHOULDER)])
	_action("reset_vehicle", [_key(KEY_R), _button(JOY_BUTTON_Y)])
	_action("next_vehicle", [_key(KEY_TAB), _button(JOY_BUTTON_BACK)])
	_action("garage", [_key(KEY_G), _button(JOY_BUTTON_START)])
	_action("restart_mission", [_key(KEY_T), _button(JOY_BUTTON_DPAD_DOWN)])
	_action("playground_toy", [_key(KEY_F), _button(JOY_BUTTON_RIGHT_SHOULDER)])
	_action("playground_next_toy", [_key(KEY_V), _button(JOY_BUTTON_DPAD_UP)])
	# Accessory buttons: fire every part wired to that button in the garage.
	_action("accessory_1", [_key(KEY_1), _button(JOY_BUTTON_A)])
	_action("accessory_2", [_key(KEY_2), _button(JOY_BUTTON_X)])
	_action("accessory_3", [_key(KEY_3), _button(JOY_BUTTON_B)])
	# Driving camera (camera/chase_camera.gd): Q/E or the right stick swing it round
	# the vehicle; the right stick up/down raises or lowers it (Shift+W/S does too,
	# handled in the camera). C or pressing the right stick in puts it back behind.
	_action("camera_left", [_key(KEY_Q), _axis(JOY_AXIS_RIGHT_X, -1.0)])
	_action("camera_right", [_key(KEY_E), _axis(JOY_AXIS_RIGHT_X, 1.0)])
	_action("camera_up", [_axis(JOY_AXIS_RIGHT_Y, -1.0)])
	_action("camera_down", [_axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_action("camera_reset", [_key(KEY_C), _button(JOY_BUTTON_RIGHT_STICK)])

	# --- Garage (building with a gamepad) ---
	# The mouse and keyboard keys for building are handled in garage.gd, so most of
	# these are pad-only. The garage looks at whichever was used last.
	# Left stick moves the on-screen cursor; the D-pad steps it about one cell.
	_action("garage_cursor_left", [_axis(JOY_AXIS_LEFT_X, -1.0)])
	_action("garage_cursor_right", [_axis(JOY_AXIS_LEFT_X, 1.0)])
	_action("garage_cursor_up", [_axis(JOY_AXIS_LEFT_Y, -1.0)])
	_action("garage_cursor_down", [_axis(JOY_AXIS_LEFT_Y, 1.0)])
	_action("garage_step_left", [_button(JOY_BUTTON_DPAD_LEFT)])
	_action("garage_step_right", [_button(JOY_BUTTON_DPAD_RIGHT)])
	_action("garage_step_up", [_button(JOY_BUTTON_DPAD_UP)])
	_action("garage_step_down", [_button(JOY_BUTTON_DPAD_DOWN)])
	# Right stick (and the arrow keys) turn the camera; triggers zoom.
	_action("garage_orbit_left", [_key(KEY_LEFT), _key(KEY_KP_4), _axis(JOY_AXIS_RIGHT_X, -1.0)])
	_action("garage_orbit_right", [_key(KEY_RIGHT), _key(KEY_KP_6), _axis(JOY_AXIS_RIGHT_X, 1.0)])
	_action("garage_orbit_up", [_key(KEY_UP), _key(KEY_KP_8), _axis(JOY_AXIS_RIGHT_Y, -1.0)])
	_action("garage_orbit_down", [_key(KEY_DOWN), _key(KEY_KP_2), _axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_action("garage_zoom_in", [_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_action("garage_zoom_out", [_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	# Buttons. Start (the "garage" action above) is Test Drive. A also presses
	# whichever on-screen button the cursor is over, so tip, roll, wire, save and
	# load need no button of their own.
	_action("garage_place", [_button(JOY_BUTTON_A)])
	_action("garage_remove", [_button(JOY_BUTTON_B)])
	_action("garage_rotate", [_button(JOY_BUTTON_Y)])
	_action("garage_remove_mode", [_button(JOY_BUTTON_X)]) # like the X key
	_action("garage_prev_part", [_button(JOY_BUTTON_LEFT_SHOULDER)])
	_action("garage_next_part", [_button(JOY_BUTTON_RIGHT_SHOULDER)])
	_action("garage_mirror", [_button(JOY_BUTTON_RIGHT_STICK)]) # press the right stick in
	_action("garage_undo", [_button(JOY_BUTTON_BACK)])


static func _action(action: StringName, events: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.2)
	for e in events:
		InputMap.action_add_event(action, e)


static func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


static func _button(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	return e


static func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	return e
