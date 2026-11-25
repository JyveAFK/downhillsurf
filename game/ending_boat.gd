class_name EndingBoat
extends Node3D
## The boat out on the water in front of the end square (PropSet `ending_boat`).
##
## Everything under the child called "Float" bobs up and down and rocks gently, so put your
## model (and any particles: spray, a wake, gulls...) under Float. Particles that should
## stay level with the sea instead go straight under this node. The origin is at sea level.
## If Float is empty, a placeholder sailing boat is used.

## How far it rises and falls (metres), and the seconds for one swell.
@export var bob_height := 0.18
@export var bob_period := 4.2
## How far it rocks side to side and pitches fore and aft (degrees).
@export var roll_degrees := 3.5
@export var pitch_degrees := 1.6
## Slowly swings round on its mooring (degrees either way, over about a minute).
@export var swing_degrees := 8.0

var _t := 0.0
var _float: Node3D


func _ready() -> void:
	_float = get_node_or_null("Float") as Node3D
	if _float == null:
		_float = Node3D.new()
		_float.name = "Float"
		add_child(_float)
	if _float.get_child_count() == 0:
		var mi := MeshInstance3D.new()
		mi.name = "Placeholder"
		mi.mesh = Placeholders.sailboat()
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/toon.gdshader")
		m.set_shader_parameter("darken_in_tunnel", 0.0)
		mi.material_override = m
		_float.add_child(mi, false, Node.INTERNAL_MODE_FRONT)
	_t = randf() * 10.0


func _process(delta: float) -> void:
	_t += delta
	var w := TAU / maxf(bob_period, 0.1)
	_float.position = Vector3(0.0, sin(_t * w) * bob_height, 0.0)
	_float.rotation = Vector3(
		deg_to_rad(pitch_degrees) * sin(_t * w * 0.8 + 1.1),
		deg_to_rad(swing_degrees) * sin(_t * TAU / 61.0),
		deg_to_rad(roll_degrees) * sin(_t * w * 0.63 + 0.4))
