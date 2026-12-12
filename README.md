# Bodgeworks

[![Tests](https://github.com/aaronrsiphone/Bodgeworks/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/aaronrsiphone/Bodgeworks/actions/workflows/tests.yml)

A father–son hackathon project: a physics sandbox where you bolt parts together into vehicles, then use them to beat challenges. Players build from modular parts on a grid, the design compiles into physics, and challenges score the result. Rewards unlock new parts, and new parts open new ways to solve every challenge.

| ![Paint your own vehicle](docs/images/garage-paint.png) | ![The stunt playground with toy and accessory controls](docs/images/playground.png) |
|---|---|
| **Make it yours:** paint, mirror and rebuild | **Play and invent:** stunts, physics toys and machine controls |

**How we work:** get a minimal playable version first, then iterate. The docs below are a starting point, not gospel. Change them when the game teaches us something.

| | |
|---|---|
| ![The garage: building a vehicle from parts on a grid](docs/images/garage.jpg) | ![The amphibian swimming across the pond](docs/images/amphibian-swimming.jpg) |
| **The garage:** snap parts together like Lego | **Floats and propellers:** swim across the pond |
| ![Pushing the crate in the Special Delivery mission](docs/images/mission-pushing.jpg) | ![Mission complete with a gold medal](docs/images/mission-delivered.jpg) |
| **Special Delivery:** get the crate to the far side | **Beat the clock:** gold, silver or bronze |
| ![The Crane lifting a crate with its winch](docs/images/crane-lifting.jpg) | ![The Grapple Buggy shooting its grappling hook](docs/images/grapple-hook.jpg) |
| **Winch:** lower the hook, catch a crate, lift it | **Grappling hook:** shoot it, then reel yourself in |
| ![The Helicopter in the garage, built on a Helicopter Cabin](docs/images/garage-helicopter.jpg) | ![The Helicopter flying over the test map](docs/images/helicopter-flying.jpg) |
| **Big body parts:** seat, motor and battery built in | **Helicopters:** the flight computer keeps it level |

### The island

| | |
|---|---|
| ![The whole island from above: town, harbour, farm, river and the snowy Peaks](docs/images/island-overview.jpg) | ![The town round the Garage, from the air](docs/images/island-town.jpg) |
| **The island:** about 1.3 km across, drive, sail or fly anywhere | **The town:** a ring road round the Garage |
| ![The red-roofed Garage hangar with its gear sign and striped chimney](docs/images/island-garage.jpg) | ![The row of shops on the road down to the beach](docs/images/island-shops.jpg) |
| **The Garage:** where every trip starts | **The shops:** on the road down to the beach |
| ![The Harbor: a stone dock, a crane, containers and a wooden jetty](docs/images/island-harbor.jpg) | ![The lighthouse on its rock, lamp lit](docs/images/island-lighthouse.jpg) |
| **The Harbor:** fish sunken treasure off the dock | **The lighthouse:** bring it a new battery to light the lamp |
| ![The Farm: barn, fields, a pen and a dirt track round the pond](docs/images/island-farm.jpg) | ![The river winding down from the Peaks past the town](docs/images/island-river.jpg) |
| **The Farm:** hay to the pen, a goal, and a race round the pond | **The river and the Peaks:** a road climbs to the airstrip |

*Screenshots are from Godot's basic Compatibility renderer, so the colours look flatter than they do on a normal graphics card.*

## Play it

New here? **[Getting started](docs/getting-started.md)** takes you from nothing installed to driving, step by step.

**What works so far:**
- A **stunt playground**: follow gold hoops, chain rewards, land longer jumps, bowl over ten giant pins and score with a giant ball. Boost and launch strips give your creations a new job.
- **Make your own playground:** spawn balls, crates, barrels, planks and ramps in front of your vehicle. Stack, push, carry, tow and invent your own challenges.
- **Paint your build:** eight colours, original-colour reset, mirrored painting and undo; your paint follows the vehicle into saves, photos and driving.
- A **garage** where you build vehicles from parts like Lego, then save them and test drive them.
- A first mission, **Special Delivery**, with gold, silver and bronze times.
- A test map with a jump ramp, a pond, crates and hills.
- Wheel suspension, floating, and propellers that steer (water propellers push only in water, air propellers mostly in air).
- Planes, helicopters, drones and a submarine, built on big body parts that come with a seat, motor and battery inside.
- Accessory buttons for springs, a **winch** that lifts crates, and a **grappling hook** that pulls you along.
- New parts can be added by editing JSON.

**Next up:** see what the playtesters (one dad, one son) ask for.

## Docs

| Doc | What it is |
|---|---|
| [Getting started](docs/getting-started.md) | Install Godot, open the project, controls, and how to make your own vehicles and parts. |
| [Game mechanics reference](docs/spec/game-mechanics.md) | Analysis of the vehicle-construction genre: building, physics, challenges, progression, and the design pillars we're borrowing from. |
| [Concept art](docs/concept-art/README.md) | Mood boards and part ideas: parts, wings, helicopters, submarines, the garage and the pond world. |
| [Implementation plan](docs/implementation-plan.md) | The roadmap from here: phases, linked GitHub issues, and which ones need a vision-capable agent. |
| [CLAUDE.md](CLAUDE.md) | Guide for AI agents: project map, physics model, data formats, how to run the tests. |
| [Architecture](docs/spec/architecture.md) | Proposed Godot 4 + Rust (gdext) + Jolt architecture, data flows, and the first vertical-slice milestone. |

## Design pillars (short version)

1. **Modularity:** reusable parts with defined properties.
2. **Physical simulation:** design choices have physical consequences.
3. **Player expression:** players build their own tools.
4. **Objective-based play:** the game sets the goal, and the player works out how to reach it.
5. **Iterative engineering:** failure feeds redesign.
6. **Expanding possibility space:** new parts enable new solutions.
