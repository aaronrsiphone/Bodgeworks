#!/usr/bin/env python3
"""Plots a flight log from tests/flight_log.gd, next to a simple helicopter model.

    python3 tests/plot_flight.py log.csv [more.csv ...] -o out.png
    python3 tests/plot_flight.py --plane plane.csv -o out.png   (a plane: see plot_plane)

The log's sidecar (log.json) gives the helicopter's numbers. The "simple model" is
what an ideal helicopter with the same numbers would do:
  - Turning: it spins round at the rate A/D ask for (turn_rate), getting there as
    fast as its tail rotor can push: inertia * dw/dt = clamp(I * yaw_gain * (w_wanted - w),
    +-tail_force * tail_arm). Nothing else pushes it round.
  - Flying forwards: it speeds up towards fly_speed, no faster than leaning
    max_lean allows (g * tan(max_lean)), and slows down the same way.
Needs matplotlib (pip install matplotlib).
"""
import csv
import json
import math
import os
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402


def load(path):
    with open(path) as f:
        rows = list(csv.DictReader(f))
    cols = {k: [float(r[k]) for r in rows] for k in rows[0]}
    meta_path = os.path.splitext(path)[0] + ".json"
    meta = json.load(open(meta_path)) if os.path.exists(meta_path) else {}
    return cols, meta


def model_yaw(c, meta):
    """Yaw rate (deg/s) of the ideal helicopter, given the same turn it asked for
    (yaw_rate_wanted: A/D x turn rate, less when flying forwards)."""
    inertia = meta["inertia"][1]
    tau_max = meta["tail_force"] * meta["tail_arm"]
    gain = meta["yaw_gain"]
    w = 0.0
    out = []
    t_prev = c["t"][0]
    for t, wanted in zip(c["t"], c["yaw_rate_wanted"]):
        dt = t - t_prev
        t_prev = t
        want = math.radians(wanted)
        tau = max(-tau_max, min(tau_max, inertia * gain * (want - w)))
        w += tau / inertia * dt
        out.append(math.degrees(w))
    return out


def model_speed(c, meta):
    """Forward speed (m/s) of the ideal helicopter, given the same fly commands."""
    a_max = 9.8 * math.tan(math.radians(meta["max_lean_deg"]))
    v = 0.0
    out = []
    t_prev = c["t"][0]
    for t, fly in zip(c["t"], c["fly_y"]):
        dt = t - t_prev
        t_prev = t
        want = fly * meta["fly_speed"]
        v += max(-a_max * dt, min(a_max * dt, want - v))
        out.append(v)
    return out


def shade(ax, c):
    """Shade when each command is held: orange = A/D, green = W, blue = up arrow."""
    t0 = c["t"]
    for a in ax:
        for key, colour in [("steer", "#ffd9a0"), ("fly_y", "#c8e6ff"), ("throttle", "#d6f5d6")]:
            on = [abs(v) > 0.01 for v in c[key]]
            start = None
            for t, o in zip(t0 + [t0[-1]], on + [False]):
                if o and start is None:
                    start = t
                if not o and start is not None:
                    a.axvspan(start, t, color=colour, alpha=0.35, lw=0)
                    start = None


def plot_plane(logs, out):
    """A plane's flight next to what a simple, well-behaved plane would do:
    - a coordinated turn: it banks, and the bank angle sets the turn rate
      (tan(bank) = speed x turn rate / g), with no sideslip (the air comes from
      straight ahead);
    - level flight: the flight path angle (pitch minus angle of attack) stays near 0
      unless the pilot asks to climb.
    """
    fig, ax = plt.subplots(6, 1, figsize=(12, 18), sharex=True)
    name0, c0, _ = logs[0]
    shade(ax, {**c0, "throttle": [0.0] * len(c0["t"])})  # (W is held all along; don't shade it)
    ax[0].set_title("Plane. Orange = A/D held (turn). Blue = an up/down arrow held (dive/climb). W (full throttle) is held all along.")
    for name, c, _ in logs:
        ax[0].plot(c["t"], c["steer"], "k--", label="A/D (+1 = A, left)")
        ax[0].plot(c["t"], [v / 90.0 for v in c["yaw_rate"]], label=f"yaw rate / 90 deg/s ({name})")
        ax[0].plot(c["t"], [v / 90.0 for v in c["roll_rate"]], label=f"roll rate / 90 deg/s ({name})")
    ax[0].set_ylabel("command / rate")

    for name, c, _ in logs:
        needed = [math.degrees(math.atan2(v * math.radians(w), 9.8)) if v > 3 else 0.0
                  for v, w in zip(c["airspeed"], c["yaw_rate"])]
        ax[1].plot(c["t"], needed, color="#888", lw=2.5, alpha=0.6, label="bank a coordinated turn at this turn rate needs")
        ax[1].plot(c["t"], c["roll"], label=f"bank, + = left wing down ({name})")
        ax[1].plot(c["t"], c["beta"], label=f"sideslip, + = air from the right ({name}); a good plane keeps ~0")
    ax[1].set_ylabel("degrees")

    for name, c, _ in logs:
        ax[2].plot(c["t"], c["y"], label=f"height ({name})")
        ax[2].plot(c["t"], c["airspeed"], label=f"airspeed m/s ({name})")
        if "hold_height" in c:
            ax[2].plot(c["t"], [h if f else float("nan") for h, f in zip(c["hold_height"], c["flying"])], "--",
                       label=f"height the flight computer holds ({name})")
    ax[2].axhline(15, color="#888", ls=":", label="about take-off speed (15 m/s)")
    ax[2].set_ylabel("m and m/s")

    for name, c, _ in logs:
        gamma = [p - a for p, a in zip(c["pitch"], c["alpha"])]
        ax[3].plot(c["t"], c["pitch"], label=f"pitch, + = nose up ({name})")
        ax[3].plot(c["t"], c["alpha"], label=f"angle of attack ({name})")
        ax[3].plot(c["t"], gamma, ":", label=f"flight path angle = climb angle ({name})")
    ax[3].axhline(0, color="#888", lw=2.5, alpha=0.6, label="simple plane: level unless asked to climb")
    ax[3].set_ylabel("degrees")

    for name, c, _ in logs:
        ax[4].plot(c["t"], c["left_push"], label=f"left propeller push ({name})")
        ax[4].plot(c["t"], c["right_push"], label=f"right propeller push ({name})")
    ax[4].set_ylabel("N (- = backwards)")

    for name, c, _ in logs:
        ax[5].plot(c["t"], c["left_swivel"], label=f"left propeller swivel ({name})")
        ax[5].plot(c["t"], c["right_swivel"], label=f"right propeller swivel ({name})")
        ax[5].plot(c["t"], [w * 10 for w in c["wheels_down"]], ":", label=f"wheels on the ground x 10 ({name})")
    ax[5].set_ylabel("degrees")
    ax[5].set_xlabel("time (s)")

    for a in ax:
        a.grid(alpha=0.3)
        a.legend(loc="upper left", fontsize=8)
    fig.tight_layout()
    fig.savefig(out, dpi=80)
    print("wrote", out)


def main():
    args = sys.argv[1:]
    out = "flight.png"
    plane = "--plane" in args
    if plane:
        args.remove("--plane")
    if "-o" in args:
        i = args.index("-o")
        out = args[i + 1]
        del args[i:i + 2]
    logs = [(os.path.splitext(os.path.basename(p))[0], *load(p)) for p in args]
    if plane:
        plot_plane(logs, out)
        return

    fig, ax = plt.subplots(6, 1, figsize=(12, 18), sharex=True)
    first, c0, meta0 = logs[0]
    t0 = c0["t"]
    shade(ax, c0)
    ax[0].set_title("Shading: green = W (climb), orange = A/D (turn), blue = up arrow (fly forwards)")

    ax[0].plot(t0, c0["yaw_rate_wanted"], "k--", label="yaw rate asked for (A/D x turn rate)")
    if meta0:
        ax[0].plot(t0, model_yaw(c0, meta0), color="#888", lw=2.5, alpha=0.6, label="simple helicopter model")
    for name, c, _ in logs:
        ax[0].plot(c["t"], c["yaw_rate"], label=f"yaw rate ({name})")
    ax[0].set_ylabel("yaw rate (deg/s, + = left)")

    for name, c, _ in logs:
        ax[1].plot(c["t"], c["tail_push"], label=f"tail rotor push ({name})")
    ax[1].set_ylabel("tail rotor (N)")

    for name, c, _ in logs:
        ax[2].plot(c["t"], c["main_push"], label=f"main rotor push ({name})")
        ax[2].plot(c["t"], c["budget_used"], ":", label=f"all rotors together ({name})")
    ax[2].set_ylabel("main rotor (N)")

    for name, c, _ in logs:
        ax[3].plot(c["t"], c["pitch"], label=f"pitch, + = nose up ({name})")
        ax[3].plot(c["t"], c["roll"], label=f"roll ({name})")
        ax[3].plot(c["t"], c["main_tilt_deg"], ":", label=f"main rotor tilt ({name})")
    ax[3].set_ylabel("degrees")

    if meta0:
        ax[4].plot(t0, model_speed(c0, meta0), color="#888", lw=2.5, alpha=0.6, label="simple model: forward speed")
    for name, c, _ in logs:
        ax[4].plot(c["t"], c["v_fwd"], label=f"forward speed ({name})")
        ax[4].plot(c["t"], c["v_right"], label=f"sideways speed, + = right ({name})")
    ax[4].set_ylabel("m/s")

    for name, c, _ in logs:
        ax[5].plot(c["t"], c["y"], label=f"height ({name})")
    ax[5].set_ylabel("height (m)")
    ax[5].set_xlabel("time (s)")

    for a in ax:
        a.grid(alpha=0.3)
        a.legend(loc="upper left", fontsize=8)
    fig.tight_layout()
    fig.savefig(out, dpi=80)
    print("wrote", out)


if __name__ == "__main__":
    main()
