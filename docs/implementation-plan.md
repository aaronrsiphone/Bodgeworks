# Implementation plan

**Where we are:** you can build vehicles from parts in a garage (mouse or gamepad), and drive, swim, fly and hover them on a test map: cars, boats, planes, helicopters, drones and a submarine. Accessory buttons fire springs, a winch and a grappling hook. There's one delivery mission.

**Where we're going:** [#56](https://github.com/aaronrsiphone/Bodgeworks/issues/56) changes the direction. Bodgeworks becomes an **engineering playground**: a world full of physical problems to solve in more than one way, and objects to play with just for fun. There are **no medals, scores or currency**. A solved problem shows itself (the light comes on, the lift works). So the next big step is the **playground slice** below, before the vehicle-core work in Phase 2.

The game stays playable after every step.

**Agent labels on issues:**
- `vision-required`: checking the work means looking at rendered output. Use a vision-capable agent and the screenshot tooling from #4.
- `no-vision`: verifiable from test numbers and logs.
- `low-priority`: closed or parked because #56 overtook it.

## Where things stand against the spec

| Spec / architecture piece | Status | Issues |
|---|---|---|
| Part Catalog (data-driven) | Done: `data/parts.json`, including thin parts, big body parts (seat, motor and battery built in), battery, wings, spring, winch and grappling hook | |
| Blueprints (save, load, share) | Save and load done | sharing codes #29 |
| Garage editor | Place, remove, rotate (24 facings), mirror, undo, gamepad, picture UI, status pictures, centre-of-mass ball, thrust arrows, hover outline, part cards, tippy warning (#12) | words for new readers #58 |
| Input Mapper (accessory buttons) | Done: buttons 1/2/3, wire mode; spring, winch, grappling hook; propellers and wheels can run on a button | |
| Vehicle Graph / Assembly Compiler | Done (#13): `vehicle_graph.gd` (parts + edges), `assembly_compiler.gd`, `force_model.gd`, `accessories.gd`; still one body per vehicle | joints #15 |
| Force Model | Wheels, propellers, power budget, battery, wings, water, flight computer, tail rotors, winch ropes | one propeller solver #55 |
| Damage & Repair | Not started | #14 |
| Joints (only where things move) | Not started (the winch rope is a force, not a joint) | hinge and detacher #15 |
| Rust core (gdext) | Deliberately deferred | measure first #16 |
| World and objectives | Test map and one timed delivery mission | playground slice (#56) below |
| Rewards, currency, shop | **Dropped** by #56: no medals or scores | #21, #22 closed |
| Hub & worlds | Test map only | the workyard (#62) grows into #24; hub #23 closed |
| On-foot character | Not started | #25 |
| Multiplayer | Later | design spike #30 |
| Agent and CI tooling | Done: `run_all.sh`, CI, screenshot presets | |

## Phases

Each phase leaves the game playable. Within a phase, issues are mostly independent unless a dependency is noted. Phase numbers match the `phase-N` labels on the issues.

### Phase 0: Foundations for agents ✅
| # | Issue | Vision? | Status |
|---|---|---|---|
| #2 | Tests fail loudly: assertions, exit codes, `run_all.sh` | no | done |
| #3 | CI on every PR | no | done |
| #4 | Screenshot tool with camera presets | **yes** | done |

### Phase 1: Deeper building
| # | Issue | Vision? | Status |
|---|---|---|---|
| #5 | Garage mirror mode | no | done |
| #6 | Engine power budget shared by wheels and propellers | no | done |
| #7 | Battery and charge use (was the fuel tank) | no | done |
| #8 | Wing part: lift and drag, first flights | no | done |
| #9 | Accessory buttons and Spring part | **yes** | done |
| #10 | Thin parts: plate, wall, tray | no | done |
| #11 | Garage gamepad support | **yes** | done |
| #46 | Big body parts: submarine hull, plane body, helicopter cabin, tail boom | **yes** | done |
| #47 | Grid rework: parts sit on plates, loose parts fall off, multi-cell parts | **yes** | done |
| #57 | Body parts come with a seat, motor and battery built in | no | done |
| #68 | Winch and grappling hook | **yes** | done |
| #12 | Garage centre-of-mass marker, thrust arrows, hover highlight, part info | **yes** | done |

### Playground slice (#56): do this next
The first slice of the open-world playground, built on land with the pond as one optional route. The epic is done when every issue here is closed. **Aaron approves all new art** (from PR screenshots) before it's merged.

| # | Issue | Vision? | Needs |
|---|---|---|---|
| #58 | Words that help a new reader: picture first, a short word beside it | **yes** | |
| #59 | Garage and car swap without resetting the world | **yes** | |
| #60 | Loose objects: barrels, planks, beams, big battery, pallets, tyres, with word labels | **yes** | |
| #61 | Grabber part (lower priority now the winch exists) | **yes** | #60 |
| #62 | The workyard: first slice level layout | **yes** | |
| #63 | World tasks: outcome checks with a picture-and-word bubble, no timer or medals | **yes** | #59, #60 |
| #64 | Workshop machines: battery socket and a powered lift | **yes** | #60 |
| #65 | First slice: Power the workshop, solvable more than one way, plus a playtest | **yes** | #60–#64 |
| #66 | Special Delivery without medals | no | #63 |
| #67 | Pond and scenery from the concept art (after the playtest) | **yes** | #65 |

Fixes the slice will want: **#55** (one propeller solver: the flight computer loses lift when the rotors aren't centred over the weight) and **#28** (a better chase camera for careful crane work).

### Phase 2: Vehicle core and moving parts
Moved after the slice. #13 and #15 are the next big play feature after it: crane arms, forklift masts, tipping beds and trailers all need joints.

| # | Issue | Vision? |
|---|---|---|
| #13 | ✅ Split into VehicleGraph, AssemblyCompiler, ForceModel (no behaviour change; every drive trajectory identical) | no |
| #15 | Hinge and Detacher joints (needs #13) | no |
| #14 | Damage and repair: break edges, split islands (needs #13). Fits "mishaps are new problems" | no |
| #16 | Spike: Rust/gdext or stay in GDScript? Measure (needs #13) | no |

### Phase 3: Challenges, reshaped by #56
No scores or medals. Racing and sports become things you can do for fun, not competitions.

| # | Issue | Vision? | Change |
|---|---|---|---|
| #17 | Challenge Director: base class and rulesets | no | Part budget removed. Medals and timer follow #66. World tasks (#63) may take over its job: check first |
| #18 | Racing: checkpoint rings and laps | **yes** | An informal play spot, no medals |
| #19 | Sports: push a giant ball into a goal | **yes** | An informal play spot, no scores |
| #20 | Mission briefing, results and retry | **yes** | Mostly replaced by #63's picture bubbles and visible results |

### Phase 4: World
| # | Issue | Vision? | Change |
|---|---|---|---|
| #74 | Map overhaul: one open-world island ([map](concept-art/world-map-v1.png)), Garage in the middle with Farm, Harbor, Peaks, Scrapyard and Basin round it | **yes** | The epic for the world. Starts with #75 (terrain) |
| #75 | Island terrain: sea, beaches, land, cliffs, mountains, scrapyard bowl, dock (blockout) | **yes** | First step of #74 |
| #24 | The Farm region of the island (was: farmland valley) | **yes** | Now part of #74; the workyard (#62, #65, #67) moves onto the island |

Dropped (closed, `low-priority`): #21 currency from medals, #22 garage shop, #23 hub world with a designated hub vehicle. Every part stays unlocked. The garage's 60-part limit stays.

### Phase 5: Character and polish
| # | Issue | Vision? | Note |
|---|---|---|---|
| #25 | On-foot character and repair wrench | **yes** | #56 wants friendly characters who react when you fix things |
| #26 | Visual polish: water, materials, effects | **yes** | #67 covers world scenery; this is materials and effects |
| #27 | Audio | no (judged by ear on real hardware) | |
| #28 | Chase camera: avoid walls, orbit, look back | **yes** | Wanted for the slice (crane work) |
| #29 | Blueprint sharing codes | no | |

### Later
| # | Issue | Vision? |
|---|---|---|
| #30 | Multiplayer design spike (server-authoritative) | no |

## Suggested order

1. **#59, then #60.** Swap cars where you stand without resetting the world, and give the winch and grappling hook more things to grab.
2. **#58** alongside, since it sets the word rule that #60, #62 and #63 follow.
3. **#62 → #63 → #64 → #65.** Build the workyard, add the tasks and the lift, then playtest with both developers.
4. **#66**, then **#67** once the playtest says the slice is fun.
5. **#15** for moving parts (#13 is done). Then pick from Phases 3–5 depending on what the young playtester asks for.

`vision-required` issues pair well with a human. The developers have real hardware, and the container's renderer makes everything look flatter.
