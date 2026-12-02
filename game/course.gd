class_name Course
extends RefCounted
## The road: one fixed run made from a seed. The same seed always gives the same road.
##
## The centre line is sampled every metre. Heading 0 points down the course (towards -Z),
## positive heading turns right (towards +X). The heading never turns more than about 75
## degrees off the course direction, so the road always makes progress towards the coast
## (z only ever decreases), which lets the land be shaped by "height at this z". Hairpins
## keep to that too: the legs run across the slope at about 81 degrees and each hairpin
## turns back through the downhill direction, so a stack of switchbacks becomes a steep
## face in the land.

const STEP := 1.0
const MAX_HEADING := 1.3
## Heading of the straight legs between hairpins (about 81 degrees across the slope).
const HAIRPIN_HEADING := 1.42
## Slope of the last straight into the village (3.5%: you roll in at about 20-25 km/h).
const FINAL_GRADE := 0.035

var run_seed: int = 1
## Length of the road in metres (set before generate()). About 3.6 km rides in about six
## minutes.
var length: float = 3600.0
## Half the asphalt width (two lanes).
var half_width: float = 3.6
var start_elevation: float = 430.0 ## Set before generate().
## How the road winds (GameSettings.Bends, set before generate()): 0 twisty (the classic),
## 1 flowing (fewer, wider bends, at most one hairpin), 2 long runs (long, gently curving
## stretches, no hairpins) for fast rides.
var bends := 0
var end_elevation: float = 3.2
## Metres of gentle, straight road at the end, rolling into the village.
var final_approach: float = 170.0


## Where the ride is done: the start of the last straight (the finish arch).
func finish_s() -> float:
	return length - final_approach

var points := PackedVector3Array() ## Centre line, y = road surface height.
var headings := PackedFloat32Array()
var curvatures := PackedFloat32Array() ## 1/m, positive turning right.
var tunnels: Array[Vector2] = [] ## (start s, end s)
## A tunnel gateway of the player's own (see Road.portal_choice): the top of its hidden block
## above the road and the block's half width; -1 = the built-in concrete portal.
var portal_top := -1.0
var portal_half_wide := -1.0
var rock_gates := PackedFloat32Array() ## s of narrow passes between big rocks.
var crests := PackedFloat32Array() ## s of humps that hide the view ahead.
var hairpins: Array[float] = [] ## s at the apex of each hairpin.

# z -> road lookups for shaping the land (z is strictly decreasing along the road).
var _zs := PackedFloat32Array()
var _xs := PackedFloat32Array()
var _ys := PackedFloat32Array()
var _vx := PackedFloat32Array() # road x smoothed over about a kilometre: the valley's line
var _stack := PackedFloat32Array() # 0..1, how much the road here is switchbacks


func generate(p_seed: int) -> void:
	run_seed = p_seed
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(run_seed * 7919 + 17)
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
	# Switchback share, smoothed over +-120 m.
	var legs := PackedFloat64Array()
	legs.resize(n + 1)
	legs[0] = 0.0
	for i in n:
		legs[i + 1] = legs[i] + smoothstep(0.9, 1.2, absf(headings[i]))
	_stack.resize(n)
	for i in n:
		var a := maxi(i - 120, 0)
		var b := mini(i + 120, n - 1)
		_stack[i] = clampf(2.0 * (legs[b + 1] - legs[a]) / float(b - a + 1), 0.0, 1.0)


func _plan_curvature(rng: RandomNumberGenerator, n: int) -> void:
	curvatures.resize(n)
	curvatures.fill(0.0)
	_theta = 0.0
	_x = 0.0
	hairpins.clear()
	var bend_end := n - int(final_approach) - 160
	var stack_end := int(float(n) * 0.78)
	# Hairpins, from the seed: none to a few singles, spread out, or bunched in stacks.
	var style := rng.randi() % 4
	var plan := [] # [s, count of hairpins]
	match style:
		0: # gentle: one or two single hairpins
			for i in rng.randi_range(1, 2):
				plan.append([rng.randf_range(0.15, 0.7), 1])
		1: # spread out
			for i in rng.randi_range(3, 5):
				plan.append([0.1 + 0.6 * (float(i) + rng.randf_range(0.1, 0.9)) / 5.0, 1])
		2: # bunched: one or two stacks of switchbacks
			for i in rng.randi_range(1, 2):
				plan.append([0.12 + 0.45 * float(i) + rng.randf_range(0.0, 0.1), rng.randi_range(3, 6)])
		_: # a stack and a few singles
			plan.append([rng.randf_range(0.15, 0.35), rng.randi_range(3, 5)])
			for i in rng.randi_range(1, 3):
				plan.append([rng.randf_range(0.45, 0.72), 1])
	plan.sort_custom(func(a, b): return a[0] < b[0])
	if bends == 1:
		# Flowing: at most one single hairpin.
		var keep := []
		for item: Array in plan:
			if keep.is_empty():
				keep.append([item[0], 1])
		plan = keep
	elif bends >= 2:
		plan.clear()
	var s := 60 # a calm straight start
	while s < bend_end:
		if not plan.is_empty() and s >= int(plan[0][0] * float(n)) and s < stack_end:
			var item: Array = plan.pop_front()
			s = _switchbacks(rng, s, item[1], stack_end)
			continue
		var kind := rng.randf()
		var straight: float = [0.12, 0.3, 0.45][bends]
		if kind < straight:
			var run := rng.randi_range(20, 60) if bends == 0 else (rng.randi_range(60, 200) if bends == 1 else rng.randi_range(150, 450))
			s += run
			_x += sin(_theta) * float(run)
			continue
		var angle := deg_to_rad(rng.randf_range(35.0, 125.0))
		if bends == 1:
			angle *= 0.6
		elif bends >= 2:
			angle *= 0.32
		var dir := 1.0 if rng.randf() < 0.5 else -1.0
		# Lean back towards the course direction and the middle of the land.
		var pull := _theta + _x * 0.0012
		if pull > 0.35:
			dir = -1.0
		elif pull < -0.35:
			dir = 1.0
		angle = minf(angle, MAX_HEADING - dir * _theta)
		if angle < deg_to_rad(12.0 * [1.0, 0.6, 0.32][bends]):
			dir = -dir
			angle = minf(deg_to_rad(rng.randf_range(30.0, 90.0)) * [1.0, 0.6, 0.32][bends], MAX_HEADING - dir * _theta)
		var radius: float = rng.randf_range(24.0, 60.0) * [1.0, 2.2, 5.0][bends]
		var count := mini(int(maxf(angle * PI * 0.5 * radius, 40.0)), bend_end - s)
		if count < 20:
			break
		s = _bend(s, dir * angle, count)
		if kind > 0.75: # S-bend: straight into the opposite bend
			continue
		s += rng.randi_range(0, 20)
	# Swing back to the course direction for the final approach.
	var fix := maxi(int(absf(_theta) * PI * 0.5 * 45.0), 120)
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
	var kept: Array[float] = []
	for h in hairpins:
		if h < float(start):
			kept.append(h)
	hairpins = kept


var _theta := 0.0
var _x := 0.0


## A bend turning by `angle` (radians, + right) over `count` metres, with a smooth (sine)
## curvature profile. Returns the new s.
func _bend(s: int, angle: float, count: int) -> int:
	count = mini(count, curvatures.size() - s)
	var peak := angle * PI / (2.0 * float(count))
	for i in count:
		var k := peak * sin(PI * (float(i) + 0.5) / float(count))
		curvatures[s + i] = k
		_theta += k
		_x += sin(_theta)
	return s + count


## One or more hairpins down a slope: swing out across the slope, then turn back and forth.
func _switchbacks(rng: RandomNumberGenerator, s: int, count: int, limit: int) -> int:
	var side := -1.0 if _theta + _x * 0.002 > 0.0 else 1.0
	var leg_heading := HAIRPIN_HEADING * side
	# Swing round to run across the slope.
	var swing := leg_heading - _theta
	s = _bend(s, swing, int(maxf(absf(swing) * PI * 0.5 * 30.0, 30.0)))
	for k in count:
		var leg := rng.randi_range(35, 95)
		if s + leg + 80 >= limit:
			break
		s += leg
		_x += sin(_theta) * float(leg)
		# The hairpin: turn back through the downhill direction to run the other way.
		var radius := rng.randf_range(13.0, 18.0)
		var turn := -2.0 * _theta
		var length_m := int(absf(turn) * PI * 0.5 * radius)
		hairpins.append(float(s) + float(length_m) * 0.5)
		s = _bend(s, turn, length_m)
	s += rng.randi_range(30, 70)
	_x += sin(_theta) * 50.0
	return s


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
		# Keep tunnels away from hairpins and the legs between them.
		for attempt in 30:
			var mid := length * (f + rng.randf_range(-0.08, 0.08))
			var half := rng.randf_range(38.0, 75.0)
			if _clear_of_hairpins(mid - half - 60.0, mid + half + 60.0):
				tunnels.append(Vector2(mid - half, mid + half))
				break
	rock_gates.clear()
	var tries := 0
	while rock_gates.size() < 6 and tries < 100:
		tries += 1
		var s := rng.randf_range(250.0, length - final_approach - 100.0)
		if tunnel_ramp(s, 60.0) > 0.0 or not _clear_of_hairpins(s - 40.0, s + 40.0):
			continue
		var ok := true
		for g: float in rock_gates:
			if absf(g - s) < 220.0:
				ok = false
		if ok:
			rock_gates.append(s)
	crests.clear()
	for i in 5:
		var c := length * (0.1 + 0.15 * float(i)) + rng.randf_range(-60.0, 60.0)
		if _clear_of_hairpins(c - 60.0, c + 60.0):
			crests.append(c)


## True when no hairpin or switchback leg lies between s0 and s1.
func _clear_of_hairpins(s0: float, s1: float) -> bool:
	for h in hairpins:
		if h > s0 - 60.0 and h < s1 + 60.0:
			return false
	for i in range(maxi(int(s0), 0), mini(int(s1), headings.size()), 4):
		if absf(headings[i]) > HAIRPIN_HEADING - 0.08:
			return false
	return true


func _plan_elevation(rng: RandomNumberGenerator, n: int) -> void:
	# Grade profile: steady descent that eases off for the final approach.
	var grades := PackedFloat32Array()
	grades.resize(n)
	for i in n:
		var s := float(i)
		# Steeper early, gentler later: a concave valley, so from high up you can see far
		# down to the sea over the lower land.
		var g := pow(1.0 - 0.75 * s / length, 1.6)
		g *= 0.55 + 0.45 * smoothstep(0.0, 120.0, s)
		# Flatter through tight turns, as real hairpins are.
		g *= lerpf(1.0, 0.5, smoothstep(1.0 / 45.0, 1.0 / 16.0, absf(curvatures[i])))
		# Gentler along switchback legs, so the face they climb down is not a cliff.
		g *= lerpf(1.0, 0.6, smoothstep(1.2, 1.38, absf(headings[i])))
		grades[i] = g
	# The last straight keeps a steady, gentle slope (FINAL_GRADE), so you roll on into the
	# village instead of grinding to a halt; the rest of the drop is shared out above it.
	var sum_w := 0.0
	var rest := 0.0
	var ws := PackedFloat32Array()
	ws.resize(n)
	for i in n:
		var w := smoothstep(length - final_approach - 160.0, length - final_approach, float(i))
		ws[i] = w
		sum_w += w
		rest += (1.0 - w) * grades[i]
	var scale := (start_elevation - end_elevation - FINAL_GRADE * sum_w) / maxf(rest, 0.001)
	for i in n:
		grades[i] = lerpf(grades[i] * scale, FINAL_GRADE, ws[i])
	scale = 1.0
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
		y -= grades[i] * scale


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


## Ice on the road: 0 dry to 1 sheet ice, every ICE_STEP metres (see plan_ice).
const ICE_STEP := 4.0
var ice := PackedFloat32Array()


## Lay ice along the road: patches above `snow_line` (metres; they thicken higher up), and
## patches anywhere for `cover` (0 none, up to about 0.85 most of the road). None in the
## tunnels or on the last straight into the village.
func plan_ice(snow_line: float, cover: float) -> void:
	var n := int(length / ICE_STEP) + 2
	ice.resize(n)
	var noise := FastNoiseLite.new()
	noise.seed = run_seed * 31 + 7
	noise.frequency = 1.0 / 70.0
	noise.fractal_octaves = 2
	for i in n:
		var d := float(i) * ICE_STEP
		var y := position(d).y
		var high := smoothstep(snow_line - 60.0, snow_line + 160.0, y)
		var c := clampf(maxf(high * lerpf(0.55, 0.9, smoothstep(snow_line, snow_line + 600.0, y)), cover), 0.0, 0.95)
		var t := 1.0 - 2.0 * c
		var v := 0.0 if c <= 0.0 else smoothstep(t - 0.12, t + 0.12, noise.get_noise_1d(d))
		v *= 1.0 - tunnel_ramp(d, 6.0)
		v *= 1.0 - smoothstep(finish_s() - 220.0, finish_s() - 80.0, d)
		ice[i] = v


## How icy the road is at `s` (0 dry, 1 sheet ice).
func ice_at(s: float) -> float:
	if ice.is_empty():
		return 0.0
	var f := clampf(s / ICE_STEP, 0.0, float(ice.size() - 1))
	var i := mini(int(f), ice.size() - 2)
	return lerpf(ice[i], ice[i + 1], f - float(i))


## The ice as a one-row texture (red = ice, one texel per ICE_STEP metres) for the road shader.
func ice_texture() -> ImageTexture:
	var img := Image.create(maxi(ice.size(), 1), 1, false, Image.FORMAT_R8)
	for i in ice.size():
		img.set_pixel(i, 0, Color(ice[i], 0, 0))
	return ImageTexture.create_from_image(img)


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


## 0..1: how much the road around this z is a stack of switchbacks.
func stack_at_z(z: float) -> float:
	return _lerp_by_z(_stack, z)


## 0..1 at road position s: how much this part of the road is switchbacks.
func stack_at(s: float) -> float:
	return _stack[clampi(int(s / STEP), 0, _stack.size() - 1)]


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


## A plain course through the given points, resampled every metre: the seafront road you
## coast along after the ride. No tunnels, hairpins or switchbacks.
## How far inside a tunnel's portals `s` is (the portals stand Road.PORTAL_OUT out past each
## end): positive between a tunnel's two portal faces, the distance to the nearer one;
## negative outside every tunnel, the distance to the nearest portal face.
func portal_depth(s: float) -> float:
	var best := -INF
	for t in tunnels:
		best = maxf(best, minf(s - (t.x - Road.PORTAL_OUT), (t.y + Road.PORTAL_OUT) - s))
	return best


## Distance along the road of the point on it nearest to `p` (in plan).
func closest_s(p: Vector3) -> float:
	var best := 0
	var best_d := INF
	for i in points.size():
		var d := Vector2(points[i].x - p.x, points[i].z - p.z).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return float(best) * STEP


static func along(pts: PackedVector3Array, p_half_width: float) -> Course:
	var c := Course.new()
	c.half_width = p_half_width
	c.final_approach = 0.0
	var out := PackedVector3Array()
	out.append(pts[0])
	var carry := 0.0
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var seg := a.distance_to(b)
		var d := STEP - carry
		while d <= seg:
			out.append(a.lerp(b, d / seg))
			d += STEP
		carry = seg - (d - STEP)
	var n := out.size()
	c.points = out
	c.length = float(n - 1) * STEP
	c.headings.resize(n)
	for i in n:
		var a := out[maxi(i - 1, 0)]
		var b := out[mini(i + 1, n - 1)]
		c.headings[i] = atan2(b.x - a.x, -(b.z - a.z))
	c.curvatures.resize(n)
	for i in n:
		var a := maxi(i - 4, 0)
		var b := mini(i + 4, n - 1)
		c.curvatures[i] = wrapf(c.headings[b] - c.headings[a], -PI, PI) / maxf(float(b - a), 1.0)
	c._zs.resize(n)
	c._xs.resize(n)
	c._ys.resize(n)
	c._vx.resize(n)
	c._stack.resize(n)
	c._stack.fill(0.0)
	for i in n:
		c._zs[i] = out[i].z
		c._xs[i] = out[i].x
		c._ys[i] = out[i].y
		c._vx[i] = out[i].x
	return c
