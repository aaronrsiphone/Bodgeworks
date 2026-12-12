extends Node3D
## The garage: build vehicles out of parts like Lego.
##
##   Left click   place the see-through "ghost" part (in remove mode: remove the part)
##   Right click  remove the part under the mouse (in any mode)
##   X            remove mode: left clicks take parts away (no right click needed)
##   Esc          back to build mode
##   Right drag   turn the camera      Scroll  zoom      Middle drag  slide
##   1-9          pick a part
##   R / T / Y    turn the part round / tip it over / roll it (24 ways in all)
##   Ctrl+Z       undo                 G       test drive
##   M            mirror mode: every part you add or remove gets a twin on the other side
##   B            wire mode: click a part (like a spring) to give it button 1, 2, 3 or none
##   P            paint mode: choose a colour, then click panels; mirror and undo work too
##
## Gamepad (Xbox layout; the actions are in world/input_setup.gd):
##   Left stick   move the cursor      D-pad   step the cursor about one cell
##   A            click: presses the on-screen button under the cursor, or does what a
##                left click does (add, remove or wire, by mode)
##   B            remove the part under the cursor (like right click)
##   X            remove mode          Y       turn the part
##   LB / RB      previous / next part Press right stick: mirror
##   Right stick  turn the camera      Triggers zoom
##   Back         undo                 Start   test drive
## The cursor is a ring on the screen that works just like the mouse pointer, so it
## snaps to faces the same way (onto plates, onto big parts, mirror mode and all).
## When the pad was the last thing you touched, little pad-button badges show on
## the buttons they work (X on remove, Y on turn, LB / RB on the parts either side...).

# Loaded by path, not by class_name, so the garage still works when Godot's class
# list (.godot/global_script_class_cache.cfg) is older than these files.
const Icon := preload("res://garage/ui_icon.gd")
const Photos := preload("res://garage/thumbnails.gd")
const Overlay := preload("res://garage/build_overlay.gd")

const BUDGET := 60 # most parts a vehicle can have
const LIMIT := 12 # how far from the middle you can build (in cells)
const FLOOR_Y := -0.5 # the floor is the bottom of the y = 0 cells
const PAINTS := ["#ff604c", "#ffc83d", "#47d6aa", "#39a9ff", "#9474f5", "#f17bb2", "#f3f5fa", "#37465f", ""]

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
## What a left click does: "build" adds parts, "remove" takes them away,
## "wire" sets a part's accessory button.
var mode := "build"
var paint_color := "#39a9ff"
var _paint_palette: HBoxContainer
var _paint_swatches: Array[Button] = []
## Wire mode is on. (Tests and older code ask for this.)
var wiring: bool:
	get:
		return mode == "wire"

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
## The mount the ghost is on ({"body", "name"}), or {} when it's on the grid.
var _ghost_mount := {}
## How close (pixels) the mouse must be to a socket for a mount part to snap to it.
const SOCKET_SNAP_PX := 70.0
var _right_down := false

var _status: HBoxContainer # top left: pictures that say how the vehicle is doing
var _mode_buttons := {} # "build", "remove", "wire" -> Button
var _name_edit: LineEdit
var _gallery: Control # a pop-up while it's open: the "load a vehicle" pictures, or the "replace it?" / "delete it?" question
var _gallery_scroll: ScrollContainer # the load pictures' scrolling box (null when it isn't open)
var _gallery_scroll_at := 0 # where it was scrolled to, so it reopens there after a delete
var _part_buttons := {}
var _cursor_icon: Icon # a little bin or push button next to the mouse in remove and wire mode
var _highlighted: Array = [] # part nodes shown red because remove mode is pointing at them
var _remove_material: StandardMaterial3D
var _toast: Label
var _toast_time := 0.0
var _bad_material: StandardMaterial3D

## --- Gamepad ---
## How fast the stick moves the cursor, in screen heights per second at full tilt.
@export var pad_cursor_speed := 0.7
## How many rows of vehicle pictures the load box shows before it scrolls.
@export var gallery_rows := 3
## Pad cursor near the top or bottom of the load pictures scrolls them, this many
## picture-heights a second (at the very edge).
@export var gallery_pad_scroll := 3.0
## Stick tilt smaller than this is ignored (worn sticks drift a little).
@export var pad_deadzone := 0.2
## True when the gamepad was used last: the cursor ring and pad badges show.
var using_pad := false
## Where the pad cursor is on the screen, in pixels.
var pad_cursor := Vector2.ZERO
var _ui: Control # everything on screen, so A can find the button under the cursor
var _cursor: Control # the ring drawn at pad_cursor
var _pad_badges: Array[Label] = [] # "X", "Y", "Start"... on the buttons; shown in pad mode
var _lb_badge: Label # sits on the part LB would pick
var _rb_badge: Label # sits on the part RB would pick

## The helpers drawn over the build: centre-of-mass ball, thrust arrows, hover
## outline (garage/build_overlay.gd). overlay.info says where the weight is and
## whether the vehicle is tippy.
var overlay: Node3D
var _part_bar: Control # the row of part buttons at the bottom
var _card: PanelContainer # the part info card, shown while the mouse is over a part button
var card_part := "" # which part the card is showing ("" = hidden)


func _ready() -> void:
	_bad_material = StandardMaterial3D.new()
	_bad_material.albedo_color = Color(1, 0.2, 0.2, 0.45)
	_bad_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_remove_material = StandardMaterial3D.new()
	_remove_material.albedo_color = Color(1, 0.25, 0.2, 0.7)
	_remove_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_remove_material.emission_enabled = true
	_remove_material.emission = Color(0.6, 0.05, 0.0)

	for id in PartCatalog.parts().keys():
		part_ids.append(id)
	overlay = Overlay.new()
	overlay.floor_y = FLOOR_Y
	add_child(overlay)
	overlay.transform = build_root.transform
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

## `mount` = the name of a mount on the body part in `cell` (see PartCatalog
## "mounts"): the part goes there instead of on the grid. The body must be placed first.
func place(cell: Vector3i, id: String, r := 0, button := 0, mount := "", paint := "") -> Dictionary:
	var def := PartCatalog.get_part(id)
	r = 0 if mount != "" else _fix_rot(def, r)
	# The whole body turns with the part, so its boxes and its look turn together.
	var body := StaticBody3D.new()
	body.position = Vector3(cell)
	body.basis = PartCatalog.rot_basis(r)
	if mount != "":
		var holder := body_at(cell)
		if not holder.is_empty():
			body.transform = PartCatalog.mount_transform(holder, mount)
	# The mouse ray hits the part's real boxes, so you point at what you can see
	# (a plate is thin, so the space above it is empty). Placing still snaps to cells.
	for b in PartCatalog.shape_boxes(def):
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b.size
		shape.shape = box
		shape.position = b.offset
		body.add_child(shape)
	var visual := PartVisuals.create(id, def, paint)
	visual.name = "Look"
	body.add_child(visual)
	build_root.add_child(body)
	var part := {"part": id, "cell": cell, "rot": r, "button": 0, "node": body}
	if paint != "" and Color.html_is_valid(paint):
		part["paint"] = paint
	if mount != "":
		part["mount"] = mount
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
		if PartCatalog.is_mounted(part):
			continue # it sits on its body's mount, not in a cell
		if PartCatalog.cells(PartCatalog.get_part(part.part), part.cell, part.rot).has(cell):
			out.append(part)
	return out


## The part whose own (anchor) cell is this one: the body a mount belongs to.
func body_at(cell: Vector3i) -> Dictionary:
	for part in parts:
		if part.cell == cell and not PartCatalog.is_mounted(part):
			return part
	return {}


## The part sitting on this body's mount, or {}.
func part_on_mount(body: Dictionary, mount: String) -> Dictionary:
	for part in parts:
		if PartCatalog.is_mounted(part) and part.mount == mount and part.cell == body.cell:
			return part
	return {}


## Every free mount the part `id` fits: [{"body": part, "name": mount name}].
func free_mounts(id: String) -> Array:
	var out := []
	for part in parts:
		if PartCatalog.is_mounted(part):
			continue
		for m in PartCatalog.mounts(PartCatalog.get_part(part.part)):
			if PartCatalog.mount_fits(m, id) and part_on_mount(part, m.name).is_empty():
				out.append({"body": part, "name": m.name})
	return out


## True if some part in the catalog has a mount this part fits.
func goes_on_mounts(id: String) -> bool:
	for def in PartCatalog.parts().values():
		for m in PartCatalog.mounts(def):
			if PartCatalog.mount_fits(m, id):
				return true
	return false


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
	set_mode("wire" if on else "build")


## Switch what a left click does: build, remove, wire or paint.
func set_mode(new_mode: String) -> void:
	mode = new_mode
	for m in _mode_buttons:
		_mode_buttons[m].set_pressed_no_signal(m == mode)
	for part in parts:
		_update_badge(part) # wire mode shows "–" badges on parts that could be wired
	if _cursor_icon:
		_cursor_icon.visible = mode != "build"
		_cursor_icon.kind = mode
	if _paint_palette:
		_paint_palette.visible = mode == "paint"
	_update_ghost()


## One undo step paints the chosen part and, with mirror on, its matching twin.
## Empty colour restores the catalog colour. Paint never changes physics numbers.
func paint_part(part: Dictionary, color: String) -> bool:
	if not parts.has(part) or (color != "" and not Color.html_is_valid(color)):
		return false
	var targets: Array = [part]
	if mirror_on:
		var twin := mirror_of(part.part, part.cell, part.rot)
		for other in parts:
			if other != part and other.part == part.part and other.cell == twin.cell and other.get("mount", "") == part.get("mount", ""):
				targets.append(other)
	if targets.all(func(p): return p.get("paint", "") == color):
		return false
	_snapshot()
	for target in targets:
		if color == "":
			target.erase("paint")
		else:
			target["paint"] = color
		var old: Node3D = target.node.get_node("Look")
		target.node.remove_child(old)
		old.queue_free()
		var visual := PartVisuals.create(target.part, PartCatalog.get_part(target.part), color)
		visual.name = "Look"
		target.node.add_child(visual)
	_changed()
	return true


func _try_paint() -> void:
	var hit := _pick()
	if hit.has("part"):
		paint_part(hit.part, paint_color)


func _choose_paint(color: String) -> void:
	paint_color = color
	for i in _paint_swatches.size():
		_paint_swatches[i].set_pressed_no_signal(PAINTS[i] == color)
	set_mode("paint")


func remove(part: Dictionary) -> void:
	if parts.has(part):
		# queue_free() only happens at the end of the frame, so stop the mouse ray
		# hitting it right now (or remove mode would light up a part that's gone).
		part.node.collision_layer = 0
		part.node.queue_free()
		parts.erase(part)


func clear() -> void:
	_highlighted = []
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


## Why the part `id` can't go on this body's mount, or "" if it can.
func why_not_mount(body: Dictionary, mount: String, id := "", pending: int = 0) -> String:
	if id == "":
		id = selected
	var m := PartCatalog.get_mount(PartCatalog.get_part(body.get("part", "")), mount)
	if body.is_empty() or m.is_empty():
		return "That goes on a mount: look for a glowing socket"
	if not PartCatalog.mount_fits(m, id):
		return "That doesn't fit this socket"
	if not part_on_mount(body, mount).is_empty():
		return "There's already a part on that socket"
	if parts.size() + pending >= BUDGET:
		return "Part budget is full (%d)" % BUDGET
	return ""


## The same mount on the body's mirror twin: {"body": part or {}, "name"}. A body
## on the mirror line is its own twin. (Every mount so far is on its body's middle
## line; a left/right pair of mounts would need matching here.)
func mount_twin(body: Dictionary, mount: String) -> Dictionary:
	if body.is_empty():
		return {"body": {}, "name": mount}
	var t := mirror_of(body.part, body.cell, body.rot)
	var other := body_at(t.cell)
	if other.is_empty() or other.part != body.part:
		return {"body": {}, "name": mount}
	return {"body": other, "name": mount}


## Put the selected part on this body's mount (and on its twin's in mirror mode).
func build_on_mount(body: Dictionary, mount: String) -> bool:
	var reason := why_not_mount(body, mount)
	var twin := mount_twin(body, mount)
	var two: bool = mirror_on and not twin.body.is_empty() and twin.body != body
	if reason == "" and two:
		reason = why_not_mount(twin.body, mount, "", 1)
		if reason != "":
			reason = "Mirror side: " + reason
	if reason != "":
		_say(reason)
		return false
	_snapshot()
	place(body.cell, selected, 0, 0, mount)
	if two:
		place(twin.body.cell, selected, 0, 0, mount)
	if PartCatalog.needs_button(PartCatalog.get_part(selected)):
		_say("Press B to wire it to a button")
	_changed()
	return true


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


## A mirror swaps left and right, so a part turned to face left faces right in the
## mirror. Forward, back, up and down stay the same. (Flip, turn, flip back.)
static func mirror_rot(r: int) -> int:
	var flip := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
	return PartCatalog.rot_index(flip * PartCatalog.rot_basis(r) * flip)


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
		if PartCatalog.is_mounted(part):
			entry["mount"] = part.mount # on the mount of the body part in that cell
		if part.button > 0:
			entry["button"] = part.button # only saved when wired
		if part.get("paint", "") != "":
			entry["paint"] = part.paint
		list.append(entry)
	var vehicle_name := _name_edit.text.strip_edges()
	return {"name": vehicle_name if vehicle_name != "" else "My Vehicle", "parts": list}


func _load_blueprint(bp: Dictionary) -> void:
	clear()
	# Parts on mounts go last, so the body they sit on is already there.
	var entries: Array = bp.get("parts", [])
	var ordered := entries.filter(func(e): return str(e.get("mount", "")) == "")
	ordered.append_array(entries.filter(func(e): return str(e.get("mount", "")) != ""))
	for entry in ordered:
		var p: Array = entry.get("pos", [0, 0, 0])
		place(Vector3i(int(p[0]), int(p[1]), int(p[2])), entry.get("part", "block"), int(entry.get("rot", 0)), int(entry.get("button", 0)), str(entry.get("mount", "")), str(entry.get("paint", "")))
	_name_edit.text = bp.get("name", "My Vehicle")
	_changed()


func _snapshot() -> void:
	var bp := to_blueprint()
	bp["_slot"] = Game.save_slot # so undoing a clear also remembers where it was saved
	_undo.append(bp)
	if _undo.size() > 100:
		_undo.pop_front()


func undo() -> void:
	if _undo.is_empty():
		_say("Nothing to undo")
		return
	_highlighted = [] # those part nodes are about to be replaced
	var bp: Dictionary = _undo.pop_back()
	_load_blueprint(bp)
	Game.save_slot = bp.get("_slot", "")


func _changed() -> void:
	_tuck_thin_parts()
	Game.blueprint = to_blueprint()
	overlay.update_build(parts)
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


## Show or hide the cursor ring and the pad-button badges.
func set_using_pad(on: bool) -> void:
	if on == using_pad:
		return
	using_pad = on
	if on:
		# Start the cursor in the middle of the build, where the camera looks.
		pad_cursor = camera.unproject_position(camera.focus)
	_cursor.visible = on
	_cursor.position = pad_cursor
	for b in _pad_badges:
		b.visible = on
	_update_part_badges()
	_update_ghost()


## Gamepad buttons. (Sticks and triggers are read every frame in _process.)
func _pad_button(event: InputEvent) -> void:
	if event.is_action_pressed("garage_place"):
		pad_click()
	elif event.is_action_pressed("garage_remove"):
		if _gallery:
			_close_gallery()
		elif wiring:
			_try_wire(0)
		else:
			_try_remove()
	elif event.is_action_pressed("garage_rotate"):
		rotate_part("turn")
	elif event.is_action_pressed("garage_prev_part"):
		_cycle_part(-1)
	elif event.is_action_pressed("garage_next_part"):
		_cycle_part(1)
	elif event.is_action_pressed("garage_remove_mode"):
		set_mode("build" if mode == "remove" else "remove")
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


## The A button: like a left click where the pad cursor is. Over an on-screen
## button it presses that button; over the garage it adds, removes or wires.
func pad_click() -> void:
	var b := button_at(pad_cursor)
	if b:
		b.pressed.emit()
	elif _gallery:
		_close_gallery() # like clicking outside the picture box
	else:
		match mode:
			"wire": _try_wire(1)
			"remove": _try_remove()
			"paint": _try_paint()
			_: _try_place()


## The on-screen button at this point, or null. While the load gallery is open,
## only its buttons count (it covers everything else).
func button_at(point: Vector2) -> Button:
	var root: Control = _gallery if _gallery else _ui
	var found: Button = null
	for b in root.find_children("*", "Button", true, false):
		# Later buttons are drawn on top, so the last one that matches wins.
		if b.is_visible_in_tree() and b.get_global_rect().has_point(point):
			# A picture scrolled out of the load box is still "visible", just clipped.
			if _gallery_scroll and _gallery_scroll.is_ancestor_of(b) and not _gallery_scroll.get_global_rect().has_point(point):
				continue
			found = b
	return found


## Pick the next (+1) or previous (-1) part in the list, wrapping round.
func _cycle_part(dir: int) -> void:
	_select(part_ids[(part_ids.find(selected) + dir + part_ids.size()) % part_ids.size()])
	_say(PartCatalog.get_part(selected).get("name", selected))


## Put the LB and RB badges on the parts either side of the selected one.
func _update_part_badges() -> void:
	if _lb_badge == null or selected == "":
		return
	var i := part_ids.find(selected)
	for pair in [[_lb_badge, -1], [_rb_badge, 1]]:
		var badge: Label = pair[0]
		var target: Button = _part_buttons[part_ids[(i + pair[1] + part_ids.size()) % part_ids.size()]]
		if badge.get_parent() != target:
			if badge.get_parent():
				badge.get_parent().remove_child(badge)
			target.add_child(badge)
		badge.visible = using_pad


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
			match mode:
				"wire": _try_wire(1)
				"remove": _try_remove()
				"paint": _try_paint()
				_: _try_place()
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
			rotate_part("turn")
		elif event.keycode == KEY_T:
			rotate_part("tip")
		elif event.keycode == KEY_Y:
			rotate_part("roll")
		elif event.keycode == KEY_M:
			set_mirror(not mirror_on)
		elif event.keycode == KEY_B:
			set_wiring(not wiring)
		elif event.keycode == KEY_P:
			set_mode("build" if mode == "paint" else "paint")
		elif event.keycode == KEY_X or event.keycode == KEY_DELETE:
			set_mode("build" if mode == "remove" else "remove")
		elif event.keycode == KEY_ESCAPE:
			if _gallery:
				_close_gallery()
			else:
				set_mode("build")
		elif event.keycode >= KEY_1 and event.keycode <= KEY_9:
			var i: int = event.keycode - KEY_1
			if i < part_ids.size():
				_select(part_ids[i])
		elif event.is_action("garage") or event.keycode == KEY_ENTER:
			_test_drive()


func _try_place() -> void:
	_update_ghost()
	if not _ghost_mount.is_empty():
		build_on_mount(_ghost_mount.body, _ghost_mount.name)
		return
	if _ghost == null or not _ghost.visible:
		if PartCatalog.mount_only(PartCatalog.get_part(selected)):
			_say(_ghost_reason)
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
	if PartCatalog.needs_button(PartCatalog.get_part(selected)):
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
		_set_highlight([]) # the highlighted part is about to go
		remove_part(hit.part)
		_update_ghost() # highlight whatever is under the mouse now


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
	var goes := what_goes(part)
	for p in goes.removed:
		remove(p)
	for p in goes.fell:
		_fall_off(p)
	var n: int = goes.fell.size()
	if n > 0:
		_say("%d part%s fell off: nothing was holding %s on" % [n, "" if n == 1 else "s", "it" if n == 1 else "them"])
	_changed()


## What removing this part would take away, without doing it:
##   "removed": the part, and its mirror twin in mirror mode
##   "fell":    parts that would lose their only link to the seat and fall off
## Parts that were already loose (from an older save) aren't counted as falling.
func what_goes(part: Dictionary) -> Dictionary:
	var removed := [part]
	var twin := mirror_of(part.part, part.cell, part.rot)
	if PartCatalog.is_mounted(part):
		# Its twin is on the same mount of the twin body (if that's a different body).
		var twin_mount := mount_twin(body_at(part.cell), part.mount)
		var other := part_on_mount(twin_mount.body, part.mount) if mirror_on and not twin_mount.body.is_empty() else {}
		if not other.is_empty() and other != part and other.part == part.part:
			removed.append(other)
	elif mirror_on and twin.cell != part.cell:
		for other in parts_in(twin.cell):
			if other.part == part.part and other.cell == twin.cell:
				removed.append(other)
				break
	var attached_before := _attached(parts)
	var rest := parts.filter(func(p): return not removed.has(p))
	var attached_after := _attached(rest)
	var fell := []
	for p in rest:
		if attached_before.has(p.node) and not attached_after.has(p.node):
			fell.append(p)
	return {"removed": removed, "fell": fell}


## The parts joined to the seat (see PartCatalog.main_group), as {part's node: true}.
func _attached(list: Array) -> Dictionary:
	var out := {}
	for i in PartCatalog.main_group(list):
		out[list[i].node] = true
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
	if not hit.is_empty() and hit.collider.has_meta("part") and parts.has(hit.collider.get_meta("part")):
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
	var over_ui := button_at(pad_cursor) != null if using_pad else get_viewport().gui_get_hovered_control() != null
	var hit := {} if over_ui or mode == "wire" else _pick()
	# Build mode: outline the part a right click would take away (and its mirror twin).
	var outlined := []
	if mode == "build" and hit.has("part"):
		for p in what_goes(hit.part).removed:
			outlined.append(p.node)
	overlay.outline(outlined)
	if mode == "paint":
		_ghost.visible = false
		_mirror_ghost.visible = false
		overlay.show_sockets([])
		_set_highlight([])
		overlay.outline([hit.part.node] if hit.has("part") else [])
		return
	if mode == "remove":
		# No ghost: instead the part under the mouse turns red, with its mirror twin
		# and anything that would fall off with it, so you can see before you click.
		_ghost.visible = false
		_mirror_ghost.visible = false
		overlay.show_sockets([])
		var going := []
		if hit.has("part"):
			var goes := what_goes(hit.part)
			for p in goes.removed + goes.fell:
				going.append(p.node)
		_set_highlight(going)
		return
	_set_highlight([])
	# Parts that go on mounts (the Ducted Screw): the free sockets glow, and the
	# ghost snaps onto the one nearest the mouse.
	_ghost_mount = {}
	var sockets := mode == "build" and goes_on_mounts(selected)
	overlay.show_sockets(free_mounts(selected).map(func(m): return PartCatalog.mount_transform(m.body, m.name)) if sockets else [])
	var mountable := sockets and not over_ui
	if mountable:
		var target := _socket_near_mouse()
		if not target.is_empty():
			_ghost_mount = target
			_ghost.visible = true
			_ghost.transform = PartCatalog.mount_transform(target.body, target.name)
			_ghost_reason = why_not_mount(target.body, target.name)
			var twin_mount := mount_twin(target.body, target.name)
			var two: bool = mirror_on and not twin_mount.body.is_empty() and twin_mount.body != target.body
			if _ghost_reason == "" and two:
				var why := why_not_mount(twin_mount.body, target.name, "", 1)
				_ghost_reason = "" if why == "" else "Mirror side: " + why
			_ghost_ok = _ghost_reason == ""
			_mirror_ghost.visible = two
			if two:
				_mirror_ghost.transform = PartCatalog.mount_transform(twin_mount.body, target.name)
			_paint_ghosts()
			return
		if PartCatalog.mount_only(PartCatalog.get_part(selected)):
			_ghost.visible = false
			_mirror_ghost.visible = false
			_ghost_ok = false
			_ghost_reason = "That goes on a mount: point at a glowing socket"
			return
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
	_paint_ghosts()


## See-through in the part's colours if it can go there, red if it can't.
func _paint_ghosts() -> void:
	for g in [_ghost, _mirror_ghost]:
		for mi in g.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = mi.get_meta("ghost_material") if _ghost_ok else _bad_material


## The free socket for the selected part nearest the mouse (or pad cursor) on
## screen, if it's within SOCKET_SNAP_PX: {"body", "name"}, or {}.
func _socket_near_mouse() -> Dictionary:
	var mouse := pad_cursor if using_pad else get_viewport().get_mouse_position()
	var best := {}
	var best_d := SOCKET_SNAP_PX
	for m in free_mounts(selected):
		var at := build_root.to_global(PartCatalog.mount_transform(m.body, m.name).origin)
		if camera.is_position_behind(at):
			continue
		var d := camera.unproject_position(at).distance_to(mouse)
		if d < best_d:
			best_d = d
			best = m
	return best


## Turn these parts red (and every other part back to normal). `nodes` are the
## parts' StaticBody3D nodes.
func _set_highlight(nodes: Array) -> void:
	if nodes == _highlighted:
		return
	for node in _highlighted + nodes:
		if not is_instance_valid(node):
			continue # already removed
		for mi in node.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = _remove_material if node in nodes else null
	_highlighted = nodes


func _select(id: String) -> void:
	selected = id
	if mode != "build":
		set_mode("build") # picking a part means you want to build again
	if _ghost:
		_ghost.queue_free()
		_mirror_ghost.queue_free()
	_ghost = _make_ghost(id)
	_mirror_ghost = _make_ghost(id)
	for pid in _part_buttons:
		_part_buttons[pid].button_pressed = pid == id
	_update_part_badges()
	_update_ghost()


## A see-through copy of a part, to show where it will go.
func _make_ghost(id: String) -> Node3D:
	var ghost := PartVisuals.create(id, PartCatalog.get_part(id))
	for mi in ghost.find_children("*", "MeshInstance3D", true, false):
		# Design-kit parts (kit/kit.gd) keep their colour on the MeshInstance itself;
		# baked parts (kit/baker.gd) and plain ones on the mesh.
		var source: Material = mi.material_override if mi.material_override else mi.mesh.surface_get_material(0)
		var m := (source.duplicate() if source is StandardMaterial3D else StandardMaterial3D.new()) as StandardMaterial3D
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


func _test_drive(scene := Game.TEST_MAP_SCENE) -> void:
	if parts.is_empty():
		_say("Build something first!")
		return
	Game.test_drive(to_blueprint(), scene)


# --- how the vehicle is doing (top left) -------------------------------------
# Pictures instead of sentences, so you can read them before you can read.
# Hover over one to see the words (for grown-ups).

## Part photos for the "you're missing this" warnings, taken once.
var _missing_photos := {}


func _update_info() -> void:
	if _status == null:
		return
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
		if PartCatalog.needs_button(def) and part.button == 0:
			count["unwired"] = count.get("unwired", 0) + 1

	for c in _status.get_children():
		c.queue_free()
	# How many parts you've used: a bar that fills up.
	_chip("parts", float(parts.size()) / BUDGET, Color("#e0b878"),
		"%s\nParts: %d / %d     Weight: %d kg" % [_name_edit.text, parts.size(), BUDGET, roundi(mass)])
	if parts.is_empty():
		_flash_hint()
		return
	if buoyancy > mass:
		_chip("float", -1, Color.WHITE, "Floats in water")
	else:
		_chip("sink", -1, Color.WHITE, "Sinks in water")
	# Power-to-weight (the speedometer): how much motor power each kg of vehicle gets.
	# Higher = faster. Extra motors add power AND weight. A full bar is 150 per kg.
	var per_kg := power / mass
	_chip("power", per_kg / 150.0, Color("#ff9a3c"), "Power: %d per kg (more = faster)" % roundi(per_kg))
	var f := Vehicle.battery_for(defs)
	if f.use > 0.0:
		# A full bar is 5 minutes of full throttle.
		var secs := Vehicle.battery_seconds(f.capacity, f.use)
		_chip("battery", secs / 300.0, Color("#5fd35f"), "Battery: %d s at full throttle%s" % [roundi(secs), "" if f.batteries > 0 else " (the seat's small battery; a Battery part adds more)"])

	# Missing pieces: the part's photo with a big red cross on it.
	if not count.has("seat"):
		_missing("seat", "No seat: nobody can drive it!")
	if not count.has("engine"):
		_missing("engine", "No electric motor: it won't go!")
	if not count.has("wheel") and not count.has("thrust"):
		_missing("wheel", "No wheels or propellers: it can't move!")
	# Parts not touching the rest of the vehicle (from an older save): they'd be left
	# behind when you drive. The parts picture with a red number on it.
	var loose := parts.size() - PartCatalog.main_group(parts, true).size()
	if loose > 0:
		var loose_chip := _chip("parts", -1, Color.WHITE, "%d part(s) aren't touching the vehicle: they'll fall off when you drive" % loose)
		loose_chip.add_child(_badge(str(loose), Color("#ff5a4f")))
	# Weight up high, or wheels close together for how high it is: it may fall over.
	if overlay.info.tippy:
		var tippy := _chip("tippy", -1, Color.WHITE, "Tippy! The weight (the red ball) is high up, or the wheels are close together: it may fall over")
		tippy.get_child(0).add_child(_badge("!", Color("#ff5a4f"))) # on the picture, not under it
	if count.has("unwired"):
		var tip := "%d part(s) not wired to a button: use the push-button tool (B)" % count.unwired
		var chip := _chip("wire", -1, Color.WHITE, tip)
		chip.add_child(_badge("?", Color("#ff5a4f")))


## One picture in the status row. `fill` 0..1 adds a bar under it (-1 = no bar).
func _chip(kind: String, fill: float, bar_color: Color, tip: String) -> Control:
	var box := VBoxContainer.new()
	box.tooltip_text = tip
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_theme_constant_override("separation", 2)
	box.add_child(Icon.make(kind, 48))
	if fill >= 0.0:
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = clampf(fill, 0.04, 1.0)
		bar.custom_minimum_size = Vector2(48, 10)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fg := StyleBoxFlat.new()
		fg.bg_color = bar_color
		fg.set_corner_radius_all(4)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0, 0, 0, 0.5)
		bg.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("fill", fg)
		bar.add_theme_stylebox_override("background", bg)
		box.add_child(bar)
	_status.add_child(box)
	return box


## A warning: this part's photo, crossed out.
func _missing(id: String, tip: String) -> void:
	if not _missing_photos.has(id):
		_missing_photos[id] = Photos.part(self, id, 96)
	var pic := TextureRect.new()
	pic.texture = _missing_photos[id]
	pic.custom_minimum_size = Vector2(60, 60)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.tooltip_text = tip
	var cross := Icon.make("cross")
	cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	cross.modulate.a = 0.85
	pic.add_child(cross)
	_status.add_child(pic)


## A small coloured circle with a letter or number, for the corner of a button.
func _badge(text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.position = Vector2(-4, -4)
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	return l


## A pad-button name ("X", "Start"...) in the bottom-right corner of a button, so
## you can see which pad button does the same thing. Only shown in pad mode.
func _add_pad_badge(button: Control, text: String, color: Color) -> Label:
	var l := _badge(text, color)
	l.add_theme_font_size_override("font_size", 15)
	l.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	l.offset_left = -3
	l.offset_right = -3
	l.offset_top = 0
	l.offset_bottom = 0
	l.visible = false
	if button:
		button.add_child(l)
	_pad_badges.append(l)
	return l


## Empty garage: a block with a plus, pointing at the floor ("click to build").
func _flash_hint() -> void:
	var hint := Icon.make("build", 48)
	hint.tooltip_text = "Click the floor to start building!"
	_status.add_child(hint)
	var tw := hint.create_tween().set_loops()
	tw.tween_property(hint, "modulate:a", 0.3, 0.5)
	tw.tween_property(hint, "modulate:a", 1.0, 0.5)


func _say(text: String) -> void:
	_toast.text = text
	_toast_time = 2.5


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time, 0.0, 1.0)
	if using_pad:
		var stick := Input.get_vector("garage_cursor_left", "garage_cursor_right", "garage_cursor_up", "garage_cursor_down", pad_deadzone)
		# Squared: a small tilt moves slowly for fine aiming, full tilt moves fast.
		var speed := pad_cursor_speed * get_viewport().get_visible_rect().size.y
		if stick != Vector2.ZERO:
			move_pad_cursor(stick * stick.length() * speed * delta)
		else:
			_update_ghost() # the camera may be turning under the cursor
		scroll_gallery_at_edge(pad_cursor, delta)
	if _cursor_icon and _cursor_icon.visible:
		var at := pad_cursor if using_pad else get_viewport().get_mouse_position()
		_cursor_icon.position = at + Vector2(16, 12)


# --- on-screen buttons -----------------------------------------------------
# Every button is a picture. Hovering shows its name and key, for grown-ups.

const TILE := 64 # size of the part and top-right buttons, in pixels
const TOOL := 54 # size of the tool buttons down the left side


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var ui := Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.theme = _make_theme()
	layer.add_child(ui)
	_ui = ui

	# Top left: how the vehicle is doing.
	_status = HBoxContainer.new()
	_status.position = Vector2(16, 12)
	_status.add_theme_constant_override("separation", 14)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_status)

	# Left edge: the tools. The first three pick what a click does; one is always lit.
	# They start under the status pictures and are a bit smaller than the part buttons,
	# so the whole column fits above the part bar.
	var tools := VBoxContainer.new()
	tools.offset_left = 12
	tools.offset_top = 84
	tools.add_theme_constant_override("separation", 5)
	tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(tools)
	_mode_buttons["build"] = _tool(tools, "build", "Build: click to add parts  (Esc)", set_mode.bind("build"), true, TOOL)
	_mode_buttons["remove"] = _tool(tools, "remove", "Remove: click a part to take it away  (X)", func(): set_mode("build" if mode == "remove" else "remove"), true, TOOL)
	_add_pad_badge(_mode_buttons["remove"], "X", Color("#4fa3ff"))
	var finish_tools := HBoxContainer.new()
	finish_tools.add_theme_constant_override("separation", 5)
	finish_tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tools.add_child(finish_tools)
	_mode_buttons["wire"] = _tool(finish_tools, "wire", "Wire buttons: click a spring to give it button 1, 2, 3 or none  (B)", func(): set_wiring(not wiring), true, TOOL)
	_mode_buttons["paint"] = _tool(finish_tools, "paint", "Paint: pick a colour, then click a part  (P)", func(): set_mode("build" if mode == "paint" else "paint"), true, TOOL)
	_paint_palette = HBoxContainer.new()
	_paint_palette.position = Vector2(136, 202)
	_paint_palette.add_theme_constant_override("separation", 5)
	_paint_palette.visible = false
	ui.add_child(_paint_palette)
	for color: String in PAINTS:
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(40, 44)
		swatch.toggle_mode = true
		swatch.focus_mode = Control.FOCUS_NONE
		swatch.tooltip_text = "Original colours" if color == "" else color
		swatch.pressed.connect(_choose_paint.bind(color))
		swatch.set_pressed_no_signal(color == paint_color)
		_paint_palette.add_child(swatch)
		_paint_swatches.append(swatch)
		var picture := Icon.make("undo" if color == "" else "swatch", 26)
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		picture.offset_left = 7
		picture.offset_top = 7
		picture.offset_right = -7
		picture.offset_bottom = -7
		if color != "":
			picture.modulate = Color(color)
		swatch.add_child(picture)
	_mode_buttons["build"].set_pressed_no_signal(true)
	tools.add_child(_gap(6))
	# Turn, tip and roll side by side.
	var spin_row := HBoxContainer.new()
	spin_row.add_theme_constant_override("separation", 5)
	spin_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tools.add_child(spin_row)
	_add_pad_badge(_tool(spin_row, "turn", "Turn the part round  (R)", rotate_part.bind("turn"), false, TOOL), "Y", Color("#ffc93c"))
	_tool(spin_row, "tip", "Tip the part over, away from you  (T)", rotate_part.bind("tip"), false, TOOL)
	_tool(spin_row, "roll", "Roll the part sideways  (Y)", rotate_part.bind("roll"), false, TOOL)
	_mirror_button = _tool(tools, "mirror", "Mirror: build both sides at once  (M)", func(): set_mirror(not mirror_on), true, TOOL)
	_add_pad_badge(_mirror_button, "R3", Color.WHITE)
	tools.add_child(_gap(6))
	_add_pad_badge(_tool(tools, "undo", "Undo  (Ctrl+Z)", undo, false, TOOL), "Back", Color.WHITE)
	_tool(tools, "clear", "Start again (Undo brings it back)", func():
		_snapshot()
		clear()
		Game.save_slot = "" # a new vehicle now, even if the name box still says the old one
		_changed(), false, TOOL)

	# Top right: name, save, load, and a big green GO.
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_END
	top.anchor_left = 1.0
	top.anchor_right = 1.0
	top.offset_left = -700
	top.offset_right = -16
	top.offset_top = 12
	top.add_theme_constant_override("separation", 6)
	ui.add_child(top)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Vehicle name"
	_name_edit.custom_minimum_size = Vector2(170, TILE)
	_name_edit.text_changed.connect(func(_t): _update_info())
	_name_edit.text_submitted.connect(func(_t): _name_edit.release_focus())
	top.add_child(_name_edit)
	_tool(top, "save", "Save this vehicle", _save)
	_tool(top, "load", "Load a vehicle", _open_gallery)
	var drive := _tool(top, "drive", "Test drive!  (G)", _test_drive)
	drive.custom_minimum_size = Vector2(TILE, TILE) # square, like the save and load buttons
	_add_pad_badge(drive, "Start", Color.WHITE)
	drive.add_theme_stylebox_override("normal", _tile_style(Color("#2f7a3a"), Color("#5fd35f"), 3))
	drive.add_theme_stylebox_override("hover", _tile_style(Color("#3a9447"), Color("#9dff9d"), 3))
	# Next to it: drive it on the big island instead of the test map.
	var island := _tool(top, "island", "Drive on the island!", _test_drive.bind(Game.ISLAND_SCENE))
	island.add_theme_stylebox_override("normal", _tile_style(Color("#1f5f8a"), Color("#4fa3ff"), 3))
	island.add_theme_stylebox_override("hover", _tile_style(Color("#2a76a8"), Color("#9fd0ff"), 3))

	# Right side, under that: missions, each with your best medal and time.
	var missions := VBoxContainer.new()
	missions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	missions.anchor_left = 1.0
	missions.anchor_right = 1.0
	missions.offset_left = -200
	missions.offset_right = -16
	missions.offset_top = TILE + 24
	missions.alignment = BoxContainer.ALIGNMENT_END
	ui.add_child(missions)
	for m in Game.MISSIONS:
		var b := _tool(missions, "mission", m.name, _start_mission.bind(m.id))
		b.custom_minimum_size = Vector2(TILE * 2.2, TILE)
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
		# The crate-and-flag picture sits on the left, leaving room for the medal and time.
		var icon: Icon = b.get_child(0)
		icon.anchor_right = 0.0
		icon.offset_right = TILE - 6
		icon.offset_top = 6
		icon.offset_bottom = -6
		var best := Game.best(m.id)
		if not best.is_empty():
			# The medal, and the time (numbers, which he can read).
			b.text = "     " + Game.format_time(float(best.time))
			if best.tier != "":
				b.icon = _medal_icon(Game.TIER_COLORS[best.tier])
				b.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# Bottom: one photo button per part. They wrap onto more rows when there are too
	# many for one, and the box grows upwards, so every part stays on screen.
	var bar := HFlowContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.alignment = FlowContainer.ALIGNMENT_CENTER
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.anchor_right = 1.0
	bar.offset_left = 8
	bar.offset_right = -8
	bar.offset_top = -10
	bar.offset_bottom = -10
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.add_theme_constant_override("h_separation", 6)
	bar.add_theme_constant_override("v_separation", 6)
	ui.add_child(bar)
	_part_bar = bar
	for i in part_ids.size():
		var id := part_ids[i]
		var def := PartCatalog.get_part(id)
		var b := _button(bar, "", _select.bind(id))
		b.toggle_mode = true
		b.icon = Photos.part(self, id, 128)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(TILE + 8, TILE + 8)
		b.tooltip_text = def.get("name", id)
		# Keys 1-9 pick the first nine parts; the rest are click-only, so no number.
		if i < 9:
			b.tooltip_text += "  (%d)" % (i + 1)
			b.add_child(_badge(str(i + 1), Color.WHITE))
		_part_buttons[id] = b
		b.mouse_entered.connect(show_part_card.bind(id))
		b.mouse_exited.connect(hide_part_card)

	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	var card_style := _tile_style(Color(0.12, 0.13, 0.16, 0.94), Color("#e0b878"), 2)
	card_style.set_content_margin_all(12)
	_card.add_theme_stylebox_override("panel", card_style)
	ui.add_child(_card)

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

	_lb_badge = _add_pad_badge(null, "LB", Color.WHITE)
	_rb_badge = _add_pad_badge(null, "RB", Color.WHITE)

	# The gamepad cursor: a ring with a dot, white with a dark edge so it shows up on
	# any background. Hidden until the pad is used. Added late so it's drawn on top.
	_cursor = Control.new()
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.visible = false
	_cursor.draw.connect(func():
		_cursor.draw_arc(Vector2.ZERO, 16.0, 0.0, TAU, 40, Color.BLACK, 6.0, true)
		_cursor.draw_arc(Vector2.ZERO, 16.0, 0.0, TAU, 40, Color.WHITE, 3.0, true)
		_cursor.draw_circle(Vector2.ZERO, 4.0, Color.BLACK)
		_cursor.draw_circle(Vector2.ZERO, 2.5, Color("#ffd070")))
	ui.add_child(_cursor)

	# A little bin (remove mode) or push button (wire mode) that follows the mouse.
	_cursor_icon = Icon.make("remove", 34)
	_cursor_icon.visible = false
	ui.add_child(_cursor_icon)


## The part info card: pictures and numbers first (its weight, and how much it
## holds up in water), then its name and what it does in words, for readers. It
## sits just above the part bar, over the button, so it never covers the parts.
func show_part_card(id: String) -> void:
	var def := PartCatalog.get_part(id)
	for c in _card.get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	_card.add_child(box)
	var title := Label.new()
	title.text = def.get("name", id)
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#ffd070"))
	box.add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	var mass := float(def.get("mass", 0))
	var lift := float(def.get("buoyancy", 0))
	row.add_child(Icon.make("weight", 32))
	row.add_child(_card_number("%d kg" % roundi(mass)))
	row.add_child(_gap_h(10))
	# Floats if the water holds up more than it weighs; the number is how much it holds up.
	row.add_child(Icon.make("float" if lift > mass else "sink", 32))
	row.add_child(_card_number("%d kg" % roundi(lift)))
	var words := Label.new()
	words.text = def.get("description", "")
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.custom_minimum_size = Vector2(260, 0)
	words.add_theme_font_size_override("font_size", 15)
	words.visible = words.text != ""
	box.add_child(words)
	card_part = id
	_card.visible = true
	_card.reset_size()
	_place_card.call_deferred(id)


func hide_part_card() -> void:
	card_part = ""
	_card.visible = false


## Above the part bar, centred on the part's button, kept on the screen.
func _place_card(id: String) -> void:
	if card_part != id:
		return
	_card.reset_size()
	var b: Control = _part_buttons[id]
	var screen := get_viewport().get_visible_rect().size
	var x := b.global_position.x + b.size.x / 2.0 - _card.size.x / 2.0
	_card.global_position = Vector2(clampf(x, 8.0, screen.x - _card.size.x - 8.0), _part_bar.global_position.y - _card.size.y - 8.0)


## Where the card is on screen (for tests): Rect2, or an empty one when hidden.
func card_rect() -> Rect2:
	return _card.get_global_rect() if _card.visible else Rect2()


## Where the part bar is on screen (for tests).
func part_bar_rect() -> Rect2:
	return _part_bar.get_global_rect()


func _card_number(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 20)
	return l


func _gap_h(px: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(px, 0)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A square picture button. `toggle` buttons stay lit while they're on.
func _tool(parent: Control, kind: String, tip: String, action: Callable, toggle := false, px := TILE) -> Button:
	var b := _button(parent, "", action)
	b.custom_minimum_size = Vector2(px, px)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN # stay square in a column
	b.tooltip_text = tip
	b.toggle_mode = toggle
	var icon := Icon.make(kind)
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in [SIDE_LEFT, SIDE_TOP]:
		icon.set_offset(side, 10)
	for side in [SIDE_RIGHT, SIDE_BOTTOM]:
		icon.set_offset(side, -10)
	b.add_child(icon)
	return b


func _gap(px: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = px
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE # so Space / arrows don't press buttons
	b.pressed.connect(action)
	parent.add_child(b)
	return b


## Chunky rounded buttons; a lit one gets a thick yellow edge.
func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 18
	var dark := Color(0.16, 0.18, 0.22, 0.85)
	theme.set_stylebox("normal", "Button", _tile_style(dark, Color(1, 1, 1, 0.15), 2))
	theme.set_stylebox("hover", "Button", _tile_style(dark.lightened(0.15), Color(1, 1, 1, 0.5), 2))
	for s in ["pressed", "hover_pressed"]:
		theme.set_stylebox(s, "Button", _tile_style(Color(0.3, 0.27, 0.15, 0.95), Color("#ffc93c"), 4))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	return theme


func _tile_style(bg: Color, edge: Color, width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = edge
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(4)
	return sb


## Give the part a quarter turn. "turn" spins it round like a top, "tip" tips it
## over away from the camera, "roll" rolls it sideways. Tip and roll go the way you're
## looking, so they always match what you see on screen.
func rotate_part(how := "turn") -> void:
	if PartCatalog.rot_count(PartCatalog.get_part(selected)) == 1:
		_say("Wheels always roll forwards")
		return
	var axis := Vector3.UP
	if how != "turn":
		# The camera's right (for tip) or its forward (for roll), snapped to the grid.
		var v := camera.global_basis.x if how == "tip" else -camera.global_basis.z
		axis = Vector3(signf(v.x), 0, 0) if absf(v.x) > absf(v.z) else Vector3(0, 0, signf(v.z))
		if how == "tip":
			axis = -axis # top of the part goes away from you
	rot = PartCatalog.turned(rot, axis)
	if mode != "build":
		set_mode("build")
	_update_ghost()


# --- save and load -----------------------------------------------------------

func _save() -> void:
	var bp := to_blueprint()
	var path := PartCatalog.save_path(bp.name)
	# Saving over a DIFFERENT vehicle (you cleared the old one and built a new one
	# with the same name, say): ask first, so it isn't lost by accident.
	if FileAccess.file_exists(path) and path != Game.save_slot:
		_ask_replace(bp, path)
		return
	_save_as(bp)


func _save_as(bp: Dictionary) -> void:
	_close_gallery()
	var path := PartCatalog.save_blueprint(bp)
	if path != "":
		Game.save_slot = path
		_name_edit.text = bp.name
		Game.blueprint = to_blueprint()
		_say("Saved \"%s\"" % bp.name)


## The "replace it?" box: the saved vehicle's photo crossed out, an arrow, and the
## new one's photo. Three picture buttons: replace it, keep both (the new one gets
## a number on its name), or don't save. Esc, B or a click outside = don't save.
## It's a pop-up like the load pictures, so the pad cursor only sees its buttons.
func _ask_replace(bp: Dictionary, path: String) -> void:
	_close_gallery()
	_gallery = ColorRect.new()
	_gallery.color = Color(0, 0, 0, 0.55)
	_gallery.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed:
			_close_gallery())
	_status.get_parent().add_child(_gallery)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := _tile_style(Color(0.13, 0.15, 0.19, 0.97), Color("#ff5a4f"), 3)
	style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", style)
	_gallery.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	var title := Label.new()
	title.text = "Replace \"%s\"?" % bp.name
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color("#ffd070"))
	col.add_child(title)
	# The old one (crossed out) -> the new one.
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var old_pic := _photo_box(Photos.blueprint(_gallery, PartCatalog.load_blueprint(path), 192), "The one saved now: it would be gone")
	var cross := Icon.make("cross")
	cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	cross.modulate.a = 0.55 # see-through, so you can still tell which vehicle it is
	old_pic.add_child(cross)
	row.add_child(old_pic)
	var arrow := Icon.make("drive", 56)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arrow)
	row.add_child(_photo_box(Photos.blueprint(_gallery, bp, 192), "Your new one"))
	# The choices.
	var choices := HBoxContainer.new()
	choices.alignment = BoxContainer.ALIGNMENT_CENTER
	choices.add_theme_constant_override("separation", 16)
	col.add_child(choices)
	var replace := _tool(choices, "save", "Replace it: save the new one over the old one", _save_as.bind(bp))
	replace.add_theme_stylebox_override("normal", _tile_style(Color("#5a2a26"), Color("#ff5a4f"), 3))
	replace.add_child(_badge("!", Color("#ff5a4f")))
	var both := bp.duplicate(true)
	both.name = _free_name(bp.name)
	var keep := _tool(choices, "save", "Keep both: save the new one as \"%s\"" % both.name, _save_as.bind(both))
	keep.add_theme_stylebox_override("normal", _tile_style(Color("#2f7a3a"), Color("#5fd35f"), 3))
	keep.add_child(_badge("+", Color("#5fd35f")))
	_tool(choices, "close", "Don't save  (Esc)", _close_gallery)


## The first "Name 2", "Name 3"... that isn't saved yet.
func _free_name(base: String) -> String:
	var n := 2
	while FileAccess.file_exists(PartCatalog.save_path("%s %d" % [base, n])):
		n += 1
	return "%s %d" % [base, n]


func _photo_box(texture: Texture2D, tip: String) -> TextureRect:
	var pic := TextureRect.new()
	pic.texture = texture
	pic.custom_minimum_size = Vector2(170, 170)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.tooltip_text = tip
	return pic


## Load: a grid of photos of every vehicle (starters have a star). Click one to load it.
## More than `gallery_rows` rows scroll (mouse wheel, the bar, or the pad cursor at
## the top or bottom edge). Your own saves have a small bin to delete them.
func _open_gallery() -> void:
	if _gallery:
		_close_gallery()
		return
	_gallery = ColorRect.new()
	_gallery.color = Color(0, 0, 0, 0.55)
	_gallery.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_close_gallery()) # click outside the box to close it
	_status.get_parent().add_child(_gallery)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := _tile_style(Color(0.13, 0.15, 0.19, 0.97), Color(1, 1, 1, 0.3), 2)
	style.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", style)
	_gallery.add_child(panel)
	var col := VBoxContainer.new()
	panel.add_child(col)
	var close := _tool(col, "close", "Close  (Esc)", _close_gallery)
	close.custom_minimum_size = Vector2(48, 48)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	const PHOTO := 150
	const GAP := 10
	const COLUMNS := 5
	var paths := PartCatalog.blueprint_paths()
	var rows := ceili(paths.size() / float(COLUMNS))
	_gallery_scroll = ScrollContainer.new()
	_gallery_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Tall enough for gallery_rows rows; the rest scroll. A fat bar, easy to grab.
	_gallery_scroll.get_v_scroll_bar().custom_minimum_size.x = 22
	_gallery_scroll.custom_minimum_size = Vector2(
		COLUMNS * PHOTO + (COLUMNS - 1) * GAP + (30 if rows > gallery_rows else 0),
		mini(rows, gallery_rows) * (PHOTO + GAP) - GAP)
	col.add_child(_gallery_scroll)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", GAP)
	grid.add_theme_constant_override("v_separation", GAP)
	_gallery_scroll.add_child(grid)
	for path in paths:
		var bp := PartCatalog.load_blueprint(path)
		var b := _button(grid, "", _load_from.bind(path))
		b.custom_minimum_size = Vector2(PHOTO, PHOTO)
		b.icon = Photos.blueprint(_gallery, bp, 192)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = str(bp.get("name", path.get_file()))
		if path.begins_with("user://"):
			# A small bin in the corner: delete this save (it asks first).
			var bin := _tool(b, "remove", "Delete \"%s\"" % b.tooltip_text, _ask_delete.bind(path), false, 40)
			bin.position = Vector2(PHOTO - 44, 4) # top-right corner of the photo
		else:
			b.add_child(_badge("★", Color("#ffc93c"))) # a starter vehicle
	# Back where it was (after a delete); waits a frame for the grid to have a size.
	var scroll := _gallery_scroll
	var at := _gallery_scroll_at
	scroll.set_deferred("scroll_vertical", at)


## Pad cursor in the top or bottom strip of the load pictures: scroll that way,
## faster nearer the edge. (The mouse has its wheel and the bar.)
func scroll_gallery_at_edge(point: Vector2, delta: float) -> void:
	if _gallery_scroll == null or not is_instance_valid(_gallery_scroll):
		return
	var r := _gallery_scroll.get_global_rect()
	if point.x < r.position.x or point.x > r.end.x:
		return
	var band := 50.0
	var push := 0.0
	if point.y < r.position.y + band:
		push = -clampf((r.position.y + band - point.y) / band, 0.0, 1.0)
	elif point.y > r.end.y - band:
		push = clampf((point.y - (r.end.y - band)) / band, 0.0, 1.0)
	if push != 0.0:
		_gallery_scroll.scroll_vertical += int(push * gallery_pad_scroll * 160.0 * delta + signf(push))


## The "delete it?" box: the save's photo crossed out, a red bin and a "no" cross.
## Esc, B or a click outside = keep it.
func _ask_delete(path: String) -> void:
	_gallery_scroll_at = _gallery_scroll.scroll_vertical if _gallery_scroll else 0
	var bp := PartCatalog.load_blueprint(path)
	_close_gallery(false)
	_gallery = ColorRect.new()
	_gallery.color = Color(0, 0, 0, 0.55)
	_gallery.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed:
			_keep_save())
	_status.get_parent().add_child(_gallery)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := _tile_style(Color(0.13, 0.15, 0.19, 0.97), Color("#ff5a4f"), 3)
	style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", style)
	_gallery.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	var title := Label.new()
	title.text = "Delete \"%s\"?" % str(bp.get("name", path.get_file()))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color("#ffd070"))
	col.add_child(title)
	var pic := _photo_box(Photos.blueprint(_gallery, bp, 192), "This one would be gone for good")
	pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var cross := Icon.make("cross")
	cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	cross.modulate.a = 0.55 # see-through, so you can still tell which vehicle it is
	pic.add_child(cross)
	col.add_child(pic)
	var choices := HBoxContainer.new()
	choices.alignment = BoxContainer.ALIGNMENT_CENTER
	choices.add_theme_constant_override("separation", 16)
	col.add_child(choices)
	var yes := _tool(choices, "remove", "Delete it", _delete_save.bind(path))
	yes.add_theme_stylebox_override("normal", _tile_style(Color("#5a2a26"), Color("#ff5a4f"), 3))
	yes.add_child(_badge("!", Color("#ff5a4f")))
	_tool(choices, "close", "Don't delete  (Esc)", _keep_save)


func _delete_save(path: String) -> void:
	var vehicle_name := str(PartCatalog.load_blueprint(path).get("name", path.get_file()))
	if PartCatalog.delete_blueprint(path):
		# The build in the garage stays; it just isn't saved anywhere any more.
		if Game.save_slot == path:
			Game.save_slot = ""
		_say("Deleted \"%s\"" % vehicle_name)
	_keep_save()


## Back to the load pictures, scrolled where they were.
func _keep_save() -> void:
	_close_gallery(false)
	_open_gallery()
	_gallery_scroll_at = 0


func _close_gallery(forget_scroll := true) -> void:
	if _gallery:
		_gallery.queue_free() # frees the photos too
		_gallery = null
	_gallery_scroll = null
	if forget_scroll:
		_gallery_scroll_at = 0


func _load_from(path: String) -> void:
	_close_gallery()
	_snapshot()
	_load_blueprint(PartCatalog.load_blueprint(path))
	# Saving it again goes back in the same file without asking. A starter isn't a save.
	Game.save_slot = path if path.begins_with("user://") else ""
	_say("Loaded \"%s\"" % _name_edit.text)
