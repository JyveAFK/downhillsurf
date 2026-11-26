class_name BayIsland
extends Node3D
## A big green island out in the bay, off the seafront where the ride ends: wooded slopes
## over a pale rocky shore with a strip of sand. It stays in its true place all ride (it is
## not part of the town's trick), so you glimpse it far below from the mountain, and the end
## camera frames it across the water.
##
## PropSet `bay_island` replaces it with a scene of your own (origin at sea level in the
## middle of the island). PropSet `island_scene` is set on its summit (a lighthouse, a
## chapel... origin at its base); on the built-in island it stands on the seaward shoulder.

## Rough size of the built-in island (metres across) and its height.
@export var radius := 560.0
@export var height := 240.0

## Where it ended up (world), and the spot for `island_scene` on it.
var centre := Vector3.ZERO
var summit := Vector3.ZERO


## `stop` is where the ride ends (world) and `to_sea` the flat direction out to sea from
## there; `along` runs along the seafront the way you ride. `land` gives the ground height,
## to keep the island clear of the coast.
func build(stop: Vector3, to_sea: Vector3, along: Vector3, land: Callable, material: Material, props: PropSet, p_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p_seed * 9173 + 5)
	to_sea = Vector3(to_sea.x, 0.0, to_sea.z).normalized()
	along = Vector3(along.x, 0.0, along.z).normalized()
	# Out across the water and a little ahead, so it sits in the view from the square; move
	# it further out until the water all round it is deep enough.
	var dist := 1500.0
	var ahead := 500.0
	for tries in 12:
		centre = stop + to_sea * dist + along * ahead
		if _clear(centre, land):
			break
		dist += 250.0
	centre.y = 0.0
	position = centre
	print("[Island] %.0f m out from the end square, %.0f m ahead" % [(centre - stop).dot(to_sea), (centre - stop).dot(along)])
	var custom: PackedScene = props.bay_island if props != null else null
	if custom != null:
		add_child(custom.instantiate())
		summit = centre
	else:
		_build_mesh(rng, material, to_sea)
	if props != null and props.island_scene != null:
		var s := props.island_scene.instantiate() as Node3D
		add_child(s)
		s.global_position = summit
		# Facing back towards the town.
		s.look_at(Vector3(stop.x, summit.y, stop.z), Vector3.UP)
		s.rotate_object_local(Vector3.UP, PI)


func _clear(c: Vector3, land: Callable) -> bool:
	for k in 9:
		var p := c
		if k > 0:
			var a := TAU * float(k) / 8.0
			p += Vector3(cos(a), 0.0, sin(a)) * radius * 1.4
		if float(land.call(p.x, p.z)) > -4.0:
			return false
	return true


## Height of the island at a point (local, metres from its middle).
func _height(x: float, z: float, noise: FastNoiseLite) -> float:
	var r := Vector2(x, z).length() / radius
	var wobble := noise.get_noise_2d(x, z) * 0.22
	var rr := r + wobble * 0.5
	if rr > 1.15:
		return -12.0
	# A broad rounded hill, a second lower one off to the side, a flat shelf at the shore.
	var hill := height * pow(maxf(1.0 - rr, 0.0), 1.4)
	var side := Vector2(x - radius * 0.45, z + radius * 0.2).length() / (radius * 0.45)
	hill = maxf(hill, height * 0.55 * pow(maxf(1.0 - side, 0.0), 1.3))
	var shore := 1.6 * (1.0 - smoothstep(0.95, 1.12, rr))
	return maxf(hill + noise.get_noise_2d(x * 2.0, z * 2.0) * 8.0 * smoothstep(1.0, 0.3, rr), shore) - 0.6 * smoothstep(1.0, 1.15, rr) * 12.0


func _build_mesh(rng: RandomNumberGenerator, material: Material, to_sea: Vector3) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.004
	var rings := 34
	var segs := 72
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var green := Color(0.36, 0.62, 0.26)
	var wood := Color(0.22, 0.46, 0.24)
	var rock := Color(0.66, 0.62, 0.56)
	var sand := Color(0.9, 0.84, 0.66)
	var best := -INF
	var pts := []
	for ri in rings + 1:
		var row := []
		var r := radius * 1.25 * pow(float(ri) / float(rings), 0.9)
		for si in segs:
			var a := TAU * float(si) / float(segs)
			var x := cos(a) * r
			var z := sin(a) * r
			var h := _height(x, z, noise)
			row.append(Vector3(x, h, z))
			if h > best:
				best = h
				summit = centre + Vector3(x, h, z)
		pts.append(row)
	for ri in rings:
		for si in segs:
			var sj := (si + 1) % segs
			var quad := [pts[ri][si], pts[ri + 1][si], pts[ri + 1][sj], pts[ri][sj]]
			for tri: Array in [[0, 1, 2], [0, 2, 3]]:
				var a: Vector3 = quad[tri[0]]
				var b: Vector3 = quad[tri[1]]
				var c: Vector3 = quad[tri[2]]
				var raw := (c - a).cross(b - a).normalized()
				var n := -raw if raw.y < 0.0 else raw
				# Godot's front faces: (v1 - v0) x (v2 - v0) points away from the normal.
				for p: Vector3 in ([a, c, b] if raw.y < 0.0 else [a, b, c]):
					var steep := 1.0 - n.y
					var col := green.lerp(wood, clampf(noise.get_noise_2d(p.x * 3.0, p.z * 3.0) * 1.5 + 0.5, 0.0, 1.0) * smoothstep(8.0, 30.0, p.y))
					col = col.lerp(rock, smoothstep(0.25, 0.45, steep))
					col = col.lerp(sand, 1.0 - smoothstep(1.0, 4.0, p.y))
					col = col.lerp(rock, (1.0 - smoothstep(-1.0, 1.0, p.y)) * 0.6)
					st.set_normal(n)
					st.set_color(col)
					st.add_vertex(p)
	st.index()
	var mi := MeshInstance3D.new()
	mi.name = "Island"
	mi.mesh = st.commit()
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# Trees on it: a few dozen dark clumps on the slopes (seen from far off, blobs will do).
	var tst := SurfaceTool.new()
	tst.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 70:
		var a := rng.randf() * TAU
		var r := radius * sqrt(rng.randf()) * 0.85
		var x := cos(a) * r
		var z := sin(a) * r
		var h := _height(x, z, noise)
		if h < 6.0:
			continue
		var s := rng.randf_range(9.0, 18.0)
		Placeholders.blob(tst, Vector3(x, h + s * 0.5, z), Vector3(s, s * 0.9, s), 4, 7, wood.lightened(0.1), wood.darkened(0.25))
	tst.index()
	var trees := MeshInstance3D.new()
	trees.name = "Trees"
	trees.mesh = tst.commit()
	trees.material_override = material
	trees.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trees)
	# The scene slot stands on the seaward shoulder rather than the very top, where a
	# lighthouse would be.
	var shoulder := to_sea * radius * 0.55
	summit = centre + Vector3(shoulder.x, _height(shoulder.x, shoulder.z, noise), shoulder.z)
