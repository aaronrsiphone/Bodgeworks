extends Node3D
## The island's world tasks (#63), from data/tasks.json: one WorldTask
## (world/world_task.gd) each. Put this node AFTER Terrain and Town in the scene
## (it needs the ground heights, and the props the tasks count are the Town's).
## No class_name (see CLAUDE.md).

const WorldTask := preload("res://world/world_task.gd")

@export_file("*.json") var tasks_path := "res://data/tasks.json"
@export var terrain_path: NodePath = ^"../Terrain"


func _ready() -> void:
	var terrain := get_node_or_null(terrain_path)
	var data := PartCatalog.load_json(tasks_path)
	if terrain == null or data.is_empty():
		push_error("Tasks need data/tasks.json and the Terrain node")
		return
	for t: Dictionary in data.get("tasks", []):
		var task := WorldTask.new()
		task.setup(t, terrain, get_parent())
		add_child(task)
	print("tasks: %d (%s)" % [get_child_count(), ", ".join(get_children().map(func(c): return c.name))])


## The task with this id, or null.
func task(id: String) -> Node:
	return get_node_or_null(id)
