extends Control
## Picture-first playground dashboard: score, course pips, stars, battery and
## big toy buttons. Words live in tooltips; numbers and pictures carry play.

const Icon := preload("res://garage/ui_icon.gd")
const Photos := preload("res://garage/thumbnails.gd")

var playground: Node
var _score: Label
var _record: Label
var _course: Label
var _combo: Label
var _speed: Label
var _charge: Control
var _jump_record: Label
var _meter: Control
var _combo_fraction := 0.0
var _charge_fraction := 0.0
var _event: HBoxContainer
var _event_icon: Control
var _event_number: Label
var _event_left := 0.0
var _stars: Array[Control] = []
var _sound_button: Button
var _toy_badges: Array[Label] = []
var _accessory_panel: PanelContainer
var _accessory_buttons: Array[Button] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var score_panel := _panel(Vector2(20, 20))
	var score_row := _row(score_panel)
	score_row.add_child(Icon.make("star", 46))
	var numbers := VBoxContainer.new()
	score_row.add_child(numbers)
	_score = _number(numbers, 34)
	_record = _number(numbers, 16)
	_record.modulate = Color("#a4b8d1")
	_record.tooltip_text = "Your best playground score"
	for i in 3:
		var star := Icon.make("star", 22)
		score_row.add_child(star)
		_stars.append(star)

	var course_panel := _panel(Vector2(-156, 20), true)
	var course_row := _row(course_panel)
	course_row.add_child(Icon.make("ring", 38))
	_course = _number(course_row, 27)
	_combo = _number(course_row, 27)
	_combo.modulate = Color("#50e1b0")
	_combo.custom_minimum_size.x = 60
	course_panel.tooltip_text = "Drive through the gold ring. Link stunts quickly for a bigger multiplier. T starts a fresh run."
	_meter = _make_meter(Vector2(272, 6), func(): return _combo_fraction)
	_meter.position = Vector2(-136, 91)
	_meter.anchor_left = 0.5
	_meter.anchor_right = 0.5
	_meter.size = Vector2(272, 6)
	_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_meter)

	var utility := HBoxContainer.new()
	utility.anchor_left = 1
	utility.anchor_right = 1
	utility.position = Vector2(-208, 20)
	utility.add_theme_constant_override("separation", 8)
	add_child(utility)
	_sound_button = _button(utility, "sound", "Sound on / off", func():
		playground.sound.enabled = not playground.sound.enabled
		_sound_button.modulate.a = 1.0 if playground.sound.enabled else 0.45)
	_button(utility, "undo", "Fresh playground: reset toys and score (T)", playground.restart)
	_button(utility, "build", "Back to the garage (G)", func(): playground.get_parent().get_tree().root.get_node("Game").go_to_garage())

	var drive_panel := _panel(Vector2(20, -105))
	drive_panel.anchor_top = 1
	drive_panel.anchor_bottom = 1
	var drive_row := _row(drive_panel)
	drive_row.add_child(Icon.make("power", 42))
	_speed = _number(drive_row, 32)
	var unit := _number(drive_row, 14)
	unit.text = "km/h"
	var battery := VBoxContainer.new()
	drive_row.add_child(battery)
	battery.add_child(Icon.make("battery", 24))
	_charge = _make_meter(Vector2(48, 6), func(): return _charge_fraction)
	battery.add_child(_charge)
	_button(drive_row, "tippy", "Flip upright (R)", func(): playground.main.vehicle.request_reset())
	drive_row.add_child(Icon.make("jump", 28))
	_jump_record = _number(drive_row, 16)
	_jump_record.tooltip_text = "Your best landed jump"
	drive_panel.tooltip_text = "W/S or triggers: drive. A/D or left stick: steer. Space/LB: brake. Q/E or right stick: camera. Tab/Back: next vehicle."
	_accessory_panel = _panel(Vector2(-110, -105), true)
	_accessory_panel.anchor_top = 1
	_accessory_panel.anchor_bottom = 1
	var accessory_row := _row(_accessory_panel)
	for n in range(1, 4):
		var action := "accessory_%d" % n
		var button := _button(accessory_row, "wire", "Accessory %d: tap to activate, hold to reel or power it" % n, func(): pass)
		button.button_down.connect(Input.action_press.bind(action))
		button.button_up.connect(Input.action_release.bind(action))
		var badge := _number(button, 16)
		badge.text = str(n)
		badge.position = Vector2(3, 0)
		_accessory_buttons.append(button)

	var toys_panel := _panel(Vector2(-466, -105))
	toys_panel.anchor_left = 1
	toys_panel.anchor_right = 1
	toys_panel.anchor_top = 1
	toys_panel.anchor_bottom = 1
	var toys_row := _row(toys_panel)
	for toy in [["ball", "big_ball"], ["parts", "crate"], ["float", "barrel"], ["build", "plank"], ["jump", "ramp"]]:
		var b := _button(toys_row, toy[0], "Add a %s in front of your vehicle" % toy[1], playground.spawn_toy.bind(toy[1]))
		if toy[1] != "ramp":
			# Real photos make crate, barrel and plank unambiguous to a young player.
			b.get_child(0).queue_free()
			var prop_kit := preload("res://world/prop_kit.gd")
			var photo := TextureRect.new()
			photo.texture = Photos.photo(self, prop_kit.look(toy[1]), 48)
			photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
			photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			b.add_child(photo)
		var badge := Label.new()
		badge.text = "RB"
		badge.add_theme_font_size_override("font_size", 13)
		badge.add_theme_color_override("font_color", Color("#ffe080"))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(badge)
		_toy_badges.append(badge)
		b.tooltip_text += " (F / RB adds it; V / D-pad up picks the next toy)"
	_button(toys_row, "pin", "Rebuild the bowling pins", playground.reset_pins)
	_button(toys_row, "remove", "Clear the toys you added", playground.clear_toys)

	_event = HBoxContainer.new()
	_event.anchor_left = 0.5
	_event.anchor_right = 0.5
	_event.position = Vector2(-100, 145)
	_event.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event.add_theme_constant_override("separation", 16)
	_event_icon = Icon.make("ring", 58)
	_event.add_child(_event_icon)
	_event_number = _number(_event, 40)
	_event_number.add_theme_constant_override("outline_size", 8)
	_event_number.add_theme_color_override("font_outline_color", Color("#142237"))
	add_child(_event)
	_event.visible = false
	# HBoxContainer fills children vertically by default. Keep pictures square
	# beside taller numbers, particularly the three small score stars.
	for icon in find_children("*", "Control", true, false):
		if icon is Icon:
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _process(delta: float) -> void:
	var p := playground
	_score.text = str(p.score)
	_record.text = "★  %d" % p.best_score
	_course.text = "%d / %d" % [p.ring_index, p.rings.size()]
	_combo.text = "×%d" % maxi(p.combo, 1)
	_combo_fraction = p.combo_left / float(p.data.get("combo_seconds", 6))
	_meter.queue_redraw()
	for i in _stars.size():
		_stars[i].modulate.a = 1.0 if p.score >= p.data.stars[i] else 0.2
	for i in _toy_badges.size():
		_toy_badges[i].visible = p.selected_toy == i
	if is_instance_valid(p.main.vehicle):
		_speed.text = str(roundi(p.main.vehicle.speed_kmh()))
		_charge_fraction = p.main.vehicle.charge / maxf(p.main.vehicle.charge_capacity, 0.01)
		_charge.queue_redraw()
		var has_accessories := false
		for i in _accessory_buttons.size():
			var n := i + 1
			var wired: bool = p.main.vehicle.parts.any(func(part): return int(part.get("button", 0)) == n)
			_accessory_buttons[i].visible = wired
			has_accessories = has_accessories or wired
		_accessory_panel.visible = has_accessories
	_jump_record.text = "%.1f m" % p.best_jump
	_event_left = maxf(0.0, _event_left - delta)
	_event.visible = _event_left > 0
	_event.modulate.a = minf(1, _event_left * 2)
	_event.position.y = 145 - maxf(0, 0.3 - _event_left) * 25


func _exit_tree() -> void:
	for n in range(1, 4):
		Input.action_release("accessory_%d" % n)


func celebrate(kind: String, number: String) -> void:
	_event_icon.kind = kind
	_event_number.text = number
	_event_left = 1.7


func _panel(at: Vector2, centered := false) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.08, 0.14, 0.92)
	style.border_color = Color(0.35, 0.55, 0.7, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(18)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	panel.position = at
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	if centered:
		panel.anchor_left = 0.5
		panel.anchor_right = 0.5
	add_child(panel)
	return panel


func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	return row


func _number(parent: Control, pixels: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", Color("#f4f8ff"))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(label)
	return label


## A thin gauge without ProgressBar's font-height minimum (even with its text hidden).
func _make_meter(minimum: Vector2, value: Callable) -> Control:
	var bar := Control.new()
	bar.custom_minimum_size = minimum
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#23364e")
	background.set_corner_radius_all(3)
	var fill: StyleBoxFlat = background.duplicate()
	fill.bg_color = Color("#50e1b0")
	bar.draw.connect(func():
		bar.draw_style_box(background, Rect2(Vector2.ZERO, bar.size))
		var fraction := clampf(float(value.call()), 0, 1)
		if fraction > 0:
			bar.draw_style_box(fill, Rect2(Vector2.ZERO, Vector2(bar.size.x * fraction, bar.size.y))))
	return bar


func _button(parent: Control, kind: String, tip: String, action: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(54, 54)
	button.focus_mode = Control.FOCUS_NONE
	button.tooltip_text = tip
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#23364e")
	style.set_corner_radius_all(12)
	button.add_theme_stylebox_override("normal", style)
	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = Color("#3a5877")
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.pressed.connect(action)
	parent.add_child(button)
	var icon := Icon.make(kind, 36)
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 9
	icon.offset_top = 9
	icon.offset_right = -9
	icon.offset_bottom = -9
	button.add_child(icon)
	return button
