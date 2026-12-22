# Bodgeworks: agent guide

A father–son hackathon game. Players build vehicles from parts on a grid, like Lego, then drive them to complete physics challenges. **Godot 4.7, GDScript, Jolt physics.** It's inspired by the vehicle-construction genre (see `docs/spec/`). Make it original: never copy another game's names, art or levels.

**How we work:** get a minimal playable version first, then iterate. One of the developers is a kid. Keep code readable, comment *why* things happen, and keep tuning numbers in data files where he can change them. Player-facing changes go in `docs/getting-started.md`. The spec is a starting point, not gospel.

## Quick facts

- Engine: **Godot 4.7.x standard** (not .NET). The renderer is Forward+, with physics interpolation on.
- Physics: **Jolt** (`physics/3d/physics_engine="Jolt Physics"`), 60 Hz.
- Main scene: `garage/garage.tscn`. Autoload: `Game` (`game.gd`).
- Dev machine: Linux laptop with an RTX 3050 (hybrid GPU). Vulkan works.
- Units: 1 grid cell = 1 m, mass in kg, forces in N. **Forward is −Z**, up is +Y, right is +X.
- Physics layers: `1 world` (ground, ramps, walls), `2 props` (crates, cargo), `3 vehicles` (bit value 4).

## Project map

```
project.godot            settings: Jolt, autoload Game, layer names, main scene = garage
game.gd                  autoload Game: current blueprint, mission list (MISSIONS), save file
                         (user://save.json, best times), tier_for(), format_time(), scene switching;
                         world_state {"tasks": {id: true}} = world tasks done this run (in memory, not saved yet)
data/parts.json          PART CATALOG: every part's numbers; behaviours are keys (see below)
data/blueprints/*.json   starter vehicles (Buggy, Amphibian, Plane, Hopper, Drone, Submarine, Helicopter, Crane, Grapple Buggy, Tipper); appear in garage Load and test-map Tab
vehicle/vehicle.gd       Vehicle (RigidBody3D): thin coordinator. build() = graph -> compiler -> force model + accessories;
                         holds the controls (throttle, steer, brake, held), the battery and the public API. It IS the
                         main body (the seat's island); every other island gets its own top_level body (see #15).
                         split_at() = the Detacher: graph edges out, recompile, nothing teleports
vehicle/vehicle_graph.gd VehicleGraph: plain data, parts (stable ids) + attachment edges (strength); from_blueprint(),
                         to_blueprint(), connected_islands(), main_island(), rigid_islands() (hinges split),
                         remove_edge(), remove_part(), remove_edges_of() (the Detacher); tests/graph_test.gd
vehicle/assembly_compiler.gd  AssemblyCompiler: graph -> bodies: colliders, looks, mass, COM, inertia, float points;
                         one body per rigid island + hinge joint records; returns {parts, com, bodies, part_body,
                         left_behind, joints, nodes}. A recompile keeps every surviving piece where it is
vehicle/force_model.gd   ForceModel: the per-tick physics: power budget, wheels, propellers (+ allocator), wings, water, air.
                         Pushes on each part's own body; only the seat's island is driven
vehicle/accessories.gd   Accessories: button parts: press_button -> _activate_<behaviour>, springs, ballast, winch ropes
                         and hooks, hinge motors, detachers, grabbers (fixed six-axis joints to props; release on reset, recompile or scene exit)
                         (all four new scripts are preload()ed, no class_name)
vehicle/control_allocator.gd  shares the wanted push and turn between propellers (bounded weighted least squares);
                         preload()ed, no class_name; tested by tests/allocator_test.gd
vehicle/part_catalog.gd  PartCatalog: loads parts/blueprints JSON, saves to user://blueprints, lists files;
                         shape_boxes() (thin parts), rot_basis()/rot_count() (facings), BUTTON_BEHAVIOURS, uses_button()
vehicle/part_visuals.gd  PartVisuals: each part's look (shared by garage and test map), drawn with the Baker in the design
                         language and baked ONCE per part id + def (cached), so 60 blocks share one mesh. Moving bits are
                         their own nodes: Spinner (propellers), Coil/Foot (spring), Drum (winch). Body parts and the air
                         propeller, ducted screw and main rotor still use kit/ nodes; icon()
garage/garage.gd         garage editor (parts = Array of placed parts; part_at()/parts_in() look up cells): modes (build / remove (X) / wire (B): what a left click does), ghost placement,
                         red highlight in remove mode (with what would fall off), falling-off parts, rotate, mirror mode (M), undo, save, load gallery (photos),
                         status pictures (_update_info), missions, saving (`Game.save_slot` = the file the build came from; saving over a DIFFERENT file asks first: replace / keep both / don't, `_ask_replace`), gamepad (on-screen cursor pad_cursor goes through the same _pick() as the mouse;
                         A = pad_click() presses the button under it (button_at()); using_pad = last device, shows pad badges;
                         garage_* actions in world/input_setup.gd); UI is built in code (_build_ui). PICTURES NOT
                         WORDS: the main player is 6 and can't read yet; words go in tooltips only
garage/build_overlay.gd  helpers drawn over the build (#12): centre-of-mass ball + drop line (from AssemblyCompiler.centre_of_mass,
                         so it matches the physics), thrust arrows on propellers, the hover outline (what a right click removes),
                         and info.tippy (weight high or outside the wheels: TIPPY_SIDE / TIPPY_ENDS). garage.overlay; preload()ed
garage/ui_icon.gd        UiIcon: button pictures drawn with shapes in _draw() (build, remove, wire, rotate, ...)
garage/thumbnails.gd     Thumbnails: renders a part or blueprint in its own SubViewport, for button photos. It draws WARM_UP_FRAMES
                         frames at SUPERSAMPLE x size (no MSAA, no shadows), copies the picture into an ImageTexture (see-through
                         until then) and frees the viewport: the old render-once photo was sometimes speckled on real GPUs
garage/garage_camera.gd  orbit camera (right-drag, scroll, middle-drag, Q/E and arrows; pad: right stick, triggers zoom)
garage/garage.tscn       floor grid, light, FRONT arrow; parts go under the Build node
world/test_map.tscn      driving level: CSG ground (pond pit 4.4 m deep + boat ramps, hills, walls), jump ramp,
                         Pond (Water), crate stacks, Spawn, PondSpawn (boats start here), ChaseCamera, HUD
world/island.tscn        the open world (#74/#75): reuses main.gd; Terrain node (terrain.gd), Town (town.gd), Tasks (tasks.gd), Dock (CSG quay,
                         jetty), Bridge over the river, Spawn by the Garage (facing south to the beach), PondSpawn in the
                         sea off the beach (water-only boats); fog 0.0001, camera far 4000, shadows 120 m in 2 cascades
world/terrain.gd         island ground from a greyscale PNG (no class_name: preload it): reads data/island.json, builds one
                         HeightMapShape3D (layer world; square picture, scaled by metres_per_pixel), a mesh in 64x64 chunks
                         with vertex colours (height bands, patches, steep = rock), the Water nodes from the JSON, invisible
                         edge walls, a far sea floor; height_at(x, z); drops `on_ground` markers (Spawn) onto the ground
world/town.gd            the island's town from data/town.json (no class_name): decides WHERE things go. Roads painted on
                         the ground (draped on height_at, dashed centre line + edge lines, not colliders; "dirt": true =
                         brown track with ruts, no lamps), street lamps, fields (soil grid + NatureKit.crop rows + fence
                         with a gate), fences (posts, rails, one box collider per span), props (PropKit.spawn, named
                         <kind>_<n>, from "props": type/at/yaw/count/gap/stack),
                         buildings (via building_kit; floor level with the highest corner, walls down to the lowest;
                         "ground" in the JSON fixes it, for the quay), trees/pines/palms scattered by seed (kept off roads,
                         buildings, rivers, no_trees ovals and the Spawn-to-beach corridor x -96..-64; the rng draws are
                         the same as before the nature kit, so trunks and colliders didn't move), then bushes and rocks
                         (their own rng, no colliders). One Baker: a few vertex-coloured meshes (~360k tris); box/cylinder
                         colliders (layer world) from the kit for buildings, and for trunks. Town node must come after Terrain
world/building_kit.gd    THE BUILDING KIT (see docs/design-language.md; no class_name: preload): settings(spec) = defaults <- template
                         chain ("extends") <- the town.json line, chances (0..1) rolled from a seed made from `center`;
                         footprint(), build(baker, p, below) -> colliders [{box|cyl, xf}]. Pieces: walls (plaster, planks,
                         corrugated, stripes), plinth, corners, windows (laid out per wall/floor, clear of the door), door
                         (house, roll, barn, shop), emblem (gear, anchor, wheat), roof (gable, hip, flat, shed, barn, vault;
                         ridge "z" turns it) + chimney/solar/attic/vent/skylights/tiles; tower (chimney, silo, lighthouse),
                         crane, charger (just a flat dark mat with a thin yellow edge, no colliders, no structures: found,
                         not announced; `lightning()` draws a bolt, used by the charger's bubble), containers (exactly `count`, in columns 1-3 high; with "loose": true they come back as
                         {loose, box, xf, color} and town.gd makes each a LooseProp, look from container_look(), baked
                         once per colour). Drawn in the building's frame: floor middle at 0, front door -Z
world/loose_prop.gd      LooseProp (no class_name): a RigidBody3D prop (layer props, group "prop", `kind`): one collider
                         (setup() = box, setup_shape() = any shape), a look, floats like the cargo (lift up to `buoyancy`
                         kg, critically damped up/down so it settles; sinkers get the same drag), falls asleep.
                         start_asleep: containers yes (stacks stay stacked, group "container"), PropKit props no (settle
                         first). The Scrapyard's 13 containers (town.json "loose": true; mass 400, buoyancy 1500 in the
                         containers template); winches, springs and vehicles move them
world/prop_kit.gd        PropKit (no class_name): data/props.json kinds -> spawn(kind) a LooseProp (box, cylinder lying
                         on x or standing, or ball collider; mass, buoyancy, friction, bounce, roll_damp = angular_damp),
                         looks drawn with the Baker (draw(b, kind), baked once per kind): crate (strapped), barrel, plank,
                         beam (I-beam), big_battery, pallet, tyre, hay_bale, milk_churn, big_ball; size_of(def)
data/props.json          loose things (#60): shape/size/radius/length/axis, mass, buoyancy, friction, bounce, roll_damp, color
world/world_task.gd      WorldTask (no class_name, #63 minimal): an always-there job with a picture bubble (white disc
                         turning to face the camera, the prop's look rocking in it, a pip per thing needed), no timer.
                         deliver = `need` props of `kind` in a zone (counted every CHECK_EVERY frames: in_zone()); decor pen
                         (fence on 3 sides) or goal (frame + net, solid). gates = drive through them in order (crossing
                         each gate's plane between the posts; next one's light glows, bobbing arrow; last = first is a
                         lap); next_gate(), gates(). Done: flag up (tween), confetti (CPUParticles3D), bubble pops,
                         Game.world_state.tasks[id] = true (and a rebuilt island starts done)
world/charger.gd         a charging mat (#93; no class_name: preload): town.gd makes one per `charger` building
                         (node Town/Charger_<id>, group "charger", in the mat's frame). Each physics tick: main.vehicle's
                         origin over the mat (on_pad(); BuildingKit.charger_pad() = the whole footprint) and slower than
                         `max_speed` -> parked; charge += rate·delta up to charge_capacity (charging). Looks that change:
                         a thin edge strip (faint idle, brighter while charging), a few sparkles drifting up off it, and a
                         bubble with a 5-bar battery shown ONLY while parked (fills with `fraction`, blinks green when full).
                         Aaron wants them discreet: no posts, roof, wires or signs. pad_transform(), pad_half(). Five mats
                         (14 x 14 m, for big builds) in town.json: garage, farm, harbor, scrapyard, airstrip. No dock mat yet
world/tasks.gd           the island's Tasks node: one WorldTask per line of data/tasks.json; task(id)
data/tasks.json          the Farm's three tasks: farm_hay (3 hay bales -> pen by the barn), farm_ball (big ball -> goal at
                         the west end of the Build Field), farm_race (8 gates round the pond on the dirt track)
data/buildings.json      building TEMPLATES: defaults + one block per type (house, cottage, shop, workshop, shed, barn,
                         hut, tower, lighthouse, crane, containers, bridge, charger: size [w, d], rate, max_speed, pad_top).
                         The roof's SHAPE is `roof_type`; `roof` is its
                         colour. bridge: size [width, length], deck runs towards `face`, deck top at `ground`, piers down
world/nature_kit.gd      THE NATURE KIT (no class_name): tree (+ birch), pine, palm, bush, rock, crop (wheat, cabbage, corn),
                         each from data/nature.json and a seed (same seed = same plant)
data/nature.json         plant numbers: colours (shade, sun), sizes, crown balls, pine layers, palm fronds, bush/rock count+seed
kit/baker.gd             THE BAKER (no class_name): shape toolbox shared by parts, buildings and plants: box, rbox, cyl, cone,
                         lathe, blob, slab, tri/quad/poly, bolt, socket, hardpoint; push()/pop() frames; shapes go into
                         one list per finish (and per tile_size square when set: the town, see Performance) (paint, metal, glass, glow; greys -> metal unless auto_metal = false), commit()
                         = one ArrayMesh each with vertex colours and the material ON THE MESH (not material_override,
                         so the garage's red highlight can be cleared); meshes made by add_cached() are cached by key
data/town.json           town layout: roads (points or loop; "dirt": true), lamp spacing, buildings (type = a template, center,
                         size, face/yaw, colours, any template key), fields, fences, props, trees (count, seed, palms),
                         no_trees ovals. The Farm (#24): barn, silos, tool shed, three fields, the dirt track round the
                         pond, a dirt track to the brook bridge, and its props (hay, ball, churns, pallets, crates, battery,
                         barrels, tyres, planks, beam). Adding roads, fields and props moved some trees (the scatter
                         re-draws past them); the island tests still pass
world/island/heightmap.png  512x512 greyscale, black = lowest, white = highest (sea level = grey 64); a kid can repaint it
data/island.json         island numbers: heightmap, metres_per_pixel (2.5 = 1.28 km), lowest/highest, smoothing passes,
                         colours by height, colour patches, waters (sea 8 km, 11 river pieces written by make_island_eroded.py,
                         farm pond, FarmBrook_1/2 in the valley east of the Build Field (hand-placed): center, size, level, yaw)
tools/make_island.py     Python (numpy, Pillow) that made the first heightmap from the World v1 map: coastline polygon
                         (cliff/beach edges), peaks, switchback road, quarry, harbour, Basin, islands; digs river beds under
                         the JSON's waters (those with a depth). Re-running overwrites the PNG. tools/ has a .gdignore
tools/make_island_eroded.py  makes the CURRENT heightmap (numpy, scipy, Pillow, numba; ~2 min): make_island.py's shapes
                         as the target, plus noise carved by a landscape-evolution model (stream-power erosion + hillslope
                         diffusion at 1024 px), detail kept off roads, buildings and beaches, then make_island.py's features
                         put back. Its RIVER list (tarn -> cascades -> falls pool -> meanders -> estuary) carves the channel
                         and writes the river's water rectangles into island.json (River* lines). Same --seed = same
                         picture (seed 1 is the committed one). Plain make_island.py would now lose the winding river
world/main.gd            test-map (and island) controller: spawns the vehicle(s), reads input, HUD, adds the mission
world/water.gd           Water: group "water", depth_at(point); node sits AT the surface
world/input_setup.gd     all input actions, defined in code (keyboard + gamepad). Keys are bound by physical position, so
                         the number pad's arrows are bound explicitly (KEY_KP_8/2/4/6) next to the arrow keys; tests/input_test.gd
world/crate*.{tscn,gd}   pushable crates (layer props) and the pyramid builder
camera/chase_camera.gd   follow camera (uses get_global_transform_interpolated); player orbit (Q/E, right stick X)
                         and tilt (Shift+W/S, right stick Y; main.gd zeroes throttle while Shift is held), C resets
missions/delivery_mission.gd  DeliveryMission: needs Start (Marker3D), Cargo (RigidBody3D), Goal (Area3D)
                              children; timer starts on first throttle; medals; T restarts
missions/special_delivery.tscn  the first mission (route around or across the pond)
missions/cargo.{gd,tscn} floating cargo crate (own simple buoyancy)
kit/kit.gd               Kit: the DESIGN KIT, the concept-art look built in code: palette (colour = job),
                         bolt/socket/hardpoint details, and parts (block, beam, truss, plate, wheel, pontoon,
                         propeller, ducted fan, engine, wing, fin, tank, seat, dome, porthole, lamp); looks only
kit/kit_mesh.gd          KitMesh: mesh builders: rounded_box, lathe (spun outline), loft (swept outline), airfoil
kit/platforms.gd         Platforms: rover, submarine, plane, helicopter, boat, snapped together from Kit parts
                         (looks only), plus BODY_SIZES/body(): the grid-fitted body parts (sub_hull, fuselage,
                         heli_cabin, tail_boom) that PartVisuals uses for those garage parts
showcase/showcase.tscn   shows every kit part and platform (F6; Space jumps between them); presets showcase_*
showcase/buildings.tscn  the building catalogue: one of every building template and plant with names (F6); presets buildings_*
showcase/props.tscn      every prop kind on land and dropped in a pool (F6); presets props_*; tests/props_test.gd loads it
docs/design-language.md  the design language: the rules (chunky, soft edges, bolted, colour = job, pictures not words) and how
                         to make buildings, plants and part looks with the kits
tests/                   headless/xvfb test scripts (see Testing)
tests/blueprints/        test-only vehicles (grabber_buggy.json = button-1 claw pickup/release/lifecycle regression, forklift.json = pusher with forks, carrier.json = 2×2 tray bed, plate_deck.json = seat/motor/block sitting on plates, six_propellers.json = power-budget test, air_sled/water_sled.json = airprop test, buggy_battery.json = buggy + Battery, winged_buggy.json = jump test, drone_wd.json = drone with unwired lift rotors, button_sled.json = air sled with its propeller on button 1, tail_rotor_buggy.json = buggy + tail boom + sideways air propeller, tail_rotor_wired.json = the same with the propeller on button 1, middle_prop_buggy.json = buggy + sideways propeller over its middle, tractor.json = buggy towing a trailer on a Detacher, bare_sub.json = a Submarine Hull with its screw mount free, monster_truck.json = the Dumper without its bed, with 7 motors and 4 Batteries: wheelie/lean/side regression)
tests/screenshot_presets.json  named camera presets for tests/screenshot.gd (see Visual review)
docs/spec/               game-mechanics.md (design reference + figures), architecture.md (target architecture)
docs/concept-art/        mood boards and part ideas (art direction, colour coding); inspiration, not specs
docs/getting-started.md  player/dev guide: install, controls, garage, missions, editing parts/maps
docs/implementation-plan.md  roadmap; each item links to a GitHub issue
docs/.gdignore           keeps Godot from importing docs/
```

## How the game flows

`garage` → **G** / Test Drive calls `Game.test_drive(bp)`. A mission button calls `Game.start_mission(bp, id)`. Both load `world/test_map.tscn`. The island button (blue, next to Test Drive) calls `Game.test_drive(bp, Game.ISLAND_SCENE)`. Test Drive stays on the test map for now: the drive tests and missions are tuned for it.

- With `Game.mission_scene` set, `main.gd` instances the mission, moves Spawn to the mission's `Start`, and drives only the garage build.
- Without it, Tab cycles: the garage build, then the starter blueprints, then saved ones.
- **G** returns to the garage with the build kept in `Game.blueprint`.

## Data formats

**Blueprint:** `{"name": "...", "parts": [{"part": "block", "pos": [x, y, z], "rot": 0-5, "button": 1-3}]}`.
- `rot` 0-23 = facing + 6 × roll. Facing 0-3 is a yaw in 90° steps, 4 points the part's forward (−Z) down, 5 up; roll 0-3 then turns it round its own Z (rot 6 = a wing on its edge, a rudder). `PartCatalog.rot_basis()` turns it into a Basis, `rot_index()` goes back, `turned(rot, axis)` adds a quarter turn. Every part can use all 24 except wheels (always 0). Old 0-5 values mean the same as before.
- `button` (optional, saved only when set) wires the part to accessory button 1-3. Press parts (`PartCatalog.BUTTON_BEHAVIOURS`, e.g. spring) fire once per press and do nothing unwired (`needs_button`). Hold parts (`HOLD_BEHAVIOURS`: thrust, wheel) ignore W/S once wired and run flat out while the button is held (`uses_button` = either).
- The garage builds only at y ≥ 0, within ±12 cells, with at most 60 parts, and every part must touch another.
- **Grid model** (helpers in `PartCatalog`): a cell holds one full part plus thin parts (`"thin": true`) on its faces. `thin_face(def, rot)` = the face the shape leans to (plate: down); `slots()` = `Vector4i(x, y, z, side)`, and no two parts share a slot. A block on a plate is in the plate's own cell (overlapping its slab); the plate's look is shrunk by `PartVisuals.TUCKED_SCALE` so it doesn't z-fight. `footprint: [x, y, z]` makes a part fill several cells from its `pos`, turned by `rot` (`cells()`); the twin's anchor in mirror mode comes from `garage.mirror_of()`.
- **Touching** = real shapes meet face to face or overlap (`grid_boxes()`, `boxes_touch()`; edges and corners don't count). `main_group(placed, loose)` flood-fills from the seat (no seat: biggest group). The garage drops parts that lose their link when you remove one (`remove_part`); the vehicle leaves behind parts outside `VehicleGraph.main_island()` (the same rule as `main_group(..., loose = true)`), where `loose` uses whole cells so blueprints from before this rule (a block one cell above a plate) stay in one piece.
- JSON numbers load as floats, so wrap them in `int()` for grid cells.
- **Mounts** (#77): fixed attach points on body parts that aren't on the grid (the middle of the sub's tail is between two cells). A body lists `mounts: [{name, at, rot, accepts}]` (`at` in metres in the body's model frame: centred on the footprint, bottom at 0; `PartCatalog.model_origin()` turns that into the anchor cell's frame, and `PartVisuals` uses it too). A mounted part is saved as `{"part", "pos": <the body's anchor cell>, "mount": name}` (rot ignored). It takes one slot (side `MOUNT_SIDE` + a hash of the mount name in the body's cell) and no grid cells (`parts_in` skips it; `grid_boxes` is empty), and is joined to its body by `mounted_on()` (in `parts_linked`/`main_group`, and as a `mount_edges` edge in `VehicleGraph`). Its physics place is `PartCatalog.mount_transform(body, name)` via `VehicleGraph.transform_of()`. `mount_only: true` parts (`ducted_screw`) only go on mounts. Garage: `free_mounts(id)`, `body_at(cell)`, `part_on_mount()`, `build_on_mount()`, `why_not_mount()`, `mount_twin()` (a body on the mirror line is its own twin; left/right mount pairs aren't matched yet); picking a mount part shows sockets (`overlay.show_sockets`) and the ghost snaps to the one within `SOCKET_SNAP_PX` of the mouse. Later a mount edge can become a joint (#15): hinges, sliders, suspension.

**Part** (`data/parts.json`): `name`, `description` (the garage's part card, shown while hovering its button: weight, float/sink and this sentence), `mass`, `buoyancy` (kg it can hold up under water; more than its mass means it floats) and `color`. Behaviour keys:
- **Body parts** (`sub_hull` 2×2×5, `fuselage` 1×1×5, `heli_cabin` 2×2×3, `tail_boom` 1×1×3): `footprint` parts whose look comes from `Platforms.body(id)` (centred on the footprint, bottom at y = 0; `PartVisuals` shifts it onto the anchor cell). Hull, fuselage and cabin come complete (#57): each carries `seat`, `engine` and `battery` keys (the same numbers as the Seat, Electric Motor and Battery parts), so the starter Plane and Helicopter have no motor stuck on the outside. The built-ins weigh 80 kg together (one motor's worth), spread over the body's shape so nothing lists; extra Motor or Battery parts still add on top. The starter Helicopter flies on one `main_rotor` on the cabin's `rotor` mount (#77, model (0, 2.66, 0.5): the roof's middle, where four cells meet), plus a tail rotor.
- `seat: {reserve_battery}` — a vehicle needs one to drive. `reserve_battery` is charge every vehicle gets (largest seat's value; 120 = 2 minutes for one motor). Battery parts' capacities add to it.
- `engine: {force, power, battery_use}` — the **Electric Motor** (the id and key stay `engine`). Motors are summed into one budget. Total push = `min(force, power / speed)`, so power (W) sets the top speed and force (N) the standstill push. `battery_use` is charge per second at full power.
- `battery: {capacity}` — the Battery part (it used to be the Fuel Tank, id `fuel_tank`; `PartCatalog.RENAMED_PARTS` loads old saves). Capacities add up.
- `wheel: {radius, travel, grip}` — raycast suspension, plus a bump-stop cylinder collider (see Wheels).
- `thrust: {force, steer, air, water, blade, cyclic, torque}` — a propeller (`cyclic`, `torque`: see Physics model): pushes along its facing, swivels `steer`° with steering, and keeps `air` (0–1) of its force out of water and `water` (0–1, default 1) under water. `blade` is the visual blade length. Parts: `propeller` (Water Propeller: air 0, water 1) and `air_propeller` (air 1, water 0.3; kit propeller look, its `Spinner` is nested, so the vehicle uses `find_child`). What each propeller does is worked out by the control allocator from where it is and which way it points (see Physics model).
- `wing: {area, lift, stall, camber}` — lift and drag from airflow (see Physics model). Two parts use it: `wing` (camber 0.6, lifts when level: for planes) and `flat_wing` (camber 0: tails, and gliding cars that must keep tyre grip).
- `ballast: {flooded_buoyancy, fill_time}` — a button part: each press toggles flooding. The part's buoyancy slides between `buoyancy` (dry) and `flooded_buoyancy` over `fill_time` s (`Accessories._run_ballast`). Parts: `ballast_tank` (300 dry, 0 flooded) and the `sub_hull` (900 dry, 100 flooded, so the 420 kg Submarine sinks at ~0.45 m/s). The starter Submarine has its hull on button 1. `needs_button` is false for a part with another job too (`PartCatalog.OTHER_JOBS`: seat, engine, ...), so an unwired hull isn't flagged as unwired.
- `spring: {impulse, kick_speed, reach, cooldown}` — a button part: kicks its foot out along its facing.
- `hinge: {anchor, axis, speed, lower_speed, torque, lower, upper, drain}` — a hold part: its edges are joints, not glue, so everything joined through it swings round the pin (see Moving parts below). `anchor` is where the pin is (metres from the cell middle, the part's own frame) and `axis` its direction; `lower`/`upper` bound the swing in degrees from the built pose. Wired to a button, the motor swings up at `speed` (rad/s) with at most `torque` (N·m) while held, using `drain` charge per second; released it comes back at `lower_speed` (0 = holds). Unwired it swings free within its limits. The pin runs left-right by default; the part's box fills the **front half** of its cell, so nothing behind it can glue on.
- `detacher: {}` — a button part (fires once per press): every joint through it lets go, so the vehicle comes apart there. The detacher itself becomes a loose body too. Reuses the split/recompile path damage (#14) will use.
- `winch: {force, rope, reel_speed, pay_speed, shoot_speed, grab_world}` — a button part with a rope and hook (#68). Parts: `winch` (lowers the hook, catches loose things only) and `grappling_hook` (shoots it at `shoot_speed`, also sticks to the ground: `grab_world`). Tap = out / let go / home; hold = reel in. See Physics model.
- Garage rotation: R turns round the vertical, T tips over (away from the camera), Y rolls (along the camera's view), each snapped to the grid. Mirror mode reflects the Basis (`mirror_rot`: flip, turn, flip back).

Optional `shape`: one box `{"size": [x,y,z], "offset": [x,y,z]}` or a list of them, in metres from the cell centre, in the part's unrotated frame (`rot` turns them, via `PartCatalog.rot_basis`). They become the vehicle colliders, the garage pick colliders and the default visual (first box in `color`, the rest darker). Mass is split over the boxes by volume × `density` (optional per box, default 1; the sub hull's keel box is 30), so the centre of mass and inertia use the real shape. Buoyancy ignores `density`. Read them with `PartCatalog.shape_boxes(def)`. `main_rotor` (mount_only, 7200 N, `blade` 4.4, `cyclic` 20) has its origin at the hub, so it pushes where the blades are (1.3 m above the starter's weight; pushing from the mast's foot, 0.64 m up, made it hang 11°). The Submarine Hull has a `screw` mount in the middle of its tail, 0.25 m below the hull's axis so the screw stays under water when surfaced (on the axis it was half out of the water and got 43% of its push). Its model's hardpoint is in the same place. The starter Submarine uses one `ducted_screw` (3600 N, twice a Water Propeller). Thin parts: `plate` (floor), `wall` (back edge), `tray` (plate + rims on back and right; four, rotated rims-out, make a 2×2 bed). Mirror mode can't mirror the tray's one-sided rim (it only rotates). Keys in `parts.json` starting with `_` are comments.

Optional `strength`: how strong the part's joints are (`VehicleGraph.DEFAULT_STRENGTH` 20000 without it; an edge takes the weaker of its two parts). Nothing reads it yet; damage (#14) will.

A part with no special look renders as a cube, so new parts need no code unless they need a new behaviour.

## Physics model (vehicle/force_model.gd and friends)

The vehicle core is split as in `docs/spec/architecture.md` (#13): `VehicleGraph` (parts + edges) → `AssemblyCompiler` (bodies) → `ForceModel` (per-tick forces) and `Accessories` (button parts), with `Vehicle` tying them together. The split changed no numbers: every drive trajectory matched the old single file exactly.

- **Compile** (`assembly_compiler.gd`): all parts become box colliders (except wheels), one per `shape` box (a whole cell by default). Mass, centre of mass (custom) and diagonal inertia are summed from the boxes. The vehicle is shifted so its origin sits under the centre of mass horizontally.
- **Moving parts (#15).** Parts joined through a **Hinge** aren't glued: `VehicleGraph.rigid_islands()` groups the parts that move as one piece (hinge edges are joints, not glue; each hinge belongs to the island it sits on — the seat's if it touches it), and the compiler makes **one RigidBody3D per island**, the seat's island being the Vehicle itself. Extra bodies are `top_level` children that ride along until the vehicle is placed in the world (`Vehicle._ready` flips them). Each hinge between two islands becomes a `HingeJoint3D` (`Vehicle._create_joints`): the pin is the hinge part's `anchor`/`axis`, the limits its `lower`/`upper` degrees. Jolt gotchas, measured with a probe: the hinge axis is the joint node's **local Z**, and the engine measures the angle the opposite way round to the swinging body, so limits are set as `(-hi, -lo)`. Godot's hinge has **no motor**, so `Accessories._run_hinges` drives one with torque on both bodies (a velocity servo clamped to `torque`): held button = raise at `speed`, released = lower at `lower_speed` (0 = brake). Which way is "up" is worked out per joint from which side the swinging weight sits (`raise`).
  - **The Detacher** (`Vehicle.split_at`, called at the end of `Accessories.step` so nothing is freed mid-tick) removes the part's graph edges and recompiles with `drop_loose = false`: every new island becomes a body at exactly its old pose, moving the way the old piece moved (`AssemblyCompiler._new_body`/`_start_moving`), so nothing teleports. Unchanged islands keep their bodies (a tray keeps swinging through a split elsewhere); bodies remember their grid shift (`SHIFT_META`) and part list (`GIDS_META`) for that. A piece that falls below y = −30 is dropped from the graph instead.
  - **Only the seat's island is driven**: wheels on other bodies keep their suspension, rolling resistance and park hold (a trailer still rolls and stands still) but get no W/S, brake or steering; propellers there don't push; engines and seats there don't count. Wings, buoyancy and water/air drag run per body. The battery sums parts on the main body or joined to it through hinges.
  - Tests: `tipper tip` (a tray lifts past 30°, stays under its limit, comes back down, vehicle upright > 0.8), `tractor detach` (1 body → 3 on press, the trailer stops being driven), plus `tests/graph_test.gd` (islands, joints, splits).
- **Power budget:** each tick the total push is shared by the consumers: every grounded wheel (weight 1, but at most `WHEEL_SHARE_MOST` = 2 fair shares, a fair share being the budget ÷ every driven wheel, grounded or not) and every propeller (weight `lerp(air, water, submerged)`). Push opposite to motion (reverse to brake) gets the full `force`. Test: `amphibian power` (6 propellers on one engine must be < 1.5× faster than 2).
- **Wheels:** a ray from the mount, masked to `LAYER_WORLD` only, so wheels never climb onto crates. Each wheel knows its `body` (a detached trailer's wheels still carry it) and whether it's `driven` (on the seat's island).
  - Self-tuning spring and damper, one set per body. Matching wheels share the weight equally. A body that mixes tyre sizes (the Farm Tractor) sizes each wheel's spring for the weight it actually carries (`ForceModel._wheel_loads`, from where the centre of mass sits between the wheels), so it sits level instead of squatting on the wheels nearest its weight.
  - Tyre force (drive + rolling resistance + side grip) is clamped to `load * grip`, and **applied at axle height** to avoid wheelies and flips.
  - Wheels in front of the centre of mass steer. Steering lock shrinks with speed.
  - **The ray tips with the body** (it points out of the body's bottom). It gets longer as the body tips (`reach = 0.5 + travel + radius / up·Y`, up to `TILT_MOST`, ~70°), and the distance is worked out from where the round tyre touches: `_ground_distance` (flat ground under the middle ray, `slide = ((mount − P)·n − r_eff) / (up·n)`) and `_edge_distance` (a curb probe's hit is a point on the tyre's circle). Level on level ground both give exactly the old numbers. A hit further than `radius + travel` doesn't count (the tyre hangs above it). Before this, a fixed-length ray let go of the ground at ~32° of wheelie, the truck fell back on its springs and they slammed the nose down.
  - **Wheelie limiter** (`_wheelie_fade`): when the nose (measured against the middle ray's ground normal, so hills don't count; the tail when reversing) is about to pass `WHEELIE_MOST` (45°) within `WHEELIE_LOOKAHEAD` (0.4 s) at its current pitch rate, that wheel's push eases out (`WHEELIE_EASE`), and back in once the nose is below `WHEELIE_DOWN` (35°). Without it the tyres holding on all the way up flipped the Monster Truck onto its roof every launch; a smooth fade instead made it balance on its back wheels at ~41° (its balance point) and crawl.
  - **One-wheel cap** (`WHEEL_SHARE_MOST`): with only one tyre on the ground it used to get the whole budget (4 shares on a 4-wheeler), push that one side and steer the truck over onto its side ("lean, then pull into the ground"). Two wheels on the ground (a wheelie) still get 2 shares each, as before.
  - Wheel footprints reserve clearance on the grid. Each wheel also gets a **cylinder collider** (`AssemblyCompiler._add_to_body`, radius = tyre radius, height = `width`, default `PartVisuals.WHEEL_WIDTH`) at the mount, i.e. where the tyre sits with the spring fully squashed: driving it never touches the ground, but it's the bump stop on a hard landing and what the vehicle rests on when on its side (tyres used to sink 1.7 m into the ground). It adds no mass (mass/COM/inertia come from the boxes) and, being on the vehicle body, can push props. `PartCatalog.wheel_origin(def) = (footprint - 1) / 2` is the axle offset from the anchor cell (all three axes). `PartVisuals.create()` wraps an axle-centred `Tyre` in a grid-anchored root for garage/showcase; AssemblyCompiler extracts `Tyre` and positions it in body coordinates. ForceModel uses the same offset for rays, steering, suspension animation and axle-height tyre forces. The garage's tippy helper also uses axle centres. Wheels remain rot 0; `mirror_of()` reflects their whole footprints.
  - Springs/dampers tune **per wheel's travel**, with equal nominal load per body wheel. Wheels with `wheel.curb_probes` sample extra rays along their circular leading/trailing edges (fractions of radius listed in `parts.json`, default none; big/huge use 45% / 80%); circle sag adjusts the effective suspension distance, keeping flat-ground ride height unchanged. This reaches curbs before the centre ray. Rays still see only world geometry, not props. Size does not change motor gearing or force; mass and grip do. All tuneable tyre sizes/travel/grip live in `parts.json`.
  - **Diff lock** (`engine.diff_lock`, only the `tractor_cab` has it; `ForceModel._share_traction`): the budget starts shared equally, then push an axle (wheels on one body at the same z) can't grip (more than last tick's Σ load × grip) moves to axles pushing the same way that have grip to spare. Left/right on an axle stay equal, and the total never changes. Without a diff lock nothing changes: turned on for every vehicle, `mixed_wheel_buggy turn` rolled over (more usable push, faster into the turn) and moving push left/right changed cornering. With it, `tractor haul` gets ~105 m instead of 79 m.
  - Starters: `tractor.json` (Farm Tractor, ~1000 kg: the 2×2×3 `tractor_cab` (780 kg; its bonnet is a dense collider box, the iron engine block and front weight, so about half the weight is on the front tyres; built-ins 16000 N, 45 kW, diff lock), small front / big rear tyres, tow hitch using detacher on button 1, a Grappling Hook on the cab's centred rear `hook` mount on button 2, shooting backwards). `dumper.json` (huge tyres + tipper tray).
  - Tractor hauling: the Grappling Hook's rope holds 14000 N. Island `tractor haul` hooks the bottom container of a 3-high Scrapyard stack (Container0) and drags the stack about 100 m in 25 s at ~16 km/h; `tractor river` hooks a single one, hauls it up the west ramp (13 m), over the rim, round two trees and down into the river, where it floats (~47 s). The stack's bottom breaks loose at ~7500 N and slides at ~7000 N (measured). `farm_tractor drag` is the quick flat-ground version. The old `tests/blueprints/tractor.json` remains the separate detacher/trailer regression. Drive alias `farm_tractor` selects the new starter; `tractor` retains that old fixture.
  - Wheel regressions: `monster_truck wheelie` (big wheelie 30–70°, no slam: nose-down < 2.5 rad/s, drives off > 100 m), `monster_truck nudge` (a 1 s steer at ~70 km/h leans it < 25° and doesn't keep turning it), `monster_truck side` (on its side, tyres rest on the ground), `farm_tractor straight/turn`, `mixed_wheel_buggy turn`, `big_wheel_buggy step` versus `buggy step` (same 65 cm square curb, ~10 km/h), `dumper straight/turn/tip`; island `tractor race` drives every Farm gate at 18 km/h, plus both new starters' `reach` checks. Grid and garage tests cover wheel clearance, axle placement and mirrored footprint cells. Kit tests enforce 3,500 triangles for the small wheel and 6,500 for each large wheel (footprints no longer skip wheel budgets).
- **Commands:** each wheel and propeller gets a `command` (-1..1) per tick from `ForceModel._command()`: `throttle`, or 1/0 from `held[button]` if wired. Only consumers with a non-zero command share the budget.
- **Propellers:** their power share × command, capped at `thrust.force × lerp(air, water, submerged)`, at the propeller's position. Off-centre thrust therefore turns the vehicle. Ones facing along the ground swivel round the vehicle's up when steering (direction flips for propellers in front of the centre of mass); see `_aim_propeller`.
- **Propeller control allocation** (`vehicle/control_allocator.gd`, `_run_propellers` in `force_model.gd`; #55). Propellers have no labels (no "tail rotor", no "lift rotor"). Every tick each one becomes a **column** of the allocation matrix `B` (6 × n): one newton of its push gives force `d_i` and torque `r_i × d_i`, where `d_i` is the way it points after aiming and `r_i` runs from the centre of mass to it, both in the vehicle's frame. The vehicle builds a wanted force and torque `w` and solves for the pushes `u` that minimise `Σ_r W_r·(B_r·u − w_r)² + λ·Σ_i ((u_i − p_i)/cap_i)²` with `−cap_i ≤ u_i ≤ cap_i` (`cap_i = force × grip`). It's a bounded weighted least-squares solve (clamp-and-re-solve active set, n ≤ ~12). `p_i` is the preferred push, `λ = ALLOC_LAMBDA`.
  - **Rows**, normalised so a weight means the same for any vehicle (force ÷ m·g, torque ÷ m·g·1 m), in priority order: level (roll Tx and pitch Tz, `W_LEVEL` 100) > height (Fy along the vehicle's up, `W_HEIGHT` 10) = no extra sideways shove (Fx, `W_SIDE` 10) > turn (Ty, `W_TURN` 1) = forward (Fz, `W_FORWARD` 1). When the propellers can't do everything, the low rows give way first. The sideways row is what stops a propeller at the middle being used to turn: it would make almost no turn and a lot of sideways shove. Driving, the sideways row wants the sideways push the steering swivel already makes (`Σ p_i·d_i.x`), so boats still steer with their swivel and only *extra* shove counts against turning. Hovering, it wants 0.
  - **One turn controller:** `err = steer·TURN_RATE − spin`. Reversing (driving, throttle < 0) flips both the wanted turn and the tilt, so holding A while backing up swings the nose right, like a car or a boat with a swivelled propeller pushing backwards. (Without the flip the solve turned the sub's screw round to push forwards, which gave the left turn asked for: it drove forwards. Test: `submarine reverse`.) The turn row wants `inertia.y · YAW_GAIN · err` (`YAW_GAIN` 12, tuned so the tail-rotor buggy turns about as fast as before against its tyres), and the aim tilt uses `clamp(err·TURN_GAIN, −1, 1)`. The tilt angle is exact (`asin`), so a 30° `steer` tips 30°, as the old swivel did.
  - **Aiming** (not classifying): each propeller tilts towards the tangential direction round the centre of mass (`up × r`) by `steer°` (thrust.steer) × the turn amount. That's the old outboard swivel for propellers along the ground, and the drone's sideways tilt for ones pointing up. One pointing along that direction already (a tail rotor) or at the middle doesn't move. (Propellers only tilt to turn; flying about leans the whole vehicle, below.)
  - **Two modes** (option B in the #51 review, because cars, boats and planes must keep their numbers):
    - **Drive** (default). Forward row on, with `w = Σ p_i·d_i·fwd`. `p_i` = its share of the power budget × throttle × `d_i·fwd`, so a propeller only "wants" the forward part of its push (one pointing sideways or up wants nothing). The turn and sideways rows are on **only while steering**. So with A/D let go, every propeller takes exactly `p_i`, which is the old shared-budget behaviour: `amphibian power`, `plane fly`, `buggy airprop` and `button_sled hold` are unchanged, and off-centre thrust still turns you. While steering, a propeller on a boom does the turning, and twin propellers also push unevenly. Budget weights: a propeller counts `grip·|d·fwd|` while throttle is down.
    - **Hover**: once armed (first W, or a wired propeller's button) **and** the propellers can hold the weight up (`Σ cap_i·|d_i·up| ≥ m·g`). All rows are on; the turn row holds heading when A/D are let go. Height: W/S target ±`CLIMB_SPEED`, 0 = hover. If any propeller is wired, its button is the height control (held = climb, let go = sink at half speed) and W/S fly forwards/back. Level is a PD torque (`LEVEL_GAIN`, `LEVEL_DAMPING`) scaled by inertia, towards a **leaning** target: `Vehicle.fly` (x = right, y = forwards, −1..1; the arrow keys / left stick Y / D-pad, actions `fly_*`, set by `main.gd`) gives a wanted ground speed (`FLY_SPEED`), and the target up tips by `(wanted − actual) × MOVE_GAIN`, capped at `MAX_LEAN` (12°). So it leans to fly about, and with no arrows leans against drift and holds position (the helicopter's hover drift went from 0.56 m to 0.01 m in 2.5 s). Not hovering, `main.gd` adds `fly` to throttle and steer, so the arrows still drive cars. Test: `helicopter move` (forwards, right, stop, keep height). Every propeller counts `grip` in the budget.
  - **Cyclic** (#77): a propeller with `thrust.cyclic` (degrees; the Main Rotor) gets two extra **tilt columns** at right angles to its push, bounded by `tan(cyclic) × min(cap, m·g)`, and its applied force is `d·u + side` (side limited to `tan(cyclic)·|u|`; its look tilts too). It sits above the COM, so tilting makes the levelling torque: how ONE rotor keeps level. Then, hovering, the level rows keep `_cyclic_arm` (COM → cyclic rotors, thrust-weighted) upright instead of the body's up, so the body hangs a little tilted with the rotor over its weight (keeping the body flat needed constant tilt and it drifted 19 m in 2.5 s). Leaning to fly about (below) needs a big levelling torque on a long helicopter; at 12° of cyclic it saturated and the solve took it out of lift (it dropped 3 m), so the Main Rotor has 20°. Vehicles without cyclic get no extra columns and none of this, so their numbers are unchanged. Tests: `allocator_test` (`_cyclic_levels`), `helicopter lift` (now also: hover drift < 1.5 m).
  - **Helicopter feel** (#83). Measured with `tests/flight_log.gd` + `tests/plot_flight.py` (see `docs/analysis/helicopter-flight-*.png`):
    - **Torque reaction:** `thrust.torque` (metres; the Main Rotor has 0.25) adds `−torque·d` to that propeller's torque rows and pushes `−torque·d·u` on the body. The solve cancels it with the tail rotor, which therefore always pushes (≈ 200 N hovering). Drones have none (paired rotors).
    - **Yaw drag:** hovering, the body gets `−I.y·YAW_DRAG·spin` round its up, and the turn row adds the same amount as a feed-forward, so a steady turn needs a steady tail push (before, the tail rotor fell to 0 N mid-turn). Hovering, the turn row's weight is × `HOVER_TURN_WEIGHT`.
    - **Leaning against the tail rotor:** the tail rotor's sideways push made a cyclic helicopter drift (P-only speed hold). `_shove` (the non-cyclic propellers' horizontal push, smoothed over `SHOVE_TIME`; tick-by-tick it made the tail rotor shudder ±1800 N) is subtracted from the lean target. Only vehicles with cyclic rotors.
    - **Turn limit at speed:** hovering, the wanted turn rate is capped at `TURN_LEAN_SHARE·g·tan(MAX_LEAN) / ground speed` (`turn_wanted`), so turning while flying forwards follows the nose (skid ≈ 10°, was 50°+).
    - **Rotor looks:** hovering and powered, spinners turn at `ROTOR_SPIN` (in the way they last pushed), not at a speed set by their push.
    - Tests: `helicopter steady` (the tail rotor keeps pushing in a hover turn; turning while flying forwards skids < 30°).
  - **Wired propellers:** in drive mode they're the pilot's: they run at their budget share while held, they aren't in the solve, and their turn is subtracted from the turn row, so the others balance it while steering. In hover mode they're flown by the solve like the rest, with their button as the height control. That's what keeps the Drone starter (all four rotors on button 1) level.
  - **Power:** the propellers' total `Σ|u_i|` is limited to whatever the wheels didn't use of the budget (scaled down evenly if over). A tail rotor shares the motor with the wheels.
  - **Tests:** `tests/allocator_test.gd` (the maths, headless, under 1 s); `tail_rotor_buggy tail`, `tail_rotor_wired tailbutton`, `middle_prop_buggy middle` (a sideways propeller at the middle doesn't spin it), `helicopter lift` (climb, hover, turn both ways), `helicopter move` (arrows fly it about), `drone_wd hover`, `drone drone`, plus the unchanged ones above.
- **Wings:** per wing, from the point velocity (linear + ω × r). α = angle between the airflow and the wing plane (the wing's up is its normal; yaw `rot` doesn't matter). `Cl = camber + WING_SLOPE·α` up to `stall`, then `WING_STALLED·sin 2α`; `Cd = WING_DRAG + WING_INDUCED·Cl² + sin²α`. Force `½·AIR_DENSITY·v²·area` × (Cl perpendicular to the flow, Cd against it) × (1 − submerged), at the wing's position.
  - `AIR_DENSITY` is 10, not 1.2: game air is thick so 400 kg wooden planes take off at about 15 m/s.
  - Pitch stability comes from geometry: flat wings well behind the centre of mass act as a tail. A cambered wing ahead of the COM with no tail pitches up and stalls.
  - Cambered wings on a car unload the tyres on flat ground, so it loses drive (that's why `winged_buggy` uses flat wings).
  - **Flying (the plane's flight computer, #84):** `ForceModel.flying` (`Vehicle.flying`) is on while no driven wheel is on the ground and the curved wings, flat, could hold up `FLY_SHARE` of the weight (`Σ ½ρv²·area·lift·camber`; off below `LAND_SHARE`). Flat wings don't count, so a finned car off a ramp isn't flying. While flying:
    - **Control surfaces:** every wing on the main body becomes an allocator column: one newton more lift along its lift direction, at its position (`_fly_surfaces`), bounded by `q·SURFACE_LIFT·lift`. Nothing is labelled: wings far out act as ailerons, the tail as the elevator, a wing on its edge as the rudder. Rows: TX (pitch), TY (yaw), TZ (roll), weight 1; the force rows have 0.01 so it twists rather than lifting everything. `wg.flap` (−1..1) is what it did.
    - **Roll:** bank to `steer × BANK_ANGLE` (+ = left wing down), PD (`ROLL_GAIN`, `ROLL_DAMPING`); let go = wings level.
    - **Pitch:** a climb-rate target: arrows (`fly.y`; up = nose down, like a stick) at `PLANE_CLIMB`, else back to `hold_height` (set to the take-off height + `TAKEOFF_CLIMB` when it starts flying, and to the current height while an arrow is held). Flight-path-angle error → PD + learned trim (`PITCH_GAIN`, `PITCH_DAMPING`, `PITCH_TRIM`, `TRIM_MOST`). The gains are big because the tail's own pitch stiffness (≈ 180 kN·m/rad) fights the elevator; at 6/s² it barely moved and the plane zoomed to 95 m. Below `SAFE_SPEED` it won't climb.
    - **Yaw:** the rudder holds sideslip near 0 (`SLIP_GAIN`) and the yaw rate at the coordinated `g·sin(bank)/v` (`YAW_DAMPING`).
    - **Propellers don't steer:** `_run_propellers` keeps the turn rows off while flying, so they only push (the old turn reversed one propeller to −1800 N and the plane skidded and crashed). On the ground they still steer as before. `main.gd` doesn't add the up/down arrows to the throttle while flying.
    - Tests: `plane fly` (takes off, levels off < 20 m, flying level at the end), `plane bank` (A banks 20–45°, turns, sideslip < 10°, height within 4 m, wings level after), `plane climb` (arrows climb and dive, letting go holds height). Every car and boat trajectory is unchanged tick for tick.
  - Planes use `air_propeller` (air 1, water 0.3) for push in the air. Godot's default linear damping (0.1/s) is a hidden drag of about 600 N at flying speed.
- **Water:** per part, `submerged_at(point, height)` gives buoyancy at the part's centre of mass, scaled by its shape's height, plus directional drag: strong vertically, strong sideways (keel effect), weak forwards.
  - Multi-cell parts are sampled in `FLOAT_STEP` (0.5 m) blocks over their shape boxes (`p.floats`), each with its volume share of buoyancy and drag × cells. One point per cell wasn't enough: a 2-wide hull rolled over. One-cell parts are unchanged.
- Vehicle bodies have friction 0.2, so pushed objects slide off them. That includes cargo on a flat plate (it slides off on the first turn); trays hold it with their rims. Air drag is quadratic.
- **Battery:** `charge` drains by `battery_use × engine_load × delta` (`Vehicle._drain_battery`). `engine_load` (0–1) = delivered push × max(speed, knee) / `engine_power`, where delivered push is what grounded wheels and propellers actually got from the budget and knee = `power / force`. So full throttle on the road uses `battery_use`/s, but airborne wheels or a water propeller on land use nothing. At 0 charge there's no push. `Vehicle.battery_for(defs)` sums the numbers and the garage uses it too. A new Vehicle starts fully charged, so respawn, restart and garage all recharge.
- **Accessory buttons:** `main.gd` sets `vehicle.held[n]` every tick (for hold parts) and edge-detects `accessory_1..3` (keys 1/2/3, pad A/X/B) to call `vehicle.press_button(n)`. The next physics tick calls `Accessories._activate_<behaviour>(part)` for each wired part. A new button part = add its behaviour to `PartCatalog.BUTTON_BEHAVIOURS` and write that function.
- **Spring:** a ray along its facing (reach past the cell face, excluding itself). On a hit, the vehicle gets `−facing × impulse` at the part. A RigidBody hit gets `+facing × impulse`, capped at `mass × kick_speed` so light crates don't fly off at 100 m/s. Then a cooldown; the `Foot`/`Coil` visual stretches out and back.
- **Winches** (`Accessories._run_winches`): each `winch` part owns a hook (a free `RigidBody3D`, `top_level`, collision exception with the vehicle, layer props) and a rope mesh. State `home` (hook frozen on the part's front face, `anchor`), `out` (hook free on the rope) or `latched` (hook frozen on its `target` RigidBody at `target_local`, or on the ground at `world_point`). Tap vs hold is decided by how long `held[button]` stays down (`TAP_TIME`): `_activate_winch` only starts the timer. The rope is a force, not a joint: when the anchor-to-end distance is longer than `length`, a critically damped spring (`ROPE_HZ`, scaled by the two bodies' reduced mass) pulls the vehicle and the far end together, capped at `force` (past that the winch slips and pays out). After letting go, the hook ignores what it held until it stops touching it. Reeling needs charge. Reset (R) brings hooks home; respawn/Tab/garage free them with the vehicle. Tests: `crane winch`, `grapple_buggy grapple`.
- **Parking hold:** a wheel with no command brakes like a light handbrake while the whole vehicle creeps forwards or backwards slower than `PARK_SPEED` (turning on the spot is left alone, for tail rotors). The suspension pushes along the body's up (that's its anti-roll: pushing along the ground normal made the buggy flip in `turn`), so without the hold a nose-heavy vehicle like the Crane crept forwards when parked.
- **Spawning:** in free driving, `main.gd` starts a vehicle at `PondSpawn` (the pond corner nearest the start) when `Vehicle.water_only()`: no wheels, and every propeller has `air` 0, so it couldn't move on land. Everything else, and every mission, uses `Spawn`. Test: `submarine launch`.
- **R** flips upright (in `_integrate_forces`): 2 m up, facing the same way flat. Every body joined to the main one through hinges (`_hinged_bodies()`, however many hinges away; not pieces a Detacher let go of) gets the same move, set with `PhysicsServer3D.body_set_state`, so a tipper's tray comes along instead of dragging the chassis onto its side. Tests: `tipper flip`, `buggy flip`. Falling below y = −30 respawns the vehicle.

## Testing

Godot isn't installed in a fresh cloud container. Download the binary, which is about 75 MB. If the proxy blocks `downloads.godotengine.org`, use the GitHub release instead:

```
mkdir -p $SCRATCH/godot && cd $SCRATCH/godot
curl -sSL -o g.zip "https://downloads.godotengine.org/?version=4.7.2&flavor=stable&slug=linux.x86_64.zip&platform=linux.64" \
  || curl -sSL -o g.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip
unzip -q g.zip && ln -sf $PWD/Godot_v4.7.2-stable_linux.x86_64 godot
```

**Run everything:** `GODOT=$SCRATCH/godot/godot tests/run_all.sh` (from the repo root).
- It imports the project, runs every drive scenario, the island scenarios, the grid, graph, input and allocator unit tests, the mission autopilot and the garage test (under `xvfb-run`) in parallel, takes about 60 s, prints `PASS`/`FAIL` per test plus a summary, and **exits non-zero if anything failed**.
- A test also fails if it times out (`TEST_TIMEOUT`, default 180 s), prints a `SCRIPT ERROR`, or never prints a `RESULT ... PASS` line.
- Logs (one per test) and garage screenshots go to `$LOG_DIR`, else `$TEST_OUTPUT_DIR`, else a temp folder; the script prints where.
- Each script also exits 1 on its own failure, so single runs are trustworthy too. A drive scenario's checks live in `_check_expectations()` in `tests/drive_test.gd`; add one there when you add a scenario, and add the scenario to `DRIVE_SCENARIOS` in `run_all.sh`.

Individual tests (run `godot --headless --path . --import` once first; it generates `.godot/` and the `*.uid` / `*.import` files):

| Test | Command (from repo root) | Needs a display? |
|---|---|---|
| Flight recorder (not a test: writes every tick to CSV for `tests/plot_flight.py`; plans `heli`, `plane`) | `godot --headless --path . --script res://tests/flight_log.gd -- <blueprint> <out.csv> <heli\|plane>`, then `python3 tests/plot_flight.py [--plane] out.csv -o out.png` (needs matplotlib) | no |
| Driving scenarios | `godot --headless --path . --script res://tests/drive_test.gd -- <buggy\|amphibian\|crane\|grapple_buggy\|forklift\|buggy_battery\|winged_buggy\|plane\|hopper\|plate_deck\|drone\|drone_wd\|button_sled\|submarine\|helicopter\|tail_rotor_buggy\|tail_rotor_wired\|middle_prop_buggy\|tipper\|tractor\|res://path.json> <arrows\|reverse\|move\|straight\|turn\|wheelie\|nudge\|side\|pond\|ramp\|push\|pyramid\|swim\|power\|airprop\|battery\|jump\|fly\|hop\|kick\|hover\|drone\|hold\|tail\|lift\|tailbutton\|middle\|winch\|grapple\|launch\|dive\|tip\|detach\|bank\|climb\|steady\|flip>` | no |
| Garage clicks (mounts: sockets glow, ghost snaps, screw goes on, removing the hull drops it, mount-only stays off the grid; build helpers: centre-of-mass ball matches the physics, thrust arrows, tippy Crane, hover outline, part card above the part bar; thin parts, wiring a spring, save/load, test drive, the island button, mirror mode, block on a plate, falling-off parts, a 1×1×3 footprint part, the Submarine Hull (cells, seat/motor, remove), every blueprint attached, gamepad: cursor, A/B/X/Y, LB/RB, A on a button, camera, badges, Start) | `xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method gl_compatibility --resolution 1280x720 --script res://tests/garage_test.gd [-- out_dir]` | yes (Xvfb) |
| Design kits (unit test: the Baker, every building template builds, has colliders, stays on its footprint, within a triangle budget; overrides, extends, more windows when wider; every plant; every prop (budget 3000, look about its collider's size, one collider on layer 2, its mass); every part has a look, keeps Spinner/Coil/Foot/Drum, blocks share one mesh, material on the mesh) | `godot --headless --path . --script res://tests/kit_test.gd` (a few seconds) | no |
| Props (showcase/props.tscn: every kind on land and in a pool for 8 s: floaters float, sinkers reach the bottom, everything on land rests on the ground, crate/plank/pallet lie flat) | `godot --headless --path . --script res://tests/props_test.gd` (about 10 s) | no |
| Control allocation (unit test: a sideways propeller at the middle vs on a boom, an impossible demand keeps level, a wired propeller's turn is balanced, rows off = preferred pushes, limits) | `godot --headless --path . --script res://tests/allocator_test.gd` (under 1 s) | no |
| Vehicle graph (unit test: edges, strength, islands, mounts, remove_edge/remove_part, to_blueprint, main island = garage's main_group for every blueprint, compiler mass/COM/colliders) | `godot --headless --path . --script res://tests/graph_test.gd` (under 1 s) | no |
| Key bindings (unit test: the arrow keys and the number pad's 8/2/4/6, with Num Lock on or off, reach the fly_* and garage_orbit_* actions; W/S/A/D) | `godot --headless --path . --script res://tests/input_test.gd` (under 1 s) | no |
| Grid rules (unit test: thin faces, footprints, touching, slots, what stays attached, every blueprint in one piece, vehicle left-behind parts) | `godot --headless --path . --script res://tests/grid_test.gd` (under 1 s) | no |
| Island | `godot --headless --path . --script res://tests/island_test.gd -- <starter\|res://path.json> <reach\|move\|swim\|dive\|climb\|props\|farm\|hay\|ball\|race\|charge\|haul\|river>`: `reach` = drive from Spawn to the beach (ground below 1 m) within 30 s; `move` = 5 m in 8 s, holding W (and 1 if a propeller is wired); `swim` = reach, then float in water 2 m deep; `dive` = the Submarine in the Basin sinks > 5 m, then blows back up; `props` = the Scrapyard's 13 loose containers are props, the stacks stand still and fall asleep, a shove slides one, one dropped in the Basin floats; `farm` = the 3 Farm tasks are there and todo, every town.json prop is there and settles; `hay` = 3 bales put in the pen -> done, flag up, bubble gone, Game.world_state set, a rebuilt island starts with it done; `ball` = an autopilot (go round behind the ball, then push) gets the big ball into the goal (~12 s); `race` = an autopilot drives the 8 gates (~39 s); `charge` = all 5 charging mats sit on the ground, parked on the Garage pad at 3% it fills to 90% within capacity·0.9/rate + 2.5 s and stops when full, reversing off stops it, driving across the pad at speed adds nothing (run_all also runs it with `buggy_battery.json`); `haul` = the Farm Tractor hooks the bottom of a 3-high container stack and drags it ≥ 60 m in 25 s, never below 10 km/h, level and straight; `river` = it hauls a container up the Scrapyard's west ramp and down into the river, where it floats; `climb` = an autopilot drives the switchback road (`CLIMB_ROUTE`, same corners as `tools/make_island.py`) to the airstrip shelf. `terrain.gd` reads the PNG file itself (the imported texture is only the fallback for exports), so a repainted or freshly pulled picture works without re-importing. `run_all.sh` runs every starter (`ISLAND_SCENARIOS`) | no |
| Mission autopilot | `godot --headless --path . --script res://tests/mission_test.gd -- res://tests/blueprints/forklift.json [out_dir]` (expect gold, about 11.7 s; screenshots need Xvfb) | no |
| Mission, carrying | same, with `-- res://tests/blueprints/carrier.json carry`: puts the crate in the trays at the start, fails if it isn't still in them at the finish (expect gold, about 9.9 s) | no |
| Screenshots | `xvfb-run ... --script res://tests/screenshot.gd -- <scene\|all> <out_dir> [preset...]` (see Visual review) | yes |

Gotchas:
- **Headless physics runs in real time.** A 10 s scenario takes about 10 s, so run scenarios in parallel or in the background.
- Exit codes are reliable: 0 = pass, 1 = a check failed. Every script prints a final `RESULT <test>: PASS|FAIL` line, and drive scenarios print each check as `  ok    ...` or `  FAIL  ...`.
- In `--script` mode, the `Game` autoload **doesn't exist at compile or `_initialize` time**. Never write `Game.` or reference types that use it (such as `DeliveryMission`) in test scripts. Use `root.get_node("Game")` on the first frame.
- GDScript can't infer types from Dictionary access. Write `var x: Vector3 = d.foo`, not `:=`.
- Container screenshots use the software Compatibility renderer, so they look washed out compared with real hardware. That's expected.
- **New `class_name` scripts break other people's checkouts** until Godot rescans: names live in `.godot/global_script_class_cache.cfg` (not in git), and running the game without the editor (`godot --path .`) never rebuilds it, so a script using the new name fails to compile (the garage showed only its floor). `run_all.sh` imports first, so tests won't catch this. In anything the main game loads, reach new scripts with `const X := preload("res://...")`, and inside the script itself use `new()`, not `MyClass.new()`. (The fix for an existing checkout is opening the editor once, or `godot --headless --path . --import`.)
- `docs/.gdignore` keeps Godot from importing docs images. Commit the generated `*.uid` and `*.import` files.

Grabber regression: `tests/drive_test.gd -- grabber_buggy grab` picks up a crate, carries it, releases it and reverses away; rejects a prop too wide for the jaws (a 2.6 m bar) with a visible slip; skips a too-wide prop nearest the jaws for a crate beside it; verifies R, deleted cargo and leaving the scene remove the joint, plus a 120 kg hay bale on a 65 kg carrier and a barrel. The grabber has no weight limit: it holds anything whose width across the jaws (its colliders' size along the claw's x) is at most `grabber.open_width` (1.8 m: hay bales and barrels fit, containers don't). `open_width`, `reach` and `slip_time` live in `data/parts.json`.

## Visual review

`tests/screenshot.gd` renders PNG screenshots of any scene from named camera presets. Use it to check UI, levels and visuals, and to attach before/after images to PRs (issues labelled `vision-required`).

```
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method gl_compatibility --resolution 1280x720 \
    --script res://tests/screenshot.gd -- <scene|all> <out_dir> [preset...]
```

- `all shots/` renders every preset into `shots/`. That folder is git-ignored, and the tool puts a `.gdignore` in any output folder inside the project, so Godot doesn't import the PNGs.
- `res://garage/garage.tscn shots/` renders only that scene's presets. If the scene has no presets, it takes one shot from the scene's own camera.
- `all shots/ pond mission_result` renders only the named presets.
- It exits non-zero and prints `FAIL` if a shot is blank (all one colour), isn't 1280×720, or names an unknown preset or action. The last line is `RESULT: PASS (n shots in <dir>)`.

Presets live in `tests/screenshot_presets.json`. Each one loads its scene fresh. The fields are:

| Field | Meaning |
|---|---|
| `name`, `scene` | Required. The output file is `<name>.png`. |
| `camera` | `{position, look_at, fov?}`. Leave it out to keep the scene's own camera, such as the chase camera following the vehicle. |
| `blueprint` | Vehicle to load (garage) or spawn first (test map). |
| `mission` | Mission scene to play in the test map. |
| `vehicle` | `{position, yaw}` (yaw in degrees): moves the spawned vehicle. |
| `hold` | Input actions held down while simulating, e.g. `["accelerate"]`. |
| `action` | Scripted action run before simulating: `deliver_cargo` (drops the mission cargo into the goal; `mission_time` sets the clock shown), `wire_mode` (garage: shows the button badges), `remove_mode` (garage: red highlight on the part at `cell`), `load_gallery` (garage: opens the load pictures), `part_card` (garage: the info card for `part`), `hover_part` (garage: the build-mode outline on the part at `cell`), `replace_question` (garage: the "replace it?" box; its temporary save is deleted at once), `pick_part` (garage: picks `part`, so a mount part's sockets glow; optional `mouse` [x, y, z] points at that spot), `gamepad` (garage: pad cursor and badges; `"wire": true` adds wire mode), `press_button` (test map: presses accessory `button` after `after` seconds), `charging` (island: parks the vehicle on charging mat `charger` (default `garage`) at `charge` (0..1) of its battery), `grabber` (test map: put a crate in the jaws, `closed: true` presses its button; `grabber_open` / `grabber_closed` presets), `winch_lift` (test map: a crate under the first winch's hook, tap its button, then hold it from `hold_after` s). |
| `seconds` | How long to simulate before the shot. |

The current presets are `garage_overview`, `garage_closeup`, `garage_carrier`, `garage_plate_deck`, `garage_plane`, `garage_submarine`, `garage_helicopter`, `garage_tail_rotor`, `garage_crane`, `garage_grapple`, `garage_wiring`, `garage_remove`, `garage_part_card`, `garage_hover`, `garage_replace`, `garage_screw_socket`, `garage_load`, `garage_gamepad`, `garage_gamepad_wiring`, `plane_flying`, `drone_flying`, `submarine_pond`, `submarine_start`, `submarine_dive`, `helicopter_lift`, `crane_lifting`, `grapple_shot`, `tipper_tipping`, `camera_orbit`, `hopper_jump`, `test_map_overview`, the island's `island_overview`, `island_spawn`, `island_town`, `island_street`, `island_shops`, `island_lighthouse`, `island_beach`, `island_dock`, `island_scrapyard`, `island_peaks`, `island_river`, `island_garage`, `island_farm`, `island_harbor`, `island_containers`, the charging mats' `charger_closeup`, `charger_chase` (both with the Buggy charging on the Garage pad), `charger_empty`, `charger_airstrip`, the Farm's `farm_overview`, `farm_top`, `farm_hay`, `farm_ball`, `farm_race`, `farm_bridge`, the props showcase's `props_all`, `props_left`, `props_right`, `props_pool`, the building catalogue's `buildings_all`, `buildings_houses`, `buildings_fronts`, `buildings_farm_harbor`, `buildings_garage`, `buildings_towers`, `buildings_nature`, `pond`, `mission_start`, `mission_result`, and the design kit's `showcase_parts`, `showcase_parts_left`, `showcase_parts_right`, `showcase_platforms` and `showcase_<platform>` (rover, submarine, plane, helicopter, boat). The tool sets `Game.persist = false`, so staged results never overwrite the player's real best times.

**Colours look flatter than on real hardware.** Under xvfb, Godot runs the Compatibility (OpenGL) renderer on llvmpipe (software rendering): no Forward+ lighting, weaker shading, and distant ground washes out in the fog. Judge layout, framing, UI and presence of objects, not exact colour or lighting quality.

## Design kit (kit/)

The look from `docs/concept-art/`, built in GDScript (no Blender: the cloud sandbox wouldn't allow downloading it). Rules for new kit parts:
- Rounded edges everywhere (`Kit.rbox`, or `KitMesh.lathe`/`loft` with bevelled outlines). Nothing sharp-cornered.
- A grey `Kit.hardpoint` (socket plus four bolts) wherever parts join.
- Colour says the job: `YELLOW` structure, `BLUE` air/water surfaces and propellers, `RED` propulsion, `GREY` mechanisms. `CREAM` stripes, `ORANGE` accents.
- Centred on its grid cell, forward −Z, up +Y. A spinning bit is a child called `Spinner` that turns round its Z (or its `spin_axis` meta).
- `KitMesh._tri` fixes triangle winding from an "outward" direction, so builders never worry about clockwise order.
- Check new parts with `tests/screenshot.gd -- res://showcase/showcase.tscn <dir>`.

The in-game parts (`PartVisuals`), buildings and plants are drawn with `kit/baker.gd` in the same language; `docs/design-language.md` is the guide. Use the Baker (not one MeshInstance per shape) for anything that appears many times: it bakes to one mesh per finish.

## Performance (slow graphics cards)

The island stuttered on a GeForce 940MX (directional shadows, depth pre-pass and opaque pass). `tests/render_probe.gd` (not a test: run under xvfb like the screenshots) prints the triangles, objects and draw calls in the visible and shadow passes from four camera spots. The fixes and what they did (shadow triangles were ~1.8M per frame from every spot, visible 550k-770k):
- **The town is tiled** (`Baker.tile_size`, `tile_size` 64 in town.json): a shape goes into a mesh per finish AND per 64 m tile, by where its middle is (`Baker._bucket`; commit() keys are `"paint@3,-2"`, `Baker.finish_of()` gets the finish back; tile_size 0 = the old one mesh per finish, for parts and props). One mesh over the whole island could never be culled, so all 406k triangles went into the pre-pass, the opaque pass and each of the 4 shadow cascades every frame.
- **Details** (bushes, crops) are baked by a second Baker into `Town/Details`: no shadows, `visibility_range_end` = `detail_distance` (160 m). Rocks stay in the main bake (they mark the mountains from afar).
- **The terrain casts no shadow** (it still receives them) and has **LODs**: each chunk's ArrayMesh carries index lists for every 2nd/4th/8th/16th point (`LOD_STEPS`), keyed by its worst height error in metres (`_lod_error`), so Godot swaps when that error is under `rendering/mesh_lod/lod_change/threshold_pixels` (2 px). Every chunk hangs a `SKIRT` (3 m) round its edge so a fine chunk next to a coarse one shows no slits.
- **The sun** has 2 shadow cascades (was 4) out to 120 m (was 150).
- Result: shadows 9k-133k triangles, visible 136k-468k (spawn view 618k -> 174k). Screenshots matched except far bushes.

## Performance (the Farm, #24)

Measured with a probe under xvfb (Compatibility renderer, so only a rough guide), camera over the Farm: **213 draw calls, 467 objects, 40 rigid bodies (1 awake), 706 collision shapes**; before the Farm work it was 104 draw calls, 358 objects, 14 bodies, 543 shapes. Most of the new draw calls are the props (each its own node, one mesh per finish, plus its shadow) and the task bubbles and gate lights. Every prop sleeps once it settles. The town is ~406k triangles. Frame rate on the RTX 3050 isn't measured yet.

## Bugs left in on purpose

Aaron wants his son to find these himself. **Don't fix them, don't mention them in player-facing docs** (`docs/getting-started.md`, the README, the CHANGELOG, in-game text), and don't open issues for them. Only fix one if Aaron asks.

- **A detached trailer's battery still powers you.** `Vehicle._compile()` counts a part's battery if its body is on either end of *any* hinge, not only hinges that lead back to the main body. So hang a Battery off a trailer with a Hinge, tow the trailer through a Detacher, and let go: the trailer drives off with the Battery, but your charge capacity doesn't drop (tractor + trailer + hinged Battery: 180 before and after; it should go back to 120). The proper fix would be a flood-fill from the main body through the hinges.

## Conventions

- Keep tuning numbers in JSON or `@export` vars, with comments a kid can follow. Build UI in code unless editor editing is the point.
- Player-facing UI uses pictures, not words (the main player can't read yet). Add a `UiIcon` kind or a `Thumbnails` photo for a new button; put the words in its tooltip. Numbers are fine.
- Prefer small, playable increments. Every feature needs a way to see or test it, and ideally a headless test scenario.
- Update `docs/getting-started.md` (player-facing) and this file (agent-facing) when structure changes.
- GitHub issue labels:
  - `vision-required`: verifying the work means looking at rendered output (UI layout, level design, visuals, camera feel). Use a vision-capable agent and the screenshot tooling.
  - `no-vision`: verifiable from numbers and logs alone.
  - Area labels: `physics`, `garage`, `missions`, `progression`, `world`, `infra`, `visual`.

## Working with issues, branches and PRs

Several agents often work at once, and most of them touch the same few files (`data/parts.json`, `vehicle/force_model.gd`, `garage/garage.gd`, `tests/drive_test.gd`, `tests/run_all.sh`, this file and `docs/getting-started.md`). Parallel PRs off `main` therefore conflict with each other. These rules keep that manageable.

**Claim an issue before you start.**
- Check the issue first. If it's assigned, or a recent comment says someone is on it, pick another issue or ask.
- Claim it: assign it to yourself if you can, and also add a comment: "Working on this in branch `<branch>`" (with your session link if you have one). The comment counts even when assignment isn't possible.
- If you stop without finishing, say so in a comment so someone else can pick it up.
- Link the PR to the issue (`Closes #N` in the PR body).

**One work branch per work window.** If you'll do several issues in a row, or one big feature:
1. Create one work branch from the latest `main` and treat it as *your* main for the whole session.
2. Do each issue on that branch, as its own commit or a small topic branch merged into it. Run `tests/run_all.sh` after each one.
3. At the end, open **one** PR from the work branch to `main`. List every issue it closes, and what you decided where issues met (for example, two features both changing the same part).

Don't open a separate PR per issue when the issues build on each other or touch the same files. The reviewer then has to merge them one by one and redo your conflict resolution.

**Stacking on someone else's open PR.** If your work needs an unmerged PR, branch from that PR's branch, and say so at the top of your PR ("Stacked on #N, merge that first"). Don't merge other people's branches into yours just to keep up. If several open PRs need combining, leave that to one person or agent (usually the reviewer) so it happens once.

**Before asking for review:**
- Merge the latest `main` into your branch. Don't rebase or force-push a branch someone may have pulled.
- Re-run `tests/run_all.sh`. If you changed anything visible, re-run `tests/screenshot.gd` too.
- Small, independent fixes (a typo, a doc line, one test) can still be their own PR straight off `main`.
- **If you are not `aaronrsiphone`, request Aaron (GitHub `aaronrsiphone`) as the reviewer on every PR.** Do it when you open the PR, not later. If you're working as `aaronrsiphone` (the PR's author is `aaronrsiphone`), skip it: GitHub won't let the author review their own PR.

Farm equipment screenshots: `garage_tractor`, `garage_tractor_back` (the hook mount), `garage_dumper`, `farm_tractor`, `island_dumper`, and `farm_wheels` (the showcase's three tyre sizes).
