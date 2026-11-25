class_name Rider
extends Node3D
## The rider and the board: a simple ride along the road, not a full physics body.
##
## Speed comes from the slope (gravity), less air drag and rolling resistance, less the
## brake. Steering is leaning: the lean angle sets a sideways pull (g * tan(lean)) that
## has to match the bend's pull (speed^2 * curvature) to hold a line. `assist` leans into
## bends by itself, so letting go of the controls still rides the road gently; the player's
## lean moves the line across the road. Touching the road edge scrubs a little speed.

signal finished

@export var assist := 0.85
@export var min_speed := 4.5 ## Never slower than this unless braking: it is a dreamy ride.
@export var max_speed := 19.0
@export var drag := 0.0055
@export var rolling := 0.12
@export var brake_power := 3.8
@export var max_lean := 0.55

var course: Course
var s := 0.0 ## Distance along the road.
var lateral := 0.0 ## Metres right of the centre line.
var speed := 6.0
var lean := 0.0 ## Radians, + to the right.
var input_lean := 0.0
var input_brake := 0.0
var riding := false
var ride_time := 0.0

var _lat_speed := 0.0
var _lean_node: Node3D
var _body: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _hair: Node3D
var _t := 0.0


func setup(p_course: Course, toon_shader: Shader) -> void:
	course = p_course
	if _lean_node == null:
		_build_model(toon_shader)
	reset()


func reset() -> void:
	s = 6.0
	lateral = course.half_width * 0.35
	speed = 6.0
	lean = 0.0
	_lat_speed = 0.0
	ride_time = 0.0
	riding = false
	_place()


func step(delta: float) -> void:
	_t += delta
	if riding:
		ride_time += delta
		_physics(delta)
	_place()


func _physics(delta: float) -> void:
	var end_zone := course.length - 30.0
	var g := 9.81
	var grade := course.grade(s)
	var acc := -g * grade - drag * speed * speed - rolling
	var brake := input_brake
	# Roll to a gentle stop on the promenade at the end.
	if s > end_zone:
		brake = maxf(brake, 0.6)
	acc -= brake_power * brake
	speed += acc * delta
	var floor_speed := min_speed * (1.0 - brake)
	if s > end_zone:
		floor_speed = 0.0
	speed = clampf(speed, floor_speed, max_speed)
	# Leaning: assist leans for the bend, the player adds their own lean.
	var k := course.curvature(s + speed * 0.25)
	var need := atan(speed * speed * k / g)
	var target := clampf(need * assist + input_lean * max_lean, -max_lean, max_lean)
	lean = lerpf(lean, target, 1.0 - exp(-delta * 3.5))
	var pull := g * tan(lean) - speed * speed * course.curvature(s)
	pull -= lateral * 0.25 * (1.0 - absf(input_lean)) # drift gently back towards the middle
	_lat_speed += pull * delta
	_lat_speed *= exp(-delta * 1.6)
	lateral += _lat_speed * delta
	var limit := course.half_width - 0.55
	if absf(lateral) > limit:
		lateral = signf(lateral) * limit
		_lat_speed *= -0.2
		speed = maxf(speed - 1.5 * delta, floor_speed)
	s += speed * delta
	if s >= course.length - 2.0 or (s > end_zone and speed < 0.3):
		s = minf(s, course.length - 2.0)
		speed = 0.0
		riding = false
		finished.emit()


func _place() -> void:
	var f := course.frame(s)
	var yaw := atan2(_lat_speed, maxf(speed, 1.0))
	var basis := f.basis * Basis(Vector3.UP, -yaw)
	global_transform = Transform3D(basis, f.origin + f.basis.x * lateral + f.basis.y * 0.04)
	if _lean_node:
		_lean_node.rotation = Vector3(0.0, 0.0, -lean)
		var crouch := 0.08 + input_brake * 0.12 + absf(lean) * 0.1
		_body.position.y = 0.14 - crouch
		_body.rotation.x = -0.12 - input_brake * 0.25
		var sway := sin(_t * 1.7) * 0.06
		_arm_l.rotation = Vector3(0.0, 0.0, -1.05 - lean * 0.6 + sway)
		_arm_r.rotation = Vector3(0.0, 0.0, 1.05 - lean * 0.6 - sway)
		_hair.rotation.x = -(0.25 + speed * 0.03 + sin(_t * 9.0) * 0.05)


func world_position() -> Vector3:
	return global_transform.origin


# --- Model -------------------------------------------------------------------------------

func _material(shader: Shader, color: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("albedo", color)
	m.set_shader_parameter("darken_in_tunnel", 1.0)
	m.set_shader_parameter("rim_strength", 0.35)
	return m


func _part(parent: Node3D, mesh: Mesh, color: Color, shader: Shader, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _material(shader, color)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 12
	c.rings = 4
	return c


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 16
	m.rings = 8
	return m


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _build_model(shader: Shader) -> void:
	_lean_node = Node3D.new()
	add_child(_lean_node)
	# Board: deck, trucks, wheels.
	var deck := Color(0.92, 0.55, 0.2)
	_part(_lean_node, _box(Vector3(0.24, 0.025, 0.98)), deck, shader, Vector3(0, 0.115, 0))
	_part(_lean_node, _box(Vector3(0.22, 0.02, 0.14)), deck.darkened(0.2), shader, Vector3(0, 0.125, -0.5), Vector3(0.35, 0, 0))
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.036
	wheel.bottom_radius = 0.036
	wheel.height = 0.045
	wheel.radial_segments = 10
	for z: float in [-0.33, 0.33]:
		_part(_lean_node, _box(Vector3(0.2, 0.03, 0.05)), Color(0.75, 0.76, 0.8), shader, Vector3(0, 0.08, z))
		for x: float in [-0.12, 0.12]:
			_part(_lean_node, wheel, Color(0.98, 0.9, 0.55), shader, Vector3(x, 0.036, z), Vector3(0, 0, PI * 0.5))
	# Body: knees a little bent, arms out for balance.
	_body = Node3D.new()
	_lean_node.add_child(_body)
	var skin := Color(1.0, 0.84, 0.72)
	var top := Color(0.25, 0.62, 0.68)
	var shorts := Color(0.96, 0.92, 0.8)
	var shoe := Color(0.95, 0.95, 0.97)
	for x: float in [-0.1, 0.1]:
		_part(_body, _box(Vector3(0.1, 0.08, 0.22)), shoe, shader, Vector3(x, 0.04, 0.02))
		_part(_body, _capsule(0.055, 0.5), skin, shader, Vector3(x, 0.32, 0.03), Vector3(0.18, 0, 0))
		_part(_body, _capsule(0.065, 0.42), shorts, shader, Vector3(x, 0.68, 0.0), Vector3(-0.25, 0, 0))
	_part(_body, _capsule(0.17, 0.62), top, shader, Vector3(0, 1.08, 0.02), Vector3(-0.15, 0, 0))
	_part(_body, _box(Vector3(0.28, 0.32, 0.14)), Color(0.95, 0.78, 0.3), shader, Vector3(0, 1.12, 0.2), Vector3(-0.15, 0, 0))
	var head := Node3D.new()
	head.position = Vector3(0, 1.5, -0.02)
	_body.add_child(head)
	_part(head, _sphere(0.115), skin, shader, Vector3.ZERO)
	_part(head, _sphere(0.13), Color(0.98, 0.98, 1.0), shader, Vector3(0, 0.04, 0.01))
	_hair = Node3D.new()
	_hair.position = Vector3(0, -0.02, 0.1)
	head.add_child(_hair)
	_part(_hair, _box(Vector3(0.2, 0.22, 0.05)), Color(0.45, 0.28, 0.18), shader, Vector3(0, -0.1, 0.0))
	for side: float in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(0.17 * side, 1.3, 0.02)
		_body.add_child(shoulder)
		_part(shoulder, _capsule(0.05, 0.55), top, shader, Vector3(0, -0.25, 0))
		_part(shoulder, _sphere(0.05), skin, shader, Vector3(0, -0.53, 0))
		if side < 0.0:
			_arm_l = shoulder
		else:
			_arm_r = shoulder
