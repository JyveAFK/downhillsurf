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

signal moved(from_extra: float, to_extra: float)

## Distance (along the course direction) the town is held at, at least.
@export var hold_distance := 3700.0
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
var axis := Vector3(0, 0, -1)
var true_origin := Vector3.ZERO
var extra := 0.0 ## How far the town is pushed out beyond its true place.
var target_extra := 0.0
var hidden := false
var locked := false
var moves := 0
var hidden_seconds := 0.0

var _hidden_for := 0.0
var _check_timer := 0.0
var _last_axis_dist := 0.0
var _probe_points: Array[Vector3] = [] # local points that must all be hidden
var _landmark := Vector3(0, 0, 1e6) # local spot of the ending landmark
var _road_pts := PackedVector2Array() # local (x, z) of the road's centre line through town
var _rng := RandomNumberGenerator.new()


func build(p_course: Course, p_field: WorldField, terrain_mat: Material, toon_mat: Material, foliage_mat: Material, road_mat: Material, props: PropSet) -> void:
	course = p_course
	field = p_field
	_rng.seed = hash(course.run_seed * 7777 + 3)
	var end := course.points[course.last_index()]
	true_origin = Vector3(end.x, 0.0, end.z)
	_build_land(terrain_mat)
	_build_promenade(road_mat)
	_collect_road()
	_build_square(toon_mat)
	_build_lamp_plinths(toon_mat)
	_place_landmark(toon_mat, props)
	_place_boat(props)
	_build_buildings(toon_mat, props)
	_build_trees(foliage_mat)
	reset()


func reset() -> void:
	extra = 0.0
	moves = 0
	locked = false
	hidden_seconds = 0.0
	_hidden_for = 0.0
	_last_axis_dist = -1.0
	_update_target(0.0, course.position(0.0))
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
	if target_extra <= 0.0 and extra <= 0.0:
		extra = 0.0
		locked = true
	position = true_origin + axis * extra


func _update_target(rider_s: float, rider_pos: Vector3) -> void:
	var p := rider_s / course.length
	var axis_dist := (true_origin - rider_pos).dot(axis)
	var release := smoothstep(release_start, release_end, p)
	var held := lerpf(maxf(hold_distance, axis_dist), axis_dist, release)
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
	while z > -1400.0:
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


## Where the seafront lamps stand (local to the town): on the sea side of the promenade,
## facing the road (which is on each lamp's +X side). Each stands on a stone plinth just
## above road level, so a lamp never sinks where the beach falls away below the road.
func lamp_spots() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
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
	if absf(l.z) < SQUARE_HALF + 14.0 + radius and -l.x < _road_edge() + SQUARE_DEPTH + 8.0 + radius:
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
	var mid := -(edge + SQUARE_DEPTH * 0.5)
	Placeholders.box(st, f * Transform3D(Basis(), Vector3(mid, -1.0, 0.0)), Vector3(SQUARE_DEPTH, 2.0 - 0.02, SQUARE_HALF * 2.0), pave)
	# A low kerb round the three land sides, and a few darker bands across the paving.
	var back := -(edge + SQUARE_DEPTH)
	Placeholders.box(st, f * Transform3D(Basis(), Vector3(back, -0.8, 0.0)), Vector3(0.6, 2.0, SQUARE_HALF * 2.0 + 0.6), kerb)
	for side: float in [-1.0, 1.0]:
		Placeholders.box(st, f * Transform3D(Basis(), Vector3(mid, -0.8, side * SQUARE_HALF)), Vector3(SQUARE_DEPTH, 2.0, 0.6), kerb)
	for k in range(-2, 3):
		Placeholders.box(st, f * Transform3D(Basis(), Vector3(mid, -0.99, float(k) * 14.0)), Vector3(SQUARE_DEPTH - 0.4, 2.0, 1.2), kerb.lightened(0.15))
	# Benches: a row on the square facing the sea, and a few on the sea side of the road.
	for k in range(-2, 3):
		if k == 0:
			continue # leave the middle open, where you stop
		Placeholders.bench(st, f * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-(edge + 6.0), 0.0, float(k) * 13.0)))
	for k in range(-1, 2):
		var at := f * Vector3(edge + 2.4, 0.0, float(k) * 22.0 + 7.0)
		var g := minf(land_height(at.x, at.z), y)
		Placeholders.bench(st, Transform3D(f.basis * Basis(Vector3.UP, PI * 0.5), Vector3(at.x, g, at.z)))
	# A few planters with small trees at the back corners, low enough to see over.
	for side: float in [-1.0, 1.0]:
		var c := f * Vector3(back + 3.0, 0.0, side * (SQUARE_HALF - 4.0))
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
	var back := -(_road_edge() + SQUARE_DEPTH - 1.2)
	for z: float in [-SQUARE_HALF + 1.5, SQUARE_HALF - 1.5]:
		for x: float in [-(_road_edge() + 1.0), back]:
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
	var spot := f * Vector3(-(_road_edge() + SQUARE_DEPTH + 7.0), 0.0, -(SQUARE_HALF - 10.0))
	spot.y = minf(land_height(spot.x, spot.z), promenade_height()) - 0.3
	_landmark = spot
	var xf := Transform3D(f.basis * Basis(Vector3.UP, PI * 0.5), spot)
	if props != null and props.ending_landmark != null:
		var n := props.ending_landmark.instantiate()
		if n is Node3D:
			n.name = "EndingLandmark"
			(n as Node3D).transform = xf
			add_child(n)
			return
		n.free()
	var mi := MeshInstance3D.new()
	mi.name = "ClockTower"
	mi.mesh = Placeholders.clock_tower()
	mi.material_override = material
	mi.transform = xf
	add_child(mi)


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
	while z > -1350.0:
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
