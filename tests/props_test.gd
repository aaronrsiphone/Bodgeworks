extends SceneTree
## Loose props (data/props.json, world/prop_kit.gd): loads showcase/props.tscn,
## where every kind is on land and in a pool, lets them settle, and checks:
## the floaters float, the sinkers sink, planks and pallets lie flat, and
## everything on land comes to rest on the ground (and falls asleep).
## godot --headless --path . --script res://tests/props_test.gd   (about 10 s)

const PropKit := preload("res://world/prop_kit.gd")
const SETTLE := 60 * 8 # frames

var scene: Node
var frame := 0
var failures := 0


func _initialize() -> void:
	scene = load("res://showcase/props.tscn").instantiate()
	root.add_child(scene)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


func _physics_process(_delta: float) -> bool:
	frame += 1
	if frame < SETTLE:
		return false
	for k: String in PropKit.defs():
		var d := PropKit.def(k)
		var s := PropKit.size_of(d)
		var floats := float(d.get("buoyancy", 0)) > float(d.mass)
		var wet: RigidBody3D = scene.pool[k]
		var dry: RigidBody3D = scene.land[k]
		if floats:
			check(wet.global_position.y > -s.y and wet.global_position.y < s.y, "%s floats (middle at %.2f m)" % [k, wet.global_position.y])
		else:
			check(wet.global_position.y < -scene.POOL_DEPTH + s.y, "%s sinks to the bottom (middle at %.2f m)" % [k, wet.global_position.y])
		var rest := dry.linear_velocity.length() < 0.05 or dry.sleeping
		check(rest and absf(dry.global_position.y - s.y / 2.0) < 0.15, "%s rests on the ground (y %.2f, speed %.2f)" % [k, dry.global_position.y, dry.linear_velocity.length()])
		if k in ["plank", "pallet", "crate"]:
			check(dry.global_basis.y.dot(Vector3.UP) > 0.98, "%s lies flat" % k)
	print("RESULT props: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
	return true
