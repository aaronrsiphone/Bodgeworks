extends SceneTree
## Headless unit test for vehicle/control_allocator.gd: proves the maths, with no
## vehicle and no physics. Runs in well under a second.
## Run: godot --headless --path . --script res://tests/allocator_test.gd

const Alloc := preload("res://vehicle/control_allocator.gd")

const UP := Vector3.UP
const RIGHT := Vector3.RIGHT
const FORWARD := Vector3.FORWARD # -z
const LAM := 1e-3

var failures := 0


func _initialize() -> void:
	_sideways_at_middle()
	_sideways_on_boom()
	_impossible_keeps_level()
	_wired_turn_balanced()
	_prefer_when_rows_off()
	_bounds()
	_cyclic_levels()
	print("RESULT allocator: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


## Weights for the six rows: [Fx, Fy, Fz, Tx, Ty, Tz].
func _w(fx := 0.0, fy := 0.0, fz := 0.0, tx := 0.0, ty := 0.0, tz := 0.0) -> PackedFloat64Array:
	return PackedFloat64Array([fx, fy, fz, tx, ty, tz])


func _solve(cols: Array, caps: Array, want: PackedFloat64Array, weight: PackedFloat64Array, prefer := []) -> PackedFloat64Array:
	var lo := PackedFloat64Array()
	var hi := PackedFloat64Array()
	var pre := PackedFloat64Array()
	var sc := PackedFloat64Array()
	for i in cols.size():
		lo.append(-caps[i])
		hi.append(caps[i])
		pre.append(prefer[i] if i < prefer.size() else 0.0)
		sc.append(caps[i])
	return Alloc.solve(cols, lo, hi, pre, sc, want, weight, LAM)


## A sideways propeller right at the centre of mass can hardly turn anything: flat
## out (1800 N) it would only make 90 N·m of turn, and shove the whole vehicle
## sideways with 1800 N. With the "don't push me sideways" row on (as the vehicle
## has it whenever it's steering), a "turn left" demand gives it almost nothing.
func _sideways_at_middle() -> void:
	var cols := [Alloc.column(RIGHT, Vector3(0, 0, 0.05))]
	var u := _solve(cols, [1800.0], PackedFloat64Array([0, 0, 0, 0, 2000, 0]), _w(1, 0, 0, 0, 1))
	check(absf(u[0]) < 150.0, "a sideways propeller at the middle gets ~0 from a yaw demand (%.0f of 1800 N)" % u[0])


## The same propeller 3 m back on a boom does the turning: 2000 N·m / 3 m ≈ 667 N.
## It still pushes the vehicle sideways a bit (like a real tail rotor), so with the
## sideways row on, the one at the middle helps in the only way it can: by pushing
## the other way to cancel that sideways shove.
func _sideways_on_boom() -> void:
	var cols := [Alloc.column(RIGHT, Vector3(0, 0, 3)), Alloc.column(RIGHT, Vector3(0, 0, 0.05))]
	var u := _solve(cols, [1800.0, 1800.0], PackedFloat64Array([0, 0, 0, 0, 2000, 0]), _w(1, 0, 0, 0, 1))
	# Pushing +x from behind the middle turns left (+y torque): arm (0,0,3) x (1,0,0) = (0,3,0).
	check(u[0] > 0.8 * 2000.0 / 3.0, "the same propeller on a boom gets most of the turn (%.0f N, ~667 would be all of it)" % u[0])
	var got := Alloc.result(cols, u)
	check(got[Alloc.TY] > 0.8 * 2000.0, "most of the turn is delivered (%.0f of 2000 N·m)" % got[Alloc.TY])
	# The one at the middle can't turn anything, but it CAN cancel the boom one's
	# sideways shove: it pushes the other way, so the vehicle turns without drifting.
	check(u[1] < -0.8 * u[0] and absf(got[Alloc.FX]) < 50.0, "...and the one at the middle pushes the other way to cancel the sideways shove (%.0f N; %.0f N left sideways)" % [u[1], got[Alloc.FX]])
	# Without the sideways row, nothing stops the boom one doing it all exactly.
	u = _solve(cols, [1800.0, 1800.0], PackedFloat64Array([0, 0, 0, 0, 2000, 0]), _w(0, 0, 0, 0, 1))
	check(absf(Alloc.result(cols, u)[Alloc.TY] - 2000.0) < 5.0, "with only the turn row on, the turn is met exactly (%.0f N·m)" % Alloc.result(cols, u)[Alloc.TY])


## Two lift propellers, 1 m either side of the middle, 500 N each at most. Ask for
## 3000 N up (impossible) AND no roll. Level matters more than height, so both run
## flat out and evenly: height comes up short, but it stays level.
func _impossible_keeps_level() -> void:
	var cols := [Alloc.column(UP, Vector3(-1, 0, 0)), Alloc.column(UP, Vector3(1, 0, 0))]
	var want := PackedFloat64Array([0, 3000, 0, 0, 0, 0])
	var u := _solve(cols, [500.0, 500.0], want, _w(0, 1.0, 0, 1000.0, 0, 1000.0))
	var got := Alloc.result(cols, u)
	check(absf(u[0] - 500.0) < 1.0 and absf(u[1] - 500.0) < 1.0, "an impossible climb runs both lift propellers flat out (%.0f, %.0f N)" % [u[0], u[1]])
	check(absf(got[Alloc.TZ]) < 1.0, "...and keeps it level: no roll (%.2f N·m)" % got[Alloc.TZ])
	# Now ask for a roll it can't fully give too: with 400 N of height wanted and a
	# huge roll, the roll (heavier) is served first and the height is what suffers.
	want = PackedFloat64Array([0, 400, 0, 0, 0, 2000])
	u = _solve(cols, [500.0, 500.0], want, _w(0, 1.0, 0, 1000.0, 0, 1000.0))
	got = Alloc.result(cols, u)
	check(got[Alloc.TZ] > 900.0, "when it can't do both, the heavier row (turn) wins (%.0f of 2000 N·m)" % got[Alloc.TZ])


## A wired propeller isn't in the solve: its push is known, so it goes into "want"
## with the opposite sign. Here a wired sideways propeller 3 m back pushes 900 N
## (2700 N·m of turn). The only free one, 2 m in front pointing the same way, has
## to push 1350 N to cancel the turn.
func _wired_turn_balanced() -> void:
	var wired_col := Alloc.column(RIGHT, Vector3(0, 0, 3))
	var wired_push := 900.0
	var cols := [Alloc.column(RIGHT, Vector3(0, 0, -2))]
	var want := PackedFloat64Array()
	want.resize(6)
	for r in 6:
		want[r] = -wired_col[r] * wired_push # "want no turn overall" minus what the wired one already does
	var u := _solve(cols, [1800.0], want, _w(0, 0, 0, 0, 1))
	check(absf(u[0] - 1350.0) < 20.0, "a wired propeller's turn is balanced by the free one (%.0f N, want 1350)" % u[0])
	var total := wired_col[Alloc.TY] * wired_push + Alloc.result(cols, u)[Alloc.TY]
	check(absf(total) < 30.0, "...so the vehicle doesn't turn (%.0f N·m left over)" % total)


## With every row switched off, each propeller just takes its preferred push.
## (This is what keeps cars, boats and planes driving exactly as before.)
func _prefer_when_rows_off() -> void:
	var cols := [Alloc.column(FORWARD, Vector3(-1, 0, 2)), Alloc.column(FORWARD, Vector3(1, 0, 2))]
	var u := _solve(cols, [1800.0, 1800.0], PackedFloat64Array([0, 0, 0, 0, 0, 0]), _w(), [700.0, 700.0])
	check(absf(u[0] - 700.0) < 0.01 and absf(u[1] - 700.0) < 0.01, "rows off: each propeller takes its preferred push (%.1f, %.1f N)" % [u[0], u[1]])


## Limits are respected even when the demand is silly, and a propeller pinned at a
## limit is let go again when it's no longer needed there.
func _bounds() -> void:
	var cols := [Alloc.column(UP, Vector3(0, 0, -1)), Alloc.column(UP, Vector3(0, 0, 1)), Alloc.column(UP, Vector3(0, 0, 0))]
	var lo := PackedFloat64Array([0, 0, 0])
	var hi := PackedFloat64Array([300, 300, 300])
	var pre := PackedFloat64Array([0, 0, 0])
	var sc := PackedFloat64Array([300, 300, 300])
	var u := Alloc.solve(cols, lo, hi, pre, sc, PackedFloat64Array([0, 5000, 0, 0, 0, 0]), _w(0, 1), LAM)
	check(u[0] <= 300.0 and u[1] <= 300.0 and u[2] <= 300.0 and u[0] >= 0.0, "pushes stay within their limits (%.0f, %.0f, %.0f)" % [u[0], u[1], u[2]])
	u = Alloc.solve(cols, lo, hi, pre, sc, PackedFloat64Array([0, 600, 0, 0, 0, 0]), _w(0, 1, 0, 100, 0, 100), LAM)
	var got := Alloc.result(cols, u)
	check(absf(got[Alloc.FY] - 600.0) < 5.0 and absf(got[Alloc.TX]) < 5.0, "an easy demand is met exactly (%.0f N up, %.1f N·m pitch)" % [got[Alloc.FY], got[Alloc.TX]])


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


## One main rotor straight above the centre of mass (1.3 m up), pushing up. On its
## own it can't make a levelling turn: its push goes through the middle. With its
## two cyclic TILT columns (a push at right angles, up to tan 12° of the weight, as
## force_model.gd adds them), a "roll back level" demand is met by tilting, while
## it still holds the weight up.
func _cyclic_levels() -> void:
	var arm := Vector3(0, 1.3, 0)
	var weight_n := 3000.0
	var tilt_cap := tan(deg_to_rad(12.0)) * weight_n
	var want := PackedFloat64Array([0, weight_n, 0, 200.0, 0, 0]) # hold the weight, roll 200 N·m
	var w := _w(0, 10, 0, 100, 0, 100)
	var alone := _solve([Alloc.column(UP, arm)], [7200.0], want, w)
	var tilted := _solve([Alloc.column(UP, arm), Alloc.column(FORWARD, arm), Alloc.column(RIGHT, arm)], [7200.0, tilt_cap, tilt_cap], want, w)
	var roll := Alloc.column(FORWARD, arm)[Alloc.TX] * tilted[1]
	check(absf(alone[0] - weight_n) < 30.0, "one rotor alone holds the weight up (%.0f N)" % alone[0])
	check(absf(roll - 200.0) < 10.0, "with cyclic, tilting it makes the levelling turn (%.0f of 200 N·m)" % roll)
	check(absf(tilted[0] - weight_n) < 30.0 and absf(tilted[2]) < 1.0, "...still holding the weight, and not tilting the other way (%.0f N, %.1f)" % [tilted[0], tilted[2]])
