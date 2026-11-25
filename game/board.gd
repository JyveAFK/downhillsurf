@tool
class_name Board
extends Node3D
## The longboard. Its own scene (board.tscn), so its look can be changed in the editor.
##
## Origin: on the ground under the middle of the board; the nose points along -Z; the deck's
## top is about 0.13 m up (the rider stands there). The whole board leans with the rider.
##
## Make it your own: add your meshes as children of the Board node (the built-in
## placeholder only appears while the node has no children of its own; reopen the scene
## after adding yours). Any node whose name
## starts with "Wheel" is spun round its local X axis as the board rolls (so put each wheel's
## pivot at its centre). Add particles, lights or decals freely; they lean with the board.
## Markers named FootFront and FootBack show where the rider's feet go (for reference).
##
## If you attach your own script, keep `extends Board` (or give it `var speed` and
## `var lean`), and it is told the speed (m/s) and lean (radians) every frame.

## Wheel radius in metres, for how fast the wheels turn.
@export var wheel_radius := 0.036

var speed := 0.0
var lean := 0.0


func _ready() -> void:
	if get_child_count() == 0:
		_build_placeholder()


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or speed <= 0.01:
		return
	var turn := speed / maxf(wheel_radius, 0.005) * delta
	for n in _wheels(self):
		n.rotate_object_local(Vector3.RIGHT, -turn)


func _wheels(node: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c in node.get_children(true):
		if c is Node3D and String(c.name).begins_with("Wheel"):
			out.append(c)
		out.append_array(_wheels(c))
	return out


func _build_placeholder() -> void:
	# Internal, so it is not saved with the scene and does not count as a child of yours.
	var root := Node3D.new()
	root.name = "Placeholder"
	add_child(root, false, Node.INTERNAL_MODE_FRONT)
	var shader: Shader = load("res://shaders/toon.gdshader")
	var deck := Color(0.92, 0.55, 0.2)
	_part(root, _box(Vector3(0.24, 0.025, 0.98)), deck, shader, Vector3(0, 0.115, 0))
	_part(root, _box(Vector3(0.22, 0.02, 0.14)), deck.darkened(0.2), shader, Vector3(0, 0.125, -0.5), Vector3(0.35, 0, 0))
	var wheel := CylinderMesh.new()
	wheel.top_radius = wheel_radius
	wheel.bottom_radius = wheel_radius
	wheel.height = 0.045
	wheel.radial_segments = 10
	var i := 0
	for z: float in [-0.33, 0.33]:
		_part(root, _box(Vector3(0.2, 0.03, 0.05)), Color(0.75, 0.76, 0.8), shader, Vector3(0, 0.08, z))
		for x: float in [-0.12, 0.12]:
			var pivot := Node3D.new()
			pivot.name = "Wheel%d" % i
			pivot.position = Vector3(x, wheel_radius, z)
			root.add_child(pivot)
			_part(pivot, wheel, Color(0.98, 0.9, 0.55), shader, Vector3.ZERO, Vector3(0, 0, PI * 0.5))
			# A darker stripe so the spin can be seen.
			_part(pivot, _box(Vector3(0.047, 0.012, 0.074)), Color(0.85, 0.72, 0.4), shader, Vector3.ZERO)
			i += 1
	for m: Array in [["FootFront", -0.22], ["FootBack", 0.24]]:
		var mk := Marker3D.new()
		mk.name = m[0]
		mk.position = Vector3(0, 0.13, m[1])
		root.add_child(mk)


static func _part(parent: Node3D, mesh: Mesh, color: Color, shader: Shader, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("darken_in_tunnel", 1.0)
	m.set_shader_parameter("rim_strength", 0.35)
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b
