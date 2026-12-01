extends SceneTree
## Counts what the GPU is asked to draw on the island (not a test, a measuring
## stick): primitives (triangles), objects and draw calls, for the normal
## (visible) passes and for the shadow passes, from a few camera spots.
## Run under xvfb:
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method gl_compatibility \
##       --resolution 1280x720 --script res://tests/render_probe.gd

const SPOTS := [
	["chase camera at Spawn", null, null],
	["over the town", Vector3(-60, 40, 40), Vector3(-60, 0, -60)],
	["over the Farm", Vector3(150, 45, -60), Vector3(200, 0, -140)],
	["low, looking along the island", Vector3(-100, 8, 150), Vector3(100, 0, -300)],
]

var _frame := 0
var _spot := -1
var _cam: Camera3D


func _initialize() -> void:
	change_scene_to_file("res://world/island.tscn")


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 30:
		return false
	if _frame % 10 != 0:
		return false
	var vp := root.get_viewport()
	if _spot >= 0:
		var v := Viewport.RENDER_INFO_TYPE_VISIBLE
		var s := Viewport.RENDER_INFO_TYPE_SHADOW
		print("PROBE %-32s visible: %7d tris %4d objects %4d draws | shadows: %7d tris %4d objects %4d draws" % [
			SPOTS[_spot][0],
			vp.get_render_info(v, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
			vp.get_render_info(v, Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
			vp.get_render_info(v, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			vp.get_render_info(s, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
			vp.get_render_info(s, Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
			vp.get_render_info(s, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)])
	_spot += 1
	if _spot >= SPOTS.size():
		quit(0)
		return true
	var at = SPOTS[_spot][1]
	if at != null:
		if _cam == null:
			_cam = Camera3D.new()
			_cam.far = 4000.0
			current_scene.add_child(_cam)
		_cam.position = at
		_cam.look_at(SPOTS[_spot][2])
		_cam.make_current()
	return false
