# Bodgeworks: agent guide

A father–son hackathon game: build vehicles from parts on a grid, then drive them to finish physics challenges. **Godot 4.7 (standard, not .NET), GDScript, Jolt physics at 60 Hz**, Forward+ with physics interpolation. Inspired by the vehicle-construction genre; keep it original (no other game's names, art or levels).

**How we work:** minimal playable first, then iterate. One developer is a kid: keep code readable, comment *why*, and keep tuning numbers in data files (`data/*.json`) or `@export` vars where he can change them. The spec (`docs/spec/`) is a starting point, not gospel.

## Quick facts

- Main scene `garage/garage.tscn`; autoload `Game` (`game.gd`: blueprint, missions, save, scene switching).
- Units: 1 grid cell = 1 m, kg, N. **Forward is −Z**, up +Y, right +X.
- Physics layers: `1 world`, `2 props`, `3 vehicles` (bit value 4).
- Flow: garage → Test Drive (`world/test_map.tscn`), a mission, or the island (`world/island.tscn`); **G** goes back to the garage.

## Where things are

| Folder | What |
|---|---|
| `vehicle/` | the vehicle: graph → compiler → force model + accessories |
| `garage/` | the editor; UI built in code |
| `world/` | test map, island (terrain, town, tasks, props, chargers), input actions |
| `missions/`, `camera/` | missions; chase camera |
| `kit/` | the Baker and design kit (looks built in code) |
| `data/` | parts, blueprints, props, buildings, town, island, tasks: the tuning numbers |
| `tests/` | test scripts, test-only blueprints, screenshot presets |
| `tools/` | Python heightmap generators (`.gdignore`d) |

Read before changing that area:
- `docs/code-map.md`: what every script does.
- `docs/vehicle-physics.md`: blueprint/part formats, grid rules, the physics model.
- `docs/design-language.md`: how to draw parts, buildings and plants.
- `docs/performance.md`: what keeps the island fast.

Each script's header comment is the source of truth; update it (and the doc) when you change behaviour.

## Build and test

Use the **testing skill** (`.claude/skills/testing/SKILL.md`): installing Godot, `tests/run_all.sh`, single tests, adding scenarios, screenshots. Run `tests/run_all.sh` after every change; it must pass before review.

## Code gotchas

- **No new `class_name`** in anything the game loads: the name cache isn't in git, so other checkouts fail to compile. Use `const X := preload("res://...")`, and `new()` inside the script itself.
- JSON numbers load as floats: wrap grid cells in `int()`.
- GDScript can't infer types from Dictionary access: `var x: Vector3 = d.foo`.
- Commit generated `*.uid` and `*.import` files. `docs/` and `tools/` have `.gdignore`.
- Keys in `data/parts.json` starting with `_` are comments.

## Conventions

- **Pictures, not words** in player-facing UI: the main player is 6 and can't read yet. New buttons get a `UiIcon` kind or a `Thumbnails` photo; words go in tooltips. Numbers are fine.
- Every feature needs a way to see or test it, ideally a headless scenario.
- Player-facing changes go in `docs/getting-started.md`. Structure changes go in the docs above, not here.
- Issue labels: `vision-required` (check rendered output with screenshots) or `no-vision`; areas `physics`, `garage`, `missions`, `progression`, `world`, `infra`, `visual`.

## Bugs left in on purpose

Aaron wants his son to find these himself. **Don't fix them, don't mention them in player-facing docs** (`docs/getting-started.md`, README, CHANGELOG, in-game text), and don't open issues for them. Only fix one if Aaron asks.

- **A detached trailer's battery still powers you.** `Vehicle._compile()` counts a part's battery if its body is on either end of *any* hinge, not only hinges leading back to the main body. Hang a Battery off a trailer with a Hinge, tow it through a Detacher, let go: capacity stays 180 instead of 120. The fix would be a flood-fill from the main body through the hinges.

## Issues, branches and PRs

Several agents work at once and mostly touch the same files (`data/parts.json`, `vehicle/force_model.gd`, `garage/garage.gd`, `tests/drive_test.gd`, `tests/run_all.sh`, docs), so:

- **Issues state a need, not a plan:** what's wrong or wanted, and why. Leave the design and implementation to whoever picks it up.
- **Claim an issue first.** Skip it if assigned or someone commented they're on it. Otherwise assign yourself if you can and comment "Working on this in branch `<branch>`". Comment if you stop without finishing. Link the PR with `Closes #N`.
- **One work branch per session**, from the latest `main`; each issue as its own commit; one PR at the end listing every issue and how overlaps were resolved.
- **Stacking:** if you need an unmerged PR, branch from it and say "Stacked on #N, merge that first". Don't merge other people's branches into yours.
- **Before review:** merge the latest `main` (no rebase or force-push on shared branches), re-run `tests/run_all.sh`, and screenshots if anything visible changed. Small independent fixes can be their own PR off `main`.
- **Request `aaronrsiphone` as reviewer** on every PR you open, unless you are working as `aaronrsiphone`.
