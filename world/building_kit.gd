extends RefCounted
## The building kit: snaps buildings together from pieces, so nothing has to be
## modelled from scratch.
##
##   walls    plaster, planks, corrugated (metal ribs) or stripes (beach hut)
##   roof     gable, hip, flat, shed, barn or vault (curved, like a hangar)
##   windows  laid out by themselves: as many as fit each wall and floor
##   door     house, roll (roll-up with hazard stripes), barn or shop (shop window + awning)
##   extras   plinth, corner boards, chimney, solar panels, attic window, roof vent,
##            skylights, a round emblem sign (gear, anchor, wheat, bolt)
##   others   tower (chimney, silo, lighthouse), crane, containers, bridge, charger
##
## data/buildings.json holds the TEMPLATES: which pieces a kind of building uses,
## and their numbers. A building in data/town.json names its template and can
## change any of those numbers. world/town.gd places it and adds the colliders
## this kit hands back.
##
## Every piece draws into a Baker (kit/baker.gd) in the building's own frame:
## the middle of its floor at (0, 0, 0), front door facing -Z, up +Y.
## No class_name (see CLAUDE.md): preload it.

const Baker := preload("res://kit/baker.gd")
const TEMPLATES_PATH := "res://data/buildings.json"
const DARK := Color("#2c3038")
const STEEL := Color("#a9b0ba")
const HAZARD := Color("#f2b233")
const SOLAR := Color("#24406b")
const CONTAINER := Vector3(6.0, 2.6, 2.44) # one shipping container (metres)

static var _data := {}


# --- templates ----------------------------------------------------------------------

## The full settings for one building: the defaults, then its template (and the
## template that one "extends"), then whatever town.json says for this building.
## Chances (0..1) are rolled here, from a seed made from where the building stands.
static func settings(spec: Dictionary) -> Dictionary:
	if _data.is_empty():
		_data = PartCatalog.load_json(TEMPLATES_PATH)
	var kind: String = spec.get("type", "house")
	var chain := []
	var t := kind
	while t != "" and _data.get("templates", {}).has(t) and chain.size() < 8:
		chain.push_front(_data.templates[t])
		t = _data.templates[t].get("extends", "")
	var p: Dictionary = _data.get("defaults", {}).duplicate(true)
	for layer: Dictionary in chain:
		p.merge(layer, true)
	p.merge(spec, true)
	p["type"] = kind
	# Every building rolls its own dice from where it stands, so the town is the same every time.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(spec.get("center", [0, 0])) + kind)
	for key in ["chimney", "shutters", "solar", "attic", "vent", "door_side"]:
		var v = p.get(key, false)
		var roll := rng.randf()
		p[key] = v if v is bool else roll < float(v)
	p["door_x_sign"] = -1.0 if rng.randf() < 0.5 else 1.0
	p["chimney_x"] = rng.randf_range(-0.3, 0.3)
	p["rng_seed"] = rng.randi()
	return p


## How much ground the building covers (width, depth), before turning.
static func footprint(p: Dictionary) -> Vector2:
	match p.type:
		"tower", "lighthouse":
			return Vector2.ONE * float(p.radius) * 2.0
		"crane":
			return Vector2(4.0, 4.0)
		"containers":
			return Vector2(6.4, 2.8 * _container_layout(p).size())
	return Vector2(float(p.size[0]), float(p.size[1]))


## Builds the building into `b` (already in the building's frame) and returns its
## colliders: [{"box": size, "xf": Transform3D}] or [{"cyl": [radius, height], "xf"}].
## `below` is how far the walls reach down under the floor (to the lowest ground).
static func build(b: Baker, p: Dictionary, below: float) -> Array:
	match p.type:
		"tower", "lighthouse":
			return tower(b, p, below)
		"crane":
			return crane(b, p, below)
		"containers":
			return containers(b, p)
		"bridge":
			return bridge(b, p, below)
		"charger":
			return charger(b, p, below)
	return house(b, p, below)


# --- houses, shops, sheds, barns, the Garage -------------------------------------------

static func house(b: Baker, p: Dictionary, below: float) -> Array:
	var w := float(p.size[0])
	var d := float(p.size[1])
	var h := float(p.size[2])
	var wall := Color(p.get("wall", "#efe6d2"))
	var roof_color := Color(p.get("roof", "#d9432f"))
	p["wall_color"] = wall
	p["roof_color"] = roof_color
	p["door_color"] = Color(p.get("door_color", roof_color.darkened(0.25).to_html()))
	var floors := maxi(1, roundi(h / float(p.floor_height)))
	var rows := int(p.get("window_rows", 0))
	if rows <= 0:
		rows = floors

	walls(b, p, w, d, h, below)
	# Where the door goes: in the middle, or off to one side.
	var door_x := 0.0
	if p.door == "house" and p.door_side:
		door_x = p.door_x_sign * w * 0.25
	p["door_x"] = door_x
	var top := roof(b, p, w, d, h)

	for wf in _wall_frames(w, d):
		b.push(wf.xf)
		if p.get("windows_" + wf.face, true):
			windows(b, p, wf, h, rows)
		if wf.face == "front":
			door(b, p, wf.len, h, top)
		b.pop()
	return [{"box": Vector3(w, h + below, d), "xf": Transform3D(Basis.IDENTITY, Vector3(0, (h - below) / 2.0, 0))}]


## The four walls, and what's on them: plinth, boards, ribs or stripes, corner boards.
static func walls(b: Baker, p: Dictionary, w: float, d: float, h: float, below: float) -> void:
	var wall: Color = p.wall_color
	b.box(Vector3(w, h + below, d), wall, Vector3(0, (h - below) / 2.0, 0))
	var plinth := float(p.plinth)
	if plinth > 0.0: # a stone base, so the house sits on the ground
		b.box(Vector3(w + 0.16, plinth + below, d + 0.16), Color(p.plinth_color), Vector3(0, (plinth - below) / 2.0, 0))
	match p.walls:
		"planks": # wooden boards: a thin dark line every board, wrapped round all four walls
			var y := plinth + 0.45
			while y < h - 0.2:
				b.box(Vector3(w + 0.04, 0.05, d + 0.04), wall.darkened(0.2), Vector3(0, y, 0))
				y += 0.45
		"corrugated": # metal ribs, each going right round the building
			var step := 0.7
			var x := -w / 2.0 + step
			while x < w / 2.0 - 0.3:
				b.box(Vector3(0.14, h - plinth, d + 0.06), wall.lightened(0.1), Vector3(x, (h + plinth) / 2.0, 0))
				x += step
			var z := -d / 2.0 + step
			while z < d / 2.0 - 0.3:
				b.box(Vector3(w + 0.06, h - plinth, 0.14), wall.lightened(0.1), Vector3(0, (h + plinth) / 2.0, z))
				z += step
		"stripes": # beach-hut stripes in white
			var x := -w / 2.0 + 0.45
			while x < w / 2.0:
				b.box(Vector3(0.45, h - plinth, d + 0.04), Color("#f8f6f0"), Vector3(x, (h + plinth) / 2.0, 0))
				x += 0.9
			var z := -d / 2.0 + 0.45
			while z < d / 2.0:
				b.box(Vector3(w + 0.04, h - plinth, 0.45), Color("#f8f6f0"), Vector3(0, (h + plinth) / 2.0, z))
				z += 0.9
		_: # plaster: a band between floors on taller houses
			var floors := maxi(1, roundi(h / float(p.floor_height)))
			for f in range(1, floors):
				b.box(Vector3(w + 0.06, 0.18, d + 0.06), Color(p.trim_color), Vector3(0, h * f / floors, 0))
	if p.corners:
		var trim := Color(p.trim_color)
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				b.box(Vector3(0.34, h - plinth, 0.34), trim, Vector3(sx * w / 2.0, (h + plinth) / 2.0, sz * d / 2.0))


## The four walls as frames for windows and doors: x along the wall, y up, +z out.
static func _wall_frames(w: float, d: float) -> Array:
	var out := []
	for f: Array in [["front", Vector3.FORWARD, w, d], ["back", Vector3.BACK, w, d], ["left", Vector3.LEFT, d, w], ["right", Vector3.RIGHT, d, w]]:
		var n: Vector3 = f[1]
		var basis := Basis(Vector3.UP.cross(n), Vector3.UP, n)
		out.append({"face": f[0] if f[0] in ["front", "back"] else "sides", "len": f[2],
			"xf": Transform3D(basis, n * float(f[3]) / 2.0)})
	return out


## As many windows as fit along the wall, one row per floor (or `window_rows`),
## keeping clear of the corners and the door.
static func windows(b: Baker, p: Dictionary, wf: Dictionary, h: float, rows: int) -> void:
	var length: float = wf.len
	var spacing := float(p.window_spacing)
	var size := Vector2(p.window_size[0], p.window_size[1])
	var row_h := h / rows
	size.y = minf(size.y, row_h * 0.55)
	var count := int((length - 1.6) / spacing)
	if count <= 0:
		return
	var front: bool = wf.face == "front"
	for r in rows:
		if front and r == 0 and p.door == "shop":
			continue # the shop window is there
		var y := row_h * r + row_h * 0.55
		for k in count:
			var x := (k + 0.5 - count / 2.0) * spacing
			if front and r == 0 and _near_door(p, length, h, x, size.x):
				continue
			b.push_at(Vector3(x, y, 0))
			window(b, p, size)
			b.pop()


static func _near_door(p: Dictionary, length: float, h: float, x: float, win_w: float) -> bool:
	var door_w := float(p.door_size[0])
	if p.door in ["roll", "barn"]:
		door_w = door_w * length + 1.4
	# In the wall's frame x runs the other way to the building's (it faces out).
	return absf(x + float(p.get("door_x", 0.0))) < door_w / 2.0 + win_w / 2.0 + 0.4


## One window: glass (lighter at the top, like a reflection), a frame, a cross,
## a sill, and shutters on some houses. Centred on (0, 0, 0) of the wall frame.
static func window(b: Baker, p: Dictionary, size: Vector2) -> void:
	var trim := Color(p.trim_color)
	var glass := Color(p.window_color)
	var fw := size.x
	var fh := size.y
	var t := 0.13
	b.box(Vector3(fw, fh, 0.1), glass.darkened(0.15), Vector3.ZERO)
	b.box(Vector3(fw, fh * 0.4, 0.1), glass.lightened(0.3), Vector3(0, fh * 0.3, 0.02))
	for s: float in [-1.0, 1.0]:
		b.box(Vector3(fw + 2.0 * t, t, 0.18), trim, Vector3(0, s * (fh + t) / 2.0, 0.03))
		b.box(Vector3(t, fh, 0.18), trim, Vector3(s * (fw + t) / 2.0, 0, 0.03))
	b.box(Vector3(0.07, fh, 0.14), trim, Vector3(0, 0, 0.03))
	b.box(Vector3(fw, 0.07, 0.14), trim, Vector3(0, 0, 0.03))
	b.box(Vector3(fw + 0.4, 0.1, 0.3), trim.darkened(0.08), Vector3(0, -fh / 2.0 - t - 0.04, 0.1))
	if p.get("shutters", false):
		var sc: Color = p.get("roof_color", Color("#2f78d0"))
		for s: float in [-1.0, 1.0]:
			var sx := s * (fw / 2.0 + t + fw * 0.25 + 0.04)
			b.box(Vector3(fw * 0.5, fh + 2.0 * t, 0.07), sc, Vector3(sx, 0, 0.05))
			for k in 3:
				b.box(Vector3(fw * 0.38, 0.05, 0.09), sc.darkened(0.2), Vector3(sx, (k - 1) * fh * 0.3, 0.05))


## The front door, in the front wall's frame. `roof_top` is how high the roof goes
## (for the emblem).
static func door(b: Baker, p: Dictionary, length: float, h: float, roof_top: float) -> void:
	var x := -float(p.door_x) # the wall frame's x runs the other way
	var top := 0.0
	match p.door:
		"roll":
			top = _roll_door(b, p, length, h)
		"barn":
			top = _barn_door(b, p, length, h)
		"shop":
			top = _shop_front(b, p, length, h)
		_:
			top = _house_door(b, p, x)
	if p.emblem != "none":
		var r := clampf(length * 0.06, 0.6, 2.4)
		var y := minf(top + r + 0.5, maxf(h - r - 0.3, top + r + 0.2))
		if p.roof_type in ["vault", "gable", "barn"] and p.ridge == "z":
			y = maxf(y, h + (roof_top - h) * 0.35) # up in the arch, where there's room
		b.push_at(Vector3(0, y, 0.05))
		emblem(b, p.emblem, r, Color(p.trim_color))
		b.pop()


static func _house_door(b: Baker, p: Dictionary, x: float) -> float:
	var dw := float(p.door_size[0])
	var dh := float(p.door_size[1])
	var col: Color = p.door_color
	var trim := Color(p.trim_color)
	b.box(Vector3(dw, dh, 0.12), col, Vector3(x, dh / 2.0, 0))
	for y: float in [dh * 0.3, dh * 0.72]: # two raised panels
		b.box(Vector3(dw * 0.62, dh * 0.3, 0.16), col.lightened(0.08), Vector3(x, y, 0))
	b.box(Vector3(0.1, 0.1, 0.24), Color("#e3b54a"), Vector3(x + dw * 0.36, dh * 0.48, 0), Basis.IDENTITY, "metal")
	b.box(Vector3(dw + 0.32, 0.16, 0.2), trim, Vector3(x, dh + 0.08, 0.02))
	for s: float in [-1.0, 1.0]:
		b.box(Vector3(0.16, dh, 0.2), trim, Vector3(x + s * (dw / 2.0 + 0.08), dh / 2.0, 0.02))
	b.box(Vector3(dw + 0.7, 0.32, 0.7), Color(p.plinth_color).lightened(0.1), Vector3(x, -0.06, 0.35)) # the step
	if p.canopy:
		var y := dh + 0.5
		var hw := dw / 2.0 + 0.45
		b.slab(Vector3(x - hw, y, 0.02), Vector3(x + hw, y, 0.02), Vector3(x - hw, y - 0.3, 0.9), Vector3(x + hw, y - 0.3, 0.9), 0.1, Vector3.UP, p.roof_color)
		for s: float in [-1.0, 1.0]:
			b.box(Vector3(0.1, 0.42, 0.42), trim, Vector3(x + s * (hw - 0.2), y - 0.32, 0.22))
	return dh + 0.6


## The Garage's big door: open, dark inside, with the rolled-up door at the top,
## a yellow frame, and hazard stripes on the posts and on the ground.
static func _roll_door(b: Baker, p: Dictionary, length: float, h: float) -> float:
	var dw := float(p.door_size[0]) * length
	var dh := float(p.door_size[1]) * h
	var frame := Color(p.trim_color)
	b.box(Vector3(dw, dh, 0.1), DARK, Vector3(0, dh / 2.0, 0.0))
	# The door itself, rolled most of the way up: a band of slats at the top.
	var band := dh * 0.22
	b.box(Vector3(dw, band, 0.14), Color("#c9ced6"), Vector3(0, dh - band / 2.0, 0.02))
	var y := dh - 0.35
	while y > dh - band:
		b.box(Vector3(dw, 0.06, 0.18), Color("#9aa1ab"), Vector3(0, y, 0.02))
		y -= 0.35
	b.box(Vector3(dw, 0.3, 0.2), DARK.lightened(0.1), Vector3(0, dh - band - 0.1, 0.04)) # the bottom bar
	for s: float in [-1.0, 1.0]:
		var px := s * (dw / 2.0 + 0.35)
		b.box(Vector3(0.7, dh + 0.7, 0.34), frame, Vector3(px, (dh + 0.7) / 2.0, 0.06))
		hazard(b, Vector3(px - 0.35, 0.05, 0.24), Vector3.RIGHT, Vector3.UP, 0.7, 1.8, Vector3.BACK)
	b.box(Vector3(dw + 1.4, 0.7, 0.34), frame, Vector3(0, dh + 0.35, 0.06))
	# Hazard stripes on the ground in front, where you drive out.
	hazard(b, Vector3(-dw / 2.0, 0.06, 1.2), Vector3.RIGHT, Vector3.BACK, dw, 0.8, Vector3.UP)
	return dh + 0.7


## Barn doors: two leaves with white frames and crosses, and a hay door above.
static func _barn_door(b: Baker, p: Dictionary, length: float, h: float) -> float:
	var dw := float(p.door_size[0]) * length
	var dh := float(p.door_size[1]) * h
	var col: Color = p.wall_color.darkened(0.15)
	var trim := Color(p.trim_color)
	for s: float in [-1.0, 1.0]:
		var cx := s * dw / 4.0
		_framed_cross(b, Vector3(cx, dh / 2.0, 0), Vector2(dw / 2.0 - 0.06, dh), col, trim)
	var hay := Vector2(dw * 0.4, minf(dh * 0.35, h - dh - 0.4))
	if hay.y > 0.8:
		_framed_cross(b, Vector3(0, dh + 0.3 + hay.y / 2.0, 0), hay, col, trim)
	return dh + 0.3


static func _framed_cross(b: Baker, at: Vector3, size: Vector2, col: Color, trim: Color) -> void:
	b.box(Vector3(size.x, size.y, 0.12), col, at)
	var t := 0.18
	for s: float in [-1.0, 1.0]:
		b.box(Vector3(size.x, t, 0.2), trim, at + Vector3(0, s * (size.y - t) / 2.0, 0.02))
		b.box(Vector3(t, size.y, 0.2), trim, at + Vector3(s * (size.x - t) / 2.0, 0, 0.02))
		var diag := Vector2(size.x - 2.0 * t, size.y - 2.0 * t)
		b.box(Vector3(diag.length(), t * 0.8, 0.18), trim, at + Vector3(0, 0, 0.02), Basis(Vector3.BACK, s * atan2(diag.y, diag.x)))


## A shop's ground floor: a big window with glazing bars, a door at the side,
## a striped awning and a sign board above it.
static func _shop_front(b: Baker, p: Dictionary, length: float, h: float) -> float:
	var floors := maxi(1, roundi(h / float(p.floor_height)))
	var fh := h / floors
	var trim := Color(p.trim_color)
	var stripe: Color = p.roof_color
	var ww := length * 0.6
	var wh := minf(fh * 0.62, 2.8)
	var wx := -length * 0.1
	b.push_at(Vector3(wx, 0.5 + wh / 2.0, 0))
	window(b, {"trim_color": p.trim_color, "window_color": p.window_color, "shutters": false}, Vector2(ww, wh))
	b.pop()
	var bars := int(ww / 1.6)
	for k in range(1, bars):
		b.box(Vector3(0.1, wh, 0.16), trim, Vector3(wx - ww / 2.0 + ww * k / bars, 0.5 + wh / 2.0, 0.03))
	var dx := length * 0.36
	b.box(Vector3(1.3, 2.4, 0.12), p.door_color, Vector3(dx, 1.2, 0))
	b.box(Vector3(1.0, 1.4, 0.16), Color(p.window_color), Vector3(dx, 1.5, 0))
	b.box(Vector3(1.6, 0.15, 0.2), trim, Vector3(dx, 2.48, 0.02))
	# The awning: stripes sloping out over the window, with a frilly edge.
	var ay := 0.5 + wh + 0.55
	var stripes := maxi(4, int(length / 1.2))
	for k in stripes:
		var x0 := -length / 2.0 + 0.3 + (length - 0.6) * k / stripes
		var x1 := -length / 2.0 + 0.3 + (length - 0.6) * (k + 1) / stripes
		var c := stripe if k % 2 == 0 else Color("#f8f6f0")
		b.slab(Vector3(x0, ay + 0.5, 0.05), Vector3(x1, ay + 0.5, 0.05), Vector3(x0, ay - 0.2, 1.8), Vector3(x1, ay - 0.2, 1.8), 0.08, Vector3.UP, c, c.darkened(0.2))
		b.box(Vector3(x1 - x0, 0.35, 0.06), c, Vector3((x0 + x1) / 2.0, ay - 0.35, 1.82))
	# The sign board (a picture or word could go on it later).
	var sy := minf(ay + 1.25, fh - 0.5)
	b.box(Vector3(length * 0.66 + 0.24, 1.14, 0.12), trim, Vector3(0, sy, 0.02))
	b.box(Vector3(length * 0.66, 0.9, 0.2), stripe.darkened(0.1), Vector3(0, sy, 0.02))
	return sy + 0.6


## Diagonal hazard stripes on a flat strip: it starts at `origin`, runs `length`
## along `along` and `width` along `across`, facing `out`.
static func hazard(b: Baker, origin: Vector3, along: Vector3, across: Vector3, length: float, width: float, out: Vector3) -> void:
	var lift := out * 0.01
	b.quad(origin, origin + along * length, origin + along * length + across * width, origin + across * width, out, DARK)
	var s := 0.45
	var x := -width
	while x < length:
		var a0 := clampf(x, 0.0, length)
		var a1 := clampf(x + s, 0.0, length)
		var b0 := clampf(x + width, 0.0, length)
		var b1 := clampf(x + width + s, 0.0, length)
		b.quad(origin + lift + along * a0, origin + lift + along * a1,
			origin + lift + along * b1 + across * width, origin + lift + along * b0 + across * width, out, HAZARD)
		x += s * 2.0


## A round sign with a picture: a gear for the Garage, an anchor for the harbour,
## wheat for the farm, a lightning bolt for a charging station. Drawn facing +z, radius r.
static func emblem(b: Baker, kind: String, r: float, plate: Color) -> void:
	var ink := DARK
	b.cyl(r, 0.16, plate, Vector3.ZERO, Vector3.BACK, 0.05, 24)
	b.lathe(KitMesh.ring_profile(r, 0.18, 0.22, 0.05, 1), ink, Vector3.ZERO, Vector3.BACK, 24, "paint")
	var z := Vector3(0, 0, 0.1)
	match kind:
		"gear":
			b.lathe(KitMesh.ring_profile(r * 0.4, r * 0.26, 0.1, 0.02, 1), ink, z, Vector3.BACK, 16, "paint")
			for k in 8:
				var a := TAU * k / 8.0
				b.box(Vector3(r * 0.2, r * 0.2, 0.1), ink, z + Vector3(cos(a), sin(a), 0) * r * 0.6, Basis(Vector3.BACK, a))
		"anchor":
			b.box(Vector3(r * 0.14, r * 1.1, 0.1), ink, z + Vector3(0, 0.05 * r, 0))
			b.box(Vector3(r * 0.7, r * 0.12, 0.1), ink, z + Vector3(0, r * 0.4, 0))
			b.lathe(KitMesh.ring_profile(r * 0.12, r * 0.08, 0.1, 0.02, 1), ink, z + Vector3(0, r * 0.68, 0), Vector3.BACK, 12, "paint")
			for k in 7: # the curved bottom, as a row of short bars
				var a := lerpf(PI * 1.15, PI * 1.85, k / 6.0)
				b.box(Vector3(r * 0.22, r * 0.12, 0.1), ink, z + Vector3(cos(a) * r * 0.55, sin(a) * r * 0.55 - r * 0.02, 0), Basis(Vector3.BACK, a + PI / 2.0))
		"bolt":
			lightning(b, z, r, HAZARD, Vector3.BACK)
		"wheat":
			b.box(Vector3(r * 0.08, r * 1.2, 0.1), ink, z)
			for k in 4:
				for s: float in [-1.0, 1.0]:
					b.box(Vector3(r * 0.14, r * 0.26, 0.1), ink, z + Vector3(s * r * 0.13, r * (0.45 - k * 0.24), 0), Basis(Vector3.BACK, -s * 0.5))


## A lightning bolt (the "power" picture), `r` tall from its middle, drawn in the
## x-y plane at `at`, facing `out`. Two pieces: a slanted bar on top and a
## pointed tail below, the way you'd draw one.
static func lightning(b: Baker, at: Vector3, r: float, col: Color, out: Vector3) -> void:
	var q := func(x: float, y: float) -> Vector3: return at + Vector3(x, y, 0) * r
	b.quad(q.call(-0.32, 0.06), q.call(0.12, 0.06), q.call(0.42, 0.82), q.call(0.02, 0.82), out, col)
	b.tri(q.call(-0.12, 0.16), q.call(0.36, 0.16), q.call(-0.24, -0.86), out, col)


# --- roofs ---------------------------------------------------------------------------

## Puts the roof on, with its chimney, solar panels, attic window, vent and
## skylights. Returns how high the top of the roof is.
static func roof(b: Baker, p: Dictionary, w: float, d: float, h: float) -> float:
	var turned: bool = p.ridge == "z"
	if turned: # draw it with the top running along x anyway, then turn it
		b.push_at(Vector3.ZERO, Basis(Vector3.UP, PI / 2.0))
		var t := w
		w = d
		d = t
	var top := h
	match p.roof_type:
		"flat":
			top = _flat(b, p, w, d, h)
		"hip":
			top = _hip(b, p, w, d, h)
		"shed":
			top = _shed(b, p, w, d, h)
		"barn":
			top = _barn(b, p, w, d, h)
		"vault":
			top = _vault(b, p, w, d, h)
		_:
			top = _gable(b, p, w, d, h)
	if p.chimney and p.roof_type in ["gable", "hip", "flat", "shed"]:
		var cx := float(p.chimney_x) * w
		var base := h - 0.5
		var tip := top + 1.1 if p.roof_type != "flat" else h + 2.4
		var col := Color(p.chimney_color)
		b.box(Vector3(0.9, tip - base, 0.9), col, Vector3(cx, (tip + base) / 2.0, d * 0.2))
		b.box(Vector3(1.15, 0.28, 1.15), col.darkened(0.25), Vector3(cx, tip, d * 0.2))
		b.cyl(0.2, 0.5, DARK, Vector3(cx, tip + 0.35, d * 0.2), Vector3.UP, 0.04, 8)
	if turned:
		b.pop()
	return top


## Two slopes meeting at the top (the ridge), with the ends filled in with wall.
static func _gable(b: Baker, p: Dictionary, w: float, d: float, h: float) -> float:
	var pitch := float(p.pitch)
	var o := float(p.overhang)
	var rise := pitch * d / 2.0
	var top := h + rise
	var side := o * 0.6
	var e := h - o * pitch # the eave hangs lower as it reaches out
	var x0 := -w / 2.0 - side
	var x1 := w / 2.0 + side
	var col: Color = p.roof_color
	for s: float in [-1.0, 1.0]:
		var a0 := Vector3(x0, e, s * (d / 2.0 + o))
		var a1 := Vector3(x1, e, s * (d / 2.0 + o))
		var r0 := Vector3(x0, top, 0)
		var r1 := Vector3(x1, top, 0)
		b.slab(a0, a1, r0, r1, 0.25, Vector3.UP, col if s < 0 else col.darkened(0.06))
		if p.tiles:
			_tiles(b, a0, a1, r0, r1, 0.25, col)
		if s < 0 and p.solar:
			_solar(b, a0, a1, r0, r1, 0.25)
	for s: float in [-1.0, 1.0]: # the triangle of wall under each end of the roof
		b.poly(PackedVector3Array([Vector3(s * w / 2.0, h, -d / 2.0), Vector3(s * w / 2.0, h, d / 2.0), Vector3(s * w / 2.0, top, 0)]), Vector3(s, 0, 0), p.wall_color)
		if p.attic and rise > 1.6:
			b.push(Transform3D(Basis(Vector3.UP.cross(Vector3(s, 0, 0)), Vector3.UP, Vector3(s, 0, 0)), Vector3(s * w / 2.0, h + rise * 0.36, 0)))
			window(b, p, Vector2(0.8, 0.8))
			b.pop()
	b.box(Vector3(x1 - x0 + 0.1, 0.3, 0.5), col.darkened(0.3), Vector3(0, top + 0.2, 0)) # ridge cap
	return top


## Four slopes: the ends slope too.
static func _hip(b: Baker, p: Dictionary, w: float, d: float, h: float) -> float:
	var pitch := float(p.pitch)
	var o := float(p.overhang)
	var rise := pitch * d / 2.0
	var top := h + rise
	var e := h - o * pitch
	var X := w / 2.0 + o
	var Z := d / 2.0 + o
	var rl := maxf(0.0, (w - d) / 2.0) # half the ridge's length
	var col: Color = p.roof_color
	var t := Vector3(0, 0.25, 0)
	var r0 := Vector3(-rl, top, 0) + t
	var r1 := Vector3(rl, top, 0) + t
	for s: float in [-1.0, 1.0]:
		var a0 := Vector3(-X, e, s * Z) + t
		var a1 := Vector3(X, e, s * Z) + t
		b.quad(a0, a1, r1, r0, Vector3(0, 1, s), col if s < 0 else col.darkened(0.06))
		if p.tiles:
			_tiles(b, a0 - t, a1 - t, r0 - t, r1 - t, 0.25, col)
		if s < 0 and p.solar:
			_solar(b, a0 - t, a1 - t, r0 - t, r1 - t, 0.25)
		b.tri(Vector3(s * X, e, -Z) + t, Vector3(s * X, e, Z) + t, r1 if s > 0 else r0, Vector3(s, 1, 0), col.darkened(0.12))
		b.box(Vector3(2.0 * X, 0.25, 0.08), col.darkened(0.2), Vector3(0, e + 0.125, s * Z))
		b.box(Vector3(0.08, 0.25, 2.0 * Z), col.darkened(0.2), Vector3(s * X, e + 0.125, 0))
	b.quad(Vector3(-X, e, -Z), Vector3(X, e, -Z), Vector3(X, e, Z), Vector3(-X, e, Z), Vector3.DOWN, col.darkened(0.4))
	if rl > 0.0:
		b.box(Vector3(rl * 2.0 + 0.4, 0.28, 0.45), col.darkened(0.3), Vector3(0, top + 0.3, 0))
	return top + 0.25


## A flat roof with a low wall round it, a cap on the wall, and maybe a vent box.
static func _flat(b: Baker, p: Dictionary, w: float, d: float, h: float) -> float:
	var wall: Color = p.wall_color
	var trim := Color(p.trim_color)
	b.box(Vector3(w - 0.2, 0.2, d - 0.2), wall.darkened(0.35), Vector3(0, h + 0.1, 0))
	for s: float in [-1.0, 1.0]:
		b.box(Vector3(w, 0.9, 0.3), wall, Vector3(0, h + 0.45, s * (d / 2.0 - 0.15)))
		b.box(Vector3(0.3, 0.9, d), wall, Vector3(s * (w / 2.0 - 0.15), h + 0.45, 0))
		b.box(Vector3(w + 0.2, 0.14, 0.5), trim, Vector3(0, h + 0.95, s * (d / 2.0 - 0.15)))
		b.box(Vector3(0.5, 0.14, d + 0.2), trim, Vector3(s * (w / 2.0 - 0.15), h + 0.95, 0))
	if p.vent:
		b.rbox(Vector3(1.6, 0.9, 1.2), Color("#b8bec7"), Vector3(w * 0.2, h + 0.65, d * 0.15), 0.08, Basis.IDENTITY, 1)
		b.cyl(0.4, 0.06, DARK, Vector3(w * 0.2, h + 1.12, d * 0.15), Vector3.UP, 0.0, 12)
	if p.solar:
		_solar(b, Vector3(-w / 2.0 + 0.6, h + 0.1, -d / 2.0 + 0.6), Vector3(w / 2.0 - 0.6, h + 0.1, -d / 2.0 + 0.6), Vector3(-w / 2.0 + 0.6, h + 0.6, 0), Vector3(w / 2.0 - 0.6, h + 0.6, 0), 0.05)
	return h + 1.0


## One slope, high at the front.
static func _shed(b: Baker, p: Dictionary, w: float, d: float, h: float) -> float:
	var pitch := float(p.pitch)
	var o := float(p.overhang)
	var rise := pitch * d
	var side := o * 0.6
	var col: Color = p.roof_color
	var a0 := Vector3(-w / 2.0 - side, h - o * pitch, d / 2.0 + o)
	var a1 := Vector3(w / 2.0 + side, h - o * pitch, d / 2.0 + o)
	var r0 := Vector3(-w / 2.0 - side, h + rise + o * pitch, -d / 2.0 - o)
	var r1 := Vector3(w / 2.0 + side, h + rise + o * pitch, -d / 2.0 - o)
	b.slab(a0, a1, r0, r1, 0.25, Vector3.UP, col)
	if p.tiles:
		_tiles(b, a0, a1, r0, r1, 0.25, col)
	b.quad(Vector3(-w / 2.0, h, -d / 2.0), Vector3(w / 2.0, h, -d / 2.0), Vector3(w / 2.0, h + rise, -d / 2.0), Vector3(-w / 2.0, h + rise, -d / 2.0), Vector3.FORWARD, p.wall_color)
	for s: float in [-1.0, 1.0]:
		b.poly(PackedVector3Array([Vector3(s * w / 2.0, h, -d / 2.0), Vector3(s * w / 2.0, h, d / 2.0), Vector3(s * w / 2.0, h + rise, -d / 2.0)]), Vector3(s, 0, 0), p.wall_color)
	return h + rise + 0.5


## A barn roof: a steep lower slope and a gentle upper one on each side.
static func _barn(b: Baker, p: Dictionary, w: float, d: float, h: float) -> float:
	var o := float(p.overhang)
	var hd := d / 2.0
	var steep := 1.7
	var gentle := 0.5
	var knee_y := h + hd * 0.5 * steep
	var top := knee_y + hd * 0.5 * gentle
	var side := o * 0.6
	var x0 := -w / 2.0 - side
	var x1 := w / 2.0 + side
	var col: Color = p.roof_color
	for s: float in [-1.0, 1.0]:
		var e := Vector3(0, h - o * steep * 0.5, s * (hd + o * 0.5))
		var k := Vector3(0, knee_y, s * hd * 0.5)
		var r := Vector3(0, top, 0)
		b.slab(Vector3(x0, e.y, e.z), Vector3(x1, e.y, e.z), Vector3(x0, k.y, k.z), Vector3(x1, k.y, k.z), 0.25, Vector3.UP, col)
		b.slab(Vector3(x0, k.y, k.z), Vector3(x1, k.y, k.z), Vector3(x0, r.y, 0), Vector3(x1, r.y, 0), 0.25, Vector3.UP, col.lightened(0.05))
		b.poly(PackedVector3Array([Vector3(s * w / 2.0, h, -hd), Vector3(s * w / 2.0, knee_y, -hd * 0.5), Vector3(s * w / 2.0, top, 0),
			Vector3(s * w / 2.0, knee_y, hd * 0.5), Vector3(s * w / 2.0, h, hd)]), Vector3(s, 0, 0), p.wall_color)
		# White trim along the roof's edge, like the concept barn.
		for seg: Array in [[Vector3(s * w / 2.0, h, -hd), Vector3(s * w / 2.0, knee_y, -hd * 0.5)], [Vector3(s * w / 2.0, knee_y, -hd * 0.5), Vector3(s * w / 2.0, top, 0)],
				[Vector3(s * w / 2.0, top, 0), Vector3(s * w / 2.0, knee_y, hd * 0.5)], [Vector3(s * w / 2.0, knee_y, hd * 0.5), Vector3(s * w / 2.0, h, hd)]]:
			_bar(b, seg[0] + Vector3(s * 0.12, 0, 0), seg[1] + Vector3(s * 0.12, 0, 0), 0.3, Color(p.trim_color))
	b.box(Vector3(x1 - x0 + 0.1, 0.3, 0.5), col.darkened(0.3), Vector3(0, top + 0.2, 0))
	return top


## A curved roof like an aircraft hangar, with ribs over it and skylights.
static func _vault(b: Baker, p: Dictionary, w: float, d: float, h: float) -> float:
	var o := float(p.overhang)
	var rise := float(p.pitch) * d / 2.0
	var half := d / 2.0 + o
	var tm := 1.15 # how far round the curve goes at the eaves (radians)
	var td := asin(clampf((d / 2.0) / half * sin(tm), -1.0, 1.0)) # ...and at the wall
	var r2 := rise / (1.0 - cos(td))
	var base := h + rise - r2
	var side := o * 0.5
	var x0 := -w / 2.0 - side
	var x1 := w / 2.0 + side
	var col: Color = p.roof_color
	var segs := 12
	var pts := []
	for k in segs + 1:
		var a := lerpf(-tm, tm, float(k) / segs)
		pts.append(Vector3(0, base + r2 * cos(a), half * sin(a) / sin(tm)))
	var bays := maxi(1, roundi((x1 - x0) / 4.0))
	for k in segs:
		var a: Vector3 = pts[k]
		var c: Vector3 = pts[k + 1]
		b.slab(Vector3(x0, a.y, a.z), Vector3(x1, a.y, a.z), Vector3(x0, c.y, c.z), Vector3(x1, c.y, c.z), 0.3, Vector3.UP, col if k % 2 == 0 else col.darkened(0.05))
		var along := (c - a)
		var n := Vector3(0, along.z, -along.y).normalized()
		if n.y < 0.0:
			n = -n
		var rib_basis := Basis(Vector3.RIGHT, n, Vector3.RIGHT.cross(n))
		var mid := (a + c) * 0.5 + n * 0.36
		for i in bays + 1: # ribs over the curve
			b.box(Vector3(0.3, 0.16, along.length() + 0.05), col.darkened(0.25), Vector3(lerpf(x0, x1, float(i) / bays), mid.y, mid.z), rib_basis)
		if p.get("skylights", false) and absf(k - segs / 2.0 + 0.5) < 1.0:
			for i in bays: # glass strips along the top, every other bay
				if i % 2 == 1:
					b.box(Vector3((x1 - x0) / bays * 0.7, 0.08, along.length() * 0.85), Color(p.window_color).lightened(0.2), Vector3(lerpf(x0, x1, (i + 0.5) / bays), mid.y - 0.04, mid.z), rib_basis)
		if p.solar and (k == segs / 2 - 3 or k == segs / 2 - 2):
			_solar(b, Vector3(x0 + 2.0, a.y, a.z), Vector3(x1 - 2.0, a.y, a.z), Vector3(x0 + 2.0, c.y, c.z), Vector3(x1 - 2.0, c.y, c.z), 0.3)
	for s: float in [-1.0, 1.0]: # the curved wall under each end of the roof
		var fill := PackedVector3Array([Vector3(s * w / 2.0, h, 0)])
		for k in 25:
			var a := lerpf(-td, td, k / 24.0)
			fill.append(Vector3(s * w / 2.0, base + r2 * cos(a), half * sin(a) / sin(tm)))
		b.poly(fill, Vector3(s, 0, 0), p.wall_color)
		var end_bar := Color(p.trim_color)
		for k in 24: # a yellow trim round the curve
			var a0 := lerpf(-td, td, k / 24.0)
			var a1 := lerpf(-td, td, (k + 1) / 24.0)
			_bar(b, Vector3(s * (w / 2.0 + 0.12), base + r2 * cos(a0), half * sin(a0) / sin(tm)), Vector3(s * (w / 2.0 + 0.12), base + r2 * cos(a1), half * sin(a1) / sin(tm)), 0.45, end_bar)
	return h + rise


## Rows of roof tiles: a thin darker line across the slope every 0.7 m.
## The slope runs from the eave a0-a1 up to the ridge r0-r1 (shorter on a hip roof).
static func _tiles(b: Baker, a0: Vector3, a1: Vector3, r0: Vector3, r1: Vector3, thick: float, col: Color) -> void:
	var s := _slope(a0, a1, r0, r1)
	var rows := int(s.length / 0.7)
	for k in range(1, rows + 1):
		var t := float(k) / (rows + 1)
		var width := lerpf((a1 - a0).length(), (r1 - r0).length(), t)
		var at: Vector3 = s.foot + s.up * t + s.n * (thick + 0.02)
		b.box(Vector3(width, 0.06, 0.14), col.darkened(0.18), at, s.basis)


## Solar panels in a grid on a slope (a0-a1 along the bottom, r0-r1 along the top).
static func _solar(b: Baker, a0: Vector3, a1: Vector3, r0: Vector3, r1: Vector3, thick: float) -> void:
	var s := _slope(a0, a1, r0, r1)
	var across := lerpf((a1 - a0).length(), (r1 - r0).length(), 0.75) # stay on a hip roof's trapezoid
	var cols := clampi(int(across * 0.5 / 1.15), 1, 8)
	var rows := clampi(int(s.length * 0.55 / 1.75), 1, 3)
	var centre: Vector3 = s.foot + s.up * 0.45 + s.n * (thick + 0.08)
	var x: Vector3 = s.basis.x
	var up_dir: Vector3 = (s.up as Vector3).normalized()
	for i in cols:
		for j in rows:
			var at := centre + x * (i + 0.5 - cols / 2.0) * 1.15 + up_dir * (j + 0.5 - rows / 2.0) * 1.75
			b.box(Vector3(1.08, 0.06, 1.68), STEEL, at - s.n * 0.03, s.basis, "metal")
			b.box(Vector3(1.0, 0.06, 1.6), SOLAR, at, s.basis)
			b.box(Vector3(0.03, 0.07, 1.6), SOLAR.lightened(0.25), at, s.basis)
			b.box(Vector3(1.0, 0.07, 0.03), SOLAR.lightened(0.25), at, s.basis)


## A roof slope's frame: `foot` = the middle of the eave, `up` = from there to the
## middle of the ridge, `n` = out of the roof, `basis` = x along the eave, y out.
static func _slope(a0: Vector3, a1: Vector3, r0: Vector3, r1: Vector3) -> Dictionary:
	var foot := (a0 + a1) * 0.5
	var up := (r0 + r1) * 0.5 - foot
	var x := (a1 - a0).normalized()
	var n := x.cross(up).normalized()
	if n.y < 0.0:
		n = -n
	return {"foot": foot, "up": up, "length": up.length(), "n": n, "basis": Basis(x, n, x.cross(n))}


## A square bar from `a` to `b`, `t` thick (trims, braces, lattice).
static func _bar(b: Baker, a: Vector3, c: Vector3, t: float, col: Color, finish := "") -> void:
	var along := c - a
	var len := along.length()
	if len < 0.001:
		return
	var z := along / len
	var x := Vector3.UP.cross(z)
	if x.length() < 0.01:
		x = Vector3.RIGHT
	x = x.normalized()
	b.box(Vector3(t, t, len + t * 0.5), col, (a + c) * 0.5, Basis(x, z.cross(x), z), finish)


# --- round buildings ---------------------------------------------------------------------

## A round tower in stripes: a chimney, a silo or a lighthouse.
static func tower(b: Baker, p: Dictionary, below: float) -> Array:
	var r := float(p.radius)
	var h := float(p.height)
	var colors: Array = p.get("colors", ["#f4f1e8"])
	var band := float(p.get("band", h))
	var style: String = p.get("style", "")
	if style == "":
		style = "lighthouse" if p.get("light", false) else ("silo" if colors.size() == 1 else "chimney")
	var taper := float(p.taper)
	var rad := func(y: float) -> float: return r * (1.0 - taper * clampf(y / h, 0.0, 1.0))
	var y := -below
	var stripe := 0
	while y < h - 0.01:
		var y1 := minf(maxf(y + band, 0.0) if y < 0.0 else y + band, h)
		var c := Color(colors[stripe % colors.size()])
		b.lathe(PackedVector2Array([Vector2(0, y), Vector2(rad.call(y), y), Vector2(rad.call(y1), y1), Vector2(0, y1)]), c, Vector3.ZERO, Vector3.UP, 20, "paint")
		if p.rings and y1 < h - 0.01 and y1 > 0.0:
			b.lathe(KitMesh.ring_profile(rad.call(y1) + 0.03, 0.12, 0.2, 0.04, 1), c.darkened(0.2), Vector3(0, y1, 0), Vector3.UP, 20, "paint")
		y = y1
		stripe += 1
	var top_r: float = rad.call(h)
	var last := Color(colors[colors.size() - 1])
	match style:
		"silo":
			var dome := PackedVector2Array()
			for k in 7:
				var a := 0.5 * PI * k / 6.0
				dome.append(Vector2(top_r * 1.04 * cos(a), h + top_r * 0.6 * sin(a)))
			dome.insert(0, Vector2(0, h))
			b.lathe(dome, last.lightened(0.12), Vector3.ZERO, Vector3.UP, 20, "metal")
			for k in 10: # vertical ribs
				var a := TAU * k / 10.0
				b.box(Vector3(0.12, h - 0.2, 0.16), last.darkened(0.12), Vector3(cos(a) * r, h / 2.0, sin(a) * r), Basis(Vector3.UP, -a), "metal")
			_ladder(b, Vector3(0, 0, r + 0.2), h, Vector3.BACK)
		"lighthouse":
			# A door at the bottom, little windows going round and up, then the balcony and lamp room.
			b.box(Vector3(1.4, 2.4, 0.5), Color("#2f78d0"), Vector3(0, 1.2, -r + 0.1))
			for k in 4:
				var a := -PI / 2.0 + k * 1.6
				var wy := h * (0.25 + 0.18 * k)
				var wr: float = rad.call(wy)
				b.box(Vector3(0.7, 1.0, 0.4), Color("#2c3038"), Vector3(cos(a) * wr, wy, sin(a) * wr), Basis(Vector3.UP, -a + PI / 2.0))
				b.box(Vector3(0.9, 1.2, 0.3), Color("#f4f1e8"), Vector3(cos(a) * (wr - 0.06), wy, sin(a) * (wr - 0.06)), Basis(Vector3.UP, -a + PI / 2.0))
			var deck := top_r + 1.0
			b.cyl(deck, 0.35, DARK.lightened(0.15), Vector3(0, h + 0.17, 0), Vector3.UP, 0.08, 24)
			for k in 16: # the railing round the balcony
				var a := TAU * k / 16.0
				b.box(Vector3(0.08, 1.0, 0.08), STEEL, Vector3(cos(a) * (deck - 0.1), h + 0.85, sin(a) * (deck - 0.1)), Basis.IDENTITY, "metal")
			b.lathe(KitMesh.ring_profile(deck - 0.1, 0.1, 0.1, 0.03, 1), STEEL, Vector3(0, h + 1.35, 0), Vector3.UP, 24, "metal")
			b.cyl(top_r * 0.75, 2.6, Color("#fff2b0"), Vector3(0, h + 1.65, 0), Vector3.UP, 0.0, 16, "glow")
			for k in 8:
				var a := TAU * k / 8.0
				b.box(Vector3(0.12, 2.6, 0.12), DARK, Vector3(cos(a), 0, sin(a)) * top_r * 0.77 + Vector3(0, h + 1.65, 0))
			var cap := PackedVector2Array([Vector2(0, 0)])
			for k in 7:
				var a := 0.5 * PI * k / 6.0
				cap.append(Vector2(top_r * 0.95 * cos(a), top_r * 0.8 * sin(a)))
			b.lathe(cap, last, Vector3(0, h + 2.95, 0), Vector3.UP, 20, "paint")
			b.blob(Vector3(0, h + 3.0 + top_r * 0.85, 0), Vector3.ONE * 0.35, last.darkened(0.2), last, 0, 0.0)
		_: # a chimney: a lip round the top, dark inside, and a ladder
			b.lathe(KitMesh.ring_profile(top_r + 0.1, 0.4, 0.5, 0.08, 1), last.darkened(0.15), Vector3(0, h - 0.25, 0), Vector3.UP, 20, "paint")
			b.cyl(top_r * 0.8, 0.1, DARK, Vector3(0, h - 0.1, 0), Vector3.UP, 0.0, 16)
			_ladder(b, Vector3(0, 0, top_r + 0.2), h - 0.4, Vector3.BACK)
	return [{"cyl": [r, h + below], "xf": Transform3D(Basis.IDENTITY, Vector3(0, (h - below) / 2.0, 0))}]


## A ladder up the side of something, `h` tall, standing out from it along `out`.
static func _ladder(b: Baker, at: Vector3, h: float, out: Vector3) -> void:
	var side := Vector3.UP.cross(out).normalized()
	for s: float in [-1.0, 1.0]:
		b.box(Vector3(0.08, h, 0.08), STEEL, at + side * s * 0.3 + Vector3(0, h / 2.0, 0), Basis.IDENTITY, "metal")
	var y := 0.4
	while y < h:
		b.box(Vector3(0.6, 0.05, 0.05), STEEL, at + Vector3(0, y, 0), Basis(Vector3.UP, atan2(out.x, out.z)), "metal")
		y += 0.45


# --- harbour pieces -----------------------------------------------------------------------

## A dockside crane: a lattice tower, a cab, a long arm (jib) over the water
## (to the front, -z) with a hook, and a counterweight on the short arm behind.
static func crane(b: Baker, p: Dictionary, below: float) -> Array:
	var h := float(p.height)
	var jib := float(p.jib)
	var frame := Color(p.colors[0])
	var cab := Color(p.colors[1])
	var s := 2.4 # the tower's width
	var sec := float(p.section)
	b.box(Vector3(4.0, 0.8 + below, 4.0), Color("#a7a399"), Vector3(0, (0.8 - below) / 2.0, 0))
	_lattice(b, Vector3(0, 0.8, 0), Vector3(0, h, 0), s, sec, frame)
	# The cab and turntable on top.
	b.cyl(1.6, 0.5, DARK.lightened(0.2), Vector3(0, h + 0.25, 0), Vector3.UP, 0.1, 20, "metal")
	b.rbox(Vector3(2.4, 2.2, 2.6), cab, Vector3(1.3, h + 1.6, -0.2), 0.12)
	b.box(Vector3(2.0, 1.0, 0.1), Color("#9fd3f0"), Vector3(1.3, h + 1.9, -1.52))
	# The jib: a triangular truss reaching out the front.
	var jy := h + 1.0
	_truss(b, Vector3(0, jy, 1.0), Vector3(0, jy, -jib), 1.4, sec, frame)
	_truss(b, Vector3(0, jy, 1.0), Vector3(0, jy, jib * 0.3), 1.4, sec, frame)
	b.rbox(Vector3(2.6, 2.0, 2.4), Color("#a7a399"), Vector3(0, jy - 0.6, jib * 0.3 - 1.0), 0.1) # counterweight
	# The A-frame on top and its tie rods to both ends.
	var apex := Vector3(0, jy + 5.0, 0)
	for sx: float in [-0.7, 0.7]:
		_bar(b, Vector3(sx, jy + 0.7, 0.8), apex, 0.25, frame)
		_bar(b, Vector3(sx, jy + 0.7, -0.8), apex, 0.25, frame)
	_bar(b, apex, Vector3(0, jy + 1.2, -jib * 0.95), 0.08, STEEL, "metal")
	_bar(b, apex, Vector3(0, jy + 1.2, jib * 0.3), 0.08, STEEL, "metal")
	# The trolley, rope and hook.
	var hz := -jib * 0.7
	b.rbox(Vector3(1.3, 0.5, 1.2), DARK.lightened(0.25), Vector3(0, jy - 0.3, hz), 0.06)
	var hook_y := jy - h * 0.55
	_bar(b, Vector3(0, jy - 0.5, hz), Vector3(0, hook_y + 0.6, hz), 0.06, DARK)
	b.rbox(Vector3(0.9, 0.9, 0.6), Color("#e8762b"), Vector3(0, hook_y + 0.3, hz), 0.12)
	hazard(b, Vector3(-0.45, hook_y, hz - 0.31), Vector3.RIGHT, Vector3.UP, 0.9, 0.9, Vector3.FORWARD)
	return [{"box": Vector3(4.0, h + below, 4.0), "xf": Transform3D(Basis.IDENTITY, Vector3(0, (h - below) / 2.0, 0))}]


## A square lattice tower from `a` up to `c`: four corner posts and cross braces.
static func _lattice(b: Baker, a: Vector3, c: Vector3, s: float, sec: float, col: Color) -> void:
	var hs := s / 2.0
	var corners := [Vector3(-hs, 0, -hs), Vector3(hs, 0, -hs), Vector3(hs, 0, hs), Vector3(-hs, 0, hs)]
	for q: Vector3 in corners:
		_bar(b, a + q, c + q, 0.3, col)
	var n := maxi(1, roundi((c.y - a.y) / sec))
	for i in n:
		var y0 := lerpf(a.y, c.y, float(i) / n)
		var y1 := lerpf(a.y, c.y, float(i + 1) / n)
		for k in 4:
			var q0: Vector3 = corners[k]
			var q1: Vector3 = corners[(k + 1) % 4]
			_bar(b, Vector3(q0.x, y0, q0.z), Vector3(q1.x, y1, q1.z), 0.14, col.darkened(0.1))
			_bar(b, Vector3(q0.x, y1, q0.z), Vector3(q1.x, y1, q1.z), 0.14, col.darkened(0.1))


## A triangular truss from `a` to `c` (two bottom rails, one top rail, zig-zags).
static func _truss(b: Baker, a: Vector3, c: Vector3, s: float, sec: float, col: Color) -> void:
	var along := c - a
	var side := Vector3.UP.cross(along).normalized() * s / 2.0
	var up := Vector3(0, s * 0.9, 0)
	_bar(b, a + side, c + side, 0.2, col)
	_bar(b, a - side, c - side, 0.2, col)
	_bar(b, a + up, c + up, 0.2, col)
	var n := maxi(1, roundi(along.length() / sec))
	for i in n:
		var p0 := a + along * float(i) / n
		var p1 := a + along * float(i + 1) / n
		_bar(b, p0 + side, p1 + up, 0.1, col.darkened(0.1))
		_bar(b, p0 - side, p1 + up, 0.1, col.darkened(0.1))
		_bar(b, p1 + side, p1 - side, 0.1, col.darkened(0.1))


## A stack of shipping containers (6 x 2.6 x 2.44 m), up to three high.
## With "loose": true they aren't baked into the town: each comes back as
## {"loose": true, "box", "xf", "color"} and world/town.gd makes it a prop you
## can push, tow and lift (world/loose_prop.gd).
static func containers(b: Baker, p: Dictionary) -> Array:
	var size := CONTAINER
	var layout := _container_layout(p)
	var cols: int = layout.size()
	var colors: Array = p.colors
	var rng := RandomNumberGenerator.new()
	rng.seed = int(p.seed) + 1
	var out := []
	for c in cols:
		var z := (c + 0.5 - cols / 2.0) * 2.8
		for k in int(layout[c]):
			var at := Vector3(rng.randf_range(-0.2, 0.2), size.y * (k + 0.5), z)
			var col := Color(colors[rng.randi() % colors.size()])
			if p.get("loose", false):
				out.append({"loose": true, "box": size, "xf": Transform3D(Basis.IDENTITY, at), "color": col})
			else:
				_container(b, at, size, col)
				out.append({"box": size, "xf": Transform3D(Basis.IDENTITY, at)})
	return out


## How high each column of the stack is: random, 1 to 3 high, adding up to exactly "count".
static func _container_layout(p: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(p.seed)
	var left := int(p.count)
	var out := []
	while left > 0:
		var high := mini(left, rng.randi_range(1, 3))
		out.append(high)
		left -= high
	return out


static var _container_looks := {}


## One container's look on its own, centred, for a loose one. Baked once per colour.
static func container_look(size: Vector3, col: Color) -> Node3D:
	var key := "%s %s" % [size, col.to_html()]
	if not _container_looks.has(key):
		var b := Baker.new()
		b.auto_metal = false
		_container(b, Vector3.ZERO, size, col)
		_container_looks[key] = b.commit()
	var n := Node3D.new()
	n.name = "Look"
	Baker.instance(n, _container_looks[key])
	return n


static func _container(b: Baker, at: Vector3, size: Vector3, col: Color) -> void:
	b.box(size, col, at)
	var x := -size.x / 2.0 + 0.3
	while x < size.x / 2.0 - 0.2: # ribs down the long sides
		b.box(Vector3(0.14, size.y - 0.3, size.z + 0.06), col.darkened(0.12), at + Vector3(x, 0, 0))
		x += 0.4
	for s: float in [-1.0, 1.0]:
		b.box(Vector3(size.x + 0.04, 0.16, size.z + 0.04), col.darkened(0.25), at + Vector3(0, s * (size.y / 2.0 - 0.08), 0))
		b.box(Vector3(0.16, size.y + 0.04, size.z + 0.04), col.darkened(0.25), at + Vector3(s * (size.x / 2.0 - 0.08), 0, 0))
	for z: float in [-0.35, 0.35]: # door bars on the end
		b.box(Vector3(0.1, size.y - 0.4, 0.08), STEEL, at + Vector3(size.x / 2.0 + 0.04, 0, z), Basis.IDENTITY, "metal")


# --- bridges ------------------------------------------------------------------------------

## A wooden bridge: size = [width, length]; the deck runs front to back (along
## Z), its top at the building's floor (set "ground" in town.json to the height
## of the banks). Plank deck, a kerb and a railing on both sides, stone piers
## every `pier_spacing` metres reaching down `below` to the river bed.
static func bridge(b: Baker, p: Dictionary, below: float) -> Array:
	var w := float(p.size[0])
	var l := float(p.size[1])
	var deck := Color(p.get("deck_color", "#a0723f"))
	var rail := Color(p.get("rail_color", "#d9432f"))
	var pier := Color(p.get("pier_color", "#8e8a82"))
	var t := 0.5 # deck thickness
	b.box(Vector3(w, t, l), deck.darkened(0.35), Vector3(0, -t / 2.0 - 0.05, 0))
	var z := -l / 2.0 + 0.4
	var k := 0
	while z < l / 2.0 - 0.2: # planks across the deck, two shades
		b.box(Vector3(w - 0.6, 0.1, 0.74), deck if k % 2 == 0 else deck.darkened(0.08), Vector3(0, 0.0, z))
		z += 0.8
		k += 1
	for s: float in [-1.0, 1.0]:
		var x := s * (w / 2.0 - 0.2)
		b.box(Vector3(0.4, 0.3, l), deck.darkened(0.3), Vector3(x, 0.1, 0)) # kerb
		var pz := -l / 2.0 + 0.3
		while pz <= l / 2.0: # railing posts
			b.rbox(Vector3(0.18, 1.1, 0.18), rail, Vector3(x, 0.8, pz), 0.04, Basis.IDENTITY, 1)
			pz += 2.0
		b.rbox(Vector3(0.16, 0.16, l), rail, Vector3(x, 1.32, 0), 0.05, Basis.IDENTITY, 1)
		b.rbox(Vector3(0.1, 0.1, l), rail.darkened(0.15), Vector3(x, 0.78, 0), 0.03, Basis.IDENTITY, 1)
	var piers := maxi(1, roundi(l / float(p.get("pier_spacing", 12.0))))
	for i in piers + 1:
		var pz := lerpf(-l / 2.0 + 1.0, l / 2.0 - 1.0, float(i) / piers)
		b.rbox(Vector3(w * 0.7, below, 1.2), pier, Vector3(0, -t - below / 2.0, pz), 0.12)
		b.box(Vector3(w + 0.3, 0.25, 1.4), pier.darkened(0.15), Vector3(0, -t - 0.1, pz)) # cap under the deck
	var out := [{"box": Vector3(w, t, l), "xf": Transform3D(Basis.IDENTITY, Vector3(0, -t / 2.0 + 0.05, 0))}]
	for s: float in [-1.0, 1.0]: # the railings keep you on
		out.append({"box": Vector3(0.4, 1.4, l), "xf": Transform3D(Basis.IDENTITY, Vector3(s * (w / 2.0 - 0.2), 0.7, 0))})
	return out


# --- charging stations (#93) -------------------------------------------------------------

## Where a charging station's pad is, in the station's frame: its middle (on top
## of the pad) and half its width and depth. world/charger.gd charges whatever
## parks inside it. The back `post_room` metres of the footprint hold the post.
static func charger_pad(p: Dictionary) -> Dictionary:
	var w := float(p.size[0])
	var d := float(p.size[1])
	var room := float(p.get("post_room", 2.0))
	return {"center": Vector3(0, float(p.get("pad_top", 0.12)), -room / 2.0), "half": Vector2(w / 2.0, (d - room) / 2.0)}


## A charging station: a dark pad with hazard stripes round it and a lightning
## bolt painted on it, a chunky yellow charging post at the back (a grey socket,
## a coiled orange cable, a bolt sign), and a shelter roof on two legs so you can
## spot it from far away ("shelter": false leaves it off). The glowing strip,
## the sparks and the battery bubble belong to world/charger.gd: they change.
static func charger(b: Baker, p: Dictionary, below: float) -> Array:
	var w := float(p.size[0])
	var d := float(p.size[1])
	var h := float(p.size[2])
	var pad := charger_pad(p)
	var top: float = pad.center.y
	var pz: float = pad.center.z
	var hd: float = pad.half.y
	var post_col := Color(p.get("wall", "#f2b233"))
	var roof_col := Color(p.get("roof", "#2f78d0"))
	var out := []

	# The pad, reaching down to the ground so it never floats on a slope.
	b.rbox(Vector3(w, top + below, hd * 2.0), DARK.lightened(0.12), Vector3(0, (top - below) / 2.0, pz), 0.04, Basis.IDENTITY, 1)
	out.append({"box": Vector3(w, top + below, hd * 2.0), "xf": Transform3D(Basis.IDENTITY, Vector3(0, (top - below) / 2.0, pz))})
	var s := 0.6 # hazard stripes round the edge
	var y := top + 0.005
	var front := pz - hd
	var back := pz + hd
	hazard(b, Vector3(-w / 2.0, y, front), Vector3.RIGHT, Vector3.BACK, w, s, Vector3.UP)
	hazard(b, Vector3(-w / 2.0, y, back - s), Vector3.RIGHT, Vector3.BACK, w, s, Vector3.UP)
	hazard(b, Vector3(-w / 2.0, y, front + s), Vector3.BACK, Vector3.RIGHT, hd * 2.0 - s * 2.0, s, Vector3.UP)
	hazard(b, Vector3(w / 2.0 - s, y, front + s), Vector3.BACK, Vector3.RIGHT, hd * 2.0 - s * 2.0, s, Vector3.UP)
	# A big bolt painted in the middle, pointing at the post.
	b.push_at(Vector3(0, top + 0.02, pz), Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -PI / 2.0)) # flat, facing up
	lightning(b, Vector3.ZERO, minf(w, hd * 2.0) * 0.3, Color(p.get("trim_color", "#f4f1e8")), Vector3.BACK)
	b.pop()

	# The charging post, just behind the pad, facing it.
	var room := float(p.get("post_room", 2.0))
	var post := Vector3(0, 0, back + room / 2.0)
	var ph := 2.6
	b.rbox(Vector3(1.8, 0.3, 1.2), Kit.GREY, post + Vector3(0, 0.1, 0), 0.06, Basis.IDENTITY, 1)
	b.rbox(Vector3(1.4, ph, 0.9), post_col, post + Vector3(0, ph / 2.0 + 0.2, 0), 0.12, Basis.IDENTITY, 2)
	b.rbox(Vector3(1.55, 0.25, 1.05), post_col.darkened(0.25), post + Vector3(0, ph + 0.3, 0), 0.08, Basis.IDENTITY, 1)
	b.box(Vector3(0.9, 0.18, 0.1), Color("#7be36a"), post + Vector3(0, ph + 0.05, -0.46), Basis.IDENTITY, "glow")
	var face := post.z - 0.46 # the post's front, towards the pad
	b.push_at(Vector3(0, ph - 0.35, face), Basis(Vector3.UP, PI)) # the sign faces the pad (-z)
	emblem(b, "bolt", 0.42, Color("#f4f1e8"))
	b.pop()
	var sock := Vector3(0, 1.25, face)
	b.hardpoint(sock, Vector3.FORWARD, 0.5)
	b.cyl(0.13, 0.25, DARK, sock + Vector3(0, 0, -0.1), Vector3.BACK, 0.03, 12)
	# The cable: out of the socket, down, and coiled up on a hook on the post's side.
	var orange := Kit.ORANGE
	var hook := Vector3(-0.78, 1.55, post.z - 0.1)
	b.box(Vector3(0.18, 0.12, 0.12), Kit.GREY, hook + Vector3(0.06, 0.32, 0), Basis.IDENTITY, "metal")
	var loops := 4
	var r := 0.34
	var seg := 10
	var prev := Vector3.ZERO
	for k in loops * seg + 1:
		var a := TAU * k / seg
		var q := hook + Vector3(-0.05 - 0.07 * k / seg, -cos(a) * r, sin(a) * r)
		if k > 0:
			_bar(b, prev, q, 0.08, orange)
		prev = q
	var c0 := sock + Vector3(0, 0, -0.22)
	var c1 := Vector3(-0.5, 0.55, face - 0.25)
	var c2 := hook + Vector3(-0.1, -r, 0)
	_bar(b, c0, c1, 0.09, orange)
	_bar(b, c1, c2, 0.09, orange)
	out.append({"box": Vector3(1.6, ph + 0.4, 1.0), "xf": Transform3D(Basis.IDENTITY, post + Vector3(0, (ph + 0.4) / 2.0, 0))})

	# The shelter: two legs behind the pad, a roof reaching out over it, and a
	# big bolt sign on its front edge (what you see from down the road).
	if p.get("shelter", true):
		var leg_x := w / 2.0 - 0.35
		var leg_z := back + room - 0.35
		var roof_y := h
		var roof_front := front + hd * 0.5
		for sx: float in [-1.0, 1.0]:
			var foot := Vector3(sx * leg_x, 0, leg_z)
			b.cyl(0.42, 0.3, Kit.GREY, foot + Vector3(0, 0.1, 0), Vector3.UP, 0.05, 12)
			b.cyl(0.22, roof_y + below, post_col, foot + Vector3(0, (roof_y - below) / 2.0, 0), Vector3.UP, 0.04, 12)
			b.hardpoint(foot + Vector3(0, roof_y - 0.55, -0.23), Vector3.FORWARD, 0.36)
			_bar(b, foot + Vector3(0, roof_y - 1.6, 0), Vector3(sx * leg_x, roof_y - 0.2, leg_z - 2.4), 0.16, Kit.GREY)
			out.append({"cyl": [0.22, roof_y + below], "xf": Transform3D(Basis.IDENTITY, foot + Vector3(0, (roof_y - below) / 2.0, 0))})
		var rd := leg_z + 0.5 - roof_front
		var rc := Vector3(0, roof_y + 0.18, (leg_z + 0.5 + roof_front) / 2.0)
		b.rbox(Vector3(w + 0.6, 0.36, rd), roof_col, rc, 0.1, Basis.IDENTITY, 1)
		b.box(Vector3(w + 0.7, 0.14, 0.3), Color(p.get("trim_color", "#f4f1e8")), Vector3(0, roof_y + 0.08, roof_front + 0.1))
		b.rbox(Vector3(0.5, 0.2, rd - 0.6), post_col, rc + Vector3(-w * 0.25, -0.28, 0), 0.05, Basis.IDENTITY, 1)
		b.rbox(Vector3(0.5, 0.2, rd - 0.6), post_col, rc + Vector3(w * 0.25, -0.28, 0), 0.05, Basis.IDENTITY, 1)
		out.append({"box": Vector3(w + 0.6, 0.36, rd), "xf": Transform3D(Basis.IDENTITY, rc)})
		var sign_at := Vector3(0, roof_y + 1.35, roof_front + 0.4)
		b.rbox(Vector3(0.3, 0.9, 0.2), Kit.GREY, sign_at + Vector3(0, -0.85, 0.1), 0.04, Basis.IDENTITY, 1)
		b.push_at(sign_at, Basis(Vector3.UP, PI))
		emblem(b, "bolt", 1.0, Color("#f4f1e8"))
		b.pop()
		b.push_at(sign_at + Vector3(0, 0, 0.2), Basis.IDENTITY) # the same on the back
		emblem(b, "bolt", 1.0, Color("#f4f1e8"))
		b.pop()
	return out
