extends RefCounted
## The Baker: a shape toolbox that bakes many small shapes into a few meshes.
##
## Everything in Bodgeworks that is built from code (parts, buildings, trees)
## uses it, so they all share one look and one set of tools:
##   box, rbox (rounded box), cyl (cylinder), cone, lathe, blob (a bumpy ball for
##   tree crowns and rocks), slab (a thick sloping board, for roofs), tri/quad,
##   and the Bodgeworks details: bolt, socket, hardpoint.
##
## Shapes don't become nodes. Their triangles are added to one list per "finish"
## (paint, metal, glass, glow), and build() turns each list into ONE mesh with
## vertex colours. So a whole town is four draw calls, not thousands.
##
## Where shapes go: every shape is placed in the Baker's current frame `xf`.
## push(t) moves into a sub-frame (a wall, a window, a roof), pop() comes back.
## So a window doesn't need to know which wall or which building it's on.
##
## No class_name (see CLAUDE.md): use `const Baker := preload("res://kit/baker.gd")`.

const FINISHES := ["paint", "metal", "glass", "glow"]

## Where shapes are placed: the frame they're drawn in. See push()/pop().
var xf := Transform3D.IDENTITY
## Light-grey and mid-grey colours become shiny "metal" unless a shape says
## otherwise. Buildings turn this off (a grey roof is paint, not metal).
var auto_metal := true
## How many triangles have been added (for budgets and tests).
var triangles := 0
## Cut the bake into square tiles this many metres wide (0 = one mesh per finish,
## for parts and props). The town uses tiles: one mesh covering the whole island
## can never be skipped, so the GPU drew ALL of it every frame, and again for
## every shadow layer. With tiles it only draws the ones the camera (or the
## sun's shadow) can see. A shape goes in the tile where its middle is.
var tile_size := 0.0

var _stack: Array[Transform3D] = []
var _verts := {} # finish -> PackedVector3Array
var _norms := {} # finish -> PackedVector3Array
var _cols := {} # finish -> PackedColorArray

static var _cache := {} # key -> [PackedVector3Array verts, PackedVector3Array normals]
static var _materials := {}


func _init() -> void:
	for f in FINISHES:
		_verts[f] = PackedVector3Array()
		_norms[f] = PackedVector3Array()
		_cols[f] = PackedColorArray()


# --- frames ----------------------------------------------------------------------

## Step into a sub-frame: shapes after this are placed relative to `t`.
func push(t: Transform3D) -> void:
	_stack.append(xf)
	xf = xf * t


## Step back out of the last push().
func pop() -> void:
	xf = _stack.pop_back()


## A frame at `pos`, turned by `basis` (a shortcut for push(Transform3D(...))).
func push_at(pos: Vector3, basis := Basis.IDENTITY) -> void:
	push(Transform3D(basis, pos))


# --- raw triangles ------------------------------------------------------------------

## One flat triangle facing `out` (the corner order doesn't matter).
func tri(a: Vector3, b: Vector3, c: Vector3, out: Vector3, color: Color, finish := "") -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	# Godot draws a triangle's front when its corners go clockwise seen from the front.
	if n.dot(out) > 0.0:
		var t := b
		b = c
		c = t
		n = -n
	var normal := -n.normalized()
	_put(_finish(color, finish), [a, b, c], [normal, normal, normal], color)


## Two flat triangles for four corners in order round the edge.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, color: Color, finish := "") -> void:
	tri(a, b, c, out, color, finish)
	tri(a, c, d, out, color, finish)


## A flat polygon (corners in order round the edge, roughly flat), as a fan.
func poly(points: PackedVector3Array, out: Vector3, color: Color, finish := "") -> void:
	for i in range(1, points.size() - 1):
		tri(points[0], points[i], points[i + 1], out, color, finish)


# --- shapes --------------------------------------------------------------------------

## A sharp-edged box centred on `pos`. Use it for big flat things (walls) and
## small details where rounding wouldn't show.
func box(size: Vector3, color: Color, pos := Vector3.ZERO, basis := Basis.IDENTITY, finish := "") -> void:
	add_cached("box", _unit_box, Transform3D(basis.scaled_local(size), pos), color, finish)


## A box with soft rounded edges: the toy look. `steps` = how smooth the edges are.
func rbox(size: Vector3, color: Color, pos := Vector3.ZERO, radius := 0.06, basis := Basis.IDENTITY, steps := 2, finish := "") -> void:
	var key := "rbox %s %.3f %d" % [size, radius, steps]
	add_cached(key, func() -> ArrayMesh: return KitMesh.rounded_box(size, radius, steps), Transform3D(basis, pos), color, finish)


## A cylinder centred on `pos`, lying along `axis`, with rims rounded by `bevel`.
func cyl(radius: float, height: float, color: Color, pos := Vector3.ZERO, axis := Vector3.UP, bevel := 0.0, segments := 16, finish := "") -> void:
	var key := "cyl %.3f %.3f %.3f %d" % [radius, height, bevel, segments]
	var profile := KitMesh.cylinder_profile(radius, height, bevel, 2 if bevel > 0.0 else 1)
	add_cached(key, func() -> ArrayMesh: return KitMesh.lathe(profile, segments), Transform3D(Kit.align_y(axis), pos), color, finish)


## A shape spun round `axis` (see KitMesh.lathe: profile points are (radius, height)).
func lathe(profile: PackedVector2Array, color: Color, pos := Vector3.ZERO, axis := Vector3.UP, segments := 16, finish := "") -> void:
	var key := "lathe %s %d" % [profile, segments]
	add_cached(key, func() -> ArrayMesh: return KitMesh.lathe(profile, segments), Transform3D(Kit.align_y(axis), pos), color, finish)


## A cone standing on `base` (its middle), `height` tall, faceted. `tip_color`
## shades it from the bottom colour to the tip (a tree that's lighter on top).
func cone(base: Vector3, radius: float, height: float, color: Color, tip_color := Color(0, 0, 0, 0), segments := 8, droop := 0.0) -> void:
	var tip := base + Vector3(0, height, 0)
	var top := color if tip_color.a == 0.0 else tip_color
	for k in segments:
		var a0 := TAU * k / segments
		var a1 := TAU * (k + 1) / segments
		# A drooping skirt: the rim sits a bit lower between the corners' middles.
		var p0 := base + Vector3(cos(a0) * radius, 0, sin(a0) * radius)
		var p1 := base + Vector3(cos(a1) * radius, 0, sin(a1) * radius)
		var mid := base + Vector3(cos((a0 + a1) * 0.5) * radius * 1.04, -droop, sin((a0 + a1) * 0.5) * radius * 1.04)
		var out := ((p0 + p1) * 0.5 - base).normalized() + Vector3.UP * (radius / height)
		tri_shaded(p0, mid, tip, out, color, top)
		tri_shaded(mid, p1, tip, out, color, top)
		tri(p0, p1, base, Vector3.DOWN, color.darkened(0.3))


## A triangle whose colour fades from `low` (its lowest corner) to `high` (its tip).
func tri_shaded(a: Vector3, b: Vector3, c: Vector3, out: Vector3, low: Color, high: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	if n.dot(out) > 0.0:
		var t := b
		b = c
		c = t
		n = -n
	var normal := -n.normalized()
	var y0 := minf(a.y, minf(b.y, c.y))
	var y1 := maxf(a.y, maxf(b.y, c.y))
	var cols := []
	for p: Vector3 in [a, b, c]:
		cols.append(low.lerp(high, (p.y - y0) / maxf(y1 - y0, 0.001)))
	_put_colors("paint", [a, b, c], [normal, normal, normal], cols)


## A bumpy ball: tree crowns, bushes, rocks. `size` is its radius on each axis,
## `bump` how lumpy it is (0 = smooth), and `seed` picks the lumps, so two
## crowns with different seeds never look the same. Colour fades from `low`
## (underneath) to `high` (on top), like light from the sky.
func blob(centre: Vector3, size: Vector3, low: Color, high: Color, seed := 0, bump := 0.18, detail := 1, flat := false) -> void:
	var key := "ico %d" % detail
	if not _cache.has(key):
		_cache[key] = _icosphere(detail)
	var src: Array = _cache[key]
	var verts: PackedVector3Array = src[0]
	var out_v: Array = []
	var out_n: Array = []
	var out_c: Array = []
	for i in verts.size():
		var d: Vector3 = verts[i]
		var lump := 1.0 + bump * _noise(d, seed)
		var p := xf * (centre + d * size * lump)
		out_v.append(p)
		out_n.append((xf.basis * (d / size)).normalized())
		out_c.append(low.lerp(high, clampf(d.y * 0.5 + 0.5, 0.0, 1.0)))
	if flat: # faceted: one normal per triangle (rocks)
		for i in range(0, out_v.size(), 3):
			var n: Vector3 = (out_v[i + 2] - out_v[i]).cross(out_v[i + 1] - out_v[i]).normalized()
			out_n[i] = n
			out_n[i + 1] = n
			out_n[i + 2] = n
	_put_colors_world("paint", out_v, out_n, out_c)


## A thick board between two edge lines: `a0`-`a1` is one long edge, `b0`-`b1`
## the other, `thick` is how thick it is (pushed along `up`). Roofs are made of these.
func slab(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3, thick: float, up: Vector3, color: Color, under := Color(0, 0, 0, 0)) -> void:
	var n := (a1 - a0).cross(b0 - a0).normalized()
	if n.dot(up) < 0.0:
		n = -n
	var t := n * thick
	var below := color.darkened(0.35) if under.a == 0.0 else under
	quad(a0 + t, a1 + t, b1 + t, b0 + t, n, color) # top
	quad(a0, a1, b1, b0, -n, below) # underside
	var edge := color.darkened(0.12)
	for e: Array in [[a0, a1], [a1, b1], [b1, b0], [b0, a0]]:
		var mid: Vector3 = (a0 + a1 + b0 + b1) * 0.25
		var side: Vector3 = (e[0] + e[1]) * 0.5 - mid
		quad(e[0], e[1], e[1] + t, e[0] + t, side, edge)


# --- Bodgeworks details --------------------------------------------------------------

## A six-sided steel bolt head on a surface at `pos`, facing `normal`.
func bolt(pos: Vector3, normal: Vector3, size := 0.035) -> void:
	cyl(size, size * 1.2, Kit.STEEL, pos, normal, size * 0.25, 6, "metal")


## A round socket: a steel rim round a dark hole.
func socket(pos: Vector3, normal: Vector3, r := 0.09) -> void:
	lathe(KitMesh.ring_profile(r + 0.017, 0.035, 0.03, 0.01, 1), Kit.STEEL, pos, normal, 12, "metal")
	cyl(r, 0.012, Kit.DARK, pos + normal * 0.004, normal, 0.0, 12, "paint")


## The standard hardpoint: a grey square plate, a socket and four corner bolts.
func hardpoint(pos: Vector3, normal: Vector3, size := 0.42) -> void:
	var b := Kit.align_y(normal)
	rbox(Vector3(size, 0.05, size), Kit.GREY, pos + normal * 0.02, 0.02, b, 1)
	socket(pos + normal * 0.045, normal, size * 0.2)
	for c: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		bolt(pos + normal * 0.045 + b.x * c.x * size * 0.34 + b.z * c.y * size * 0.34, normal, 0.022)


# --- cached meshes ----------------------------------------------------------------------

## Adds a mesh made by `make` (only called the first time this `key` is seen),
## placed by `t` in the current frame, in one colour.
func add_cached(key: String, make: Callable, t: Transform3D, color: Color, finish := "") -> void:
	if not _cache.has(key):
		_cache[key] = _arrays(make.call())
	var src: Array = _cache[key]
	var full := xf * t
	var nb := full.basis.inverse().transposed()
	var verts: PackedVector3Array = src[0]
	var norms: PackedVector3Array = src[1]
	var f := _bucket(_finish(color, finish), full.origin)
	var v: PackedVector3Array = _verts[f]
	var n: PackedVector3Array = _norms[f]
	var c: PackedColorArray = _cols[f]
	for i in verts.size():
		v.append(full * verts[i])
		n.append((nb * norms[i]).normalized())
		c.append(color)
	triangles += verts.size() / 3


## Adds any mesh (made once by the caller), in one colour.
func add_mesh(mesh: ArrayMesh, color: Color, t := Transform3D.IDENTITY, finish := "") -> void:
	add_cached("mesh %d" % mesh.get_instance_id(), func() -> ArrayMesh: return mesh, t, color, finish)


# --- finishing -------------------------------------------------------------------------

## Turns everything added so far into meshes: {finish: ArrayMesh}, skipping empty ones.
func commit() -> Dictionary:
	var out := {}
	for f: String in _verts:
		var v: PackedVector3Array = _verts[f]
		if v.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = _norms[f]
		arrays[Mesh.ARRAY_COLOR] = _cols[f]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		# The material lives on the mesh, not as an override, so the garage can
		# paint a part red (remove mode) and clear it again.
		mesh.surface_set_material(0, material(finish_of(f)))
		out[f] = mesh
	return out


## Adds the baked meshes to `parent` as MeshInstance3D nodes (one per finish,
## or per finish and tile). `hide_beyond` > 0: each mesh disappears when the
## camera is further than that many metres away (for little things like bushes).
static func instance(parent: Node3D, meshes: Dictionary, shadows := true, hide_beyond := 0.0) -> void:
	for f: String in meshes:
		var mi := MeshInstance3D.new()
		mi.name = f.capitalize().replace("@", "_").replace(",", "_")
		mi.mesh = meshes[f]
		if finish_of(f) == "glow" or not shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if hide_beyond > 0.0:
			mi.visibility_range_end = hide_beyond
			mi.visibility_range_end_margin = hide_beyond * 0.1
		parent.add_child(mi)


## commit() and instance() in one go.
func build(parent: Node3D, shadows := true, hide_beyond := 0.0) -> void:
	instance(parent, commit(), shadows, hide_beyond)


## The finish of a commit() key ("paint", or "paint@3,-2" for a tile).
static func finish_of(key: String) -> String:
	return key.get_slice("@", 0)


## The shared material for each finish. Colours come from the vertices, so every
## part and building shares these four materials.
static func material(finish: String) -> Material:
	if not _materials.has(finish):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		match finish:
			"paint": # slightly shiny painted plastic and wood
				m.roughness = 0.62
			"metal": # greys: a bit shinier
				m.roughness = 0.42
				m.metallic = 0.35
			"glass":
				m.roughness = 0.08
				m.metallic_specular = 0.9
				m.albedo_color = Color(1, 1, 1, 0.45)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
			"glow": # lamps: no shadow side
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[finish] = m
	return _materials[finish]


# --- helpers ----------------------------------------------------------------------------

func _finish(color: Color, finish: String) -> String:
	if finish != "":
		return finish
	if auto_metal and color.s < 0.15 and color.v > 0.3 and color.v < 0.8:
		return "metal"
	return "paint"


## Which list a shape goes in: its finish, plus its tile when tile_size is set.
## `at` is the shape's middle (or first corner) in the Baker's world.
func _bucket(f: String, at: Vector3) -> String:
	if tile_size <= 0.0:
		return f
	var key := "%s@%d,%d" % [f, floori(at.x / tile_size), floori(at.z / tile_size)]
	if not _verts.has(key):
		_verts[key] = PackedVector3Array()
		_norms[key] = PackedVector3Array()
		_cols[key] = PackedColorArray()
	return key


func _put(f: String, verts: Array, norms: Array, color: Color) -> void:
	f = _bucket(f, xf * (verts[0] as Vector3))
	for i in verts.size():
		_verts[f].append(xf * (verts[i] as Vector3))
		_norms[f].append((xf.basis * (norms[i] as Vector3)).normalized())
		_cols[f].append(color)
	triangles += verts.size() / 3


func _put_colors(f: String, verts: Array, norms: Array, cols: Array) -> void:
	if verts.is_empty():
		return
	f = _bucket(f, xf * (verts[0] as Vector3))
	for i in verts.size():
		_verts[f].append(xf * (verts[i] as Vector3))
		_norms[f].append((xf.basis * (norms[i] as Vector3)).normalized())
		_cols[f].append(cols[i])
	triangles += verts.size() / 3


func _put_colors_world(f: String, verts: Array, norms: Array, cols: Array) -> void:
	if verts.is_empty():
		return
	f = _bucket(f, verts[0])
	for i in verts.size():
		_verts[f].append(verts[i])
		_norms[f].append(norms[i])
		_cols[f].append(cols[i])
	triangles += verts.size() / 3


## Reads a mesh's triangles as plain lists (no index buffer).
static func _arrays(mesh: Mesh) -> Array:
	var arr := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx = arr[Mesh.ARRAY_INDEX]
	if idx is PackedInt32Array and not (idx as PackedInt32Array).is_empty():
		var v2 := PackedVector3Array()
		var n2 := PackedVector3Array()
		for i: int in idx:
			v2.append(v[i])
			n2.append(n[i])
		return [v2, n2]
	return [v, n]


static func _unit_box() -> ArrayMesh:
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
	return am


## An icosahedron split `detail` times, as a flat list of triangle corners on the unit ball.
static func _icosphere(detail: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var p := [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var faces := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4],
		[11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var tris := []
	for f: Array in faces:
		tris.append([(p[f[0]] as Vector3).normalized(), (p[f[1]] as Vector3).normalized(), (p[f[2]] as Vector3).normalized()])
	for _d in detail:
		var next := []
		for tr: Array in tris:
			var a: Vector3 = tr[0]
			var b: Vector3 = tr[1]
			var c: Vector3 = tr[2]
			var ab := ((a + b) * 0.5).normalized()
			var bc := ((b + c) * 0.5).normalized()
			var ca := ((c + a) * 0.5).normalized()
			next.append_array([[a, ab, ca], [b, bc, ab], [c, ca, bc], [ab, bc, ca]])
		tris = next
	var v := PackedVector3Array()
	for tr: Array in tris:
		# Clockwise seen from outside (Godot's front face).
		v.append(tr[0])
		v.append(tr[2])
		v.append(tr[1])
	return [v, v]


## Smooth bumps on the unit ball: the same direction and seed always give the same
## bump, so neighbouring triangles share their corners and the ball has no cracks.
static func _noise(d: Vector3, seed: int) -> float:
	var s := float(seed % 997) * 1.37
	return (sin(d.x * 3.1 + s) * sin(d.y * 2.7 + s * 0.7) * sin(d.z * 3.3 + s * 1.3)
		+ 0.5 * sin(d.x * 6.3 - s) * sin(d.z * 5.9 + s * 0.4)) * 0.8
