class_name Rider
extends Node3D
## The rider and the board: a simple ride along the road, not a full physics body.
##
## Speed comes from the slope (gravity), less air drag and rolling resistance, less the
## brake. Steering is leaning: the lean angle sets a sideways pull (g * tan(lean)) that
## has to match the bend's pull (speed^2 * curvature) to hold a line. `assist` leans into
## bends by itself (and eases off a little before tight ones), so letting go of the
## controls still rides the road; the player's lean moves the line across the road.
##
## Past the white edge line the grass drags at the board, more the further out you go. Come
## to a stop out there and the rider steps off onto the grass to enjoy the view; W hops back
## on and pushes off. W also pushes when slow, and tucks (less drag) when moving.
##
## At the end of the road the ride is done (`arrived`), and the rider switches onto the
## seafront road (`coast`) and coasts along it through the village until they roll to a stop
## (`finished`).

signal arrived
signal finished
signal stepped_off
signal hopped_on

enum Mode { RIDE, OFF }

@export var assist := 0.85
## Rolling never drops below this on its own (only braking or the grass stop you).
@export var min_speed := 2.0
@export var max_speed := 40.0
## Soft top speed in m/s: air drag builds up steeply as you near it (Main sets this from
## its top_speed_kmh). Tucking lets you run a little past it.
@export var top_speed := 19.4
@export var drag := 0.0055
## Drag multiplier while tucked.
@export var tuck_drag := 0.5
@export var rolling := 0.12
@export var brake_power := 3.8
@export var push_power := 2.2
## Below this speed W pushes; above it W tucks.
@export var push_speed := 5.5
@export var max_lean := 0.78
## How fast the lean follows (higher is snappier). The lean is a spring, so it eases in and out.
@export var lean_response := 6.0
## How far onto the grass the board can run, past the asphalt edge.
@export var grass_reach := 2.0

var course: Course
## The seafront road to coast along after the ride (null: just stop at the end).
var coast: Course
## Metres of the main road's end that `coast` starts with (it overlaps, for a seamless switch).
var coast_lead := 0.0
var coasting := false
var field: WorldField
var top_speed_reached := 0.0 ## m/s, this ride
var step_offs := 0
var arrival_time := 0.0
var rails := PackedByteArray() ## From Road: per 2 m, bit 1 = rail on the left, bit 2 = right.
var mode := Mode.RIDE
var s := 0.0 ## Distance along the road.
var lateral := 0.0 ## Metres right of the centre line.
var speed := 6.0
var lean := 0.0 ## Radians, + to the right.
var input_lean := 0.0
var input_brake := 0.0
var input_push := 0.0
var riding := false
var ride_time := 0.0
var tucked := false
var pushing := false
var off_time := 0.0
var on_grass := 0.0 ## Metres past the white edge line (0 on the road).

var _lat_speed := 0.0
var _lean_vel := 0.0
var _yaw := 0.0
var _rejoin := 0.0
var _edge_time := 0.0
var _push_phase := 0.0
var _push_was := false
var _main: Course
var _stopped_for := 0.0
var _lean_node: Node3D
var _body: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _hair: Node3D
var _t := 0.0


func setup(p_course: Course, toon_shader: Shader) -> void:
	_main = p_course
	course = p_course
	if _lean_node == null:
		_build_model(toon_shader)
	reset()


func reset() -> void:
	course = _main
	coasting = false
	top_speed_reached = 0.0
	step_offs = 0
	arrival_time = 0.0
	_stopped_for = 0.0
	s = 6.0
	lateral = course.half_width * 0.35
	speed = 6.0
	lean = 0.0
	_lean_vel = 0.0
	_lat_speed = 0.0
	_yaw = 0.0
	ride_time = 0.0
	riding = false
	mode = Mode.RIDE
	tucked = false
	pushing = false
	on_grass = 0.0
	_place()


func step(delta: float) -> void:
	_t += delta
	if riding:
		ride_time += delta
		if mode == Mode.RIDE:
			_physics(delta)
		else:
			_off(delta)
	_place()


## Strongest curvature over the next stretch of road (for easing off before hairpins).
func _curvature_ahead(from: float, to: float) -> float:
	var k := 0.0
	var d := from
	while d <= to:
		k = maxf(k, absf(course.curvature(s + d)))
		d += 4.0
	return k


func _physics(delta: float) -> void:
	var end_zone := course.length - 30.0
	var stop_at_end := coast == null and not coasting
	var g := 9.81
	var hw := course.half_width
	# W: push when slow, tuck when rolling (with a little overlap so it doesn't flicker).
	var w := input_push > 0.1
	if w:
		if tucked:
			tucked = speed > push_speed - 0.8
		else:
			tucked = speed > push_speed
	else:
		tucked = false
	pushing = w and not tucked
	if pushing and not _push_was:
		_push_phase = 0.0
	_push_was = pushing
	var grade := course.grade(s)
	var acc := -g * grade - drag * (tuck_drag if tucked else 1.0) * speed * speed
	# Soft top speed: past 80% of it the air drags much harder (a bit later when tucked).
	var top := top_speed * (1.12 if tucked else 1.0)
	var over_top := maxf(speed - 0.8 * top, 0.0)
	acc -= 0.6 * over_top * over_top
	if speed > 0.05:
		acc -= rolling * (0.4 if coasting else 1.0) # the smooth seafront road rolls on and on
	if pushing:
		_push_phase += delta / 0.85
		# Each push: a strong kick, then the foot comes back.
		acc += push_power * (1.4 if fmod(_push_phase, 1.0) < 0.45 else 0.3)
	var brake := input_brake
	# Assist eases off a little before tight bends (not all the way: take them too fast and
	# you run wide onto the grass, which slows you).
	var k_ahead := _curvature_ahead(6.0, 40.0)
	if k_ahead > 0.002 and input_brake < 0.05 and not tucked:
		var v_safe := sqrt(g * tan(max_lean * 0.9) / k_ahead)
		var over := speed - v_safe * 1.1
		if over > 0.0:
			brake = maxf(brake, clampf(over / 5.0, 0.0, 1.0) * 0.6 * assist)
	if stop_at_end and s > end_zone:
		brake = maxf(brake, 0.6)
	# Brakes strong enough to hold you even on the steepest stretch.
	acc -= (brake_power + 0.8 * g * maxf(-grade, 0.0)) * brake
	# The grass past the white line drags, more the further out.
	on_grass = maxf(absf(lateral) - (hw - 0.25), 0.0)
	if _rejoin > 0.0:
		# Just hopped back on: roll back over the grass to the road without bogging down.
		_rejoin = maxf(_rejoin - delta, 0.0) if on_grass > 0.0 else 0.0
		acc -= 0.3 * on_grass
	elif on_grass > 0.0 and speed > 0.0:
		acc -= 1.2 + 3.2 * on_grass
	speed += acc * delta
	if speed > 0.3 and brake < 0.05 and on_grass <= 0.0 and not coasting:
		speed = maxf(speed, min_speed)
	speed = clampf(speed, 0.0, minf(max_speed, top * 1.1))
	top_speed_reached = maxf(top_speed_reached, speed)
	# Leaning: a spring towards the target, so it eases in and out of every bend.
	var k := course.curvature(s + speed * 0.3)
	var need := atan(speed * speed * k / g)
	var target := clampf(need * assist + input_lean * max_lean * 0.8, -max_lean, max_lean)
	var wl := lean_response
	_lean_vel += (wl * wl * (target - lean) - 2.0 * wl * _lean_vel) * delta
	lean = clampf(lean + _lean_vel * delta, -max_lean, max_lean)
	var pull := g * tan(lean) - speed * speed * course.curvature(s)
	if on_grass <= 0.0:
		pull -= lateral * 0.25 * (1.0 - absf(input_lean)) # drift gently back towards the middle
	elif _rejoin > 0.0:
		pull -= signf(lateral) * 2.5
	_lat_speed += pull * delta
	_lat_speed *= exp(-delta * 1.6)
	if speed < 0.2:
		_lat_speed *= exp(-delta * 6.0)
	lateral += _lat_speed * delta
	var side := signf(lateral) if lateral != 0.0 else 1.0
	var limit := hw + grass_reach
	var r := rails[clampi(int(s / 2.0), 0, rails.size() - 1)] if not rails.is_empty() and not coasting else 0
	if (side < 0.0 and (r & 1) != 0) or (side > 0.0 and (r & 2) != 0):
		limit = hw + 0.45 # the guardrail
	if course.tunnel_ramp(s, Road.PORTAL_OUT + 1.0) > 0.0:
		limit = hw + 0.8 # the tunnel wall
	if absf(lateral) > limit:
		lateral = side * limit
		_lat_speed = -side * 0.2
		speed = maxf(speed - 2.0 * delta, 0.0)
	s += speed * delta
	# Stopped out on the grass: step off and enjoy the view.
	if on_grass > 0.5 and speed < 0.25 and s < end_zone and _rejoin <= 0.0 and not coasting:
		_edge_time += delta
		if _edge_time > 0.5:
			mode = Mode.OFF
			off_time = 0.0
			speed = 0.0
			_lat_speed = 0.0
			step_offs += 1
			stepped_off.emit()
	else:
		_edge_time = 0.0
	if not coasting and coast != null and s >= course.length - 2.0:
		# The ride is done: carry on along the seafront through the village.
		s = s - (course.length - coast_lead)
		course = coast
		coasting = true
		arrival_time = ride_time
		arrived.emit()
		return
	_stopped_for = _stopped_for + delta if speed < 0.3 else 0.0
	if s >= course.length - 2.0 or (stop_at_end and s > end_zone and speed < 0.3) or (coasting and _stopped_for > 0.8):
		s = minf(s, course.length - 2.0)
		speed = 0.0
		riding = false
		if not coasting:
			arrival_time = ride_time
			arrived.emit()
		finished.emit()


func _off(delta: float) -> void:
	off_time += delta
	lean = lerpf(lean, 0.0, 1.0 - exp(-delta * 4.0))
	if input_push > 0.1 and off_time > 0.4:
		# Hop back on and push off, back towards the road.
		mode = Mode.RIDE
		speed = maxf(speed, 2.5)
		_lat_speed = -signf(lateral) * 1.2
		_edge_time = 0.0
		_rejoin = 4.0
		pushing = true
		_push_phase = 0.0
		hopped_on.emit()


func _place() -> void:
	var f := course.frame(s)
	var yaw_target := atan2(_lat_speed, maxf(speed, 1.5))
	_yaw = lerpf(_yaw, yaw_target, 0.25)
	var basis := f.basis * Basis(Vector3.UP, -_yaw)
	var origin := f.origin + f.basis.x * lateral + f.basis.y * 0.04
	# Past the asphalt the board runs down the road's sloping edge onto the ground.
	var out := absf(lateral) - (course.half_width + 0.35)
	if out > 0.0:
		var y := origin.y - Road.VERGE_DROP * clampf(out / Road.VERGE_WIDTH, 0.0, 1.0)
		if field != null:
			y = maxf(y, field.height_at(origin.x, origin.z) + 0.02)
		origin.y = minf(origin.y, y)
	global_transform = Transform3D(basis, origin)
	if _lean_node == null:
		return
	_lean_node.rotation = Vector3(0.0, 0.0, -lean)
	var sway := sin(_t * 1.7) * 0.06
	if mode == Mode.OFF:
		_pose_off()
		return
	_body.rotation.y = 0.0
	_body.position.x = 0.0
	_body.position.z = 0.0
	var tuck := 1.0 if tucked else 0.0
	var crouch := 0.08 + input_brake * 0.12 + absf(lean) * 0.1 + tuck * 0.28
	_body.position.y = 0.14 - crouch
	_body.rotation.x = -0.12 - input_brake * 0.25 - tuck * 0.55
	if tucked:
		_arm_l.rotation = Vector3(0.9, 0.0, -0.25)
		_arm_r.rotation = Vector3(0.9, 0.0, 0.25)
	else:
		_arm_l.rotation = Vector3(0.0, 0.0, -1.05 - lean * 0.6 + sway)
		_arm_r.rotation = Vector3(0.0, 0.0, 1.05 - lean * 0.6 - sway)
	# Pushing: the right foot swings back along the road and returns.
	var kick := 0.0
	if pushing:
		var ph := fmod(_push_phase, 1.0)
		kick = sin(ph * TAU) * 0.55 - 0.15
	_leg_l.rotation = Vector3(0.0, 0.0, 0.0)
	_leg_r.rotation = Vector3(-kick if pushing else 0.0, 0.0, 0.0)
	_leg_r.position.x = 0.1 if not pushing else 0.14
	_hair.rotation.x = -(0.25 + speed * 0.03 + sin(_t * 9.0) * 0.05)


func _pose_off() -> void:
	# Standing on the grass beside the board, looking back up the road; after a moment, sit.
	var side := signf(lateral) if lateral != 0.0 else 1.0
	var sit := smoothstep(2.2, 3.2, off_time)
	# Stand on the ground beside the board (it may be a little lower or higher).
	var ground := 0.0
	if field != null:
		var spot := global_transform * Vector3(side * 1.0, 0.0, 0.4)
		ground = clampf(field.height_at(spot.x, spot.z) - global_position.y, -0.6, 0.4)
	_body.position = Vector3(side * 1.0, ground - sit * 0.62, 0.4)
	_body.rotation = Vector3(0.0, PI - side * 0.7, 0.0)
	_leg_l.rotation = Vector3(sit * 1.45, 0.0, 0.0)
	_leg_r.rotation = Vector3(sit * 1.35, 0.0, 0.0)
	var rest := sin(_t * 0.8) * 0.03
	_arm_l.rotation = Vector3(sit * 0.5, 0.0, -0.18 - sit * 0.35 + rest)
	_arm_r.rotation = Vector3(sit * 0.5, 0.0, 0.18 + sit * 0.35 - rest)
	_hair.rotation.x = -(0.1 + sin(_t * 1.3) * 0.04)


func world_position() -> Vector3:
	return global_transform.origin


## Where the rider's head is (for the camera to look at, on or off the board).
func body_position() -> Vector3:
	if _body == null:
		return world_position()
	return _body.global_position + Vector3(0, 1.1, 0)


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
		# Each leg hangs from a hip pivot, so it can push and sit.
		var hip := Node3D.new()
		hip.position = Vector3(x, 0.9, 0.0)
		_body.add_child(hip)
		_part(hip, _box(Vector3(0.1, 0.08, 0.22)), shoe, shader, Vector3(0, 0.04 - 0.9, 0.02))
		_part(hip, _capsule(0.055, 0.5), skin, shader, Vector3(0, 0.32 - 0.9, 0.03), Vector3(0.18, 0, 0))
		_part(hip, _capsule(0.065, 0.42), shorts, shader, Vector3(0, 0.68 - 0.9, 0.0), Vector3(-0.25, 0, 0))
		if x < 0.0:
			_leg_l = hip
		else:
			_leg_r = hip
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
