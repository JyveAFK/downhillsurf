class_name Road
extends Node3D
## The asphalt ribbon with its markings, the tunnels, and the guardrails along the drops.

const STEP := 2.0
const RAIL_OFFSET := 0.9 ## Guardrail distance beyond the asphalt edge.
## The tunnel tube runs this far out past each end of the hill, and the portal stands there.
## It must cover the slot the ground leaves for the tube (see Terrain), so no gap shows.
const PORTAL_OUT := 7.5
## The road's edge slopes down past the asphalt, this wide and this deep, into the ground,
## so no gap shows under the road from beside it.
const VERGE_WIDTH := 1.1
const VERGE_DROP := 0.7

var course: Course
var field: WorldField
var road_material: ShaderMaterial
var concrete_material: ShaderMaterial
var rail_material: ShaderMaterial
var lamp_material: ShaderMaterial
var tube_material: ShaderMaterial

## Per 2 m step, which sides have a guardrail (bit 1 = left, bit 2 = right). Props avoid them.
var rails := PackedByteArray()


func build(p_course: Course, p_field: WorldField) -> void:
	course = p_course
	field = p_field
	_build_ribbon()
	for t in course.tunnels:
		_build_tunnel(t)
	_plan_rails()
	_build_rails()


func _build_ribbon() -> void:
	var w := course.half_width + 0.35
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var n := int(course.length / STEP) + 1
	var vw := w + VERGE_WIDTH
	var lanes := [-vw, -w, -course.half_width * 0.5, 0.0, course.half_width * 0.5, w, vw]
	for i in n:
		var s := minf(float(i) * STEP, course.length)
		var f := course.frame(s)
		var dark := course.tunnel_ramp(s, 8.0)
		for x: float in lanes:
			var verge := absf(x) > w + 0.01
			verts.append(f.origin + f.basis.x * x + Vector3(0, 0.04 - (VERGE_DROP if verge else 0.0), 0))
			norms.append((f.basis.y + f.basis.x * signf(x) * 0.35).normalized() if verge else f.basis.y)
			uvs.append(Vector2(x, s))
			cols.append(Color(dark, 0, 0))
	var m := lanes.size()
	for i in n - 1:
		for j in m - 1:
			var a := i * m + j
			var b := a + m
			idx.append_array([a, b, a + 1, a + 1, b, b + 1])
	add_child(_mesh_instance(verts, norms, uvs, cols, idx, road_material))


func _build_tunnel(t: Vector2) -> void:
	# A boxy tube with chamfered ceiling corners, faces pointing inwards, and a portal at each end.
	var hw := course.half_width + 1.3
	var edge := course.half_width + 0.3
	# Floor strip from the asphalt edge to the wall, up the wall, across the chamfered
	# ceiling, down and back along the floor: one loop, so every face points inwards.
	var section := [Vector2(-edge, 0.03), Vector2(-hw, 0.03), Vector2(-hw, 4.6), Vector2(-hw + 1.6, 6.6), Vector2(hw - 1.6, 6.6), Vector2(hw, 4.6), Vector2(hw, 0.03), Vector2(edge, 0.03)]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var s0 := t.x - PORTAL_OUT
	var s1 := t.y + PORTAL_OUT
	var n := int((s1 - s0) / STEP) + 1
	var m := section.size()
	for i in n:
		var s := minf(s0 + float(i) * STEP, s1)
		var f := course.frame(s)
		var up := Vector3.UP
		for j in m:
			var p: Vector2 = section[j]
			verts.append(f.origin + f.basis.x * p.x + up * p.y)
			var nn := Vector2.ZERO
			if j > 0:
				nn += (section[j] - section[j - 1]).orthogonal()
			if j < m - 1:
				nn += (section[j + 1] - section[j]).orthogonal()
			nn = nn.normalized()
			norms.append((f.basis.x * nn.x + up * nn.y).normalized())
			var shade := 0.4 if j <= 1 or j >= m - 2 else 0.62
			cols.append(Color(shade, shade, shade * 0.97))
	for i in n - 1:
		for j in m - 1:
			var a := i * m + j
			var b := a + m
			idx.append_array([a, a + 1, b, a + 1, b + 1, b])
	var tube := _mesh_instance(verts, norms, PackedVector2Array(), cols, idx, tube_material)
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	add_child(tube)
	# Ceiling lamps.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := s0 + 6.0
	while s < s1 - 3.0:
		var f := course.frame(s)
		var xf := Transform3D(Basis(f.basis.x, Vector3.UP, f.basis.x.cross(Vector3.UP)), f.origin + Vector3(0, 6.5, 0))
		Placeholders.box(st, xf, Vector3(0.5, 0.15, 2.2), Color.WHITE)
		s += 12.0
	var lamps := MeshInstance3D.new()
	lamps.mesh = st.commit()
	lamps.material_override = lamp_material
	lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamps)
	# Portals: a concrete face around the opening at each end.
	var pst := SurfaceTool.new()
	pst.begin(Mesh.PRIMITIVE_TRIANGLES)
	for end: float in [s0, s1]:
		var f := course.frame(end)
		var fwd := f.basis.x.cross(Vector3.UP)
		var b := Basis(f.basis.x, Vector3.UP, fwd)
		var o := f.origin
		var c := Color(0.86, 0.84, 0.8)
		var side := 7.0
		Placeholders.box(pst, Transform3D(b, o + b.x * (hw + side * 0.5) + Vector3(0, 6.0, 0)), Vector3(side, 14.0, 1.6), c)
		Placeholders.box(pst, Transform3D(b, o - b.x * (hw + side * 0.5) + Vector3(0, 6.0, 0)), Vector3(side, 14.0, 1.6), c)
		Placeholders.box(pst, Transform3D(b, o + Vector3(0, 10.0, 0)), Vector3(hw * 2.0 + 0.1, 6.8, 1.6), c)
		Placeholders.box(pst, Transform3D(b, o + Vector3(0, 13.3, 0)), Vector3(hw * 2.0 + side * 2.0 + 0.6, 0.6, 2.0), c.darkened(0.15))
		# Fill the two top corners of the opening down to the tube's chamfered ceiling.
		for sx: float in [-1.0, 1.0]:
			for dz: float in [-0.8, 0.8]:
				var a := Vector3(sx * hw, 4.6, dz)
				var bb := Vector3(sx * hw, 6.7, dz)
				var cc := Vector3(sx * (hw - 1.6), 6.7, dz)
				var xf := Transform3D(b, o)
				Placeholders.tri(pst, xf, a, bb, cc, c)
				Placeholders.tri(pst, xf, a, cc, bb, c)
	var portals := MeshInstance3D.new()
	pst.index()
	portals.mesh = pst.commit()
	portals.material_override = concrete_material
	add_child(portals)


func _plan_rails() -> void:
	var n := int(course.length / STEP) + 1
	rails.resize(n)
	rails.fill(0)
	for side: float in [-1.0, 1.0]:
		var bit := 1 if side < 0.0 else 2
		var flags := PackedByteArray()
		flags.resize(n)
		for i in n:
			var s := float(i) * STEP
			if course.tunnel_ramp(s, 25.0) > 0.0 or s > course.length - course.final_approach + 40.0:
				continue
			var p := course.position(s)
			var r := course.right(s) * side
			var probe := p + r * (course.half_width + 7.0)
			var drop := p.y - field.height_at(probe.x, probe.z)
			flags[i] = 1 if drop > 2.2 else 0
		# Close short gaps, then drop short runs.
		_fill_runs(flags, 0, 10)
		_fill_runs(flags, 1, 12)
		for i in n:
			if flags[i] == 1:
				rails[i] |= bit


## Turns runs of `value` shorter than `shortest` steps into the other value.
static func _fill_runs(flags: PackedByteArray, value: int, shortest: int) -> void:
	var i := 0
	var n := flags.size()
	while i < n:
		if flags[i] != value:
			i += 1
			continue
		var j := i
		while j < n and flags[j] == value:
			j += 1
		if j - i < shortest and i > 0 and j < n:
			for k in range(i, j):
				flags[k] = 1 - value
		i = j


func _build_rails() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var metal := Color(0.86, 0.87, 0.9)
	var post := Color(0.62, 0.63, 0.66)
	var n := rails.size()
	for side: float in [-1.0, 1.0]:
		var bit := 1 if side < 0.0 else 2
		for i in n - 1:
			if (rails[i] & bit) == 0 or (rails[i + 1] & bit) == 0:
				continue
			var s0 := float(i) * STEP
			var s1 := s0 + STEP
			var lat := side * (course.half_width + RAIL_OFFSET)
			var a := course.position(s0) + course.right(s0) * lat
			var b := course.position(s1) + course.right(s1) * lat
			var out0 := course.right(s0) * side
			var out1 := course.right(s1) * side
			# The beam: a shallow W profile, faces both ways.
			for band in [[0.48, 0.66, 0.0], [0.66, 0.84, 0.06]]:
				var y0: float = band[0]
				var y1: float = band[1]
				var bulge: float = band[2]
				var q := [a + Vector3(0, y0, 0) + out0 * bulge, b + Vector3(0, y0, 0) + out1 * bulge, b + Vector3(0, y1, 0) + out1 * (0.06 - bulge), a + Vector3(0, y1, 0) + out0 * (0.06 - bulge)]
				_double_quad(st, q, -out0, metal)
			if i % 2 == 0:
				var basis := Basis(course.right(s0), Vector3.UP, course.right(s0).cross(Vector3.UP))
				Placeholders.box(st, Transform3D(basis, a + Vector3(0, -0.3, 0) + out0 * 0.1), Vector3(0.12, 1.4, 0.12), post)
	if rails.count(0) == n:
		return
	st.index()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = rail_material
	add_child(mi)


static func _double_quad(st: SurfaceTool, q: Array, n: Vector3, color: Color) -> void:
	for pass_i in 2:
		var order := [0, 1, 2, 0, 2, 3] if pass_i == 0 else [0, 2, 1, 0, 3, 2]
		var nn := n if pass_i == 0 else -n
		for k in order:
			st.set_color(color)
			st.set_normal(nn)
			st.add_vertex(q[k])


func _mesh_instance(verts: PackedVector3Array, norms: PackedVector3Array, uvs: PackedVector2Array, cols: PackedColorArray, idx: PackedInt32Array, mat: Material) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	if not uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi
