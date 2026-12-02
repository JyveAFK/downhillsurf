class_name SpeedDial
extends Control
## The speedometer: a big round dial with no numbers, just ticks from 0 to `max_kmh` and a
## needle that swings round smoothly.

## How far past the top of the scale the needle can go (on the fast roads it runs past
## the end): 1.35 = 35% over.
const OVERRUN := 1.35

@export var max_kmh := 100.0
## Degrees the scale sweeps, centred on straight up (0 at bottom left, max at bottom right).
@export var sweep_degrees := 260.0
@export var face_color := Color(0.06, 0.12, 0.22, 0.42)
@export var rim_color := Color(1, 1, 1, 0.55)
@export var tick_color := Color(1, 1, 1, 0.8)
@export var needle_color := Color(1.0, 0.62, 0.3, 0.95)
## How quickly the needle follows the speed (higher is snappier).
@export var needle_response := 7.0

var kmh := 0.0
## How much the needle jitters (0 to 1), on rough ground.
var jitter := 0.0
var _shown := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	var target := clampf(kmh, 0.0, max_kmh * OVERRUN)
	if absf(target - _shown) > 0.02:
		_shown = lerpf(_shown, target, 1.0 - exp(-delta * needle_response))
		queue_redraw()
	elif jitter > 0.0:
		queue_redraw()


func _angle(v: float) -> float:
	var t := clampf(v / max_kmh, 0.0, OVERRUN)
	var half := deg_to_rad(sweep_degrees) * 0.5
	# 0 = straight up (screen angles: -PI/2 is up).
	return -PI * 0.5 - half + t * half * 2.0


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 2.0
	draw_circle(c, r, face_color)
	draw_arc(c, r, 0.0, TAU, 64, rim_color, 2.0, true)
	var half := deg_to_rad(sweep_degrees) * 0.5
	# A soft band along the scale, warmer towards the top end.
	draw_arc(c, r - 9.0, -PI * 0.5 - half, -PI * 0.5 + half, 48, Color(1, 1, 1, 0.12), 6.0, true)
	draw_arc(c, r - 9.0, _angle(max_kmh * 0.7), -PI * 0.5 + half, 24, Color(1.0, 0.55, 0.35, 0.45), 6.0, true)
	var steps := 20
	for i in steps + 1:
		var ta := _angle(max_kmh * float(i) / float(steps))
		var major := i % 2 == 0
		var big := i % 10 == 0
		var inner := r - (22.0 if big else (17.0 if major else 13.0))
		var td := Vector2(cos(ta), sin(ta))
		draw_line(c + td * inner, c + td * (r - 5.0), tick_color, 3.5 if big else (2.2 if major else 1.4), true)
	# The needle: a tapered arm with a little tail, and a hub.
	var a := _angle(_shown + randf_range(-1.0, 1.0) * jitter * max_kmh * 0.025)
	var d := Vector2(cos(a), sin(a))
	var n := Vector2(-d.y, d.x)
	var tip := c + d * (r - 10.0)
	var tail := c - d * 12.0
	draw_colored_polygon(PackedVector2Array([tip, c + n * 4.0, tail, c - n * 4.0]), needle_color)
	draw_circle(c, 7.0, Color(0.95, 0.95, 0.95, 0.95))
	draw_circle(c, 3.0, needle_color.darkened(0.3))
