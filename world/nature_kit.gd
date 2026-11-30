extends RefCounted
## The nature kit: grows trees, pines, palms, bushes and rocks from the numbers
## in data/nature.json, so every tree is a little different but they all look
## like they belong together.
##
## Each function draws into a Baker (kit/baker.gd) at a spot on the ground. The
## `seed` picks the shape (how many crown balls, where the branches go), so the
## same seed always grows the same tree. world/town.gd decides where they go and
## adds the trunk colliders. No class_name (see CLAUDE.md): preload it.

const Baker := preload("res://kit/baker.gd")
const SETTINGS_PATH := "res://data/nature.json"

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = PartCatalog.load_json(SETTINGS_PATH)
	return _data


static func _rng(seed: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return rng


static func _pair(list: Array, i: int) -> Array:
	var p: Array = list[i % list.size()]
	return [Color(p[0]), Color(p[1])]


## A round leafy tree standing at `base`: trunk `tall` metres to the crown, crown
## about `r` across. `shade` picks a leaf colour; some trees come out as birches.
static func tree(b: Baker, base: Vector3, tall: float, r: float, shade: int, seed: int) -> void:
	var cfg: Dictionary = data().tree
	var rng := _rng(seed)
	var birch := rng.randf() < float(cfg.birch_chance)
	var bark := Color(cfg.birch_trunk if birch else cfg.trunk)
	var leaves := [Color(cfg.birch_leaves[0]), Color(cfg.birch_leaves[1])] if birch else _pair(cfg.leaves, shade)
	var tr := float(cfg.trunk_radius) * (0.75 if birch else 1.0)
	# A trunk that flares at the root and narrows as it goes up.
	b.lathe(PackedVector2Array([Vector2(0, 0), Vector2(tr * 1.5, 0), Vector2(tr, 0.6), Vector2(tr * 0.6, tall + r * 0.4), Vector2(0, tall + r * 0.4)]), bark, base, Vector3.UP, 7, "paint")
	if birch: # dark marks on the white bark
		for k in 4:
			var y := rng.randf_range(0.6, tall)
			b.box(Vector3(tr * 1.6, 0.08, tr * 1.6), Color("#3a3a36"), base + Vector3(0, y, 0), Basis(Vector3.UP, rng.randf() * PI))
	# Two branches reaching up into the crown.
	for k in 2:
		var a := rng.randf() * TAU
		var from := base + Vector3(0, tall * rng.randf_range(0.55, 0.8), 0)
		var to := from + Vector3(cos(a) * r * 0.55, r * 0.6, sin(a) * r * 0.55)
		_limb(b, from, to, tr * 0.45, bark)
	# The crown: a big ball in the middle and smaller ones round it.
	var balls := rng.randi_range(int(cfg.crown_balls[0]), int(cfg.crown_balls[1]))
	var centre := base + Vector3(0, tall + r * 0.65, 0)
	var squash := rng.randf_range(0.8, 0.95)
	b.blob(centre, Vector3(r, r * squash, r), leaves[0], leaves[1], rng.randi(), float(cfg.bumpy))
	for k in balls - 1:
		var a := TAU * k / (balls - 1) + rng.randf() * 0.6
		var off := Vector3(cos(a) * r * 0.62, rng.randf_range(-0.1, 0.45) * r, sin(a) * r * 0.62)
		var s := r * rng.randf_range(0.5, 0.7)
		var tint := rng.randf_range(-0.05, 0.08)
		b.blob(centre + off, Vector3(s, s * squash, s), leaves[0].lightened(tint), leaves[1].lightened(tint), rng.randi(), float(cfg.bumpy))


## A pine: a short trunk under layers of drooping cones. `s` scales it.
static func pine(b: Baker, base: Vector3, s: float, seed: int) -> void:
	var cfg: Dictionary = data().pine
	var rng := _rng(seed)
	var leaves := _pair(cfg.leaves, rng.randi())
	var height := float(cfg.height) * s
	var width := float(cfg.width) * s
	b.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.34 * s, 0), Vector2(0.22 * s, height * 0.5), Vector2(0, height * 0.5)]), Color(cfg.trunk), base, Vector3.UP, 6, "paint")
	var layers := rng.randi_range(int(cfg.layers[0]), int(cfg.layers[1]))
	for k in layers:
		var t := float(k) / layers
		var r := width * lerpf(1.0, 0.35, t) * rng.randf_range(0.92, 1.08)
		var y := height * lerpf(0.18, 0.62, t)
		var h := height * lerpf(0.42, 0.38, t)
		var shade := lerpf(0.0, 0.12, t)
		b.cone(base + Vector3(0, y, 0), r, h, leaves[0].lightened(shade), leaves[1].lightened(shade), 9, float(cfg.droop) * r * 0.4)


## A palm: a curving ringed trunk leaning along `lean`, drooping fronds, coconuts.
## Returns the top of the trunk.
static func palm(b: Baker, base: Vector3, lean: Vector3, seed: int) -> Vector3:
	var cfg: Dictionary = data().palm
	var rng := _rng(seed)
	var bark := Color(cfg.trunk)
	var at := base
	var segs := int(cfg.segments)
	for k in segs:
		var up := (Vector3.UP + lean * (k + 1) * 0.45).normalized()
		var r := lerpf(0.3, 0.2, float(k) / segs)
		b.lathe(PackedVector2Array([Vector2(0, 0), Vector2(r * 1.15, 0), Vector2(r, 1.3), Vector2(0, 1.3)]), bark.darkened(0.06 * (k % 2)), at, up, 7, "paint")
		at += up * 1.3
	var leaves := [Color(cfg.leaves[0]), Color(cfg.leaves[1])]
	var fronds := int(cfg.fronds)
	var length := float(cfg.frond_length)
	for k in fronds:
		var a := TAU * k / fronds + rng.randf() * 0.4
		var dir := Vector3(cos(a), 0, sin(a))
		# Each frond: a leaf that rises a little, then droops, in three pieces.
		var p := at
		for i in 3:
			var drop := 0.25 + i * 0.35
			var q := p + dir * length / 3.0 + Vector3(0, -drop * length / 3.0 + 0.2, 0)
			var side := dir.cross(Vector3.UP).normalized() * lerpf(0.55, 0.15, i / 2.0)
			var c0: Color = leaves[1].lerp(leaves[0], i / 3.0)
			var c1: Color = leaves[1].lerp(leaves[0], (i + 1) / 3.0)
			b.tri_shaded(p - side, p + side, q, Vector3.UP, c1, c0)
			b.tri_shaded(p + side * 0.9, p - side * 0.9, q, Vector3.DOWN, c1, c0)
			p = q
	for k in 3:
		var a := TAU * k / 3.0
		b.blob(at + Vector3(cos(a) * 0.3, -0.3, sin(a) * 0.3), Vector3.ONE * 0.2, Color(cfg.coconuts).darkened(0.2), Color(cfg.coconuts), k, 0.0, 0)
	return at


## A low round bush, sometimes with flowers dotted on it.
static func bush(b: Baker, base: Vector3, size: float, seed: int) -> void:
	var cfg: Dictionary = data().bush
	var rng := _rng(seed)
	var leaves := _pair(cfg.leaves, rng.randi())
	var balls := rng.randi_range(2, 3)
	var tops := []
	for k in balls:
		var off := Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5)) * size
		var s := size * rng.randf_range(0.6, 0.9)
		var c := base + off + Vector3(0, s * 0.5, 0)
		b.blob(c, Vector3(s, s * 0.75, s), leaves[0], leaves[1], rng.randi(), 0.15, 0)
		tops.append([c, s])
	if rng.randf() < float(cfg.flower_chance):
		var col := Color(cfg.flowers[rng.randi() % cfg.flowers.size()])
		for k in 6:
			var t: Array = tops[k % tops.size()]
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.3, 1.0), rng.randf_range(-1, 1)).normalized()
			b.box(Vector3.ONE * 0.18, col, (t[0] as Vector3) + d * float(t[1]) * Vector3(1, 0.75, 1), Basis(Vector3.UP, rng.randf() * PI))


## A grey rock, faceted and half buried.
static func rock(b: Baker, base: Vector3, size: float, seed: int) -> void:
	var cfg: Dictionary = data().rock
	var rng := _rng(seed)
	var cols := _pair(cfg.colors, rng.randi())
	var stretch := Vector3(rng.randf_range(0.8, 1.3), rng.randf_range(0.5, 0.8), rng.randf_range(0.8, 1.3)) * size
	b.blob(base + Vector3(0, stretch.y * 0.25, 0), stretch, cols[0], cols[1], rng.randi(), 0.3, 1, true)


## A clump of crops standing at `base`: wheat (golden tufts), cabbage (round
## green heads) or corn (tall stalks with a cob). From "crops" in nature.json.
static func crop(b: Baker, base: Vector3, kind: String, seed: int) -> void:
	var cfg: Dictionary = data().crops.get(kind, data().crops.wheat)
	var rng := _rng(seed)
	var h := float(cfg.height) * rng.randf_range(0.85, 1.15)
	var low := Color(cfg.colors[0])
	var high := Color(cfg.colors[1])
	match kind:
		"cabbage":
			b.blob(base + Vector3(0, h * 0.45, 0), Vector3(h * 1.3, h, h * 1.3), low, high, rng.randi(), 0.2, 0)
		"corn":
			for k in 2:
				var at := base + Vector3(rng.randf_range(-0.25, 0.25), 0, rng.randf_range(-0.25, 0.25))
				b.cone(at, 0.14, h, low, high, 4)
				for side: float in [-1.0, 1.0]: # two leaves sticking out
					var leaf := at + Vector3(0, h * rng.randf_range(0.35, 0.6), 0)
					var out := Vector3(side * 0.6, 0.25, rng.randf_range(-0.3, 0.3))
					b.tri(leaf, leaf + out, leaf + Vector3(0, 0.35, 0), Vector3(0, 0, 1), high)
					b.tri(leaf, leaf + Vector3(0, 0.35, 0), leaf + out, Vector3(0, 0, -1), high)
				b.box(Vector3(0.14, 0.32, 0.14), Color(cfg.get("cob", "#f2c84a")), at + Vector3(0.12, h * 0.55, 0))
		_: # wheat: a few thin golden cones leaning a little
			for k in 3:
				var at := base + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3))
				b.cone(at, 0.22, h, low, high, 4)


## A branch: a thin tapering limb from `a` to `c`.
static func _limb(b: Baker, a: Vector3, c: Vector3, r: float, col: Color) -> void:
	var along := c - a
	b.lathe(PackedVector2Array([Vector2(0, 0), Vector2(r, 0), Vector2(r * 0.5, along.length()), Vector2(0, along.length())]), col, a, along, 5, "paint")
