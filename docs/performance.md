# Performance notes

What was measured and changed to keep the island smooth on slow graphics cards. `tests/render_probe.gd` (run under xvfb like the screenshots) prints triangles, objects and draw calls.

## Performance (slow graphics cards)

The island stuttered on a GeForce 940MX (directional shadows, depth pre-pass and opaque pass). `tests/render_probe.gd` (not a test: run under xvfb like the screenshots) prints the triangles, objects and draw calls in the visible and shadow passes from four camera spots. The fixes and what they did (shadow triangles were ~1.8M per frame from every spot, visible 550k-770k):
- **The town is tiled** (`Baker.tile_size`, `tile_size` 64 in town.json): a shape goes into a mesh per finish AND per 64 m tile, by where its middle is (`Baker._bucket`; commit() keys are `"paint@3,-2"`, `Baker.finish_of()` gets the finish back; tile_size 0 = the old one mesh per finish, for parts and props). One mesh over the whole island could never be culled, so all 406k triangles went into the pre-pass, the opaque pass and each of the 4 shadow cascades every frame.
- **Details** (bushes, crops) are baked by a second Baker into `Town/Details`: no shadows, `visibility_range_end` = `detail_distance` (160 m). Rocks stay in the main bake (they mark the mountains from afar).
- **The terrain casts no shadow** (it still receives them) and has **LODs**: each chunk's ArrayMesh carries index lists for every 2nd/4th/8th/16th point (`LOD_STEPS`), keyed by its worst height error in metres (`_lod_error`), so Godot swaps when that error is under `rendering/mesh_lod/lod_change/threshold_pixels` (2 px). Every chunk hangs a `SKIRT` (3 m) round its edge so a fine chunk next to a coarse one shows no slits.
- **The sun** has 2 shadow cascades (was 4) out to 120 m (was 150).
- Result: shadows 9k-133k triangles, visible 136k-468k (spawn view 618k -> 174k). Screenshots matched except far bushes.

## Performance (the Farm, #24)

Measured with a probe under xvfb (Compatibility renderer, so only a rough guide), camera over the Farm: **213 draw calls, 467 objects, 40 rigid bodies (1 awake), 706 collision shapes**; before the Farm work it was 104 draw calls, 358 objects, 14 bodies, 543 shapes. Most of the new draw calls are the props (each its own node, one mesh per finish, plus its shadow) and the task bubbles and gate lights. Every prop sleeps once it settles. The town is ~406k triangles. Frame rate on the RTX 3050 isn't measured yet.
