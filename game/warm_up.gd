class_name WarmUp
extends RefCounted
## Draws every material in a scene once while the loading cover is up. The Compatibility renderer
## (web builds, some phones) makes a material's shader the first time it is drawn, which freezes
## the picture, in a browser for up to a second each. So each gets a tiny box in front of the
## camera here, one a frame, instead of its moment in the middle of a ride. (The idea is from
## NoisyTerrain's NoiseTerrainWarmup.) The desktop's renderer has its own way round this.
##
## Shaders also differ by whether a MultiMesh draws them, and whether a lamp is near: with
## `lamps`, all are drawn a second time beside a lamp.

const AHEAD := 3.0 ## Metres in front of the camera.
const SIZE := 0.02

## What has been drawn already, and is kept so that the next ride needn't do it again.
static var _done := {} # [Shader or Material, many, lamp] -> true


## `extra`: materials for MultiMeshes that aren't in the scene yet. `progress` is called as Parallel's: (label, done, total).
static func run(scene: Node, camera: Camera3D, lamps: bool, progress: Callable, extra: Array[Material] = []) -> void:
	if not Quality.compatibility or DisplayServer.get_name() == "headless":
		return
	var t0 := Time.get_ticks_msec()
	var found := {}
	_collect(scene, found)
	for material in extra:
		_add(material, true, found)
	var jobs := []
	for lamp: bool in ([false, true] if lamps else [false]):
		for key: Array in found:
			var full := key + [lamp]
			if not _done.has(full):
				_done[full] = true
				jobs.append([found[key], key[1], lamp])
	if jobs.is_empty():
		return
	var light := OmniLight3D.new()
	light.omni_range = 2.0
	light.light_energy = 0.1
	light.position = Vector3(0, 0.3, -AHEAD)
	light.visible = false
	camera.add_child(light)
	for i in jobs.size():
		light.visible = jobs[i][2]
		var thing := _box(jobs[i][0], jobs[i][1])
		thing.position = Vector3(0, 0, -AHEAD)
		camera.add_child(thing)
		progress.call("Preparing the colours", i, jobs.size())
		await RenderingServer.frame_post_draw
		thing.queue_free()
	light.queue_free()
	print("[WarmUp] %d shaders drawn once (%.2f s)" % [jobs.size(), (Time.get_ticks_msec() - t0) / 1000.0])


static func _collect(node: Node, found: Dictionary) -> void:
	var many := node is MultiMeshInstance3D or node is CPUParticles3D
	var mesh: Mesh = null
	if node is MeshInstance3D or node is CPUParticles3D:
		mesh = node.get("mesh")
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
		mesh = (node as MultiMeshInstance3D).multimesh.mesh
	if mesh != null:
		var over := (node as GeometryInstance3D).material_override
		if over != null:
			_add(over, many, found)
		else:
			for i in mesh.get_surface_count():
				var own: Material = (node as MeshInstance3D).get_surface_override_material(i) if node is MeshInstance3D else null
				_add(own if own != null else mesh.surface_get_material(i), many, found)
	for child in node.get_children(true):
		if not child is Viewport:
			_collect(child, found)


static func _add(material: Material, many: bool, found: Dictionary) -> void:
	while material != null:
		# Materials that share a shader need it made only once.
		var made: Resource = material
		if material is ShaderMaterial:
			made = (material as ShaderMaterial).shader
		if made != null and not found.has([made, many]):
			found[[made, many]] = material
		material = material.next_pass


static func _box(material: Material, many: bool) -> GeometryInstance3D:
	var box := BoxMesh.new()
	box.size = Vector3.ONE * SIZE
	var out: GeometryInstance3D
	if many:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = box
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D.IDENTITY)
		mm.set_instance_color(0, Color.WHITE)
		out = MultiMeshInstance3D.new()
		(out as MultiMeshInstance3D).multimesh = mm
	else:
		out = MeshInstance3D.new()
		(out as MeshInstance3D).mesh = box
	out.material_override = material
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return out
