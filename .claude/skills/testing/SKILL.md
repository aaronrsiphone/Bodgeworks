---
name: testing
description: How to install Godot in a cloud container, run Bodgeworks' tests (run_all.sh, drive, island, unit, garage, mission tests), add a test scenario, and take screenshots for visual review. Use before running or writing any test, or when checking how something looks.
---

# Testing Bodgeworks

## Get Godot (cloud containers don't have it)

```
mkdir -p $SCRATCH/godot && cd $SCRATCH/godot
curl -sSL -o g.zip "https://downloads.godotengine.org/?version=4.7.2&flavor=stable&slug=linux.x86_64.zip&platform=linux.64" \
  || curl -sSL -o g.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip
unzip -q g.zip && ln -sf $PWD/Godot_v4.7.2-stable_linux.x86_64 godot
```

Before running single tests, import once: `godot --headless --path . --import` (makes `.godot/`, `*.uid`, `*.import`; commit the `*.uid`/`*.import` files it creates for new resources).

## Run everything

`GODOT=$SCRATCH/godot/godot tests/run_all.sh` from the repo root. About 100 s, all tests in parallel, `PASS`/`FAIL` per test and a summary; exits non-zero on any failure, timeout (`TEST_TIMEOUT`, 180 s), `SCRIPT ERROR` or missing `RESULT ... PASS` line. Logs go to `$LOG_DIR` (else a temp folder it prints). Run it after every change and before asking for review.

## Run one test

Every script prints `RESULT <test>: PASS|FAIL` and exits 1 on failure. The scenario and vehicle lists are in each script's header comment and its `SCENARIOS` / `VEHICLES` constants; read those rather than guessing.

| Test | Command |
|---|---|
| Drive scenarios (test map) | `godot --headless --path . --script res://tests/drive_test.gd -- <vehicle> <scenario>` |
| Island scenarios | `godot --headless --path . --script res://tests/island_test.gd -- <starter\|res://path.json> <scenario>` |
| Unit tests (under a few s each) | `godot --headless --path . --script res://tests/<grid\|graph\|allocator\|input\|kit\|props>_test.gd` |
| Mission autopilot | `godot --headless --path . --script res://tests/mission_test.gd -- res://tests/blueprints/forklift.json` (add `carrier.json carry` for the carrying version) |
| Garage clicks (needs a display) | `xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method gl_compatibility --resolution 1280x720 --script res://tests/garage_test.gd` |
| Flight recorder (not a test) | `godot --headless --path . --script res://tests/flight_log.gd -- <blueprint> <out.csv> <heli\|plane>`, then `python3 tests/plot_flight.py [--plane] out.csv -o out.png` |

## Add a test

- Drive scenario: add the name to `SCENARIOS` in `tests/drive_test.gd`, set it up where the others are placed, check it in `_check_expectations()`, and add `"<vehicle> <scenario>"` to `DRIVE_SCENARIOS` in `tests/run_all.sh`.
- Island scenario: same pattern in `tests/island_test.gd` (`SCENARIOS`, a `_<name>_step()` function) and `ISLAND_SCENARIOS` in `run_all.sh`.
- Test-only vehicles go in `tests/blueprints/`.
- Every feature needs a way to see or test it; prefer a headless scenario.

## Gotchas

- **Headless physics runs in real time**: a 10 s scenario takes 10 s. Run several in parallel or in the background.
- In `--script` mode the `Game` autoload doesn't exist at compile or `_initialize` time. Never write `Game.` (or use types that do, like `DeliveryMission`) in a test; use `root.get_node("Game")` from the first frame.
- GDScript can't infer types from Dictionary access: `var x: Vector3 = d.foo`, not `:=`.
- `run_all.sh` imports first, so it won't catch a new `class_name` breaking someone's checkout (see CLAUDE.md).

## Screenshots (visual review)

```
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method gl_compatibility --resolution 1280x720 \
    --script res://tests/screenshot.gd -- <scene|all> <out_dir> [preset...]
```

- Presets live in `tests/screenshot_presets.json` (read it for the names; each loads its scene fresh). `all <dir>` renders every preset, `<scene> <dir>` that scene's presets, extra args pick presets by name. Add a preset for anything visible you change, and attach before/after shots to the PR.
- Preset fields: `name`, `scene` (required; output `<name>.png`), `camera` `{position, look_at, fov?}` (omit = the scene's own camera), `blueprint`, `mission`, `vehicle` `{position, yaw}`, `hold` (input actions held), `action` (scripted setup; the list is `_action()` in `tests/screenshot.gd`), `seconds` (simulated before the shot). The tool sets `Game.persist = false`, so staged results never touch real best times.
- Fails on a blank or wrong-size shot or an unknown preset/action. Put output outside the repo or in a git-ignored folder.
- xvfb uses the software Compatibility renderer: colors are flatter and distance washes out. Judge layout, framing, UI and whether things are there, not exact color or lighting.
- Check new part looks with `-- res://showcase/showcase.tscn <dir>`, props with `res://showcase/props.tscn`, buildings with `res://showcase/buildings.tscn`.
