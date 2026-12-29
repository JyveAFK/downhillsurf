class_name Town
extends Node3D
## The seaside town, and the trick that keeps it far away for most of the ride.
##
## The town (its headland, houses, hotels, lighthouse, pier and the hills behind it) is
## one piece. Its true place is where the road ends. For most of the ride it is pushed
## further out along the coast direction, so it never seems to get closer. It is only moved
## while the rider cannot see it: behind a crest, a cutting, rocks, out of view on a bend,
## or while in a tunnel. Each time it moves to where it should be to look as far away as at
## the start. From about 60% of the run the hold is released bit by bit, and by about 86%
## it is back in its true place for good, so the last part of the ride really does roll down
## into town.
##
## Some seeds have no village at all (`village` false, about one in three): the road comes
## down to the shore and ends at a small stop with benches and a lamp, the clock, the
## island and the boat. Then there is nothing to hide, so the trick does not run.
##
## The clock at the end (the built-in tower, or PropSet `ending_landmark`) shows the time
## of day on the faces towards the sea and onward along the road, and how long the ride
## took, as a stopwatch, on the faces towards where you stop and inland. Any nodes in an
## own landmark scene named HourHand*, MinuteHand* (time of day) and RideMinuteHand*,
## RideSecondHand* (the ride's time) are turned the same way: each about its own Z axis,
## clockwise as seen from its +Z side, pointing up (+Y) at twelve as it stands in the scene.

signal moved(from_extra: float, to_extra: float)

## Distance (along the course direction) the town is held at, at least.
@export var hold_distance := 3700.0
## On the longer roads (Long, Alpine) it starts further off than that, so it is held at the
## distance it starts at instead, but no further than this: beyond it the haze swallows the
## town. On Alpine it comes nearer until it is this far off, about half way, and stays there.
@export var hold_most := 8000.0
## Run fraction where the hold starts to ease off, and where the town is back for good.
@export var release_start := 0.6
@export var release_end := 0.86
## Seconds the town must stay hidden before it may move.
@export var hidden_delay := 0.25
## While in view, the town may still creep this fraction of the rider's own progress
## (far too slow to notice at this distance). 0 turns creeping off.
@export var creep := 0.12

var course: Course
var field: WorldField
## Whether this seed has a village at the end (see `seed_has_village`).
var village := true
var axis := Vector3(0, 0, -1)
var true_origin := Vector3.ZERO
var extra := 0.0 ## How far the town is pushed out beyond its true place.
var target_extra := 0.0
var hidden := false
var locked := false
var moves := 0
var hidden_seconds := 0.0

var _hold := 3700.0 # the distance this road's town is held at (see reset)
var _hidden_for := 0.0
var _check_timer := 0.0
var _last_axis_dist := 0.0
var _probe_points: Array[Vector3] = [] # local points that must all be hidden
var _landmark := Vector3(0, 0, 1e6) # local spot of the ending landmark
var _road_pts := PackedVector2Array() # local (x, z) of the road's centre line through town
var _rng := RandomNumberGenerator.new()
var _toon: Material
var _hands := {} # "HourHand" etc. -> Array of [Node3D, rest Transform3D]
var _sq_half := SQUARE_HALF
var _sq_depth := SQUARE_DEPTH
var _road_end := -1400.0 # local z where the seafront road ends


## True when this seed's ride ends in a village; about one in three seeds just come down to
## the sea. Drawn on its own, so it changes nothing else about the seed's road.
static func seed_has_village(p_seed: int) -> bool:
	var r := RandomNumberGenerator.new()
	r.seed = hash(p_seed * 4241 + 17)
	return r.randf() >= 1.0 / 3.0


func build(p_course: Course, p_field: WorldField, terrain_mat: Material, toon_mat: Material, foliage_mat: Material, road_mat: Material, props: PropSet) -> void:
	course = p_course
	field = p_field
	_toon = toon_mat
	_rng.seed = hash(course.run_seed * 7777 + 3)
	var end := course.points[course.last_index()]
	true_origin = Vector3(end.x, 0.0, end.z)
	if village:
		_sq_half = SQUARE_HALF
		_sq_depth = SQUARE_DEPTH
		_road_end = -1400.0
	else:
		# Just a small stop by the sea, and the road ends a little way past it.
		_sq_half = 13.0
		_sq_depth = 10.0
		_road_end = SQUARE_Z - _sq_half - 34.0
	_build_land(terrain_mat)
	_build_promenade(road_mat)
	_collect_road()
	_build_square(toon_mat)
	_build_lamp_plinths(toon_mat)
	_place_landmark(toon_mat, props)
	_place_boat(props)
	if village:
		_build_buildings(toon_mat, props)
	_build_trees(foliage_mat)
	print("[Town] ", "village" if village else "no village: the road ends by the sea")
	reset()


func reset() -> void:
	extra = 0.0
	moves = 0
	locked = false
	hidden_seconds = 0.0
	_hidden_for = 0.0
	_last_axis_dist = -1.0
	_hold = maxf(hold_distance, minf((true_origin - course.position(0.0)).dot(axis), hold_most))
	_update_target(0.0, course.position(0.0))
	extra = target_extra
	if not village:
		extra = 0.0 # nothing to keep far away
		locked = true
	position = true_origin + axis * extra


## Straight to where it belongs for a rider at `rider_s`, who starts there.
func jump_to(rider_s: float, rider_pos: Vector3) -> void:
	_update_target(rider_s, rider_pos)
	extra = target_extra
	position = true_origin + axis * extra


# --- The trick ---------------------------------------------------------------------------

func update(delta: float, camera: Camera3D, rider_s: float, rider_pos: Vector3) -> void:
	_update_target(rider_s, rider_pos)
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = 0.1
		hidden = is_hidden(camera, rider_s)
	if hidden:
		_hidden_for += delta
		hidden_seconds += delta
	else:
		_hidden_for = 0.0
	var axis_dist := (true_origin - rider_pos).dot(axis)
	var progress := maxf(_last_axis_dist - axis_dist, 0.0) if _last_axis_dist >= 0.0 else 0.0
	_last_axis_dist = axis_dist
	if locked:
		return
	if _hidden_for >= hidden_delay and absf(target_extra - extra) > 2.0:
		var before := extra
		extra = target_extra
		moves += 1
		moved.emit(before, extra)
	elif creep > 0.0 and target_extra > extra:
		extra = minf(target_extra, extra + progress * creep)
	elif creep > 0.0 and rider_s >= release_end * course.length:
		# The last metres home (hidden moves leave a metre or two over).
		extra = maxf(target_extra, extra - progress * creep)
	if target_extra <= 0.0 and extra <= 0.0 and rider_s >= release_end * course.length:
		extra = 0.0
		locked = true
	position = true_origin + axis * extra


func _update_target(rider_s: float, rider_pos: Vector3) -> void:
	if not village:
		target_extra = 0.0
		return
	var p := rider_s / course.length
	var axis_dist := (true_origin - rider_pos).dot(axis)
	var release := smoothstep(release_start, release_end, p)
	var held := lerpf(maxf(_hold, axis_dist), axis_dist, release)
	if p >= release_end:
		held = axis_dist
	target_extra = maxf(held - axis_dist, 0.0)


## True when no part of the town can be seen from the camera.
func is_hidden(camera: Camera3D, rider_s: float) -> bool:
	if course.in_tunnel(rider_s, 4.0):
		return true
	var from := camera.global_position
	for local in _probe_points:
		var p := global_transform * local
		if camera.is_position_in_frustum(p) and _line_clear(from, p):
			return false
	return true


func _line_clear(from: Vector3, to: Vector3) -> bool:
	var steps := 48
	for i in range(1, steps):
		var t := pow(float(i) / float(steps), 1.6)
		var p := from.lerp(to, t)
		if field.height_at(p.x, p.z) > p.y + 0.5:
			return false
	return true


# --- The place itself (local space: origin = end of the road, at sea level) -------------

## Shoreline: land is where x < shore(z). The road arrives at (0, 0) heading -z.
func shore(z: float) -> float:
	return 30.0 + 0.42 * z + 70.0 * sin(z / 230.0)


func land_height(x: float, z: float) -> float:
	var q := shore(z) - x # metres inland
	var h: float
	if q < 0.0:
		h = lerpf(2.4, -14.0, smoothstep(0.0, 30.0, -q))
	elif q < 70.0:
		h = 2.6 + q * 0.004
	elif q < 420.0:
		h = 2.9 + pow((q - 70.0) / 350.0, 1.3) * 55.0
	else:
		# Green hills rising behind the town, in a few rounded peaks.
		var rise := (q - 420.0) * 0.55 * (0.8 + 0.2 * sin(z / 140.0 + q / 95.0) + 0.25 * sin(z / 330.0 - 1.3))
		h = 57.9 + 480.0 * tanh(rise / 480.0)
	# Let the hills slope away to nothing at the near and inland edges, so wherever the town is
	# moved, its land ends in a low shore and never as a cliff hanging over the sea.
	if h > 3.0:
		var fade := (1.0 - smoothstep(-420.0, 80.0, z)) * smoothstep(-1700.0, -1350.0, x)
		h = 3.0 + (h - 3.0) * fade
	# Tuck the near edge under the real land behind the road's end.
	h -= smoothstep(-20.0, 60.0, z) * 40.0
	return h


func _build_land(material: Material) -> void:
	var res := 20.0
	var x0 := -1700.0
	var x1 := 400.0
	var z0 := -1900.0
	var z1 := 80.0
	var nx := int((x1 - x0) / res) + 1
	var nz := int((z1 - z0) / res) + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for j in nz:
		for i in nx:
			var x := x0 + float(i) * res
			var z := z0 + float(j) * res
			var h := land_height(x, z)
			verts.append(Vector3(x, h, z))
			var dx := land_height(x + 2.0, z) - land_height(x - 2.0, z)
			var dz := land_height(x, z + 2.0) - land_height(x, z - 2.0)
			norms.append(Vector3(-dx, 4.0, -dz).normalized())
			var q := shore(z) - x
			var forest := smoothstep(450.0, 650.0, q) * 0.8
			cols.append(Color(0.0, forest, 1.0 - smoothstep(1.0, 4.0, h), 0.0))
	for j in nz - 1:
		for i in nx - 1:
			var a := j * nx + i
			idx.append_array([a, a + 1, a + nx, a + 1, a + nx + 1, a + nx])
	# Skirts: walls of ground hanging from every edge down below the sea floor, so the
	# town's land never shows a gap in the air against the real land, wherever it is moved.
	var rim := []
	for i in nx:
		rim.append(i) # far edge (z0)
	for j in range(1, nz):
		rim.append(j * nx + nx - 1) # seaward edge (x1)
	for i in range(nx - 2, -1, -1):
		rim.append((nz - 1) * nx + i) # near edge (z1)
	for j in range(nz - 2, -1, -1):
		rim.append(j * nx) # inland edge (x0)
	var base := verts.size()
	for k: int in rim:
		var v := verts[k]
		verts.append(Vector3(v.x, -60.0, v.z))
		norms.append(norms[k])
		cols.append(cols[k])
	for k in rim.size() - 1:
		var a: int = rim[k]
		var b: int = rim[k + 1]
		var c := base + k
		var d := base + k + 1
		idx.append_array([a, c, b, b, c, d]) # outward only: unseen from inside the bay
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	add_child(mi)
	# Probe points: the town's rooftops and the hill above it. All must be hidden to move.
	_probe_points.clear()
	for z: float in [-150.0, -550.0, -1000.0]:
		var x := shore(z) - 160.0
		_probe_points.append(Vector3(x, land_height(x, z) + 14.0, z))
	var hz := -700.0
	var hx := shore(hz) - 700.0
	_probe_points.append(Vector3(hx, land_height(hx, hz) + 5.0, hz))


func _promenade_x(z: float) -> float:
	return (shore(z) - 22.0) * smoothstep(0.0, -160.0, z)


func _build_promenade(material: Material) -> void:
	# The seafront road, carrying on from the end of the main road at the same height, with
	# the same sloping edges.
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray() # black: never darkened as if in a tunnel
	var idx := PackedInt32Array()
	var w := course.half_width + 0.35
	var vw := w + Road.VERGE_WIDTH
	var y := promenade_height()
	var lanes := [[-vw, -Road.VERGE_DROP], [-w, 0.0], [w, 0.0], [vw, -Road.VERGE_DROP]]
	var run := 0.0
	var prev := Vector3.ZERO
	var n := 0
	var z := 0.0
	while z > _road_end:
		var p := Vector3(_promenade_x(z), y, z)
		var nxt := Vector3(_promenade_x(z - 4.0), y, z - 4.0)
		var fwd := (nxt - p).normalized()
		var r := Vector3(-fwd.z, 0.0, fwd.x)
		if n > 0:
			run += p.distance_to(prev)
		prev = p
		for l: Array in lanes:
			var x: float = l[0]
			verts.append(p + r * x + Vector3(0.0, l[1], 0.0))
			norms.append((Vector3.UP + r * signf(x) * 0.35).normalized() if absf(x) > w + 0.01 else Vector3.UP)
			uvs.append(Vector2(x, run))
			cols.append(Color(0, 0, 0))
		n += 1
		z -= 4.0
	var m := lanes.size()
	for i in n - 1:
		for j in m - 1:
			var a := i * m + j
			var b := a + m
			idx.append_array([a, b, a + 1, a + 1, b, b + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	add_child(mi)
	if not village:
		_build_road_end(prev, w, vw)


## Where the road stops short of the sea (no village): a low kerb across it and a row of
## white bollards, with the grass running on beyond.
func _build_road_end(at: Vector3, w: float, vw: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nxt := Vector3(_promenade_x(at.z - 4.0), at.y, at.z - 4.0)
	var fwd := (nxt - at).normalized()
	var b := Basis(Vector3(-fwd.z, 0.0, fwd.x), Vector3.UP, -fwd)
	var kerb := Color(0.6, 0.56, 0.52)
	# Deep enough to close off the end of the road down to the ground below it.
	var low := at.y
	for x: float in [-vw, 0.0, vw]:
		var g := at + b.x * x + fwd * 0.3
		low = minf(low, land_height(g.x, g.z))
	var top := at.y + 0.12
	var bottom := low - 0.6
	Placeholders.box(st, Transform3D(b, Vector3(at.x, (top + bottom) * 0.5, at.z) + fwd * 0.3), Vector3(vw * 2.0, top - bottom, 0.6), kerb)
	var n := 5
	for i in n:
		var x := lerpf(-w + 0.8, w - 0.8, float(i) / float(n - 1))
		var foot := at + b.x * x - fwd * 0.6
		Placeholders.box(st, Transform3D(b, foot + Vector3(0, 0.45, 0)), Vector3(0.28, 0.9, 0.28), Color(0.95, 0.95, 0.92))
		Placeholders.box(st, Transform3D(b, foot + Vector3(0, 0.72, 0)), Vector3(0.3, 0.12, 0.3), Color(0.85, 0.35, 0.3))
	st.index()
	var mi := MeshInstance3D.new()
	mi.name = "RoadEnd"
	mi.mesh = st.commit()
	mi.material_override = _toon
	add_child(mi)


## Where the seafront lamps stand (local to the town): on the sea side of the promenade,
## facing the road (which is on each lamp's +X side). Each stands on a stone plinth just
## above road level, so a lamp never sinks where the beach falls away below the road.
func lamp_spots() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	if not village:
		return out # just the stop's own lamps (square_lamp_spots)
	var w := course.half_width + 0.35 + Road.VERGE_WIDTH + 0.6
	var y := promenade_height()
	var z := -30.0
	while z > -1380.0:
		var p := Vector3(_promenade_x(z), y, z)
		var nxt := Vector3(_promenade_x(z - 4.0), y, z - 4.0)
		var fwd := (nxt - p).normalized()
		var r := Vector3(-fwd.z, 0.0, fwd.x)
		var foot := p + r * w
		foot.y = y + LAMP_PLINTH_TOP
		var x := -r
		out.append(Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), foot))
		z -= 30.0
	return out


## How far the seafront lamps' plinths rise above the road.
const LAMP_PLINTH_TOP := 0.15


func _build_lamp_plinths(material: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for xf in lamp_spots():
		var foot := xf.origin
		var bottom := minf(land_height(foot.x, foot.z), promenade_height()) - 0.6
		var h := foot.y - bottom
		Placeholders.box(st, Transform3D(xf.basis, Vector3(foot.x, bottom + h * 0.5, foot.z)), Vector3(0.7, h, 0.7), Color(0.66, 0.62, 0.57))
	st.index()
	var mi := MeshInstance3D.new()
	mi.name = "LampPlinths"
	mi.mesh = st.commit()
	mi.material_override = material
	add_child(mi)


## The end square: an open, paved space on the land side of the seafront where the ride
## comes to a stop, so the camera has the whole view (the bay, the village, the mountains you
## came down) as it circles you. Its middle is `SQUARE_Z` along the seafront. Nothing tall
## stands on the sea side; benches face the sea; the landmark frames the back of it.
const SQUARE_Z := -205.0
## Half its length along the road, and how deep it runs inland from the road's edge.
const SQUARE_HALF := 36.0
const SQUARE_DEPTH := 34.0
## Metres between the seafront road's edge and the village's buildings (front gardens).
@export var setback := 12.0


## The square's frame (local): origin on the middle of the road at its centre, +X towards
## the sea, -Z along the road (the way you ride).
func square_frame() -> Transform3D:
	var p := Vector3(_promenade_x(SQUARE_Z), promenade_height(), SQUARE_Z)
	var nxt := Vector3(_promenade_x(SQUARE_Z - 4.0), p.y, SQUARE_Z - 4.0)
	var fwd := (nxt - p).normalized()
	var r := Vector3(-fwd.z, 0.0, fwd.x)
	return Transform3D(Basis(r, Vector3.UP, -fwd), p)


## Where the ride comes to a stop, in world space with the town in its true place.
func stop_point() -> Vector3:
	return true_origin + square_frame().origin


func _road_edge() -> float:
	return course.half_width + 0.35 + Road.VERGE_WIDTH


func _collect_road() -> void:
	_road_pts.clear()
	var s := maxf(course.length - 160.0, 0.0)
	while s < course.length:
		var p := course.position(s) - true_origin
		_road_pts.append(Vector2(p.x, p.z))
		s += 3.0
	var z := 0.0
	while z > -1400.0:
		_road_pts.append(Vector2(_promenade_x(z), z))
		z -= 3.0


## Metres from a local point to the middle of the road through town.
func _road_distance(x: float, z: float) -> float:
	var best := 1e9
	for p in _road_pts:
		if absf(p.y - z) < 80.0:
			best = minf(best, Vector2(x, z).distance_to(p))
	return best


## True when a building of this footprint radius at a local point would crowd the road, the
## square or the landmark.
func _crowds(x: float, z: float, radius: float) -> bool:
	if _road_distance(x, z) < _road_edge() + setback + radius:
		return true
	var f := square_frame()
	var l := f.affine_inverse() * Vector3(x, f.origin.y, z)
	if absf(l.z) < _sq_half + 14.0 + radius and -l.x < _road_edge() + _sq_depth + 8.0 + radius:
		return true
	return Vector2(x - _landmark.x, z - _landmark.z).length() < 9.0 + radius


func _build_square(material: Material) -> void:
	var f := square_frame()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := _road_edge()
	var y := promenade_height()
	var pave := Color(0.74, 0.68, 0.6)
	var kerb := Color(0.6, 0.56, 0.52)
	# The paving: a slab level with the road, deep enough to meet the ground below.
	var mid := -(edge + _sq_depth * 0.5)
	Placeholders.box(st, f * Transform3D(Basis(), Vector3(mid, -1.0, 0.0)), Vector3(_sq_depth, 2.0 - 0.02, _sq_half * 2.0), pave)
	# A low kerb round the three land sides, and a few darker bands across the paving.
	var back := -(edge + _sq_depth)
	Placeholders.box(st, f * Transform3D(Basis(), Vector3(back, -0.8, 0.0)), Vector3(0.6, 2.0, _sq_half * 2.0 + 0.6), kerb)
	for side: float in [-1.0, 1.0]:
		Placeholders.box(st, f * Transform3D(Basis(), Vector3(mid, -0.8, side * _sq_half)), Vector3(_sq_depth, 2.0, 0.6), kerb)
	for k in range(-2, 3):
		if absf(k * 14.0) < _sq_half - 2.0:
			Placeholders.box(st, f * Transform3D(Basis(), Vector3(mid, -0.99, float(k) * 14.0)), Vector3(_sq_depth - 0.4, 2.0, 1.2), kerb.lightened(0.15))
	# Benches: a row on the square facing the sea, and a few on the sea side of the road.
	var gap := 13.0 if village else 6.5
	for k in range(-2, 3):
		if k == 0 or absf(k * gap) > _sq_half - 3.0:
			continue # leave the middle open, where you stop
		Placeholders.bench(st, f * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-(edge + 6.0 if village else edge + 4.5), 0.0, float(k) * gap)))
	var sea_benches: Array = [-15.0, 7.0, 29.0] if village else [-4.0, 6.0]
	for bz: float in sea_benches:
		var at := f * Vector3(edge + 2.4, 0.0, bz)
		var g := minf(land_height(at.x, at.z), y)
		Placeholders.bench(st, Transform3D(f.basis * Basis(Vector3.UP, PI * 0.5), Vector3(at.x, g, at.z)))
	# A few planters with small trees at the back corners, low enough to see over.
	for side: float in [-1.0, 1.0]:
		var c := f * Vector3(back + 3.0, 0.0, side * (_sq_half - 4.0))
		Placeholders.box(st, Transform3D(f.basis, c + Vector3(0, 0.35, 0)), Vector3(2.4, 0.7, 2.4), kerb)
		Placeholders.blob(st, c + Vector3(0, 1.4, 0), Vector3(1.3, 1.1, 1.3), 4, 8, Color(0.45, 0.7, 0.35), Color(0.3, 0.5, 0.25))
	st.index()
	var mi := MeshInstance3D.new()
	mi.name = "EndSquare"
	mi.mesh = st.commit()
	mi.material_override = material
	add_child(mi)


## Extra lamps round the square (local; the light's arm points along +X).
func square_lamp_spots() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var f := square_frame()
	var back := -(_road_edge() + _sq_depth - 1.2)
	var xs: Array = [-(_road_edge() + 1.0), back] if village else [back]
	for z: float in [-_sq_half + 1.5, _sq_half - 1.5]:
		for x: float in xs:
			var foot := f * Vector3(x, 0.0, z)
			var towards := (f.origin - foot)
			towards.y = 0.0
			towards = towards.normalized()
			out.append(Transform3D(Basis(towards, Vector3.UP, towards.cross(Vector3.UP)), foot))
	return out


## The ending landmark (PropSet `ending_landmark`, or a clock tower): at the back corner of
## the square, facing the sea. It frames the view as the camera circles you rather than
## blocking it.
func _place_landmark(material: Material, props: PropSet) -> void:
	var f := square_frame()
	var along := -(_sq_half - 10.0) if village else -(_sq_half + 2.0)
	var spot := f * Vector3(-(_road_edge() + _sq_depth + 7.0), 0.0, along)
	spot.y = minf(land_height(spot.x, spot.z), promenade_height()) - 0.3
	_landmark = spot
	var xf := Transform3D(f.basis * Basis(Vector3.UP, PI * 0.5), spot)
	if props != null and props.ending_landmark != null:
		var n := props.ending_landmark.instantiate()
		if n is Node3D:
			n.name = "EndingLandmark"
			(n as Node3D).transform = xf
			add_child(n)
			_collect_hands(n)
			return
		n.free()
	# The tower faces the sea (+Z) and turns its +X side onward along the road, so you ride
	# in towards its -X face: that one and the inland face (-Z) are the ride's stopwatch.
	var tower := Node3D.new()
	tower.name = "ClockTower"
	tower.transform = xf
	add_child(tower)
	var body := MeshInstance3D.new()
	body.name = "Tower"
	body.mesh = Placeholders.clock_tower(false, [2, 3])
	body.material_override = material
	tower.add_child(body)
	var ink := Color(0.12, 0.12, 0.14)
	var kinds := {
		"HourHand": [Placeholders.clock_hand(0.72, 0.13, ink), 0.12],
		"MinuteHand": [Placeholders.clock_hand(1.0, 0.09, ink), 0.15],
		"RideMinuteHand": [Placeholders.clock_hand(0.72, 0.13, ink), 0.12],
		"RideSecondHand": [Placeholders.clock_hand(1.08, 0.05, Color(0.8, 0.2, 0.18)), 0.15],
	}
	var faces := Placeholders.clock_faces()
	for k in 4:
		var names: Array = ["HourHand", "MinuteHand"] if k < 2 else ["RideMinuteHand", "RideSecondHand"]
		for nm: String in names:
			var hand := MeshInstance3D.new()
			hand.name = "%s%d" % [nm, k]
			hand.mesh = kinds[nm][0]
			hand.material_override = material
			hand.transform = faces[k] * Transform3D(Basis(), Vector3(0, 0, kinds[nm][1]))
			tower.add_child(hand)
	_collect_hands(tower)


func _collect_hands(root: Node) -> void:
	_hands.clear()
	for nm: String in ["HourHand", "MinuteHand", "RideMinuteHand", "RideSecondHand"]:
		var list := []
		for n in root.find_children(nm + "*", "Node3D", true, false):
			list.append([n, (n as Node3D).transform])
		_hands[nm] = list


## Sets the clock's hands: the time of day in `hours` (14.5 = half past two), and the ride's
## own time in `ride_seconds` on the stopwatch faces.
func set_clock(hours: float, ride_seconds: float) -> void:
	var turns := {
		"HourHand": fposmod(hours, 12.0) / 12.0,
		"MinuteHand": fposmod(hours, 1.0),
		"RideMinuteHand": fposmod(ride_seconds / 3600.0, 1.0),
		"RideSecondHand": fposmod(ride_seconds / 60.0, 1.0),
	}
	for nm: String in _hands:
		var t: float = turns[nm]
		for pair: Array in _hands[nm]:
			var n := pair[0] as Node3D
			if is_instance_valid(n):
				n.transform = (pair[1] as Transform3D) * Transform3D(Basis(Vector3.BACK, -t * TAU), Vector3.ZERO)


## The boat (PropSet `ending_boat`, or res://game/ending_boat.tscn): out on the water in
## front of the square, a little to one side, at sea level. The scene does its own bobbing.
func _place_boat(props: PropSet) -> void:
	var scene: PackedScene = props.ending_boat if props != null and props.ending_boat != null else null
	if scene == null:
		scene = load("res://game/ending_boat.tscn") as PackedScene
	if scene == null:
		return
	var n := scene.instantiate()
	if not n is Node3D:
		n.free()
		return
	var f := square_frame()
	var at := f * Vector3(_road_edge() + 52.0, 0.0, 14.0)
	n.name = "EndingBoat"
	(n as Node3D).transform = Transform3D(f.basis * Basis(Vector3.UP, 0.4), Vector3(at.x, 0.0, at.z))
	add_child(n)


## Surface height of the seafront road: level with the end of the main road.
func promenade_height() -> float:
	return course.points[course.last_index()].y + 0.04


## The road to coast along after the ride, in world space with the town in its true place:
## the last `lead` metres of the main road, then the seafront through the village.
func coast_points(lead: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var s := course.length - lead
	while s < course.length - 0.5:
		pts.append(course.position(s))
		s += 2.0
	var y := course.points[course.last_index()].y
	var z := 0.0
	while z > maxf(_road_end + 10.0, -1350.0):
		pts.append(true_origin + Vector3(_promenade_x(z), y, z))
		z -= 2.0
	return pts


## Metres inland from the town's shore at a world position (negative out at sea), or a
## large number when the point is nowhere near the town.
func inland_distance(world: Vector3) -> float:
	var l := world - position
	if l.z > 80.0 or l.z < -1900.0 or l.x < -1700.0:
		return 99999.0
	return shore(l.z) - l.x


func _build_buildings(material: Material, props: PropSet) -> void:
	var custom: Array[Mesh] = []
	var scenes: Array[PackedScene] = []
	if props != null:
		for m in props.town_houses:
			if m != null:
				custom.append(m)
		for sc in props.town_house_scenes:
			if sc != null:
				scenes.append(sc)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	var z := -40.0
	while z > -1350.0:
		var q := 40.0
		while q < 400.0:
			var zz := z + _rng.randf_range(-6.0, 6.0)
			var x := shore(zz) - q - _rng.randf_range(-5.0, 5.0)
			if _rng.randf() < 0.18 + q / 900.0:
				q += _rng.randf_range(14.0, 26.0)
				continue
			# Pick what goes here first, so its whole footprint can be kept clear of the road.
			var wall: Color = Placeholders.WALLS[_rng.randi() % Placeholders.WALLS.size()]
			var pick := -1
			var size := Vector3(_rng.randf_range(7.0, 11.0), _rng.randf_range(4.0, 7.5), _rng.randf_range(6.0, 9.0))
			var tall := false
			if not custom.is_empty() or not scenes.is_empty():
				pick = _rng.randi() % (custom.size() + scenes.size())
				size = Vector3(20.0, 10.0, 14.0) # unknown: assume a big one
			elif q < 110.0 and _rng.randf() < 0.45:
				tall = true
				size = Vector3(_rng.randf_range(14.0, 26.0), _rng.randf_range(9.0, 19.0), _rng.randf_range(10.0, 14.0))
			var radius := Vector2(size.x, size.z).length() * 0.5
			if _crowds(x, zz, radius):
				q += 12.0
				continue
			var y := land_height(x, zz)
			# Face the sea (towards +x, turned with the shoreline).
			var tangent := Vector3(shore(zz - 5.0) - shore(zz + 5.0), 0.0, -10.0).normalized()
			var yaw := atan2(-tangent.z, tangent.x) + PI * 0.5 + _rng.randf_range(-0.2, 0.2)
			var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(x, y - 0.4, zz))
			if pick >= 0:
				if pick < custom.size():
					var house := MeshInstance3D.new()
					house.mesh = custom[pick]
					house.transform = xf
					add_child(house)
				else:
					var inst := scenes[pick - custom.size()].instantiate()
					if inst is Node3D:
						(inst as Node3D).transform = xf
						add_child(inst)
					else:
						inst.free()
			elif tall:
				Placeholders.block(st, xf, size, wall, Color(0.85, 0.85, 0.82))
			else:
				var roof: Color = Placeholders.ROOFS[_rng.randi() % Placeholders.ROOFS.size()]
				Placeholders.house(st, xf, size, _rng.randf_range(2.0, 3.2), wall, roof, true)
			count += 1
			q += _rng.randf_range(16.0, 28.0)
		z -= _rng.randf_range(18.0, 26.0)
	# Pier and boats.
	var pz := -380.0
	var px := shore(pz)
	Placeholders.box(st, Transform3D(Basis(), Vector3(px + 70.0, 1.6, pz)), Vector3(150.0, 1.0, 6.0), Color(0.8, 0.72, 0.6))
	for i in 7:
		var bz := pz + _rng.randf_range(-260.0, 260.0)
		var bx := shore(bz) + _rng.randf_range(40.0, 320.0)
		var hull := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(bx, 0.5, bz))
		Placeholders.box(st, hull, Vector3(3.0, 1.4, 9.0), Color(0.97, 0.97, 0.95))
		Placeholders.box(st, hull * Transform3D(Basis(), Vector3(0, 1.4, 0.8)), Vector3(2.0, 1.2, 3.0), Color(0.3, 0.5, 0.75))
	st.index()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material
	add_child(mi)
	var lz := -1250.0
	var light := MeshInstance3D.new()
	light.mesh = Placeholders.lighthouse()
	light.material_override = material
	light.position = Vector3(shore(lz) - 6.0, land_height(shore(lz) - 6.0, lz) - 0.3, lz)
	add_child(light)
	print("[Town] buildings: ", count)


func _build_trees(material: Material) -> void:
	var meshes := [Placeholders.broadleaf(course.run_seed + 101), Placeholders.conifer()]
	for k in 2:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true
		mm.mesh = meshes[k]
		var items := []
		for i in 2600:
			var z := _rng.randf_range(-1850.0, -60.0)
			var q := _rng.randf_range(380.0, 1500.0)
			var x := shore(z) - q
			if x < -1650.0:
				continue
			if (k == 1) != (q > 800.0):
				continue
			var s := _rng.randf_range(9.0, 16.0)
			items.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, land_height(x, z) - 0.5, z)))
		mm.instance_count = items.size()
		for i in items.size():
			mm.set_instance_transform(i, items[i])
			mm.set_instance_custom_data(i, Color(_rng.randf(), 0, 0, 0))
			mm.set_instance_color(i, Color.WHITE)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = material
		add_child(mmi)
