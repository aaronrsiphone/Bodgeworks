class_name UiIcon
extends Control
## A little picture drawn with shapes, for buttons that someone who can't read
## yet can still understand. No image files: each picture is a few lines of code
## in _draw() below. Set `kind` to pick the picture.
##
## Pictures are drawn on a 1 × 1 square (0,0 = top left, 1,1 = bottom right),
## then stretched to the control's size, so they look the same at any size.

## Which picture: build, remove, wire, turn, tip, roll, mirror, undo, clear, save, load,
## drive, island, mission, float, sink, power, battery, parts, weight, tippy, close, cross.
@export var kind := "build":
	set(v):
		kind = v
		queue_redraw()

const INK := Color("#2c3038") # outlines
const GREEN := Color("#5fd35f")
const RED := Color("#ff5a4f")
const YELLOW := Color("#ffc93c")
const BLUE := Color("#4fa3ff")
const WOOD := Color("#e0b878")
const WHITE := Color("#f4f1e8")
const GREY := Color("#8a93a3")


## A new icon. (It says new() rather than UiIcon.new(), so it works even when
## Godot's list of class names is out of date.)
static func make(kind_name: String, size := 40.0) -> Control:
	var icon = new() # untyped: the type name is what might be missing
	icon.kind = kind_name
	icon.custom_minimum_size = Vector2(size, size)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


func _draw() -> void:
	match kind:
		"swatch":
			draw_circle(_p(0.5, 0.5), _s(0.43), Color.WHITE)
			draw_circle(_p(0.36, 0.34), _s(0.1), Color(1, 1, 1, 0.5))
		"paint":
			# A palette with three paint wells and a brush.
			draw_circle(_p(0.45, 0.5), _s(0.37), WOOD)
			for dot in [[0.26, 0.35, RED], [0.48, 0.23, BLUE], [0.24, 0.6, GREEN]]:
				draw_circle(_p(dot[0], dot[1]), _s(0.09), dot[2])
			_line(Vector2(0.5, 0.8), Vector2(0.85, 0.22), WHITE, 0.1)
			_line(Vector2(0.47, 0.85), Vector2(0.59, 0.65), BLUE, 0.16)
		"ring":
			draw_arc(_p(0.5, 0.5), _s(0.34), 0, TAU, 32, YELLOW, _s(0.15), true)
		"star":
			var points := []
			for i in 10:
				points.append(Vector2(0.5, 0.5) + Vector2.from_angle(-PI / 2 + i * PI / 5) * (0.46 if i % 2 == 0 else 0.21))
			_poly(points, YELLOW)
		"ball":
			draw_circle(_p(0.5, 0.5), _s(0.38), RED)
			draw_arc(_p(0.5, 0.5), _s(0.27), -PI, -PI / 2, 12, WHITE, _s(0.07), true)
		"pin":
			_poly([Vector2(0.42, 0.28), Vector2(0.58, 0.28), Vector2(0.63, 0.49), Vector2(0.75, 0.78), Vector2(0.68, 0.94), Vector2(0.32, 0.94), Vector2(0.25, 0.78), Vector2(0.37, 0.49)], WHITE)
			draw_circle(_p(0.5, 0.2), _s(0.13), WHITE)
			_rect(Vector2(0.39, 0.35), Vector2(0.22, 0.1), RED)
		"jump":
			_poly([Vector2(0.08, 0.87), Vector2(0.72, 0.87), Vector2(0.72, 0.48)], BLUE)
			_arc(Vector2(0.58, 0.52), 0.32, 0.35, 190, 325, YELLOW)
		"sound":
			_rect(Vector2(0.12, 0.37), Vector2(0.22, 0.28), WHITE)
			_poly([Vector2(0.31, 0.35), Vector2(0.59, 0.13), Vector2(0.59, 0.87), Vector2(0.31, 0.65)], WHITE)
			draw_arc(_p(0.5, 0.5), _s(0.37), -0.8, 0.8, 12, GREEN, _s(0.07), true)
		"build":
			_block(Vector2(0.08, 0.3), 0.55, WOOD)
			_plus(Vector2(0.72, 0.28), 0.22, GREEN)
		"remove":
			# A dustbin: lid, handle and a body with stripes.
			_poly([Vector2(0.22, 0.32), Vector2(0.78, 0.32), Vector2(0.7, 0.92), Vector2(0.3, 0.92)], RED)
			_rect(Vector2(0.14, 0.2), Vector2(0.72, 0.1), RED)
			_rect(Vector2(0.4, 0.1), Vector2(0.2, 0.1), RED)
			for x in [0.4, 0.5, 0.6]:
				_line(Vector2(x, 0.42), Vector2(x, 0.82), INK.lightened(0.3), 0.05)
		"wire":
			# A big round push button on a box, with a wire curling out of it:
			# "connect a part to a button".
			_line(Vector2(0.5, 0.78), Vector2(0.5, 0.92), INK, 0.05)
			var cable := PackedVector2Array()
			for i in 9:
				var t := i / 8.0
				cable.append(Vector2(0.5 + t * 0.42, 0.92 - sin(t * PI) * 0.1) * size)
			draw_polyline(cable, YELLOW, _s(0.07), true)
			_rect(Vector2(0.14, 0.52), Vector2(0.72, 0.26), GREY)
			draw_circle(_p(0.5, 0.4), _s(0.25), INK)
			draw_circle(_p(0.5, 0.4), _s(0.21), RED)
			draw_circle(_p(0.44, 0.34), _s(0.07), RED.lightened(0.4))
		"turn":
			# A block with a flat ring round it, like a spinning top. The back of the
			# ring goes behind the block and the front, with the arrow head, in front.
			_arc(Vector2(0.5, 0.62), 0.44, 0.15, 180.0, 360.0, BLUE)
			_block(Vector2(0.27, 0.22), 0.46, WOOD)
			_arc_arrow(Vector2(0.5, 0.62), 0.44, 0.15, 160.0, 0.0, BLUE)
		"tip":
			# A block with an arrow arching over its top, like it's tipping over.
			_block(Vector2(0.26, 0.46), 0.46, WOOD)
			_arc_arrow(Vector2(0.5, 0.7), 0.4, 0.56, 200.0, 335.0, Color("#ff9a3c"))
		"roll":
			# A block seen from the front with an arrow all round it: roll it sideways.
			_rect(Vector2(0.32, 0.32), Vector2(0.36, 0.36), WOOD)
			_arc_arrow(Vector2(0.5, 0.5), 0.38, 0.38, 120.0, 400.0, GREEN)
		"mirror":
			# Two blocks facing each other across a dashed line.
			_poly([Vector2(0.08, 0.3), Vector2(0.42, 0.5), Vector2(0.08, 0.7)], WOOD)
			_poly([Vector2(0.92, 0.3), Vector2(0.58, 0.5), Vector2(0.92, 0.7)], WOOD)
			for y in [0.1, 0.32, 0.54, 0.76]:
				_line(Vector2(0.5, y), Vector2(0.5, y + 0.12), BLUE, 0.07)
		"undo":
			# A hooked arrow pointing back.
			draw_arc(_p(0.52, 0.56), _s(0.27), deg_to_rad(-90), deg_to_rad(110), 20, YELLOW, _s(0.11))
			_poly([Vector2(0.1, 0.29), Vector2(0.42, 0.08), Vector2(0.42, 0.5)], YELLOW)
		"clear":
			# A broom: sweep everything away.
			_line(Vector2(0.78, 0.08), Vector2(0.48, 0.58), WOOD, 0.08)
			_poly([Vector2(0.36, 0.5), Vector2(0.6, 0.64), Vector2(0.42, 0.94), Vector2(0.08, 0.76)], YELLOW)
			for t in [0.3, 0.55, 0.8]:
				_line(Vector2(0.36, 0.5).lerp(Vector2(0.08, 0.76), t), Vector2(0.6, 0.64).lerp(Vector2(0.42, 0.94), t), INK.lightened(0.3), 0.03)
		"save":
			# Put the vehicle on a shelf: a box with an arrow going in.
			_rect(Vector2(0.12, 0.5), Vector2(0.76, 0.42), BLUE)
			_rect(Vector2(0.22, 0.5), Vector2(0.56, 0.12), BLUE.darkened(0.35))
			_rect(Vector2(0.42, 0.06), Vector2(0.16, 0.3), GREEN)
			_poly([Vector2(0.26, 0.32), Vector2(0.74, 0.32), Vector2(0.5, 0.58)], GREEN)
		"load":
			# An open box with an arrow coming out.
			_rect(Vector2(0.12, 0.5), Vector2(0.76, 0.42), BLUE)
			_rect(Vector2(0.22, 0.5), Vector2(0.56, 0.12), BLUE.darkened(0.35))
			_rect(Vector2(0.42, 0.22), Vector2(0.16, 0.34), YELLOW)
			_poly([Vector2(0.26, 0.26), Vector2(0.74, 0.26), Vector2(0.5, 0.02)], YELLOW)
		"drive":
			# A big "go" triangle.
			_poly([Vector2(0.22, 0.1), Vector2(0.9, 0.5), Vector2(0.22, 0.9)], GREEN)
		"island":
			# An island in the sea: green land with a snowy mountain, waves in front.
			_poly([Vector2(0.06, 0.72), Vector2(0.2, 0.5), Vector2(0.45, 0.44), Vector2(0.8, 0.48), Vector2(0.94, 0.72)], GREEN)
			_poly([Vector2(0.34, 0.6), Vector2(0.58, 0.14), Vector2(0.86, 0.6)], GREY)
			_poly([Vector2(0.5, 0.3), Vector2(0.58, 0.14), Vector2(0.66, 0.3), Vector2(0.58, 0.34)], WHITE)
			_waves(0.76)
		"mission":
			# A crate and a finish flag.
			_block(Vector2(0.06, 0.42), 0.48, WOOD)
			_line(Vector2(0.7, 0.92), Vector2(0.7, 0.08), WHITE, 0.06)
			for i in 3:
				for j in 2:
					var c := INK if (i + j) % 2 == 0 else WHITE
					_rect(Vector2(0.72 + j * 0.11, 0.1 + i * 0.1), Vector2(0.11, 0.1), c)
		"float":
			# A boat sitting on the waves.
			_poly([Vector2(0.15, 0.4), Vector2(0.85, 0.4), Vector2(0.72, 0.62), Vector2(0.28, 0.62)], WOOD)
			_waves(0.68)
			_poly([Vector2(0.5, 0.06), Vector2(0.72, 0.36), Vector2(0.5, 0.36)], WHITE)
			_line(Vector2(0.48, 0.06), Vector2(0.48, 0.4), INK, 0.04)
		"sink":
			# A block under the waves with an arrow pointing down.
			_waves(0.3)
			_block(Vector2(0.14, 0.5), 0.36, GREY)
			_rect(Vector2(0.68, 0.42), Vector2(0.1, 0.28), RED)
			_poly([Vector2(0.58, 0.68), Vector2(0.88, 0.68), Vector2(0.73, 0.9)], RED)
		"power":
			# A speedometer: how fast it can go for its weight.
			var c := _p(0.5, 0.66)
			draw_circle(c, _s(0.44), INK)
			draw_arc(c, _s(0.36), PI, TAU, 20, WHITE, _s(0.1), true)
			draw_arc(c, _s(0.36), deg_to_rad(300), TAU, 8, RED, _s(0.1), true) # the fast end
			var needle := Vector2.from_angle(deg_to_rad(-40)) * _s(0.34)
			draw_line(c, c + needle, Color("#ff9a3c"), _s(0.08), true)
			draw_circle(c, _s(0.07), WHITE)
		"battery":
			# A battery standing up: a knob on top, and green bars of charge inside.
			_rect(Vector2(0.38, 0.04), Vector2(0.24, 0.1), GREY)
			_rect(Vector2(0.2, 0.12), Vector2(0.6, 0.84), INK.lightened(0.15))
			for i in 3:
				_rect(Vector2(0.28, 0.72 - i * 0.24), Vector2(0.44, 0.18), Color("#5fd35f"))
		"parts":
			_block(Vector2(0.06, 0.5), 0.42, WOOD)
			_block(Vector2(0.5, 0.5), 0.42, WOOD)
			_block(Vector2(0.28, 0.08), 0.42, WOOD)
		"weight":
			# A heavy kettlebell weight: a handle on top of a round, dark body.
			draw_arc(_p(0.5, 0.32), _s(0.17), PI, TAU, 16, INK, _s(0.13), true)
			draw_arc(_p(0.5, 0.32), _s(0.17), PI, TAU, 16, GREY, _s(0.07), true)
			_rect(Vector2(0.31, 0.3), Vector2(0.06, 0.12), GREY)
			_rect(Vector2(0.63, 0.3), Vector2(0.06, 0.12), GREY)
			draw_circle(_p(0.5, 0.64), _s(0.33), INK)
			draw_circle(_p(0.5, 0.64), _s(0.29), INK.lightened(0.25))
			_rect(Vector2(0.26, 0.86), Vector2(0.48, 0.1), INK.lightened(0.25))
		"tippy":
			# A car leaning over on two wheels, its red weight dot up high, and a
			# curved arrow showing which way it's falling.
			var lean := deg_to_rad(-24)
			var pivot := _p(0.78, 0.86)
			var car := [Vector2(0.18, 0.6), Vector2(0.78, 0.6), Vector2(0.78, 0.78), Vector2(0.18, 0.78)]
			var cab := [Vector2(0.3, 0.34), Vector2(0.62, 0.34), Vector2(0.66, 0.6), Vector2(0.26, 0.6)]
			for shape in [cab, car]:
				var px := []
				for v in shape:
					px.append(pivot + (v * size - pivot).rotated(lean))
				_poly_px(px, YELLOW if shape == car else WOOD)
			for wx in [0.3, 0.68]:
				var c: Vector2 = pivot + (Vector2(wx, 0.8) * size - pivot).rotated(lean)
				draw_circle(c, _s(0.1), INK)
				draw_circle(c, _s(0.05), GREY)
			var dot: Vector2 = pivot + (_p(0.46, 0.44) - pivot).rotated(lean)
			draw_circle(dot, _s(0.09), INK)
			draw_circle(dot, _s(0.065), RED)
			_line(Vector2(0.04, 0.95), Vector2(0.96, 0.95), INK, 0.04)
			_arc_arrow(Vector2(0.5, 0.56), 0.4, 0.4, 205, 320, RED)
		"close", "cross":
			# A red cross ("no", or "close this").
			_line(Vector2(0.18, 0.18), Vector2(0.82, 0.82), RED, 0.16)
			_line(Vector2(0.82, 0.18), Vector2(0.18, 0.82), RED, 0.16)


# --- drawing helpers (all take 0..1 coordinates) ---------------------------

func _p(x: float, y: float) -> Vector2:
	return Vector2(x, y) * size


func _v(x: float, y: float) -> Vector2:
	return Vector2(x, y) * size


func _s(v: float) -> float:
	return v * minf(size.x, size.y)


func _poly(points: Array, color: Color) -> void:
	var px := PackedVector2Array()
	for p in points:
		px.append(p * size)
	_poly_px(Array(px), color)


## A filled shape with a dark outline, from points already in pixels.
func _poly_px(points: Array, color: Color) -> void:
	var px := PackedVector2Array(points)
	draw_colored_polygon(px, color)
	px.append(px[0])
	draw_polyline(px, INK, maxf(1.5, _s(0.03)), true)


func _rect(pos: Vector2, rect_size: Vector2, color: Color) -> void:
	_poly([pos, pos + Vector2(rect_size.x, 0), pos + rect_size, pos + Vector2(0, rect_size.y)], color)


func _line(a: Vector2, b: Vector2, color: Color, width: float) -> void:
	draw_line(a * size, b * size, color, _s(width), true)


## A block seen from a bit above: front face, top and side, like a Lego brick.
func _block(pos: Vector2, w: float, color: Color) -> void:
	var d := w * 0.3
	_poly([pos + Vector2(0, d), pos + Vector2(d, 0), pos + Vector2(w, 0), pos + Vector2(w - d, d)], color.lightened(0.25))
	_poly([pos + Vector2(w - d, d), pos + Vector2(w, 0), pos + Vector2(w, w - d), pos + Vector2(w - d, w)], color.darkened(0.2))
	_rect(pos + Vector2(0, d), Vector2(w - d, w - d), color)


func _plus(centre: Vector2, r: float, color: Color) -> void:
	var t := r * 0.36
	_poly([
		centre + Vector2(-t, -r), centre + Vector2(t, -r), centre + Vector2(t, -t), centre + Vector2(r, -t),
		centre + Vector2(r, t), centre + Vector2(t, t), centre + Vector2(t, r), centre + Vector2(-t, r),
		centre + Vector2(-t, t), centre + Vector2(-r, t), centre + Vector2(-r, -t), centre + Vector2(-t, -t),
	], color)


## Part of an oval round `centre`, from angle a0 to a1 in degrees, with no arrow head.
func _arc(centre: Vector2, rx: float, ry: float, a0: float, a1: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var a := deg_to_rad(lerpf(a0, a1, i / 24.0))
		pts.append((centre + Vector2(cos(a) * rx, sin(a) * ry)) * size)
	draw_polyline(pts, INK, _s(0.13), true)
	draw_polyline(pts, color, _s(0.08), true)


## An arrow along an oval round `centre` (radii rx, ry), from angle a0 to a1 in
## degrees (0 = right, 90 = down), with its head at a1.
func _arc_arrow(centre: Vector2, rx: float, ry: float, a0: float, a1: float, color: Color) -> void:
	var pts := PackedVector2Array()
	var steps := 24
	for i in steps + 1:
		var a := deg_to_rad(lerpf(a0, a1, float(i) / steps))
		pts.append((centre + Vector2(cos(a) * rx, sin(a) * ry)) * size)
	draw_polyline(pts, INK, _s(0.13), true)
	draw_polyline(pts, color, _s(0.08), true)
	var tip := pts[steps]
	var dir := (tip - pts[steps - 2]).normalized()
	var side := Vector2(-dir.y, dir.x)
	var h := _s(0.14)
	_poly_px([tip + dir * h, tip + side * h * 0.8, tip - side * h * 0.8], color)


## Two wavy blue lines at height y.
func _waves(y: float) -> void:
	for row in 2:
		var pts := PackedVector2Array()
		for i in 13:
			var x := 0.04 + i * 0.075
			pts.append(Vector2(x, y + row * 0.14 + sin(i * 1.3) * 0.035) * size)
		draw_polyline(pts, BLUE, _s(0.07), true)
