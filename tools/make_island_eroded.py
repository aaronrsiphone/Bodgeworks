#!/usr/bin/env python3
"""Remakes the island's heightmap (world/island/heightmap.png) with eroded terrain.

Same island, same places: this keeps everything tools/make_island.py builds for
the game (coastline, the Garage and Farm flats, the Scrapyard quarry, the
airstrip shelf and switchback road, the Harbor, the Basin and its islands, the
bridge and the river steps), but replaces the smooth "sine-wave" ground in
between with a simulated landscape:

  1. the old ground shape is the target (uplift field),
  2. fractal noise is added (ridged in the Peaks),
  3. a landscape-evolution model carves it: stream-power river incision
     (implicit, Braun & Willett 2013) + hillslope diffusion + uplift,
     run at 2x resolution (1024 px, 1.25 m) for sharper valleys,
  4. the big shape is pulled back onto the old one (so heights, coast and the
     town stay where the game expects them) and only the eroded detail is kept,
  5. detail fades out under roads, buildings and near the beaches,
  6. all the gameplay features from make_island.py are put back on top.

    python3 tools/make_island_eroded.py [--seed 1] [--out path.png]

Needs numpy, scipy, Pillow and numba (pip install numba).
"""
import argparse
import json
import math
import os
import sys
import time

import numpy as np
from PIL import Image
from scipy import ndimage
import numba as nb
import heapq

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_island as mi  # noqa: E402  (the original generator: helpers and settings)

ROOT = mi.ROOT
SIZE = mi.SIZE
MPP = mi.MPP
LOW, HIGH = mi.LOW, mi.HIGH
TOWN = json.load(open(os.path.join(ROOT, "data", "town.json")))


# --- grids ---------------------------------------------------------------------------

def use_grid(size):
    """Points make_island's helpers at a grid of `size` pixels over the same island."""
    mpp = MPP * SIZE / size
    coords = (np.arange(size) - (size - 1) / 2.0) * (MPP * (SIZE - 1) / (size - 1))
    mi.X, mi.Z = np.meshgrid(coords, coords)
    return mpp


_orig_blur = mi.blur


def scaled_blur(scale):
    # Box-blur radius grows with sqrt(passes): keep the same blur in metres at any resolution.
    mi.blur = lambda a, passes: _orig_blur(a, int(round(passes * scale * scale)))


# --- the natural ground (make_island.build, up to "Flat places to build") ------------

def natural_ground():
    X, Z = mi.X, mi.Z
    d, cliff = mi.coast_fields()
    flat = np.zeros(X.shape)
    garage, _ = mi.ellipse_mask(-80, 0, 100, 100, 40)
    farm, _, _ = mi.rect_mask(-350, -230, 160, 100, 30)
    flat = np.maximum(flat, np.maximum(garage, farm))
    inland = 7.0 + 2.5 * mi.smoothstep(-100, -450, X) + mi.hills() * (1.0 - flat)

    massif = 46.0 * mi.smoothstep(-130, -230, Z) * mi.smoothstep(-70, 40, X)
    peaks = np.zeros(X.shape)
    for px, pz, top, r in [(15, -350, 58, 110), (-20, -395, 50, 90), (150, -385, 80, 120),
                           (280, -395, 74, 110), (470, -380, 62, 100), (530, -300, 52, 80)]:
        dist = np.hypot(X - px, Z - pz)
        peaks = np.maximum(peaks, top * np.clip(1.0 - dist / r, 0, 1) ** 1.2)
    mountain = np.maximum(massif, peaks)  # (no sine "rough": erosion makes the real thing)

    beach_land = np.minimum(0.05 * d, 3.0)
    cliff_land = 22.0 * mi.smoothstep(0.0, 9.0, d)
    rim = mi.lerp(beach_land, cliff_land, cliff)
    reach = mi.lerp(90.0, 70.0, cliff)
    land = mi.lerp(rim, inland, mi.smoothstep(15.0, reach, d))
    land = np.maximum(land, mountain * mi.smoothstep(0.0, 12.0, d))
    beach_sea = np.maximum(0.07 * d, -22.0)
    cliff_sea = np.maximum(-12.0 + 0.08 * d, -22.0)
    sea = mi.lerp(beach_sea, cliff_sea, cliff)
    h = np.where(d >= 0, land, sea)
    return h, d, cliff, flat, mountain


# --- gameplay features (make_island.build, from "Flat places to build" on) ----------

def add_features(h):
    garage, _ = mi.ellipse_mask(-80, 0, 100, 100, 40)
    farm, _, _ = mi.rect_mask(-350, -230, 160, 100, 30)
    h = mi.flatten(h, garage, 6.0)
    h = mi.flatten(h, farm, 8.0)
    airstrip, _, _ = mi.rect_mask(400, -285, 220, 56, 15)
    h = mi.flatten(h, airstrip, 56.0)

    X, Z = mi.X, mi.Z
    _, r = mi.ellipse_mask(290, -50, 150, 110, 1)
    rim_ring = 1.0 - mi.smoothstep(1.25, 1.6, r)
    h = mi.lerp(h, np.maximum(h, 16.0), rim_ring)
    t = np.clip((r - 0.55) / 0.45, 0, 1) * 3.0
    step = np.floor(np.minimum(t, 2.999))
    terraces = 3.0 + 4.3 * (step + mi.smoothstep(0.75, 1.0, t - step))
    h = np.where(r < 1.0, terraces, h)
    h = mi.road(h, [(105, -45, 16.0), (195, -45, 3.0)], 4.0, 4.0)
    h = mi.road(h, [(350, 110, 16.0), (330, 25, 3.0)], 4.0, 4.0)
    h = mi.road(h, [(480, -70, 16.0), (395, -60, 3.0)], 4.0, 4.0)

    climb = [(105, -160, 8.0), (320, -190, 30.0), (190, -230, 46.0), (330, -268, 56.0)]
    h = mi.road(h, climb, 5.0, 8.0)
    for x, z, height in climb[1:3]:
        pad, _ = mi.ellipse_mask(x, z, 13, 13, 6)
        h = mi.flatten(h, pad, height)

    apron, _, _ = mi.rect_mask(-405, 60, 170, 70, 25)
    h = mi.flatten(h, apron, 1.6)
    east_apron, _, _ = mi.rect_mask(-300, 150, 40, 80, 20)
    h = mi.flatten(h, east_apron, 1.6)
    bay, _ = mi.ellipse_mask(-410, 165, 95, 72, 25)
    h = np.minimum(h, mi.lerp(h, -6.0, bay))
    h = mi.road(h, [(-290, 150, 1.6), (-350, 150, -3.0)], 6.0, 4.0)

    basin, _ = mi.ellipse_mask(220, 280, 170, 110, 80)
    h = np.minimum(h, mi.lerp(h, -28.0, basin))

    for ix, iz, r, top, is_flat in [(60, 215, 28, 8, False), (100, 320, 50, 3, True), (-120, 330, 30, 6, False),
                                    (300, 385, 22, 10, False), (430, 320, 26, 7, False)]:
        dist = np.hypot(X - ix, Z - iz)
        if is_flat:
            isle = mi.lerp(top, -14.0, mi.smoothstep(0.6 * r, 1.4 * r, dist))
        else:
            isle = mi.lerp(top, -14.0, np.clip(dist / (1.3 * r), 0, 1) ** 0.8)
        h = np.where(dist < 1.4 * r, np.maximum(h, isle), h)

    bridge, _, _ = mi.rect_mask(30, -91, 70, 10, 12)
    h = mi.flatten(h, bridge, 6.5)

    waters = [w for w in mi.SETTINGS["waters"] if "depth" in w and not w["name"].startswith("River")]
    for w in waters:
        m, u, v = mi.rect_mask(w["center"][0], w["center"][1], w["size"][0], w["size"][1], 0.01, w.get("yaw", 0.0))
        bank = (np.abs(u) < w["size"][0] / 2 + 10) & (np.abs(v) <= w["size"][1] / 2)
        h = np.where(bank, np.maximum(h, w["level"] + w["bank"]), h)
    for w in waters:
        m, u, v = mi.rect_mask(w["center"][0], w["center"][1], w["size"][0], w["size"][1], 0.01, w.get("yaw", 0.0))
        inside = (np.abs(u) <= w["size"][0] / 2) & (np.abs(v) <= w["size"][1] / 2)
        bed = w["level"] - w["depth"] * (1.0 - 0.6 * (2 * np.abs(u) / w["size"][0]) ** 2)
        h = np.where(inside, np.minimum(h, bed), h)
    return fill_river_boxes(carve_river(h))


def feature_mask():
    """1 where make_island's features or the town need smooth ground (detail fades out there)."""
    X, Z = mi.X, mi.Z
    m = np.zeros(X.shape)
    shapes = [mi.ellipse_mask(-80, 0, 110, 110, 40)[0], mi.rect_mask(-350, -230, 170, 110, 30)[0],
              mi.rect_mask(400, -285, 230, 66, 20)[0], mi.ellipse_mask(290, -50, 175, 135, 25)[0],
              mi.rect_mask(-405, 60, 180, 80, 25)[0], mi.rect_mask(-300, 150, 50, 90, 20)[0],
              mi.rect_mask(30, -91, 80, 20, 15)[0]]
    for s in shapes:
        m = np.maximum(m, s)

    def segs(points, half, blend):
        nonlocal m
        for (ax, az), (bx, bz) in zip(points, points[1:]):
            dx, dz = bx - ax, bz - az
            t = np.clip(((X - ax) * dx + (Z - az) * dz) / max(dx * dx + dz * dz, 1e-9), 0, 1)
            dd = np.hypot(X - (ax + t * dx), Z - (az + t * dz))
            m = np.maximum(m, 1.0 - mi.smoothstep(half, half + blend, dd))

    # The quarry ramps and the switchback.
    segs([(105, -45), (195, -45)], 6, 10)
    segs([(350, 110), (330, 25)], 6, 10)
    segs([(480, -70), (395, -60)], 6, 10)
    segs([(105, -160), (320, -190), (190, -230), (330, -268)], 8, 14)
    # The river: smooth banks right by the water (wider in the lowlands, where you drive).
    f = river_fields()
    dn = f["dist"] - f["width"] / 2.0
    reachw = np.where(f["slope"] > 0.5, 4.0, 10.0)
    m = np.maximum(m, 1.0 - mi.smoothstep(reachw, reachw + 16.0, dn))
    # The Farm pond.
    for w in mi.SETTINGS["waters"]:
        if "depth" in w and not w["name"].startswith("River"):
            mm, u, v = mi.rect_mask(w["center"][0], w["center"][1], w["size"][0] + 30, w["size"][1] + 30, 25, w.get("yaw", 0.0))
            m = np.maximum(m, mm)
    # Town roads.
    rw = TOWN.get("road_width", 8.0) / 2 + 4
    for r in TOWN["roads"]:
        if "loop" in r:
            c, rad = r["loop"]["center"], r["loop"]["radius"]
            ring = np.abs(np.hypot(X - c[0], Z - c[1]) - rad)
            m = np.maximum(m, 1.0 - mi.smoothstep(rw, rw + 14, ring))
        else:
            segs([tuple(p) for p in r["points"]], rw, 14)
    # Buildings: a disc a bit wider than each footprint.
    for b in TOWN["buildings"]:
        cx, cz = b["center"]
        rad = b.get("radius", 0.0)
        if "size" in b:
            rad = 0.5 * math.hypot(b["size"][0], b["size"][1])
        m = np.maximum(m, 1.0 - mi.smoothstep(rad + 6, rad + 22, np.hypot(X - cx, Z - cz)))
    return np.clip(m, 0, 1)



# --- the river --------------------------------------------------------------------------
# One river, from a tarn in the Peaks to the Basin. Each reach is flat water at one level
# (the game's water is flat rectangles), so the river steps down: little cascades in the
# mountains, a big waterfall into a gorge, then slow meanders past the Garage. A reach
# starts where the one before it ends. level None = the estuary: carved below sea level,
# the sea's water covers it. slope = how steep the valley sides are (rise over run).
# It must still pass under the Bridge in island.tscn: (30, -91), deck 6.5 m, 38 m long.
RIVER = [
    dict(name="RiverTarn", level=44.0, width=30, lake=True, depth=2.5, bank=1.0, slope=0.8,
         points=[(54, -393), (47, -378), (40, -363)]),
    dict(name="RiverHigh1", level=40.5, width=8, depth=1.2, bank=1.0, slope=0.9,
         points=[(40, -363), (33, -347), (37, -329)]),
    dict(name="RiverHigh2", level=37.0, width=8, depth=1.2, bank=1.0, slope=0.9,
         points=[(37, -329), (31, -311), (24, -293)]),
    dict(name="RiverLip", level=33.5, width=9, depth=1.5, bank=1.0, slope=1.0,
         points=[(24, -293), (27, -273), (21, -254), (19, -238)]),
    dict(name="RiverFallsPool", level=10.0, width=26, lake=True, depth=4.0, bank=1.2, slope=2.2,
         points=[(19, -238), (17, -218), (21, -194)]),
    dict(name="RiverGarage", level=5.0, width=14, depth=3.0, bank=1.5, slope=0.3,
         points=[(21, -194), (31, -172), (45, -153), (43, -131), (27, -117), (29, -103),
                 (30, -91), (32, -78), (41, -62), (42, -46)]),
    dict(name="RiverMeadow", level=3.0, width=15, depth=2.5, bank=1.3, slope=0.25,
         points=[(42, -46), (37, -28), (38, -10), (45, 8), (46, 26), (56, 44), (72, 58)]),
    dict(name="RiverLower", level=1.5, width=17, depth=2.5, bank=1.1, slope=0.2,
         points=[(72, 58), (86, 74), (94, 92), (104, 108)]),
    dict(name=None, level=None, width=20, depth=2.5, bank=0.5, slope=0.1,
         points=[(104, 108), (112, 124), (118, 140), (124, 158)]),
]


def river_line(step=0.5):
    """Dense samples along a smooth curve through all the points, and which reach each is in."""
    from scipy.interpolate import CubicSpline
    pts, owner = [], []
    for k, r in enumerate(RIVER):
        for j, p in enumerate(r["points"]):
            if k > 0 and j == 0:
                continue  # shared with the reach before
            pts.append(p)
            owner.append(k)
    pts = np.array(pts, float)
    seg = np.hypot(*np.diff(pts, axis=0).T)
    t = np.concatenate([[0], np.cumsum(seg)])
    cs = CubicSpline(t, pts, bc_type="natural")
    tt = np.arange(0, t[-1], step)
    line = cs(tt)
    # The step between reach k and k+1 is at the knot of reach k+1's first point.
    starts = [0.0] + [t[owner.index(k) - 1] for k in range(1, len(RIVER))]
    reach = np.searchsorted(np.array(starts), tt, side="right") - 1
    bounds = np.array(starts + [t[-1]])
    # Width per sample: a "lake" reach is oval (narrow at both ends), the rest keep their width.
    wid = np.array([RIVER[k]["width"] for k in reach], float)
    for k, r in enumerate(RIVER):
        if r.get("lake"):
            sel = reach == k
            frac = (tt[sel] - bounds[k]) / (bounds[k + 1] - bounds[k])
            wid[sel] *= np.maximum(0.3, np.sin(np.pi * frac) ** 0.6)
    return line, tt, reach, bounds, wid


_RIVER_CACHE = {}


def river_fields():
    """Per pixel: distance to the river's centre line, and that bit of river's numbers."""
    key = mi.X.shape
    if key in _RIVER_CACHE:
        return _RIVER_CACHE[key]
    from scipy.spatial import cKDTree
    line, tt, reach, bounds, wid = river_line()
    dist, idx = cKDTree(line).query(np.stack([mi.X.ravel(), mi.Z.ravel()], axis=1))
    dist = dist.reshape(key)
    k = reach[idx].reshape(key)
    s = tt[idx].reshape(key)
    col = lambda name, none=0.0: np.array([none if r[name] is None else r[name] for r in RIVER])[k]
    f = dict(dist=dist, k=k, s=s, level=col("level", 0.0), width=wid[idx].reshape(key), depth=col("depth"),
             bank=col("bank"), slope=col("slope"), to_end=bounds[k + 1] - s,
             estuary=np.array([r["level"] is None for r in RIVER])[k])
    _RIVER_CACHE[key] = f
    return f


def carve_river(h, base=None):
    """Cuts the river's valley, banks and bed into h (and builds banks where the land is low)."""
    f = river_fields()
    L, W, D, bh, sv = f["level"], f["width"], f["depth"], f["bank"], f["slope"]
    dn = f["dist"] - W / 2.0  # < 0 in the channel
    wb = 5.0  # flat bank each side
    valley = L + bh + sv * np.maximum(0.0, dn - wb)
    h = np.minimum(h, valley)
    # Low land beside the river is built up to a bank, so no dry hollows sit below the water.
    bank = L + np.minimum(bh, 0.25 + 0.5 * np.maximum(dn, 0.0))
    fill = 1.0 - mi.smoothstep(wb + 2.0, wb + 12.0, dn)
    fill = np.where(f["estuary"], 0.0, fill)  # the estuary only cuts the beach, no banks out to sea
    h = np.where(dn >= 0, np.maximum(h, mi.lerp(h, bank, fill)), h)
    # The bed: deepest in the middle, shallow over the last few metres before each step
    # (a riffle at the lip of each cascade).
    last = (f["k"] < len(RIVER) - 1)
    riffle = np.where(last & ~f["estuary"], np.clip(f["to_end"] / 12.0, 0.12, 1.0), 1.0)
    bed = L - D * riffle * (1.0 - np.clip(f["dist"] / (W / 2.0), 0, 1) ** 2)
    h = np.where(dn < 0, np.minimum(h, bed), h)
    return h


def river_pieces(piece=50.0, margin=5.0):
    """Covers each reach with a few turned rectangles (the game's water is rectangles).

    A rectangle can be wider than the river: the ground inside it is kept above the
    water (fill_river_boxes), so the shoreline you see is where the ground meets the
    water, not the rectangle's edge. Pieces are cut where the river runs straightest,
    so neighbours barely overlap, and a piece that ends at a cascade is lined up with
    the river there, so its edge is the lip of the cascade.
    """
    line, tt, reach, bounds, wid = river_line()
    tang = np.gradient(line, axis=0)
    tang /= np.hypot(*tang.T)[:, None]
    ang = np.unwrap(np.arctan2(tang[:, 0], tang[:, 1]))
    curv = np.abs(np.gradient(ang))
    out = []
    for k, r in enumerate(RIVER):
        if r["level"] is None:
            continue
        idx = np.nonzero(reach == k)[0]
        if k + 1 < len(RIVER):
            idx = np.append(idx, idx[-1] + 1)
        length = tt[idx[-1]] - tt[idx[0]]
        n = max(1, int(round(length / piece)))
        cuts = [0]
        for j in range(1, n):
            c = int(len(idx) * j / n)
            w = max(2, len(idx) // (4 * n))
            lo, hi = max(1, c - w), min(len(idx) - 2, c + w)
            cuts.append(lo + int(np.argmin(curv[idx[lo:hi]])))
        cuts.append(len(idx) - 1)
        boxes = []
        for j in range(n):
            seg = idx[cuts[j]:cuts[j + 1] + 1]
            P = line[seg]
            if j == n - 1 and k + 1 < len(RIVER):
                axis = tang[seg[-1]]  # lined up with the river at the lip
            else:
                axis = P[-1] - P[0]
                axis = axis / np.hypot(*axis)
            boxes.append([P, axis])
        for j, (P, axis) in enumerate(boxes):
            perp = np.array([axis[1], -axis[0]])
            v = P @ axis
            u = P @ perp
            v0, v1 = v[0], v[-1]
            half = r["width"] / 2.0 + margin
            # Reach past an inner cut far enough to close the wedge between turned pieces.
            for nb, side in ((j - 1, 0), (j + 1, 1)):
                if 0 <= nb < len(boxes):
                    da = abs(math.atan2(axis[0] * boxes[nb][1][1] - axis[1] * boxes[nb][1][0],
                                        axis @ boxes[nb][1]))
                    e = (half + np.abs(u - u.mean()).max()) * math.tan(da / 2.0) + 0.5
                    if side == 0:
                        v0 -= e
                    else:
                        v1 += e
            umin, umax = u.min() - half, u.max() + half
            c = axis * (v0 + v1) / 2.0 + perp * (umin + umax) / 2.0
            yaw = math.degrees(math.atan2(axis[0], axis[1]))
            name = r["name"] if n == 1 else f"{r['name']}_{j + 1}"
            out.append(dict(name=name, reach=k, center=c, axis=axis, size=(umax - umin, v1 - v0), yaw=yaw,
                            level=r["level"], width=r["width"], samples=P))
    return out


def river_waters():
    """The water rectangles for data/island.json."""
    return [{"name": p["name"], "center": [round(float(p["center"][0]), 1), round(float(p["center"][1]), 1)],
             "size": [round(float(p["size"][0]), 1), round(float(p["size"][1]), 1)], "yaw": round(p["yaw"], 1),
             "level": p["level"]} for p in river_pieces()]


def fill_river_boxes(h):
    """Inside each water rectangle, ground that isn't this reach's channel stays above the
    water (with a little room, since the game smooths the heights), so no stray puddles."""
    from scipy.spatial import cKDTree
    X, Z = mi.X, mi.Z
    for p in river_pieces():
        a = math.radians(p["yaw"])
        u = (X - p["center"][0]) * math.cos(a) - (Z - p["center"][1]) * math.sin(a)
        v = (X - p["center"][0]) * math.sin(a) + (Z - p["center"][1]) * math.cos(a)
        grow = 3.0
        inside = (np.abs(u) <= p["size"][0] / 2 + grow) & (np.abs(v) <= p["size"][1] / 2 + grow)
        # Only the river's own pieces of this reach count as "its channel".
        line, tt, reach, bounds, wid = river_line()
        own = reach == p["reach"]
        d, j = cKDTree(line[own]).query(np.stack([X[inside], Z[inside]], axis=1))
        dn = d - wid[own][j] / 2.0
        hv = h[inside]
        lift = p["level"] + np.minimum(1.0, 0.25 + 0.5 * np.maximum(dn, 0.0))
        hv = np.where(dn > 0.0, np.maximum(hv, lift), hv)
        h[inside] = hv
    return h

# --- noise ---------------------------------------------------------------------------

def spectral_noise(n, beta, rng, lo_cut=2.0):
    """Gaussian noise with a 1/f^beta power spectrum (periodic, normalised to std 1)."""
    kx = np.fft.fftfreq(n) * n
    k = np.hypot(*np.meshgrid(kx, kx))
    amp = np.where(k > lo_cut, np.maximum(k, 1e-9) ** (-beta / 2.0), 0.0)
    f = (rng.normal(size=(n, n)) + 1j * rng.normal(size=(n, n))) * amp
    out = np.real(np.fft.ifft2(f))
    return (out - out.mean()) / out.std()


def ridged(n, rng, octaves=6):
    out = np.zeros((n, n))
    w, tot = 1.0, 0.0
    base = 6
    for o in range(octaves):
        cells = base * 2 ** o
        g = spectral_noise(n, 3.2, rng, lo_cut=cells * 0.7)
        r = 1.0 - np.abs(np.tanh(g))
        out += w * r * r
        tot += w
        w *= 0.5
    return out / tot


# --- landscape evolution (numba) -----------------------------------------------------

@nb.njit(cache=True)
def priority_fill(h, fixed, eps):
    """Priority-flood (Barnes 2014) with epsilon: no pits, everything drains to `fixed` cells."""
    ny, nx = h.shape
    out = h.copy()
    seen = np.zeros((ny, nx), np.bool_)
    heap = [(0.0, 0, 0)]
    heap.pop()
    for y in range(ny):
        for x in range(nx):
            if fixed[y, x] or y == 0 or x == 0 or y == ny - 1 or x == nx - 1:
                seen[y, x] = True
                heapq.heappush(heap, (out[y, x], y, x))
    while len(heap) > 0:
        e, y, x = heapq.heappop(heap)
        for dy in range(-1, 2):
            for dx in range(-1, 2):
                if dy == 0 and dx == 0:
                    continue
                yy, xx = y + dy, x + dx
                if yy < 0 or xx < 0 or yy >= ny or xx >= nx or seen[yy, xx]:
                    continue
                seen[yy, xx] = True
                if out[yy, xx] <= e + eps:
                    out[yy, xx] = e + eps
                heapq.heappush(heap, (out[yy, xx], yy, xx))
    return out


@nb.njit(cache=True)
def receivers(h, fixed, cell):
    ny, nx = h.shape
    rec = np.empty(ny * nx, np.int64)
    dist = np.ones(ny * nx)
    for y in range(ny):
        for x in range(nx):
            i = y * nx + x
            rec[i] = i
            if fixed[y, x]:
                continue
            best = 0.0
            for dy in range(-1, 2):
                for dx in range(-1, 2):
                    if dy == 0 and dx == 0:
                        continue
                    yy, xx = y + dy, x + dx
                    if yy < 0 or xx < 0 or yy >= ny or xx >= nx:
                        continue
                    L = cell * (1.41421356 if dx != 0 and dy != 0 else 1.0)
                    s = (h[y, x] - h[yy, xx]) / L
                    if s > best:
                        best = s
                        rec[i] = yy * nx + xx
                        dist[i] = L
    return rec, dist


@nb.njit(cache=True)
def accumulate(order, rec, area0):
    a = area0.copy()
    for k in range(order.size - 1, -1, -1):
        i = order[k]
        r = rec[i]
        if r != i:
            a[r] += a[i]
    return a


@nb.njit(cache=True)
def incise(hf, order, rec, dist, area, K, m, dt):
    """Implicit stream-power incision, n = 1 (Braun & Willett 2013)."""
    for k in range(order.size):
        i = order[k]
        r = rec[i]
        if r == i:
            continue
        f = K * dt * area[i] ** m / dist[i]
        new = (hf[i] + f * hf[r]) / (1.0 + f)
        if new < hf[r]:
            new = hf[r] + 1e-4
        hf[i] = new
    return hf


def evolve(h, fixed, uplift, cell, iters, K, m, D, dt, log=True):
    ny, nx = h.shape
    area0 = np.full(ny * nx, cell * cell)
    for it in range(iters):
        h = h + uplift * dt * (~fixed)
        h = priority_fill(h, fixed, 1e-3)
        rec, dist = receivers(h, fixed, cell)
        flat = h.ravel().copy()
        order = np.argsort(flat, kind="stable")
        area = accumulate(order, rec, area0)
        flat = incise(flat, order, rec, dist, area, K, m, dt)
        h = flat.reshape(ny, nx)
        # Hillslope diffusion (explicit, a few sub-steps, stable for D*dt/cell^2 < 0.25).
        sub = max(1, int(math.ceil(D * dt / (cell * cell) / 0.2)))
        for _ in range(sub):
            lap = ndimage.laplace(h, mode="nearest") / (cell * cell)
            h = np.where(fixed, h, h + D * dt / sub * lap)
        if log and (it % 25 == 0 or it == iters - 1):
            land = h[~fixed]
            print(f"  step {it:4d}: land {land.min():6.1f} .. {land.max():6.1f} m, mean {land.mean():5.1f}")
    return h


# --- putting it together ---------------------------------------------------------------

def build(seed=1, hi=1024, iters=220, detail=1.0, K=6e-4, D=2e-3):
    t0 = time.time()
    rng = np.random.default_rng(seed)
    scale = hi / SIZE
    cell = use_grid(hi)
    scaled_blur(scale)
    base, d, cliff, flat, mountain = natural_ground()
    # The river's valley is cut first, and its channel is fixed (below): side streams erode down to it.
    base = carve_river(base)
    protect = feature_mask()
    print(f"target ground at {hi}px ({cell:.2f} m/px): {time.time() - t0:.1f}s")

    land = d > 0
    mnt = np.clip(mountain / 50.0, 0, 1)
    # Detail starts right at the cliff tops but stays off the beaches.
    inland = mi.smoothstep(mi.lerp(20.0, 2.0, cliff), mi.lerp(80.0, 30.0, cliff), d)

    # Noise: rolling fBm everywhere, ridged multifractal in the Peaks.
    fbm = spectral_noise(hi, 3.4, rng, lo_cut=3.0)
    rdg = ridged(hi, rng)
    rdg = (rdg - rdg.mean()) / rdg.std()
    start = base + inland * (1 - protect) * (5.0 * fbm + mnt * 9.0 * rdg)

    # Uplift tracks the target shape, so the eroded landscape grows towards it.
    rf = river_fields()
    fixed = ~land | (d < 4.0) | (rf["dist"] < rf["width"] / 2.0)
    upl = (0.25 + np.clip(base, 0, None) / 40.0) * (1 + 0.5 * np.clip(rdg, -1, 2) * mnt) * 1e-3
    upl = upl * inland
    print("eroding...")
    h = evolve(np.where(fixed, base, np.maximum(start, 0.2)), fixed, upl, cell,
               iters=iters, K=K, m=0.45, D=D, dt=250.0)
    print(f"erosion: {time.time() - t0:.1f}s")

    # Keep the eroded valleys and ridges (anything narrower than ~90 m), but put the big
    # shape back where the game expects it, and set how deep the carving is per area:
    # gentle in the lowlands, deep in the Peaks (the model's own units don't matter).
    big = ndimage.gaussian_filter(h, 45.0 / cell)
    carve = h - big
    rms = np.sqrt(ndimage.gaussian_filter(carve * carve, 60.0 / cell)) + 1e-6
    want = 2.6 + 10.0 * mnt ** 0.8          # metres (rms) of relief
    carve = np.clip(carve / rms, -3.0, 3.0) * want
    # Valleys a little deeper than ridges are high: looks carved rather than bumpy.
    carve = np.where(carve < 0, carve * 1.2, carve * 0.9)
    nat = base + detail * inland * (1.0 - protect) * carve
    # Land stays land (no new inlets) except where it was low already,
    # and inland valleys stay above the sand line (1.2 m), so no beaches appear inland.
    soft = np.where(nat < 3.5, 3.5 - (3.5 - nat) * 0.3, nat)
    # (only where the carving went down: everything else keeps the old height exactly).
    lifted = np.minimum(base, np.maximum(soft, 2.2))
    nat = np.where(land & (d > 25) & (nat < base), lifted, nat)
    nat = np.where(land & (d > 15), np.maximum(nat, np.minimum(base, 0.6)), nat)

    # Down to the game's 512 px (area average) and add the features at 512.
    nat512 = nat.reshape(SIZE, hi // SIZE, SIZE, hi // SIZE).mean(axis=(1, 3))
    mi.blur = _orig_blur
    use_grid(SIZE)
    # Round the highest summits off softly instead of clipping them flat at `highest`.
    knee = HIGH - 12.0
    nat512 = np.where(nat512 > knee, knee + 11.0 * np.tanh((nat512 - knee) / 11.0), nat512)
    global LAST_NATURAL
    LAST_NATURAL = nat512
    out = add_features(nat512)
    print(f"done: {time.time() - t0:.1f}s")
    return np.clip(out, LOW, HIGH)


def write_waters(path):
    """Swaps the River* lines in island.json's "waters" for the new river (same one-line style)."""
    lines = open(path).read().split("\n")
    river = [i for i, l in enumerate(lines) if '"name": "River' in l]
    if river:
        at = river[0]
        lines = [l for i, l in enumerate(lines) if i not in river]
    else:
        at = next(i for i, l in enumerate(lines) if '"name": "Sea"' in l) + 1
    indent = "\t\t"
    new = [indent + json.dumps(w, separators=(", ", ": ")) + "," for w in river_waters()]
    lines[at:at] = new
    open(path, "w").write("\n".join(lines))
    print(f"wrote {len(new)} river water pieces into {path}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--iters", type=int, default=220)
    ap.add_argument("--detail", type=float, default=1.0, help="how strong the eroded detail is (0 = the old island)")
    ap.add_argument("--json", default=os.path.join(ROOT, "data", "island.json"),
                    help="island.json to update with the river's water rectangles ('' = don't)")
    ap.add_argument("--out", default=os.path.join(ROOT, mi.SETTINGS["heightmap"].replace("res://", "")))
    a = ap.parse_args()
    h = build(a.seed, iters=a.iters, detail=a.detail)
    grey = np.round((h - LOW) / (HIGH - LOW) * 255.0).astype(np.uint8)
    Image.fromarray(grey, mode="L").save(a.out)
    if a.json:
        write_waters(a.json)
    print(f"wrote {a.out}: {SIZE}x{SIZE}, heights {h.min():.1f} to {h.max():.1f} m, {(h > 0).mean() * 100:.0f}% land")


if __name__ == "__main__":
    main()
