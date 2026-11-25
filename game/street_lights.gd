class_name StreetLights
extends Node3D
## Street lamps: now and then along the road, more often by the cottages and on the way into
## the village, and all along the seafront. They glow at magic hour and at night.
##
## Each lamp is the PropSet's `street_light` scene (or a built-in lamp post). In it, a node
## named "Glow" is shown only when the lamps are on, and any lights (OmniLight3D,
## SpotLight3D) are switched on for the few lamps nearest the camera (real lights are costly,
## so the rest just glow).

## How many lamps nearest the camera cast real light.
const LIT := 6

var scene: PackedScene
var _lamps: Array[Node3D] = []
var _glows: Array = [] # per lamp: Array of glow nodes
var _lights: Array = [] # per lamp: Array of [Light3D, energy]
var _on := -1.0
var _timer := 0.0
var _lit: Array[int] = []
var _rng := RandomNumberGenerator.new()


## Lamps beside the main road.
func build(course: Course, field: WorldField, rails: PackedByteArray, cottages: Array[Vector2]) -> void:
	_rng.seed = hash(course.run_seed * 919 + 5)
	var out := course.half_width + 0.35 + Road.VERGE_WIDTH + 0.55
	var last := -1000.0
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var s := 60.0
	var finish := course.finish_s()
	while s < course.length - 4.0:
		var p := course.position(s)
		var near_home := false
		for c in cottages:
			if Vector2(p.x, p.z).distance_squared_to(c) < 75.0 * 75.0:
				near_home = true
				break
		var village := s > course.length - 480.0
		var gap := 34.0 if village else (40.0 if near_home else 230.0)
		if s - last >= gap * _rng.randf_range(0.9, 1.25) and course.tunnel_ramp(s, 25.0) <= 0.0 and absf(s - finish) > 12.0 and absf(course.curvature(s)) < 1.0 / 30.0:
			# Keep off the side with a railing; on the way into the village, keep to one side.
			var r := rails[clampi(int(s / Road.STEP), 0, rails.size() - 1)] if not rails.is_empty() else 0
			var want := side if not village else 1.0
			var ok := true
			if (want < 0.0 and (r & 1) != 0) or (want > 0.0 and (r & 2) != 0):
				want = -want
				if (want < 0.0 and (r & 1) != 0) or (want > 0.0 and (r & 2) != 0):
					ok = false
			if ok:
				var rt := course.right(s)
				var foot := p + rt * (want * out)
				foot.y = field.height_at(foot.x, foot.z) if field != null else p.y
				foot.y = minf(foot.y, p.y) - 0.05
				var x := -rt * want # the road is on the lamp's +X side
				add_lamp(self, Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), foot))
				last = s
				side = -side
		s += 2.0


## Adds one lamp under `parent` (local transform `xf`).
func add_lamp(parent: Node3D, xf: Transform3D) -> void:
	var lamp: Node3D
	if scene != null:
		var n := scene.instantiate()
		if n is Node3D:
			lamp = n
		else:
			n.free()
	if lamp == null:
		lamp = _placeholder()
	lamp.transform = xf
	parent.add_child(lamp)
	var glows := []
	var lights := []
	_collect(lamp, glows, lights)
	_lamps.append(lamp)
	_glows.append(glows)
	_lights.append(lights)
	for g: Node3D in glows:
		g.visible = false
	for l: Array in lights:
		(l[0] as Light3D).visible = false


func count() -> int:
	return _lamps.size()


func _collect(n: Node, glows: Array, lights: Array) -> void:
	if n is Light3D:
		lights.append([n, (n as Light3D).light_energy])
	elif n is Node3D and String(n.name).begins_with("Glow"):
		glows.append(n)
	for c in n.get_children():
		_collect(c, glows, lights)


## `on`: 0 by day, 1 at night.
func update(delta: float, camera_pos: Vector3, on: float) -> void:
	if absf(on - _on) > 0.01:
		_on = on
		for gs: Array in _glows:
			for g: Node3D in gs:
				g.visible = on > 0.3
		_timer = 0.0
		for i in _lit:
			for l: Array in _lights[i]:
				(l[0] as Light3D).light_energy = float(l[1]) * on
	if on <= 0.3:
		if not _lit.is_empty():
			for i in _lit:
				for l: Array in _lights[i]:
					(l[0] as Light3D).visible = false
			_lit.clear()
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.3
	# The few nearest lamps cast real light.
	var near: Array = []
	for i in _lamps.size():
		if _lights[i].is_empty() or not _lamps[i].is_inside_tree():
			continue
		var d := _lamps[i].global_position.distance_squared_to(camera_pos)
		if d < 220.0 * 220.0:
			near.append([d, i])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var want: Array[int] = []
	for k in mini(LIT, near.size()):
		want.append(near[k][1])
	for i in _lit:
		if not want.has(i):
			for l: Array in _lights[i]:
				(l[0] as Light3D).visible = false
	for i in want:
		for l: Array in _lights[i]:
			var light := l[0] as Light3D
			light.visible = true
			light.light_energy = float(l[1]) * on
	_lit = want


static var _post_mat: ShaderMaterial
static var _glow_mat: ShaderMaterial


func _placeholder() -> Node3D:
	if _post_mat == null:
		var shader: Shader = load("res://shaders/toon.gdshader")
		_post_mat = ShaderMaterial.new()
		_post_mat.shader = shader
		_post_mat.set_shader_parameter("albedo", Color(0.25, 0.32, 0.33))
		_post_mat.set_shader_parameter("rim_strength", 0.4)
		_glow_mat = ShaderMaterial.new()
		_glow_mat.shader = shader
		_glow_mat.set_shader_parameter("albedo", Color(1.0, 0.85, 0.6))
		_glow_mat.set_shader_parameter("emission", Color(1.0, 0.72, 0.38) * 4.0)
	var root := Node3D.new()
	root.name = "StreetLight"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := Color.WHITE
	Placeholders.cone(st, Vector3(0, -0.3, 0), 0.16, 0.12, 0.8, 8, c, c)
	Placeholders.cone(st, Vector3(0, 0.5, 0), 0.07, 0.055, 3.9, 8, c, c)
	Placeholders.box(st, Transform3D(Basis(), Vector3(0.45, 4.38, 0)), Vector3(0.95, 0.07, 0.07), c)
	Placeholders.box(st, Transform3D(Basis(), Vector3(0.92, 4.32, 0)), Vector3(0.5, 0.16, 0.3), c)
	var post := MeshInstance3D.new()
	post.mesh = st.commit()
	post.material_override = _post_mat
	root.add_child(post)
	var glow := MeshInstance3D.new()
	glow.name = "Glow"
	var gb := BoxMesh.new()
	gb.size = Vector3(0.4, 0.05, 0.24)
	glow.mesh = gb
	glow.position = Vector3(0.92, 4.22, 0)
	glow.material_override = _glow_mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glow)
	var light := OmniLight3D.new()
	light.position = Vector3(0.92, 3.9, 0)
	light.light_color = Color(1.0, 0.78, 0.5)
	light.light_energy = 1.3
	light.omni_range = 12.0
	light.omni_attenuation = 2.0
	light.shadow_enabled = false
	root.add_child(light)
	return root
