extends Node3D
## A lighthouse lamp that's out until a world task is done (#103), then lights up
## and sweeps its beams round. The lighthouse in data/town.json names the task
## with "lit_by"; world/town.gd puts this lamp in the lamp room, and the kit
## draws the lamp-room glass dark (world/building_kit.gd, tower).
##
## Hears about the task from world_task.gd (the "task_listeners" group), and
## checks Game.world_state when it starts, so a done task stays lit.
## No class_name (see CLAUDE.md): preload it.

const LAMP := Color("#fff2b0")
## Seconds for the beams to go round once.
@export var turn_time := 6.0
## How far the beams reach, in metres.
@export var beam_length := 40.0
## How see-through the beams are: 0 invisible, 1 solid.
@export var beam_alpha := 0.12

var task_id := ""
var radius := 1.5 # the lamp's radius (town.gd sets it from the tower's size)
var lit := false
var _beams: Node3D
var _glow: MeshInstance3D
var _light: OmniLight3D


func _ready() -> void:
	add_to_group("task_listeners")
	_glow = MeshInstance3D.new()
	var bulb := CylinderMesh.new()
	bulb.top_radius = radius + 0.02
	bulb.bottom_radius = radius + 0.02
	bulb.height = 2.62
	_glow.mesh = bulb
	var m := StandardMaterial3D.new()
	m.albedo_color = LAMP
	m.emission_enabled = true
	m.emission = LAMP
	m.emission_energy_multiplier = 2.5
	_glow.material_override = m
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glow)
	_light = OmniLight3D.new()
	_light.light_color = LAMP
	_light.light_energy = 3.0
	_light.omni_range = 30.0
	add_child(_light)
	_beams = Node3D.new()
	add_child(_beams)
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam_mat.albedo_color = Color(Color("#ffe066"), beam_alpha)
	for side: float in [-1.0, 1.0]: # two beams, back to back
		var cone := CylinderMesh.new()
		cone.top_radius = radius * 0.6
		cone.bottom_radius = beam_length * 0.08
		cone.height = beam_length
		cone.cap_top = false
		cone.cap_bottom = false
		cone.radial_segments = 12
		var beam := MeshInstance3D.new()
		beam.mesh = cone
		beam.material_override = beam_mat
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Lay the cone on its side, narrow end at the lamp.
		beam.basis = Basis(Vector3.RIGHT, side * PI / 2.0)
		beam.position = Vector3(0, 0, side * beam_length / 2.0)
		_beams.add_child(beam)
	var game := get_node_or_null("/root/Game")
	_show(game != null and game.world_state.get("tasks", {}).get(task_id, false))


func task_done(id: String) -> void:
	if id == task_id:
		_show(true)


func _show(on: bool) -> void:
	lit = on
	_glow.visible = on
	_light.visible = on
	_beams.visible = on
	set_process(on)


func _process(delta: float) -> void:
	_beams.rotate_y(TAU * delta / turn_time)
