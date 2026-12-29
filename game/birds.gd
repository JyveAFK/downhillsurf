class_name Birds
extends Node3D
## Now and then a small flock crosses the sky over the road ahead: dark birds up high in the
## mountains, white gulls nearer the coast. When they come and which way they fly come from
## the seed.

signal gulls_passing

## Seconds between flocks (each gap is picked between these).
@export var gap_min := 60.0
@export var gap_max := 120.0

var _rng := RandomNumberGenerator.new()
var _timer := 0.0
var _flocks: Array = [] # each: {mm, start, dir, speed, length, t, offsets}
var _mat: ShaderMaterial
var _gull: ArrayMesh
var _dark: ArrayMesh


func setup(p_seed: int) -> void:
	_rng.seed = hash(p_seed * 2203 + 41)
	_timer = _rng.randf_range(25.0, 60.0)
	for f: Dictionary in _flocks:
		(f.node as Node).queue_free()
	_flocks.clear()
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://shaders/bird.gdshader")
		_gull = _bird_mesh(2.6, Color(0.97, 0.97, 0.98), Color(0.35, 0.37, 0.42))
		_dark = _bird_mesh(1.5, Color(0.12, 0.12, 0.15), Color(0.08, 0.08, 0.1))


## What the flocks are drawn with (after setup), for WarmUp: none is there while loading.
func material() -> Material:
	return _mat


## `coastal` 0..1: how near the sea (gulls when near).
func update(delta: float, rider_pos: Vector3, forward: Vector3, coastal: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_timer = _rng.randf_range(gap_min, gap_max)
		_spawn(rider_pos, forward, coastal > 0.35)
	for i in range(_flocks.size() - 1, -1, -1):
		var f: Dictionary = _flocks[i]
		f.t += delta
		var travelled: float = f.t * float(f.speed)
		if travelled > float(f.length):
			(f.node as Node).queue_free()
			_flocks.remove_at(i)
			continue
		var mm: MultiMesh = f.mm
		var dir: Vector3 = f.dir
		var centre: Vector3 = f.start + dir * travelled
		var b := Basis(Vector3.UP.cross(-dir).normalized(), Vector3.UP, -dir) # flying along -Z
		var offs: Array = f.offsets
		for k in offs.size():
			var o: Vector3 = offs[k]
			var bob := Vector3(0, sin(f.t * 0.9 + float(k) * 1.7) * 0.6, 0)
			mm.set_instance_transform(k, Transform3D(b, centre + b * o + bob))


func _spawn(rider_pos: Vector3, forward: Vector3, gulls: bool) -> void:
	var count := _rng.randi_range(4, 8) if gulls else _rng.randi_range(6, 13)
	var right := forward.cross(Vector3.UP).normalized()
	var ahead := rider_pos + forward * _rng.randf_range(45.0, 110.0)
	ahead.y += _rng.randf_range(10.0, 22.0) if gulls else _rng.randf_range(24.0, 50.0)
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var dir := (right * side).rotated(Vector3.UP, _rng.randf_range(-0.6, 0.6)).normalized()
	var length := 420.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _gull if gulls else _dark
	mm.instance_count = count
	var offs := []
	for k in count:
		# A loose V: each bird a little behind and to one side of the one before.
		var row := floorf(float(k + 1) * 0.5)
		var lr := -1.0 if k % 2 == 1 else 1.0
		offs.append(Vector3(lr * row * _rng.randf_range(1.6, 2.6), _rng.randf_range(-1.0, 1.0), row * _rng.randf_range(1.8, 3.0)) * (2.4 if gulls else 1.5))
		mm.set_instance_color(k, Color.WHITE)
		mm.set_instance_custom_data(k, Color(_rng.randf(), _rng.randf_range(1.6, 2.2) if gulls else _rng.randf_range(3.0, 4.2), 0.8 if gulls else 0.3, 0.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))
	add_child(mmi)
	_flocks.append({"node": mmi, "mm": mm, "start": ahead - dir * length * 0.5, "dir": dir, "speed": 11.0 if gulls else 14.0, "length": length, "t": 0.0, "offsets": offs})
	update(0.0, rider_pos, forward, 0.0) # place them before the first draw
	if gulls:
		gulls_passing.emit()


## A bird about `span` metres wingtip to wingtip, flying along -Z: a slim body and two
## wings swept back a little (the shader flaps them).
static func _bird_mesh(span: float, body: Color, tips: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := span * 0.5
	var l := span * 0.32
	var verts := [
		# body: a flat diamond
		[Vector3(0, 0, -l * 0.6), body], [Vector3(span * 0.05, 0, 0), body], [Vector3(0, 0, l * 0.7), body],
		[Vector3(0, 0, -l * 0.6), body], [Vector3(0, 0, l * 0.7), body], [Vector3(-span * 0.05, 0, 0), body],
	]
	for sx: float in [-1.0, 1.0]:
		var root_f := Vector3(sx * span * 0.04, 0, -l * 0.25)
		var root_b := Vector3(sx * span * 0.04, 0, l * 0.2)
		var elbow := Vector3(sx * h * 0.5, 0.0, -l * 0.15)
		var tip := Vector3(sx * h, 0.0, l * 0.3)
		verts.append_array([[root_f, body], [elbow, body], [root_b, body]])
		verts.append_array([[elbow, body], [tip, tips], [root_b, body]])
	for v: Array in verts:
		st.set_color(v[1])
		st.set_normal(Vector3.UP)
		st.add_vertex(v[0])
	return st.commit()
