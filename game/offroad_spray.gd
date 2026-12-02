class_name OffroadSpray
extends CPUParticles3D
## A small spray of grass bits and dust kicked up behind the wheels when the board runs
## off the road onto the grass. CPU particles, so they work the same on every renderer.
##
## Its material is shared (`shared_material()`), so the title screen can draw one, out of
## sight, to get the shader compiled before the ride: no hitch the first time you run wide.

static var _material: StandardMaterial3D
static var _mesh: QuadMesh


static func shared_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.vertex_color_use_as_albedo = true
		_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _material


func _init() -> void:
	if _mesh == null:
		_mesh = QuadMesh.new()
		_mesh.size = Vector2(0.07, 0.07)
		_mesh.material = shared_material()
	mesh = _mesh
	amount = 28
	lifetime = 0.55
	emitting = false
	local_coords = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	emission_box_extents = Vector3(0.18, 0.02, 0.05)
	direction = Vector3(0, 1, 0.8)
	spread = 35.0
	initial_velocity_min = 1.2
	initial_velocity_max = 2.6
	gravity = Vector3(0, -7.5, 0)
	damping_min = 1.0
	damping_max = 2.0
	scale_amount_min = 0.6
	scale_amount_max = 1.4
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.42, 0.58, 0.26, 0.95))
	ramp.set_color(1, Color(0.62, 0.56, 0.42, 0.0))
	color_ramp = ramp
	var tint := Gradient.new()
	tint.set_color(0, Color(0.8, 1.0, 0.7))
	tint.set_color(1, Color(1.0, 0.92, 0.8))
	color_initial_ramp = tint


## Turn this into the white spray of ice and snow thrown up by a sliding board (drifting).
func make_icy() -> void:
	amount = 40
	lifetime = 0.7
	direction = Vector3(0, 0.6, 1)
	spread = 50.0
	gravity = Vector3(0, -4.0, 0)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.97, 0.99, 1.0, 0.95))
	ramp.set_color(1, Color(0.85, 0.92, 1.0, 0.0))
	color_ramp = ramp
	var tint := Gradient.new()
	tint.set_color(0, Color(1, 1, 1))
	tint.set_color(1, Color(0.9, 0.95, 1.0))
	color_initial_ramp = tint


## 0 = off; up to 1 = a full spray (scaled by how fast and how far out on the grass).
func set_strength(v: float) -> void:
	var on := v > 0.05
	if on != emitting:
		emitting = on
	speed_scale = lerpf(0.8, 1.3, clampf(v, 0.0, 1.0))
	initial_velocity_max = lerpf(1.4, 3.0, clampf(v, 0.0, 1.0))
