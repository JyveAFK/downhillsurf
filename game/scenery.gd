class_name Scenery
extends Node3D
## Places the trees, bushes, grass, flowers, rocks, cottages and the PropSet's special
## scenes, all from the seed.
## Everything stands upright on the ground. Repeated things are drawn with MultiMeshes,
## grouped in 512 m tiles so the far ones can be culled.

const TILE := 512.0

var course: Course
var field: WorldField
var land: Land
var road: Road
var props: PropSet
## Snow lies above this height (metres): no grass tufts or flowers there.
var snow_line := 100000.0
var foliage_material: ShaderMaterial
var grass_material: ShaderMaterial
var toon_material: ShaderMaterial
var rock_material: ShaderMaterial
## Multiplies the tree and grass amounts (the Detail option).
var detail := 1.0
## Multiplies the trees only (the Forest option).
var forest := 1.0
## Draws the trees (conifers and broadleaf), as models or imposters. Main tells it to.
var tree_field: TreeField

var _ends := {} # MultiMeshInstance3D -> its usual visibility_range_end

var _rng := RandomNumberGenerator.new()
var _buckets := {} # [kind, variant, tile] -> Array of [Transform3D, tint]
var _meshes := {} # kind -> Array[Mesh]
var _custom := {} # kind -> true when the meshes come from the PropSet
var _cottages: Array[Vector2] = []
## Footprints (x, z, radius) that trees must keep clear of (cottages).
var _clear: Array[Vector3] = []


func build(p_course: Course, p_field: WorldField, p_land: Land, p_road: Road, p_props: PropSet) -> void:
	course = p_course
	field = p_field
	land = p_land
	road = p_road
	props = p_props if p_props != null else PropSet.new()
	_rng.seed = hash(course.run_seed * 104729 + 7)
	_load_meshes()
	_place_cottages()
	_place_specials()
	_place_trees()
	_place_bushes()
	_place_roadside()
	_place_rocks()
	_flush()


## Draw trees and plants only this far, times the usual. Changes at once.
func set_reach(share: float) -> void:
	for mmi: MultiMeshInstance3D in _ends:
		mmi.visibility_range_end = float(_ends[mmi]) * share
	tree_field.set_reach(share)


func _load_meshes() -> void:
	var lists := {
		"conifer": props.conifers, "broadleaf": props.broadleaf_trees, "bush": props.bushes,
		"grass": props.grass, "flower": props.flowers, "rock": props.rocks, "cottage": props.cottages,
	}
	for kind in lists:
		var given: Array = lists[kind]
		var meshes: Array[Mesh] = []
		for m in given:
			if m != null:
				meshes.append(m)
		_custom[kind] = not meshes.is_empty()
		if meshes.is_empty():
			match kind:
				"conifer":
					meshes.append(Placeholders.conifer())
				"broadleaf":
					for i in 3:
						meshes.append(Placeholders.broadleaf(course.run_seed * 3 + i))
				"bush":
					for i in 3:
						meshes.append(Placeholders.bush(course.run_seed * 5 + i))
				"grass":
					meshes.append(Placeholders.grass_tuft())
				"flower":
					meshes.append(Placeholders.flower_tuft())
				"rock":
					for i in 5:
						meshes.append(Placeholders.rock(course.run_seed * 7 + i))
				"cottage":
					for i in 8:
						meshes.append(Placeholders.cottage(course.run_seed * 11 + i))
		_meshes[kind] = meshes


func _add(kind: String, pos: Vector3, yaw: float, scl: Vector3, tint: float = 0.5, variant: int = -1) -> void:
	var list: Array = _meshes[kind]
	if variant < 0:
		variant = _rng.randi() % list.size()
	var tile := Vector2i(floori(pos.x / TILE), floori(pos.z / TILE))
	var key := [kind, variant, tile]
	if not _buckets.has(key):
		_buckets[key] = []
	var b := Basis(Vector3.UP, yaw).scaled(scl)
	_buckets[key].append([Transform3D(b, pos), tint])


func _ground(x: float, z: float) -> float:
	return field.height_at(x, z)


func _place_trees() -> void:
	var spacing := 9.0 / sqrt(maxf(props.tree_density * detail * forest, 0.05))
	var size := field.size()
	var hw := course.half_width
	var nx := int(size.x / spacing)
	var nz := int(size.y / spacing)
	for j in nz:
		for i in nx:
			var x := field.origin.x + (float(i) + _rng.randf()) * spacing
			var z := field.origin.y + (float(j) + _rng.randf()) * spacing
			var f := land.forest(x, z)
			var d := field.road_distance(x, z)
			# On a face of switchbacks, a band of trees beside each leg hides the leg below.
			var stack := course.stack_at_z(z) if d < hw + 30.0 else 0.0
			if stack > 0.3:
				f = maxf(f, 0.85 * stack)
			var r := _rng.randf()
			if r > f * 0.9 + 0.015:
				continue
			if d < hw + 5.5:
				continue
			if d < hw + 14.0 and stack < 0.3 and _rng.randf() < 0.6:
				continue # keep the roadside a little open
			var y := _ground(x, z)
			if y < 2.5:
				continue
			# Thinning out up high: open alpine meadows near the top of a tall mountain.
			if y > 850.0 and _rng.randf() < smoothstep(850.0, 1200.0, y) * 0.85:
				continue
			if field.normal_at(x, z).y < (0.6 if stack > 0.3 else 0.72):
				continue
			if _blocked(x, z):
				continue
			# Broadleaf trees low down, conifers higher up (scaled to the mountain's height).
			var conifer := y > 0.33 * course.start_elevation or _rng.randf() < 0.35
			var s := _rng.randf_range(8.0, 15.0) if conifer else _rng.randf_range(7.0, 11.0)
			var squash := _rng.randf_range(0.85, 1.15)
			_add("conifer" if conifer else "broadleaf", Vector3(x, y - 0.3, z), _rng.randf() * TAU, Vector3(s * squash, s, s * squash), _rng.randf())


func _blocked(x: float, z: float) -> bool:
	for c in _clear:
		if Vector2(x - c.x, z - c.y).length() < c.z:
			return true
	return false


func _place_bushes() -> void:
	var stride := 5.0
	var hw := course.half_width
	var s := 0.0
	while s < course.length:
		for side: float in [-1.0, 1.0]:
			if _rng.randf() > 0.55:
				continue
			var lat: float = side * (hw + _rng.randf_range(3.5, 45.0))
			var p := course.position(s) + course.right(s) * lat
			if course.tunnel_ramp(s, 10.0) > 0.0:
				continue
			if field.road_distance(p.x, p.z) < hw + 3.0 or _blocked(p.x, p.z):
				continue
			var y := _ground(p.x, p.z)
			if y < 2.0:
				continue
			var k := _rng.randf_range(1.0, 2.6)
			_add("bush", Vector3(p.x, y - 0.15, p.z), _rng.randf() * TAU, Vector3(k, k * _rng.randf_range(0.7, 1.0), k), _rng.randf())
		s += stride


func _place_roadside() -> void:
	var hw := course.half_width
	var stride := 0.9 / sqrt(maxf(props.grass_density * detail, 0.05))
	var s := 0.0
	while s < course.length:
		if course.tunnel_ramp(s, Road.PORTAL_OUT + Road.PORTAL_WINGS + 2.0) <= 0.0:
			for side: float in [-1.0, 1.0]:
				for k in 2:
					var off := hw + 0.5 + pow(_rng.randf(), 1.6) * 14.0
					var p := course.position(s + _rng.randf() * stride) + course.right(s) * side * off
					var y := _ground(p.x, p.z)
					if y < 1.5 or y > snow_line + 40.0: # no tufts on the sand or in the snow
						continue
					var g := _rng.randf_range(0.35, 0.75)
					if _rng.randf() < 0.07:
						_add("flower", Vector3(p.x, y, p.z), _rng.randf() * TAU, Vector3.ONE * _rng.randf_range(0.7, 1.1), _rng.randf())
					else:
						_add("grass", Vector3(p.x, y - 0.05, p.z), _rng.randf() * TAU, Vector3(g, g * _rng.randf_range(0.8, 1.4), g), _rng.randf())
		s += stride


## Metres between the outer edge of the road's sloped edge and the nearest part of a rock.
const ROCK_GAP := 0.4


## Each rock mesh's reach out from its middle across the ground (unscaled), so a rock can
## be kept clear of the road by its true size.
func _rock_radii() -> Array[float]:
	var out: Array[float] = []
	for m: Mesh in _meshes["rock"]:
		var r := Placeholders.reach(m)
		out.append(r)
	return out


## Where a rock reaching `radius` from its middle sits beside the road at `s`, on `side`
## (-1 left, +1 right), with `gap` metres between it and the road's sloped edge; moved
## further out where the road bends towards it. null if no spot nearby is clear.
func _rock_spot(s: float, side: float, radius: float, gap: float) -> Variant:
	var edge := course.half_width + WorldField.SHOULDER
	var p := course.position(s)
	var r := course.right(s) * side
	var off := edge + gap + radius
	for tries in 6:
		var q := p + r * off
		var short := edge + gap + radius - _road_gap(q, s)
		if short <= 0.05:
			return q
		off += short + 0.3
	return null


## Distance across the ground from `q` to the road's centre line: the stretch near `s`
## exactly, the rest (a bend or hairpin further on) from the field's grid.
func _road_gap(q: Vector3, s: float) -> float:
	var best := INF
	if absf(field.road_run(q.x, q.z) - s) > 50.0:
		best = field.road_distance(q.x, q.z) - WorldField.RES * 0.75
	var a := maxi(0, int((s - 60.0) / Course.STEP))
	var b := mini(course.points.size() - 1, int((s + 60.0) / Course.STEP))
	for i in range(a, b + 1):
		var c := course.points[i]
		best = minf(best, Vector2(c.x - q.x, c.z - q.z).length())
	return best


func _place_rocks() -> void:
	var hw := course.half_width
	var radii := _rock_radii()
	# Rocks in the cuttings: wherever the hill rises well above the road beside it. Each sits
	# with its whole footprint off the road and its sloped edge (see _rock_spot).
	var s := 20.0
	while s < course.length - 60.0:
		for side: float in [-1.0, 1.0]:
			if course.tunnel_ramp(s, 6.0) > 0.0:
				continue
			var p := course.position(s)
			var r := course.right(s) * side
			var probe := p + r * (hw + 11.0)
			var rise := field.height_at(probe.x, probe.z) - p.y
			if rise > 4.0 and _rng.randf() < 0.45:
				var k := _rng.randf_range(1.6, 4.5)
				var scl := Vector3(k, k * _rng.randf_range(0.7, 1.2), k * _rng.randf_range(0.8, 1.3))
				var v := _rng.randi() % radii.size()
				var q: Variant = _rock_spot(s, side, radii[v] * maxf(scl.x, scl.z), ROCK_GAP + _rng.randf_range(0.3, 4.0))
				if q != null:
					_add("rock", Vector3(q.x, _ground(q.x, q.z) - k * 0.25, q.z), _rng.randf() * TAU, scl, _rng.randf(), v)
		s += 7.0
	# Rock gates: big boulders on both sides, a pass to dip between, right at the road's edge.
	for g in course.rock_gates:
		for side: float in [-1.0, 1.0]:
			for k in 3:
				var gs: float = g + _rng.randf_range(-14.0, 14.0)
				var p := course.position(gs)
				var size := _rng.randf_range(3.5, 6.0) if k == 0 else _rng.randf_range(1.8, 3.8)
				var scl := Vector3(size, size * _rng.randf_range(0.9, 1.4), size)
				var v := _rng.randi() % radii.size()
				var q: Variant = _rock_spot(gs, side, radii[v] * size, ROCK_GAP + _rng.randf_range(0.0, 1.5))
				if q != null:
					_add("rock", Vector3(q.x, minf(_ground(q.x, q.z), p.y) - size * 0.2, q.z), _rng.randf() * TAU, scl, _rng.randf(), v)
	# Scattered rocks on the hills.
	var size2 := field.size()
	for i in int(size2.x * size2.y / 9000.0):
		var x := field.origin.x + _rng.randf() * size2.x
		var z := field.origin.y + _rng.randf() * size2.y
		var k := _rng.randf_range(1.0, 5.0)
		var v := _rng.randi() % radii.size()
		if field.road_distance(x, z) - WorldField.RES < hw + WorldField.SHOULDER + 3.0 + radii[v] * k:
			continue
		var y := _ground(x, z)
		if y < 2.0:
			continue
		_add("rock", Vector3(x, y - k * 0.3, z), _rng.randf() * TAU, Vector3(k, k * _rng.randf_range(0.6, 1.1), k), _rng.randf(), v)


func _place_cottages() -> void:
	var hw := course.half_width
	# Your cottages: meshes and scenes, picked from at random. None: the placeholders.
	var scenes: Array[PackedScene] = []
	for sc in props.cottage_scenes:
		if sc != null:
			scenes.append(sc)
	var mesh_count := (_meshes["cottage"] as Array).size()
	if scenes.size() > 0 and not _custom["cottage"]:
		mesh_count = 0
	var count := mesh_count + scenes.size()
	# Two little hamlets plus cottages dotted along the way.
	var spots := []
	var plinths := SurfaceTool.new()
	plinths.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any_plinth := false
	var s := 120.0
	while s < course.length - 200.0:
		if _rng.randf() < 0.42:
			spots.append([s, 1])
		s += _rng.randf_range(45.0, 90.0)
	for h in 2:
		spots.append([course.length * (0.3 + 0.35 * float(h)) + _rng.randf_range(-80.0, 80.0), 5])
	for spot in spots:
		var base_s: float = spot[0]
		var n: int = spot[1]
		for k in n * 3:
			if n == 1 and k > 2:
				break
			var cs := base_s + (_rng.randf_range(-35.0, 35.0) if n > 1 else 0.0)
			if course.tunnel_ramp(cs, 30.0) > 0.0:
				continue
			var side := -1.0 if _rng.randf() < 0.5 else 1.0
			var off := hw + _rng.randf_range(13.0, 40.0)
			var p := course.position(cs) + course.right(cs) * side * off
			if field.road_distance(p.x, p.z) < hw + 10.0:
				continue
			var ys := []
			for c in [Vector2(-4, -4), Vector2(4, -4), Vector2(-4, 4), Vector2(4, 4), Vector2.ZERO]:
				ys.append(_ground(p.x + c.x, p.z + c.y))
			# On a slope the cottage stands level on a stone base dug into the hill.
			if ys.max() - ys.min() > 5.0 or ys.min() < 3.0:
				continue
			var near := false
			for o in _cottages:
				if o.distance_to(Vector2(p.x, p.z)) < 14.0:
					near = true
			if near:
				continue
			_cottages.append(Vector2(p.x, p.z))
			_clear.append(Vector3(p.x, p.z, 9.0))
			# Face the road: local +z points back towards it.
			var to_road := -course.right(cs) * side
			var yaw := atan2(to_road.x, to_road.z) + _rng.randf_range(-0.25, 0.25)
			var variant := _rng.randi() % count
			var mi: Node3D
			if variant < mesh_count:
				var m := MeshInstance3D.new()
				m.mesh = _meshes["cottage"][variant]
				if not _custom["cottage"]:
					m.material_override = toon_material
				mi = m
			else:
				var inst := scenes[variant - mesh_count].instantiate()
				if not inst is Node3D:
					inst.free()
					continue
				mi = inst
			var floor_y: float = ys.min()
			# Your own cottages can carry their own plinth: then they stand at the lowest corner
			# and dig into the slope (PropSet.cottage_plinths off).
			var own_plinth: bool = props != null and not props.cottage_plinths and (variant >= mesh_count or _custom["cottage"])
			if ys.max() - ys.min() > 1.2 and not own_plinth:
				floor_y = ys.max() - 0.4
				var hgt: float = floor_y - float(ys.min()) + 0.8
				Placeholders.box(plinths, Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, floor_y - hgt * 0.5, p.z)), Vector3(10.5, hgt, 10.5), Color(0.74, 0.71, 0.66))
				any_plinth = true
			mi.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, floor_y, p.z))
			add_child(mi)
	if any_plinth:
		var pm := MeshInstance3D.new()
		plinths.index()
		pm.mesh = plinths.commit()
		pm.material_override = toon_material
		add_child(pm)


func cottage_count() -> int:
	return _cottages.size()


func cottage_positions() -> Array[Vector2]:
	return _cottages


## The PropSet's special scenes: a few dozen dotted beside the road, from the seed.
func _place_specials() -> void:
	var scenes: Array[PackedScene] = []
	for sc in props.special_scenes:
		if sc != null:
			scenes.append(sc)
	if scenes.is_empty() or props.special_count <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(course.run_seed * 4241 + 17)
	var hw := course.half_width
	var placed := 0
	var tries := 0
	while placed < props.special_count and tries < props.special_count * 20:
		tries += 1
		var s := rng.randf_range(80.0, course.finish_s() - 20.0)
		if course.tunnel_ramp(s, 30.0) > 0.0:
			continue
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var off := hw + rng.randf_range(4.0, 26.0)
		var p := course.position(s) + course.right(s) * side * off
		if field.road_distance(p.x, p.z) < hw + 3.0 or _blocked(p.x, p.z):
			continue
		var y := _ground(p.x, p.z)
		if y < 2.0 or absf(y - course.position(s).y) > 12.0:
			continue
		var inst := scenes[rng.randi() % scenes.size()].instantiate()
		if not inst is Node3D:
			inst.free()
			continue
		var to_road := -course.right(s) * side
		(inst as Node3D).transform = Transform3D(Basis(Vector3.UP, atan2(to_road.x, to_road.z) + rng.randf_range(-0.6, 0.6)), Vector3(p.x, y, p.z))
		add_child(inst)
		_clear.append(Vector3(p.x, p.z, 4.0))
		placed += 1
	print("[Scenery] special scenes: ", placed)


func _flush() -> void:
	var counts := {}
	tree_field = TreeField.new()
	tree_field.name = "Trees"
	tree_field.foliage_material = foliage_material
	add_child(tree_field)
	for key in _buckets:
		var kind: String = key[0]
		var variant: int = key[1]
		var items: Array = _buckets[key]
		counts[kind] = counts.get(kind, 0) + items.size()
		if kind == "conifer" or kind == "broadleaf":
			tree_field.add_trees(_meshes[kind][variant], _custom[kind], items)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true # without instance colours the Compatibility renderer draws them black
		mm.mesh = _meshes[kind][variant]
		mm.instance_count = items.size()
		for i in items.size():
			mm.set_instance_transform(i, items[i][0])
			mm.set_instance_custom_data(i, Color(items[i][1], 0, 0, 0))
			mm.set_instance_color(i, Color.WHITE)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if not _custom[kind]:
			match kind:
				"grass", "flower":
					mmi.material_override = grass_material
				"rock":
					mmi.material_override = rock_material
				_:
					mmi.material_override = foliage_material
		match kind:
			"grass", "flower":
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmi.visibility_range_end = 600.0
			"bush":
				mmi.visibility_range_end = 1500.0
			_:
				mmi.visibility_range_end = 4000.0
		mmi.visibility_range_end_margin = 150.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		_ends[mmi] = mmi.visibility_range_end
		add_child(mmi)
	_buckets.clear()
	print("[Scenery] ", counts, " cottages: ", _cottages.size())
