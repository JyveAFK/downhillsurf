class_name Course
extends RefCounted
## The road: one fixed run made from a seed. The same seed always gives the same road.
##
## The centre line is sampled every metre. Heading 0 points down the course (towards -Z),
## positive heading turns right (towards +X). The heading never turns more than about 75
## degrees off the course direction, so the road always makes progress towards the coast
## (z only ever decreases), which lets the land be shaped by "height at this z".

const STEP := 1.0
const MAX_HEADING := 1.3

var seed: int = 1
## Length of the road in metres. About 3.6 km rides in about five minutes.
var length: float = 3600.0
## Half the asphalt width (two lanes).
var half_width: float = 3.6
var start_elevation: float = 330.0
var end_elevation: float = 3.2
## Metres of nearly flat, straight road at the end, rolling into town.
var final_approach: float = 380.0

var points := PackedVector3Array() ## Centre line, y = road surface height.
var headings := PackedFloat32Array()
var curvatures := PackedFloat32Array() ## 1/m, positive turning right.
var tunnels: Array[Vector2] = [] ## (start s, end s)
var rock_gates := PackedFloat32Array() ## s of narrow passes between big rocks.
var crests := PackedFloat32Array() ## s of humps that hide the view ahead.

# z -> road lookups for shaping the land (z is strictly decreasing along the road).
var _zs := PackedFloat32Array()
var _xs := PackedFloat32Array()
var _ys := PackedFloat32Array()
var _vx := PackedFloat32Array() # road x smoothed over about a kilometre: the valley's line


func generate(p_seed: int) -> void:
	seed = p_seed
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed * 7919 + 17)
	var n := int(length / STEP) + 1
	_plan_curvature(rng, n)
	_integrate(n)
	_plan_features(rng)
	_plan_elevation(rng, n)
	_zs.resize(n)
	_xs.resize(n)
	_ys.resize(n)
	for i in n:
		_zs[i] = points[i].z
		_xs[i] = points[i].x
		_ys[i] = points[i].y
	# Box-filter the road's x into a smooth valley line (running sums, window +-500 m).
	_vx.resize(n)
	var sums := PackedFloat64Array()
	sums.resize(n + 1)
	sums[0] = 0.0
	for i in n:
		sums[i + 1] = sums[i] + _xs[i]
	for i in n:
		var a := maxi(i - 500, 0)
		var b := mini(i + 500, n - 1)
		_vx[i] = (sums[b + 1] - sums[a]) / float(b - a + 1)


func _plan_curvature(rng: RandomNumberGenerator, n: int) -> void:
	curvatures.resize(n)
	curvatures.fill(0.0)
	var s := 0
	var theta := 0.0
	var x := 0.0
	var bend_end := n - int(final_approach) - 160
	s += 60 # a calm straight start
	while s < bend_end:
		var kind := rng.randf()
		if kind < 0.22:
			var run := rng.randi_range(25, 90)
			s += run
			x += sin(theta) * float(run)
			continue
		var angle := deg_to_rad(rng.randf_range(25.0, 115.0))
		var dir := 1.0 if rng.randf() < 0.5 else -1.0
		# Lean back towards the course direction and the middle of the land.
		var pull := theta + x * 0.0012
		if pull > 0.35:
			dir = -1.0
		elif pull < -0.35:
			dir = 1.0
		angle = minf(angle, MAX_HEADING - dir * theta)
		if angle < deg_to_rad(12.0):
			dir = -dir
			angle = minf(deg_to_rad(rng.randf_range(25.0, 80.0)), MAX_HEADING - dir * theta)
		var seg := rng.randf_range(60.0, 210.0)
		# Tightest radius about 32 m: peak curvature of a sine profile is angle * PI / (2 * seg).
		seg = maxf(seg, angle * PI * 0.5 * 32.0)
		var count := mini(int(seg), bend_end - s)
		if count < 20:
			break
		var peak := dir * angle * PI / (2.0 * float(count))
		for i in count:
			var k := peak * sin(PI * (float(i) + 0.5) / float(count))
			curvatures[s + i] = k
			theta += k
			x += sin(theta)
		s += count
		if kind > 0.8: # S-bend: straight into the opposite bend
			continue
		s += rng.randi_range(0, 35)
	# Swing back to the course direction for the final approach.
	var fix := maxi(int(absf(theta) * PI * 0.5 * 45.0), 120)
	var start := mini(s, n - int(final_approach) - fix)
	start = maxi(start, 0)
	for i in range(start, n):
		curvatures[i] = 0.0
	var total := 0.0
	for i in start:
		total += curvatures[i]
	for i in fix:
		if start + i >= n:
			break
		curvatures[start + i] = -total * PI / (2.0 * float(fix)) * sin(PI * (float(i) + 0.5) / float(fix))


func _integrate(n: int) -> void:
	points.resize(n)
	headings.resize(n)
	var theta := 0.0
	var p := Vector3.ZERO
	for i in n:
		headings[i] = theta
		points[i] = p
		theta = clampf(theta + curvatures[i] * STEP, -MAX_HEADING - 0.1, MAX_HEADING + 0.1)
		p += Vector3(sin(theta), 0.0, -cos(theta)) * STEP


func _plan_features(rng: RandomNumberGenerator) -> void:
	tunnels.clear()
	var count := 2 if rng.randf() < 0.5 else 3
	var slots := [0.2, 0.45, 0.68] if count == 3 else [0.3, 0.6]
	for f: float in slots:
		var mid := length * (f + rng.randf_range(-0.04, 0.04))
		var half := rng.randf_range(38.0, 75.0)
		tunnels.append(Vector2(mid - half, mid + half))
	rock_gates.clear()
	var tries := 0
	while rock_gates.size() < 6 and tries < 100:
		tries += 1
		var s := rng.randf_range(250.0, length - final_approach - 100.0)
		if tunnel_ramp(s, 60.0) > 0.0:
			continue
		var ok := true
		for g: float in rock_gates:
			if absf(g - s) < 220.0:
				ok = false
		if ok:
			rock_gates.append(s)
	crests.clear()
	for i in 5:
		crests.append(length * (0.1 + 0.15 * float(i)) + rng.randf_range(-60.0, 60.0))


func _plan_elevation(rng: RandomNumberGenerator, n: int) -> void:
	# Grade profile: steady descent that eases off for the final approach.
	var grade := PackedFloat32Array()
	grade.resize(n)
	var total := 0.0
	for i in n:
		var s := float(i)
		# Steeper early, gentler later: a concave valley, so from high up you can see far
		# down to the sea over the lower land.
		var g := pow(1.0 - 0.75 * s / length, 1.6)
		g *= 1.0 - 0.93 * smoothstep(length - final_approach - 250.0, length - final_approach + 60.0, s)
		g *= 0.55 + 0.45 * smoothstep(0.0, 120.0, s)
		grade[i] = g
		total += g
	var scale := (start_elevation - end_elevation) / total
	var waves := []
	for i in 3:
		var lam := rng.randf_range(170.0, 420.0)
		waves.append([lam, rng.randf_range(0.5, 1.0) * 0.035 * lam / TAU, rng.randf() * TAU])
	var y := start_elevation
	for i in n:
		var s := float(i)
		var bump := 0.0
		var window := smoothstep(80.0, 260.0, s) * (1.0 - smoothstep(length - final_approach - 300.0, length - final_approach, s))
		for w: Array in waves:
			bump += w[1] * sin(TAU * s / w[0] + w[2])
		for c: float in crests:
			var t := (s - c) / 38.0
			bump += 4.5 * exp(-t * t)
		var p := points[i]
		p.y = y + bump * window
		points[i] = p
		y -= grade[i] * scale


# --- Queries --------------------------------------------------------------------------

func last_index() -> int:
	return points.size() - 1


func position(s: float) -> Vector3:
	var f := clampf(s / STEP, 0.0, float(last_index()))
	var i := mini(int(f), last_index() - 1)
	return points[i].lerp(points[i + 1], f - float(i))


func heading(s: float) -> float:
	var f := clampf(s / STEP, 0.0, float(last_index()))
	var i := mini(int(f), last_index() - 1)
	return lerpf(headings[i], headings[i + 1], f - float(i))


func curvature(s: float) -> float:
	return curvatures[clampi(int(s / STEP), 0, last_index())]


## Flat direction of travel.
func forward(s: float) -> Vector3:
	var t := heading(s)
	return Vector3(sin(t), 0.0, -cos(t))


## Flat direction to the rider's right.
func right(s: float) -> Vector3:
	var t := heading(s)
	return Vector3(cos(t), 0.0, sin(t))


## Rise over run along the road (negative going downhill).
func grade(s: float) -> float:
	return (position(s + 1.0).y - position(s - 1.0).y) * 0.5


## Road surface frame at s: basis x = right, y = up (tilted with the slope), -z = forward.
func frame(s: float) -> Transform3D:
	var p := position(s)
	var fwd := (position(s + 1.5) - position(s - 1.5)).normalized()
	var r := right(s)
	var up := r.cross(fwd).normalized()
	return Transform3D(Basis(r, up, -fwd), p)


## 1 inside a tunnel, ramping to 0 over `ramp` metres outside each portal.
func tunnel_ramp(s: float, ramp: float) -> float:
	var best := 0.0
	for t in tunnels:
		var d := maxf(t.x - s, s - t.y)
		if d <= 0.0:
			return 1.0
		if ramp > 0.0:
			best = maxf(best, 1.0 - d / ramp)
	return best


func in_tunnel(s: float, margin: float = 0.0) -> bool:
	for t in tunnels:
		if s > t.x + margin and s < t.y - margin:
			return true
	return false


## Road height and x at a given z (the road passes each z once). Clamped at the ends.
func height_at_z(z: float) -> float:
	return _lerp_by_z(_ys, z)


func x_at_z(z: float) -> float:
	return _lerp_by_z(_xs, z)


## x of the valley's centre line at z (the road meanders across it).
func valley_x_at_z(z: float) -> float:
	return _lerp_by_z(_vx, z)


func start_z() -> float:
	return _zs[0]


func end_z() -> float:
	return _zs[_zs.size() - 1]


func _lerp_by_z(values: PackedFloat32Array, z: float) -> float:
	var n := _zs.size()
	if z >= _zs[0]:
		return values[0]
	if z <= _zs[n - 1]:
		return values[n - 1]
	var lo := 0
	var hi := n - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if _zs[mid] > z:
			lo = mid
		else:
			hi = mid
	var t := (z - _zs[lo]) / (_zs[hi] - _zs[lo])
	return lerpf(values[lo], values[hi], t)
