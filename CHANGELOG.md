# Changelog

All the notable changes to Bodgeworks, newest first. We don't have version numbers yet, so each heading is a date and a short name. Each one says what you can now do in the game. The "Under the hood" bits are for people working on the code.

## 2026-12-22 — Wheelies that come back down, and solid tyres

### Fixed
- A strong truck doing a **wheelie** at full throttle suddenly slammed its nose back down. Now the back tyres hold it up all the way, and the motor eases off before the nose gets too high, so the wheelie comes back down gently and the truck drives off. It never goes over onto its roof.
- A tippy truck going fast could start leaning by itself after a small turn and roll onto its side. That was all the motor's push going to the one tyre still on the ground. Now one tyre gets at most twice its fair share.
- Tyres sank into the ground when a vehicle fell on its side. Tyres are solid now: it lies on them.

### Under the hood
- `ForceModel._wheel_ray`: the ray gets longer as the body tips (up to `TILT_MOST`) and works out where the round tyre touches (`_ground_distance`, `_edge_distance`); unchanged when level. `WHEEL_SHARE_MOST` caps one wheel's push; `_wheelie_fade` is the wheelie limiter (`WHEELIE_MOST`, `WHEELIE_DOWN`, `WHEELIE_LOOKAHEAD`, `WHEELIE_EASE`). `AssemblyCompiler` gives every wheel a cylinder collider at full bump (no extra mass). New test vehicle `tests/blueprints/monster_truck.json` and drive scenarios `monster_truck wheelie`, `nudge` and `side`.

## 2026-11-30 — R flips a tipper back onto its wheels

### Fixed
- Pressing **R** on an upside-down vehicle with a **Hinge** (like the **Tipper**) left it lying on its side. Now the tray (and anything else on a hinge) flips over with it, and it lands on its wheels.

### Under the hood
- `Vehicle._integrate_forces` moves every body joined through hinges (`_hinged_bodies()`) by the same turn and lift. New drive scenarios `tipper flip` and `buggy flip`.

## 2026-11-30 — Things that move: hinges and detachers (#15)

### Added
- **Hinge** part: everything joined through it can swing round its orange pin, instead of being glued. Build a tipper tray, a drop-down ramp, a drawbridge.
  - Wire it to a button and **hold** the button: a motor swings it up (it uses battery). Let go and it comes back down on its own. Unwired, it swings freely between where you built it and its limit.
  - It joins things on its front, top, bottom and sides; the pin runs left-right (turn the part to point it another way).
- **Detacher** part: glue until you press its button. Everything joined through it lets go at once — drop a trailer, tip cargo off the back, let a rocket stage fall away. The detacher pops loose too.
- **Tipper** starter vehicle: a buggy with a hinged tray. Hold 1 to dump, let go to settle back down.

### Under the hood
- The vehicle is no longer always one rigid body: `VehicleGraph.rigid_islands()` splits the parts that move as one piece (hinge edges are joints, not glue) and the `AssemblyCompiler` builds **one body per island**, joined with `HingeJoint3D`s. Jolt measured by probe: the hinge axis is the joint node's local Z, and its angle sign is flipped, so limits go in as `(-hi, -lo)`. Godot hinges have no motor, so `Accessories` drives one with a torque servo on both bodies.
- The Detacher (and later, damage) recompiles the vehicle: new islands become bodies at their old pose with the old velocity, unchanged islands keep their bodies, and the main body keeps its transform — nothing teleports. Wheels, buoyancy and drag work on every body; only the seat's island is driven.
- New parts in `data/parts.json` (`hinge`, `detacher`), drive scenarios `tipper tip` and `tractor detach`, graph tests for islands/joints/splits, screenshot preset `tipper_tipping`.

## 2026-11-29 — Submarines dive

### Added
- **Ballast:** the **Submarine Hull** has ballast tanks. Wire it to a button: press to flood them and dive, press again to blow them out and float back up. The starter **Submarine** has them on button **1**.
- **Ballast Tank** part: a big float you can switch off. Empty it holds up 300 kg, flooded nothing.

### Changed
- The pond is 2 m deeper (4.4 m of water), so a submarine can go right under. The boat ramps haven't moved; their low ends are ledges under the water now.

### Under the hood
- `ballast: {flooded_buoyancy, fill_time}` button behaviour, `_activate_ballast` / `_run_ballast` in `vehicle.gd`. `PartCatalog.needs_button` now ignores parts with another job (`OTHER_JOBS`), so an unwired hull isn't flagged. New drive scenario `submarine dive`, screenshot preset `submarine_dive`.

## 2026-11-29 — Boats start in the pond

### Changed
- A vehicle that can't move on land (no wheels, and only Water Propellers), like the **Submarine**, now starts in the corner of the pond instead of stuck on the grass. Everything else still starts in the usual place.

### Under the hood
- `PondSpawn` marker in `world/test_map.tscn`; `Vehicle.water_only()` decides; `main.gd` picks the marker (not in missions). New drive scenario `submarine launch`, screenshot preset `submarine_start`.

## 2026-11-28 — Propellers work out their own jobs (#55)

### Changed
- **No more "tail rotor" and "lift rotor" rules.** The flight computer now decides what every propeller does from **where it is and which way it points**. A propeller on a tail boom turns you when you steer; one in the middle of the vehicle isn't used for turning (it would only shove you sideways); propellers pointing up lift you once they're strong enough to fly the whole vehicle. Mixed builds just work, like a tail rotor on a drone.
- A/D on a helicopter or drone now use every propeller that can help (tail rotor and tilting lift rotors together) through **one** turn controller.
- Cars, boats and planes drive exactly as before when you aren't steering.
- On a vehicle that can't fly, propellers pointing up stay off unless they're wired to a button (then they're boosters).

### Under the hood
- `vehicle/control_allocator.gd`: a bounded, weighted least-squares solve. Each propeller is a column (its force and torque per newton), and the vehicle asks for a wanted force and torque. Row weights, `YAW_GAIN`, `ALLOC_LAMBDA` and `HOVER_MARGIN` are in `vehicle.gd`. Design: `CLAUDE.md` → Physics model → Propeller control allocation.
- New tests: `tests/allocator_test.gd` (the maths, headless) and the `middle_prop_buggy middle` drive scenario; `helicopter lift` now turns both ways.

## 2026-11-28 — Winch, grappling hook, and body parts that come complete (#69)

### Added
- **Winch:** wire it to a button. Tap to lower the hook: it catches any crate it touches. Hold to lift, tap to drop, tap again to bring the hook home. (#68)
- **Grappling Hook:** tap to shoot the hook forwards. It sticks to crates, the ground and walls. Hold to reel in and pull yourself (or the crate) along. (#68)
- **New starters:** the **Crane** (a buggy with a winch on an arm) and the **Grapple Buggy**.

### Changed
- The **Submarine Hull**, **Plane Body** and **Helicopter Cabin** now have a seat, an electric motor and a battery built in, so you don't have to stick a motor on the outside. You can still add more for extra power or charge. (#57)
- The starter **Plane** and **Helicopter** lost their stuck-on motor. The Helicopter has **four** lift rotors now, in a square over the middle of its weight.
- Parked vehicles hold still: with no throttle, the wheels stop a slow creep (a front-heavy crane used to roll forwards on its own).

### Under the hood
- `winch` behaviour in `parts.json` (`force`, `rope`, `reel_speed`, `pay_speed`, `shoot_speed`, `grab_world`). The hook is its own rigid body; the rope is a capped, damped, pull-only spring force, not a joint. `_run_winches()` in `vehicle.gd`, `PARK_SPEED` for the parking hold. New drive scenarios `crane winch` and `grapple_buggy grapple`; screenshot presets `garage_crane`, `garage_grapple`, `crane_lifting`, `grapple_shot` and a `winch_lift` action. The flight computer loses lift when the rotors' middle is far from the weight's middle (to fix in #55).

## 2026-11-28 — Big body parts: submarine, plane body, helicopter cabin, tail boom (#46)

### Added
- **Four big body parts** in the garage, built from the design kit's models: the **Submarine Hull** (2 × 2 × 5, floats, with a seat and an electric motor inside), the **Plane Body** (1 × 1 × 5, seat inside), the **Helicopter Cabin** (2 × 2 × 3, seat inside) and the **Tail Boom** (1 × 1 × 3). Mix them however you like.
- **Tail rotors:** an Air Propeller turned sideways pushes left or right when you steer (A/D), so you can spin a vehicle round with it, at a steady speed (it stops the spin when you let go). W doesn't push it. Wired to a button, it pushes while you hold the button instead. (How propellers decide what to do will change: #55.)
- **New starters:** the **Submarine** (hull + two water propellers) and the **Helicopter** (cabin, tail boom, three lift rotors and a tail rotor). The **Plane** is now built on the Plane Body.
- The **Air Propeller** has the design kit's look.

### Changed
- Big parts float like lots of little blocks, so a wide hull rights itself when it tips.

### Under the hood
- `Platforms.body()` builds the grid-fitted bodies, and the showcase platforms use them. Shape boxes can have a `density`. `vehicle.gd` has `_apply_tail_rotor()` and `FLOAT_STEP`. New drive scenarios: `submarine swim`, `helicopter lift`, `tail_rotor_buggy tail`. New screenshot presets: `garage_submarine`, `garage_helicopter`, `garage_tail_rotor`, `submarine_pond`, `helicopter_lift`.

## 2026-11-28 — Build with a gamepad (#11)

### Added
- **Build without a mouse.** Press any pad button in the garage and a round cursor appears. Move it with the left stick (the D-pad steps it one cell). A clicks: over the garage it adds (or removes, or wires, by mode), and over a picture button it presses it, so tip, roll, wire, save, load and missions all work from the pad. B removes the part under the cursor, X is remove mode, Y turns the part, LB/RB pick the part, the right stick and triggers move the camera, pressing the right stick in is mirror mode, Back undoes and Start test drives.
- Small pad-button names (X, Y, R3, Back, Start, and LB/RB on the parts either side of yours) show on the buttons when you use the pad, and hide when you touch the mouse or keyboard.

### Under the hood
- The pad cursor goes through the same `_pick()` as the mouse, so it snaps onto faces, plates and big parts in exactly the same way. `pad_click()` / `button_at()` press on-screen buttons. New `garage_*` actions in `world/input_setup.gd`. The garage camera uses its own orbit actions instead of `ui_*` (those include the left stick and D-pad). New gamepad steps in `tests/garage_test.gd`, and screenshot presets `garage_gamepad` and `garage_gamepad_wiring`.

## 2026-11-28 — Parts sit on plates, and loose parts fall off (#47)

### Fixed
- **No more parts hovering over plates.** Plates, walls and trays now stick onto one side of a cell, so clicking the top of a plate puts the next part in the plate's own cell, sitting right on it.
- **Removing a part no longer leaves pieces floating.** Anything that was only held on by it falls off (you see it drop), and one Ctrl+Z puts everything back. Older saved vehicles that already had floating bits leave them behind when you drive, and the garage panel warns about them.

### Changed
- "Parts have to touch your vehicle" now checks the parts' real shapes: a block in the cell above a plate is floating, so it's not allowed.

### Under the hood
- `PartCatalog` has the grid model: `thin`, `footprint` (parts bigger than one cell, ready for #46), `cells()`, `slots()`, `grid_boxes()`, `main_group()`. The garage keeps its parts in a list (`part_at()`, `parts_in()`).
- New test vehicle `plate_deck`, drive scenario `plate_deck straight` and screenshot preset `garage_plate_deck`.
- New `tests/grid_test.gd`: a headless unit test (under a second) for the grid rules, and a check that every starter and test vehicle is in one piece.
- The garage test now covers more: edge clicks, walls, removing in mirror mode, old saves, the falling animation cleaning up, the red ghost for big parts, and mirror twins of wide parts.

## 2026-11-28 — Drones, and propellers on buttons

### Added
- **Wire propellers and wheels to a button.** Wired, they ignore W and run flat out while you hold the button.
- **Lift rotors and a flight computer.** A propeller pointing up or down is a lift rotor. The seat's flight computer keeps the vehicle level and balanced. A/D spin it round. Not wired: W climbs, S goes down, and letting go hovers. Wired: hold the button to climb, let go to float down, and W/S fly forwards and backwards.
- **Drone starter:** four rotors on button 1. Hold 1 to go up, W to fly forwards, A/D to turn.

### Under the hood
- `PartCatalog.HOLD_BEHAVIOURS` (thrust, wheel) and `needs_button()`. `Vehicle.held[]`, a per-part `command`, `_aim_propeller()` and `_flight_computer()`. New drive scenarios `hover`, `drone` and `hold`, and a `drone_flying` screenshot preset.

## 2026-11-28 — Electric motors and batteries

### Changed
- **The Engine is now an Electric Motor.** It's teal, with a round body, cooling rings, a copper shaft at the front and a wire box on top. It works exactly as before.
- **Fuel is now battery charge.** The Fuel Tank is now the **Battery** (a box with red and black knobs on top). Driving screen: "BATTERY FLAT!" and a battery gauge. Old saved vehicles with a Fuel Tank load with a Battery instead.
- **Garage pictures:** power for weight is now a speedometer (it was a lightning bolt, which looked like electricity), charge is a battery, and the wire-buttons tool is a red push button.

### Under the hood
- Data keys: `fuel` → `battery`, `fuel_use` → `battery_use`, `reserve_fuel` → `reserve_battery`, part id `fuel_tank` → `battery` (`PartCatalog.RENAMED_PARTS`). Vehicle: `fuel` → `charge`, `battery_for()`, `battery_seconds()`. The test scenario `fuel` is now `battery`, and `buggy_tank` is now `buggy_battery`. The motor keeps the id and key `engine`, so blueprints don't change.
- Fixed: the garage showed only its floor when Godot's class name cache was older than the new garage scripts. It now preloads them.

## 2026-11-28 — Turn parts any way up

### Added
- **Turn, tip and roll.** Three rotate buttons in the garage (R, T, Y). Every part except wheels can now sit 24 ways, like a dice: springs on the bottom (like the Hopper's), propellers pointing up or down, and Flat Wings stood on their edge as rudders. Tip and roll go the way you're looking.
- **The Plane has a rudder** (a Flat Wing rolled onto its edge on top of the tail).

### Under the hood
- `rot` is now 0-23 (facing + 6 × roll); 0-5 mean what they did before. `PartCatalog.rot_index()` and `turned()`; `can_face_up_down` is gone. Mirror mode reflects any orientation.

## 2026-11-28 — A garage you don't need to read

### Added
- **Remove mode.** Click the red bin (or press X), then left-click parts to take them away. No right click needed. The part under the mouse turns red first, so you can see what will go. Right-click still removes too.
- **Load pictures.** Load now shows a photo of every vehicle (starters have a star) instead of a list of names.

### Changed
- **Pictures instead of words in the garage.** Parts are photos, tools are pictures down the left side, and the big green arrow drives. The top-left panel is now pictures with bars (parts used, floats or sinks, power, fuel). Anything missing, like a seat or an engine, shows as that part with a red cross. Hover over anything to see the words and the key.
- The FRONT sign on the floor is gone; the yellow arrow shows the front on its own.

### Under the hood
- `garage/ui_icon.gd` draws the button pictures with shapes in code. `garage/thumbnails.gd` takes photos of parts and vehicles in small SubViewports. The garage now has a `mode` ("build", "remove", "wire"). There are new `garage_remove` and `garage_load` screenshot presets.

## 2026-11-28 — Design kit

### Added
- **The design kit showcase** (`showcase/showcase.tscn`, press F6). It shows the look from the concept art: chunky parts with rounded edges, grey bolted hardpoints where things join, and colours that say what a part does. It has 16 parts and five starter platforms: a rover, a submarine, a plane, a helicopter and a boat. They're for looking at only; you can't drive them yet.

### Under the hood
- `kit/kit_mesh.gd` builds rounded boxes, lathed shapes and lofted wings in code. `kit/kit.gd` holds the parts and colours, and `kit/platforms.gd` puts the vehicles together. There are new `showcase_*` screenshot presets.

## 2026-11-28 — Planes, springs and fuel (#43)

This one combined seven smaller pieces of work into one go (they replaced PRs #36 to #40 and #42, because they all changed the same files).

### Added
- **Thin parts: Plate, Wall and Tray.** Flat bits for floors, back walls and cargo beds. A Tray has rims on the back and right, so put four together (turned rims-out) to make a 2×2 bed that holds cargo in. A cargo crate on a flat Plate slides off at the first turn, so use a Tray when you carry things. (Closes #10)
- **Fuel Tank.** Engines now burn fuel. (Closes #7)
- **Wing and Flat Wing.** Real lift and drag from the air moving past them. Use the Wing (curved) on planes, and the Flat Wing for tails, or on cars that still need their tyres to grip. (Closes #8)
- **Plane starter vehicle** in the Load menu (and in Tab on the test map). Full throttle down the long east side and it takes off.
- **Air Propeller.** Pushes at full strength in the air, and weakly (30%) in water. This is the one for planes.
- **Accessory buttons 1, 2 and 3** (keys 1/2/3, or A/X/B on a gamepad). Press **B** in the garage for wire mode, click a part to give it a button, and a coloured number appears above it. Several parts can share a button. (Closes #9)
- **Spring.** A button part that kicks its foot out. Use it to hop over things, or to boot a crate away.
- **Hopper starter vehicle** to show off the Spring (press 1 to jump).
- A fuel readout in the garage panel, and a fuel gauge on the driving screen if you have tanks.

### Changed
- **One engine, shared power.** Engines now add up into one pool, shared out between every wheel on the ground and every propeller. Power sets your top speed and force sets your push from a standstill. Bolting on six propellers will not make you six times faster. (Closes #6)
- **Propellers split in two.** The old propeller is now the **Water Propeller**: full push under water, nothing on land. The **Air Propeller** is the one for flying.
- **Fuel:** every vehicle gets a 2 minute reserve for free (at full throttle with one engine). Each Fuel Tank adds 1 more minute but weighs 40 kg. Extra engines burn fuel faster. You only burn fuel for power you actually use, so spinning wheels in the air, or a Water Propeller on dry land, burn none. When you run dry you stop pushing. Respawning (Tab), restarting a mission (T) or going to the garage (G) refills you.
- The garage part bar now wraps onto a second row so all 15 parts fit.

### Fixed
- The screenshot tool now keeps its window at 1280×720.

### Under the hood
- New drive test scenarios: `power`, `airprop`, `fuel`, `jump`, `fly`, `hop` and `kick`. New test vehicles: `carrier`, `six_propellers`, `air_sled`, `water_sled`, `buggy_tank` and `winged_buggy`.
- The garage test picks parts by id, and checks mirror mode after the test drive.
- Parts can now have a `shape` (one or more boxes), so thin parts get a real collider and the right centre of mass.

## 2026-11-28 — Mirror mode (#35)

### Added
- **Mirror mode (M).** A blue line appears down the middle of your vehicle, and every part you add or remove gets a twin on the other side. Ctrl+Z undoes both at once. Great for wheels, wings and anything else that should be even.

### Changed
- Mirror mode leaves "pointing up" and "pointing down" parts alone, because those have no left or right.

## 2026-11-28 — Teamwork, tests and tools (#31, #32, #33, #34, #41, #44)

Nothing new to play here, but it makes the game easier and safer to build.

### Added
- **Concept art folder** (`docs/concept-art/`) with mood boards and ideas for parts, flight, a helicopter, a submarine, the garage and the pond. These are inspiration, not plans. (#41)
- **Screenshot tool** that takes pictures of any scene from named camera spots, so we can check how things look without opening the game. (#34, closes #4)
- **Implementation plan** (`docs/implementation-plan.md`), a roadmap with each idea linked to a GitHub issue. (#33)

### Under the hood
- `CLAUDE.md` is now the guide for AI helpers: how the project is laid out, how the physics works, how to test. (#33)
- Tests now fail loudly: real checks, proper pass or fail exit codes, and a `tests/run_all.sh` script that runs everything at once. (#31)
- GitHub Actions runs the whole test suite on every pull request and every push to `main`. (#32)
- Teamwork rules added to `CLAUDE.md`: claim an issue before starting, use one work branch per work session, and open one PR at the end. (#44)

## 2026-11-27 — The first playable game (#1)

Where it all started.

### Added
- **Design docs** (`docs/spec/`): how the game should work, and the plan for how the code fits together.
- **Drive your own vehicle.** A test map with hills, walls, a jump ramp, a pond with boat ramps, and stacks of crates to smash into.
- **The garage.** Build a vehicle from parts on a grid, like Lego. Place and remove parts, rotate them, undo, save and load, and see stats about your build. Orbit the camera with right-drag and scroll.
- **Starter vehicles:** Buggy and Amphibian.
- **Parts:** Wooden Block, Seat, Engine, Wheel, Float and Propeller. Float parts keep you on top of the water.
- **Special Delivery**, the first mission: carry a floating cargo crate to the goal, around the pond or straight across it. There is a timer and bronze, silver and gold medals. Your best times are saved. Press **T** to restart.
- A chase camera that follows your vehicle.
- Steering in water, and steadier pushing of crates.
- Propellers pushed weakly in the air (later reworked, see #43).
- Screenshots in the README.

### Under the hood
- Automated driving tests, and a test-only **Forklift** (a Buggy with "forks" that hold a crate while you push) that the mission autopilot drives to gold.
