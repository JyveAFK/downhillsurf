@tool
class_name SpeedDial3D
extends Node3D
## The speedometer as a little 3D object, lit by the world's sun and sky light as you ride
## (the HUD shows it in the top-left corner; see Hud.use_dial).
##
## Make your own: duplicate `game/speed_dial_3d.tscn`, add your meshes under the root (the
## built-in dial only shows while the root has no children of its own) and set the scene as
## `speed_dial` on your PropSet. The dial faces +Z (towards the viewer), about 1 unit across
## with its centre at the origin. Put the needle under a node named `Needle` whose origin is
## the needle's pivot: it is turned about `needle_axis` from `zero_angle` (at 0 km/h) to
## `full_angle` (at `max_kmh`), on top of the pose you gave it.
##
## Or drive it yourself: `value` (0 to 1 of `max_kmh`) and `kmh` are set every frame, and
## `shown` is the smoothed value the needle is at. Override `_show(shown)` in a script that
## extends SpeedDial3D to move other things too (a glowing band, an AnimationPlayer...).

## How far past the top of the scale the needle can go (on the fast roads it runs past
## the end): 1.35 = 35% over.
const OVERRUN := 1.35

## The needle's target, 0 = stopped, 1 = `max_kmh` (over 1 when going faster).
@export_range(0.0, 1.4) var value := 0.0:
	set(v):
		value = clampf(v, 0.0, OVERRUN)
## The speed in km/h; setting it sets `value`.
var kmh: float:
	get:
		return value * max_kmh
	set(v):
		value = v / max_kmh

@export var max_kmh := 100.0
## Needle angle in degrees at 0 and at `max_kmh`, about `needle_axis` (+Z points at the viewer,
## so positive turns anticlockwise as you look at the dial).
@export var zero_angle := 130.0
@export var full_angle := -130.0
@export var needle_axis := Vector3(0, 0, 1)
## How quickly the needle follows the speed (higher is snappier).
@export var needle_response := 7.0
## The node turned as the needle (found by name anywhere under the dial).
@export var needle_name := "Needle"

## The smoothed value the needle is showing now (0 to 1).
var shown := 0.0
## How much the needle jitters (0 to 1), on rough ground. Set by the HUD.
var jitter := 0.0
## The needle's swing at full jitter (as a fraction of the scale).
@export var jitter_amount := 0.025
var _needle: Node3D
var _needle_rest := Basis()
var _built: Node3D


func _ready() -> void:
	if _own_children().is_empty():
		_build_placeholder()
	_needle = _find(self, needle_name)
	if _needle != null:
		_needle_rest = _needle.basis
	_show(shown)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		shown = value
	else:
		shown = lerpf(shown, value, 1.0 - exp(-delta * needle_response))
	_show(shown)


## Places the needle for `v` (0 to 1). Override to animate more of your dial.
func _show(v: float) -> void:
	if _needle == null:
		return
	if jitter > 0.0 and not Engine.is_editor_hint():
		v += randf_range(-1.0, 1.0) * jitter_amount * jitter
	var a := deg_to_rad(lerpf(zero_angle, full_angle, v))
	_needle.basis = Basis(needle_axis.normalized(), a) * _needle_rest


func _own_children() -> Array[Node]:
	return get_children()


func _find(n: Node, wanted: String) -> Node3D:
	for c in n.get_children(true):
		if c.name == wanted and c is Node3D:
			return c
		var f := _find(c, wanted)
		if f != null:
			return f
	return null


## The built-in dial: a dark face with a bright rim, ticks round the scale, a warm band
## towards the top end, and a tapered orange needle on a hub, all toon-shaded.
func _build_placeholder() -> void:
	var shader: Shader = load("res://shaders/toon.gdshader")
	_built = Node3D.new()
	_built.name = "Placeholder"
	add_child(_built, false, Node.INTERNAL_MODE_FRONT)
	var up := Vector3(PI * 0.5, 0, 0) # cylinders stand along Y; turn them to face +Z
	_mat(Board._part(_built, _cylinder(0.5, 0.06), Color(0.86, 0.88, 0.92), shader, Vector3(0, 0, -0.03), up))
	_mat(Board._part(_built, _cylinder(0.46, 0.04), Color(0.2, 0.3, 0.48), shader, Vector3(0, 0, 0.0), up))
	var steps := 20
	for i in steps + 1:
		var a := deg_to_rad(lerpf(zero_angle, full_angle, float(i) / float(steps)))
		var big := i % 10 == 0
		var major := i % 2 == 0
		var length := 0.11 if big else (0.08 if major else 0.05)
		var r := 0.43 - length * 0.5
		var d := Vector3(-sin(a), cos(a), 0.0)
		var hot := float(i) / float(steps) >= 0.7
		var col := Color(1.0, 0.6, 0.38) if hot else Color(0.95, 0.96, 1.0)
		var t := _mat(Board._part(_built, _box(Vector3(0.022 if big else 0.014, length, 0.02)), col, shader, d * r + Vector3(0, 0, 0.025)))
		t.rotation.z = a
	var needle := Node3D.new()
	needle.name = "Needle"
	needle.position = Vector3(0, 0, 0.05)
	_built.add_child(needle)
	var arm := _mat(Board._part(needle, _prism(0.04, 0.5, 0.014), Color(1.0, 0.55, 0.22), shader, Vector3.ZERO))
	arm.name = "Arm"
	_mat(Board._part(needle, _cylinder(0.05, 0.03), Color(0.95, 0.95, 0.97), shader, Vector3(0, 0, 0.01), up))


func _mat(mi: MeshInstance3D) -> MeshInstance3D:
	var m := mi.material_override as ShaderMaterial
	m.set_shader_parameter("darken_in_tunnel", 0.0)
	m.set_shader_parameter("rim_strength", 0.25)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _cylinder(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 48
	c.rings = 1
	return c


static func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


## A needle: wide at the hub, pointed at the tip, `length` long along +Y from -0.25 of it.
static func _prism(width: float, length: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tail := -length * 0.25
	var pts := [Vector3(-width * 0.5, tail, 0), Vector3(width * 0.5, tail, 0), Vector3(0, length * 0.75, 0)]
	var front := Vector3(0, 0, depth * 0.5)
	var back := -front
	# Front and back faces, then the three sides.
	# (Godot's front faces wind clockwise as you look at them.)
	st.set_normal(Vector3.BACK)
	for p: Vector3 in [pts[0], pts[2], pts[1]]:
		st.add_vertex(p + front)
	st.set_normal(Vector3.FORWARD)
	for p: Vector3 in pts:
		st.add_vertex(p + back)
	for i in 3:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % 3]
		var n := (b - a).cross(Vector3.BACK).normalized()
		st.set_normal(n)
		for p: Vector3 in [a + front, a + back, b + back, a + front, b + back, b + front]:
			st.add_vertex(p)
	return st.commit()
