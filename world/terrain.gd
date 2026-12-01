extends Node3D
## The island's ground, built from a greyscale picture (a heightmap): each pixel
## is a spot on the ground, dark = low and light = high. The numbers (picture,
## metres per pixel, height range, colours, water) are in data/island.json.
##
## Builds, when the scene starts:
##   - the collision: one HeightMapShape3D on physics layer 1 "world" (wheel rays only see that layer)
##   - the look: the same heights as a mesh, in square chunks (so the camera skips
##     the ones behind it), coloured by height, with steep slopes drawn as rock
##   - the water: a Water node per rectangle in the JSON (the sea, the river steps, the pond)
##   - invisible walls round the edge, so boats can't sail off the world
##   - and it puts the markers listed in `on_ground` (like Spawn) just above the ground,
##     so they're still right after someone repaints the picture.
##
## No class_name (see CLAUDE.md): reach it with preload("res://world/terrain.gd").

const WATER_SCRIPT := preload("res://world/water.gd")
const LAYER_WORLD := 1
const CHUNK := 64 # squares per mesh chunk, each way
## Far-away chunks are drawn with fewer triangles: every 2nd, 4th, 8th, 16th point.
## Godot picks the coarsest one whose mistake (how far its ground is from the real
## heights) would look smaller than a pixel from where the camera is.
const LOD_STEPS := [2, 4, 8, 16]
## Each chunk hangs a short wall ("skirt") this many metres down round its edge,
## so you can't see slits of sky where a fine chunk meets a coarse one.
const SKIRT := 3.0
const WALL_HEIGHT := 60.0 # the edge walls reach this high above the sea
const OUTER_SEA := 8000.0 # metres: the sea floor (and the sea in island.json) goes out this far, to the horizon

@export_file("*.json") var settings_path := "res://data/island.json"
## Markers (like Spawn) to put on the ground, this many metres up: see `drop_height`.
@export var on_ground: Array[NodePath] = []
@export var drop_height := 1.5

## Pixels along each side of the picture, and the ground's heights (metres), row by row.
var size := 0
var heights := PackedFloat32Array()
var metres_per_pixel := 1.0
var settings := {}


func _ready() -> void:
	settings = PartCatalog.load_json(settings_path)
	if settings.is_empty():
		return
	var started := Time.get_ticks_msec()
	_load_heights()
	if heights.is_empty():
		return # no picture, no island (the error says why)
	_add_collision()
	_add_mesh()
	_add_waters()
	_add_edge_walls()
	_add_outer_sea_floor()
	for path in on_ground:
		var marker := get_node_or_null(path) as Node3D
		if marker:
			var p := marker.global_position
			marker.global_position.y = maxf(height_at(p.x, p.z), 0.0) + drop_height
	print("island: %d x %d heights, %.0f m across, built in %d ms" % [size, size, width(), Time.get_ticks_msec() - started])


## How wide the island's square is, in metres.
func width() -> float:
	return (size - 1) * metres_per_pixel


## The ground's height (metres) at x, z (in this node's space), between pixels too.
func height_at(x: float, z: float) -> float:
	var half := width() / 2.0
	var fx := clampf((x + half) / metres_per_pixel, 0.0, size - 1.001)
	var fz := clampf((z + half) / metres_per_pixel, 0.0, size - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var a := lerpf(heights[iz * size + ix], heights[iz * size + ix + 1], tx)
	var b := lerpf(heights[(iz + 1) * size + ix], heights[(iz + 1) * size + ix + 1], tx)
	return lerpf(a, b, tz)


func _load_heights() -> void:
	metres_per_pixel = float(settings.get("metres_per_pixel", 2.5))
	var low := float(settings.get("lowest", -30.0))
	var high := float(settings.get("highest", 90.0))
	var img := _heightmap_image(settings.heightmap)
	if img == null:
		push_error("Island: can't read the heightmap %s, so there's no ground." % settings.heightmap)
		return
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_L8) # a colour picture works too: only its brightness counts
	# HeightMapShape3D (with Jolt) wants a square, so a picture that isn't gets cropped.
	size = mini(img.get_width(), img.get_height())
	var grey := img.get_data()
	var w := img.get_width()
	heights.resize(size * size)
	for z in size:
		for x in size:
			heights[z * size + x] = low + grey[z * w + x] / 255.0 * (high - low)
	for i in int(settings.get("smoothing", 2)):
		_smooth()


## Reads the heightmap picture. Straight from the PNG file first: load() only works
## once Godot has imported the picture (the copy in .godot/imported, not in git), and
## running the game without the editor doesn't import new or repainted pictures.
## Without this a fresh checkout had no ground and dropped you in the sea. The
## imported texture is the fallback for exported games, which have no PNG files.
func _heightmap_image(path: String) -> Image:
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK:
			return img
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex:
			return tex.get_image()
	return null


## Blurs the heights a little (each spot becomes 1/4 left + 1/2 itself + 1/4 right,
## then the same up and down). It smooths out the steps from only having 256 greys.
func _smooth() -> void:
	var out := PackedFloat32Array()
	out.resize(heights.size())
	var last := size - 1
	for z in size:
		var row := z * size
		for x in size:
			out[row + x] = 0.25 * heights[row + maxi(x - 1, 0)] + 0.5 * heights[row + x] + 0.25 * heights[row + mini(x + 1, last)]
	for z in size:
		var up := maxi(z - 1, 0) * size
		var row := z * size
		var down := mini(z + 1, last) * size
		for x in size:
			heights[row + x] = 0.25 * out[up + x] + 0.5 * out[row + x] + 0.25 * out[down + x]


func _add_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	add_child(body)
	var shape := HeightMapShape3D.new()
	shape.map_width = size
	shape.map_depth = size
	# The shape's points are 1 unit apart, so it's scaled up by metres_per_pixel,
	# and the heights are scaled down by the same amount to come out right.
	var scaled := heights.duplicate()
	for i in scaled.size():
		scaled[i] /= metres_per_pixel
	shape.map_data = scaled
	var col := CollisionShape3D.new()
	col.shape = shape
	col.scale = Vector3.ONE * metres_per_pixel
	body.add_child(col)


func _add_mesh() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true # the colours in the JSON are ordinary (sRGB) colours, like a paint program's
	mat.roughness = 1.0
	# A faint grey checker over the colours (8 m squares), so you can see how fast you're going.
	mat.albedo_texture = _checker()
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE / 16.0
	var colors := _vertex_colors()
	var normals := _normals()
	var half := width() / 2.0
	var cells := size - 1
	for cz in range(0, cells, CHUNK):
		for cx in range(0, cells, CHUNK):
			var nx := mini(CHUNK, cells - cx) + 1 # points across this chunk
			var nz := mini(CHUNK, cells - cz) + 1
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var cols := PackedColorArray()
			for z in range(cz, cz + nz):
				for x in range(cx, cx + nx):
					var i := z * size + x
					verts.append(Vector3(x * metres_per_pixel - half, heights[i], z * metres_per_pixel - half))
					norms.append(normals[i])
					cols.append(colors[i])
			# The skirt: a copy of every edge point, SKIRT metres lower.
			var edges := _chunk_edges(nx, nz)
			var skirt := {} # grid point -> its lowered copy
			for edge: PackedInt32Array in edges:
				for a in edge:
					if not skirt.has(a):
						skirt[a] = verts.size()
						verts.append(verts[a] - Vector3(0, SKIRT, 0))
						norms.append(norms[a])
						cols.append(cols[a])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = norms
			arrays[Mesh.ARRAY_COLOR] = cols
			arrays[Mesh.ARRAY_INDEX] = _chunk_indices(verts, nx, nz, 1, edges, skirt)
			var lods := {}
			var last_error := 0.0
			for step: int in LOD_STEPS:
				if step >= nx - 1 or step >= nz - 1:
					break
				# Never smaller than the finer level's, so the levels stay in order.
				last_error = maxf(_lod_error(verts, nx, nz, step), last_error + 0.01)
				lods[last_error] = _chunk_indices(verts, nx, nz, step, edges, skirt)
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
			var inst := MeshInstance3D.new()
			inst.name = "Chunk_%d_%d" % [cx / CHUNK, cz / CHUNK]
			inst.mesh = mesh
			inst.material_override = mat
			# The ground catches shadows but doesn't throw them. Its gentle hills
			# hardly shade anything, and drawing ~130k ground triangles into every
			# shadow layer was most of the island's shadow cost on small graphics cards.
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(inst)


## Which points of a chunk's grid are kept at a detail level: every `step`-th,
## and always the last one, so neighbouring chunks share their edge points.
static func _lod_points(n: int, step: int) -> PackedInt32Array:
	var out := PackedInt32Array(range(0, n - 1, step))
	out.append(n - 1)
	return out


## A chunk's four edges, as lists of grid points in order (for the skirt).
static func _chunk_edges(nx: int, nz: int) -> Array[PackedInt32Array]:
	var north := PackedInt32Array()
	var south := PackedInt32Array()
	for x in nx:
		north.append(x)
		south.append((nz - 1) * nx + x)
	var west := PackedInt32Array()
	var east := PackedInt32Array()
	for z in nz:
		west.append(z * nx)
		east.append(z * nx + nx - 1)
	return [north, south, west, east]


## The triangles of one detail level: the ground with every `step`-th point,
## plus the skirt hanging off the points that level keeps on each edge.
static func _chunk_indices(verts: PackedVector3Array, nx: int, nz: int, step: int, edges: Array[PackedInt32Array], skirt: Dictionary) -> PackedInt32Array:
	var xs := _lod_points(nx, step)
	var zs := _lod_points(nz, step)
	var idx := PackedInt32Array()
	for j in zs.size() - 1:
		for i in xs.size() - 1:
			var a := zs[j] * nx + xs[i]
			var b := zs[j] * nx + xs[i + 1]
			var c := zs[j + 1] * nx + xs[i]
			var d := zs[j + 1] * nx + xs[i + 1]
			# Two triangles per square, wound so their fronts face up.
			idx.append_array([a, b, c, b, d, c])
	var middle := (verts[0] + verts[nz * nx - 1]) * 0.5
	for e in edges.size():
		var edge: PackedInt32Array = edges[e]
		var keep := _lod_points(edge.size(), step)
		for k in keep.size() - 1:
			var a := edge[keep[k]]
			var b := edge[keep[k + 1]]
			var out := (verts[a] + verts[b]) * 0.5 - middle
			out.y = 0.0
			_tri_facing(idx, verts, a, b, skirt[b], out)
			_tri_facing(idx, verts, a, skirt[b], skirt[a], out)
	return idx


## Adds triangle a-b-c to `idx`, wound so its front faces `out` (Godot draws the
## side where the corners go clockwise).
static func _tri_facing(idx: PackedInt32Array, verts: PackedVector3Array, a: int, b: int, c: int, out: Vector3) -> void:
	if (verts[b] - verts[a]).cross(verts[c] - verts[a]).dot(out) > 0.0:
		idx.append_array([a, c, b])
	else:
		idx.append_array([a, b, c])


## How far (metres, up or down) a detail level's ground is from the real heights,
## at worst, in this chunk. The coarse squares are taken as flat between their
## corners (close enough to its two triangles for this).
static func _lod_error(verts: PackedVector3Array, nx: int, nz: int, step: int) -> float:
	var xs := _lod_points(nx, step)
	var zs := _lod_points(nz, step)
	var worst := 0.0
	for j in zs.size() - 1:
		for i in xs.size() - 1:
			var h00 := verts[zs[j] * nx + xs[i]].y
			var h10 := verts[zs[j] * nx + xs[i + 1]].y
			var h01 := verts[zs[j + 1] * nx + xs[i]].y
			var h11 := verts[zs[j + 1] * nx + xs[i + 1]].y
			var w := float(xs[i + 1] - xs[i])
			var d := float(zs[j + 1] - zs[j])
			for z in range(zs[j], zs[j + 1] + 1):
				var v := (z - zs[j]) / d
				var row := z * nx
				for x in range(xs[i], xs[i + 1] + 1):
					var u := (x - xs[i]) / w
					var flat := lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v)
					worst = maxf(worst, absf(verts[row + x].y - flat))
	return worst


func _normals() -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(heights.size())
	var last := size - 1
	for z in size:
		for x in size:
			var l := heights[z * size + maxi(x - 1, 0)]
			var r := heights[z * size + mini(x + 1, last)]
			var u := heights[maxi(z - 1, 0) * size + x]
			var d := heights[mini(z + 1, last) * size + x]
			out[z * size + x] = Vector3(l - r, 2.0 * metres_per_pixel, u - d).normalized()
	return out


## Colour by height (the "colors" list in the JSON), with steep slopes as rock.
func _vertex_colors() -> PackedColorArray:
	var bands: Array = settings.get("colors", [])
	var limits := PackedFloat32Array()
	var band_colors: Array[Color] = []
	for b in bands:
		limits.append(float(b.below))
		band_colors.append(Color(b.color))
	var rock := Color(settings.get("rock_color", "#7d7468"))
	var steep := float(settings.get("steep", 0.75))
	var patches: Array = settings.get("patches", [])
	var half := width() / 2.0
	var out := PackedColorArray()
	out.resize(heights.size())
	var last := size - 1
	for z in size:
		for x in size:
			var h := heights[z * size + x]
			var c := band_colors[band_colors.size() - 1]
			for k in limits.size():
				if h < limits[k]:
					c = band_colors[k]
					# Blend into the next band over the last metre, so the edges aren't hard.
					var t := clampf(h - (limits[k] - 1.0), 0.0, 1.0)
					if k + 1 < band_colors.size():
						c = c.lerp(band_colors[k + 1], t * 0.5)
					break
			var dx := heights[z * size + mini(x + 1, last)] - heights[z * size + maxi(x - 1, 0)]
			var dz := heights[mini(z + 1, last) * size + x] - heights[maxi(z - 1, 0) * size + x]
			var slope := Vector2(dx, dz).length() / (2.0 * metres_per_pixel)
			if h > 0.5: # painted patches are on dry land only
				var at := Vector2(x * metres_per_pixel - half, z * metres_per_pixel - half)
				for patch in patches:
					if _in_patch(patch, at):
						c = Color(patch.color)
			if h > 0.5: # under water stays sand: rock there just looks odd
				c = c.lerp(rock, clampf((slope - steep) / 0.3, 0.0, 1.0))
			out[z * size + x] = c
	return out


## Is this spot (x, z) inside a colour patch? A patch is an oval ("center" and
## "radius" [x, z]) or a strip ("from", "to" and "width"), all in metres.
func _in_patch(patch: Dictionary, at: Vector2) -> bool:
	if patch.has("radius"):
		var d := at - Vector2(patch.center[0], patch.center[1])
		return Vector2(d.x / float(patch.radius[0]), d.y / float(patch.radius[1])).length_squared() <= 1.0
	var a := Vector2(patch.from[0], patch.from[1])
	var b := Vector2(patch.to[0], patch.to[1])
	return at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b)) <= float(patch.width) / 2.0


func _checker() -> ImageTexture:
	var img := Image.create(8, 8, true, Image.FORMAT_RGB8)
	for y in 8:
		for x in 8:
			var v := 1.0 if (x / 4 + y / 4) % 2 == 0 else 0.9
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _add_waters() -> void:
	for w in settings.get("waters", []):
		var water := WATER_SCRIPT.new() as Node3D
		water.name = w.get("name", "Water")
		water.position = Vector3(float(w.center[0]), float(w.level), float(w.center[1]))
		water.rotation.y = deg_to_rad(float(w.get("yaw", 0.0)))
		water.set("size", Vector2(float(w.size[0]), float(w.size[1])))
		add_child(water)


## A big flat sea floor all round, out to the horizon, so the sea doesn't stop at
## the edge of the picture. (Looks only: the edge walls keep you off it.)
func _add_outer_sea_floor() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * OUTER_SEA
	var mat := StandardMaterial3D.new()
	var bands: Array = settings.get("colors", [])
	mat.albedo_color = Color(bands[0].color) if not bands.is_empty() else Color.SANDY_BROWN
	mat.roughness = 1.0
	var inst := MeshInstance3D.new()
	inst.name = "OuterSeaFloor"
	inst.mesh = plane
	inst.material_override = mat
	# Just below the lowest the picture can go, so it never pokes through the island.
	inst.position.y = float(settings.get("lowest", -30.0)) - 0.5
	add_child(inst)


## Four invisible walls round the edge of the picture: from the sea floor up to
## WALL_HEIGHT. (Planes can fly over; falling off the world respawns you.)
func _add_edge_walls() -> void:
	var body := StaticBody3D.new()
	body.name = "EdgeWalls"
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	add_child(body)
	var half := width() / 2.0
	var low := float(settings.get("lowest", -30.0)) - 10.0
	var tall := WALL_HEIGHT - low
	for side in 4:
		var box := BoxShape3D.new()
		var along_x := side < 2
		box.size = Vector3(width() + 4.0 if along_x else 2.0, tall, 2.0 if along_x else width() + 4.0)
		var col := CollisionShape3D.new()
		col.shape = box
		var sign := -1.0 if side % 2 == 0 else 1.0
		col.position = Vector3(0.0 if along_x else sign * (half + 1.0), low + tall / 2.0, sign * (half + 1.0) if along_x else 0.0)
		body.add_child(col)
