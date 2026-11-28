class_name Thumbnails
## Takes a little photo of a 3D thing (a part or a whole vehicle) for a button.
##
## Each photo is a tiny SubViewport with its own world, a camera and a light.
## It renders once and keeps the picture. The viewport has to stay in the scene
## for the picture to stay, so it's added as a child of `owner` (free it to
## free the picture).


## Photographs `thing` and returns the picture. `thing` is moved into the photo's world.
static func photo(owner: Node, thing: Node3D, pixels := 128) -> Texture2D:
	var vp := SubViewport.new()
	vp.size = Vector2i(pixels, pixels)
	vp.own_world_3d = true # its own world, so the garage's vehicle isn't in the photo
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	owner.add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.75, 0.8)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.2
	vp.add_child(sun)
	vp.add_child(thing)

	# Look at it from the front-left and a bit above, far enough back to fit it all in.
	var box := _bounds(thing)
	var cam := Camera3D.new()
	cam.fov = 30.0
	vp.add_child(cam)
	var radius := maxf(box.size.length() * 0.5, 0.3)
	var dir := Vector3(-0.9, 0.75, 1.0).normalized()
	var centre := box.get_center()
	cam.position = centre + dir * radius / sin(deg_to_rad(cam.fov * 0.5)) * 1.05
	cam.look_at(centre)
	return vp.get_texture()


## The box around every mesh in `node`, in the node's parent's space.
static func _bounds(node: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var b: AABB = m.global_transform * m.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## A photo of one part from parts.json.
static func part(owner: Node, id: String, pixels := 128) -> Texture2D:
	return photo(owner, PartVisuals.create(id, PartCatalog.get_part(id)), pixels)


## A photo of a whole saved vehicle.
static func blueprint(owner: Node, bp: Dictionary, pixels := 128) -> Texture2D:
	var root := Node3D.new()
	for entry in bp.get("parts", []):
		var id: String = entry.get("part", "block")
		var p: Array = entry.get("pos", [0, 0, 0])
		var visual := PartVisuals.create(id, PartCatalog.get_part(id))
		var r := int(entry.get("rot", 0))
		if r >= PartCatalog.rot_count(PartCatalog.get_part(id)):
			r = 0
		visual.transform = Transform3D(PartCatalog.rot_basis(r), Vector3(float(p[0]), float(p[1]), float(p[2])))
		root.add_child(visual)
	return photo(owner, root, pixels)
