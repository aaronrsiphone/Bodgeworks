# The Bodgeworks design language

How things in Bodgeworks should look, and the code that makes them look that way. It applies to vehicle parts, buildings, trees, and anything else built from code. The pictures in [`concept-art/`](concept-art/README.md) are where it came from.

| Before | After |
|---|---|
| ![](design-language/before_garage_closeup.webp) | ![](design-language/after_garage_closeup.webp) |
| ![](design-language/before_island_street.webp) | ![](design-language/after_island_street.webp) |
| ![](design-language/before_island_shops.webp) | ![](design-language/after_island_shops.webp) |

(Screenshots from the test container's software renderer, so colours are flatter than on a real graphics card.)

## The rules

1. **Chunky and toy-like.** Big simple shapes you can read from far away. Nothing thin or fiddly unless it's a detail on something chunky.
2. **Soft edges.** Parts have rounded edges (`rbox`, or a lathe with a bevel). Buildings can have sharp walls, but their trim (window frames, corner boards, sills, roof edges) sticks out so the shapes still look built, not flat.
3. **Bolted together.** Grey metal and bolts wherever things join: corner caps on wooden blocks, hardpoints, plates under motors, brackets under door canopies.
4. **Colour says the job.**
   - On vehicles: **yellow** = structure, **blue** = air and water surfaces and propellers, **red** = propulsion, **grey** = mechanisms. **Cream** for stripes, **orange** for accents (springs, rope, hooks).
   - On the island, colour says **where you are**: a seaside town with bright walls and red, blue or grey roofs, a red barn at the Farm, a blue warehouse at the Harbor, yellow cranes, and a red hangar roof on the Garage.
   - A part's main colour comes from `color` in `data/parts.json`, so it's still easy to tell parts apart.
5. **Light from above.** Tree crowns, cones and bushes fade from a darker colour underneath to a lighter one on top. Undersides of roofs are dark.
6. **Pictures, not words.** Signs on buildings are pictures (a gear on the Garage, an anchor on the Harbor warehouse, wheat on the barn), because the main player can't read yet.
7. **Made from settings, not modelled.** Everything is built in code from a few numbers in a JSON file, so a kid can make a new house, tree or part by copying a line and changing it.

Players can override their own panels with the garage's paint palette. Stock parts retain the role colours above; personal paint is stored on the blueprint entry as optional `paint: "#rrggbb"`. It changes painted panels, preserving rubber, transparent glass and metal. The garage, photo renderer and physics compiler all use `PartVisuals.create(id, def, paint)`. Neither the catalog nor physical properties change.

The playground uses dark lanes, cream kerbs, mint boost strips and orange launch strips. The next hoop is gold, completed hoops mint, and future hoops muted blue. Its dashboard uses pictures and numbers; instructions remain in tooltips and this guide. The workbench uses a metre grid shader so light-coloured builds stand out without a bright checkerboard.

## The toolbox

| File | What it does |
|---|---|
| `kit/baker.gd` | **The Baker.** Shape tools: `box`, `rbox` (rounded), `cyl`, `cone`, `lathe` (spun), `blob` (bumpy ball), `slab` (thick board for roofs), `tri`/`quad`/`poly`, and the details `bolt`, `socket` and `hardpoint`. Shapes go into one list per finish (paint, metal, glass, glow) and are baked into **one mesh per finish**, coloured by vertex. `push(frame)`/`pop()` lets a piece (a window) draw itself without knowing which wall or building it's on. |
| `world/building_kit.gd` + `data/buildings.json` | **The building kit.** Pieces (walls, roofs, windows, doors, chimneys, solar panels, signs...) and the **templates** that combine them. |
| `world/nature_kit.gd` + `data/nature.json` | **The nature kit.** Trees, pines, palms, birches, bushes, rocks and crops (wheat, corn, cabbage), grown from numbers and a seed. |
| `world/prop_kit.gd` + `data/props.json` | **The prop kit.** Loose things you can push and float: crate, barrel, plank, beam, big battery, pallet, tyre, hay bale, milk churn, giant ball. One look per kind, baked once and shared. |
| `vehicle/part_visuals.gd` | **Part looks**, built with the Baker, baked once per kind of part and shared. |
| `kit/kit.gd`, `kit/kit_mesh.gd`, `kit/platforms.gd` | The first design kit: the showcase parts and the vehicle bodies (sub hull, fuselage, cabin). The Baker uses `KitMesh` for its curved shapes. |
| `showcase/buildings.tscn` | **The building catalogue**: one of every building template and plant, with names. Press F6 to look round. |
| `showcase/props.tscn` | **The prop catalogue**: every prop on land and in a pool, so you can see what floats. |

Why bake? A town of 40 buildings and 1,300 trees and bushes would be tens of thousands of nodes and draw calls. Baked, it's a handful of meshes: the whole town draws in about 4 calls, and a 60-block vehicle shares one block mesh.

## Making buildings

A building in `data/town.json` names a **template** and says where it goes:

```json
{"type": "house", "center": [-150, -20], "size": [12, 10, 7], "face": [-80, 0], "wall": "#f2b233", "roof": "#2f78d0"}
```

- `type`: a template from `data/buildings.json`.
- `center`: `[x, z]` in metres.
- `size`: width, depth and height to the eaves.
- `face`: a spot the front door looks at (or `yaw` in degrees).
- `wall`, `roof`: the colours.

**Change one thing for one building** by adding the template's key, e.g. `"roof_type": "hip"`, `"chimney": true`, `"solar": true`, `"emblem": "gear"`, `"walls": "planks"`, `"pitch": 0.9`.

**Make a new kind of building** by adding a template to `data/buildings.json`. A template lists only what's different from `defaults`, and can start from another template with `extends`:

```json
"farmhouse": {
    "extends": "house",
    "walls": "planks",
    "roof_type": "hip",
    "chimney": true,
    "emblem": "wheat"
}
```

No code needed. Look at it in `showcase/buildings.tscn` (add it to `BUILDINGS` in `showcase/buildings.gd`), then put it on the island in `town.json`.

**What the pieces do by themselves:**

- **Windows** are laid out for you: as many as fit along each wall (`window_spacing`), one row per floor (`floor_height`, or `window_rows`), keeping clear of the corners and the door.
- **Floors**: tall plaster houses get a band between them.
- **Slopes**: the floor sits level with the highest corner and the walls and plinth reach down to the lowest, so nothing floats or gets buried.
- **Dice**: numbers between 0 and 1 for `chimney`, `shutters`, `solar`, `attic`, `vent` and `door_side` are chances. Each building rolls its own dice from where it stands, so a street isn't copy-paste, but the town is the same every time you play.

**The pieces:**

| Key | Choices |
|---|---|
| `walls` | `plaster`, `planks`, `corrugated`, `stripes` |
| `roof_type` | `gable`, `hip`, `flat`, `shed`, `barn`, `vault`; `ridge: "z"` turns it (a hangar's curve faces the front) |
| `door` | `house` (with step and canopy), `roll` (open roll-up door, hazard stripes), `barn` (white crosses), `shop` (shop window, awning, sign board) |
| `emblem` | `gear`, `anchor`, `wheat`, `none` |
| extras | `chimney`, `solar`, `attic`, `vent`, `skylights`, `shutters`, `corners`, `plinth`, `tiles`, `canopy` |
| round | `tower` (chimney or silo, from its colours), `lighthouse` (taper, balcony, lamp room) |
| crossing | `bridge` (plank deck, red railings, stone piers; `size` = width and length, the deck runs towards `face`, `ground` = deck height) |
| harbour | `crane` (lattice tower, jib, counterweight, hook), `containers` (a stack, `count` and `seed`; `"loose": true` makes each one a prop you can push, tow, lift and float: `world/loose_prop.gd`, with `mass`, `buoyancy` and `friction` from the template) |

**A new piece** (a porch, a balcony, a water tank) is one function in `world/building_kit.gd` that draws into the Baker in the building's frame (floor middle at 0, front door towards −Z). Add a key for it in `defaults` and call it from `house()` or `roof()`.

## Making trees and plants

`data/nature.json` has one block per species: colours (shade and sun), sizes, how bumpy the crowns are, how many layers a pine has, how many fronds a palm has, how often a tree is a birch. `town.json`'s `trees` says how many trees and palms there are; `nature.json`'s `bush` and `rock` say how many of those. Trees keep their places when you change their looks: only `seed` and `count` move them.

Crops for the Farm's fields are in `crops` in the same file (`wheat`, `corn`, `cabbage`: height, colours, gap between clumps). `fields` in `town.json` puts a field with soil, rows and a fence somewhere.

## Making loose props

A prop is one line in `data/props.json`: its shape (`box` with a `size`, `cylinder` with a `radius` and `length`, standing up or lying on its side with `"axis": "x"` so it rolls, or `ball`), `mass`, `buoyancy` (more than the mass and it floats), `friction`, `bounce` and `color`. That's enough: a kind with no look of its own is a rounded box in its colour. To draw it properly, add a `_<name>(b, ...)` function to `world/prop_kit.gd` that draws it into the Baker, centred on its middle, and call it from `draw()`. Keep the look about the size of its collider (`tests/kit_test.gd` checks), and under 3,000 triangles.

The same rules apply: chunky, soft edges, bolts and straps where things join. Colour says the job here too. Wood is wood. Things that float are **blue** (the barrel), things that are structure are **yellow** (the steel beam, the battery's corner posts). **Red** means "push me" (the giant ball, the hay twine), and **orange** marks a rim or an accent.

![Every prop on land and in the pool](design-language/props_right.webp)

## Making part looks

Most parts need no code: a part without its own look is a rounded box in its `color` with bolts on top. To give a part its own look, add a `_<name>(b, color)` function to `vehicle/part_visuals.gd` that draws it into the Baker (centred on its cell, front towards −Z), and call it from `_static_look`. Anything that moves (a propeller's `Spinner`, a spring's `Coil` and `Foot`, a winch's `Drum`) gets its own node in `create()`.

## The catalogue

`showcase/buildings.tscn`, from the screenshot presets `buildings_*`:

![Houses, a shop, a beach hut and a barn, from the front](design-language/buildings_fronts.webp)
![The Garage: a hangar with a roll-up door, hazard stripes and a gear sign](design-language/buildings_garage.webp)
![Chimney, silo, lighthouse, crane and containers](design-language/buildings_towers.webp)
![Trees, a pine, a palm, bushes and rocks](design-language/buildings_nature.webp)

On the island: the Harbor (warehouse with an anchor, crane, containers) and the Farm (barn, silos, shed, fields, the brook bridge and its three jobs).

![The Harbor](design-language/island_harbor.webp)
![The Farm](design-language/farm_overview.webp)
![The brook bridge](design-language/farm_bridge.webp)

A world task's bubble is a picture too: the hay bale it wants, over the pen it wants it in, with a dot for each bale (left). The race's next gate glows yellow (right).

| | |
|---|---|
| ![The hay job: a bubble with a hay bale over the pen](design-language/farm_hay.webp) | ![The race start: a chequered gate and a flag bubble](design-language/farm_race.webp) |

## Checking it

- `tests/kit_test.gd` builds every template, plant and part. It checks each one has colliders, stays on its own patch of ground and keeps within a **triangle budget** (12,000 per building, 1,500 per plant, 3,500 per part).
- The screenshot presets `buildings_*` (the catalogue) and `island_garage`, `island_farm`, `island_harbor` show the results; see `CLAUDE.md`, *Visual review*.

## Kit parts (kit/)

The look from `docs/concept-art/`, built in GDScript (no Blender: the cloud sandbox wouldn't allow downloading it). Rules for new kit parts:
- Rounded edges everywhere (`Kit.rbox`, or `KitMesh.lathe`/`loft` with bevelled outlines). Nothing sharp-cornered.
- A grey `Kit.hardpoint` (socket plus four bolts) wherever parts join.
- Colour says the job: `YELLOW` structure, `BLUE` air/water surfaces and propellers, `RED` propulsion, `GREY` mechanisms. `CREAM` stripes, `ORANGE` accents.
- Centred on its grid cell, forward −Z, up +Y. A spinning bit is a child called `Spinner` that turns round its Z (or its `spin_axis` meta).
- `KitMesh._tri` fixes triangle winding from an "outward" direction, so builders never worry about clockwise order.
- Check new parts with `tests/screenshot.gd -- res://showcase/showcase.tscn <dir>`.

The in-game parts (`PartVisuals`), buildings and plants are drawn with `kit/baker.gd` in the same language (see above). Use the Baker (not one MeshInstance per shape) for anything that appears many times: it bakes to one mesh per finish.
