class_name Terrain
extends Node3D
## Builds the ground meshes once, at the start of a run.
##
## Near the road: 256 m chunks from the carved 4 m grid (4 m triangles near the road,
## 16 m further out). Beyond that grid: 1 km chunks of the natural land at 64 m, out to the
## horizon. Every chunk has skirts (strips hanging down at its edges) to hide cracks
## between detail levels.

const FAR_CHUNK := 1024.0
const FAR_RES := 64.0
const FAR_RADIUS := 9216.0

var material: Material

var _jobs: Array = []
var _results: Array = []
var _mutex := Mutex.new()
var _field: WorldField
var _land: Land
var _course: Course


func build(field: WorldField, land: Land, course: Course, tree: SceneTree, progress: Callable) -> void:
	_field = field
	_land = land
	_course = course
	_jobs.clear()
	for cz in field.chunks_z():
		for cx in field.chunks_x():
			var near := _chunk_near_road(cx, cz)
			_jobs.append({"kind": 0, "cx": cx, "cz": cz, "step": 1 if near else 4})
	var centre := field.origin + field.size() * 0.5
	var lo := ((centre - Vector2(FAR_RADIUS, FAR_RADIUS)) / FAR_CHUNK).floor() * FAR_CHUNK
	var count := int(ceil(FAR_RADIUS * 2.0 / FAR_CHUNK)) + 1
	for j in count:
		for i in count:
			var o := lo + Vector2(i, j) * FAR_CHUNK
			if o.x >= field.origin.x and o.y >= field.origin.y and o.x + FAR_CHUNK <= field.origin.x + field.size().x and o.y + FAR_CHUNK <= field.origin.y + field.size().y:
				continue # Entirely inside the near grid.
			_jobs.append({"kind": 1, "ox": o.x, "oz": o.y})
	_results.resize(_jobs.size())
	await Parallel.run(tree, _jobs.size(), _build_job, "Building the ground", progress)
	for r in _results:
		if r == null:
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, r)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = material
		add_child(mi)
	_results.clear()


func _chunk_near_road(cx: int, cz: int) -> bool:
	var per := int(WorldField.CHUNK / WorldField.RES)
	for jz in range(cz * per, (cz + 1) * per + 1, 2):
		for jx in range(cx * per, (cx + 1) * per + 1, 2):
			if _field.road_d[_field.index(jx, jz)] < 200.0:
				return true
	# Also anything within 200 m of the road but outside reach of the road info.
	var c := _field.origin + Vector2(cx + 0.5, cz + 0.5) * WorldField.CHUNK
	for i in range(0, _course.points.size(), 20):
		var p := _course.points[i]
		if Vector2(p.x, p.z).distance_to(c) < WorldField.CHUNK * 0.71 + 200.0:
			return true
	return false


func _build_job(i: int) -> void:
	var job: Dictionary = _jobs[i]
	var arrays: Array
	if job.kind == 0:
		arrays = _near_chunk(job.cx, job.cz, job.step)
	else:
		arrays = _far_chunk(job.ox, job.oz)
	_mutex.lock()
	_results[i] = arrays
	_mutex.unlock()


func _near_chunk(cx: int, cz: int, stride: int) -> Array:
	var per := int(WorldField.CHUNK / WorldField.RES)
	var g := floori(float(per) / float(stride))
	var jx0 := cx * per
	var jz0 := cz * per
	# Everything shared is read through this job's own copies and local variables: the threads
	# slow each other down a lot when they all reach into _field for every point.
	var land := _land.thread_copy()
	var course := land.course
	var field_h := _field.height
	var field_natural := _field.natural
	var road_d := _field.road_d
	var road_s := _field.road_s
	var nx := _field.nx
	var nz := _field.nz
	var ox := _field.origin.x
	var oz := _field.origin.y
	var res := WorldField.RES * float(stride)
	var hw := course.half_width
	var heights := PackedFloat32Array()
	var colors := PackedColorArray()
	var holes := PackedByteArray()
	var normals := PackedVector3Array()
	heights.resize((g + 1) * (g + 1))
	colors.resize(heights.size())
	holes.resize(heights.size())
	normals.resize(heights.size())
	for j in g + 1:
		for i in g + 1:
			var jx := jx0 + i * stride
			var jz := jz0 + j * stride
			var k := jz * nx + jx
			var v := j * (g + 1) + i
			heights[v] = field_h[k]
			var x := ox + float(jx) * WorldField.RES
			var z := oz + float(jz) * WorldField.RES
			# Normal from the 4 m grid (clamped at its edges).
			var l := field_h[jz * nx + maxi(jx - stride, 0)]
			var r := field_h[jz * nx + mini(jx + stride, nx - 1)]
			var u := field_h[maxi(jz - stride, 0) * nx + jx]
			var d := field_h[mini(jz + stride, nz - 1) * nx + jx]
			normals[v] = Vector3(l - r, 2.0 * res, u - d).normalized()
			var rd := road_d[k]
			var cut := clampf((field_h[k] - field_natural[k]) * -0.08, 0.0, 1.0) # dug into the hill
			var dirt := 1.0 - smoothstep(hw + 0.6, hw + WorldField.SHOULDER + 1.2, rd)
			var sand := 1.0 - smoothstep(1.5, 5.0, field_h[k])
			colors[v] = Color(cut, land.forest(x, z) * (1.0 - dirt), sand, dirt)
			if rd < hw + 1.6:
				# Open the ground round each portal face, where it would otherwise slope across
				# the opening (hidden by the wing walls and the portal block). Behind the face
				# the hill stays well above the tube, so it needs no opening.
				var pd := course.portal_depth(road_s[k])
				if pd > -2.0 and pd < 2.5:
					holes[v] = 1
	var origin := Vector3(ox + float(jx0) * WorldField.RES, 0.0, oz + float(jz0) * WorldField.RES)
	return _mesh_arrays(origin, g, res, heights, normals, colors, holes, 10.0)


func _far_chunk(ox: float, oz: float) -> Array:
	var land := _land.thread_copy()
	var g := int(FAR_CHUNK / FAR_RES)
	var heights := PackedFloat32Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var holes := PackedByteArray()
	var ext := g + 3
	var ext_h := PackedFloat32Array()
	ext_h.resize(ext * ext)
	for j in ext:
		var z := oz + float(j - 1) * FAR_RES
		var row := land.row(z)
		for i in ext:
			ext_h[j * ext + i] = land.height_in_row(ox + float(i - 1) * FAR_RES, row)
	heights.resize((g + 1) * (g + 1))
	colors.resize(heights.size())
	normals.resize(heights.size())
	holes.resize(heights.size())
	var f := _field
	var fmax := f.origin + f.size()
	for j in g + 1:
		for i in g + 1:
			var v := j * (g + 1) + i
			var e := (j + 1) * ext + i + 1
			heights[v] = ext_h[e]
			normals[v] = Vector3(ext_h[e - 1] - ext_h[e + 1], 2.0 * FAR_RES, ext_h[e - ext] - ext_h[e + ext]).normalized()
			var x := ox + float(i) * FAR_RES
			var z := oz + float(j) * FAR_RES
			colors[v] = Color(0.0, land.forest(x, z), 1.0 - smoothstep(1.5, 5.0, ext_h[e]), 0.0)
	# Leave out quads that the near grid covers.
	for j in g:
		for i in g:
			var x := ox + (float(i) + 0.5) * FAR_RES
			var z := oz + (float(j) + 0.5) * FAR_RES
			if x > f.origin.x and z > f.origin.y and x < fmax.x and z < fmax.y:
				holes[j * (g + 1) + i] = 2
	return _mesh_arrays(Vector3(ox, 0.0, oz), g, FAR_RES, heights, normals, colors, holes, 40.0, Rect2(f.origin, f.size()))


## holes: 1 on a vertex removes every quad touching it; 2 on a quad's first corner removes that quad.
func _mesh_arrays(origin: Vector3, g: int, res: float, heights: PackedFloat32Array, normals: PackedVector3Array, colors: PackedColorArray, holes: PackedByteArray, skirt: float, skip := Rect2()) -> Array:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var w := g + 1
	verts.resize(w * w)
	for j in w:
		for i in w:
			verts[j * w + i] = origin + Vector3(float(i) * res, heights[j * w + i], float(j) * res)
	norms = normals.duplicate()
	cols = colors.duplicate()
	for j in g:
		for i in g:
			var a := j * w + i
			if holes[a] == 2:
				continue
			if holes[a] == 1 or holes[a + 1] == 1 or holes[a + w] == 1 or holes[a + w + 1] == 1:
				continue
			idx.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
	# Skirts along the four edges.
	var edges := [[0, 1, 0], [w * g, 1, 1], [0, w, 1], [g, w, 0]]
	for e in edges:
		var start: int = e[0]
		var stride: int = e[1]
		var flip: bool = e[2] == 1
		var base := verts.size()
		for k in w:
			var src := start + k * stride
			verts.append(verts[src] - Vector3(0.0, skirt, 0.0))
			norms.append(norms[src])
			cols.append(cols[src])
		for k in g:
			var a := start + k * stride
			var b := start + (k + 1) * stride
			if skip.has_area():
				var m := (verts[a] + verts[b]) * 0.5
				if skip.grow(-1.0).has_point(Vector2(m.x, m.z)):
					continue # this edge runs inside the near grid
			var c := base + k
			var d := base + k + 1
			if flip:
				idx.append_array([a, c, b, b, c, d])
			else:
				idx.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays
