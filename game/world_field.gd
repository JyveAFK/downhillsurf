class_name WorldField
extends RefCounted
## A 4 m height grid over the land around the road, with the road carved in.
##
## For every grid point it also keeps where the nearest bit of road is (distance, signed
## side, and how far along the run), which the props and the town trick use.
##
## Carving: inside the road and its shoulders the ground is flat at road height. Further
## out it blends back to the natural land over a width that grows with the height
## difference, so the road runs through cuttings (walls of earth and rock on the uphill side)
## and along embankments and edges (drops on the downhill side).
##
## Tunnels: over a tunnel the ground is raised into a hill and not carved; the mesh leaves a
## slot under it for the tunnel tube.

const RES := 4.0
const CHUNK := 256.0
const ROAD_REACH := 90.0 ## Road info is kept up to this far from the road.
const FAR := 1.0e9
const SHOULDER := 2.2
## Metres the solid portal block reaches in behind each portal face (see Road).
const PORTAL_BLOCK := 7.0

var course: Course
var land: Land
var origin := Vector2.ZERO ## World x, z of grid point (0, 0).
var nx := 0
var nz := 0
var height := PackedFloat32Array()
var natural := PackedFloat32Array()
var road_d := PackedFloat32Array() ## Distance to the road centre line (FAR when far away).
var road_s := PackedFloat32Array() ## Run distance of the nearest road point.
var road_lat := PackedFloat32Array() ## Signed side distance, + on the rider's right.

var _bands: Array = []
var _mutex := Mutex.new()
var _band_rows := 16
var _samples := PackedVector3Array()
var _sample_s := PackedFloat32Array()
var _sample_r := PackedVector3Array()


func _init(p_course: Course, p_land: Land, margin: float) -> void:
	course = p_course
	land = p_land
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in course.points:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.z))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.z))
	lo -= Vector2(margin, margin)
	hi += Vector2(margin, margin)
	lo = (lo / CHUNK).floor() * CHUNK
	hi = (hi / CHUNK).ceil() * CHUNK
	origin = lo
	nx = int((hi.x - lo.x) / RES) + 1
	nz = int((hi.y - lo.y) / RES) + 1


func size() -> Vector2:
	return Vector2(float(nx - 1), float(nz - 1)) * RES


func chunks_x() -> int:
	return int(size().x / CHUNK)


func chunks_z() -> int:
	return int(size().y / CHUNK)


func build(tree: SceneTree, progress: Callable) -> void:
	var stride := 2.0
	var count := int(course.length / stride)
	_samples.resize(count)
	_sample_s.resize(count)
	_sample_r.resize(count)
	for i in count:
		var s := float(i) * stride
		_samples[i] = course.position(s)
		_sample_s[i] = s
		_sample_r[i] = course.right(s)
	var bands := int(ceil(float(nz) / float(_band_rows)))
	_bands.resize(bands)
	await Parallel.run(tree, bands, _build_band, "Shaping the land", progress)
	height.resize(0)
	for b in _bands:
		height.append_array(b[0])
		natural.append_array(b[1])
		road_d.append_array(b[2])
		road_s.append_array(b[3])
		road_lat.append_array(b[4])
	_bands.clear()


func _build_band(band: int) -> void:
	var my_land := land.thread_copy()
	var my_course := my_land.course
	var r0 := band * _band_rows
	var r1 := mini(r0 + _band_rows, nz)
	var rows := r1 - r0
	var n := rows * nx
	var h := PackedFloat32Array()
	var nat := PackedFloat32Array()
	var rd := PackedFloat32Array()
	var rs := PackedFloat32Array()
	var rl := PackedFloat32Array()
	h.resize(n)
	nat.resize(n)
	rd.resize(n)
	rs.resize(n)
	rl.resize(n)
	var best := PackedFloat32Array()
	best.resize(n)
	best.fill(ROAD_REACH * ROAD_REACH)
	rd.fill(FAR)
	# 1. Nearest road point for each grid point (stamp a disc around every road sample).
	var z_lo := origin.y + float(r0) * RES - ROAD_REACH
	var z_hi := origin.y + float(r1 - 1) * RES + ROAD_REACH
	var reach_cells := int(ceil(ROAD_REACH / RES))
	for i in _samples.size():
		var p := _samples[i]
		if p.z < z_lo or p.z > z_hi:
			continue
		var cx := int(round((p.x - origin.x) / RES))
		var cz := int(round((p.z - origin.y) / RES))
		var rx := _sample_r[i].x
		var rz := _sample_r[i].z
		for jz in range(maxi(cz - reach_cells, r0), mini(cz + reach_cells + 1, r1)):
			var dz := origin.y + float(jz) * RES - p.z
			var row := (jz - r0) * nx
			for jx in range(maxi(cx - reach_cells, 0), mini(cx + reach_cells + 1, nx)):
				var dx := origin.x + float(jx) * RES - p.x
				var d2 := dx * dx + dz * dz
				var k := row + jx
				if d2 < best[k]:
					best[k] = d2
					rs[k] = _sample_s[i]
					rl[k] = dx * rx + dz * rz
	# 2. Heights, carved.
	var hw := my_course.half_width
	var portal_top := Road.PORTAL_TOP * Road.scale_for(hw)
	# Half the width of the portal block (see Road), less a little.
	var portal_wide := hw + maxf(7.0 * Road.scale_for(hw), 6.5) - 0.5
	if my_course.portal_top > 0.0:
		# A gateway of the player's own: its block is the size of the model.
		portal_top = my_course.portal_top
		portal_wide = my_course.portal_half_wide - 1.8
	for jz in rows:
		var z := origin.y + float(r0 + jz) * RES
		var land_row := my_land.row(z)
		for jx in nx:
			var k := jz * nx + jx
			var x := origin.x + float(jx) * RES
			var nh := my_land.height_in_row(x, land_row)
			nat[k] = nh
			if best[k] >= ROAD_REACH * ROAD_REACH - 0.01:
				h[k] = nh
				continue
			var d := sqrt(best[k])
			# Use the side distance near the road (exact across it, the stamp is 2 m apart along it).
			if absf(rl[k]) > d - 1.2:
				d = absf(rl[k])
			rd[k] = d
			var s := rs[k]
			var hr := my_course.position(s).y
			var tun := my_course.tunnel_ramp(s, 45.0)
			var inside := my_course.portal_depth(s)
			if tun > 0.0:
				var hill := hr + 22.0 - maxf(0.0, d - 18.0) * 0.55
				# Just behind each portal keep the hill below the top of the portal block, so
				# it is hidden under it, then let it rise.
				if inside > -2.0:
					hill = minf(hill, hr + portal_top - 0.6 + maxf(inside - PORTAL_BLOCK, 0.0) * 1.6)
				nh = lerpf(nh, maxf(nh, hill), smoothstep(0.0, 1.0, tun))
			if inside > -2.0:
				# The natural hill too: where a cliff stands far above the portal, the ground just
				# behind the face would otherwise rise straight up from the opened ground in front
				# (Terrain opens it round the face), leaving a slot above the block to see under
				# the landscape through. Keep it under the block, rising behind and beside it.
				var cap := hr + portal_top - 0.6 + maxf(inside - PORTAL_BLOCK, 0.0) * 1.6 + maxf(d - portal_wide, 0.0) * 1.2
				nh = minf(nh, cap)
			var w0 := hw + SHOULDER
			var diff := nh - hr
			var blend := 5.0 + absf(diff) * (0.75 if diff > 0.0 else 1.25)
			blend = minf(blend, ROAD_REACH - w0 - 2.0)
			var t := smoothstep(w0, w0 + blend, d)
			if inside > 0.8:
				t = 1.0 # behind the portal face: the hill, not a cutting
			h[k] = lerpf(hr - 0.3, nh, t)
	_mutex.lock()
	_bands[band] = [h, nat, rd, rs, rl]
	_mutex.unlock()


# --- Queries ---------------------------------------------------------------------------

func contains(x: float, z: float) -> bool:
	var fx := (x - origin.x) / RES
	var fz := (z - origin.y) / RES
	return fx >= 0.0 and fz >= 0.0 and fx <= float(nx - 1) and fz <= float(nz - 1)


func height_at(x: float, z: float) -> float:
	if not contains(x, z):
		return land.height(x, z)
	return _bilinear(height, x, z)


func natural_at(x: float, z: float) -> float:
	if not contains(x, z):
		return land.height(x, z)
	return _bilinear(natural, x, z)


## Ground normal from the grid.
func normal_at(x: float, z: float) -> Vector3:
	var e := RES
	var dx := height_at(x + e, z) - height_at(x - e, z)
	var dz := height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-dx, 2.0 * e, -dz).normalized()


func road_distance(x: float, z: float) -> float:
	var k := _nearest(x, z)
	return FAR if k < 0 else road_d[k]


func road_run(x: float, z: float) -> float:
	var k := _nearest(x, z)
	return -1.0 if k < 0 else road_s[k]


func index(jx: int, jz: int) -> int:
	return jz * nx + jx


func _nearest(x: float, z: float) -> int:
	var jx := int(round((x - origin.x) / RES))
	var jz := int(round((z - origin.y) / RES))
	if jx < 0 or jz < 0 or jx >= nx or jz >= nz:
		return -1
	return jz * nx + jx


func _bilinear(a: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf((x - origin.x) / RES, 0.0, float(nx - 1) - 0.001)
	var fz := clampf((z - origin.y) / RES, 0.0, float(nz - 1) - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var k := iz * nx + ix
	var top := lerpf(a[k], a[k + 1], tx)
	var bottom := lerpf(a[k + nx], a[k + nx + 1], tx)
	return lerpf(top, bottom, tz)
