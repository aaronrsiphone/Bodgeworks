#!/usr/bin/env python3
"""Makes the FIRST DRAFT of the island's heightmap (world/island/heightmap.png).

You don't need this to change the island: open the PNG in any paint program and
paint (lighter = higher). This script is how the first version was made, from
the World v1 map (docs/concept-art/world-map-v1.png, on the #74 branch), at
about a quarter of the map's size. Running it again OVERWRITES the picture.

    python3 tools/make_island.py

Needs numpy and Pillow. It reads data/island.json for the picture's size,
metres per pixel, height range, and the rivers (it digs a bed under each water
rectangle and builds up its banks).

Coordinates are metres: x = east, z = SOUTH (north is -z, like the game), with
(0, 0) in the middle of the picture. Sea level is 0 m.
"""
import json
import math
import os

import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SETTINGS = json.load(open(os.path.join(ROOT, "data", "island.json")))
SIZE = 512
MPP = SETTINGS["metres_per_pixel"]
LOW, HIGH = SETTINGS["lowest"], SETTINGS["highest"]

# Pixel centres in metres. Pixel i sits at (i - (SIZE-1)/2) * MPP, the same as
# Godot's HeightMapShape3D, so the picture and the collision line up.
coords = (np.arange(SIZE) - (SIZE - 1) / 2.0) * MPP
X, Z = np.meshgrid(coords, coords)  # X[row, col] = x, Z[row, col] = z (row = z)


def smoothstep(a, b, t):
    t = np.clip((t - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    return a + (b - a) * t


# --- coastline ---------------------------------------------------------------
# Going round the island clockwise. Each point says what the coast is like from
# there to the next point: "C" cliff (too steep to drive up) or "B" beach.
COAST = [
    (-500, -300, "C"), (-420, -390, "C"), (-200, -410, "C"), (50, -430, "C"),
    (300, -420, "C"), (480, -370, "C"), (540, -250, "C"), (560, -50, "C"),
    (540, 120, "C"), (430, 150, "B"),  # cliffs meet the Basin's shore
    (330, 130, "B"), (200, 115, "B"), (60, 150, "B"),  # Basin's north shore, river mouth
    (-60, 200, "B"), (-200, 215, "B"), (-250, 250, "C"),  # south beach, below the Garage
    (-330, 265, "B"),  # the Harbor's east headland
    (-360, 240, "B"), (-320, 180, "B"), (-330, 110, "B"),  # into the bay: east shore (boat ramp)
    (-470, 95, "B"), (-510, 150, "B"), (-470, 215, "B"),  # quay (north shore), west shore
    (-430, 245, "C"), (-470, 290, "C"),  # out past the west headland (lighthouse)
    (-540, 230, "C"), (-560, 100, "C"), (-560, -100, "C"), (-530, -250, "C"),
]


def coast_fields():
    """Signed distance to the coast (+ inland, - out at sea) and how cliff-like
    the nearest bit of coast is (1 = cliff, 0 = beach)."""
    best = np.full(X.shape, np.inf)
    cliff = np.zeros(X.shape)
    inside = np.zeros(X.shape, dtype=bool)
    n = len(COAST)
    for k in range(n):
        ax, az, kind = COAST[k]
        bx, bz, _ = COAST[(k + 1) % n]
        dx, dz = bx - ax, bz - az
        t = np.clip(((X - ax) * dx + (Z - az) * dz) / (dx * dx + dz * dz), 0, 1)
        d = np.hypot(X - (ax + t * dx), Z - (az + t * dz))
        closer = d < best
        best = np.where(closer, d, best)
        cliff = np.where(closer, 1.0 if kind == "C" else 0.0, cliff)
        # Even-odd rule for "is this inside the polygon".
        crosses = ((az > Z) != (bz > Z)) & (X < ax + (Z - az) * dx / (dz if dz != 0 else 1e-9))
        inside ^= crosses
    return np.where(inside, best, -best), blur(cliff, 40)


def blur(a, passes):
    """Box blur (each pass: a pixel and its 4 neighbours), to soften edges."""
    for _ in range(passes):
        p = np.pad(a, 1, mode="edge")
        a = (p[1:-1, 1:-1] * 2 + p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) / 6.0
    return a


# --- pieces of land ------------------------------------------------------------

def hills():
    """Low rolling hills: a few waves added together (fixed, so it's the same every run)."""
    rng = np.random.default_rng(7)
    h = np.zeros(X.shape)
    for wavelength, amp in [(260, 3.0), (170, 2.2), (110, 1.4), (70, 0.8)]:
        for _ in range(2):
            a = rng.uniform(0, math.tau)
            k = math.tau / wavelength
            ph = rng.uniform(0, math.tau, 2)
            u = X * math.cos(a) + Z * math.sin(a)
            v = -X * math.sin(a) + Z * math.cos(a)
            h += amp * np.sin(u * k + ph[0]) * np.cos(v * k * 0.8 + ph[1])
    return h


def ellipse_mask(cx, cz, rx, rz, blend):
    """1 inside the ellipse, fading to 0 over `blend` metres outside it."""
    r = np.hypot((X - cx) / rx, (Z - cz) / rz)
    edge = blend / min(rx, rz)
    return 1.0 - smoothstep(1.0, 1.0 + edge, r), r


def rect_mask(cx, cz, w, l, blend, yaw_deg=0.0):
    """1 inside a (turned) rectangle, fading to 0 over `blend` metres. Also returns
    the local across (u) and along (v) coordinates."""
    a = math.radians(yaw_deg)
    # Godot's turn: local +z points along (sin a, cos a); local +x along (cos a, -sin a).
    u = (X - cx) * math.cos(a) - (Z - cz) * math.sin(a)
    v = (X - cx) * math.sin(a) + (Z - cz) * math.cos(a)
    out = np.maximum(np.abs(u) - w / 2, 0)
    out = np.hypot(out, np.maximum(np.abs(v) - l / 2, 0))
    return 1.0 - smoothstep(0.0, blend, out), u, v


def road(h, points, half_width=5.0, blend=10.0):
    """Flattens a road along points [(x, z, height), ...]: height slides from point to point."""
    for (ax, az, ah), (bx, bz, bh) in zip(points, points[1:]):
        dx, dz = bx - ax, bz - az
        t = np.clip(((X - ax) * dx + (Z - az) * dz) / (dx * dx + dz * dz), 0, 1)
        d = np.hypot(X - (ax + t * dx), Z - (az + t * dz))
        m = 1.0 - smoothstep(half_width, half_width + blend, d)
        h = lerp(h, ah + (bh - ah) * t, m)
    return h


def flatten(h, mask, height):
    return lerp(h, height, mask)


def build():
    d, cliff = coast_fields()

    # Inland: low ground round the Garage, a bit higher out at the Farm, with hills.
    flat = np.zeros(X.shape)
    garage, _ = ellipse_mask(-80, 0, 100, 100, 40)
    farm, _, _ = rect_mask(-350, -230, 160, 100, 30)
    flat = np.maximum(flat, np.maximum(garage, farm))
    inland = 7.0 + 2.5 * smoothstep(-100, -450, X) + hills() * (1.0 - flat)

    # The Peaks: a steep mountain wall across the north-east, with peaks on top.
    # The wall's foot is at z = -130; the switchback road is cut into its face.
    massif = 46.0 * smoothstep(-130, -230, Z) * smoothstep(-70, 40, X)
    peaks = np.zeros(X.shape)
    for px, pz, top, r in [(15, -350, 58, 110), (-20, -395, 50, 90), (150, -385, 80, 120),
                           (280, -395, 74, 110), (470, -380, 62, 100), (530, -300, 52, 80)]:
        dist = np.hypot(X - px, Z - pz)
        peaks = np.maximum(peaks, top * np.clip(1.0 - dist / r, 0, 1) ** 1.2)
    rough = 4.0 * np.sin(X / 23.0) * np.sin(Z / 31.0) + 3.0 * np.sin((X + Z) / 17.0)
    mountain = np.maximum(massif, peaks) + rough * smoothstep(10, 30, np.maximum(massif, peaks))

    # The coast. Beaches: 5 % slopes, fine to drive in and out. Cliffs: a 22 m wall.
    beach_land = np.minimum(0.05 * d, 3.0)
    cliff_land = 22.0 * smoothstep(0.0, 9.0, d)
    rim = lerp(beach_land, cliff_land, cliff)
    reach = lerp(90.0, 70.0, cliff)  # how far inland the coast shape fades into the land
    land = lerp(rim, inland, smoothstep(15.0, reach, d))
    # Mountains go right up to the cliff tops (and stand above them).
    land = np.maximum(land, mountain * smoothstep(0.0, 12.0, d))
    beach_sea = np.maximum(0.07 * d, -22.0)
    cliff_sea = np.maximum(-12.0 + 0.08 * d, -22.0)  # both level off at -22 m, so far out they match
    sea = lerp(beach_sea, cliff_sea, cliff)
    h = np.where(d >= 0, land, sea)

    # Flat places to build and play.
    h = flatten(h, garage, 6.0)
    h = flatten(h, farm, 8.0)  # Sandbox 1: the Farm Build Field
    airstrip, _, _ = rect_mask(400, -285, 220, 56, 15)
    h = flatten(h, airstrip, 56.0)  # a shelf in the Peaks for the airstrip

    # The Scrapyard: a sunken quarry with terraced sides (floor 3 m, rim 16 m).
    _, r = ellipse_mask(290, -50, 150, 110, 1)
    rim_ring = 1.0 - smoothstep(1.25, 1.6, r)
    h = lerp(h, np.maximum(h, 16.0), rim_ring)
    t = np.clip((r - 0.55) / 0.45, 0, 1) * 3.0  # 0 at the floor's edge, 3 at the rim
    step = np.floor(np.minimum(t, 2.999))
    terraces = 3.0 + 4.3 * (step + smoothstep(0.75, 1.0, t - step))
    h = np.where(r < 1.0, terraces, h)
    # Dirt ramps down into it: from the west, the south and the east.
    h = road(h, [(105, -45, 16.0), (195, -45, 3.0)], 4.0, 4.0)
    h = road(h, [(350, 110, 16.0), (330, 25, 3.0)], 4.0, 4.0)
    h = road(h, [(480, -70, 16.0), (395, -60, 3.0)], 4.0, 4.0)

    # The steep climb: a switchback road up the mountain wall to the airstrip shelf.
    climb = [(105, -160, 8.0), (320, -190, 30.0), (190, -230, 46.0), (330, -268, 56.0)]
    h = road(h, climb, 5.0, 8.0)
    for x, z, height in climb[1:3]:  # flat round pads at the hairpins, room to turn
        pad, _ = ellipse_mask(x, z, 13, 13, 6)
        h = flatten(h, pad, height)

    # The Harbor: a flat apron behind the quay, a boat ramp, and a dredged bay.
    apron, _, _ = rect_mask(-405, 60, 170, 70, 25)
    h = flatten(h, apron, 1.6)
    east_apron, _, _ = rect_mask(-300, 150, 40, 80, 20)
    h = flatten(h, east_apron, 1.6)
    bay, _ = ellipse_mask(-410, 165, 95, 72, 25)
    h = np.minimum(h, lerp(h, -6.0, bay))
    h = road(h, [(-290, 150, 1.6), (-350, 150, -3.0)], 6.0, 4.0)  # boat ramp into the bay

    # The Basin: deep water in the south-east, for submarines.
    basin, _ = ellipse_mask(220, 280, 170, 110, 80)
    h = np.minimum(h, lerp(h, -28.0, basin))

    # Small islands in the Basin. The flat one is Sandbox 3.
    for ix, iz, r, top, is_flat in [(60, 215, 28, 8, False), (100, 320, 50, 3, True), (-120, 330, 30, 6, False),
                                    (300, 385, 22, 10, False), (430, 320, 26, 7, False)]:
        dist = np.hypot(X - ix, Z - iz)
        if is_flat:
            isle = lerp(top, -14.0, smoothstep(0.6 * r, 1.4 * r, dist))
        else:
            isle = lerp(top, -14.0, np.clip(dist / (1.3 * r), 0, 1) ** 0.8)
        h = np.where(dist < 1.4 * r, np.maximum(h, isle), h)  # only near the island

    # Bridge approaches over the river by the Garage (the bridge itself is a box in island.tscn).
    bridge, _, _ = rect_mask(30, -91, 70, 10, 12)
    h = flatten(h, bridge, 6.5)

    # Rivers and the pond, from data/island.json: build banks first, then dig beds.
    waters = [w for w in SETTINGS["waters"] if "depth" in w]
    for w in waters:
        m, u, v = rect_mask(w["center"][0], w["center"][1], w["size"][0], w["size"][1], 0.01, w.get("yaw", 0.0))
        bank = (np.abs(u) < w["size"][0] / 2 + 10) & (np.abs(v) <= w["size"][1] / 2)
        h = np.where(bank, np.maximum(h, w["level"] + w["bank"]), h)
    for w in waters:
        m, u, v = rect_mask(w["center"][0], w["center"][1], w["size"][0], w["size"][1], 0.01, w.get("yaw", 0.0))
        inside = (np.abs(u) <= w["size"][0] / 2) & (np.abs(v) <= w["size"][1] / 2)
        # A rounded bed: deepest in the middle.
        bed = w["level"] - w["depth"] * (1.0 - 0.6 * (2 * np.abs(u) / w["size"][0]) ** 2)
        h = np.where(inside, np.minimum(h, bed), h)

    return np.clip(h, LOW, HIGH)


def main():
    h = build()
    grey = np.round((h - LOW) / (HIGH - LOW) * 255.0).astype(np.uint8)
    out = os.path.join(ROOT, SETTINGS["heightmap"].replace("res://", ""))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    Image.fromarray(grey, mode="L").save(out)
    land = (h > 0).mean() * 100
    print(f"wrote {out}: {SIZE}x{SIZE} px, {SIZE * MPP:.0f} m across, heights {h.min():.1f} to {h.max():.1f} m, {land:.0f}% land")


if __name__ == "__main__":
    main()
