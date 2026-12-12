# Code map

What each file does, in more detail than CLAUDE.md. Each script's own header comment is the source of truth; if this disagrees with the code, trust the code and fix this.

### Creative playground

- `world/playground.gd`: optional `Main.playground_enabled` layer, enabled on the test map only for free driving. Reads `data/playground.json`; builds hoop course, physical pins, goal, boost/launch pads and ramps. Swept plane crossings collect hoops in order. Jump scoring needs takeoff, airtime and an upright wheeled landing; reset, teleport and vehicle changes cancel it. Spawned toys are capped, removable and excluded from mission runs.
- `world/playground_hud.gd`: picture buttons, score, record, stars, ring count, chain meter, speed, battery and jump record. Wired parts get numbered buttons that press/release the existing accessory input actions. Toy photos use the existing thumbnail renderer. F/RB spawns; V/D-pad up selects; T/D-pad down resets. `world/playground_sound.gd` synthesizes cached reward sounds with four quiet voices.
- `game.gd`: `playground_best(metric)` and `record_playground(metric, value)` preserve personal records under `save.playground`, beside existing mission results. Both use the same `persist` switch and save writer.
- Painting: `Garage.paint_part()` snapshots once for a part and its mirror twin. Optional blueprint `paint` survives save/load, undo, `VehicleGraph`, `AssemblyCompiler` and thumbnails. `PartVisuals.create` copies the definition before recolouring, shares cached meshes/materials, and leaves physics definitions unchanged. `assets/workbench.gdshader` draws the garage metre grid.
- `tests/creative_test.gd` and `tests/playground_test.gd`: paint round-trips and real physics interactions, run by `tests/run_all.sh`. Five playground/paint screenshot presets are rendered by CI and uploaded with test logs even on successful runs. The garage test waits for both process time and frames while holding analogue input so buffered events are actually consumed before it checks cursor/camera motion.

```
project.godot            settings: Jolt, autoload Game, layer names, main scene = garage
game.gd                  autoload Game: current blueprint, mission list (MISSIONS), save file
                         (user://save.json, best times), tier_for(), format_time(), scene switching;
                         world_state {"tasks": {id: true}} = world tasks done this run (in memory, not saved yet);
                         kept_world: free driving on a fleet_mode map, go_to_garage() takes the map out of the tree
                         (after main.park()) instead of freeing it, and test_drive() to the same scene puts it back
                         and calls main.arrive(bp); forget_world() frees it (a mission, or the other map)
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
vehicle/force_model.gd   ForceModel: the per-tick physics: power budget, wheels, propellers (+ allocator), wings, water, air;
                         the bike rider (_balance: wheels in one line stay up and lean into turns).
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
world/island.tscn        the open world (#74/#75): reuses main.gd; Terrain node (terrain.gd), Town (town.gd), Tasks (tasks.gd), Dock (CSG dock wall,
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
                         "ground" in the JSON fixes it, for the dock), trees/pines/palms scattered by seed (kept off roads,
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
                         Game.world_state.tasks[id] = true (and a rebuilt island starts done); calls
                         task_done(id) on group "task_listeners"
world/lighthouse_lamp.gd the lighthouse lamp (#103; no class_name): town.gd adds one (Town/Lamp_<task>) for a building
                         with "lit_by": <task id>; the kit draws that lamp room's glass dark. Lit (glow, OmniLight,
                         two turning see-through beams) once the task is done (task_done, or world_state at start)
world/charger.gd         a charging mat (#93; no class_name: preload): town.gd makes one per `charger` building
                         (node Town/Charger_<id>, group "charger", in the mat's frame). Each physics tick: the first of main.fleet's
                         (or main.vehicle's)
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
world/main.gd            test-map (and island) controller: spawns the vehicle(s), reads input, HUD, adds the mission.
                         fleet_mode (island.tscn): `fleet` = every vehicle out, `vehicle` = the one driven; Tab =
                         switch_vehicle(), the rest get no throttle and the brake (a hover holds height); arrive(bp)
                         parks a new one beside the start (_free_spot, park_spacing; max_vehicles drops the oldest);
                         park() sets Vehicle.parked_away so Grabbers keep hold while the world is out of the tree.
                         Off (test map): Tab = spawn_vehicle(next entry), as before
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
tests/blueprints/        test-only vehicles (grabber_buggy.json = button-1 claw pickup/release/lifecycle regression, forklift.json = pusher with forks, carrier.json = 2×2 tray bed, plate_deck.json = seat/motor/block sitting on plates, six_propellers.json = power-budget test, air_sled/water_sled.json = airprop test, buggy_battery.json = buggy + Battery, winged_buggy.json = jump test, drone_wd.json = drone with unwired lift rotors, button_sled.json = air sled with its propeller on button 1, tail_rotor_buggy.json = buggy + tail boom + sideways air propeller, tail_rotor_wired.json = the same with the propeller on button 1, middle_prop_buggy.json = buggy + sideways propeller over its middle, tractor.json = buggy towing a trailer on a Detacher, bare_sub.json = a Submarine Hull with its screw mount free)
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
