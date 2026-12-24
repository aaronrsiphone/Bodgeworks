extends SceneTree
## Unit tests for the design kits: the Baker (kit/baker.gd), the building kit
## (world/building_kit.gd + data/buildings.json), the nature kit
## (world/nature_kit.gd + data/nature.json) and the part looks (PartVisuals).
## No display, no physics: a few seconds.
## godot --headless --path . --script res://tests/kit_test.gd
##
## Checks every template builds, stays on its own patch of ground, hands back
## colliders, and keeps within a triangle budget, so a typo in the JSON or a new
## piece that explodes the triangle count is caught here, not on the island.

const Baker := preload("res://kit/baker.gd")
const BuildingKit := preload("res://world/building_kit.gd")
const NatureKit := preload("res://world/nature_kit.gd")
const PropKit := preload("res://world/prop_kit.gd")

## Most triangles one building may have (the town has ~40 of them).
const BUILDING_BUDGET := 12000
## Most triangles one tree, bush or rock may have (the island has ~1300 of them).
const PLANT_BUDGET := 1500
## Most triangles one part may have (a vehicle has up to 60 of them).
const PART_BUDGET := 3500
## Most triangles one loose prop may have (the Farm has ~30 of them, each its own node).
const PROP_BUDGET := 3000

var failures := 0


func _initialize() -> void:
	_test_baker()
	_test_templates()
	_test_overrides()
	_test_loose()
	_test_nature()
	_test_props()
	_test_parts()
	print("RESULT kit: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


## The corners of everything baked so far: [min, max].
func bounds(meshes: Dictionary) -> AABB:
	var box := AABB()
	var first := true
	for f: String in meshes:
		var a: AABB = (meshes[f] as ArrayMesh).get_aabb()
		box = a if first else box.merge(a)
		first = false
	return box


func _test_baker() -> void:
	var b := Baker.new()
	b.push_at(Vector3(10, 0, 0))
	b.box(Vector3.ONE, Color.RED)
	b.pop()
	b.box(Vector3.ONE, Color.BLUE)
	var m := b.commit()
	check(m.has("paint") and b.triangles == 24, "two boxes = 24 triangles of paint (got %d)" % b.triangles)
	var box := bounds(m)
	check(box.position.is_equal_approx(Vector3(-0.5, -0.5, -0.5)) and box.end.is_equal_approx(Vector3(10.5, 0.5, 0.5)), "push_at moves shapes, pop comes back (%s)" % box)
	var b2 := Baker.new()
	b2.rbox(Vector3.ONE, Kit.GREY)
	check(b2.commit().has("metal"), "grey turns to shiny metal by itself")
	var b3 := Baker.new()
	b3.auto_metal = false
	b3.rbox(Vector3.ONE, Kit.GREY)
	check(b3.commit().has("paint"), "...unless auto_metal is off (buildings)")
	check(Baker.material("paint").get("vertex_color_use_as_albedo") == true, "materials take their colour from the vertices")


## Every template in data/buildings.json, at a typical size.
func _test_templates() -> void:
	var data := PartCatalog.load_json(BuildingKit.TEMPLATES_PATH)
	check(not data.get("templates", {}).is_empty(), "data/buildings.json has templates")
	var specs := {
		"house": {"size": [12, 10, 7], "wall": "#f2b233", "roof": "#2f78d0", "chimney": true, "solar": true, "attic": true},
		"cottage": {"size": [10, 10, 6]},
		"shop": {"size": [12, 10, 6]},
		"workshop": {"size": [44, 26, 13]},
		"shed": {"size": [24, 16, 9]},
		"barn": {"size": [22, 14, 11]},
		"hut": {"size": [5, 4, 3.5]},
		"tower": {"radius": 2.0, "height": 20, "colors": ["#d9432f", "#f4f1e8"], "band": 3.0},
		"lighthouse": {"radius": 3.0, "height": 18, "colors": ["#f4f1e8", "#d9432f"], "band": 4.0, "light": true},
		"crane": {},
		"containers": {"count": 7, "seed": 2},
		"bridge": {"size": [6, 30]},
		"charger": {},
	}
	for t: String in data.templates:
		check(specs.has(t), "template '%s' is covered by this test" % t)
	for t: String in specs:
		var spec: Dictionary = specs[t].duplicate()
		spec["type"] = t
		spec["center"] = [0, 0]
		var p := BuildingKit.settings(spec)
		var fp := BuildingKit.footprint(p)
		var b := Baker.new()
		b.auto_metal = false
		var colliders := BuildingKit.build(b, p, 1.0)
		var m := b.commit()
		var box := bounds(m)
		check(b.triangles > 0 and b.triangles < BUILDING_BUDGET, "%s: %d triangles (budget %d)" % [t, b.triangles, BUILDING_BUDGET])
		if t == "charger": # a flat mat: nothing to bump into, wheels roll on the ground under it
			check(colliders.is_empty(), "charger: a flat mat with no colliders")
		else:
			check(not colliders.is_empty(), "%s: has colliders" % t)
		# It stays on its own patch of ground: roofs, awnings and cranes may reach out a bit.
		var reach := 2.5 if t != "crane" else float(p.jib) + 1.0
		if t == "bridge":
			check(box.position.y < -0.5, "bridge: its piers reach down under the deck (%.2f)" % box.position.y)
		var inside := box.position.x > -fp.x / 2.0 - reach and box.end.x < fp.x / 2.0 + reach \
			and box.position.z > -fp.y / 2.0 - reach and box.end.z < fp.y / 2.0 + reach
		check(inside, "%s: stays within its footprint %s (+%.1f m): %s" % [t, fp, reach, box])
		check(box.position.y > -1.5 - (1.0 if t == "bridge" else 0.0), "%s: doesn't reach far underground (%.2f)" % [t, box.position.y])
		# The same building twice is the same building (seeded from where it stands).
		var b2 := Baker.new()
		b2.auto_metal = false
		BuildingKit.build(b2, BuildingKit.settings(spec), 1.0)
		check(b2.triangles == b.triangles, "%s: builds the same every time" % t)


## Loose containers aren't baked into the town: they come back as props to make.
func _test_loose() -> void:
	var b := Baker.new()
	var spec := {"type": "containers", "center": [0, 0], "count": 8, "seed": 5, "loose": true}
	var out := BuildingKit.build(b, BuildingKit.settings(spec), 1.0)
	check(out.size() == 8 and out.all(func(c): return c.get("loose", false)), "loose containers: exactly 'count' of them, all loose (%d)" % out.size())
	check(b.triangles == 0, "...and nothing baked into the town for them")
	var look := BuildingKit.container_look(out[0].box, out[0].color)
	check(not look.find_children("*", "MeshInstance3D", true, false).is_empty(), "...each gets its own look")
	look.free()


## Changing one number in town.json changes that building only.
func _test_overrides() -> void:
	var base := {"type": "house", "center": [5, 5], "size": [12, 10, 7], "chimney": false, "solar": false}
	var hip := base.duplicate()
	hip["roof_type"] = "hip"
	check(BuildingKit.settings(hip).roof_type == "hip" and BuildingKit.settings(base).roof_type == "gable", "roof_type overrides the template")
	var with_chimney := base.duplicate()
	with_chimney["chimney"] = true
	var a := Baker.new()
	BuildingKit.build(a, BuildingKit.settings(base), 1.0)
	var c := Baker.new()
	BuildingKit.build(c, BuildingKit.settings(with_chimney), 1.0)
	check(c.triangles > a.triangles, "chimney: true adds a chimney")
	check(BuildingKit.settings({"type": "cottage", "center": [0, 0], "size": [8, 8, 5]}).walls == "planks", "a cottage extends house but has planks")
	var wide := base.duplicate()
	wide["size"] = [24, 10, 7]
	var w := Baker.new()
	BuildingKit.build(w, BuildingKit.settings(wide), 1.0)
	check(w.triangles > a.triangles, "a wider house gets more windows by itself")


func _test_nature() -> void:
	var cases := {
		"tree": func(b: Baker) -> void: NatureKit.tree(b, Vector3.ZERO, 2.8, 2.5, 1, 5),
		"pine": func(b: Baker) -> void: NatureKit.pine(b, Vector3.ZERO, 1.1, 5),
		"palm": func(b: Baker) -> void: NatureKit.palm(b, Vector3.ZERO, Vector3(0.18, 0, 0), 5),
		"bush": func(b: Baker) -> void: NatureKit.bush(b, Vector3.ZERO, 1.2, 5),
		"rock": func(b: Baker) -> void: NatureKit.rock(b, Vector3.ZERO, 2.0, 5),
	}
	for k: String in cases:
		var b := Baker.new()
		(cases[k] as Callable).call(b)
		var box := bounds(b.commit())
		check(b.triangles > 0 and b.triangles < PLANT_BUDGET, "%s: %d triangles (budget %d)" % [k, b.triangles, PLANT_BUDGET])
		check(box.size.y < 14.0 and box.size.x < 12.0, "%s: a sensible size %s" % [k, box.size])
	var t1 := Baker.new()
	NatureKit.tree(t1, Vector3.ZERO, 2.8, 2.5, 1, 5)
	var t2 := Baker.new()
	NatureKit.tree(t2, Vector3.ZERO, 2.8, 2.5, 1, 6)
	check(bounds(t1.commit()) != bounds(t2.commit()), "two seeds grow two different trees")


## Every loose prop in data/props.json: a look within budget, about its size,
## a collider, and floats or sinks by its numbers.
func _test_props() -> void:
	check(PropKit.defs().size() >= 10, "data/props.json has the props (%d)" % PropKit.defs().size())
	for k: String in PropKit.defs():
		var d := PropKit.def(k)
		var b := Baker.new()
		b.auto_metal = false
		PropKit.draw(b, k)
		var box := bounds(b.commit())
		var s := PropKit.size_of(d)
		check(b.triangles > 0 and b.triangles < PROP_BUDGET, "%s: %d triangles (budget %d)" % [k, b.triangles, PROP_BUDGET])
		check(box.size.x < s.x + 0.6 and box.size.y < s.y + 0.6 and box.size.z < s.z + 0.6 and box.size.x > s.x * 0.7,
			"%s: the look is about as big as its collider (%s vs %s)" % [k, box.size, s])
		var p := PropKit.spawn(k)
		var shapes := p.find_children("*", "CollisionShape3D", true, false)
		check(shapes.size() == 1 and p.collision_layer == 2 and p.is_in_group("prop") and p.kind == k, "%s: a prop with one collider on layer 2" % k)
		check(is_equal_approx(p.mass, float(d.mass)), "%s: weighs %s kg" % [k, d.mass])
		p.free()


## Every part in parts.json gets a look; the moving bits keep their node names;
## looks are baked once and shared.
const HEAD_BUDGET := 6000 # a winch's hook or claw (the same model the vehicle draws), parked on the part in the garage

func _triangles(meshes: Array) -> int:
	var n := 0
	for mi: MeshInstance3D in meshes:
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var idx = arr[Mesh.ARRAY_INDEX]
			n += (idx.size() if idx is PackedInt32Array and not idx.is_empty() else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return n


func _test_parts() -> void:
	for id: String in PartCatalog.parts():
		var def := PartCatalog.get_part(id)
		var look := PartVisuals.create(id, def)
		# A winch's parked head (garage only: on a vehicle it's hidden and the real
		# hook is drawn instead) has its own budget, so it isn't counted here.
		var head: Node = look.find_child("Head", true, false)
		if head:
			var head_tris := _triangles(head.find_children("*", "MeshInstance3D", true, false))
			check(head_tris > 0 and head_tris < HEAD_BUDGET, "%s: parked head %d triangles (budget %d)" % [id, head_tris, HEAD_BUDGET])
		var meshes := look.find_children("*", "MeshInstance3D", true, false).filter(
			func(mi): return head == null or not head.is_ancestor_of(mi))
		var tris := 0
		for mi: MeshInstance3D in meshes:
			for s in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(s)
				var idx = arr[Mesh.ARRAY_INDEX]
				tris += (idx.size() if idx is PackedInt32Array and not idx.is_empty() else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		var big: bool = def.has("footprint") or def.has("mounts") or def.get("mount_only", false)
		check(not meshes.is_empty(), "%s: has a look" % id)
		if not big or def.has("wheel"):
			# These are ceilings with room for detail tweaks, not exact mesh counts.
			var budget := 6500 if def.has("wheel") and big else PART_BUDGET
			check(tris < budget, "%s: %d triangles (budget %d)" % [id, tris, budget])
		if def.has("thrust"):
			check(look.find_child("Spinner", true, false) != null, "%s: has a Spinner" % id)
		if id == "spring":
			check(look.get_node_or_null("Coil") != null and look.get_node_or_null("Foot") != null, "spring: has a Coil and a Foot")
		if def.has("winch"):
			check(look.find_child("Drum", true, false) != null, "%s: has a Drum" % id)
		look.free()
	var a := PartVisuals.create("block", PartCatalog.get_part("block"))
	var b := PartVisuals.create("block", PartCatalog.get_part("block"))
	var ma: MeshInstance3D = a.find_children("*", "MeshInstance3D", true, false)[0]
	var mb: MeshInstance3D = b.find_children("*", "MeshInstance3D", true, false)[0]
	check(ma.mesh == mb.mesh, "two blocks share one baked mesh")
	check(ma.material_override == null and ma.mesh.surface_get_material(0) != null, "the material is on the mesh, so the garage's red highlight can be cleared")
	a.free()
	b.free()
