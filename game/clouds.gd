class_name Clouds
extends Node3D
## Big fluffy anime cumulus: each cloud is a cluster of round puffs with a flat base, shaded
## by clouds.gdshader. Cheap, and works on every renderer (desktop, mobile, web).
##
## (The PaintedClouds project makes far richer clouds, but it raymarches in a compositor
## effect, which needs Forward+ / Vulkan and so would rule out web and most phones.)

var material: ShaderMaterial


## `base`: extra height for the cloud layer (raised for taller mountains).
func build(p_seed: int, centre: Vector3, forward_dir: Vector3, base := 0.0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p_seed * 31337 + 1)
	var shapes: Array[ArrayMesh] = []
	for i in 6:
		shapes.append(_cloud_mesh(rng, i % 3 == 0))
	# A ring of clouds all round, more of them (and the tall ones) over the sea ahead.
	for i in 46:
		var ahead := i < 18
		var ang := rng.randf_range(-0.9, 0.9) if ahead else rng.randf() * TAU
		var dist := rng.randf_range(5000.0, 14000.0) if ahead else rng.randf_range(2500.0, 12000.0)
		var dir := forward_dir.rotated(Vector3.UP, ang)
		var pos := centre + dir * dist
		pos.y = base + rng.randf_range(650.0, 1300.0)
		var size := rng.randf_range(500.0, 1300.0) if ahead else rng.randf_range(300.0, 900.0)
		var mi := MeshInstance3D.new()
		var tall := ahead and rng.randf() < 0.5
		mi.mesh = shapes[[0, 3][rng.randi() % 2]] if tall else shapes[[1, 2, 4, 5][rng.randi() % 4]]
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * rng.randf_range(0.8, 1.2), size)), pos)
		add_child(mi)


## Draw only this share of the clouds (0..1), left out evenly.
func set_share(share: float) -> void:
	for i in get_child_count():
		(get_child(i) as Node3D).visible = fposmod(i * 0.618034, 1.0) < share


## One cloud, about 1 unit across with its flat base at y = 0. `tall` builds a towering one.
func _cloud_mesh(rng: RandomNumberGenerator, tall: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white := Color.WHITE
	var puffs := []
	var n := rng.randi_range(6, 9)
	for i in n:
		var t := float(i) / float(n - 1) - 0.5
		var r := rng.randf_range(0.17, 0.27) * (1.0 - absf(t) * 0.8)
		puffs.append([Vector3(t * 0.95, r * 0.35, rng.randf_range(-0.15, 0.15)), r])
	var layers := 3 if tall else 2
	for l in layers:
		var count := rng.randi_range(3, 5) - l
		for i in count:
			var r := rng.randf_range(0.14, 0.22) * (1.0 - float(l) * 0.15)
			var x := rng.randf_range(-0.3, 0.3) * (1.0 - float(l) * 0.3)
			var y := 0.2 + float(l) * (0.24 if tall else 0.16) + rng.randf_range(0.0, 0.05)
			puffs.append([Vector3(x, y, rng.randf_range(-0.1, 0.1)), r])
	for p in puffs:
		Placeholders.blob(st, p[0], Vector3.ONE * float(p[1]), 9, 14, white, white)
	st.index()
	return st.commit()
