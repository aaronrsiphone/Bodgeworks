class_name Thumbnails
## Takes a little photo of a 3D thing (a part or a whole vehicle) for a button.
##
## Each photo is a tiny SubViewport with its own world, a camera and a light. It
## renders for a few frames (WARM_UP_FRAMES), then the picture is copied into a
## plain ImageTexture and the viewport is thrown away. The texture handed back
## starts see-through and fills in when the photo is ready (a few frames later).
##
## Why not keep the viewport's own texture, rendered once? On real graphics cards
## the very first frame was sometimes speckled (shaders still getting ready, and
## MSAA on a see-through background), and that broken picture stayed on the button.
## So: wait a few frames, draw at SUPERSAMPLE x the size and shrink it (smooth
## edges without MSAA), and keep a copy that nothing can draw over.

## Frames to draw before keeping the picture.
const WARM_UP_FRAMES := 4
## Draw this many times bigger, then shrink: smooth edges.
const SUPERSAMPLE := 2


## Photographs `thing` and returns the picture. `thing` is moved into the photo's world.
static func photo(owner: Node, thing: Node3D, pixels := 128, view := BACK_LEFT) -> Texture2D:
	var vp := SubViewport.new()
	vp.size = Vector2i(pixels, pixels) * SUPERSAMPLE
	vp.own_world_3d = true # its own world, so the garage's vehicle isn't in the photo
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_DISABLED # smoothed by drawing big and shrinking instead
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS # until the picture is kept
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
	sun.shadow_enabled = false # a part shadowing itself at this size just makes speckles
	vp.add_child(sun)
	vp.add_child(thing)

	# Look at it from `view` (from the middle, towards the camera) and a bit above,
	# far enough back to fit it all in.
	var box := _bounds(thing)
	var cam := Camera3D.new()
	cam.fov = 30.0
	vp.add_child(cam)
	var radius := maxf(box.size.length() * 0.5, 0.3)
	var dir := view.normalized()
	var centre := box.get_center()
	cam.position = centre + dir * radius / sin(deg_to_rad(cam.fov * 0.5)) * 1.05
	cam.look_at(centre)

	var blank := Image.create(pixels, pixels, false, Image.FORMAT_RGBA8) # see-through until ready
	var tex := ImageTexture.create_from_image(blank)
	_keep_when_ready(vp, tex, pixels)
	return tex


## Waits a few drawn frames, copies the viewport's picture (shrunk to `pixels`)
## into `tex`, then frees the viewport. Runs by itself (nobody waits for it).
static func _keep_when_ready(vp: SubViewport, tex: ImageTexture, pixels: int) -> void:
	for i in WARM_UP_FRAMES:
		await RenderingServer.frame_post_draw
		if not is_instance_valid(vp):
			return # its owner went away first (the load pictures were closed)
	var img := vp.get_texture().get_image()
	if img != null and not img.is_empty():
		img.convert(Image.FORMAT_RGBA8)
		img.resize(pixels, pixels, Image.INTERPOLATE_LANCZOS)
		tex.set_image(img)
	vp.queue_free()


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


## Where the camera looks from. Forward is -Z, so FRONT_LEFT has -Z.
const FRONT_LEFT := Vector3(-0.9, 0.75, -1.0) # parts: you see their working end (a winch's head, a propeller)
const BACK_LEFT := Vector3(-0.9, 0.75, 1.0) # whole vehicles, as they've always looked


## A photo of one part from parts.json, from the front-left.
static func part(owner: Node, id: String, pixels := 128) -> Texture2D:
	return photo(owner, PartVisuals.create(id, PartCatalog.get_part(id)), pixels, FRONT_LEFT)


## A photo of a whole saved vehicle.
static func blueprint(owner: Node, bp: Dictionary, pixels := 128) -> Texture2D:
	var root := Node3D.new()
	var placed := []
	for entry in bp.get("parts", []):
		placed.append(PartCatalog.placed_from_entry(entry))
	for entry in bp.get("parts", []):
		var id: String = entry.get("part", "block")
		var p: Array = entry.get("pos", [0, 0, 0])
		var visual := PartVisuals.create(id, PartCatalog.get_part(id), str(entry.get("paint", "")))
		var r := int(entry.get("rot", 0))
		if r >= PartCatalog.rot_count(PartCatalog.get_part(id)):
			r = 0
		visual.transform = Transform3D(PartCatalog.rot_basis(r), Vector3(float(p[0]), float(p[1]), float(p[2])))
		var me := PartCatalog.placed_from_entry(entry)
		if PartCatalog.is_mounted(me):
			# On a body's mount (a sub's screw, a helicopter's rotor): put it there.
			for body in placed:
				if PartCatalog.mounted_on(me, body):
					visual.transform = PartCatalog.mount_transform(body, me.mount)
					break
		root.add_child(visual)
	return photo(owner, root, pixels)
