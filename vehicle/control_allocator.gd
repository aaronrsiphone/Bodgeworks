extends RefCounted
## Control allocation: shares out a wanted push and turn between the propellers.
##
## The force model (force_model.gd) decides WHAT it wants: "push me forwards this hard",
## "turn me left this hard", "hold me up and keep me level". This file decides
## HOW HARD EACH PROPELLER PUSHES to get as close to that as it can.
##
## It never asks "what kind of propeller is this?". It only looks at what one newton
## of push from each propeller would do:
##   - which way it pushes the vehicle (a force: x, y, z)
##   - how much it turns the vehicle (a torque: x, y, z), which depends on how far
##     from the middle (the centre of mass) it is and which way it points.
## Those six numbers are the propeller's COLUMN. A propeller out on a tail boom,
## pointing sideways, has a big "turn round up" number, so when you steer, it does
## the turning. The same propeller right in the middle has a zero there, so steering
## leaves it alone. Nobody had to label it "tail rotor".
##
## The maths: find pushes u (one per propeller) that make
##     sum over rows  W_r * (B_r . u - want_r)^2  +  lambda * sum_i ((u_i - prefer_i) / scale_i)^2
## as small as possible, with each u_i between lo_i and hi_i. That's a "bounded,
## weighted least squares" problem:
##   - B is the matrix of columns (6 rows x n propellers), want is the wanted push and turn.
##   - W_r says how much each row matters. A row with weight 0 is switched off.
##     Big weights win when the propellers can't do everything at once.
##   - lambda is a small nudge towards prefer_i (usually 0): a propeller that can't help
##     with anything gets prefer_i, so it doesn't waste the battery.
##
## It's loaded with preload (not class_name), so it works on any checkout without
## Godot rebuilding its class list. It has no state, so tests can call it directly.

## The six rows, in order. F = force (push), T = torque (turn).
const FX := 0
const FY := 1
const FZ := 2
const TX := 3
const TY := 4
const TZ := 5
const ROWS := 6


## One propeller's column: the force and torque one newton of push gives.
## dir: which way it pushes (unit vector). arm: from the centre of mass to the propeller.
## Both in the same directions (e.g. the vehicle's own). Returns 6 numbers.
static func column(dir: Vector3, arm: Vector3) -> PackedFloat64Array:
	var t := arm.cross(dir)
	return PackedFloat64Array([dir.x, dir.y, dir.z, t.x, t.y, t.z])


## Solves for each propeller's push. All arrays have one entry per propeller except
## want and weight (6 each, one per row).
##   cols:    columns from column()
##   lo, hi:  the least and most each propeller may push (N; negative = backwards)
##   prefer:  the push it settles on when nothing else needs it (usually 0)
##   scale:   a typical push for it (its strongest push), so lambda treats all fairly
##   want:    the wanted force and torque (6 numbers)
##   weight:  how much each row matters (6 numbers, 0 = ignore that row)
##   lam:     lambda, the nudge towards prefer
## Returns the pushes (N).
static func solve(cols: Array, lo: PackedFloat64Array, hi: PackedFloat64Array,
		prefer: PackedFloat64Array, scale: PackedFloat64Array,
		want: PackedFloat64Array, weight: PackedFloat64Array, lam: float) -> PackedFloat64Array:
	var n := cols.size()
	var u := PackedFloat64Array()
	u.resize(n)
	if n == 0:
		return u
	# Normal equations: (B^T W B + lambda D) u = B^T W want + lambda D prefer,
	# where D is 1/scale^2 on the diagonal. Built once; the loop below just picks
	# which propellers are still free to move.
	var m := []
	var rhs := PackedFloat64Array()
	rhs.resize(n)
	for i in n:
		var row := PackedFloat64Array()
		row.resize(n)
		var ci: PackedFloat64Array = cols[i]
		for j in n:
			var cj: PackedFloat64Array = cols[j]
			var s := 0.0
			for r in ROWS:
				s += ci[r] * weight[r] * cj[r]
			row[j] = s
		var d := lam / maxf(scale[i] * scale[i], 1e-9)
		row[i] += d
		var b := d * prefer[i]
		for r in ROWS:
			b += ci[r] * weight[r] * want[r]
		rhs[i] = b
		m.append(row)

	# "Clamp and solve again" (an active-set method): solve with everyone free; any
	# propeller that would push harder than it can is pinned at its limit, and the
	# rest are solved again knowing that. A pinned one is let go again if the maths
	# would rather it pushed less hard. A handful of rounds is plenty for a dozen
	# propellers.
	var pinned := PackedByteArray()
	pinned.resize(n)
	for i in n:
		u[i] = clampf(prefer[i], lo[i], hi[i])
	for _round in 3 * n + 3:
		var free: Array[int] = []
		for i in n:
			if not pinned[i]:
				free.append(i)
		if not free.is_empty():
			var x := _solve_free(m, rhs, u, free)
			var worst := -1
			var worst_by := 0.0
			for k in free.size():
				var i := free[k]
				var over := maxf(x[k] - hi[i], lo[i] - x[k])
				if over > worst_by + 1e-9:
					worst = i
					worst_by = over
				u[i] = x[k]
			if worst >= 0:
				# Pin only the worst one each round: pinning them all at once can pin
				# propellers that wouldn't have needed it once the first was pinned.
				pinned[worst] = 1
				u[worst] = clampf(u[worst], lo[worst], hi[worst])
				continue
		# Everyone free is within limits. Would a pinned one rather move back inside?
		var released := false
		for i in n:
			if not pinned[i]:
				continue
			var g := rhs[i] # downhill direction for u_i: rhs - (M u)_i
			var mi: PackedFloat64Array = m[i]
			for j in n:
				g -= mi[j] * u[j]
			if (u[i] >= hi[i] - 1e-9 and g < -1e-9) or (u[i] <= lo[i] + 1e-9 and g > 1e-9):
				pinned[i] = 0
				released = true
		if not released:
			break
	for i in n:
		u[i] = clampf(u[i], lo[i], hi[i])
	return u


## What a set of pushes adds up to: the total force and torque (6 numbers).
static func result(cols: Array, u: PackedFloat64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(ROWS)
	for i in cols.size():
		var c: PackedFloat64Array = cols[i]
		for r in ROWS:
			out[r] += c[r] * u[i]
	return out


## Solves the normal equations for the free propellers, with the pinned ones held
## where they are (their effect moves to the right-hand side). Gaussian elimination
## with partial pivoting: fine for a dozen unknowns, 60 times a second.
static func _solve_free(m: Array, rhs: PackedFloat64Array, u: PackedFloat64Array, free: Array[int]) -> PackedFloat64Array:
	var k := free.size()
	var a := []
	var b := PackedFloat64Array()
	b.resize(k)
	var is_free := {}
	for f in free:
		is_free[f] = true
	for r in k:
		var i := free[r]
		var mi: PackedFloat64Array = m[i]
		var row := PackedFloat64Array()
		row.resize(k)
		for c in k:
			row[c] = mi[free[c]]
		var v := rhs[i]
		for j in u.size():
			if not is_free.has(j):
				v -= mi[j] * u[j]
		b[r] = v
		a.append(row)
	for col in k:
		var p := col
		for r in range(col + 1, k):
			if absf(a[r][col]) > absf(a[p][col]):
				p = r
		if p != col:
			var tmp = a[p]
			a[p] = a[col]
			a[col] = tmp
			var tb := b[p]
			b[p] = b[col]
			b[col] = tb
		var piv: float = a[col][col]
		if absf(piv) < 1e-12:
			continue # nothing depends on this one (lambda > 0 makes this rare)
		for r in range(col + 1, k):
			var f: float = a[r][col] / piv
			if f == 0.0:
				continue
			var ar: PackedFloat64Array = a[r]
			var ac: PackedFloat64Array = a[col]
			for c in range(col, k):
				ar[c] -= f * ac[c]
			a[r] = ar
			b[r] -= f * b[col]
	var x := PackedFloat64Array()
	x.resize(k)
	for r in range(k - 1, -1, -1):
		var s := b[r]
		var ar: PackedFloat64Array = a[r]
		for c in range(r + 1, k):
			s -= ar[c] * x[c]
		x[r] = s / ar[r] if absf(ar[r]) > 1e-12 else 0.0
	return x
