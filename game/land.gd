class_name Land
extends RefCounted
## The natural shape of the land, before the road is carved in. Safe to call from worker
## threads once made.
##
## Built from NoiseTerrain's height recipe (NoiseTerrainSettings: biome, detail and ridged
## noise) for the hills, laid on a slope that follows the road down to the sea:
##
##   height = slope at this z (the road's own height there)
##          + NoiseTerrain hills (gentler near the road, wilder far out)
##          + a side tilt that changes along the run: the road runs along a hillside, with
##            a wall on one side and the land falling away to the lowland on the other
##          + big ridges far to the sides framing the view
##   and it sinks into the sea past the end of the road.
##
## The trees and houses are placed on this ground standing upright, so nothing is tilted.

var course: Course
var settings: NoiseTerrainSettings
var sea_level := 0.0
## Height that the far side ridges rise to.
var ridge_height := 320.0
## A big mountain beside the start of the road: its summit height (0 = none). It is a long
## massif to one side, so you start high on its shoulder and it towers over the first part
## of the ride.
var peak_height := 0.0
var _peak := Vector2.ZERO
var _peak_side := 1.0

var _tilt := FastNoiseLite.new()
var _coast := FastNoiseLite.new()
var _forest := FastNoiseLite.new()
var _end_z := 0.0
var _start_z := 0.0
var _start_h := 0.0
var _end_h := 0.0
var _end_x := 0.0


func _init(p_course: Course = null) -> void:
	if p_course == null:
		return # An empty one for thread_copy() to fill in.
	course = p_course
	settings = NoiseTerrainSettings.new()
	settings.seed = course.run_seed
	# Hills only: the base height and lakes are switched off (the slope comes from the road).
	settings.height_curve = NoiseTerrainSettings._curve([[0.0, 0.0], [1.0, 0.0]], -1.0, 1.0)
	settings.roughness_curve = NoiseTerrainSettings._curve([[0.0, 0.35], [0.5, 0.6], [1.0, 1.0]], 0.0, 1.0)
	settings.lake_curve = NoiseTerrainSettings._curve([[0.0, 0.0], [1.0, 0.0]], 0.0, 1.0)
	settings.biome_scale = 5200.0
	settings.detail_scale = 1050.0
	settings.detail_height = 140.0
	settings.detail_octaves = 5
	settings.ridge_amount = 0.55
	settings.dune_height = 0.0
	settings.lake_max_altitude = -100000.0
	settings.prepare() # No overrides, so this finishes at once.
	_tilt.seed = course.run_seed * 13 + 5
	_tilt.frequency = 1.0 / 1100.0
	_tilt.fractal_octaves = 2
	_coast.seed = course.run_seed * 17 + 3
	_coast.frequency = 1.0 / 900.0
	_forest.seed = course.run_seed * 19 + 11
	_forest.frequency = 1.0 / 260.0
	_forest.fractal_octaves = 3
	_end_z = course.end_z()
	_start_z = course.start_z()
	_start_h = course.height_at_z(_start_z)
	_end_h = course.height_at_z(_end_z)
	_end_x = course.x_at_z(_end_z)


## A copy for one job on a worker thread, with its own Course and noises, so the threads don't
## slow each other down (see Parallel.copy_variables). Cheap next to the job itself.
func thread_copy() -> Land:
	var copy := Land.new()
	Parallel.copy_variables(self, copy)
	copy.settings = settings.thread_copy()
	copy.course = Course.new()
	Parallel.copy_variables(course, copy.course)
	return copy


## Place the mountain (call after setting peak_height).
func place_peak() -> void:
	if peak_height <= 0.0:
		return
	# On the side where the land already rises at the start.
	_peak_side = 1.0 if _tilt.get_noise_1d(_start_z) >= 0.0 else -1.0
	_peak = Vector2(course.x_at_z(_start_z) + _peak_side * 1500.0, _start_z - 400.0)


## The mountain's own height here (its slopes reach about 3 km out), and how much of it
## there is at this z (it fades out along the run).
func _peak_at(x: float, z: float) -> Vector2:
	var dx := x - _peak.x
	var dz := (z - _peak.y) * 0.7 # a little stretched along the course
	var d := sqrt(dx * dx + dz * dz)
	var m := peak_height * (1.0 - 0.85 * smoothstep(0.0, 2600.0, d)) - 0.15 * peak_height * smoothstep(1800.0, 3200.0, d)
	# Only over the first part of the ride: gone well before the coast.
	return Vector2(m, 1.0 - smoothstep(lerpf(_start_z, _end_z, 0.3), lerpf(_start_z, _end_z, 0.6), z))


## Things that only depend on z, worked out once per row of the height grid.
func row(z: float) -> PackedFloat32Array:
	var slope: float
	if z > _start_z:
		slope = _start_h + (z - _start_z) * 0.3
	elif z < _end_z:
		slope = _end_h
	else:
		slope = course.height_at_z(z)
	var through := 1.0 - smoothstep(_end_z + 700.0, _end_z + 150.0, z) * 0.75 # calmer near the end
	var stack := course.stack_at_z(z)
	var tilt := clampf(_tilt.get_noise_1d(z) * 1.6, -1.0, 1.0) * 0.42 * through * (1.0 - stack)
	var vx := course.valley_x_at_z(z)
	# Across a stack of switchbacks the road's x jumps about from one z to the next, so measure
	# from the valley's line there instead: the stack sits on one smooth, steep face.
	var road_x := lerpf(course.x_at_z(z), vx, stack)
	return PackedFloat32Array([slope, road_x, through, tilt, z, vx, stack])


func height(x: float, z: float) -> float:
	return height_in_row(x, row(z))


func height_in_row(x: float, r: PackedFloat32Array) -> float:
	var z := r[4]
	var lat := x - r[1]
	var side := absf(lat)
	var hills := settings.height(x, z) - 28.0
	var amp := lerpf(0.28, 1.0, smoothstep(60.0, 800.0, side)) * r[2]
	amp *= lerpf(0.6, 1.0, smoothstep(400.0, 1400.0, absf(x - r[5])))
	amp *= 1.0 - 0.6 * r[6] * (1.0 - smoothstep(150.0, 500.0, side))
	var h := r[0] + hills * amp
	# Side tilt (a wall one side, a drop the other) and the valley's ridges are measured
	# from the valley's line, so the view straight down the valley to the sea stays open.
	var vlat := x - r[5]
	# On the low side the land falls away to open views over the lowland and the sea.
	h += r[3] * 650.0 * tanh(lat / 650.0)
	h += smoothstep(900.0, 2800.0, absf(vlat)) * ridge_height * (0.6 + 0.4 * r[2])
	if peak_height > 0.0:
		# Blend up into the mountain (a soft maximum, so there is no crease), keeping it
		# well clear of the road itself.
		var pk := _peak_at(x, z)
		if pk.y > 0.0:
			var m := pk.x + hills * 0.6
			var k := 80.0
			var hh := clampf(0.5 + 0.5 * (m - h) / k, 0.0, 1.0)
			var hb := lerpf(h, m, hh) + k * hh * (1.0 - hh)
			# Near the road it can only rise as a slope from the road's edge, never a canyon.
			hb = minf(hb, maxf(h, r[0] + 0.6 * maxf(side - 30.0, 0.0)))
			h = lerpf(h, maxf(h, hb), pk.y)
	# The coast: the land sinks under the sea past the end of the road.
	# (Starts a little past the end of the road, so the road never ends on a causeway.)
	var beyond := _end_z - z - 110.0 + _coast.get_noise_1d(x) * 50.0
	if beyond > -80.0:
		h = lerpf(h, sea_level - 28.0, smoothstep(-80.0, 160.0, beyond))
	# Where the road ends the land takes the shape of the town's beach and bay (the same
	# shoreline as Town.shore), low enough for the seafront road to run on above it.
	var lz := z - _end_z
	if lz < 160.0:
		var q := (30.0 + 0.42 * lz + 70.0 * sin(lz / 230.0)) - (x - _end_x)
		var beach := lerpf(2.4, -14.0, smoothstep(0.0, 30.0, -q)) if q < 0.0 else 2.4 + 0.012 * maxf(q - 40.0, 0.0)
		h = lerpf(h, minf(h, beach), smoothstep(160.0, 40.0, lz))
	return h


## 0..1 how wooded the land is here.
func forest(x: float, z: float) -> float:
	return smoothstep(0.05, 0.4, _forest.get_noise_2d(x, z))
