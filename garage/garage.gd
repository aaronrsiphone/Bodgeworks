extends Node3D
## The garage: build vehicles out of parts like Lego.
##
##   Left click   place the see-through "ghost" part
##   Right click  remove the part under the mouse
##   Right drag   turn the camera      Scroll  zoom      Middle drag  slide
##   1-9          pick a part          R       rotate the part
##   Ctrl+Z       undo                 G       test drive
##   M            mirror mode: every part you add or remove gets a twin on the other side
##   B            wire mode: click a part (like a spring) to give it button 1, 2, 3 or none
##
## Gamepad (Xbox layout; the actions are in world/input_setup.gd):
##   Left stick   move the cursor      D-pad   step the cursor about one cell
##   A            add part             B       remove part      Y   rotate
##   LB / RB      previous / next part X       wire mode        Press right stick: mirror
##   Right stick  turn the camera      Triggers zoom
##   Back         undo                 Start   test drive
## The cursor is a ring on the screen that works just like the mouse pointer, so it
## snaps to faces the same way (onto plates, onto big parts, mirror mode and all).
## The screen shows pad hints when the pad was the last thing you touched.

const BUDGET := 60 # most parts a vehicle can have
const LIMIT := 12 # how far from the middle you can build (in cells)
const FLOOR_Y := -0.5 # the floor is the bottom of the y = 0 cells

@onready var camera: GarageCamera = $Camera
@onready var build_root: Node3D = $Build

## Badge colours for buttons 1, 2, 3 (they match the gamepad's A, X and B).
const BUTTON_COLORS := [Color("#9a9a9a"), Color("#5fd35f"), Color("#4fa3ff"), Color("#ff5a4f")]

## Every part in the build, in the order it was added. Each is a "placed part":
##   {"part": id, "cell": Vector3i, "rot": 0-5, "button": 0-3, "node": StaticBody3D}
## A cell holds one full part plus thin parts (plates, walls) on its faces, and a
## big part fills several cells, so look parts up with part_at() / parts_in().
var parts: Array[Dictionary] = []
var part_ids: Array[String] = []
var selected := ""
var rot := 0
## Wire mode: clicks set a part's accessory button instead of adding parts.
var wiring := false

## Mirror mode. The mirror line sits at x = mirror_x2 / 2. We store it doubled so it is
## always a whole number: even = through the middle of a cell, odd = on the edge between two.
var mirror_on := false
var mirror_x2 := 0

var _undo: Array = []
var _ghost: Node3D
var _mirror_ghost: Node3D # the twin ghost on the other side of the mirror line
var _mirror_line: MeshInstance3D
var _mirror_button: Button
var _ghost_cell := Vector3i.ZERO
var _ghost_ok := false
var _ghost_reason := ""
var _right_down := false

var _info: RichTextLabel
var _help: Label
var _wire_button: Button
var _name_edit: LineEdit
var _load_menu: OptionButton
var _part_buttons := {}
var _toast: Label
var _toast_time := 0.0
var _bad_material: StandardMaterial3D

## --- Gamepad ---
## How fast the stick moves the cursor, in screen heights per second at full tilt.
@export var pad_cursor_speed := 0.7
## Stick tilt smaller than this is ignored (worn sticks drift a little).
@export var pad_deadzone := 0.2
## True when the gamepad was used last: the cursor ring and pad hints show.
var using_pad := false
## Where the pad cursor is on the screen, in pixels.
var pad_cursor := Vector2.ZERO
var _cursor: Control # the ring drawn at pad_cursor
var _undo_button: Button
var _drive_button: Button


func _ready() -> void:
	_bad_material = StandardMaterial3D.new()
	_bad_material.albedo_color = Color(1, 0.2, 0.2, 0.45)
	_bad_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	for id in PartCatalog.parts().keys():
		part_ids.append(id)
	_build_ui()

	if Game.blueprint.is_empty():
		_load_blueprint(PartCatalog.load_blueprint("res://data/blueprints/buggy.json"))
		_name_edit.text = "My Vehicle"
		_changed()
	else:
		_load_blueprint(Game.blueprint)
	_build_mirror_line()
	_select(part_ids[0])


# --- building --------------------------------------------------------------

func place(cell: Vector3i, id: String, r := 0, button := 0) -> Dictionary:
	var def := PartCatalog.get_part(id)
	r = _fix_rot(def, r)
	# The whole body turns with the part, so its boxes and its look turn together.
	var body := StaticBody3D.new()
	body.position = Vector3(cell)
	body.basis = PartCatalog.rot_basis(r)
	# The mouse ray hits the part's real boxes, so you point at what you can see
	# (a plate is thin, so the space above it is empty). Placing still snaps to cells.
	for b in PartCatalog.shape_boxes(def):
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b.size
		shape.shape = box
		shape.position = b.offset
		body.add_child(shape)
	var visual := PartVisuals.create(id, def)
	visual.name = "Look"
	body.add_child(visual)
	build_root.add_child(body)
	var part := {"part": id, "cell": cell, "rot": r, "button": 0, "node": body}
	body.set_meta("part", part) # so the mouse ray can tell which part it hit
	parts.append(part)
	set_button(part, button)
	return part


## e.g. wheels always face forward, blocks can't point down.
func _fix_rot(def: Dictionary, r: int) -> int:
	return r if r >= 0 and r < PartCatalog.rot_count(def) else 0


## The part filling this cell: the full part if there is one, else a thin part
## on one of its faces, else {} (empty).
func part_at(cell: Vector3i) -> Dictionary:
	var found := {}
	for part in parts_in(cell):
		if not PartCatalog.is_thin(PartCatalog.get_part(part.part)):
			return part
		found = part
	return found


## Every part in this cell (a block and the plate under it, say).
func parts_in(cell: Vector3i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for part in parts:
		if PartCatalog.cells(PartCatalog.get_part(part.part), part.cell, part.rot).has(cell):
			out.append(part)
	return out


## Wire a part to accessory button 1-3, or 0 to unwire it. Only parts that do
## something when pressed (see PartCatalog.BUTTON_BEHAVIOURS) can be wired.
func set_button(part: Dictionary, button: int) -> void:
	if part.is_empty():
		return
	if not PartCatalog.uses_button(PartCatalog.get_part(part.part)):
		button = 0
	part.button = clampi(button, 0, PartCatalog.BUTTON_COUNT)
	_update_badge(part)


## The little number floating over a wired part. In wire mode, parts that
## could be wired but aren't get a grey "–" so you can see what to click.
func _update_badge(part: Dictionary) -> void:
	var badge: Label3D = part.node.get_node_or_null("Badge")
	var can_wire := PartCatalog.uses_button(PartCatalog.get_part(part.part))
	var wanted: bool = part.button > 0 or (wiring and can_wire)
	if not wanted:
		if badge:
			badge.queue_free()
		return
	if badge == null:
		badge = Label3D.new()
		badge.name = "Badge"
		badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		badge.no_depth_test = true # visible even behind other parts
		badge.fixed_size = true # same size on screen however far the camera is
		badge.pixel_size = 0.0012
		badge.font_size = 48
		badge.outline_size = 16
		badge.outline_modulate = Color.BLACK
		badge.position = Vector3(0, 0.7, 0)
		part.node.add_child(badge)
	badge.text = str(part.button) if part.button > 0 else "–"
	badge.modulate = BUTTON_COLORS[part.button]


func set_wiring(on: bool) -> void:
	wiring = on
	if _wire_button:
		_wire_button.set_pressed_no_signal(on)
	for part in parts:
		_update_badge(part)
	_help.text = _help_text()
	_help.add_theme_color_override("font_color", Color("#ffd070") if on else Color.WHITE)
	_update_ghost()


func _help_text() -> String:
	if using_pad:
		if wiring:
			return "WIRE MODE:  A on a spring picks its button (1, 2, 3, off)     B: unwire     X: done"
		return "Left stick: cursor   D-pad: step   A: add   B: remove   Y: rotate   LB/RB: pick part   Right stick: camera   Triggers: zoom   X: wire   Press right stick: mirror   Back: undo"
	if wiring:
		return "WIRE MODE:  left click a spring to pick its button (1, 2, 3, off)     Right click: unwire     B: done"
	return "Left click: add part     Right click: remove     Right drag: turn camera     Scroll: zoom     R: rotate     M: mirror     B: wire buttons     Ctrl+Z: undo"


func remove(part: Dictionary) -> void:
	if parts.has(part):
		part.node.queue_free()
		parts.erase(part)


func clear() -> void:
	for part in parts.duplicate():
		remove(part)


## Why the part `id` (turned `r`) can't go in this cell, or "" if it can.
## Leave id and r out to ask about the selected part. `pending` lists placed parts
## that are about to be added at the same time (the mirror twin), so they count as
## taken, count towards the budget, and count as "touching".
func why_not(cell: Vector3i, id := "", r := -1, pending: Array = []) -> String:
	if id == "":
		id = selected
	var def := PartCatalog.get_part(id)
	r = _fix_rot(def, rot if r < 0 else r)
	var me := {"part": id, "cell": cell, "rot": r}
	var others: Array = []
	others.append_array(parts)
	others.append_array(pending)
	var mine := PartCatalog.slots(me)
	for other in others:
		for slot in PartCatalog.slots(other):
			if mine.has(slot):
				return "There's already a part there"
	for c in PartCatalog.cells(def, cell, r):
		if c.y < 0:
			return "Can't build under the floor"
		if absi(c.x) > LIMIT or absi(c.z) > LIMIT or c.y > LIMIT:
			return "Too far from the middle"
	if others.size() >= BUDGET:
		return "Part budget is full (%d)" % BUDGET
	if not others.is_empty() and not _touches_build(me, others):
		return "Parts have to touch your vehicle"
	return ""


## Why a part (and, in mirror mode, its twin) can't go here, or "" if both can.
func why_not_pair(cell: Vector3i) -> String:
	var reason := why_not(cell)
	if reason != "" or not mirror_on:
		return reason
	var r := _fix_rot(PartCatalog.get_part(selected), rot)
	var twin := mirror_of(selected, cell, r)
	if twin.cell == cell:
		return "" # sitting right on the mirror line: there's only one part
	reason = why_not(twin.cell, selected, twin.rot, [{"part": selected, "cell": cell, "rot": r}])
	if reason != "":
		return "Mirror side: " + reason
	return ""


## True if the part really touches one of the others: their shapes meet face to
## face (or overlap, like a block on a plate). Being in the next cell isn't enough:
## a plate is thin, so a block in the cell above it is floating.
func _touches_build(me: Dictionary, others: Array) -> bool:
	for other in others:
		if PartCatalog.parts_touch(me, other):
			return true
	return false


# --- mirror mode -------------------------------------------------------------

## The cell on the other side of the mirror line.
func mirror_cell(cell: Vector3i) -> Vector3i:
	return Vector3i(mirror_x2 - cell.x, cell.y, cell.z)


## Where the mirror twin of part `id` at `cell`, turned `r`, goes: {"cell", "rot"}.
## For a one-cell part that's just the mirror cell. A big part's own cell is one
## corner, so the twin's corner is worked out from the mirrored cells.
func mirror_of(id: String, cell: Vector3i, r: int) -> Dictionary:
	var def := PartCatalog.get_part(id)
	var twin_rot := mirror_rot(r)
	var lowest := Vector3i(1000, 1000, 1000)
	for c in PartCatalog.cells(def, cell, r):
		lowest = lowest.min(mirror_cell(c))
	var twin_lowest := Vector3i(1000, 1000, 1000)
	for c in PartCatalog.cells(def, Vector3i.ZERO, twin_rot):
		twin_lowest = twin_lowest.min(c)
	return {"cell": lowest - twin_lowest, "rot": twin_rot}


## A mirror swaps left and right, so a part turned to face left (1) faces right (3) in
## the mirror. Facing forward (0) or backward (2) stays the same.
## Anything above 3 (e.g. pointing down or up) has no left or right, so it stays too.
static func mirror_rot(r: int) -> int:
	if r < 0 or r > 3:
		return r
	return (4 - r) % 4


func set_mirror(on: bool) -> void:
	mirror_on = on
	if on:
		# Put the line halfway between the leftmost and rightmost parts. min + max is
		# always whole, so the line lands on a cell middle or a cell edge.
		if parts.is_empty():
			mirror_x2 = 0
		else:
			var lo := 1000
			var hi := -1000
			for part in parts:
				for c in PartCatalog.cells(PartCatalog.get_part(part.part), part.cell, part.rot):
					lo = mini(lo, c.x)
					hi = maxi(hi, c.x)
			mirror_x2 = lo + hi
		_say("Mirror on")
	else:
		_say("Mirror off")
	if _mirror_button:
		_mirror_button.set_pressed_no_signal(on)
	_mirror_line.visible = on
	_mirror_line.position.x = mirror_x2 / 2.0
	_update_ghost()


func _build_mirror_line() -> void:
	# A thin glowing strip on the floor, plus a faint see-through wall above it.
	_mirror_line = MeshInstance3D.new()
	var strip := BoxMesh.new()
	strip.size = Vector3(0.08, 0.02, LIMIT * 2 + 1)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.4, 0.85, 1.0, 0.8)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	strip.material = m
	_mirror_line.mesh = strip
	_mirror_line.position = Vector3(0, FLOOR_Y + 0.02, 0)
	var wall := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(LIMIT * 2 + 1, 3.0)
	var wm := m.duplicate()
	wm.albedo_color = Color(0.4, 0.85, 1.0, 0.08)
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = wm
	wall.mesh = quad
	wall.basis = Basis(Vector3.UP, PI / 2.0) # face sideways, along the x axis
	wall.position.y = 1.5
	_mirror_line.add_child(wall)
	_mirror_line.visible = false
	add_child(_mirror_line)


func to_blueprint() -> Dictionary:
	var list := []
	for part in parts:
		var cell: Vector3i = part.cell
		var entry := {"part": part.part, "pos": [cell.x, cell.y, cell.z], "rot": part.rot}
		if part.button > 0:
			entry["button"] = part.button # only saved when wired
		list.append(entry)
	var vehicle_name := _name_edit.text.strip_edges()
	return {"name": vehicle_name if vehicle_name != "" else "My Vehicle", "parts": list}


func _load_blueprint(bp: Dictionary) -> void:
	clear()
	for entry in bp.get("parts", []):
		var p: Array = entry.get("pos", [0, 0, 0])
		place(Vector3i(int(p[0]), int(p[1]), int(p[2])), entry.get("part", "block"), int(entry.get("rot", 0)), int(entry.get("button", 0)))
	_name_edit.text = bp.get("name", "My Vehicle")
	_changed()


func _snapshot() -> void:
	_undo.append(to_blueprint())
	if _undo.size() > 100:
		_undo.pop_front()


func undo() -> void:
	if _undo.is_empty():
		_say("Nothing to undo")
		return
	_load_blueprint(_undo.pop_back())


func _changed() -> void:
	_tuck_thin_parts()
	Game.blueprint = to_blueprint()
	_update_info()
	_update_ghost()


## A plate under a block shares its cell: shrink the plate's look a hair so it
## hides inside the block instead of flickering where their sides line up.
func _tuck_thin_parts() -> void:
	var tucked := PartCatalog.tucked_thin_parts(parts)
	for i in parts.size():
		var look: Node3D = parts[i].node.get_node("Look")
		look.scale = Vector3.ONE * (PartVisuals.TUCKED_SCALE if tucked.has(i) else 1.0)


# --- mouse and keys --------------------------------------------------------

## Sees every event first, to tell whether the pad or the mouse/keyboard was used last.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		set_using_pad(true)
	elif event is InputEventKey or event is InputEventMouseButton:
		set_using_pad(false)
	elif event is InputEventMouseMotion and event.relative.length() > 3.0:
		set_using_pad(false) # a real nudge of the mouse, not a tiny wobble


## Switch the hints, button labels and cursor ring between pad and mouse/keyboard.
func set_using_pad(on: bool) -> void:
	if on == using_pad:
		return
	using_pad = on
	if on:
		# Start the cursor in the middle of the build, where the camera looks.
		pad_cursor = camera.unproject_position(camera.focus)
	_cursor.visible = on
	_cursor.position = pad_cursor
	_help.text = _help_text()
	_wire_button.text = "Wire (X)" if on else "Wire (B)"
	_mirror_button.text = "Mirror (R3)" if on else "Mirror (M)"
	_undo_button.text = "Undo (Back)" if on else "Undo"
	_drive_button.text = "  Test Drive! (Start)  " if on else "  Test Drive! (G)  "
	_update_ghost()


## Gamepad buttons. (Sticks and triggers are read every frame in _process.)
func _pad_button(event: InputEvent) -> void:
	if event.is_action_pressed("garage_place"):
		if wiring:
			_try_wire(1)
		else:
			_try_place()
	elif event.is_action_pressed("garage_remove"):
		if wiring:
			_try_wire(0)
		else:
			_try_remove()
	elif event.is_action_pressed("garage_rotate"):
		_rotate()
	elif event.is_action_pressed("garage_prev_part"):
		_cycle_part(-1)
	elif event.is_action_pressed("garage_next_part"):
		_cycle_part(1)
	elif event.is_action_pressed("garage_wire"):
		set_wiring(not wiring)
	elif event.is_action_pressed("garage_mirror"):
		set_mirror(not mirror_on)
	elif event.is_action_pressed("garage_undo"):
		undo()
	elif event.is_action_pressed("garage"): # Start
		_test_drive()
	else:
		var step := Vector2(
			int(event.is_action_pressed("garage_step_right")) - int(event.is_action_pressed("garage_step_left")),
			int(event.is_action_pressed("garage_step_down")) - int(event.is_action_pressed("garage_step_up")))
		if step != Vector2.ZERO:
			move_pad_cursor(step * _cell_size_on_screen())


func _rotate() -> void:
	rot = (rot + 1) % PartCatalog.rot_count(PartCatalog.get_part(selected))
	_update_ghost()


## Pick the next (+1) or previous (-1) part in the list, wrapping round.
func _cycle_part(dir: int) -> void:
	var i := (part_ids.find(selected) + dir + part_ids.size()) % part_ids.size()
	_select(part_ids[i])
	_say(PartCatalog.get_part(selected).get("name", selected))


## Move the pad cursor by this many pixels, keeping it on the screen.
func move_pad_cursor(by: Vector2) -> void:
	var screen := get_viewport().get_visible_rect().size
	pad_cursor = (pad_cursor + by).clamp(Vector2.ZERO, screen)
	_cursor.position = pad_cursor
	_update_ghost()


## About how many pixels one grid cell is on screen, near the ghost. The D-pad steps
## this far, so one press is about one cell whatever the zoom.
func _cell_size_on_screen() -> float:
	var at := Vector3(_ghost_cell) if _ghost and _ghost.visible else camera.focus
	var a := camera.unproject_position(at)
	var b := camera.unproject_position(at + camera.global_basis.x)
	return clampf(a.distance_to(b), 8.0, 200.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		_pad_button(event)
		return
	if event is InputEventMouseButton and event.pressed:
		get_viewport().gui_release_focus() # stop typing in the name box when you click the world

	if camera.handle_input(event):
		_update_ghost()
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if wiring:
				_try_wire(1)
			else:
				_try_place()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_right_down = true
				camera.dragging = false
			elif _right_down:
				_right_down = false
				if not camera.dragging: # a click, not a camera drag
					if wiring:
						_try_wire(0)
					else:
						_try_remove()
	elif event is InputEventMouseMotion:
		_update_ghost()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Z and event.ctrl_pressed:
			undo()
		elif event.keycode == KEY_R:
			_rotate()
		elif event.keycode == KEY_M:
			set_mirror(not mirror_on)
		elif event.keycode == KEY_B:
			set_wiring(not wiring)
		elif event.keycode >= KEY_1 and event.keycode <= KEY_9:
			var i: int = event.keycode - KEY_1
			if i < part_ids.size():
				_select(part_ids[i])
		elif event.is_action("garage") or event.keycode == KEY_ENTER:
			_test_drive()


func _try_place() -> void:
	_update_ghost()
	if _ghost == null or not _ghost.visible:
		return
	if not _ghost_ok:
		_say(_ghost_reason)
		return
	build_at(_ghost_cell)


## Add the selected part at `cell` (and its mirror twin). One undo step takes both away.
func build_at(cell: Vector3i) -> bool:
	var reason := why_not_pair(cell)
	if reason != "":
		_say(reason)
		return false
	_snapshot()
	var r := _fix_rot(PartCatalog.get_part(selected), rot)
	place(cell, selected, r)
	var twin := mirror_of(selected, cell, r)
	if mirror_on and twin.cell != cell:
		place(twin.cell, selected, twin.rot)
	if PartCatalog.uses_button(PartCatalog.get_part(selected)):
		_say("Press B to wire it to a button")
	_changed()
	return true


## Wire mode click. step 1 = next button (off -> 1 -> 2 -> 3 -> off), 0 = unwire.
func _try_wire(step: int) -> void:
	var hit := _pick()
	if not hit.has("part"):
		return
	var part: Dictionary = hit.part
	var def := PartCatalog.get_part(part.part)
	if not PartCatalog.uses_button(def):
		_say("A %s doesn't do anything when you press a button" % def.get("name", part.part))
		return
	var button: int = 0 if step == 0 else (part.button + 1) % (PartCatalog.BUTTON_COUNT + 1)
	if button == part.button:
		return
	_snapshot()
	set_button(part, button)
	_say("%s: %s" % [def.get("name", part.part), "button %d" % button if button > 0 else "not wired"])


func _try_remove() -> void:
	var hit := _pick()
	if hit.has("part"):
		remove_part(hit.part)


## Remove whatever part fills this cell (see part_at).
func remove_at(cell: Vector3i) -> void:
	remove_part(part_at(cell))


## Remove a part. In mirror mode its twin goes too, if the same kind of part is
## sitting where its twin would be. Then anything that was only held on by it
## falls off (with a little animation, so you can see why). One undo step brings
## everything back.
func remove_part(part: Dictionary) -> void:
	if not parts.has(part):
		return
	_snapshot()
	var attached_before := _attached()
	var twin := mirror_of(part.part, part.cell, part.rot)
	if mirror_on and twin.cell != part.cell:
		for other in parts_in(twin.cell):
			if other.part == part.part and other.cell == twin.cell:
				remove(other)
				break
	remove(part)
	# Parts that were attached before and aren't now have lost their support.
	# (Parts that were already loose, from an older save, are left alone.)
	var attached_after := _attached()
	var fell := []
	for p in parts:
		if attached_before.has(p.node) and not attached_after.has(p.node):
			fell.append(p)
	for p in fell:
		_fall_off(p)
	if not fell.is_empty():
		_say("%d part%s fell off: nothing was holding %s on" % [fell.size(), "" if fell.size() == 1 else "s", "it" if fell.size() == 1 else "them"])
	_changed()


## The parts joined to the seat (see PartCatalog.main_group), as {part's node: true}.
func _attached() -> Dictionary:
	var out := {}
	for i in PartCatalog.main_group(parts):
		out[parts[i].node] = true
	return out


## Take a part out of the build and let its look drop through the floor and shrink away.
func _fall_off(part: Dictionary) -> void:
	parts.erase(part)
	var body: StaticBody3D = part.node
	body.collision_layer = 0 # the mouse can't hit it any more
	var tween := create_tween().set_parallel()
	tween.tween_property(body, "position:y", body.position.y - 1.5, 0.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(body, "scale", Vector3.ONE * 0.2, 0.6).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(body.queue_free)


## What's under the mouse: the part it's over (if any) and the cell a new part would go in.
func _pick() -> Dictionary:
	var mouse := pad_cursor if using_pad else get_viewport().get_mouse_position()
	var from := camera.project_ray_origin(mouse)
	var dir := camera.project_ray_normal(mouse)
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * 300.0)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit.collider.has_meta("part"):
		# The new part goes in the cell just outside the face you clicked. For a
		# block that's the next cell; for the top of a plate it's the plate's own
		# cell (the empty space above it), so a block sits right on the plate.
		# First nudge the point a little inside the box you hit, so clicking
		# right on an edge doesn't pick a cell diagonally off the corner.
		var body: CollisionObject3D = hit.collider
		var shape: CollisionShape3D = body.shape_owner_get_owner(body.shape_find_owner(hit.shape))
		var box: AABB = shape.global_transform * AABB(-shape.shape.size / 2.0, shape.shape.size)
		var inside: Vector3 = hit.position.clamp(box.position + Vector3.ONE * 0.02, box.end - Vector3.ONE * 0.02)
		var outside: Vector3 = build_root.to_local(inside + hit.normal * 0.06)
		return {"part": body.get_meta("part"), "place_cell": Vector3i(outside.round())}
	if dir.y < -0.01: # aim at the floor
		var p := from + dir * ((FLOOR_Y - from.y) / dir.y)
		return {"place_cell": Vector3i(roundi(p.x), 0, roundi(p.z))}
	return {}


func _update_ghost() -> void:
	if _ghost == null:
		return
	# The pad cursor can't press on-screen buttons, so it never counts as "over the UI".
	var over_ui := not using_pad and get_viewport().gui_get_hovered_control() != null
	var hit := {} if over_ui or wiring else _pick()
	if not hit.has("place_cell"):
		_ghost.visible = false
		_mirror_ghost.visible = false
		return
	_ghost.visible = true
	_ghost_cell = hit.place_cell
	_ghost.position = Vector3(_ghost_cell)
	var r := rot if rot < PartCatalog.rot_count(PartCatalog.get_part(selected)) else 0
	_ghost.basis = PartCatalog.rot_basis(r)
	_ghost_reason = why_not_pair(_ghost_cell)
	_ghost_ok = _ghost_reason == ""
	var twin := mirror_of(selected, _ghost_cell, r)
	_mirror_ghost.visible = mirror_on and twin.cell != _ghost_cell
	_mirror_ghost.position = Vector3(twin.cell)
	_mirror_ghost.basis = PartCatalog.rot_basis(twin.rot)
	for g in [_ghost, _mirror_ghost]:
		for mi in g.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = mi.get_meta("ghost_material") if _ghost_ok else _bad_material


func _select(id: String) -> void:
	selected = id
	if wiring:
		set_wiring(false) # picking a part means you want to build again
	if _ghost:
		_ghost.queue_free()
		_mirror_ghost.queue_free()
	_ghost = _make_ghost(id)
	_mirror_ghost = _make_ghost(id)
	for pid in _part_buttons:
		_part_buttons[pid].button_pressed = pid == id
	_update_ghost()


## A see-through copy of a part, to show where it will go.
func _make_ghost(id: String) -> Node3D:
	var ghost := PartVisuals.create(id, PartCatalog.get_part(id))
	for mi in ghost.find_children("*", "MeshInstance3D", true, false):
		var m: StandardMaterial3D = mi.mesh.material.duplicate()
		m.albedo_color.a = 0.5
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.set_meta("ghost_material", m)
	add_child(ghost)
	return ghost


func _start_mission(id: String) -> void:
	if parts.is_empty():
		_say("Build something first!")
		return
	Game.start_mission(to_blueprint(), id)


func _medal_icon(color: Color) -> ImageTexture:
	var img := Image.create(22, 22, false, Image.FORMAT_RGBA8)
	for y in 22:
		for x in 22:
			if Vector2(x - 10.5, y - 10.5).length() <= 10.0:
				img.set_pixel(x, y, color)
	return ImageTexture.create_from_image(img)


func _test_drive() -> void:
	if parts.is_empty():
		_say("Build something first!")
		return
	Game.test_drive(to_blueprint())


func _process(delta: float) -> void:
	if using_pad:
		var stick := Input.get_vector("garage_cursor_left", "garage_cursor_right", "garage_cursor_up", "garage_cursor_down", pad_deadzone)
		# Squared: a small tilt moves slowly for fine aiming, full tilt moves fast.
		var speed := pad_cursor_speed * get_viewport().get_visible_rect().size.y
		if stick != Vector2.ZERO:
			move_pad_cursor(stick * stick.length() * speed * delta)
		else:
			_update_ghost() # the camera may be turning under the cursor
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time, 0.0, 1.0)


# --- info panel ------------------------------------------------------------

func _update_info() -> void:
	var mass := 0.0
	var buoyancy := 0.0
	var power := 0.0
	var count := {}
	var defs := []
	for part in parts:
		var id: String = part.part
		var def := PartCatalog.get_part(id)
		defs.append(def)
		mass += float(def.get("mass", 0))
		buoyancy += float(def.get("buoyancy", 0))
		if def.has("engine"):
			power += float(def.engine.get("power", 0))
		for behaviour in ["seat", "engine", "wheel", "thrust"]:
			if def.has(behaviour):
				count[behaviour] = count.get(behaviour, 0) + 1
		if PartCatalog.uses_button(def) and part.button == 0:
			count["unwired"] = count.get("unwired", 0) + 1

	var t := "[font_size=24][b]%s[/b][/font_size]\n" % _name_edit.text
	t += "Parts: %d / %d     Weight: %d kg\n" % [parts.size(), BUDGET, roundi(mass)]
	if parts.size() > 0:
		t += ("[color=#7fd4ff]Floats in water[/color]\n" if buoyancy > mass else "[color=#b0b0b0]Sinks in water[/color]\n")
		# Power-to-weight: how much engine power each kg of vehicle gets.
		# Higher = faster. Extra engines add power AND weight.
		t += "Power: %d per kg\n" % roundi(power / mass)
	if parts.is_empty():
		t += "[color=#ffd070]Click the floor to start building![/color]\n"
	else:
		if not count.has("seat"):
			t += "[color=#ff8080]No seat: nobody can drive it![/color]\n"
		if not count.has("engine"):
			t += "[color=#ff8080]No engine: it won't go![/color]\n"
		var f := Vehicle.fuel_for(defs)
		var secs := Vehicle.fuel_seconds(f.capacity, f.use)
		if f.use > 0.0:
			t += "Fuel: %d s at full throttle%s\n" % [roundi(secs), "" if f.tanks > 0 else " (seat reserve; a Fuel Tank adds more)"]
		if not count.has("wheel") and not count.has("thrust"):
			t += "[color=#ff8080]No wheels or propellers: it can't move![/color]\n"
		var loose := parts.size() - PartCatalog.main_group(parts, true).size()
		if loose > 0:
			t += "[color=#ff8080]%d part(s) aren't touching the vehicle: they'll fall off[/color]\n" % loose
		if count.has("unwired"):
			t += "[color=#ffd070]%d part(s) not wired to a button: press B[/color]\n" % count.unwired
	_info.text = t


func _say(text: String) -> void:
	_toast.text = text
	_toast_time = 2.5


# --- on-screen buttons -----------------------------------------------------

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var ui := Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	theme.default_font_size = 18
	ui.theme = theme
	layer.add_child(ui)

	_info = RichTextLabel.new()
	_info.bbcode_enabled = true
	_info.fit_content = true
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info.position = Vector2(16, 12)
	_info.size = Vector2(460, 200)
	_info.add_theme_constant_override("outline_size", 6)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	ui.add_child(_info)

	# Top right: name, save, load, undo, clear, drive.
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_END
	top.anchor_left = 1.0
	top.anchor_right = 1.0
	top.offset_left = -1000
	top.offset_right = -16
	top.offset_top = 12
	top.offset_bottom = 52
	ui.add_child(top)

	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Vehicle name"
	_name_edit.custom_minimum_size.x = 180
	_name_edit.text_changed.connect(func(_t): _update_info())
	_name_edit.text_submitted.connect(func(_t): _name_edit.release_focus())
	top.add_child(_name_edit)
	_button(top, "Save", _save)
	_load_menu = OptionButton.new()
	_load_menu.focus_mode = Control.FOCUS_NONE
	_load_menu.item_selected.connect(_on_load_selected)
	top.add_child(_load_menu)
	_refresh_load_menu()
	_wire_button = _button(top, "Wire (B)", func(): set_wiring(not wiring))
	_wire_button.toggle_mode = true
	_undo_button = _button(top, "Undo", undo)
	_mirror_button = _button(top, "Mirror (M)", func(): set_mirror(not mirror_on))
	_mirror_button.toggle_mode = true
	_button(top, "Clear", func():
		_snapshot()
		clear()
		_changed())
	_drive_button = _button(top, "  Test Drive! (G)  ", _test_drive)
	_drive_button.add_theme_color_override("font_color", Color("#7dff8a"))

	# Right side: missions, with your best medal.
	var missions := VBoxContainer.new()
	missions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	missions.anchor_left = 1.0
	missions.anchor_right = 1.0
	missions.offset_left = -300
	missions.offset_right = -16
	missions.offset_top = 64
	ui.add_child(missions)
	var heading := Label.new()
	heading.text = "Missions"
	heading.add_theme_font_size_override("font_size", 20)
	heading.add_theme_constant_override("outline_size", 6)
	heading.add_theme_color_override("font_outline_color", Color.BLACK)
	missions.add_child(heading)
	for m in Game.MISSIONS:
		var b := _button(missions, m.name, _start_mission.bind(m.id))
		b.custom_minimum_size.y = 44
		var best := Game.best(m.id)
		if not best.is_empty():
			b.text += "   %s" % Game.format_time(float(best.time))
			if best.tier != "":
				b.icon = _medal_icon(Game.TIER_COLORS[best.tier])

	# Bottom: one button per part.
	# Bottom of the screen: the help line, then the part buttons. The buttons wrap
	# onto more rows when there are too many for one, and the whole box grows
	# upwards, so every part stays on screen however many parts.json has.
	var bottom := VBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.anchor_right = 1.0
	bottom.offset_left = 8
	bottom.offset_right = -8
	bottom.offset_top = -12
	bottom.offset_bottom = -12
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.add_theme_constant_override("separation", 6)
	ui.add_child(bottom)
	var bar := HFlowContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.alignment = FlowContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("h_separation", 4)
	bar.add_theme_constant_override("v_separation", 4)
	for i in part_ids.size():
		var id := part_ids[i]
		var def := PartCatalog.get_part(id)
		# Keys 1-9 pick the first nine parts; the rest are click-only, so no number.
		var label: String = def.get("name", id)
		if i < 9:
			label = "%d  %s" % [i + 1, label]
		var b := _button(bar, label, _select.bind(id))
		b.toggle_mode = true
		b.icon = PartVisuals.icon(def)
		b.custom_minimum_size.y = 40
		_part_buttons[id] = b

	var help := Label.new()
	_help = help
	help.text = _help_text()
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_font_size_override("font_size", 15)
	help.add_theme_constant_override("outline_size", 5)
	help.add_theme_color_override("font_outline_color", Color.BLACK)
	bottom.add_child(help)
	bottom.add_child(bar) # after the help line, so the buttons sit at the very bottom

	# The gamepad cursor: a ring with a dot, white with a dark edge so it shows up on
	# any background. Hidden until the pad is used.
	_cursor = Control.new()
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.visible = false
	_cursor.draw.connect(func():
		_cursor.draw_arc(Vector2.ZERO, 16.0, 0.0, TAU, 40, Color.BLACK, 6.0, true)
		_cursor.draw_arc(Vector2.ZERO, 16.0, 0.0, TAU, 40, Color.WHITE, 3.0, true)
		_cursor.draw_circle(Vector2.ZERO, 4.0, Color.BLACK)
		_cursor.draw_circle(Vector2.ZERO, 2.5, Color("#ffd070")))
	ui.add_child(_cursor)

	_toast = Label.new()
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.anchor_left = 0.0
	_toast.anchor_right = 1.0
	_toast.anchor_top = 0.5
	_toast.anchor_bottom = 0.5
	_toast.offset_top = 120
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 28)
	_toast.add_theme_color_override("font_color", Color("#ffd070"))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.modulate.a = 0.0
	ui.add_child(_toast)


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE # so Space / arrows don't press buttons
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _save() -> void:
	var path := PartCatalog.save_blueprint(to_blueprint())
	if path != "":
		_say("Saved \"%s\"" % _name_edit.text)
		_refresh_load_menu()


func _refresh_load_menu() -> void:
	_load_menu.clear()
	_load_menu.add_item("Load...")
	for path in PartCatalog.blueprint_paths():
		var bp := PartCatalog.load_blueprint(path)
		var tag := "" if path.begins_with("user://") else "  (starter)"
		_load_menu.add_item(str(bp.get("name", path.get_file())) + tag)
		_load_menu.set_item_metadata(_load_menu.item_count - 1, path)
	_load_menu.select(0)


func _on_load_selected(index: int) -> void:
	if index == 0:
		return
	_snapshot()
	_load_blueprint(PartCatalog.load_blueprint(_load_menu.get_item_metadata(index)))
	_load_menu.select(0)
	_say("Loaded \"%s\"" % _name_edit.text)
