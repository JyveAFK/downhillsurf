class_name Glyph
extends Control
## Small line-drawn icons for the parts of the screen that show during a ride, so nothing
## there needs translating: the finish card's stats and buttons, and the touch buttons.

enum Kind { CLOCK, SPEED, DISTANCE, DROP, STEP_OFF, SEED, REPLAY, DICE, HOME, UP, DOWN, PAUSE, CAMERA, DRIFT }

@export var kind: Kind = Kind.CLOCK
@export var color := Color(1, 1, 1, 0.92)
@export var line_width := 2.6


static func make(p_kind: Kind, px := 34.0, p_color := Color(1, 1, 1, 0.92)) -> Glyph:
	var g := Glyph.new()
	g.kind = p_kind
	g.color = p_color
	g.custom_minimum_size = Vector2(px, px)
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return g


func _draw() -> void:
	draw_icon(self, kind, Rect2(Vector2.ZERO, size), color, line_width * minf(size.x, size.y) / 34.0)


## Draws icon `k` into `box` on any CanvasItem (also used by the touch overlay).
static func draw_icon(ci: CanvasItem, k: int, box: Rect2, col: Color, w: float) -> void:
	var s := minf(box.size.x, box.size.y)
	var c := box.get_center()
	var r := s * 0.4
	match k:
		Kind.CLOCK:
			ci.draw_arc(c, r, 0.0, TAU, 40, col, w, true)
			ci.draw_line(c, c + Vector2(0, -r * 0.7), col, w, true)
			ci.draw_line(c, c + Vector2(r * 0.5, 0), col, w, true)
		Kind.SPEED:
			ci.draw_arc(c + Vector2(0, r * 0.25), r, PI * 0.8, PI * 2.2, 32, col, w, true)
			var a := -PI * 0.25
			ci.draw_line(c + Vector2(0, r * 0.25), c + Vector2(0, r * 0.25) + Vector2(cos(a), sin(a)) * r * 0.85, col, w * 1.2, true)
			ci.draw_circle(c + Vector2(0, r * 0.25), w * 1.1, col)
		Kind.DISTANCE:
			# A road running off into the distance.
			ci.draw_line(c + Vector2(-r, r), c + Vector2(-r * 0.15, -r), col, w, true)
			ci.draw_line(c + Vector2(r, r), c + Vector2(r * 0.15, -r), col, w, true)
			for i in 3:
				var y := r * (0.7 - float(i) * 0.6)
				ci.draw_line(c + Vector2(0, y), c + Vector2(0, y - r * 0.25), col, w * 0.8, true)
		Kind.DROP:
			# A mountain with an arrow down its side.
			ci.draw_polyline(PackedVector2Array([c + Vector2(-r, r * 0.8), c + Vector2(-r * 0.2, -r * 0.8), c + Vector2(r * 0.2, -r * 0.1), c + Vector2(r, r * 0.8)]), col, w, true)
			ci.draw_line(c + Vector2(r * 0.65, -r * 0.9), c + Vector2(r * 0.65, -r * 0.15), col, w, true)
			ci.draw_polyline(PackedVector2Array([c + Vector2(r * 0.4, -r * 0.4), c + Vector2(r * 0.65, -r * 0.1), c + Vector2(r * 0.9, -r * 0.4)]), col, w, true)
		Kind.STEP_OFF:
			# Two footprints.
			for side: float in [-1.0, 1.0]:
				var f := c + Vector2(side * r * 0.4, side * r * 0.25)
				ci.draw_set_transform(f, 0.0, Vector2(0.55, 1.0))
				ci.draw_arc(Vector2.ZERO, r * 0.45, 0.0, TAU, 24, col, w * 1.4, true)
				ci.draw_set_transform(Vector2.ZERO)
		Kind.SEED, Kind.DICE:
			var h := r * 0.85
			var rect := Rect2(c - Vector2(h, h), Vector2(h, h) * 2.0)
			ci.draw_rect(rect, col, false, w)
			var pips := [Vector2(-0.5, -0.5), Vector2(0.5, 0.5), Vector2.ZERO] if k == Kind.DICE else [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]
			for p: Vector2 in pips:
				ci.draw_circle(c + p * h, w * 1.1, col)
		Kind.REPLAY:
			ci.draw_arc(c, r * 0.8, -PI * 0.35, PI * 1.45, 32, col, w, true)
			var tip := c + Vector2(cos(-PI * 0.35), sin(-PI * 0.35)) * r * 0.8
			ci.draw_colored_polygon(PackedVector2Array([tip + Vector2(r * 0.45, -r * 0.05), tip + Vector2(-r * 0.1, -r * 0.45), tip + Vector2(-r * 0.05, r * 0.3)]), col)
		Kind.HOME:
			ci.draw_polyline(PackedVector2Array([c + Vector2(-r, -r * 0.05), c + Vector2(0, -r * 0.9), c + Vector2(r, -r * 0.05)]), col, w, true)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.7, -r * 0.3), c + Vector2(-r * 0.7, r * 0.85), c + Vector2(r * 0.7, r * 0.85), c + Vector2(r * 0.7, -r * 0.3)]), col, w, true)
			ci.draw_rect(Rect2(c + Vector2(-r * 0.2, r * 0.3), Vector2(r * 0.4, r * 0.55)), col, true)
		Kind.UP, Kind.DOWN:
			var d := -1.0 if k == Kind.UP else 1.0
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, d * r), c + Vector2(-r * 0.8, -d * r * 0.25), c + Vector2(-r * 0.3, -d * r * 0.25), c + Vector2(-r * 0.3, -d * r), c + Vector2(r * 0.3, -d * r), c + Vector2(r * 0.3, -d * r * 0.25), c + Vector2(r * 0.8, -d * r * 0.25)]), col)
		Kind.PAUSE:
			ci.draw_rect(Rect2(c + Vector2(-r * 0.55, -r * 0.6), Vector2(r * 0.35, r * 1.2)), col, true)
			ci.draw_rect(Rect2(c + Vector2(r * 0.2, -r * 0.6), Vector2(r * 0.35, r * 1.2)), col, true)
		Kind.DRIFT:
			# Two curving skid marks sweeping round a bend.
			for k2 in 2:
				var off := (float(k2) - 0.5) * r * 0.5
				ci.draw_arc(c + Vector2(r * 1.1 + off, r * 0.9), r * 1.55 + off, PI * 1.08, PI * 1.42, 16, col, w * 1.15, true)
			ci.draw_circle(c + Vector2(r * 0.55, -r * 0.55), w * 1.3, col)
		Kind.CAMERA:
			ci.draw_rect(Rect2(c + Vector2(-r, -r * 0.5), Vector2(r * 1.4, r * 1.1)), col, false, w)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.45, 0.05 * r), c + Vector2(r, -r * 0.4), c + Vector2(r, r * 0.5)]), col)
